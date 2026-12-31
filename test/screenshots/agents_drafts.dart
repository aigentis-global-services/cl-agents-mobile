import 'dart:async';

import 'package:colmenis/features/agents/agent_draft_page.dart';
import 'package:colmenis/features/agents/agent_drafts_page.dart';
import 'package:colmenis/shared/agents/agent_drafts.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/agents.dart';
import 'support/harness.dart';

void main() {
  setUpAll(setUpScreenshots);

  screen(
    'agent-drafts',
    area: 'agents',
    build: (variant) async {
      final (overrides, controller) = await agentsWorld(variant);
      return Shot(
        overrides: overrides,
        home: Opener(
          open: (_, _) => unawaited(controller.run(controller.refresh)),
          child: AgentDraftsPage(controller: controller),
        ),
      );
    },
  );
  screen(
    'agent-draft-approval',
    area: 'agents',
    english: true,
    build: (variant) async {
      final (overrides, controller) = await agentsWorld(variant);
      return Shot(
        overrides: overrides,
        home: AgentDraftPage(
          controller: controller,
          draft: AgentDraft.tryParse(proposal())!,
        ),
      );
    },
  );
}
