import 'dart:async';

import 'package:colmenis/features/age_gate/age_restriction_page.dart';
import 'package:colmenis/features/onboarding/no_organization_page.dart';
import 'package:colmenis/features/pairing/pairing_page.dart';
import 'package:colmenis/organization_app_entry.dart';
import 'package:colmenis/shared/hosted/browser_auth.dart';
import 'package:colmenis/shared/hosted/organization_sign_in.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/hosted_communities_fixture.dart';
import '../helpers/remote_agents_fixture.dart';
import 'support/harness.dart';
import 'support/world.dart';

class _UnavailableBrowser extends DiscoveryBrowser {
  @override
  Future<void> start(
    Map<String, String> intent, {
    BrowserAuthPurpose? purpose,
  }) async => throw BrowserAuthFailure.unavailable;
}

Future<Shot> _signIn(
  Variant variant, {
  DiscoveryBrowser? browser,
  bool tapSignIn = false,
}) async {
  final registry = FakeRegistry(signedIn: false);
  final signIn = OrganizationSignIn(
    account: registry,
    browser: browser ?? DiscoveryBrowser(),
    reconnect: () async {},
  );
  unawaited(signIn.initialize());
  return Shot(
    overrides: await world(variant, registry: registry, signIn: signIn),
    home: const OrganizationAppEntry(),
    act: tapSignIn
        ? (tester) => tester.tap(find.byType(FilledButton).first)
        : null,
  );
}

void main() {
  setUpAll(setUpScreenshots);

  screen(
    'sign-in',
    area: 'onboarding',
    english: true,
    build: (variant) => _signIn(variant),
  );
  screen(
    'sign-in-in-progress',
    area: 'onboarding',
    build: (variant) => _signIn(variant, tapSignIn: true),
  );
  screen(
    'sign-in-failed',
    area: 'onboarding',
    build: (variant) =>
        _signIn(variant, browser: _UnavailableBrowser(), tapSignIn: true),
  );
  screen(
    'no-organization',
    area: 'onboarding',
    build: (variant) async => Shot(
      overrides: await world(variant),
      home: NoOrganizationPage(
        email: 'mariana@example.com',
        checking: false,
        onCheckAgain: () {},
        onSignOut: () {},
      ),
    ),
  );
  screen(
    'pairing-welcome',
    area: 'onboarding',
    note: 'Public build only; the internal build signs in with SSO.',
    build: (variant) async =>
        Shot(overrides: await world(variant), home: const PairingPage()),
  );
  screen(
    'identity-recovery',
    area: 'onboarding',
    build: (variant) async => Shot(
      overrides: await world(variant),
      home: const PairingPage(
        addingCommunity: true,
        identityRecoveryOnly: true,
      ),
    ),
  );
  screen(
    'age-restriction',
    area: 'onboarding',
    build: (variant) async =>
        Shot(overrides: await world(variant), home: const AgeRestrictionPage()),
  );
}
