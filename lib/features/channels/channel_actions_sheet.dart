import 'package:colmenis/shared/widgets/feedback_snackbar.dart';

import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:duo_kit/duo_kit.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:flutter/services.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:colmenis/shared/theme/colmenis_icons.dart';

import '../../shared/clipboard_utils.dart';
import '../../shared/relay/relay.dart';
import '../../shared/identity_archives/identity_archives.dart';
import '../../shared/identity_names/identity_names_provider.dart';
import 'dm_channel_labels.dart';
import '../../shared/mentions/agent_identity_provider.dart';
import '../../shared/theme/theme.dart';
import '../../shared/widgets/sheet_action_section.dart';
import '../../shared/widgets/app_list.dart';
import '../../shared/widgets/app_list_card.dart';
import '../../shared/widgets/avatar_image.dart';
import '../../shared/widgets/colmenis_action_tile.dart';
import '../../shared/widgets/colmenis_loading_indicator.dart';
import '../../shared/widgets/frosted_app_bar.dart';
import '../../shared/widgets/frosted_scaffold.dart';
import '../../shared/widgets/ios_glass_navigation_button.dart';
import '../../shared/widgets/tabler_star_icon.dart';
import '../../shared/widgets/modal_presentation.dart';
import '../../shared/widgets/duo_toolbar.dart';
import '../channel_files/channel_files_page.dart';
import 'channel.dart';
import 'channel_member_role_label.dart';
import 'add_members_sheet.dart';
import 'channel_identity_names_provider.dart';
import 'channel_management_provider.dart';
import 'channel_mutes/channel_mutes_provider.dart';
import 'channel_sections/channel_sections_provider.dart';
import 'channel_stars/channel_stars_provider.dart';
import 'channels_provider.dart';
import 'manage_channel_sheet.dart';
import 'members_sheet.dart';
import '../../shared/profile/user_cache_provider.dart';
import '../../shared/read_state/read_state_provider.dart';
import '../../shared/read_state/read_state_time.dart';
import '../../shared/widgets/covered_route_keyboard_insets.dart';
import '../../shared/l10n/l10n.dart';
import '../../shared/l10n/active_l10n.dart';

part 'channel_details_page.dart';
part 'native_channel_actions.dart';
part 'native_channel_sheet_app.dart';

/// Opens the mobile channel actions sheet and returns whether its parent page
/// should close after a successful lifecycle action.
Future<bool?> showChannelActionsSheet({
  required BuildContext context,
  required Channel channel,
  required bool isUnread,
  VoidCallback? onMarkRead,
  String? sectionId,
}) {
  final native = _usesNativeChannelSheet(context);
  Widget content(BuildContext context) => ChannelActionsSheet(
    channel: channel,
    isUnread: isUnread,
    onMarkRead: onMarkRead,
    sectionId: sectionId,
    nativePresentation: native,
  );
  if (native) return _showNativeChannelSheet(context, content);
  return _showChannelLongPressSheet(context: context, builder: content);
}

bool _usesNativeChannelSheet(BuildContext context) {
  final view = View.of(context);
  final size = view.physicalSize / view.devicePixelRatio;
  return defaultTargetPlatform == TargetPlatform.iOS &&
      (DuoToolbarScope.maybeOf(context)?.strip ??
              FoldGeometry.of(context).strip) !=
          null &&
      size.width > size.height &&
      !isCompactDuoWindow(context);
}

// Keep the result alive after retiring the invisible route for relay work.
class _NativeChannelSheetRoute extends PageRouteBuilder<bool> {
  _NativeChannelSheetRoute(WidgetBuilder builder)
    : super(
        opaque: false,
        barrierColor: null,
        transitionDuration: Duration.zero,
        reverseTransitionDuration: Duration.zero,
        pageBuilder: (context, _, _) => builder(context),
      );

  Future<bool?>? lifecycleResult;
}

Future<bool?> _showNativeChannelSheet(
  BuildContext context,
  WidgetBuilder builder,
) async {
  final route = _NativeChannelSheetRoute(builder);
  final result = await Navigator.of(context, rootNavigator: true).push(route);
  return route.lifecycleResult == null ? result : await route.lifecycleResult;
}

// Other postures retain the existing bottom-sheet presentation.
Future<bool?> _showChannelLongPressSheet({
  required BuildContext context,
  required WidgetBuilder builder,
}) {
  return showColmenisModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    constraints: BoxConstraints(
      maxWidth: 640,
      maxHeight: MediaQuery.sizeOf(context).height * 0.7,
    ),
    builder: builder,
  );
}

/// Mobile action sheet for channel-level read, organization, and lifecycle
/// operations.
class ChannelActionsSheet extends HookConsumerWidget {
  const ChannelActionsSheet({
    super.key,
    required this.channel,
    required this.isUnread,
    this.onMarkRead,
    this.sectionId,
    this.nativePresentation = false,
  });

  final Channel channel;
  final bool isUnread;
  final bool nativePresentation;
  final VoidCallback? onMarkRead;
  final String? sectionId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final displayedChannel = useState(channel);
    final currentChannel = displayedChannel.value;
    final isMuted =
        ref.watch(channelMutesProvider).store.channels[channel.id]?.muted ==
        true;
    final isStarred =
        !channel.isDm &&
        ref.watch(channelStarsProvider).store.channels[channel.id]?.starred ==
            true;
    final membersAsync = channel.isDm
        ? const AsyncValue<List<ChannelMember>>.data([])
        : ref.watch(channelMembersProvider(channel.id));
    final agentOwnersAsync = channel.isDm
        ? const AsyncValue<Map<String, String>>.data({})
        : ref.watch(agentOwnersProvider);
    final currentPubkey = ref.watch(currentPubkeyProvider)?.toLowerCase();
    final currentMember = membersAsync.value?.cast<ChannelMember?>().firstWhere(
      (member) => member?.pubkey.toLowerCase() == currentPubkey,
      orElse: () => null,
    );
    final ownsOwnerAgent =
        currentPubkey != null &&
        membersAsync.value?.any(
              (member) =>
                  member.isOwner &&
                  agentOwnersAsync.value?[member.pubkey.toLowerCase()]
                          ?.toLowerCase() ==
                      currentPubkey,
            ) ==
            true;
    final canManageLifecycle =
        currentMember?.isElevated == true || ownsOwnerAgent;
    final canArchive = !channel.isArchived && canManageLifecycle;
    final canUnarchive = channel.isArchived && canManageLifecycle;
    final canDelete =
        !channel.isArchived &&
        (currentMember?.isOwner == true || ownsOwnerAgent);
    final lifecycleCapabilitiesLoading =
        membersAsync.isLoading || agentOwnersAsync.isLoading;
    final lifecycleCapabilitiesUnavailable =
        membersAsync.hasError || agentOwnersAsync.hasError;

    void close() => Navigator.of(context).pop();

    final groups = <Widget>[
      if (!channel.isDm) ...[
        _ChannelQuickActionsRow(
          isStarred: isStarred,
          isUnread: isUnread,
          onToggleStar: () {
            close();
            final notifier = ref.read(channelStarsProvider.notifier);
            isStarred
                ? notifier.unstarChannel(channel.id)
                : notifier.starChannel(channel.id);
          },
          onToggleRead: () {
            close();
            final timestamp = dateTimeToUnixSeconds(channel.lastMessageAt);
            if (isUnread) {
              onMarkRead?.call();
              if (timestamp != null) {
                ref
                    .read(readStateProvider.notifier)
                    .markContextRead(
                      channel.id,
                      timestamp,
                      clearForcedMessages: true,
                    );
                ref
                    .read(channelsProvider.notifier)
                    .clearObservedUnreadCoveredByRead(channel.id, timestamp);
              }
            } else {
              ref
                  .read(readStateProvider.notifier)
                  .markContextUnread(channel.id, channelId: channel.id);
            }
          },
        ),
        const SizedBox(height: Grid.xs),
      ],
      SheetActionSection(
        children: [
          if (!channel.isDm)
            _ChannelSheetRow(
              leading: const Icon(ColmenisIcons.folderInput),
              title: Text(context.l10n.channelsMoveToSection),
              onTap: () async {
                final pageContext = Navigator.of(
                  context,
                  rootNavigator: true,
                ).context;
                close();
                await _showMoveSectionSheet(
                  pageContext,
                  ref,
                  channel: channel,
                  sectionId: sectionId,
                );
              },
            ),
          _ChannelSheetRow(
            leading: Icon(isMuted ? ColmenisIcons.bell : ColmenisIcons.bellOff),
            title: Text(
              isMuted
                  ? context.l10n.channelsUnmuteChannel
                  : context.l10n.channelsMuteChannel,
            ),
            onTap: () {
              close();
              final notifier = ref.read(channelMutesProvider.notifier);
              isMuted
                  ? notifier.unmuteChannel(channel.id)
                  : notifier.muteChannel(channel.id);
            },
          ),
          if (!channel.isDm)
            _ChannelSheetRow(
              leading: const Icon(ColmenisIcons.settings),
              title: Text(context.l10n.channelsManageChannel),
              onTap: () async {
                final shouldClose = await showManageChannelSheet(
                  context: context,
                  channel: currentChannel,
                  canEditDetails:
                      canManageLifecycle && !currentChannel.isArchived,
                  onChannelUpdated: (updated) =>
                      displayedChannel.value = updated,
                );
                if (shouldClose == true && context.mounted) {
                  Navigator.of(context).pop(true);
                }
              },
            ),
        ],
      ),
      SheetActionSection(
        children: [
          _ChannelSheetRow(
            leading: const Icon(ColmenisIcons.copy),
            title: Text(context.l10n.channelsCopyChannelName),
            onTap: () {
              close();
              copyToClipboard(
                context,
                currentChannel.name,
                message: context.l10n.channelsChannelNameCopied,
              );
            },
          ),
          _ChannelSheetRow(
            leading: const Icon(ColmenisIcons.hash),
            title: Text(context.l10n.channelsCopyChannelId),
            onTap: () {
              close();
              copyToClipboard(
                context,
                channel.id,
                message: context.l10n.channelsChannelIdCopied,
              );
            },
          ),
        ],
      ),
      if (!channel.isDm)
        SheetActionSection(
          children: [
            if (channel.isMember && !channel.isArchived)
              _ActionTile(
                icon: ColmenisIcons.logOut,
                label: context.l10n.channelsLeaveChannel,
                destructive: true,
                onTap: () => _confirmAndRun(
                  context,
                  ref,
                  title: context.l10n.channelsLeaveChannelTitle(
                    currentChannel.name,
                  ),
                  body: context.l10n.channelsLeaveChannelBody,
                  confirmLabel: context.l10n.channelsLeave,
                  action: () =>
                      ref.read(channelActionsProvider).leaveChannel(channel.id),
                ),
              ),
            if (lifecycleCapabilitiesLoading)
              _ChannelSheetRow(
                enabled: false,
                leading: ColmenisLoadingIndicator(
                  size: 20,
                  semanticLabel:
                      context.l10n.channelsLoadingChannelActionsSemantic,
                ),
                title: Text(context.l10n.channelsLoadingChannelActions),
              )
            else if (lifecycleCapabilitiesUnavailable)
              _ChannelSheetRow(
                enabled: false,
                leading: const Icon(ColmenisIcons.triangleAlert),
                title: Text(context.l10n.channelsChannelActionsUnavailable),
              )
            else ...[
              if (canArchive)
                _ActionTile(
                  icon: ColmenisIcons.archive,
                  label: context.l10n.channelsArchiveChannel,
                  onTap: () => _confirmAndRun(
                    context,
                    ref,
                    title: context.l10n.channelsArchiveChannelTitle(
                      currentChannel.name,
                    ),
                    body: context.l10n.channelsArchiveChannelBody,
                    confirmLabel: context.l10n.channelsArchive,
                    action: () => ref
                        .read(channelActionsProvider)
                        .archiveChannel(channel.id),
                  ),
                ),
              if (canUnarchive)
                _ActionTile(
                  icon: ColmenisIcons.archiveRestore,
                  label: context.l10n.channelsUnarchiveChannel,
                  onTap: () => _confirmAndRun(
                    context,
                    ref,
                    title: context.l10n.channelsUnarchiveChannelTitle(
                      currentChannel.name,
                    ),
                    body: context.l10n.channelsUnarchiveChannelBody,
                    confirmLabel: context.l10n.channelsUnarchive,
                    action: () => ref
                        .read(channelActionsProvider)
                        .unarchiveChannel(channel.id),
                  ),
                ),
              if (canDelete)
                _ActionTile(
                  icon: ColmenisIcons.trash2,
                  label: context.l10n.channelsDeleteChannel,
                  destructive: true,
                  onTap: () => _confirmAndRun(
                    context,
                    ref,
                    title: context.l10n.channelsDeleteChannelTitle(
                      currentChannel.name,
                    ),
                    body: context.l10n.channelsDeleteChannelBody,
                    confirmLabel: context.l10n.channelsDelete,
                    action: () => ref
                        .read(channelActionsProvider)
                        .deleteChannel(channel.id),
                  ),
                ),
            ],
          ],
        ),
    ];
    if (nativePresentation) return _NativeChannelActions(groups: groups);
    return SafeArea(
      top: false,
      child: IconTheme.merge(
        data: const IconThemeData(size: 22),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(
            Grid.gutter,
            0,
            Grid.gutter,
            Grid.xs,
          ),
          child: Column(mainAxisSize: MainAxisSize.min, children: groups),
        ),
      ),
    );
  }
}

class _ChannelQuickActionsRow extends StatelessWidget {
  const _ChannelQuickActionsRow({
    required this.isStarred,
    required this.isUnread,
    required this.onToggleStar,
    required this.onToggleRead,
  });

  final bool isStarred;
  final bool isUnread;
  final VoidCallback onToggleStar;
  final VoidCallback onToggleRead;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: _ChannelQuickAction(
          icon: ColmenisIcons.star,
          iconWidget: TablerStarIcon(
            color: context.colors.onSurface,
            filled: isStarred,
          ),
          label: isStarred
              ? context.l10n.channelsUnstar
              : context.l10n.channelsStar,
          onTap: onToggleStar,
        ),
      ),
      const SizedBox(width: Grid.twelve),
      Expanded(
        child: _ChannelQuickAction(
          icon: isUnread ? ColmenisIcons.checkCheck : ColmenisIcons.circleDot,
          label: isUnread
              ? context.l10n.channelsMarkRead
              : context.l10n.channelsMarkUnread,
          onTap: onToggleRead,
        ),
      ),
    ],
  );
}

class _ChannelQuickAction extends StatelessWidget {
  const _ChannelQuickAction({
    required this.icon,
    this.iconWidget,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final Widget? iconWidget;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: () {
      unawaited(HapticFeedback.lightImpact());
      onTap();
    },
    behavior: HitTestBehavior.opaque,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          height: 68 + (Grid.xxs * 2),
          decoration: BoxDecoration(
            color: context.colors.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(Radii.dialog),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              iconWidget ??
                  Icon(icon, size: 22, color: context.colors.onSurface),
              const SizedBox(height: Grid.xxs),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: context.textTheme.labelMedium?.copyWith(
                  color: context.colors.onSurface,
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

class _ActionTile extends StatelessWidget {
  const _ActionTile({
    required this.icon,
    required this.label,
    required this.onTap,
    this.destructive = false,
  });

  final IconData icon;
  final String label;
  final FutureOr<void> Function()? onTap;
  final bool destructive;

  @override
  Widget build(BuildContext context) => ListTile(
    leading: Icon(icon, color: destructive ? context.colors.error : null),
    title: Text(
      label,
      style: destructive ? TextStyle(color: context.colors.error) : null,
    ),
    enabled: onTap != null,
    onTap: onTap == null
        ? null
        : () {
            unawaited(HapticFeedback.lightImpact());
            onTap!();
          },
  );
}

Future<void> _confirmAndRun(
  BuildContext sheetContext,
  WidgetRef ref, {
  required String title,
  required String body,
  required String confirmLabel,
  required Future<void> Function() action,
}) async {
  // The action can take a relay round trip. Close only the sheet or page that
  // offered it, and only if it is still on top: popping whatever is on top
  // would close Home if the user dismissed this route meanwhile, and routes
  // opened over it may still depend on its context.
  final ownerNavigator = Navigator.of(sheetContext);
  final ownerRoute = ModalRoute.of(sheetContext);
  final pageContext = Navigator.of(sheetContext, rootNavigator: true).context;
  final messenger = ScaffoldMessenger.maybeOf(sheetContext);
  final confirmed = await showColmenisDialog<bool>(
    context: pageContext,
    builder: (dialogContext) => AlertDialog(
      title: Text(title),
      content: Text(body),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: Text(dialogContext.l10n.channelsCancel),
        ),
        FilledButton(
          onPressed: () => Navigator.of(dialogContext).pop(true),
          child: Text(confirmLabel),
        ),
      ],
    ),
  );
  if (confirmed != true || !sheetContext.mounted) return;
  Completer<bool?>? detachedResult;
  try {
    // Resolve provider-backed dependencies before disposing their owner.
    final pending = action();
    if (ownerRoute is _NativeChannelSheetRoute && ownerNavigator.mounted) {
      detachedResult = Completer<bool?>();
      ownerRoute.lifecycleResult = detachedResult.future;
      ownerNavigator.removeRoute(ownerRoute);
    }
    await pending;
    detachedResult?.complete(true);
    if (ownerNavigator.mounted && ownerRoute?.isCurrent == true) {
      ownerNavigator.pop(true);
    }
  } catch (error) {
    detachedResult?.complete(null);
    if (messenger == null || !messenger.mounted) return;
    messenger.showFeedbackSnackBar(
      SnackBar(
        content: Text(
          activeL10n.channelsCouldNotRunChannelAction(
            confirmLabel.toLowerCase(),
          ),
        ),
      ),
      kind: ToastKind.error,
    );
  }
}

Future<void> _showMoveSectionSheet(
  BuildContext context,
  WidgetRef ref, {
  required Channel channel,
  required String? sectionId,
}) async {
  final sections = [...ref.read(channelSectionsProvider).store.sections]
    ..sort((a, b) => a.order.compareTo(b.order));
  await showColmenisModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (sheetContext) => SafeArea(
      child: IconTheme.merge(
        data: const IconThemeData(size: 22),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(
            Grid.gutter,
            0,
            Grid.gutter,
            Grid.xs,
          ),
          child: SheetActionSection(
            children: [
              for (final section in sections)
                ListTile(
                  leading: const Icon(ColmenisIcons.folder),
                  title: Text(section.name),
                  trailing: sectionId == section.id
                      ? Icon(
                          ColmenisIcons.check,
                          color: sheetContext.colors.primary,
                        )
                      : null,
                  onTap: () {
                    Navigator.of(sheetContext).pop();
                    ref
                        .read(channelSectionsProvider.notifier)
                        .assignChannel(channel.id, section.id);
                  },
                ),
              ListTile(
                leading: const Icon(ColmenisIcons.folderPlus),
                title: Text(context.l10n.channelsNewSectionRow),
                onTap: () async {
                  Navigator.of(sheetContext).pop();
                  final name = await _showSectionNameDialog(context);
                  if (name == null || name.isEmpty) return;
                  final notifier = ref.read(channelSectionsProvider.notifier);
                  notifier.createSection(name);
                  final created = ref
                      .read(channelSectionsProvider)
                      .store
                      .sections
                      .where((section) => section.name == name.trim())
                      .lastOrNull;
                  if (created != null) {
                    notifier.assignChannel(channel.id, created.id);
                  }
                },
              ),
              if (sectionId != null)
                ListTile(
                  leading: const Icon(ColmenisIcons.folderMinus),
                  title: Text(context.l10n.channelsRemoveFromSection),
                  onTap: () {
                    Navigator.of(sheetContext).pop();
                    ref
                        .read(channelSectionsProvider.notifier)
                        .unassignChannel(channel.id);
                  },
                ),
            ],
          ),
        ),
      ),
    ),
  );
}

Future<String?> _showSectionNameDialog(BuildContext context) async {
  final controller = TextEditingController();
  final result = await showColmenisDialog<String>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(dialogContext.l10n.channelsNewSectionTitle),
      content: TextField(controller: controller, autofocus: true),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(),
          child: Text(dialogContext.l10n.channelsCancel),
        ),
        FilledButton(
          onPressed: () =>
              Navigator.of(dialogContext).pop(controller.text.trim()),
          child: Text(dialogContext.l10n.channelsCreate),
        ),
      ],
    ),
  );
  controller.dispose();
  return result;
}
