import 'package:colmenis/features/agents/create_agent_page.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/agents.dart';
import 'support/harness.dart';
import 'support/world.dart';

void main() {
  setUpAll(setUpScreenshots);

  screen(
    'agent-create',
    area: 'agents',
    build: (variant) async {
      final (overrides, controller) = await agentsWorld(variant);
      return Shot(
        overrides: overrides,
        home: CreateAgentPage(
          controller: controller,
          community: community(),
          onCreated: () {},
        ),
      );
    },
  );
}
