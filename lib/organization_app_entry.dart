import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'features/onboarding/no_organization_page.dart';
import 'features/onboarding/self_hosted_entry_sheet.dart';
import 'features/pairing/pairing_page.dart';
import 'shared/auth/auth_provider.dart';
import 'shared/community/community.dart';
import 'shared/community/community_provider.dart';
import 'shared/hosted/account_identity_store.dart';
import 'shared/hosted/browser_auth.dart';
import 'shared/hosted/builderlab_account.dart';
import 'shared/hosted/organization_directory.dart';
import 'shared/hosted/hosted_relay_auth.dart';
import 'shared/hosted/organization_environment.dart';
import 'shared/hosted/organization_sign_in.dart';
import 'shared/hosted/organization_identity.dart';

/// An internal build's landing: one "Sign in" that goes to the organization's
/// single sign-on, then joins one of the member's communities.
///
/// With a [targetRelay], it instead enters that community of a signed-in member (the
/// organization and community selectors use it) and never ends the session.
class OrganizationAppEntry extends HookConsumerWidget {
  const OrganizationAppEntry({super.key, this.targetRelay});

  /// The `wss://` community to enter. Null on the landing, which enters the
  /// first community the organization lists for the member.
  final String? targetRelay;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final signIn = ref.watch(organizationSignInProvider)!;
    useListenable(signIn);
    final joining = useState(false);
    final starting = useRef(false);
    final joinFailed = useState<_JoinFailure?>(null);
    // Set by a tap, so restoring a saved session never joins on its own.
    final joinRequested = useRef(false);
    final adding = targetRelay != null;
    final autoJoined = useRef(false);
    // The account belongs to no organization, so there is nothing to join.
    final needsOrganization = useState(false);
    final checking = useState(false);

    Future<void> join() async {
      if (joining.value) return;
      joinRequested.value = false;
      joining.value = true;
      joinFailed.value = null;
      bool current() => context.mounted;
      final entry = ref.read(selfHostedEntryProvider);
      final account = ref.read(organizationAccountProvider)!;
      final storage = ref.read(communityStorageProvider);
      try {
        if (!adding && account.account?.needsOrganization == true) {
          needsOrganization.value = true;
          return;
        }
        final relay = await _entryRelay(account, targetRelay);
        if (!current()) return;
        if (relay == null) {
          joinFailed.value = _JoinFailure.noCommunity;
          return;
        }
        final bound = await organizationBoundPubkey(account);
        if (!current()) return;
        Community community;
        if (bound != null) {
          // The relay admits only the bound key: use this device's copy, or
          // the organization's backup of it. Never offer or create another.
          try {
            community = await entry.prepare(
              relay: relay,
              name: '',
              savedPubkey: bound,
              isCurrent: current,
            );
          } on AccountIdentityFailure catch (error) {
            if (error != AccountIdentityFailure.absent) rethrow;
            final String? nsec;
            try {
              nsec = await recoverOrganizationKey(
                account,
                bound,
                stepUp: signIn.stepUpForRecovery,
              );
            } on OrganizationRecoveryFailure catch (error) {
              // A cancelled or failed step-up already shows its own state.
              if (error == OrganizationRecoveryFailure.stepUpExpired &&
                  current()) {
                joinFailed.value = _JoinFailure.stepUpExpired;
              }
              return;
            }
            if (!current()) return;
            if (nsec == null) {
              joinFailed.value = _JoinFailure.notRestored;
              return;
            }
            community = await entry.prepare(
              relay: relay,
              name: '',
              nsec: nsec,
              isCurrent: current,
            );
          }
        } else {
          try {
            community = await entry.prepare(
              relay: relay,
              name: '',
              create: true,
              isCurrent: current,
            );
          } on AccountIdentityFailure catch (error) {
            // Saved identities exist: the member picks one or a new key, which
            // the organization binds at its first assertion.
            if (error != AccountIdentityFailure.absent || !context.mounted) {
              rethrow;
            }
            await showSelfHostedEntry(context, relay: relay, name: '');
            return;
          }
        }
        if (!current()) return;
        await ref
            .read(authProvider.notifier)
            .authenticateWithCommunity(community, shouldContinue: current);
        // Admission can return early after cancellation. Check the durable
        // record before retiring the only retry copy of a generated key.
        final saved = await storage.loadAll();
        if (saved.any(
          (item) => item.id == community.id && item.nsec == community.nsec,
        )) {
          await entry.complete(community);
          if (adding && context.mounted) Navigator.of(context).pop();
        }
      } catch (error) {
        debugPrint('Organization community entry failed: $error');
        if (context.mounted) joinFailed.value = _JoinFailure.failed;
      } finally {
        if (context.mounted) joining.value = false;
      }
    }

    // Reads the account again, for example after the member accepted an
    // invitation in the browser, and joins once an organization exists.
    Future<void> recheck() async {
      if (checking.value) return;
      checking.value = true;
      try {
        final current = await ref.read(organizationAccountProvider)!.restore();
        if (!context.mounted) return;
        if (current != null && !current.needsOrganization) {
          needsOrganization.value = false;
          unawaited(join());
        }
      } on AccountFailure {
        // Offline or unavailable: the member stays here and can retry.
      } finally {
        if (context.mounted) checking.value = false;
      }
    }

    // This landing shows only without the organization's community, so the
    // member has signed out: end the session rather than reuse it.
    useEffect(() {
      if (!adding) unawaited(signIn.signOut());
      return null;
    }, [signIn]);

    useEffect(() {
      // Entering a chosen community needs no further tap once signed in.
      final autoJoin =
          adding &&
          !autoJoined.value &&
          signIn.status == OrganizationSessionStatus.signedIn;
      if (autoJoin) autoJoined.value = true;
      if ((joinRequested.value || autoJoin) &&
          signIn.status == OrganizationSessionStatus.signedIn) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (context.mounted) unawaited(join());
        });
      }
      if (signIn.status == OrganizationSessionStatus.signedOut) {
        joinRequested.value = false;
        needsOrganization.value = false;
      }
      return null;
    }, [signIn.status]);

    final busy =
        joining.value ||
        signIn.status == OrganizationSessionStatus.checking ||
        signIn.status == OrganizationSessionStatus.signingIn;
    final status =
        switch (joinFailed.value) {
          _JoinFailure.failed =>
            'Couldn’t connect to your organization. Try again.',
          _JoinFailure.notRestored =>
            'Couldn’t restore your organization identity on this device. '
                'Sign in on a device that has it, then try again.',
          _JoinFailure.stepUpExpired =>
            'Your sign-in to restore your identity expired. Sign in again.',
          _JoinFailure.noCommunity =>
            'You are not a member of any community in your organization yet. '
                'Ask an administrator to add you.',
          null => null,
        } ??
        switch (signIn.failure) {
          // Signing in again cannot help: only an administrator can.
          BrowserAuthFailure.accessDenied =>
            'Your account doesn’t have access to Colmenis. '
                'Contact your administrator.',
          _ => switch (signIn.failureCode) {
            null => null,
            final code => 'Couldn’t sign in ($code). Try again.',
          },
        };

    if (needsOrganization.value &&
        signIn.status == OrganizationSessionStatus.signedIn) {
      return NoOrganizationPage(
        email: ref.read(organizationAccountProvider)?.account?.email,
        checking: checking.value,
        onCheckAgain: () => unawaited(recheck()),
        onSignOut: () => unawaited(signIn.signOut()),
      );
    }

    return PairingPage(
      connectionLanding: true,
      showConnectionOptions: false,
      addingCommunity: adding,
      onWelcomeBack: adding ? () => Navigator.of(context).maybePop() : null,
      accountStatus: status,
      signInBusy: busy,
      onSignIn: () {
        if (signIn.status == OrganizationSessionStatus.signedIn) {
          unawaited(join());
          return;
        }
        if (starting.value) return;
        starting.value = true;
        joinRequested.value = true;
        joinFailed.value = null;
        unawaited(() async {
          // A device without any key will recover the organization's backup:
          // ask for that step-up in this first login, not a second one.
          var forRecovery = false;
          try {
            forRecovery = await deviceNeedsOrganizationRecovery(
              ref.read(selfHostedEntryProvider),
            );
          } catch (_) {
            // Plain sign-in; recovery steps up on its own if needed.
          }
          starting.value = false;
          if (!context.mounted) return;
          await signIn.signIn(forRecovery: forRecovery);
        }());
      },
    );
  }
}

enum _JoinFailure { failed, notRestored, stepUpExpired, noCommunity }

/// The community to enter: [requested], else the first the organization lists
/// for the member. Null when it lists none. A Builderlab that cannot list them
/// leaves the build's configured relay host, which is itself the community of
/// a single-community organization.
Future<String?> _entryRelay(
  BuilderlabAccountClient account,
  String? requested,
) async {
  if (requested != null) return requested;
  try {
    final communities = await loadOrganizationCommunities(account);
    return communities.firstOrNull?.relayUrl;
  } on AccountFailure {
    return 'wss://${OrganizationEnvironment.relayHosts.first}';
  }
}
