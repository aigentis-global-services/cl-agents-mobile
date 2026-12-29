import 'dart:convert';

import 'package:colmenis/shared/hosted/builderlab_account.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import '../community/community_storage_test.dart' show FakeSecureStorage;

/// `POST v1/auth/locale` (localization ADR D107.2): the explicit language
/// choice is saved to the account, only when signed in, silently.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final expiry = DateTime.now()
      .toUtc()
      .add(const Duration(days: 1))
      .toIso8601String();
  final verifier = List.filled(43, 'a').join();
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  BuilderlabAccountClient client(
    List<http.Request> localeRequests, {
    int localeStatus = 200,
    bool throwOnLocale = false,
  }) => BuilderlabAccountClient(
    storage: FakeSecureStorage(),
    httpClient: MockClient((request) async {
      if (request.url.path.endsWith('/exchange')) {
        return http.Response(
          jsonEncode({'session_credential': 'cred', 'expires_at': expiry}),
          200,
        );
      }
      if (request.url.path.endsWith('/me')) {
        return http.Response(
          jsonEncode({
            'subject': 'owner',
            'expires_at': expiry,
            'account_status': 'ACCOUNT_STATUS_ACTIVE',
          }),
          200,
        );
      }
      if (request.url.path.endsWith('/v1/auth/locale')) {
        localeRequests.add(request);
        if (throwOnLocale) throw http.ClientException('offline');
        return http.Response(
          jsonEncode({'locale': 'es', 'correlation_id': 'c'}),
          localeStatus,
        );
      }
      return http.Response('{}', 404);
    }),
  );

  test('signed in: posts the locale with the session credential', () async {
    final requests = <http.Request>[];
    final account = client(requests);
    await account.exchange(code: 'x', verifier: verifier);

    await account.saveLocale('es');

    expect(requests, hasLength(1));
    expect(requests.single.method, 'POST');
    expect(requests.single.url.path, '/api/goose/v1/auth/locale');
    expect(requests.single.headers['X-BB-Session-Credential'], 'cred');
    expect(jsonDecode(requests.single.body), {'locale': 'es'});
  });

  test('signed out: sends nothing', () async {
    final requests = <http.Request>[];
    await client(requests).saveLocale('en');
    expect(requests, isEmpty);
  });

  test('failures are silent', () async {
    for (final status in [400, 401, 503]) {
      final account = client([], localeStatus: status);
      await account.exchange(code: 'x', verifier: verifier);
      await account.saveLocale('es');
    }
    final offline = client([], throwOnLocale: true);
    await offline.exchange(code: 'x', verifier: verifier);
    await offline.saveLocale('es');
  });
}
