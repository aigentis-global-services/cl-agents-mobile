part of '../channels_page.dart';

class _CommunityMenuSheet extends StatelessWidget {
  const _CommunityMenuSheet({
    required this.canInvite,
    required this.onSwitchCommunity,
    this.onSwitchOrganization,
    this.invitePageBuilder,
    this.appearancePageBuilder,
  });

  final bool canInvite;
  final VoidCallback onSwitchCommunity;

  /// Set when the member belongs to several organizations.
  final VoidCallback? onSwitchOrganization;
  final WidgetBuilder? invitePageBuilder;
  final WidgetBuilder? appearancePageBuilder;

  @override
  Widget build(BuildContext context) {
    void openPage(WidgetBuilder builder) {
      final navigator = Navigator.of(context, rootNavigator: true);
      Navigator.of(context).pop();
      navigator.push(MaterialPageRoute<void>(builder: builder));
    }

    Future<void> openSwitcher() async {
      final route = ModalRoute.of(context);
      Navigator.of(context).pop();
      // Let the menu finish dismissing before the grid starts its entrance.
      if (route != null) await route.completed;
      onSwitchCommunity();
    }

    Future<void> openOrganizationSwitcher() async {
      final route = ModalRoute.of(context);
      Navigator.of(context).pop();
      if (route != null) await route.completed;
      onSwitchOrganization?.call();
    }

    return SafeArea(
      child: SingleChildScrollView(
        key: const Key('community-switcher-sheet'),
        padding: const EdgeInsets.symmetric(vertical: Grid.xs),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (appearancePageBuilder != null ||
                (canInvite && invitePageBuilder != null))
              AppListCard(
                label: context.l10n.channelsCommunitySettings,
                children: [
                  if (canInvite && invitePageBuilder != null)
                    AppListRow(
                      icon: ColmenisIcons.userPlus,
                      title: context.l10n.channelsInvite,
                      trailing: const Icon(
                        ColmenisIcons.chevronRight,
                        size: 18,
                      ),
                      onTap: () => openPage(invitePageBuilder!),
                    ),
                  if (appearancePageBuilder != null)
                    AppListRow(
                      icon: ColmenisIcons.sunMoon,
                      title: context.l10n.channelsAppearance,
                      trailing: const Icon(
                        ColmenisIcons.chevronRight,
                        size: 18,
                      ),
                      onTap: () => openPage(appearancePageBuilder!),
                    ),
                ],
              ),
            AppListCard(
              children: [
                if (onSwitchOrganization != null)
                  AppListRow(
                    key: const Key('community-menu-switch-organization'),
                    icon: ColmenisIcons.users,
                    title: context.l10n.channelsSwitchOrganization,
                    trailing: const Icon(ColmenisIcons.chevronRight, size: 18),
                    onTap: openOrganizationSwitcher,
                  ),
                AppListRow(
                  key: const Key('community-menu-switch'),
                  icon: ColmenisIcons.arrowLeftRight,
                  title: context.l10n.channelsSwitchCommunity,
                  trailing: const Icon(ColmenisIcons.chevronRight, size: 18),
                  onTap: openSwitcher,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

Future<void> _confirmRemoveCommunity(
  BuildContext context,
  WidgetRef ref,
  Community community, {
  required bool closeSheetAfterRemoval,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  final account = ref.read(builderlabAccountProvider);
  final sync = ref.read(knownCommunitySyncProvider);
  try {
    final subject = sync == null ? null : await account.localEditSubject();
    if (!context.mounted) return;
    final retainsDestination = (ref.read(communityListProvider).value ?? [])
        .any(
          (item) =>
              item.id != community.id &&
              item.accountSyncOwner ==
                  '${account.accountOrigin.origin}\n$subject' &&
              knownCommunityAddress(item.relayUrl) ==
                  knownCommunityAddress(community.relayUrl),
        );
    final confirmed = await showDestructiveConfirmation(
      context: context,
      title: context.l10n.channelsRemoveCommunityTitle,
      message: subject == null
          ? context.l10n.channelsRemoveCommunityBody(community.pickerName)
          : retainsDestination
          ? context.l10n.channelsRemoveCommunityIdentityBody(
              community.pickerName,
            )
          : context.l10n.channelsRemoveCommunityAccountBody(
              community.pickerName,
            ),
      confirmLabel: context.l10n.channelsRemove,
    );
    if (!confirmed ||
        !context.mounted ||
        (sync != null && await account.localEditSubject() != subject)) {
      return;
    }
    await ref
        .read(communityListProvider.notifier)
        .removeCommunity(
          community.id,
          confirmedSubject: subject,
          accountConfirmed: true,
        );
    if (closeSheetAfterRemoval && context.mounted) {
      Navigator.of(context).pop();
    }
  } catch (e) {
    messenger.showFeedbackSnackBar(
      SnackBar(
        content: Text(context.l10n.channelsFailedToRemoveCommunity('$e')),
      ),
      kind: ToastKind.error,
    );
  }
}

Future<void> _confirmRemoveAccountCommunity(
  BuildContext context,
  WidgetRef ref,
  AddCommunityDeepLink community,
) async {
  final account = ref.read(builderlabAccountProvider);
  final sync = ref.read(knownCommunitySyncProvider);
  if (sync == null) return;
  try {
    final subject = await account.retainedSubject();
    if (!context.mounted || subject == null) return;
    final confirmed = await showDestructiveConfirmation(
      context: context,
      title: context.l10n.channelsRemoveCommunityTitle,
      message: context.l10n.channelsRemoveAccountCommunityBody(community.name),
      confirmLabel: context.l10n.channelsRemove,
    );
    if (!confirmed ||
        !context.mounted ||
        await account.retainedSubject() != subject) {
      return;
    }
    await sync.remove(community.relayUrl, expectedSubject: subject);
    sync.trigger();
  } catch (_) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showFeedbackSnackBar(
        SnackBar(content: Text(context.l10n.channelsCouldNotSaveRemoval)),
        kind: ToastKind.error,
      );
    }
  }
}

class _CommunityIndicator extends ConsumerWidget {
  final VoidCallback onTap;

  const _CommunityIndicator({
    required this.onTap,
    required this.avatarKey,
    required this.hidden,
  });

  final GlobalKey avatarKey;
  final bool hidden;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final activeAsync = ref.watch(activeCommunityProvider);

    final activeCommunity = activeAsync.value;

    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Semantics(
        button: true,
        label: context.l10n.channelsCommunitySettings,
        child: Opacity(
          opacity: hidden ? 0 : 1,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(Radii.full),
            child: ColoredBox(
              color: context.controlSurface,
              child: SizedBox.square(
                dimension: Grid.xl,
                child: Center(
                  child: CommunityAvatar(
                    key: avatarKey,
                    size: _kTopSectionProfileAvatarSize,
                    name: activeCommunity?.name,
                    relayUrl: activeCommunity?.relayUrl,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
