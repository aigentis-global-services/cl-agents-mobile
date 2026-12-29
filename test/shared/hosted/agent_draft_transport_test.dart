import 'dart:convert';

import 'package:colmenis/shared/hosted/builderlab_account.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final expiry = DateTime.now()
      .toUtc()
      .add(const Duration(days: 1))
      .toIso8601String();
  final verifier = List.filled(43, 'a').join();
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  Future<BuilderlabAccountClient> signedIn(
    http.Response Function(http.Request request) route,
  ) async {
    final client = BuilderlabAccountClient(
      httpClient: MockClient((request) async {
        if (request.url.path.endsWith('/exchange')) {
          return http.Response(
            jsonEncode({'session_credential': 'secret', 'expires_at': expiry}),
            200,
          );
        }
        if (request.url.path.endsWith('/me')) {
          return http.Response(
            jsonEncode({'subject': 'account-1', 'expires_at': expiry}),
            200,
          );
        }
        return route(request);
      }),
    );
    await client.exchange(code: 'code', verifier: verifier);
    return client;
  }

  http.Response error(int status, String code, {String? reason}) =>
      http.Response(
        jsonEncode({
          'error': {'code': code, 'message': 'server text', 'reason': ?reason},
          'correlation_id': 'c',
        }),
        status,
      );

  test(
    'draft routes are allowed and only a draft listing may be large',
    () async {
      // Past the 64 KB default, as many drafts with full instructions are.
      final body = jsonEncode({'drafts': [], 'padding': 'x' * 100000});
      final client = await signedIn((_) => http.Response(body, 200));
      expect(
        await client.post('/v3/beekeeper/list-agent-drafts', {}),
        containsPair('drafts', isEmpty),
      );
      for (final route in ['update-agent-draft', 'reject-agent-draft']) {
        await expectLater(
          client.post('/v3/beekeeper/$route', {'draft_id': 'd'}),
          throwsA(anything),
          reason: route,
        );
      }
      await expectLater(
        client.post('/v3/beekeeper/approve-agent-draft', {'draft_id': 'd'}),
        throwsA(anything),
      );
    },
  );

  test('names the community in x-colmenis-community only when asked', () async {
    final seen = <String?>[];
    final client = await signedIn((request) {
      seen.add(request.headers['x-colmenis-community']);
      return http.Response('{}', 200);
    });
    await client.post('/v3/beekeeper/get-model-catalog', {});
    await BuilderlabAccountClient.inCommunity(
      'acme-sales.relay.colmenis.ai',
      () => client.post('/v3/beekeeper/get-model-catalog', {}),
    );
    await client.post('/v3/beekeeper/get-model-catalog', {});
    expect(seen, [null, 'acme-sales.relay.colmenis.ai', null]);
  });

  test('names the organization only next to a community', () async {
    final seen = <List<String?>>[];
    final client = await signedIn((request) {
      seen.add([
        request.headers['x-colmenis-community'],
        request.headers['x-colmenis-organization'],
      ]);
      return http.Response('{}', 200);
    });
    await BuilderlabAccountClient.inCommunity(
      'acme-sales.relay.colmenis.ai',
      organizationId: 'org-1',
      () => client.post('/v3/beekeeper/get-model-catalog', {}),
    );
    await BuilderlabAccountClient.inCommunity(
      'acme-sales.relay.colmenis.ai',
      () => client.post('/v3/beekeeper/get-model-catalog', {}),
    );
    await BuilderlabAccountClient.inCommunity(
      'acme-sales.relay.colmenis.ai',
      organizationId: '',
      () => client.post('/v3/beekeeper/get-model-catalog', {}),
    );
    await client.post('/v3/beekeeper/get-model-catalog', {});
    expect(seen, [
      ['acme-sales.relay.colmenis.ai', 'org-1'],
      ['acme-sales.relay.colmenis.ai', null],
      ['acme-sales.relay.colmenis.ai', null],
      [null, null],
    ]);
  });

  test(
    'keeps the stable code of a rejection and the reason of a refusal',
    () async {
      var response = error(409, 'draft_expired');
      final client = await signedIn((_) => response);
      await expectLater(
        client.post('/v3/beekeeper/approve-agent-draft', {}),
        throwsA(AccountFailure.rejected),
      );
      expect(client.lastRejectionCode, 'draft_expired');
      expect(client.lastRejectedRequest?.status, 409);

      response = error(403, 'authorization_denied', reason: 'agent_creation');
      await expectLater(
        client.post('/v3/beekeeper/approve-agent-draft', {}),
        throwsA(AccountFailure.denied),
      );
      expect(client.lastRefusal?.code, 'authorization_denied');
      expect(client.lastRefusalReason, 'agent_creation');
    },
  );
}
