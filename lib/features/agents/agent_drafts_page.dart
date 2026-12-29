import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';

import '../../shared/agents/agent_drafts.dart';
import '../../shared/agents/remote_agents.dart';
import '../../shared/l10n/l10n.dart';
import '../../shared/theme/colmenis_icons.dart';
import '../../shared/theme/theme.dart';
import '../../shared/widgets/frosted_app_bar.dart';
import '../../shared/widgets/frosted_scaffold.dart';
import 'agent_draft_page.dart';

/// The caller's pending agent proposals: name, proposing agent and expiry.
class AgentDraftsPage extends HookWidget {
  const AgentDraftsPage({required this.controller, this.onResolved, super.key});

  final RemoteAgentController controller;

  /// Called after an approval created or changed an agent.
  final VoidCallback? onResolved;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    useListenable(controller);
    final drafts = controller.drafts;
    final now = DateTime.now().toUtc();
    return FrostedScaffold(
      appBar: FrostedAppBar(
        nativeTitle: l10n.agentDraftsTitle,
        title: Text(l10n.agentDraftsTitle),
        automaticallyImplyLeading: false,
        nativeLeading: IosNavigationAction(
          label: l10n.commonBack,
          symbol: 'chevron.left',
          onPressed: () => Navigator.pop(context),
        ),
        leading: IconButton(
          tooltip: l10n.commonBack,
          onPressed: () => Navigator.pop(context),
          icon: const Icon(ColmenisIcons.arrowLeft),
        ),
      ),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: EdgeInsets.only(
            top: frostedAppBarHeight(context) + Grid.xs,
            bottom: Grid.md,
          ),
          children: [
            if (drafts.isEmpty)
              Padding(
                padding: const EdgeInsets.all(Grid.sm),
                child: Text(l10n.agentDraftsEmpty, textAlign: TextAlign.center),
              ),
            for (final draft in drafts)
              ListTile(
                key: ValueKey('draft-${draft.id}'),
                title: Text(
                  draft.form.name.isEmpty
                      ? (draft.isCreate
                            ? l10n.agentDraftsNewAgent
                            : l10n.agentDraftsAgentChange)
                      : draft.form.name,
                ),
                subtitle: Text(
                  [
                    draft.requestedByAgentName == null
                        ? l10n.agentDraftsProposedByAnAgent
                        : l10n.agentDraftsProposedBy(
                            draft.requestedByAgentName!,
                          ),
                    draft.isCreate
                        ? l10n.agentDraftsNewAgent
                        : l10n.agentDraftsChange,
                    agentDraftExpiry(draft.expiresAt, now, l10n: l10n),
                  ].where((part) => part.isNotEmpty).join(' · '),
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: () async {
                  final resolved = await Navigator.of(context).push<bool>(
                    MaterialPageRoute(
                      builder: (_) => AgentDraftPage(
                        controller: controller,
                        draft: draft,
                        onResolved: onResolved,
                      ),
                    ),
                  );
                  if (resolved == true) await controller.refreshDrafts();
                },
              ),
          ],
        ),
      ),
    );
  }
}
