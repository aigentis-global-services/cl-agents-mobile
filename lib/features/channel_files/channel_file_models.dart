import 'package:flutter/foundation.dart';

/// Event kind the relay publishes, signed by itself, for each change to a
/// channel's file tree (`KIND_CHANNEL_FILE`).
const channelFileEventKind = 30624;

/// Indexing state of one file, as the relay reports it.
enum FileIndexState {
  off,
  pending,
  indexing,
  indexed,
  failed,
  tooLarge,
  unsupported;

  /// Unknown values read as [off], so a newer relay never breaks the list.
  static FileIndexState parse(Object? value) => switch (value) {
    'pending' => pending,
    'indexing' => indexing,
    'indexed' => indexed,
    'failed' => failed,
    'too_large' => tooLarge,
    'unsupported' => unsupported,
    _ => off,
  };
}

DateTime? _readTime(Object? value) {
  if (value is num) {
    return DateTime.fromMillisecondsSinceEpoch(
      value.toInt() * 1000,
      isUtc: true,
    );
  }
  if (value is String) return DateTime.tryParse(value);
  return null;
}

/// One file or folder of a channel's file tree.
@immutable
class ChannelFileEntry {
  const ChannelFileEntry({
    required this.path,
    required this.name,
    this.folder = false,
    this.sha256 = '',
    this.size = 0,
    this.mime = '',
    this.uploadedBy = '',
    this.createdAt,
    this.updatedAt,
    this.indexState = FileIndexState.off,
    this.indexReason,
  });

  factory ChannelFileEntry.fromJson(Map<String, dynamic> json) {
    final path = json['path'] as String;
    return ChannelFileEntry(
      path: path,
      name: (json['name'] as String?) ?? nameOfPath(path),
      folder: json['folder'] as bool? ?? false,
      sha256: (json['sha256'] as String?) ?? '',
      size: (json['size'] as num?)?.toInt() ?? 0,
      mime: (json['mime'] as String?) ?? '',
      uploadedBy: ((json['uploaded_by'] as String?) ?? '').toLowerCase(),
      createdAt: _readTime(json['created_at']),
      updatedAt: _readTime(json['updated_at']),
      indexState: FileIndexState.parse(json['index_state']),
      indexReason: json['index_reason'] as String?,
    );
  }

  /// Absolute, normalized path; the identity of the entry within a channel.
  final String path;
  final String name;
  final bool folder;
  final String sha256;
  final int size;
  final String mime;

  /// Lowercase hex pubkey of the uploader.
  final String uploadedBy;
  final DateTime? createdAt;
  final DateTime? updatedAt;
  final FileIndexState indexState;
  final String? indexReason;

  ChannelFileEntry copyWith({
    String? path,
    String? name,
    String? sha256,
    int? size,
    String? mime,
    DateTime? updatedAt,
    FileIndexState? indexState,
    String? indexReason,
  }) => ChannelFileEntry(
    path: path ?? this.path,
    name: name ?? this.name,
    folder: folder,
    sha256: sha256 ?? this.sha256,
    size: size ?? this.size,
    mime: mime ?? this.mime,
    uploadedBy: uploadedBy,
    createdAt: createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
    indexState: indexState ?? this.indexState,
    indexReason: indexReason ?? this.indexReason,
  );
}

/// Who may write to a channel's files, and whether its files are searchable.
@immutable
class ChannelFileSettings {
  const ChannelFileSettings({
    this.filesWrite = 'members',
    this.knowledge = false,
  });

  factory ChannelFileSettings.fromJson(Map<String, dynamic> json) =>
      ChannelFileSettings(
        filesWrite: json['files_write'] == 'admins' ? 'admins' : 'members',
        knowledge: json['knowledge'] as bool? ?? false,
      );

  /// `members` (default) or `admins`.
  final String filesWrite;

  /// Whether the channel's agents may search its files ("Conocimiento activo").
  final bool knowledge;

  @override
  bool operator ==(Object other) =>
      other is ChannelFileSettings &&
      other.filesWrite == filesWrite &&
      other.knowledge == knowledge;

  @override
  int get hashCode => Object.hash(filesWrite, knowledge);
}

/// What the signed-in person may do in a channel's file area (ADR D84).
///
/// The relay enforces the same rules; this only decides which controls to
/// show, so a stale setting costs a refused request, never a leak.
@immutable
class ChannelFilePermissions {
  const ChannelFilePermissions({
    required this.role,
    required this.settings,
    required this.archived,
    required this.pubkey,
  });

  /// The person's channel role, or null while it is unknown.
  final String? role;

  /// Null until loaded; treated as the stricter `admins`.
  final ChannelFileSettings? settings;
  final bool archived;
  final String? pubkey;

  bool get isElevated => role == 'owner' || role == 'admin';

  /// Whether a member's own uploads are open to them (`files_write: members`).
  bool get _membersWrite =>
      role == 'member' && (settings?.filesWrite ?? 'admins') == 'members';

  /// Upload, new folder, rename and move.
  bool get canWrite => !archived && (isElevated || _membersWrite);

  /// Delete: any entry for owners and admins. A member deletes its own
  /// file, or a folder when it uploaded every entry in it; [tree] holds the
  /// entries read so far, and a folder with nothing of the member's in it
  /// stays closed to them.
  bool canDelete(
    ChannelFileEntry entry, {
    Iterable<ChannelFileEntry> tree = const [],
  }) {
    if (archived) return false;
    if (isElevated) return true;
    final me = pubkey?.toLowerCase();
    if (!_membersWrite || me == null) return false;
    if (!entry.folder) return entry.uploadedBy == me;
    final below = tree.where(
      (other) =>
          other.path == entry.path || other.path.startsWith('${entry.path}/'),
    );
    return below.isNotEmpty && below.every((other) => other.uploadedBy == me);
  }

  /// Knowledge switch and the write setting.
  bool get canManageSettings => !archived && isElevated;
}

enum ChannelFilesErrorKind {
  forbidden,
  notFound,
  pathExists,
  tooLarge,
  invalidPath,
  quotaExceeded,

  /// The blob is unknown to the relay, or was not uploaded by this person.
  invalidBlob,

  /// The size sent with the entry differs from the stored blob.
  sizeMismatch,

  /// A move or delete would touch more entries than the relay allows.
  tooManyEntries,
  other,
}

/// A refused or failed channel-files request, from the relay's error envelope.
class ChannelFilesException implements Exception {
  const ChannelFilesException(this.kind, {this.status, this.detail});

  /// Classifies a relay answer by its status and error code.
  factory ChannelFilesException.fromResponse(
    int status,
    String? code, [
    String? detail,
  ]) {
    final kind = switch (code) {
      'forbidden' => ChannelFilesErrorKind.forbidden,
      'not_found' => ChannelFilesErrorKind.notFound,
      'path_exists' => ChannelFilesErrorKind.pathExists,
      'too_large' => ChannelFilesErrorKind.tooLarge,
      'invalid_path' => ChannelFilesErrorKind.invalidPath,
      'quota_exceeded' => ChannelFilesErrorKind.quotaExceeded,
      'invalid_blob' => ChannelFilesErrorKind.invalidBlob,
      'size_mismatch' => ChannelFilesErrorKind.sizeMismatch,
      'too_many_entries' => ChannelFilesErrorKind.tooManyEntries,
      // Admission refusals and 400s carry a message, not a code.
      _ => switch (status) {
        403 => ChannelFilesErrorKind.forbidden,
        404 => ChannelFilesErrorKind.notFound,
        409 => ChannelFilesErrorKind.pathExists,
        413 => ChannelFilesErrorKind.tooLarge,
        422 => ChannelFilesErrorKind.invalidPath,
        507 => ChannelFilesErrorKind.quotaExceeded,
        _ => ChannelFilesErrorKind.other,
      },
    };
    return ChannelFilesException(kind, status: status, detail: detail);
  }

  /// Reads the status out of the media upload's `upload failed (413): ...`.
  static ChannelFilesException? fromUploadError(Object error) {
    final match = RegExp(r'upload failed \((\d{3})\)').firstMatch('$error');
    if (match == null) return null;
    return ChannelFilesException.fromResponse(int.parse(match.group(1)!), null);
  }

  final ChannelFilesErrorKind kind;
  final int? status;
  final String? detail;

  /// Text for the person, never the raw server body.
  String get message => switch (kind) {
    ChannelFilesErrorKind.forbidden =>
      "You don't have permission to change this channel's files.",
    ChannelFilesErrorKind.notFound =>
      'This channel or file no longer exists, or you are not a member.',
    ChannelFilesErrorKind.pathExists =>
      'A file or folder with that name already exists.',
    ChannelFilesErrorKind.tooLarge =>
      'That file is larger than the limit for this community.',
    ChannelFilesErrorKind.invalidPath =>
      "That name isn't allowed. Avoid slashes and control characters, and keep it short.",
    ChannelFilesErrorKind.quotaExceeded =>
      "This channel's file storage is full. Delete files to free space.",
    ChannelFilesErrorKind.invalidBlob =>
      "The upload didn't reach the relay. Upload the file again.",
    ChannelFilesErrorKind.sizeMismatch =>
      "The upload didn't finish intact. Upload the file again.",
    ChannelFilesErrorKind.tooManyEntries =>
      'That folder holds too many files to change at once. Work on smaller folders inside it.',
    ChannelFilesErrorKind.other => "Couldn't complete that. Try again.",
  };

  @override
  String toString() => 'ChannelFilesException($kind, status: $status)';
}

/// The last segment of [path], or an empty string for the root.
String nameOfPath(String path) {
  final index = path.lastIndexOf('/');
  return index < 0 ? path : path.substring(index + 1);
}
