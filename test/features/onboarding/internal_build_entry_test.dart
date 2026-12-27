import 'dart:convert';

import 'package:colmenis/features/onboarding/self_hosted_entry_sheet.dart';
import 'package:colmenis/features/settings/settings_page.dart';
import 'package:colmenis/onboarding_app_entry.dart';
import 'package:colmenis/shared/auth/auth.dart';
import 'package:colmenis/shared/hosted/account_identity_store.dart';
import 'package:colmenis/shared/hosted/browser_auth.dart';
import 'package:colmenis/shared/hosted/builderlab_account.dart';
import 'package:colmenis/shared/hosted/device_identity_source.dart';
import 'package:colmenis/shared/hosted/hosted_relay_auth.dart';
import 'package:colmenis/shared/hosted/organization_environment.dart';
import 'package:colmenis/shared/hosted/organization_sign_in.dart';
import 'package:colmenis/shared/push/push_bridge.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nostr/nostr.dart' as nostr;

import '../../helpers/widget_helpers.dart';
import '../../helpers/test_assertion.dart';

/// Runs as an internal build, for example:
/// `--dart-define=COLMENIS_DISTRIBUTION=internal`
/// `--dart-define=COLMENIS_BUILDERLAB_URL=https://id.example.org`
/// `--dart-define=COLMENIS_BUILDERLAB_RELAYS=colmenis.example.org`
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final skip = !OrganizationEnvironment.enabled;

  testWidgets(
    'one Sign in joins the organization; after signing out, Sign in reuses '
    'the same identity from this device',
    (tester) async {
      FlutterSecureStorage.setMockInitialValues({});
      final tenant = _Tenant();
      final harness = _Harness(tester, tenant);
      await harness.open();

      expect(find.text('Sign in'), findsOneWidget);
      for (final other in [
        'Scan a QR code',
        'or sign in with email',
        'Enter a community link',
        'Create a community',
      ]) {
        expect(find.text(other), findsNothing, reason: other);
      }

      // The first join is cancelled after its probe bound the new key. The
      // retry must reuse that key, which exists only in the pending slot.
      _Auth.dropNext = true;
      await harness.signIn();
      expect(await harness.saved(), isEmpty);
      final cancelled = harness.probes.single.community;
      expect(tenant.bound, cancelled.pubkey);
      await harness.signIn();

      final login = harness.browserUrls.single;
      expect(login.origin, OrganizationEnvironment.origin!.origin);
      expect(login.path, '/api/goose/v1/auth/login');
      expect(login.queryParameters['product'], 'colmenis');
      final first = await harness.joinedCommunity();
      expect(first.relayUrl, harness.relay);
      expect(first.pubkey, cancelled.pubkey);
      expect(tenant.recoveries, 0);
      // The probe carried the session's assertion, which bound the new key.
      expect(
        harness.probes.last.headers['Nostr-Federated-Identity'],
        'Bearer ${testAssertion('assertion-${first.pubkey}')}',
      );
      expect(tenant.bound, first.pubkey);
      expect(harness.accounts.last.account, isNotNull);

      // The app backed the new key up to the organization on its own.
      expect(tenant.backups.keys, [first.pubkey]);
      expect(
        tenant.backups[first.pubkey],
        AccountIdentityStore.keysForNsec(first.nsec!).secret,
      );

      // Sign out, at the bottom of Settings, removes the community; the
      // landing that replaces Home then ends the session. Clearing the
      // notification extension's copy fails, so the session stays live.
      const push = MethodChannel('colmenis/push');
      final messenger = tester.binding.defaultBinaryMessenger;
      var extensionFails = true;
      messenger.setMockMethodCallHandler(push, (call) async {
        final args = call.arguments;
        if (extensionFails &&
            args is Map &&
            args['section'] == 'organizationSession' &&
            args['credential'] == null) {
          throw PlatformException(code: 'unavailable');
        }
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(push, null));
      await harness.open(child: const _SignedInGate());
      await harness.settle();
      await tester.tap(find.text('Home'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.byKey(const Key('settings-sign-out')),
        200,
        scrollable: find
            .descendant(
              of: find.byType(SettingsPage),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.tap(find.byKey(const Key('settings-sign-out')));
      await tester.pumpAndSettle();
      // Only iOS shares the session with its notification extension.
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      await tester.tap(find.widgetWithText(FilledButton, 'Sign out'));
      await harness.settle();
      expect(await harness.saved(), isEmpty);
      // The key stays on this device: sign-in must not depend on the backup,
      // which a device without HPKE sealing never uploads.
      tenant.backups.clear();
      // Signing out closes Settings, uncovering the Sign in landing.
      expect(find.byType(SettingsPage), findsNothing);
      expect(find.text('Sign in'), findsOneWidget);
      expect(harness.accounts.last.account, isNotNull);
      extensionFails = false;

      // Sign in must go through single sign-on again rather than reuse the
      // credential that sign-out was retiring.
      await harness.signIn();
      debugDefaultTargetPlatformOverride = null;
      expect(harness.browserUrls, hasLength(2));
      final second = await harness.joinedCommunity();
      expect(second.pubkey, first.pubkey);
      expect(tenant.recoveries, 0);
      // The session sign-out retired is revoked on the server, not only
      // forgotten here.
      expect(tenant.loggedOut, ['session-0']);
    },
    skip: skip,
  );

  testWidgets('an account without access is told to contact an administrator', (
    tester,
  ) async {
    FlutterSecureStorage.setMockInitialValues({});
    final tenant = _Tenant();
    final harness = _Harness(tester, tenant, refuseSignIn: true);
    await harness.open();
    await harness.signIn();

    expect(
      find.text(
        'Your account doesn’t have access to Colmenis. '
        'Contact your administrator.',
      ),
      findsOneWidget,
    );
    expect(tenant.sessions, 0);
    expect(await harness.saved(), isEmpty);
  }, skip: skip);

  // Each row starts signed out with [stored] communities on other relays,
  // which an internal build keeps but hides.
  final rows =
      <
        ({
          String name,
          String? Function(nostr.Keys stored) bound,
          bool backedUp,
          String? expectedError,
          bool picks,
        })
      >[
        (
          name: 'bound to a key on this device uses it without recovery',
          bound: (stored) => stored.public,
          backedUp: false,
          expectedError: null,
          picks: false,
        ),
        (
          name: 'bound to a key only in the organization backup recovers it',
          bound: (_) => _otherKey.public,
          backedUp: true,
          expectedError: null,
          picks: false,
        ),
        (
          name: 'bound to a key with no backup says it cannot restore',
          bound: (_) => _otherKey.public,
          backedUp: false,
          expectedError:
              'Couldn’t restore your organization identity on this device. '
              'Sign in on a device that has it, then try again.',
          picks: false,
        ),
        (
          name: 'unbound with saved keys offers them, then joins',
          bound: (_) => null,
          backedUp: false,
          expectedError: null,
          picks: true,
        ),
      ];
  for (final row in rows) {
    testWidgets(row.name, (tester) async {
      FlutterSecureStorage.setMockInitialValues({});
      final stored = nostr.Keys.generate();
      await CommunityStorage(visible: (_) => true).saveAll([
        Community.create(
          name: 'Elsewhere',
          relayUrl: 'wss://relay.example.net',
          pubkey: stored.public,
          nsec: stored.nsec,
        ),
      ]);
      final tenant = _Tenant()..bound = row.bound(stored);
      if (row.backedUp) tenant.backups[_otherKey.public] = _otherKey.secret;
      final harness = _Harness(tester, tenant);
      await harness.open();
      await harness.signIn();

      if (row.picks) {
        await tester.tap(find.bySemanticsLabel(RegExp('^Use ')));
        await tester.pumpAndSettle();
      }
      // Recovery always follows its own step-up sign-in, never the session's.
      expect(tenant.refusedRecoveries, 0);
      final recovering = row.bound(stored) == _otherKey.public;
      expect(harness.browserUrls.map((url) => url.queryParameters['purpose']), [
        null,
        if (recovering) 'nsec_recovery',
      ]);
      expect(tenant.recoveries, recovering ? 1 : 0);
      if (row.expectedError != null) {
        expect(find.text(row.expectedError!), findsOneWidget);
        expect(harness.probes, isEmpty);
        expect(await harness.saved(), isEmpty);
        return;
      }
      final joined = await harness.joinedCommunity();
      final expected = tenant.bound ?? stored.public;
      expect(joined.pubkey, expected);
      expect(tenant.bound, expected);
      expect(
        harness.probes.single.headers['Nostr-Federated-Identity'],
        'Bearer ${testAssertion('assertion-$expected')}',
      );
      expect(tenant.recoveries, row.backedUp ? 1 : 0);
    }, skip: skip);
  }

  testWidgets(
    'a cancelled recovery step-up stops without recovering or an error',
    (tester) async {
      FlutterSecureStorage.setMockInitialValues({});
      final tenant = _Tenant()..bound = _otherKey.public;
      tenant.backups[_otherKey.public] = _otherKey.secret;
      final harness = _Harness(tester, tenant, cancelStepUp: true);
      await harness.open();
      await harness.signIn();
      expect(
        harness.browserUrls.last.queryParameters['purpose'],
        'nsec_recovery',
      );
      expect(tenant.recoveries + tenant.refusedRecoveries, 0);
      expect(await harness.saved(), isEmpty);
      expect(find.textContaining('Couldn’t'), findsNothing);
      expect(find.text('Sign in'), findsOneWidget);
    },
    skip: skip,
  );

  testWidgets('a step-up the tenant no longer honors asks to sign in again', (
    tester,
  ) async {
    FlutterSecureStorage.setMockInitialValues({});
    final tenant = _Tenant()
      ..bound = _otherKey.public
      ..expireStepUps = true;
    tenant.backups[_otherKey.public] = _otherKey.secret;
    final harness = _Harness(tester, tenant);
    await harness.open();
    await harness.signIn();
    expect(tenant.refusedRecoveries, 1);
    expect(
      find.text(
        'Your sign-in to restore your identity expired. Sign in again.',
      ),
      findsOneWidget,
    );
    expect(await harness.saved(), isEmpty);
  }, skip: skip);

  testWidgets('Sign in enters the first community the organization lists', (
    tester,
  ) async {
    FlutterSecureStorage.setMockInitialValues({});
    final domain = OrganizationEnvironment.relayHosts.first;
    final tenant = _Tenant()
      ..joined = ['acme-general.$domain', 'acme-random.$domain'];
    final harness = _Harness(tester, tenant);
    await harness.open();
    await harness.signIn();

    final joined = await harness.joinedCommunity();
    expect(joined.relayUrl, 'wss://acme-general.$domain');
    expect(
      harness.probes.single.headers['Nostr-Federated-Identity'],
      'Bearer ${testAssertion('assertion-${joined.pubkey}')}',
    );
  }, skip: skip);

  testWidgets('a member with no community is told to ask an administrator', (
    tester,
  ) async {
    FlutterSecureStorage.setMockInitialValues({});
    final tenant = _Tenant()..joined = [];
    final harness = _Harness(tester, tenant);
    await harness.open();
    await harness.signIn();

    expect(
      find.text(
        'You are not a member of any community in your organization yet. '
        'Ask an administrator to add you.',
      ),
      findsOneWidget,
    );
    expect(harness.probes, isEmpty);
    expect(await harness.saved(), isEmpty);
  }, skip: skip);

  testWidgets('an account with no organization sees what to do, not a join', (
    tester,
  ) async {
    FlutterSecureStorage.setMockInitialValues({});
    // Tall enough that every control is on screen without scrolling.
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final domain = OrganizationEnvironment.relayHosts.first;
    final tenant = _Tenant()
      ..needsOrganization = true
      ..joined = [];
    final harness = _Harness(tester, tenant);
    await harness.open();
    await harness.signIn();

    expect(find.byKey(const Key('no-organization-title')), findsOneWidget);
    expect(find.textContaining('desktop or web'), findsOneWidget);
    expect(find.text('Sign in'), findsNothing);
    expect(harness.probes, isEmpty);
    expect(await harness.saved(), isEmpty);

    // The invitation was accepted elsewhere: checking again joins.
    tenant
      ..needsOrganization = false
      ..joined = ['acme-general.$domain'];
    await tester.tap(find.byKey(const Key('no-organization-check-again')));
    await tester.pumpAndSettle();
    await harness.settle();
    expect(
      (await harness.joinedCommunity()).relayUrl,
      'wss://acme-general.$domain',
    );
  }, skip: skip);

  testWidgets('Sign out on that screen returns to Sign in', (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    // Tall enough that every control is on screen without scrolling.
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final tenant = _Tenant()
      ..needsOrganization = true
      ..joined = [];
    final harness = _Harness(tester, tenant);
    await harness.open();
    await harness.signIn();
    expect(find.byKey(const Key('no-organization-title')), findsOneWidget);

    await tester.tap(find.byKey(const Key('no-organization-sign-out')));
    await harness.settle();

    expect(find.byKey(const Key('no-organization-title')), findsNothing);
    expect(find.text('Sign in'), findsOneWidget);
    expect(harness.accounts.last.account, isNull);
  }, skip: skip);

  test('communities on other relays stay stored but hidden and are never '
      'queried', () async {
    FlutterSecureStorage.setMockInitialValues({});
    final storage = CommunityStorage();
    final keys = nostr.Keys.generate();
    final organization = Community.create(
      name: 'Organization',
      relayUrl: 'wss://${OrganizationEnvironment.relayHosts.first}',
    );
    final other = Community.create(
      name: 'Other',
      relayUrl: 'wss://relay.example.net',
      pubkey: keys.public,
      nsec: keys.nsec,
    );
    final everything = CommunityStorage(visible: (_) => true);
    await everything.saveAll([other, organization]);

    expect((await storage.loadAll()).map((item) => item.id), [organization.id]);

    // A saved identity's profile is never fetched from a hidden relay.
    final queried = <String>[];
    await DeviceIdentitySource().loadProfile(keys.public, (config) async {
      queried.add(config.baseUrl);
      return null;
    });
    expect(queried, isEmpty);

    // Removing the organization's community keeps the hidden one stored.
    await storage.remove(organization.id);
    expect(await storage.loadAll(), isEmpty);
    expect((await everything.loadAll()).map((item) => item.id), [other.id]);
  }, skip: skip);
}

final _otherKey = nostr.Keys.generate();

/// The organization's Builderlab at its HTTP boundary: one member whose
/// account binds the key of its first relay assertion and refuses any other.
/// It holds each backup as the secret key hex that the app sealed for it.
class _Tenant {
  String? bound;
  final backups = <String, String>{};
  String? sealed;
  var enrollments = 0;
  var recoveries = 0;

  /// Recoveries refused for want of a fresh `purpose=nsec_recovery` sign-in.
  var refusedRecoveries = 0;
  var sessions = 0;

  /// Session credentials revoked with `v1/auth/logout`.
  final loggedOut = <String>[];

  /// The hosts `communities/joined` lists for the member; null answers 404, as
  /// a Builderlab that predates organizations does.
  List<String>? joined;

  /// The account belongs to no organization yet, as `me` reports it.
  var needsOrganization = false;

  /// The session of the latest step-up sign-in, which may recover once.
  String? recoveryTicket;

  /// Step-ups expire before their recovery arrives, as after five minutes.
  var expireStepUps = false;
  final expiry = DateTime.now().toUtc().add(const Duration(days: 1));

  late final client = MockClient((request) async {
    expect(request.url.origin, OrganizationEnvironment.origin!.origin);
    final path = request.url.path.replaceFirst('/api/goose', '');
    final Object result;
    switch (path) {
      case '/v1/auth/login/exchange':
        final code = (jsonDecode(request.body) as Map)['code'];
        final credential = 'session-${sessions++}';
        if (code == _Browser.stepUpCode && !expireStepUps) {
          recoveryTicket = credential;
        }
        result = {
          'session_credential': credential,
          'expires_at': expiry.toIso8601String(),
        };
      case '/v1/auth/me':
        result = {
          'subject': 'member',
          'expires_at': expiry.toIso8601String(),
          if (needsOrganization)
            'account_status': 'ACCOUNT_STATUS_NEEDS_ORGANIZATION',
        };
      case '/v1/colmenis/communities/joined':
        final hosts = joined;
        if (hosts == null) return http.Response('{}', 404);
        result = {
          'communities': [
            for (final host in hosts)
              {
                'id': host,
                'name': host.split('.').first,
                'normalized_host': host,
                'archived_at': null,
              },
          ],
        };
      case '/v1/colmenis/nostr-identities/current':
        result = {
          'identity': bound == null ? null : {'pubkey_hex': bound},
        };
      case '/v1/colmenis/nostr-identities/challenge':
        result = {
          'challenge_id': '00000000-0000-4000-8000-000000000001',
          'nonce': 'n' * 43,
          'verification_code': '123456',
          'origin': OrganizationEnvironment.origin!.toString(),
          'expires_at': expiry.toIso8601String(),
        };
      case '/v1/colmenis/nostr-identities/verify':
        final body = jsonDecode(request.body) as Map;
        final event = jsonDecode(body['signed_payload'] as String) as Map;
        final pubkey = event['pubkey'] as String;
        bound ??= pubkey;
        if (bound != pubkey) return http.Response('{}', 409);
        result = {
          'identity': {'pubkey_hex': pubkey},
        };
      case '/v1/auth/logout':
        loggedOut.add(request.headers['X-BB-Session-Credential']!);
        return http.Response('', 204);
      case '/v1/colmenis/identity/assertions':
        final pubkey =
            (jsonDecode(request.body) as Map)['nostr_pubkey'] as String;
        // The issuer binds no key on a bare assertion request.
        if (bound != pubkey) return http.Response('{}', 403);
        result = {
          'assertion': testAssertion('assertion-$pubkey'),
          'expires_at': expiry.millisecondsSinceEpoch ~/ 1000,
          'nostr_pubkey': pubkey,
        };
      case '/v1/colmenis/nsec-backups/status':
        result = {
          'backup_nostr_pubkeys': backups.keys.toList(),
          'current_nostr_pubkey': bound,
        };
      case '/v1/colmenis/nsec-backups/enrollment':
        enrollments++;
        result = {
          'version': 1,
          'suite': {'kem_id': 16, 'kdf_id': 1, 'aead_id': 2},
          'recipient_key_id': 'test-key',
          'service_namespace': 'colmenis',
          'owner_id': 'member',
          'backup_id':
              '12345678-1234-1234-1234-${enrollments.toString().padLeft(12, '0')}',
          'nostr_pubkey': bound,
          'recipient_public_key': base64Url
              .encode([4, ...List.filled(64, 1)])
              .replaceAll('=', ''),
        };
      case '/v1/colmenis/nsec-backups':
        final envelope = jsonDecode(request.body) as Map;
        backups[envelope['nostr_pubkey'] as String] = sealed!;
        result = {'stored': true, 'backup_id': envelope['backup_id']};
      case '/v1/colmenis/nsec-backups/recovery':
        final credential = request.headers['X-BB-Session-Credential'];
        if (credential == null || credential != recoveryTicket) {
          refusedRecoveries++;
          return http.Response(
            jsonEncode({
              'error': {'code': 'step_up_required', 'message': 'step up'},
            }),
            403,
          );
        }
        recoveryTicket = null;
        recoveries++;
        result = {
          'backups': [
            for (final MapEntry(key: pubkey, value: secret) in backups.entries)
              {
                'backup_id': 'backup-$pubkey',
                'nostr_pubkey': pubkey,
                'secret_key': base64Url
                    .encode(_hexBytes(secret))
                    .replaceAll('=', ''),
              },
          ],
          'failed_backup_ids': <String>[],
        };
      default:
        return http.Response('{}', 404);
    }
    return http.Response(
      jsonEncode(result),
      200,
      headers: {'content-type': 'application/json'},
    );
  });

  static List<int> _hexBytes(String hex) => [
    for (var i = 0; i < hex.length; i += 2)
      int.parse(hex.substring(i, i + 2), radix: 16),
  ];
}

class _Harness {
  _Harness(
    this.tester,
    this.tenant, {
    this.cancelStepUp = false,
    this.refuseSignIn = false,
  });
  final WidgetTester tester;
  final _Tenant tenant;

  /// The member dismisses the step-up sign-in's browser.
  final bool cancelStepUp;

  /// Builderlab refuses the sign-in with `access_denied`, as for an account
  /// without the role that grants access.
  final bool refuseSignIn;
  final relay = 'wss://${OrganizationEnvironment.relayHosts.first}';
  final browserUrls = <Uri>[];
  final probes = <({Community community, Map<String, String> headers})>[];
  final accounts = <BuilderlabAccountClient>[];

  Future<List<Community>> saved() => CommunityStorage().loadAll();

  /// The organization's community, durably saved by the join.
  Future<Community> joinedCommunity() async {
    final communities = await saved();
    expect(communities, hasLength(1));
    expect(probes.last.community.nsec, communities.single.nsec);
    return communities.single;
  }

  Future<void> open({Widget child = const OnboardingAppEntry()}) async {
    final origin = OrganizationEnvironment.origin!;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('colmenis/browser_auth'),
      (_) async => null,
    );
    // Sealing records the plaintext so the fake tenant can later recover it.
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('colmenis/hosted_hpke'),
      (call) async {
        if (call.method == 'isSupported') return true;
        final plaintext = (call.arguments as Map)['plaintext'] as Uint8List;
        tenant.sealed = [
          for (final byte in plaintext) byte.toRadixString(16).padLeft(2, '0'),
        ].join();
        return {
          'enc': Uint8List.fromList([4, ...List.filled(64, 2)]),
          'ciphertext': Uint8List(48),
        };
      },
    );
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(
      WidgetHelpers.testable(
        disableAnimations: true,
        overrides: [
          organizationAccountProvider.overrideWith((ref) {
            final account = BuilderlabAccountClient(
              accountOrigin: origin,
              httpClient: tenant.client,
              onSessionChanged: (credential) =>
                  shareOrganizationSessionWithNotifications(
                    origin: origin,
                    credential: credential,
                    relayHosts: OrganizationEnvironment.relayHosts,
                  ),
            );
            accounts.add(account);
            ref.onDispose(account.dispose);
            return account;
          }),
          organizationSignInProvider.overrideWith((ref) {
            final signIn = OrganizationSignIn(
              account: ref.watch(organizationAccountProvider)!,
              browser: _Browser(
                (url) {
                  browserUrls.add(url);
                  if (url.queryParameters['purpose'] == 'nsec_recovery') {
                    if (cancelStepUp) {
                      throw PlatformException(code: 'cancelled');
                    }
                  }
                },
                origin: origin,
                refuse: refuseSignIn,
              ),
              reconnect: () async {},
            );
            ref.onDispose(signIn.dispose);
            signIn.initialize();
            return signIn;
          }),
          relayProbeProvider.overrideWithValue(
            (community, headers) async =>
                probes.add((community: community, headers: headers)),
          ),
          authProvider.overrideWith(_Auth.new),
          communityStorageProvider.overrideWithValue(CommunityStorage()),
        ],
        child: child,
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> signIn() async {
    await tester.tap(find.text('Sign in'));
    await tester.pumpAndSettle();
    await settle();
  }

  /// Secure storage and HTTP complete outside the fake clock.
  Future<void> settle() async {
    for (var i = 0; i < 5; i++) {
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pumpAndSettle();
    }
  }
}

/// Home while the organization's community is saved, else the landing, as
/// the app's root does.
class _SignedInGate extends ConsumerWidget {
  const _SignedInGate();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // As HostedAppGate does, keep the organization session alive under Home.
    ref.watch(organizationSignInProvider);
    return ref
        .watch(activeCommunityProvider)
        .when(
          data: (community) => community == null
              ? const OnboardingAppEntry()
              : TextButton(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => SettingsPage(
                        profileHeader: const SizedBox.shrink(),
                        identityRecoveryPageBuilder: (_) =>
                            const SizedBox.shrink(),
                      ),
                    ),
                  ),
                  child: const Text('Home'),
                ),
          loading: () => const SizedBox.shrink(),
          error: (_, _) => const SizedBox.shrink(),
        );
  }
}

class _Browser extends BrowserAuth {
  _Browser(void Function(Uri) onStart, {super.origin, bool refuse = false})
    : super(
        openBrowser: (uri) async {
          onStart(uri);
          return Uri.parse(BrowserAuth.callback)
              .replace(
                queryParameters: {
                  'state': uri.queryParameters['state']!,
                  if (refuse)
                    'error': 'access_denied'
                  else
                    'code': uri.queryParameters['purpose'] == 'nsec_recovery'
                        ? stepUpCode
                        : 'synthetic-code',
                },
              )
              .toString();
        },
      );

  /// The code a `purpose=nsec_recovery` sign-in returns.
  static const stepUpCode = 'step-up-code';
  @override
  Future<void> initialize() async {}
}

/// Admission at the relay boundary: saves the community as the real
/// notifier does once the relay accepts it.
class _Auth extends AuthNotifier {
  /// The next admission returns without saving, as a cancelled one does.
  static var dropNext = false;

  @override
  Future<AuthState> build() async =>
      const AuthState(status: AuthStatus.unauthenticated);

  @override
  Future<void> authenticateWithCommunity(
    Community community, {
    bool Function()? shouldContinue,
    bool activate = true,
  }) async {
    if (dropNext) {
      dropNext = false;
      return;
    }
    final storage = CommunityStorage();
    await storage.saveAll([...await storage.loadAll(), community]);
  }
}
