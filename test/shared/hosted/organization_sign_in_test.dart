import 'dart:async';
import 'dart:convert';

import 'package:colmenis/shared/hosted/browser_auth.dart';
import 'package:colmenis/shared/hosted/builderlab_account.dart';
import 'package:colmenis/shared/hosted/organization_sign_in.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final organization = Uri.parse('https://block.example.com');
  const orgSessionKey = 'colmenis_hosted_session_block_example_com_v1';
  final expiry = DateTime.now().toUtc().add(const Duration(days: 1));

  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  http.Response me() => http.Response(
    jsonEncode({'subject': 'member', 'expires_at': expiry.toIso8601String()}),
    200,
  );
  http.Response exchanged() => http.Response(
    jsonEncode({
      'session_credential': 'org-secret',
      'expires_at': expiry.toIso8601String(),
    }),
    200,
  );
  Uri callback(Uri login, String code) =>
      Uri.parse(BrowserAuth.callback).replace(
        queryParameters: {
          'state': login.queryParameters['state']!,
          'code': code,
        },
      );

  test('a cancelled exchange never changes a newer sign-in', () async {
    final logins = <Uri>[];
    final held = [Completer<http.Response>(), Completer<http.Response>()];
    var exchanges = 0;
    http.Response exchangedAs(String credential) => http.Response(
      jsonEncode({
        'session_credential': credential,
        'expires_at': expiry.toIso8601String(),
      }),
      200,
    );
    final signIn = OrganizationSignIn(
      account: BuilderlabAccountClient(
        accountOrigin: organization,
        httpClient: MockClient((request) async {
          if (request.url.path.endsWith('/v1/auth/login/exchange')) {
            final index = exchanges++;
            return index < held.length
                ? held[index].future
                : exchangedAs('org-member-b');
          }
          final credential = request.headers['X-BB-Session-Credential']!;
          return http.Response(
            jsonEncode({
              'subject': credential.substring('org-'.length),
              'expires_at': expiry.toIso8601String(),
            }),
            200,
          );
        }),
      ),
      browser: BrowserAuth(
        origin: organization,
        openBrowser: (uri) async {
          logins.add(uri);
          return null;
        },
      ),
      reconnect: () async {},
    );
    await signIn.initialize();
    await signIn.signIn();
    await signIn.browser.receive(callback(logins.last, 'code-1'));
    await pumpEventQueue();
    expect(exchanges, 1);

    // A cancelled exchange that fails late leaves the newer attempt alone.
    await signIn.cancel();
    await signIn.signIn();
    expect(signIn.status, OrganizationSessionStatus.signingIn);
    held[0].complete(http.Response('{}', 503));
    await pumpEventQueue();
    expect(signIn.status, OrganizationSessionStatus.signingIn);
    expect(signIn.failure, isNull);

    // The newer attempt still owns its browser and can be cancelled.
    await signIn.cancel();
    expect(signIn.status, OrganizationSessionStatus.signedOut);
    await signIn.signIn();

    // A cancelled exchange that succeeds late is never saved, so the newer
    // sign-in as a different member still succeeds.
    await signIn.browser.receive(callback(logins.last, 'code-2'));
    await pumpEventQueue();
    expect(exchanges, 2);
    await signIn.cancel();
    await signIn.signIn();
    await signIn.browser.receive(callback(logins.last, 'code-3'));
    held[1].complete(exchangedAs('org-member-a'));
    await pumpEventQueue();
    expect(signIn.failure, isNull);
    expect(signIn.status, OrganizationSessionStatus.signedIn);
    expect(signIn.account.account?.subject, 'member-b');
    expect(
      jsonDecode((await const FlutterSecureStorage().read(key: orgSessionKey))!)
          as Map,
      containsPair('subject', 'member-b'),
    );
    signIn.dispose();
  });

  test(
    'signing out revokes the session once its push stops are done',
    () async {
      await const FlutterSecureStorage().write(
        key: orgSessionKey,
        value: jsonEncode({
          'origin': organization.toString(),
          'credential': 'org-secret',
          'subject': 'member',
          'expires_at': expiry.toIso8601String(),
        }),
      );
      final logouts = <String>[];
      final pushStops = Completer<void>();
      final signIn = OrganizationSignIn(
        account: BuilderlabAccountClient(
          accountOrigin: organization,
          httpClient: MockClient((request) async {
            if (request.url.path.endsWith('/v1/auth/logout')) {
              logouts.add(request.headers['X-BB-Session-Credential']!);
              return http.Response('', 204);
            }
            return me();
          }),
        ),
        browser: BrowserAuth(
          origin: organization,
          openBrowser: (_) async => null,
        ),
        reconnect: () async {},
        pushStopsSettled: () => pushStops.future,
      );
      addTearDown(signIn.dispose);
      await signIn.initialize();
      expect(signIn.status, OrganizationSessionStatus.signedIn);

      await signIn.signOut();
      await pumpEventQueue();
      expect(signIn.status, OrganizationSessionStatus.signedOut);
      // Push stops still pending may use the signed-out session.
      expect(logouts, isEmpty);
      pushStops.complete();
      await pumpEventQueue();
      expect(logouts, ['org-secret']);
    },
  );

  test('a sign-in Builderlab refuses for want of access says so', () async {
    final logins = <Uri>[];
    final signIn = OrganizationSignIn(
      account: BuilderlabAccountClient(
        accountOrigin: organization,
        httpClient: MockClient((request) async => me()),
      ),
      browser: BrowserAuth(
        origin: organization,
        openBrowser: (uri) async {
          logins.add(uri);
          return null;
        },
      ),
      reconnect: () async {},
    );
    addTearDown(signIn.dispose);
    await signIn.initialize();
    await signIn.signIn();
    await signIn.browser.receive(
      Uri.parse(BrowserAuth.callback).replace(
        queryParameters: {
          'state': logins.last.queryParameters['state']!,
          'error': 'access_denied',
        },
      ),
    );
    await pumpEventQueue();
    expect(signIn.status, OrganizationSessionStatus.signedOut);
    expect(signIn.failure, BrowserAuthFailure.accessDenied);
  });

  group('recovery step-up', () {
    late List<Uri> logins;
    late List<String> credentials;
    late String exchangedSubject;

    OrganizationSignIn signedInMember({DateTime Function()? now}) {
      logins = [];
      credentials = [];
      exchangedSubject = 'member';
      var issued = 0;
      return OrganizationSignIn(
        account: BuilderlabAccountClient(
          accountOrigin: organization,
          httpClient: MockClient((request) async {
            if (request.url.path.endsWith('/exchange')) {
              return http.Response(
                jsonEncode({
                  'session_credential': 'org-${issued++}-$exchangedSubject',
                  'expires_at': expiry.toIso8601String(),
                }),
                200,
              );
            }
            final credential = request.headers['X-BB-Session-Credential']!;
            credentials.add(credential);
            return http.Response(
              jsonEncode({
                'subject': credential.split('-').last,
                'expires_at': expiry.toIso8601String(),
              }),
              200,
            );
          }),
        ),
        browser: BrowserAuth(
          origin: organization,
          openBrowser: (uri) async {
            logins.add(uri);
            return null;
          },
        ),
        reconnect: () async {},
        now: now,
      );
    }

    Future<OrganizationSignIn> signedIn() async {
      final signIn = signedInMember();
      await signIn.initialize();
      await signIn.signIn();
      await signIn.browser.receive(callback(logins.last, 'org-code'));
      await pumpEventQueue();
      expect(signIn.status, OrganizationSessionStatus.signedIn);
      return signIn;
    }

    test('signs in afresh for recovery and keeps the session', () async {
      final signIn = await signedIn();
      final stepUp = signIn.stepUpForRecovery();
      await pumpEventQueue();
      expect(signIn.status, OrganizationSessionStatus.signingIn);
      expect(logins.last.queryParameters['purpose'], 'nsec_recovery');
      // The member's session is not cleared before the step-up completes.
      expect(signIn.account.account?.subject, 'member');
      await signIn.browser.receive(callback(logins.last, 'step-up-code'));
      expect(await stepUp, isTrue);
      expect(signIn.status, OrganizationSessionStatus.signedIn);
      expect(signIn.failure, isNull);
      // Later requests carry the stepped-up session.
      expect(credentials.last, 'org-1-member');
      signIn.dispose();
    });

    test('a cancelled step-up reports false without a failure', () async {
      final signIn = await signedIn();
      final stepUp = signIn.stepUpForRecovery();
      await pumpEventQueue();
      await signIn.cancel();
      expect(await stepUp, isFalse);
      expect(signIn.failure, isNull);
      expect(signIn.status, OrganizationSessionStatus.signedIn);
      signIn.dispose();
    });

    test('a step-up as another account is refused', () async {
      final signIn = await signedIn();
      final stepUp = signIn.stepUpForRecovery();
      await pumpEventQueue();
      exchangedSubject = 'intruder';
      await signIn.browser.receive(callback(logins.last, 'step-up-code'));
      expect(await stepUp, isFalse);
      expect(signIn.failure, AccountFailure.differentAccount);
      expect(signIn.account.account?.subject, 'member');
      signIn.dispose();
    });

    test('a failed browser step-up reports false', () async {
      final signIn = await signedIn();
      final stepUp = signIn.stepUpForRecovery();
      await pumpEventQueue();
      await signIn.browser.receive(
        Uri.parse(BrowserAuth.callback).replace(
          queryParameters: {
            'state': logins.last.queryParameters['state']!,
            'error': 'server_error',
          },
        ),
      );
      expect(await stepUp, isFalse);
      expect(signIn.failure, BrowserAuthFailure.restartLogin);
      signIn.dispose();
    });

    group('sign-in that already carries the recovery step-up', () {
      var clock = DateTime.utc(2026, 12, 18, 19);

      Future<OrganizationSignIn> recoverySignedIn() async {
        clock = DateTime.utc(2026, 12, 18, 19);
        final signIn = signedInMember(now: () => clock);
        await signIn.initialize();
        await signIn.signIn(forRecovery: true);
        expect(logins.last.queryParameters['purpose'], 'nsec_recovery');
        await signIn.browser.receive(callback(logins.last, 'code'));
        await pumpEventQueue();
        expect(signIn.status, OrganizationSessionStatus.signedIn);
        return signIn;
      }

      test('a plain sign-in sends no purpose', () async {
        final signIn = await signedIn();
        expect(logins.first.queryParameters.containsKey('purpose'), isFalse);
        signIn.dispose();
      });

      test('recovery reuses it without a second browser login', () async {
        final signIn = await recoverySignedIn();
        final logged = logins.length;
        expect(await signIn.stepUpForRecovery(), isTrue);
        expect(logins, hasLength(logged));
        expect(signIn.status, OrganizationSessionStatus.signedIn);
        signIn.dispose();
      });

      test('each such sign-in allows one recovery', () async {
        final signIn = await recoverySignedIn();
        expect(await signIn.stepUpForRecovery(), isTrue);
        final logged = logins.length;
        final second = signIn.stepUpForRecovery();
        await pumpEventQueue();
        expect(logins, hasLength(logged + 1));
        expect(logins.last.queryParameters['purpose'], 'nsec_recovery');
        await signIn.browser.receive(callback(logins.last, 'again'));
        expect(await second, isTrue);
        signIn.dispose();
      });

      test('falls back to a step-up once the allowance is stale', () async {
        final signIn = await recoverySignedIn();
        clock = clock.add(const Duration(minutes: 4, seconds: 1));
        final logged = logins.length;
        final stepUp = signIn.stepUpForRecovery();
        await pumpEventQueue();
        expect(logins, hasLength(logged + 1));
        await signIn.browser.receive(callback(logins.last, 'fresh'));
        expect(await stepUp, isTrue);
        signIn.dispose();
      });

      test('a later plain sign-in drops the allowance', () async {
        final signIn = await recoverySignedIn();
        await signIn.changeAccount();
        await signIn.browser.receive(callback(logins.last, 'plain'));
        await pumpEventQueue();
        expect(logins.last.queryParameters.containsKey('purpose'), isFalse);
        final logged = logins.length;
        final stepUp = signIn.stepUpForRecovery();
        await pumpEventQueue();
        expect(logins, hasLength(logged + 1));
        await signIn.browser.receive(callback(logins.last, 'step'));
        expect(await stepUp, isTrue);
        signIn.dispose();
      });

      test('signing out drops the allowance', () async {
        final signIn = await recoverySignedIn();
        await signIn.signOut();
        expect(await signIn.stepUpForRecovery(), isFalse);
        signIn.dispose();
      });
    });

    test('needs a signed-in member', () async {
      final signIn = signedInMember();
      await signIn.initialize();
      expect(await signIn.stepUpForRecovery(), isFalse);
      expect(logins, isEmpty);
      signIn.dispose();
    });
  });

  test('a second tap while the session clears starts no attempt', () async {
    await const FlutterSecureStorage().write(
      key: orgSessionKey,
      value: 'not json',
    );
    final logins = <Uri>[];
    final browserStorage = _CountingStorage();
    final signIn = OrganizationSignIn(
      account: BuilderlabAccountClient(
        accountOrigin: organization,
        httpClient: MockClient((request) async => me()),
      ),
      browser: BrowserAuth(
        origin: organization,
        storage: browserStorage,
        openBrowser: (uri) async {
          logins.add(uri);
          return null;
        },
      ),
      reconnect: () async {},
    );
    await signIn.initialize();
    expect(signIn.failure, AccountFailure.storage);
    await Future.wait([signIn.signIn(), signIn.signIn()]);
    expect(signIn.status, OrganizationSessionStatus.signingIn);
    expect(browserStorage.attempts, 1);
    signIn.dispose();
  });

  test('a failed intent cleanup still leaves sign-in signed in', () async {
    late Uri login;
    var reconnects = 0;
    final storage = _FailingDeleteStorage('colmenis_browser_auth_intent_v1_');
    final signIn = OrganizationSignIn(
      account: BuilderlabAccountClient(
        accountOrigin: organization,
        httpClient: MockClient(
          (request) async =>
              request.url.path.endsWith('/exchange') ? exchanged() : me(),
        ),
      ),
      browser: BrowserAuth(
        origin: organization,
        storage: storage,
        openBrowser: (uri) async {
          login = uri;
          return null;
        },
      ),
      reconnect: () async => reconnects++,
    );
    await signIn.initialize();
    await signIn.signIn();
    await signIn.browser.receive(callback(login, 'org-code'));
    await pumpEventQueue();
    expect(signIn.status, OrganizationSessionStatus.signedIn);
    expect(signIn.failure, BrowserAuthFailure.storage);
    expect(reconnects, 1);
    signIn.dispose();
  });

  test('a failed cancel cleanup still leaves the busy state', () async {
    final storage = _FailingDeleteStorage('colmenis_browser_auth_attempt_v1_');
    final signIn = OrganizationSignIn(
      account: BuilderlabAccountClient(
        accountOrigin: organization,
        httpClient: MockClient((request) async => me()),
      ),
      browser: BrowserAuth(
        origin: organization,
        storage: storage,
        openBrowser: (uri) async => null,
      ),
      reconnect: () async {},
    );
    await signIn.initialize();
    await signIn.signIn();
    expect(signIn.status, OrganizationSessionStatus.signingIn);
    await signIn.cancel();
    expect(signIn.status, OrganizationSessionStatus.signedOut);
    expect(signIn.failure, BrowserAuthFailure.storage);
    signIn.dispose();
  });

  test('an unreadable saved session is replaced by signing in', () async {
    await const FlutterSecureStorage().write(
      key: orgSessionKey,
      value: 'not json',
    );
    late Uri login;
    final account = BuilderlabAccountClient(
      accountOrigin: organization,
      httpClient: MockClient(
        (request) async =>
            request.url.path.endsWith('/exchange') ? exchanged() : me(),
      ),
    );
    final signIn = OrganizationSignIn(
      account: account,
      browser: BrowserAuth(
        origin: organization,
        openBrowser: (uri) async {
          login = uri;
          return null;
        },
      ),
      reconnect: () async {},
    );
    await signIn.initialize();
    expect(signIn.status, OrganizationSessionStatus.signedOut);
    expect(signIn.failure, AccountFailure.storage);

    await signIn.signIn();
    await signIn.browser.receive(callback(login, 'org-code'));
    await pumpEventQueue();
    expect(signIn.status, OrganizationSessionStatus.signedIn);
    expect(signIn.failure, isNull);
    expect(account.account?.subject, 'member');
    signIn.dispose();
  });

  test(
    'a sign-out that cannot clear the saved session at launch keeps '
    'the session signed out, so Sign in goes through single sign-on',
    () async {
      await const FlutterSecureStorage().write(
        key: orgSessionKey,
        value: jsonEncode({
          'origin': organization.toString(),
          'credential': 'org-secret',
          'subject': 'member',
          'expires_at': expiry.toIso8601String(),
        }),
      );
      final browserReady = Completer<void>();
      final logins = <Uri>[];
      final signIn = OrganizationSignIn(
        account: BuilderlabAccountClient(
          accountOrigin: organization,
          storage: _FailingDeleteStorage(orgSessionKey),
          httpClient: MockClient((request) async => me()),
        ),
        browser: _SlowBrowser(
          browserReady.future,
          origin: organization,
          openBrowser: (uri) async {
            logins.add(uri);
            return null;
          },
        ),
        reconnect: () async {},
      );
      // The landing signs out while browser setup still delays the restore.
      final initialized = signIn.initialize();
      await signIn.signOut();
      browserReady.complete();
      await initialized;
      expect(signIn.account.account, isNotNull);
      expect(signIn.status, OrganizationSessionStatus.signedOut);

      // Sign in retries the clear rather than reuse the session.
      await signIn.signIn();
      expect(logins, isEmpty);
      expect(signIn.failure, AccountFailure.storage);
      expect(signIn.status, OrganizationSessionStatus.signedOut);
      signIn.dispose();
    },
  );
}

/// Browser setup that completes only when [ready] does.
class _SlowBrowser extends BrowserAuth {
  _SlowBrowser(this.ready, {super.origin, super.openBrowser});
  final Future<void> ready;

  @override
  Future<void> initialize() => ready;
}

/// Fails deletions of keys with [prefix], as an unavailable Keychain would.
class _FailingDeleteStorage extends FlutterSecureStorage {
  _FailingDeleteStorage(this.prefix);
  final String prefix;

  @override
  Future<void> delete({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) {
    if (key.startsWith(prefix)) {
      throw PlatformException(code: 'keychain', message: 'unavailable');
    }
    return super.delete(key: key);
  }
}

/// Counts browser sign-in attempts as they are saved.
class _CountingStorage extends FlutterSecureStorage {
  int attempts = 0;

  @override
  Future<void> write({
    required String key,
    required String? value,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) {
    if (key.startsWith('colmenis_browser_auth_attempt_v1_')) attempts++;
    return super.write(key: key, value: value);
  }
}
