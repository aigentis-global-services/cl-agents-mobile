import 'dart:async';

import '../../shared/l10n/l10n.dart';

import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../../shared/hosted/builderlab_account.dart';
import '../../shared/hosted/clock_hint.dart';
import '../../shared/hosted/hosted_relay_auth.dart';
import '../../shared/hosted/organization_sign_in.dart';
import '../../shared/relay/relay_provider.dart';
import '../../shared/relay/relay_session.dart';
import '../../shared/widgets/colmenis_toast.dart';

/// Offers organization sign-in for the active community when it trusts the
/// build's organization. Cached content stays available underneath.
class OrganizationSignInBanner extends HookConsumerWidget {
  const OrganizationSignInBanner({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final signIn = ref.watch(organizationSignInProvider);
    final auth = ref.watch(hostedRelayAuthProvider);
    useListenable(signIn);
    useListenable(auth);
    final config = ref.watch(relayConfigProvider);
    if (signIn == null ||
        !organizationSignInPromptVisible(signIn, auth, config)) {
      return const SizedBox.shrink();
    }
    final relayFailure = organizationRelayFailure(auth, config);
    final l10n = context.l10n;
    final String message;
    final String actionLabel;
    final VoidCallback onAction;
    ({String label, VoidCallback onPressed})? secondaryAction;
    switch (signIn.status) {
      case OrganizationSessionStatus.checking:
        return const SizedBox.shrink();
      case OrganizationSessionStatus.signingIn:
        message = l10n.onboardingOrgFinishSignIn;
        actionLabel = l10n.onboardingOrgCancel;
        onAction = () => unawaited(signIn.cancel());
      case OrganizationSessionStatus.signedOut:
        message = switch (signIn.failureCode) {
          null => l10n.onboardingOrgSignedOut,
          final code => l10n.onboardingOrgSignInFailed(code),
        };
        actionLabel = l10n.onboardingOrgSignIn;
        onAction = () => unawaited(signIn.signIn());
      case OrganizationSessionStatus.signedIn:
        final denied = relayFailure == AccountFailure.denied;
        final clockHint = denied ? auth.failureClockHint : null;
        message = [
          denied ? l10n.onboardingOrgDenied : l10n.onboardingOrgCouldNotConnect,
          if (clockHint != null) clockHintText(l10n, clockHint),
        ].join('\n');
        actionLabel = l10n.onboardingOrgRetry;
        onAction = () =>
            unawaited(ref.read(relaySessionProvider.notifier).reconnect());
        if (denied) {
          secondaryAction = (
            label: l10n.onboardingOrgUseDifferentAccount,
            onPressed: () => unawaited(signIn.changeAccount()),
          );
        }
    }
    return ReconnectCapsule(
      message: message,
      actionLabel: actionLabel,
      onSignIn: onAction,
      destructiveAction: signIn.status == OrganizationSessionStatus.signingIn,
      secondaryAction: secondaryAction,
    );
  }
}
