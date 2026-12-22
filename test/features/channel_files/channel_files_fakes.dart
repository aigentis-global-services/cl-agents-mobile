import 'dart:async';

import 'package:colmenis/features/channel_files/channel_file_models.dart';
import 'package:colmenis/features/channel_files/channel_file_paths.dart';
import 'package:colmenis/features/channel_files/channel_files_api.dart';
import 'package:colmenis/shared/relay/relay.dart';

/// An in-memory relay for the channel-files tests.
class FakeChannelFilesApi implements ChannelFilesApi {
  FakeChannelFilesApi({
    List<ChannelFileEntry> entries = const [],
    this.settingsValue = const ChannelFileSettings(),
  }) : entries = List.of(entries);

  final List<ChannelFileEntry> entries;
  ChannelFileSettings settingsValue;

  /// Thrown by the next mutating call, then cleared.
  ChannelFilesException? failNext;
  ChannelFilesException? failList;
  final calls = <String>[];
  final listPrefixes = <String>[];

  void _maybeFail() {
    final error = failNext;
    if (error != null) {
      failNext = null;
      throw error;
    }
  }

  @override
  Future<List<ChannelFileEntry>> list(
    String channelId, {
    String prefix = '/',
  }) async {
    listPrefixes.add(prefix);
    final error = failList;
    if (error != null) throw error;
    return entries.where((e) => isPathUnder(e.path, prefix)).toList();
  }

  @override
  Future<ChannelFileEntry> putFile(
    String channelId, {
    required String path,
    required String sha256,
    required int size,
    required String mime,
    required String name,
  }) async {
    calls.add('put $path $mime $size');
    _maybeFail();
    final entry = ChannelFileEntry(
      path: path,
      name: name,
      sha256: sha256,
      size: size,
      mime: mime,
    );
    entries
      ..removeWhere((e) => e.path == path)
      ..add(entry);
    return entry;
  }

  @override
  Future<ChannelFileEntry> createFolder(String channelId, String path) async {
    calls.add('folder $path');
    _maybeFail();
    final entry = ChannelFileEntry(
      path: path,
      name: nameOfPath(path),
      folder: true,
    );
    entries.add(entry);
    return entry;
  }

  @override
  Future<int> move(
    String channelId, {
    required String from,
    required String to,
  }) async {
    calls.add('move $from $to');
    _maybeFail();
    return 1;
  }

  @override
  Future<int> delete(String channelId, String path) async {
    calls.add('delete $path');
    _maybeFail();
    entries.removeWhere((e) => isPathUnder(e.path, path));
    return 1;
  }

  @override
  Future<Uri> downloadLocation(String channelId, String path) async {
    calls.add('download $path');
    _maybeFail();
    return Uri.parse('https://media.example/blob');
  }

  @override
  Future<ChannelFileSettings> settings(String channelId) async => settingsValue;

  @override
  Future<ChannelFileSettings> updateSettings(
    String channelId, {
    String? filesWrite,
    bool? knowledge,
  }) async {
    calls.add('settings $filesWrite $knowledge');
    _maybeFail();
    settingsValue = ChannelFileSettings(
      filesWrite: filesWrite ?? settingsValue.filesWrite,
      knowledge: knowledge ?? settingsValue.knowledge,
    );
    return settingsValue;
  }
}

/// A relay session that records subscriptions and lets a test push events.
class FakeFilesRelaySession extends RelaySessionNotifier {
  final filters = <NostrFilter>[];
  void Function(NostrEvent)? onEvent;
  int unsubscribed = 0;

  @override
  SessionState build() => const SessionState(status: SessionStatus.connected);

  @override
  Future<void Function()> subscribe(
    NostrFilter filter,
    void Function(NostrEvent) onEvent, {
    void Function(String message)? onClosed,
  }) async {
    filters.add(filter);
    this.onEvent = onEvent;
    return () => unsubscribed++;
  }
}

NostrEvent fileEvent(
  String channelId,
  String path, {
  String? sha,
  String? state,
  int? size,
  bool deleted = false,
}) => NostrEvent(
  id: 'evt-$path-${state ?? 'x'}',
  pubkey: 'relay',
  createdAt: 1,
  kind: channelFileEventKind,
  tags: [
    ['h', channelId],
    ['d', '$channelId:$path'],
    if (sha != null) ['x', sha],
    if (state != null) ['state', state],
    if (size != null) ['size', '$size'],
    if (deleted) ['deleted'],
  ],
  content: '',
  sig: '',
);
