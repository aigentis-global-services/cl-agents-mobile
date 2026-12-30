import 'package:flutter/material.dart';

import '../../shared/l10n/l10n.dart';

import 'package:flutter/foundation.dart';

import '../../shared/identity_transfer/native_community_entry.dart';

import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:colmenis/shared/theme/colmenis_icons.dart';

import '../../shared/theme/theme.dart';
import '../../shared/widgets/colmenis_loading_indicator.dart';
import '../../shared/widgets/modal_presentation.dart';
import '../pairing/pairing_page.dart';
import 'invite_join_provider.dart';

Future<bool?> showInviteJoinSheet(BuildContext context) async {
  final l10n = context.l10n;
  final container = ProviderScope.containerOf(context);
  final state = container.read(inviteJoinProvider);
  if (defaultTargetPlatform == TargetPlatform.iOS &&
      state.status == InviteJoinStatus.confirming &&
      !state.isStarterSetupRecovery) {
    final joined = await NativeCommunityEntry.show(
      name: state.host ?? l10n.invitesUnknownCommunity,
      dark: Theme.of(context).brightness == Brightness.dark,
      primaryArgb: Theme.of(context).colorScheme.primary.toARGB32(),
      onPrimaryArgb: Theme.of(context).colorScheme.onPrimary.toARGB32(),
      choices: const [],
      connect: (_, _, _, _) async {},
      confirmInvite: () async {
        final before = container.read(inviteJoinProvider);
        final notifier = container.read(inviteJoinProvider.notifier);
        if (before.requiresPolicyAcceptance) {
          return await notifier.openPolicyAcceptance()
              ? {'redirected': true}
              : {'error': container.read(inviteJoinProvider).errorMessage};
        }
        if (before.requiresFreshInvite) {
          return {'error': before.errorMessage ?? l10n.invitesOpenFresh};
        }
        await container.read(inviteJoinProvider.notifier).confirmJoin();
        final result = container.read(inviteJoinProvider);
        if (result.requiresPolicyAcceptance &&
            await notifier.openPolicyAcceptance()) {
          return {'redirected': true};
        }
        return result.status == InviteJoinStatus.success
            ? {'joined': true}
            : {
                'error':
                    container.read(inviteJoinProvider).errorMessage ??
                    l10n.invitesJoinFailed,
                if (result.requiresPolicyAcceptance)
                  'actionTitle': l10n.invitesReviewRequirements,
              };
      },
    );
    if (joined == false) return false;
    if (!context.mounted) return joined;
    // Preserve the existing success screen and starter-channel destination.
  }
  return showColmenisModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    // The route remains a normal modal while idle, but its contents install a
    // PopScope once a membership claim or starter setup begins. Keep drag and
    // the shared close affordance out of this sheet so they cannot bypass that
    // in-flight guard.
    enableDrag: false,
    showCloseButton: false,
    builder: (_) => const _InviteJoinSheetRoute(),
  );
}

class _InviteJoinSheetRoute extends ConsumerWidget {
  const _InviteJoinSheetRoute();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isClaiming =
        ref.watch(inviteJoinProvider).status == InviteJoinStatus.claiming;
    return PopScope(canPop: !isClaiming, child: const InviteJoinSheet());
  }
}

class InviteJoinSheet extends ConsumerWidget {
  const InviteJoinSheet({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final state = ref.watch(inviteJoinProvider);
    final isClaiming = state.status == InviteJoinStatus.claiming;
    final isStarterSetupRecovery = state.isStarterSetupRecovery;
    final host = state.host ?? l10n.invitesUnknownHost;
    final derivedName = state.communityName;
    final primaryLabel = state.requiresPolicyAcceptance
        ? l10n.invitesReviewRequirements
        : switch ((isClaiming, isStarterSetupRecovery, state.status)) {
            (true, true, _) => l10n.invitesFinishingSetupEllipsis,
            (true, false, _) => l10n.invitesJoining,
            (false, true, InviteJoinStatus.error) => l10n.invitesRetrySetup,
            (false, true, _) => l10n.invitesFinishSettingUp,
            _ => l10n.invitesJoin,
          };

    if (state.status == InviteJoinStatus.success) {
      return _InviteJoinSuccess(
        host: host,
        communityName: derivedName,
        hasFocusChannel: state.focusChannelId != null,
      );
    }

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(Grid.sm, 0, Grid.sm, Grid.sm),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Icon(
              ColmenisIcons.userPlus,
              size: 40,
              color: context.colors.primary,
            ),
            const SizedBox(height: Grid.sm),
            Text(
              isStarterSetupRecovery
                  ? l10n.invitesFinishSettingUp
                  : l10n.invitesJoinTitle,
              style: context.textTheme.titleLarge,
            ),
            const SizedBox(height: Grid.xxs),
            Text(
              l10n.invitesCheckRelayHost,
              style: context.textTheme.bodyMedium?.copyWith(
                color: context.colors.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: Grid.xs),
            Container(
              padding: const EdgeInsets.all(Grid.twelve),
              decoration: BoxDecoration(
                color: context.colors.surfaceContainerHighest.withValues(
                  alpha: 0.7,
                ),
                borderRadius: BorderRadius.circular(Radii.container),
                border: Border.all(color: context.colors.outlineVariant),
              ),
              child: Text(
                host,
                style: context.textTheme.titleMedium?.copyWith(
                  fontFamily: 'GeistMono',
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            if (derivedName != null && derivedName != host) ...[
              const SizedBox(height: Grid.xxs),
              Text(
                l10n.invitesDisplayName(derivedName),
                style: context.textTheme.bodySmall?.copyWith(
                  color: context.colors.onSurfaceVariant,
                ),
              ),
            ],
            const SizedBox(height: Grid.sm),
            if (isStarterSetupRecovery) ...[
              Text(
                l10n.invitesStarterNeeded,
                style: context.textTheme.bodyMedium?.copyWith(
                  color: context.colors.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: Grid.sm),
            ],
            Text(
              l10n.invitesOnlyCopy,
              style: context.textTheme.bodyMedium?.copyWith(
                color: context.colors.onSurfaceVariant,
              ),
            ),
            if (state.status == InviteJoinStatus.error &&
                state.errorMessage != null) ...[
              const SizedBox(height: Grid.sm),
              Text(
                state.errorMessage!,
                style: context.textTheme.bodySmall?.copyWith(
                  color: context.colors.error,
                ),
              ),
            ],
            const SizedBox(height: Grid.lg),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: isClaiming
                        ? null
                        : () => Navigator.of(context).pop(),
                    child: Text(l10n.invitesCancel),
                  ),
                ),
                const SizedBox(width: Grid.sm),
                Expanded(
                  child: FilledButton.icon(
                    onPressed:
                        isClaiming ||
                            (state.requiresFreshInvite &&
                                !state.requiresPolicyAcceptance)
                        ? null
                        : () async {
                            final notifier = ref.read(
                              inviteJoinProvider.notifier,
                            );
                            if (!state.requiresPolicyAcceptance) {
                              await notifier.confirmJoin();
                            }
                            if (ref
                                    .read(inviteJoinProvider)
                                    .requiresPolicyAcceptance &&
                                await notifier.openPolicyAcceptance() &&
                                context.mounted) {
                              Navigator.of(context).pop(false);
                            }
                          },
                    icon: isClaiming
                        ? SizedBox(
                            width: 16,
                            height: 16,
                            child: ColmenisLoadingIndicator(
                              size: 16,
                              semanticLabel: isStarterSetupRecovery
                                  ? l10n.invitesFinishingSetup
                                  : l10n.invitesJoiningCommunity,
                            ),
                          )
                        : const Icon(ColmenisIcons.check),
                    label: Text(primaryLabel),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _InviteJoinSuccess extends StatelessWidget {
  final String host;
  final String? communityName;
  final bool hasFocusChannel;

  const _InviteJoinSuccess({
    required this.host,
    required this.hasFocusChannel,
    this.communityName,
  });

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(Grid.sm, 0, Grid.sm, Grid.sm),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Icon(
              ColmenisIcons.circleCheck,
              size: 40,
              color: context.colors.primary,
            ),
            const SizedBox(height: Grid.sm),
            Text(
              context.l10n.invitesJoined(communityName ?? host),
              style: context.textTheme.titleLarge,
            ),
            const SizedBox(height: Grid.xs),
            Text(
              context.l10n.invitesOnlyCopy,
              style: context.textTheme.bodyMedium?.copyWith(
                color: context.colors.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: Grid.lg),
            FilledButton.icon(
              onPressed: () {
                Navigator.of(context).pop();
                Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const PairingPage(addingCommunity: true),
                  ),
                );
              },
              icon: const Icon(ColmenisIcons.scanLine),
              label: Text(context.l10n.invitesBackItUpNow),
            ),
            const SizedBox(height: Grid.xs),
            TextButton(
              onPressed: () => Navigator.of(context).pop(hasFocusChannel),
              child: Text(
                hasFocusChannel
                    ? context.l10n.invitesContinueToWelcome
                    : context.l10n.invitesNotNow,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
