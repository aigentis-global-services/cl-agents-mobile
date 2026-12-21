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

  Future<BuilderlabAccount> signIn(String? status) async {
    FlutterSecureStorage.setMockInitialValues({});
    final client = BuilderlabAccountClient(
      accountOrigin: Uri.parse('https://id.example.org'),
      httpClient: MockClient((request) async {
        final isMe = request.url.path.endsWith('/auth/me');
        return http.Response(
          jsonEncode(
            isMe
                ? {
                    'subject': 'member',
                    'expires_at': expiry,
                    'account_status': ?status,
                  }
                : {'session_credential': 'secret', 'expires_at': expiry},
          ),
          200,
          headers: {'content-type': 'application/json'},
        );
      }),
    );
    addTearDown(client.dispose);
    return client.exchange(code: 'one-use', verifier: verifier);
  }

  test('an account with no organization needs one', () async {
    final account = await signIn('ACCOUNT_STATUS_NEEDS_ORGANIZATION');
    expect(account.needsOrganization, isTrue);
    expect(account.needsAccountSetup, isFalse);
  });

  test('other statuses do not', () async {
    expect((await signIn(null)).needsOrganization, isFalse);
    final setup = await signIn('ACCOUNT_STATUS_NEEDS_DETAILS');
    expect(setup.needsOrganization, isFalse);
    expect(setup.needsAccountSetup, isTrue);
    expect(
      (await signIn('ACCOUNT_STATUS_SOMETHING_NEW')).needsOrganization,
      isFalse,
    );
  });
}
