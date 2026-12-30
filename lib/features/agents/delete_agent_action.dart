import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../../shared/agents/owned_agent_directory.dart';
import '../../shared/agents/remote_agents.dart';
import '../../shared/community/community_provider.dart';
import '../../shared/mentions/agent_identity_provider.dart';
import '../../shared/relay/relay.dart';
import '../../shared/theme/theme.dart';
import '../../shared/widgets/app_list.dart';
import '../../shared/widgets/sheet_action_section.dart';
import '../../shared/widgets/ios_glass_navigation_button.dart';
import '../../shared/widgets/colmenis_navigation_metrics.dart';
import '../../shared/theme/colmenis_icons.dart';
import '../../shared/l10n/l10n.dart';

/// Confirmed deletion for the signed-in owner's remote agents only.
class DeleteAgentAction extends HookConsumerWidget {
  const DeleteAgentAction({
    required this.controller,
    required this.pubkey,
    this.asSettingsRow = false,
    super.key,
  });

  final RemoteAgentController controller;
  final String pubkey;
  final bool asSettingsRow;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    useListenable(controller);
    final deleting = useState(false);
    final community = ref.watch(activeCommunityProvider).asData?.value;
    final agent = controller.agents
        .where((row) => row['agent_pubkey'] == pubkey)
        .firstOrNull;
    if (community == null ||
        community.pubkey == null ||
        community.pubkey != controller.owner ||
        agent == null ||
        controller.account.account == null) {
      return const SizedBox.shrink();
    }
    Future<void> remove() async {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(
            l10n.agentsDeleteTitle(
              '${agent['agent_name'] ?? l10n.agentsDeleteFallbackName}',
            ),
          ),
          content: Text(l10n.agentsDeleteMessage),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: Text(l10n.commonCancel),
            ),
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              style: TextButton.styleFrom(
                foregroundColor: context.colors.error,
              ),
              child: Text(l10n.commonDelete),
            ),
          ],
        ),
      );
      if (confirmed != true || !context.mounted) return;
      deleting.value = true;
      bool success;
      try {
        success = await controller.deleteAgent(
          pubkey: pubkey,
          community: community,
          isCurrent: () =>
              context.mounted &&
              ref.read(activeCommunityProvider).asData?.value?.id ==
                  community.id,
          fetch: ref.read(relaySessionProvider.notifier).fetchHistory,
        );
      } finally {
        if (context.mounted) deleting.value = false;
      }
      if (!context.mounted) return;
      ref.invalidate(agentDirectoryProvider);
      ref.invalidate(ownedAgentDirectoryProvider);
      if (success) {
        Navigator.of(context).pop();
      } else {
        await showDialog<void>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: Text(l10n.agentsDeleteFailedTitle),
            content: Text(controller.failure),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: Text(l10n.commonOk),
              ),
            ],
          ),
        );
      }
    }

    if (asSettingsRow) {
      return SheetActionSection(
        children: [
          AppListRow(
            onTap: controller.busy ? null : remove,
            titleColor: context.colors.error,
            icon: ColmenisIcons.trash2,
            title: deleting.value ? l10n.agentsDeleting : l10n.agentsDelete,
          ),
        ],
      );
    }
    if (Theme.of(context).platform == TargetPlatform.iOS) {
      return IosGlassNavigationButton(
        icon: IosGlassNavigationIcon.trash,
        semanticLabel: l10n.agentsDelete,
        onPressed: controller.busy ? null : remove,
        isBusy: controller.busy,
        width: colmenisNavigationActionSize,
        height: colmenisNavigationActionSize,
        foregroundColor: context.colors.error,
      );
    }
    return SizedBox.square(
      dimension: colmenisNavigationActionSize,
      child: IconButton(
        tooltip: l10n.agentsDelete,
        onPressed: controller.busy ? null : remove,
        color: context.colors.error,
        icon: const Icon(ColmenisIcons.trash2),
      ),
    );
  }
}
