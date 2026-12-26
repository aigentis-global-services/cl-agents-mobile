import 'dart:typed_data';

import 'package:colmenis/features/channel_files/channel_file_models.dart';
import 'package:colmenis/features/channel_files/channel_files_api.dart';
import 'package:colmenis/features/channel_files/channel_files_page.dart';
import 'package:colmenis/features/channel_files/channel_files_provider.dart';
import 'package:colmenis/features/channels/channel.dart';
import 'package:colmenis/features/channels/channel_management_provider.dart';
import 'package:colmenis/shared/relay/relay.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:image_picker/image_picker.dart' show XFile;

import 'channel_files_fakes.dart';

final _me = 'a1' * 32;

final _channel = Channel(
  id: 'chan-1',
  name: 'general',
  channelType: 'stream',
  visibility: 'private',
  description: '',
  createdBy: _me,
  createdAt: DateTime(2026),
  memberCount: 2,
  isMember: true,
);

ChannelFileEntry _file(
  String path, {
  String by = '',
  FileIndexState state = FileIndexState.off,
  String? reason,
}) => ChannelFileEntry(
  path: path,
  name: path.split('/').last,
  size: 2048,
  uploadedBy: by,
  indexState: state,
  indexReason: reason,
);

class _Harness {
  _Harness({
    required this.role,
    List<ChannelFileEntry> entries = const [],
    ChannelFileSettings settings = const ChannelFileSettings(),
    Channel? channel,
    this.supported = true,
  }) : api = FakeChannelFilesApi(entries: entries, settingsValue: settings),
       channel = channel ?? _channel;

  final String role;
  final bool supported;
  final Channel channel;
  final FakeChannelFilesApi api;
  XFile? picked;

  Future<void> pump(WidgetTester tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          channelFilesApiProvider.overrideWithValue(api),
          channelFilesSupportedProvider.overrideWith((ref) async => supported),
          relaySessionProvider.overrideWith(FakeFilesRelaySession.new),
          currentPubkeyProvider.overrideWithValue(_me),
          channelMembersProvider(channel.id).overrideWith(
            (ref) async => [
              ChannelMember(pubkey: _me, role: role, joinedAt: DateTime(2026)),
            ],
          ),
          channelFilePickerProvider.overrideWithValue(() async => picked),
          channelFileBlobUploaderProvider.overrideWithValue(
            (file) async => BlobDescriptor(
              url: 'https://relay/media/x',
              sha256: 'bb' * 32,
              size: 9,
              type: 'application/pdf',
              uploaded: 1,
              filename: 'plan.pdf',
            ),
          ),
        ],
        child: MaterialApp(home: ChannelFilesPage(channel: channel)),
      ),
    );
    await tester.pumpAndSettle();
  }
}

void main() {
  testWidgets('a relay without channel files says so instead of listing', (
    tester,
  ) async {
    final h = _Harness(
      role: 'owner',
      entries: [_file('/b.pdf')],
      supported: false,
    );
    await h.pump(tester);

    expect(
      find.byKey(const ValueKey('channel-files-unsupported')),
      findsOneWidget,
    );
    expect(find.text('b.pdf'), findsNothing);
    expect(find.byKey(const ValueKey('channel-files-upload')), findsNothing);
  });

  testWidgets('lists the root with folders first and opens a folder', (
    tester,
  ) async {
    final h = _Harness(
      role: 'member',
      entries: [_file('/b.pdf'), _file('/docs/a.pdf')],
    );
    await h.pump(tester);

    expect(find.text('docs'), findsOneWidget);
    expect(find.text('b.pdf'), findsOneWidget);
    expect(find.text('a.pdf'), findsNothing);

    await tester.tap(find.text('docs'));
    await tester.pumpAndSettle();

    expect(find.text('a.pdf'), findsOneWidget);
    expect(find.text('b.pdf'), findsNothing);
    expect(
      find.byKey(const ValueKey('channel-files-crumb-/docs')),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const ValueKey('channel-files-crumb-/')));
    await tester.pumpAndSettle();
    expect(find.text('b.pdf'), findsOneWidget);
  });

  testWidgets('the system back gesture goes up one folder first', (
    tester,
  ) async {
    final h = _Harness(role: 'member', entries: [_file('/docs/a.pdf')]);
    await h.pump(tester);
    await tester.tap(find.text('docs'));
    await tester.pumpAndSettle();

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    expect(find.text('docs'), findsOneWidget);
    expect(find.text('a.pdf'), findsNothing);
  });

  testWidgets('shows the empty state', (tester) async {
    final h = _Harness(role: 'member');
    await h.pump(tester);

    expect(find.byKey(const ValueKey('channel-files-empty')), findsOneWidget);
  });

  testWidgets('shows index badges and the knowledge indicator when on', (
    tester,
  ) async {
    final h = _Harness(
      role: 'member',
      settings: const ChannelFileSettings(knowledge: true),
      entries: [
        _file('/a.pdf', state: FileIndexState.indexed),
        _file('/b.pdf', state: FileIndexState.failed, reason: 'password'),
        _file('/c.pdf', state: FileIndexState.pending),
      ],
    );
    await h.pump(tester);

    expect(find.text(knowledgeActiveLabel), findsOneWidget);
    expect(find.text('Indexed'), findsOneWidget);
    expect(find.text('Failed'), findsOneWidget);
    expect(find.text('Pending'), findsOneWidget);
  });

  testWidgets('hides badges and the indicator when knowledge is off', (
    tester,
  ) async {
    final h = _Harness(
      role: 'member',
      entries: [_file('/a.pdf', state: FileIndexState.indexed)],
    );
    await h.pump(tester);

    expect(find.text(knowledgeActiveLabel), findsNothing);
    expect(find.text('Indexed'), findsNothing);
  });

  testWidgets('a guest is read-only but can still download', (tester) async {
    final h = _Harness(
      role: 'guest',
      entries: [_file('/a.pdf', by: _me)],
    );
    await h.pump(tester);

    expect(find.byKey(const ValueKey('channel-files-upload')), findsNothing);
    expect(
      find.byKey(const ValueKey('channel-files-new-folder')),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey('channel-files-read-only')),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const ValueKey('channel-file-menu-/a.pdf')));
    await tester.pumpAndSettle();
    expect(find.text('Download / open'), findsOneWidget);
    expect(find.text('Delete'), findsNothing);
    expect(find.text('Rename or move'), findsNothing);
  });

  testWidgets('members cannot write when files_write is admins', (
    tester,
  ) async {
    final h = _Harness(
      role: 'member',
      settings: const ChannelFileSettings(filesWrite: 'admins'),
    );
    await h.pump(tester);

    expect(find.byKey(const ValueKey('channel-files-upload')), findsNothing);
  });

  testWidgets('a member deletes only their own files', (tester) async {
    final h = _Harness(
      role: 'member',
      entries: [
        _file('/mine.pdf', by: _me),
        _file('/theirs.pdf', by: 'b2' * 32),
      ],
    );
    await h.pump(tester);

    await tester.tap(
      find.byKey(const ValueKey('channel-file-menu-/theirs.pdf')),
    );
    await tester.pumpAndSettle();
    expect(find.text('Delete'), findsNothing);
    await tester.tapAt(Offset.zero);
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('channel-file-menu-/mine.pdf')));
    await tester.pumpAndSettle();
    expect(find.text('Delete'), findsOneWidget);
  });

  testWidgets('delete asks for confirmation before calling the relay', (
    tester,
  ) async {
    final h = _Harness(role: 'owner', entries: [_file('/a.pdf')]);
    await h.pump(tester);

    await tester.tap(find.byKey(const ValueKey('channel-file-menu-/a.pdf')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(h.api.calls, isEmpty);

    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(h.api.calls, isEmpty);

    await tester.tap(find.byKey(const ValueKey('channel-file-menu-/a.pdf')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await tester.pumpAndSettle();

    expect(h.api.calls, ['delete /a.pdf']);
    expect(find.text('a.pdf'), findsNothing);
  });

  testWidgets('new folder creates it in the current folder', (tester) async {
    final h = _Harness(role: 'owner', entries: [_file('/docs/a.pdf')]);
    await h.pump(tester);
    await tester.tap(find.text('docs'));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('channel-files-new-folder')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('channel-files-prompt-field')),
      '2026',
    );
    await tester.tap(
      find.byKey(const ValueKey('channel-files-prompt-confirm')),
    );
    await tester.pumpAndSettle();

    expect(h.api.calls, ['folder /docs/2026']);
    expect(find.text('2026'), findsOneWidget);
  });

  testWidgets('a name with a slash is refused before any request', (
    tester,
  ) async {
    final h = _Harness(role: 'owner');
    await h.pump(tester);

    await tester.tap(find.byKey(const ValueKey('channel-files-new-folder')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('channel-files-prompt-field')),
      'a/b',
    );
    await tester.tap(
      find.byKey(const ValueKey('channel-files-prompt-confirm')),
    );
    await tester.pumpAndSettle();

    expect(find.text("A name can't contain a slash."), findsOneWidget);
    expect(h.api.calls, isEmpty);
  });

  testWidgets('rename or move sends the new path', (tester) async {
    final h = _Harness(role: 'owner', entries: [_file('/a.pdf')]);
    await h.pump(tester);

    await tester.tap(find.byKey(const ValueKey('channel-file-menu-/a.pdf')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Rename or move'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('channel-files-prompt-field')),
      '/docs/b.pdf',
    );
    await tester.tap(
      find.byKey(const ValueKey('channel-files-prompt-confirm')),
    );
    await tester.pumpAndSettle();

    expect(h.api.calls, ['move /a.pdf /docs/b.pdf']);
    expect(find.text('docs'), findsOneWidget);
  });

  testWidgets('upload picks a file, uploads the blob and lists the entry', (
    tester,
  ) async {
    final h = _Harness(role: 'member')
      ..picked = XFile.fromData(Uint8List.fromList([1, 2]), name: 'plan.pdf');
    await h.pump(tester);

    await tester.tap(find.byKey(const ValueKey('channel-files-upload')));
    await tester.pumpAndSettle();

    expect(h.api.calls, ['put /plan.pdf application/pdf 9']);
    expect(find.text('plan.pdf'), findsOneWidget);
  });

  testWidgets('admins switch knowledge on and change who can upload', (
    tester,
  ) async {
    final h = _Harness(role: 'admin');
    await h.pump(tester);

    await tester.tap(
      find.byKey(const ValueKey('channel-files-knowledge-switch')),
    );
    await tester.pumpAndSettle();

    expect(h.api.calls, ['settings null true']);
    expect(find.text(knowledgeActiveLabel), findsOneWidget);
  });

  testWidgets('members do not see the knowledge switch', (tester) async {
    final h = _Harness(role: 'member');
    await h.pump(tester);

    expect(find.byKey(const ValueKey('channel-files-settings')), findsNothing);
  });

  testWidgets('an archived channel is read-only even for owners', (
    tester,
  ) async {
    final h = _Harness(
      role: 'owner',
      entries: [_file('/a.pdf')],
      channel: Channel(
        id: 'chan-1',
        name: 'general',
        channelType: 'stream',
        visibility: 'private',
        description: '',
        createdBy: _me,
        createdAt: DateTime(2026),
        memberCount: 2,
        isMember: true,
        archivedAt: DateTime(2026, 2),
      ),
    );
    await h.pump(tester);

    expect(find.byKey(const ValueKey('channel-files-upload')), findsNothing);
    expect(
      find.byKey(const ValueKey('channel-files-read-only')),
      findsOneWidget,
    );
  });

  testWidgets('a channel the caller is not in shows the not-found message', (
    tester,
  ) async {
    final h = _Harness(role: 'member');
    h.api.failList = const ChannelFilesException(
      ChannelFilesErrorKind.notFound,
      status: 404,
    );
    await h.pump(tester);

    expect(find.byKey(const ValueKey('channel-files-error')), findsOneWidget);
    expect(find.text('Retry'), findsNothing);
  });
}
