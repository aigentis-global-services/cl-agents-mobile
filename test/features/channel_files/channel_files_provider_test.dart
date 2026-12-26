import 'dart:async';
import 'dart:typed_data';

import 'package:colmenis/features/channel_files/channel_file_models.dart';
import 'package:colmenis/features/channel_files/channel_files_api.dart';
import 'package:colmenis/features/channel_files/channel_files_provider.dart';
import 'package:colmenis/shared/relay/relay.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:image_picker/image_picker.dart' show XFile;

import 'channel_files_fakes.dart';

const _channel = 'chan-1';

ChannelFileEntry _file(
  String path, {
  String sha = 'aa',
  FileIndexState state = FileIndexState.off,
}) => ChannelFileEntry(
  path: path,
  name: path.split('/').last,
  sha256: sha,
  size: 10,
  indexState: state,
);

BlobDescriptor _blob(String name, {String type = 'application/octet-stream'}) =>
    BlobDescriptor(
      url: 'https://relay/media/x',
      sha256: 'bb' * 32,
      size: 42,
      type: type,
      uploaded: 1,
      filename: name,
    );

({
  ProviderContainer container,
  FakeChannelFilesApi api,
  FakeFilesRelaySession session,
  ProviderSubscription<ChannelFilesState> subscription,
})
_setup({
  List<ChannelFileEntry> entries = const [],
  ChannelFileSettings settings = const ChannelFileSettings(),
  ChannelFileBlobUploader? uploader,
}) {
  final api = FakeChannelFilesApi(entries: entries, settingsValue: settings);
  final session = FakeFilesRelaySession();
  final container = ProviderContainer(
    overrides: [
      channelFilesApiProvider.overrideWithValue(api),
      relaySessionProvider.overrideWith(() => session),
      if (uploader != null)
        channelFileBlobUploaderProvider.overrideWithValue(uploader),
    ],
  );
  addTearDown(container.dispose);
  final subscription = container.listen(
    channelFilesProvider(_channel),
    (_, _) {},
  );
  return (
    container: container,
    api: api,
    session: session,
    subscription: subscription,
  );
}

XFile _xfile(String name) =>
    XFile.fromData(Uint8List.fromList([1]), name: name);

ChannelFilesState _state(ProviderContainer c) =>
    c.read(channelFilesProvider(_channel));

ChannelFilesNotifier _notifier(ProviderContainer c) =>
    c.read(channelFilesProvider(_channel).notifier);

void main() {
  test('loads the tree and settings, and subscribes to kind 30624', () async {
    final s = _setup(
      entries: [_file('/a.pdf')],
      settings: const ChannelFileSettings(knowledge: true),
    );

    expect(_state(s.container).loading, isTrue);
    await pumpEventQueue();

    expect(_state(s.container).loading, isFalse);
    expect(_state(s.container).entries.keys, ['/a.pdf']);
    expect(_state(s.container).settings?.knowledge, isTrue);
    expect(s.session.filters.single.kinds, [30624]);
    expect(s.session.filters.single.tags['#h'], [_channel]);
    // The events are live only; there is nothing to resume from.
    expect(s.session.resumeSince, isFalse);
    expect(s.api.listPrefixes, ['/']);
  });

  test('reads the tree again when the live stream comes back', () async {
    final s = _setup(entries: [_file('/a.pdf')]);
    await pumpEventQueue();
    // Missed while disconnected: the relay does not store the events.
    s.api.entries.add(_file('/b.pdf', sha: 'cc'));

    s.session.onStatus!(RelaySubscriptionStatus.ready);
    await pumpEventQueue();

    expect(s.api.listPrefixes, ['/', '/']);
    expect(_state(s.container).entries.keys, containsAll(['/a.pdf', '/b.pdf']));
  });

  test('a live change during a read survives its older answer', () async {
    final s = _setup(entries: [_file('/a.pdf')]);
    await pumpEventQueue();
    s.api.listGate = Completer<void>();

    final reading = _notifier(s.container).refresh();
    await pumpEventQueue();
    s.session.onEvent!(fileEvent(_channel, '/a.pdf', deleted: true));
    s.api.listGate!.complete();
    await reading;

    expect(_state(s.container).entries, isEmpty);
  });

  test('a refused read keeps the error for the screen', () async {
    final s = _setup();
    s.api.failList = const ChannelFilesException(
      ChannelFilesErrorKind.notFound,
      status: 404,
    );
    // Rebuild so the first read hits the failure.
    s.container.invalidate(channelFilesProvider(_channel));
    await pumpEventQueue();

    expect(_state(s.container).error?.kind, ChannelFilesErrorKind.notFound);
    expect(_state(s.container).loading, isFalse);
  });

  test('stops listening when the screen goes away', () async {
    final s = _setup();
    await pumpEventQueue();

    s.subscription.close();
    await pumpEventQueue();

    expect(s.session.unsubscribed, 1);
  });

  test(
    'upload sends the blob then the entry, with a guessed MIME type',
    () async {
      final s = _setup(uploader: (_) async => _blob('plan.pdf'));
      await pumpEventQueue();

      final entry = await _notifier(
        s.container,
      ).upload(_xfile('plan.pdf'), folder: '/docs');

      expect(entry.path, '/docs/plan.pdf');
      expect(s.api.calls, ['put /docs/plan.pdf application/pdf 42']);
      expect(_state(s.container).entries['/docs/plan.pdf'], isNotNull);
      expect(_state(s.container).uploading, 0);
    },
  );

  test('upload keeps a specific blob type', () async {
    final s = _setup(uploader: (_) async => _blob('a.bin', type: 'image/png'));
    await pumpEventQueue();

    await _notifier(s.container).upload(_xfile('a.bin'), folder: '/');

    expect(s.api.calls.single, 'put /a.bin image/png 42');
  });

  test(
    'an oversized blob surfaces as too_large and clears the counter',
    () async {
      final s = _setup(
        uploader: (_) async => throw Exception('upload failed (413): big'),
      );
      await pumpEventQueue();

      await expectLater(
        _notifier(s.container).upload(_xfile('a.pdf'), folder: '/'),
        throwsA(
          isA<ChannelFilesException>().having(
            (e) => e.kind,
            'kind',
            ChannelFilesErrorKind.tooLarge,
          ),
        ),
      );
      expect(_state(s.container).uploading, 0);
      expect(s.api.calls, isEmpty);
    },
  );

  test('quota and path refusals from the entry call propagate', () async {
    final s = _setup(uploader: (_) async => _blob('a.pdf'));
    await pumpEventQueue();
    s.api.failNext = const ChannelFilesException(
      ChannelFilesErrorKind.quotaExceeded,
      status: 507,
    );

    await expectLater(
      _notifier(s.container).upload(_xfile('a.pdf'), folder: '/'),
      throwsA(
        isA<ChannelFilesException>().having(
          (e) => e.kind,
          'kind',
          ChannelFilesErrorKind.quotaExceeded,
        ),
      ),
    );
    expect(_state(s.container).entries, isEmpty);
  });

  test('an invalid file name never reaches the relay', () async {
    final s = _setup(uploader: (_) async => _blob('..'));
    await pumpEventQueue();

    await expectLater(
      _notifier(s.container).upload(_xfile('..'), folder: '/'),
      throwsA(isA<ChannelFilesException>()),
    );
    expect(s.api.calls, isEmpty);
  });

  test('createFolder adds an empty folder entry', () async {
    final s = _setup();
    await pumpEventQueue();

    await _notifier(s.container).createFolder('/contratos');

    expect(_state(s.container).entries['/contratos']?.folder, isTrue);
  });

  test('a path_exists refusal leaves the tree unchanged', () async {
    final s = _setup(entries: [_file('/a.pdf')]);
    await pumpEventQueue();
    s.api.failNext = const ChannelFilesException(
      ChannelFilesErrorKind.pathExists,
      status: 409,
    );

    await expectLater(
      _notifier(s.container).move('/a.pdf', '/b.pdf'),
      throwsA(isA<ChannelFilesException>()),
    );
    expect(_state(s.container).entries.keys, ['/a.pdf']);
  });

  test('moving a folder rewrites its children', () async {
    final s = _setup(entries: [_file('/a/one.txt'), _file('/ab/two.txt')]);
    await pumpEventQueue();

    await _notifier(s.container).move('/a', '/z');

    expect(
      _state(s.container).entries.keys,
      unorderedEquals(['/z/one.txt', '/ab/two.txt']),
    );
    expect(_state(s.container).entries['/z/one.txt']?.name, 'one.txt');
  });

  test('deleting a folder removes everything under it', () async {
    final s = _setup(entries: [_file('/a/one.txt'), _file('/ab.txt')]);
    await pumpEventQueue();

    await _notifier(s.container).delete('/a');

    expect(_state(s.container).entries.keys, ['/ab.txt']);
  });

  test('a forbidden write re-reads the settings', () async {
    final s = _setup();
    await pumpEventQueue();
    s.api.settingsValue = const ChannelFileSettings(filesWrite: 'admins');
    s.api.failNext = const ChannelFilesException(
      ChannelFilesErrorKind.forbidden,
      status: 403,
    );

    await expectLater(
      _notifier(s.container).createFolder('/x'),
      throwsA(isA<ChannelFilesException>()),
    );
    await pumpEventQueue();

    expect(_state(s.container).settings?.filesWrite, 'admins');
  });

  test(
    'switching knowledge updates settings and re-reads index states',
    () async {
      final s = _setup(entries: [_file('/a.pdf')]);
      await pumpEventQueue();
      final readsBefore = s.api.listPrefixes.length;

      await _notifier(s.container).updateSettings(knowledge: true);
      await pumpEventQueue();

      expect(_state(s.container).settings?.knowledge, isTrue);
      expect(s.api.calls, contains('settings null true'));
      expect(s.api.listPrefixes.length, readsBefore + 1);
    },
  );

  group('live updates', () {
    test('a state change updates the known file in place', () async {
      final s = _setup(entries: [_file('/a.pdf')]);
      await pumpEventQueue();
      final reads = s.api.listPrefixes.length;

      s.session.onEvent!(
        fileEvent(_channel, '/a.pdf', sha: 'aa', state: 'indexed'),
      );

      expect(
        _state(s.container).entries['/a.pdf']?.indexState,
        FileIndexState.indexed,
      );
      expect(s.api.listPrefixes.length, reads);
    });

    test('a new entry comes from the event content, without a read', () async {
      final s = _setup(entries: [_file('/a.pdf')]);
      await pumpEventQueue();
      final reads = s.api.listPrefixes.length;

      s.session.onEvent!(
        fileEvent(
          _channel,
          '/docs/b.pdf',
          sha: 'cc',
          state: 'pending',
          entry: {
            'path': '/docs/b.pdf',
            'name': 'b.pdf',
            'folder': false,
            'sha256': 'cc',
            'size': 5,
            'mime': 'application/pdf',
            'uploaded_by': 'AB',
            'created_at': '2026-12-01T10:00:00Z',
            'updated_at': '2026-12-01T10:00:00Z',
            'index_state': 'pending',
          },
        ),
      );
      s.session.onEvent!(
        fileEvent(
          _channel,
          '/empty',
          folder: true,
          state: 'off',
          entry: {
            'path': '/empty',
            'name': 'empty',
            'folder': true,
            'sha256': null,
            'size': 0,
            'mime': null,
            'uploaded_by': 'ab',
            'created_at': '2026-12-01T10:00:00Z',
            'updated_at': '2026-12-01T10:00:00Z',
            'index_state': 'off',
          },
        ),
      );

      final entries = _state(s.container).entries;
      expect(entries['/docs/b.pdf']?.uploadedBy, 'ab');
      expect(entries['/docs/b.pdf']?.indexState, FileIndexState.pending);
      expect(entries['/docs/b.pdf']?.updatedAt, DateTime.utc(2026, 12, 1, 10));
      expect(entries['/empty']?.folder, isTrue);
      expect(s.api.listPrefixes.length, reads);
    });

    test('a tombstone removes the file', () async {
      final s = _setup(entries: [_file('/a.pdf')]);
      await pumpEventQueue();

      s.session.onEvent!(fileEvent(_channel, '/a.pdf', deleted: true));

      expect(_state(s.container).entries, isEmpty);
    });

    test('a new file without readable content reads the tree again', () async {
      final s = _setup(entries: [_file('/a.pdf')]);
      await pumpEventQueue();
      s.api.entries.add(_file('/b.pdf', sha: 'cc'));

      s.session.onEvent!(
        fileEvent(_channel, '/b.pdf', sha: 'cc', state: 'pending'),
      );
      await pumpEventQueue();

      expect(
        _state(s.container).entries.keys,
        containsAll(['/a.pdf', '/b.pdf']),
      );
    });

    test('a new version of a known path reads it again', () async {
      final s = _setup(entries: [_file('/a.pdf')]);
      await pumpEventQueue();
      s.api.entries
        ..clear()
        ..add(_file('/a.pdf', sha: 'dd'));

      s.session.onEvent!(
        fileEvent(_channel, '/a.pdf', sha: 'dd', state: 'pending'),
      );
      await pumpEventQueue();

      expect(_state(s.container).entries['/a.pdf']?.sha256, 'dd');
    });

    test('events for another channel are ignored', () async {
      final s = _setup(entries: [_file('/a.pdf')]);
      await pumpEventQueue();

      s.session.onEvent!(fileEvent('other', '/a.pdf', deleted: true));

      expect(_state(s.container).entries.keys, ['/a.pdf']);
    });
  });
}
