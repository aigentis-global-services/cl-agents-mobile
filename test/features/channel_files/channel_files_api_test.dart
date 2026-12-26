import 'dart:convert';

import 'package:colmenis/features/channel_files/channel_file_models.dart';
import 'package:colmenis/features/channel_files/channel_files_api.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart' as http_testing;
import 'package:nostr/nostr.dart' as nostr;

const _base = 'https://acme-general.relay.colmenis.ai';

Map<String, dynamic> _proof(http.BaseRequest request) {
  final header = request.headers['Authorization']!;
  expect(header, startsWith('Nostr '));
  return jsonDecode(utf8.decode(base64.decode(header.substring(6))))
      as Map<String, dynamic>;
}

String? _tag(Map<String, dynamic> event, String name) {
  for (final tag in (event['tags'] as List).cast<List>()) {
    if (tag.first == name) return tag[1] as String;
  }
  return null;
}

HttpChannelFilesApi _api(
  Future<http.Response> Function(http.Request request) handler,
) => HttpChannelFilesApi(
  client: http_testing.MockClient(handler),
  baseUrl: _base,
  nsec: nostr.Keys.generate().nsec,
);

http.Response _json(Object body, [int status = 200]) => http.Response(
  jsonEncode(body),
  status,
  headers: {'content-type': 'application/json'},
);

void main() {
  test('list signs the exact URL with NIP-98 and follows the cursor', () async {
    final seen = <http.Request>[];
    final api = _api((request) async {
      seen.add(request);
      final first = request.url.queryParameters['cursor'] == null;
      return _json({
        'files': [
          {
            'path': first ? '/a.txt' : '/b.txt',
            'name': first ? 'a.txt' : 'b.txt',
          },
        ],
        'next_cursor': first ? 'c2' : null,
      });
    });

    final entries = await api.list('chan-1', prefix: '/docs');

    expect(entries.map((e) => e.path), ['/a.txt', '/b.txt']);
    expect(seen, hasLength(2));
    final request = seen.first;
    expect(request.method, 'GET');
    expect(request.url.path, '/api/channels/chan-1/files');
    expect(request.url.queryParameters['prefix'], '/docs');
    final proof = _proof(request);
    expect(proof['kind'], 27235);
    expect(_tag(proof, 'u'), request.url.toString());
    expect(_tag(proof, 'method'), 'GET');
    expect(seen.last.url.queryParameters['cursor'], 'c2');
  });

  test('putFile sends the entry and binds the payload hash', () async {
    late http.Request sent;
    final api = _api((request) async {
      sent = request;
      return _json({'path': '/a.pdf', 'name': 'a.pdf', 'size': 3}, 201);
    });

    final entry = await api.putFile(
      'chan-1',
      path: '/a.pdf',
      sha256: 'ff' * 32,
      size: 3,
      mime: 'application/pdf',
      name: 'a.pdf',
    );

    expect(entry.path, '/a.pdf');
    expect(sent.method, 'PUT');
    expect(jsonDecode(sent.body), {
      'path': '/a.pdf',
      'sha256': 'ff' * 32,
      'size': 3,
      'mime': 'application/pdf',
      'name': 'a.pdf',
    });
    expect(_tag(_proof(sent), 'payload'), isNotNull);
  });

  test('folders, move and delete use their routes', () async {
    final seen = <String>[];
    final api = _api((request) async {
      seen.add(
        '${request.method} ${request.url.path} ${request.url.queryParameters}',
      );
      if (request.url.path.endsWith('/folders')) {
        return _json({'path': '/x', 'name': 'x', 'folder': true}, 201);
      }
      if (request.url.path.endsWith('/move')) {
        expect(jsonDecode(request.body), {'from': '/x', 'to': '/y'});
        return _json({'moved': 2});
      }
      return _json({'deleted': 3});
    });

    expect((await api.createFolder('c', '/x')).folder, isTrue);
    expect(await api.move('c', from: '/x', to: '/y'), 2);
    expect(await api.delete('c', '/y/a b.txt'), 3);
    expect(seen, [
      'POST /api/channels/c/folders {}',
      'POST /api/channels/c/files/move {}',
      'DELETE /api/channels/c/files {path: /y/a b.txt}',
    ]);
  });

  test('settings read and patch only the given fields', () async {
    late http.Request patch;
    final api = _api((request) async {
      if (request.method == 'PATCH') patch = request;
      return _json({'files_write': 'admins', 'knowledge': true});
    });

    final read = await api.settings('c');
    expect(read.filesWrite, 'admins');
    expect(read.knowledge, isTrue);
    await api.updateSettings('c', knowledge: false);
    expect(jsonDecode(patch.body), {'knowledge': false});
  });

  test('the relay advertises channel files in NIP-11', () {
    expect(
      channelFilesAdvertised({
        'supported_extensions': ['buzz-push-v1', 'colmenis-channel-files'],
      }),
      isTrue,
    );
    expect(
      channelFilesAdvertised({
        'supported_extensions': ['buzz-push-v1'],
      }),
      isFalse,
    );
    expect(channelFilesAdvertised({'name': 'relay'}), isFalse);
    expect(channelFilesAdvertised(null), isFalse);
  });

  test('download returns the redirect location without following it', () async {
    final api = _api((request) async {
      expect(request.followRedirects, isFalse);
      expect(request.url.path, '/api/channels/c/files/download');
      expect(request.url.queryParameters['path'], '/a.pdf');
      expect(_tag(_proof(request), 'u'), request.url.toString());
      return http.Response(
        '',
        302,
        headers: {'location': 'https://media.example/blob/abc'},
      );
    });

    expect(
      await api.downloadLocation('c', '/a.pdf'),
      Uri.parse('https://media.example/blob/abc'),
    );
  });

  group('error envelope', () {
    const cases = {
      403: ('forbidden', ChannelFilesErrorKind.forbidden),
      404: ('not_found', ChannelFilesErrorKind.notFound),
      409: ('path_exists', ChannelFilesErrorKind.pathExists),
      413: ('too_large', ChannelFilesErrorKind.tooLarge),
      422: ('invalid_path', ChannelFilesErrorKind.invalidPath),
      507: ('quota_exceeded', ChannelFilesErrorKind.quotaExceeded),
    };
    // The relay answers several 422 codes; each must keep its own meaning.
    const cases422 = {
      'invalid_blob': ChannelFilesErrorKind.invalidBlob,
      'size_mismatch': ChannelFilesErrorKind.sizeMismatch,
      'too_many_entries': ChannelFilesErrorKind.tooManyEntries,
    };
    final all = [
      for (final entry in cases.entries)
        (entry.key, entry.value.$1, entry.value.$2),
      for (final entry in cases422.entries) (422, entry.key, entry.value),
    ];
    for (final (status, code, kind) in all) {
      test('$status $code becomes $kind', () async {
        final api = _api((_) async => _json({'error': code}, status));

        await expectLater(
          api.createFolder('c', '/x'),
          throwsA(
            isA<ChannelFilesException>()
                .having((e) => e.kind, 'kind', kind)
                .having((e) => e.status, 'status', status),
          ),
        );
      });
    }

    test('a non-JSON refusal still maps by status', () async {
      final api = _api((_) async => http.Response('<html>', 403));

      await expectLater(
        api.delete('c', '/x'),
        throwsA(
          isA<ChannelFilesException>().having(
            (e) => e.kind,
            'kind',
            ChannelFilesErrorKind.forbidden,
          ),
        ),
      );
    });

    test('download maps a refusal', () async {
      final api = _api((_) async => _json({'error': 'not_found'}, 404));

      await expectLater(
        api.downloadLocation('c', '/x'),
        throwsA(isA<ChannelFilesException>()),
      );
    });
  });
}
