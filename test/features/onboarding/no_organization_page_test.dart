import 'package:colmenis/features/onboarding/no_organization_page.dart';
import 'package:colmenis/features/onboarding/organization_invitation.dart';
import 'package:colmenis/shared/deeplink/deep_link.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../../helpers/widget_helpers.dart';

void main() {
  Future<void> pump(
    WidgetTester tester, {
    String? email,
    bool checking = false,
    VoidCallback? onCheckAgain,
    VoidCallback? onSignOut,
    Future<bool> Function(Uri)? launcher,
  }) {
    // Tall enough that every control is on screen without scrolling.
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    return tester.pumpWidget(
      WidgetHelpers.testable(
        disableAnimations: true,
        overrides: [
          if (launcher != null)
            organizationInvitationLauncherProvider.overrideWithValue(launcher),
        ],
        child: NoOrganizationPage(
          email: email,
          checking: checking,
          onCheckAgain: onCheckAgain ?? () {},
          onSignOut: onSignOut ?? () {},
        ),
      ),
    );
  }

  testWidgets('explains that organizations are created on desktop or web', (
    tester,
  ) async {
    await pump(tester, email: 'ana@example.org');

    expect(find.byKey(const Key('no-organization-title')), findsOneWidget);
    final explanation = tester.widget<Text>(
      find.byKey(const Key('no-organization-explanation')),
    );
    expect(explanation.data, contains('signed in as ana@example.org'));
    expect(explanation.data, contains('desktop or web'));
    // Nothing on this screen creates an organization.
    expect(find.textContaining('Create'), findsNothing);
  });

  testWidgets('Check again and Sign out call back, and block while checking', (
    tester,
  ) async {
    var checks = 0;
    var signOuts = 0;
    await pump(
      tester,
      onCheckAgain: () => checks++,
      onSignOut: () => signOuts++,
    );
    await tester.tap(find.byKey(const Key('no-organization-check-again')));
    await tester.tap(find.byKey(const Key('no-organization-sign-out')));
    expect((checks, signOuts), (1, 1));

    await pump(
      tester,
      checking: true,
      onCheckAgain: () => checks++,
      onSignOut: () => signOuts++,
    );
    expect(find.text('Checking…'), findsOneWidget);
    await tester.tap(
      find.byKey(const Key('no-organization-check-again')),
      warnIfMissed: false,
    );
    expect((checks, signOuts), (1, 1));
  });

  testWidgets('a pasted link that is not an invitation shows an error', (
    tester,
  ) async {
    await pump(tester);
    await tester.enterText(
      find.byKey(const Key('organization-invitation-field')),
      'https://evil.example.org/accept',
    );
    await tester.tap(find.byKey(const Key('organization-invitation-submit')));
    await tester.pump();

    expect(
      find.text('This isn’t an invitation link for your organization.'),
      findsOneWidget,
    );
  });

  testWidgets('the invitation opens in the browser only once confirmed', (
    tester,
  ) async {
    final opened = <Uri>[];
    final link = Uri.parse(
      'https://sso.dev.colmenis.ai/realms/colmenis/accept?key=token',
    );
    await tester.pumpWidget(
      WidgetHelpers.testable(
        overrides: [
          organizationInvitationLauncherProvider.overrideWithValue((uri) async {
            opened.add(uri);
            return true;
          }),
        ],
        child: Consumer(
          builder: (context, ref, _) => TextButton(
            onPressed: () => openOrganizationInvitation(
              context,
              ref,
              OrganizationInvitationDeepLink(link),
            ),
            child: const Text('Go'),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Go'));
    await tester.pumpAndSettle();
    expect(find.textContaining('sso.dev.colmenis.ai'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(opened, isEmpty);

    await tester.tap(find.text('Go'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('organization-invitation-open')));
    await tester.pumpAndSettle();
    expect(opened, [link]);
  });
}
