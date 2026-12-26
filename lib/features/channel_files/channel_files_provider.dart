import 'dart:async';
import 'dart:convert';

import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:image_picker/image_picker.dart' show XFile;

import '../../shared/relay/relay.dart';
import 'channel_file_models.dart';
import 'channel_file_paths.dart';
import 'channel_files_api.dart';

/// Opens the system document picker; null when the person cancels.
typedef ChannelFilePicker = Future<XFile?> Function();

/// Uploads a picked file's bytes as a media blob (`PUT /media/upload`).
typedef ChannelFileBlobUploader = Future<BlobDescriptor> Function(XFile file);

final channelFilePickerProvider = Provider<ChannelFilePicker>(
  (ref) => ref.read(mediaUploadServiceProvider).pickAttachmentFile,
);

final channelFileBlobUploaderProvider = Provider<ChannelFileBlobUploader>(
  (ref) =>
      (file) => ref.read(mediaUploadServiceProvider).uploadFile(file),
);

/// What the Files screen shows for one channel.
class ChannelFilesState {
  const ChannelFilesState({
    this.entries = const {},
    this.loading = true,
    this.error,
    this.settings,
    this.uploading = 0,
  });

  /// Every entry read so far, by path.
  final Map<String, ChannelFileEntry> entries;

  /// Whether the first read is still running.
  final bool loading;

  /// Why the first read failed, when it did.
  final ChannelFilesException? error;

  /// Null until read; the controls it gates stay hidden meanwhile.
  final ChannelFileSettings? settings;

  /// Uploads in flight.
  final int uploading;

  ChannelFilesState copyWith({
    Map<String, ChannelFileEntry>? entries,
    bool? loading,
    Object? error = _keep,
    ChannelFileSettings? settings,
    int? uploading,
  }) => ChannelFilesState(
    entries: entries ?? this.entries,
    loading: loading ?? this.loading,
    error: identical(error, _keep)
        ? this.error
        : error as ChannelFilesException?,
    settings: settings ?? this.settings,
    uploading: uploading ?? this.uploading,
  );
}

const Object _keep = Object();

/// MIME types for the extensions people upload most, used when the blob
/// upload could only say `application/octet-stream`.
const _mimeByExtension = {
  'pdf': 'application/pdf',
  'txt': 'text/plain',
  'md': 'text/markdown',
  'csv': 'text/csv',
  'json': 'application/json',
  'docx':
      'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
  'xlsx': 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
  'pptx':
      'application/vnd.openxmlformats-officedocument.presentationml.presentation',
  'png': 'image/png',
  'jpg': 'image/jpeg',
  'jpeg': 'image/jpeg',
  'gif': 'image/gif',
  'webp': 'image/webp',
  'mp4': 'video/mp4',
};

/// The MIME type to record for [name], preferring a specific [blobType].
String mimeForUpload(String blobType, String name) {
  final type = blobType.trim().toLowerCase();
  if (type.isNotEmpty && type != 'application/octet-stream') return type;
  final dot = name.lastIndexOf('.');
  final extension = dot < 0 ? '' : name.substring(dot + 1).toLowerCase();
  return _mimeByExtension[extension] ?? 'application/octet-stream';
}

/// Keeps one channel's file tree and its settings, and applies live changes.
///
/// The relay announces each change with a kind 30624 event but does not
/// store them, so the tree is read over HTTP on open and again each time the
/// live stream comes back after a reconnect; the events keep it current in
/// between, so nothing polls.
class ChannelFilesNotifier extends Notifier<ChannelFilesState> {
  ChannelFilesNotifier(this.channelId);

  final String channelId;
  void Function()? _unsubscribe;
  final _loadedPrefixes = <String>{};
  final _reloading = <String>{};
  final _reloadAgain = <String>{};

  /// Live events that arrived while a full read was in flight; replayed over
  /// its answer, which may predate them.
  List<NostrEvent>? _heldDuringRefresh;
  int _refreshesInFlight = 0;

  /// Readiness reports from the live stream; every one after the first
  /// means it came back after a gap whose events are lost.
  int _streamReadies = 0;

  ChannelFilesApi get _api => ref.read(channelFilesApiProvider);

  @override
  ChannelFilesState build() {
    ref.watch(channelFilesApiProvider);
    _loadedPrefixes.clear();
    _heldDuringRefresh = null;
    _refreshesInFlight = 0;
    _streamReadies = 0;
    ref.onDispose(() {
      _unsubscribe?.call();
      _unsubscribe = null;
    });
    scheduleMicrotask(() {
      if (ref.mounted) unawaited(_start());
    });
    return const ChannelFilesState();
  }

  Future<void> _start() async {
    unawaited(_subscribe());
    unawaited(_loadSettings());
    await refresh();
  }

  Future<void> _subscribe() async {
    try {
      final unsubscribe = await ref
          .read(relaySessionProvider.notifier)
          .subscribeWithStatus(
            NostrFilter(
              kinds: const [channelFileEventKind],
              tags: {
                '#h': [channelId],
              },
              limit: 0,
            ),
            _onFileEvent,
            // Nothing is stored to resume from; only live events count.
            resumeSince: false,
            onStatusChanged: (status) {
              if (status != RelaySubscriptionStatus.ready || !ref.mounted) {
                return;
              }
              // The first readiness is the open, read by [_start].
              if (++_streamReadies > 1) unawaited(refresh());
            },
          );
      if (!ref.mounted) {
        unsubscribe();
        return;
      }
      _unsubscribe = unsubscribe;
    } catch (_) {
      // Without the live stream the screen still works; a refresh reads the
      // tree again.
    }
  }

  Future<void> _loadSettings() async {
    try {
      final settings = await _api.settings(channelId);
      if (ref.mounted) state = state.copyWith(settings: settings);
    } catch (_) {
      // Controls that depend on settings stay at their strict default.
    }
  }

  /// Reads the whole tree again (the listing is recursive).
  Future<void> refresh() async {
    final held = _heldDuringRefresh ??= [];
    _refreshesInFlight++;
    try {
      final listed = await _api.list(channelId);
      if (!ref.mounted) return;
      _loadedPrefixes
        ..clear()
        ..add(channelFilesRoot);
      final entries = {for (final entry in listed) entry.path: entry};
      for (final event in held) {
        _applyFileEvent(entries, event);
      }
      state = state.copyWith(entries: entries, loading: false, error: null);
    } on ChannelFilesException catch (error) {
      if (ref.mounted) state = state.copyWith(loading: false, error: error);
    } catch (_) {
      if (ref.mounted) {
        state = state.copyWith(
          loading: false,
          error: const ChannelFilesException(ChannelFilesErrorKind.other),
        );
      }
    } finally {
      if (_refreshesInFlight > 0 && --_refreshesInFlight == 0) {
        _heldDuringRefresh = null;
      }
    }
  }

  /// Reads [folder] when the listing is not recursive and it was not read.
  Future<void> loadFolder(String folder) async {
    if (_loadedPrefixes.contains(folder) ||
        _loadedPrefixes.contains(channelFilesRoot)) {
      return;
    }
    await _reload(folder);
  }

  Future<void> _reload(String prefix) async {
    if (!_reloading.add(prefix)) {
      _reloadAgain.add(prefix);
      return;
    }
    try {
      final entries = await _api.list(channelId, prefix: prefix);
      if (!ref.mounted) return;
      final merged = {
        for (final entry in state.entries.values)
          if (!isPathUnder(entry.path, prefix)) entry.path: entry,
        for (final entry in entries) entry.path: entry,
      };
      _loadedPrefixes.add(prefix);
      state = state.copyWith(entries: merged);
    } catch (_) {
      // Live updates and the next refresh reconcile a missed read.
    } finally {
      _reloading.remove(prefix);
      if (_reloadAgain.remove(prefix) && ref.mounted) {
        unawaited(_reload(prefix));
      }
    }
  }

  void _onFileEvent(NostrEvent event) {
    if (event.kind != channelFileEventKind || !ref.mounted) return;
    final held = _heldDuringRefresh;
    if (held != null) held.add(event);
    final entries = Map<String, ChannelFileEntry>.of(state.entries);
    final reloadFrom = _applyFileEvent(entries, event);
    if (reloadFrom == null) {
      state = state.copyWith(entries: entries);
    } else {
      unawaited(_reload(reloadFrom));
    }
  }

  /// Applies one kind 30624 event to [entries]. Returns the folder to read
  /// again when the event says something changed but not what.
  String? _applyFileEvent(
    Map<String, ChannelFileEntry> entries,
    NostrEvent event,
  ) {
    String? tag(String name) {
      for (final t in event.tags) {
        if (t.length >= 2 && t[0] == name) return t[1];
      }
      return null;
    }

    if (tag('h') != channelId) return null;
    final d = tag('d');
    final prefix = '$channelId:';
    if (d == null || !d.startsWith(prefix)) return null;
    final path = d.substring(prefix.length);

    // A tombstone: deleted, moved away or replaced.
    if (tag('deleted') == 'true' ||
        event.tags.any((t) => t.length == 1 && t[0] == 'deleted')) {
      entries.remove(path);
      return null;
    }

    // The content is the entry, as the listing serves it.
    final entry = _entryOf(event.content);
    if (entry != null && entry.path == path) {
      entries[path] = entry;
      return null;
    }

    final known = entries[path];
    final sha = tag('x');
    if (known != null && (sha == null || sha == known.sha256)) {
      entries[path] = known.copyWith(
        size: int.tryParse(tag('size') ?? ''),
        mime: tag('m'),
        indexState: tag('state') == null
            ? null
            : FileIndexState.parse(tag('state')),
      );
      return null;
    }

    // Without a readable entry, read the nearest folder already loaded.
    var folder = parentOfPath(path);
    while (folder != channelFilesRoot && !_loadedPrefixes.contains(folder)) {
      folder = parentOfPath(folder);
    }
    return folder;
  }

  static ChannelFileEntry? _entryOf(String content) {
    if (content.isEmpty) return null;
    try {
      final decoded = jsonDecode(content);
      if (decoded is! Map<String, dynamic> || decoded['path'] is! String) {
        return null;
      }
      return ChannelFileEntry.fromJson(decoded);
    } catch (_) {
      // Not an entry this client can read; the caller falls back.
      return null;
    }
  }

  /// Uploads [file] into [folder] and returns the new entry.
  Future<ChannelFileEntry> upload(XFile file, {required String folder}) async {
    state = state.copyWith(uploading: state.uploading + 1);
    try {
      final BlobDescriptor blob;
      try {
        blob = await ref.read(channelFileBlobUploaderProvider)(file);
      } on ChannelFilesException {
        rethrow;
      } catch (error) {
        throw ChannelFilesException.fromUploadError(error) ?? error;
      }
      final name = normalizePath(blob.filename ?? file.name);
      final path = joinPath(folder, name);
      final invalid = validatePath(path);
      if (invalid != null) {
        throw const ChannelFilesException(ChannelFilesErrorKind.invalidPath);
      }
      final entry = await _guard(
        () => _api.putFile(
          channelId,
          path: path,
          sha256: blob.sha256,
          size: blob.size,
          mime: mimeForUpload(blob.type, name),
          name: name,
        ),
      );
      if (ref.mounted) {
        state = state.copyWith(entries: {...state.entries, entry.path: entry});
      }
      return entry;
    } finally {
      if (ref.mounted) {
        state = state.copyWith(uploading: state.uploading - 1);
      }
    }
  }

  Future<ChannelFileEntry> createFolder(String path) async {
    final entry = await _guard(() => _api.createFolder(channelId, path));
    if (ref.mounted) {
      state = state.copyWith(entries: {...state.entries, entry.path: entry});
    }
    return entry;
  }

  /// Renames or moves [from] (a file, or a folder with its children) to [to].
  Future<void> move(String from, String to) async {
    await _guard(() => _api.move(channelId, from: from, to: to));
    if (!ref.mounted) return;
    final moved = <String, ChannelFileEntry>{};
    for (final entry in state.entries.values) {
      if (isPathUnder(entry.path, from) && from != channelFilesRoot) {
        final next = '$to${entry.path.substring(from.length)}';
        moved[next] = entry.copyWith(path: next, name: nameOfPath(next));
      } else {
        moved[entry.path] = entry;
      }
    }
    state = state.copyWith(entries: moved);
  }

  Future<void> delete(String path) async {
    await _guard(() => _api.delete(channelId, path));
    if (!ref.mounted) return;
    state = state.copyWith(
      entries: {
        for (final entry in state.entries.values)
          if (!isPathUnder(entry.path, path)) entry.path: entry,
      },
    );
  }

  Future<void> updateSettings({String? filesWrite, bool? knowledge}) async {
    final next = await _guard(
      () => _api.updateSettings(
        channelId,
        filesWrite: filesWrite,
        knowledge: knowledge,
      ),
    );
    if (ref.mounted) state = state.copyWith(settings: next);
    // Turning knowledge on or off changes every file's index state.
    if (knowledge != null) unawaited(refresh());
  }

  /// Runs [call]; a refusal that says the person's rights changed also
  /// re-reads the settings so the controls catch up.
  Future<T> _guard<T>(Future<T> Function() call) async {
    try {
      return await call();
    } on ChannelFilesException catch (error) {
      if (error.kind == ChannelFilesErrorKind.forbidden) {
        unawaited(_loadSettings());
      }
      rethrow;
    }
  }
}

final channelFilesProvider = NotifierProvider.autoDispose
    .family<ChannelFilesNotifier, ChannelFilesState, String>(
      ChannelFilesNotifier.new,
    );
