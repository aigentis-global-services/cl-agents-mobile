import 'package:colmenis/features/channel_files/channel_file_models.dart';
import 'package:colmenis/features/channel_files/channel_file_paths.dart';
import 'package:flutter_test/flutter_test.dart';

ChannelFileEntry _file(String path) =>
    ChannelFileEntry(path: path, name: nameOfPath(path));

void main() {
  group('paths', () {
    test('parent and join', () {
      expect(parentOfPath('/a/b.txt'), '/a');
      expect(parentOfPath('/a'), '/');
      expect(parentOfPath('/'), '/');
      expect(joinPath('/', 'a'), '/a');
      expect(joinPath('/a', 'b.txt'), '/a/b.txt');
    });

    test('isPathUnder matches whole segments only', () {
      expect(isPathUnder('/a/b', '/a'), isTrue);
      expect(isPathUnder('/a', '/a'), isTrue);
      expect(isPathUnder('/ab', '/a'), isFalse);
      expect(isPathUnder('/anything', '/'), isTrue);
    });

    test('validatePath follows the relay rules', () {
      expect(validatePath('/contratos/2026/acme.pdf'), isNull);
      expect(validatePath('relative/path'), isNotNull);
      expect(validatePath('/'), isNotNull);
      expect(validatePath('/a/../b'), isNotNull);
      expect(validatePath('/a/./b'), isNotNull);
      expect(validatePath('/a//b'), isNotNull);
      expect(validatePath('/a/b\u0000c'), isNotNull);
      expect(validatePath('/${'x' * 256}'), isNotNull);
      expect(
        validatePath('/${List.filled(10, 'y' * 100).join('/')}'),
        isNotNull,
      );
    });

    test('validateSegment rejects slashes and blanks', () {
      expect(validateSegment('Reports'), isNull);
      expect(validateSegment('  '), isNotNull);
      expect(validateSegment('a/b'), isNotNull);
      expect(validateSegment('..'), isNotNull);
    });

    test('normalizePath composes to NFC', () {
      expect(normalizePath('/café'), '/café');
    });

    test('breadcrumbs lead from the root to the folder', () {
      expect(breadcrumbsFor('/a/b').map((crumb) => crumb.path), [
        '/',
        '/a',
        '/a/b',
      ]);
      expect(breadcrumbsFor('/').single.label, 'Files');
    });
  });

  group('childrenOf', () {
    test('lists direct children, folders first, implying folders', () {
      final children = childrenOf([
        _file('/z.txt'),
        _file('/a/one.txt'),
        _file('/a/deep/two.txt'),
        _file('/B.txt'),
        const ChannelFileEntry(path: '/empty', name: 'empty', folder: true),
      ], '/');

      expect(children.map((entry) => entry.path), [
        '/a',
        '/empty',
        '/B.txt',
        '/z.txt',
      ]);
      expect(children.first.folder, isTrue);
    });

    test('lists inside a folder only', () {
      final children = childrenOf([
        _file('/a/one.txt'),
        _file('/a/deep/two.txt'),
        _file('/ab/three.txt'),
      ], '/a');

      expect(children.map((entry) => entry.path), ['/a/deep', '/a/one.txt']);
    });
  });

  test('formatFileSize', () {
    expect(formatFileSize(12), '12 B');
    expect(formatFileSize(1536), '1.5 KB');
    expect(formatFileSize(5 * 1024 * 1024), '5.0 MB');
  });

  group('permissions', () {
    ChannelFilePermissions p(
      String? role, {
      String write = 'members',
      bool archived = false,
    }) => ChannelFilePermissions(
      role: role,
      settings: ChannelFileSettings(filesWrite: write),
      archived: archived,
      pubkey: 'me',
    );
    final mine = ChannelFileEntry(path: '/a', name: 'a', uploadedBy: 'me');
    final theirs = ChannelFileEntry(path: '/b', name: 'b', uploadedBy: 'you');

    test('owners and admins write and delete anything', () {
      for (final role in ['owner', 'admin']) {
        expect(p(role, write: 'admins').canWrite, isTrue);
        expect(p(role).canDelete(theirs), isTrue);
        expect(p(role).canManageSettings, isTrue);
      }
    });

    test('members follow files_write and delete only their own files', () {
      expect(p('member').canWrite, isTrue);
      expect(p('member').canDelete(mine), isTrue);
      expect(p('member').canDelete(theirs), isFalse);
      expect(p('member', write: 'admins').canWrite, isFalse);
      expect(p('member', write: 'admins').canDelete(mine), isFalse);
      expect(p('member').canManageSettings, isFalse);
    });

    test('members delete a folder only when everything in it is theirs', () {
      const folder = ChannelFileEntry(
        path: '/f',
        name: 'f',
        folder: true,
        uploadedBy: 'me',
      );
      const own = ChannelFileEntry(path: '/f/a', name: 'a', uploadedBy: 'me');
      const other = ChannelFileEntry(
        path: '/f/b',
        name: 'b',
        uploadedBy: 'you',
      );
      const beside = ChannelFileEntry(
        path: '/fx',
        name: 'fx',
        uploadedBy: 'you',
      );

      expect(
        p('member').canDelete(folder, tree: [folder, own, beside]),
        isTrue,
      );
      expect(
        p('member').canDelete(folder, tree: [folder, own, other]),
        isFalse,
      );
      expect(p('member').canDelete(folder), isFalse);
      expect(
        p('member', write: 'admins').canDelete(folder, tree: [folder, own]),
        isFalse,
      );
    });

    test('guests, agents and unknown roles are read-only', () {
      for (final role in ['guest', 'bot', null]) {
        expect(p(role).canWrite, isFalse);
        expect(p(role).canDelete(mine), isFalse);
      }
    });

    test('an archived channel is read-only for everyone', () {
      expect(p('owner', archived: true).canWrite, isFalse);
      expect(p('owner', archived: true).canManageSettings, isFalse);
    });

    test('settings not yet loaded count as admins-only for members', () {
      const loading = ChannelFilePermissions(
        role: 'member',
        settings: null,
        archived: false,
        pubkey: 'me',
      );
      expect(loading.canWrite, isFalse);
    });
  });

  group('errors', () {
    test('map the contract codes and statuses', () {
      expect(
        ChannelFilesException.fromResponse(403, 'forbidden').kind,
        ChannelFilesErrorKind.forbidden,
      );
      expect(
        ChannelFilesException.fromResponse(404, null).kind,
        ChannelFilesErrorKind.notFound,
      );
      expect(
        ChannelFilesException.fromResponse(409, 'path_exists').kind,
        ChannelFilesErrorKind.pathExists,
      );
      expect(
        ChannelFilesException.fromResponse(413, null).kind,
        ChannelFilesErrorKind.tooLarge,
      );
      expect(
        ChannelFilesException.fromResponse(422, 'invalid_path').kind,
        ChannelFilesErrorKind.invalidPath,
      );
      expect(
        ChannelFilesException.fromResponse(507, null).kind,
        ChannelFilesErrorKind.quotaExceeded,
      );
      expect(
        ChannelFilesException.fromResponse(500, null).kind,
        ChannelFilesErrorKind.other,
      );
    });

    test('read the status of a failed blob upload', () {
      final error = ChannelFilesException.fromUploadError(
        Exception('upload failed (413): too big'),
      );
      expect(error?.kind, ChannelFilesErrorKind.tooLarge);
      expect(ChannelFilesException.fromUploadError(Exception('boom')), isNull);
    });
  });

  test('entries parse seconds and ISO timestamps and unknown states', () {
    final entry = ChannelFileEntry.fromJson({
      'path': '/a.pdf',
      'name': 'a.pdf',
      'folder': false,
      'sha256': 'ab',
      'size': 10,
      'mime': 'application/pdf',
      'uploaded_by': 'ABC',
      'created_at': 1700000000,
      'updated_at': '2026-12-22T10:00:00Z',
      'index_state': 'too_large',
      'index_reason': 'over 50 MiB',
    });
    expect(entry.uploadedBy, 'abc');
    expect(entry.createdAt?.year, 2023);
    expect(entry.updatedAt?.year, 2026);
    expect(entry.indexState, FileIndexState.tooLarge);
    expect(FileIndexState.parse('something-new'), FileIndexState.off);
  });
}
