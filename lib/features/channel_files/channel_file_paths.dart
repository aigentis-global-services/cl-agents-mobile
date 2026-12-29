import 'dart:convert';

import 'package:unorm_dart/unorm_dart.dart' as unorm;

import '../../l10n/app_localizations_en.dart';
import '../../shared/l10n/l10n.dart';
import 'channel_file_models.dart';

const channelFilesRoot = '/';
const _maxPathBytes = 512;
const _maxSegmentBytes = 255;

final _controlCharacters = RegExp(r'[\x00-\x1F\x7F-\x9F]');

/// The folder that holds [path]; the root holds itself.
String parentOfPath(String path) {
  final index = path.lastIndexOf('/');
  return index <= 0 ? channelFilesRoot : path.substring(0, index);
}

/// [name] inside [folder], with no validation.
String joinPath(String folder, String name) =>
    folder == channelFilesRoot ? '/$name' : '$folder/$name';

/// Whether [path] is [folder] itself or lies below it.
bool isPathUnder(String path, String folder) =>
    folder == channelFilesRoot || path == folder || path.startsWith('$folder/');

/// Why [name] cannot be one path segment, or null when it can.
String? validateSegment(String name, [AppLocalizations? l10n]) {
  final l = l10n ?? AppLocalizationsEn();
  if (name.trim().isEmpty) return l.channelFilesNameRequired;
  if (name == '.' || name == '..') return l.channelFilesNameNotAllowed;
  if (name.contains('/')) return l.channelFilesNameSlash;
  if (_controlCharacters.hasMatch(name)) {
    return l.channelFilesNameControl;
  }
  if (utf8.encode(name).length > _maxSegmentBytes) {
    return l.channelFilesNameTooLong;
  }
  return null;
}

/// Why [path] is not a valid channel file path, or null when it is.
///
/// Mirrors the relay's rules: absolute, `/`-separated, at most 512 bytes,
/// segments of at most 255 bytes, no `.` or `..`, no control characters.
/// The relay stays the authority.
String? validatePath(String path, [AppLocalizations? l10n]) {
  final l = l10n ?? AppLocalizationsEn();
  if (!path.startsWith('/') || path == channelFilesRoot) {
    return l.channelFilesPathSlash;
  }
  if (utf8.encode(path).length > _maxPathBytes) {
    return l.channelFilesPathTooLong;
  }
  for (final segment in path.substring(1).split('/')) {
    final problem = validateSegment(segment, l);
    if (problem != null) return problem;
  }
  return null;
}

/// NFC form of [path], as the relay compares paths.
String normalizePath(String path) => unorm.nfc(path.trim());

/// One step of the breadcrumb trail.
typedef Breadcrumb = ({String label, String path});

/// The root and each folder down to [folder].
List<Breadcrumb> breadcrumbsFor(String folder, {String rootLabel = 'Files'}) {
  final crumbs = <Breadcrumb>[(label: rootLabel, path: channelFilesRoot)];
  if (folder == channelFilesRoot) return crumbs;
  var current = '';
  for (final segment in folder.substring(1).split('/')) {
    current = '$current/$segment';
    crumbs.add((label: segment, path: current));
  }
  return crumbs;
}

/// The entries directly inside [folder]: folders first, then files, each by
/// name. A folder that only exists as the parent of deeper paths is implied.
List<ChannelFileEntry> childrenOf(
  Iterable<ChannelFileEntry> entries,
  String folder,
) {
  final base = folder == channelFilesRoot ? '/' : '$folder/';
  final children = <String, ChannelFileEntry>{};
  for (final entry in entries) {
    if (!entry.path.startsWith(base) || entry.path.length == base.length) {
      continue;
    }
    final rest = entry.path.substring(base.length);
    final slash = rest.indexOf('/');
    if (slash < 0) {
      children[entry.path] = entry;
    } else {
      final childPath = '$base${rest.substring(0, slash)}';
      children.putIfAbsent(
        childPath,
        () => ChannelFileEntry(
          path: childPath,
          name: rest.substring(0, slash),
          folder: true,
        ),
      );
    }
  }
  final sorted = children.values.toList()
    ..sort((a, b) {
      if (a.folder != b.folder) return a.folder ? -1 : 1;
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
  return sorted;
}

/// A short size such as `1.4 MB`.
String formatFileSize(int bytes) {
  if (bytes < 1024) return '$bytes B';
  const units = ['KB', 'MB', 'GB', 'TB'];
  var value = bytes / 1024;
  var unit = 0;
  while (value >= 1024 && unit < units.length - 1) {
    value /= 1024;
    unit++;
  }
  return '${value.toStringAsFixed(value < 10 ? 1 : 0)} ${units[unit]}';
}
