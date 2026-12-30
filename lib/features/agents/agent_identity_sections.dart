import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../../shared/agents/remote_agents.dart';
import '../../shared/community/community_provider.dart';
import '../../shared/l10n/l10n.dart';
import '../../shared/theme/theme.dart';
import '../../shared/widgets/app_list_card.dart';
import 'agent_instructions.dart';

/// The agent's instructions and management information in shared Settings cards.
class AgentIdentitySections extends HookConsumerWidget {
  const AgentIdentitySections({
    required this.pubkey,
    required this.controller,
    super.key,
  });

  final String pubkey;
  final RemoteAgentController controller;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    useListenable(controller);
    useListenable(controller.account.subjectChanges);
    final community = ref.watch(activeCommunityProvider).asData?.value;
    final unknown = agentLocationUnknown(community, controller);
    final remote = controller.agents.any(
      (agent) => agent['agent_pubkey'] == pubkey,
    );
    // Remote instructions come from the registry row, listed for the active
    // community's owner only (as the agents page decides).
    final owner = community?.pubkey;
    final row = owner != null && controller.owner == owner
        ? controller.agents
              .where((agent) => agent['agent_pubkey'] == pubkey)
              .firstOrNull
        : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppListCard(
          label: l10n.agentsInstructions,
          horizontalPadding: 0,
          children: [
            Padding(
              padding: const EdgeInsets.all(Grid.xs),
              child: SizedBox(
                width: double.infinity,
                child: AgentInstructions(pubkey: pubkey, registryRow: row),
              ),
            ),
          ],
        ),
        AppListCard(
          label: l10n.agentsManagement,
          horizontalPadding: 0,
          children: [
            Padding(
              padding: const EdgeInsets.all(Grid.xs),
              child: SizedBox(
                width: double.infinity,
                child: Text(
                  unknown && !remote && controller.busy
                      ? l10n.agentsManagementChecking
                      : unknown && !remote
                      ? l10n.agentsManagementSignIn
                      : remote
                      ? l10n.agentsManagementBuilderbot
                      : l10n.agentsManagementDesktop,
                  style: context.textTheme.bodyMedium,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
