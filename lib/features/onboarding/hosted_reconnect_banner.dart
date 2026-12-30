import 'dart:async';

import '../../shared/l10n/l10n.dart';

import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../../shared/hosted/builderlab_account.dart';
import '../../shared/hosted/clock_hint.dart';
import '../../shared/widgets/colmenis_toast.dart';
import '../../shared/hosted/hosted_flow.dart';
import '../../shared/hosted/hosted_relay_auth.dart';
import '../../shared/relay/relay_provider.dart';
import '../../shared/relay/relay_session.dart';
import '../../shared/theme/grid.dart';
import '../../shared/theme/app_theme.dart';

/// Leaves cached content and community switching available while disconnected.
class HostedReconnectBanner extends HookConsumerWidget {
  const HostedReconnectBanner({super.key, required this.flow});
  final HostedFlow flow;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auth = ref.watch(hostedRelayAuthProvider);
    useListenable(auth);
    final config = ref.watch(relayConfigProvider);
    // Organization relays have their own sign-in banner.
    final active =
        !auth.organizationProtects(config) &&
        auth.failedRelay == config.baseUrl &&
        auth.failedPubkey == pubkeyFromNsec(config.nsec) &&
        auth.failure != null;
    final signIn = active && auth.failure == AccountFailure.signedOut;
    final changeAccount = auth.failure == AccountFailure.denied;
    final clockHint = changeAccount ? auth.failureClockHint : null;
    return Stack(
      children: [
        ReconnectCapsule(
          visible: signIn,
          onSignIn: () => unawaited(flow.reconnectAccount()),
        ),
        if (active && !signIn)
          Positioned(
            left: Grid.sm,
            right: Grid.sm,
            bottom: 0,
            child: SafeArea(
              child: Material(
                elevation: 4,
                borderRadius: BorderRadius.circular(Radii.lg),
                child: Padding(
                  padding: const EdgeInsets.all(Grid.sm),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        auth.failure == AccountFailure.denied
                            ? context.l10n.onboardingReconnectDenied
                            : context.l10n.onboardingReconnectFailed,
                      ),
                      if (clockHint != null)
                        Text(clockHintText(context.l10n, clockHint)),
                      if (changeAccount)
                        TextButton(
                          onPressed: () => unawaited(
                            ref.read(relaySessionProvider.notifier).reconnect(),
                          ),
                          child: Text(context.l10n.onboardingReconnectRetry),
                        ),
                      TextButton(
                        onPressed: () => unawaited(
                          changeAccount
                              ? flow.reconnectAccount(
                                  changeAccount: changeAccount,
                                )
                              : ref
                                    .read(relaySessionProvider.notifier)
                                    .reconnect(),
                        ),
                        child: Text(
                          changeAccount
                              ? context
                                    .l10n
                                    .onboardingReconnectUseDifferentAccount
                              : context.l10n.onboardingReconnectRetry,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
