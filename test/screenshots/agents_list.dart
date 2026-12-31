import 'package:colmenis/features/agents/agents_page.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/agents.dart';
import 'support/harness.dart';

Future<Shot> _agents(
  Variant variant, {
  bool withAgents = true,
  Future<void> Function(WidgetTester tester)? act,
}) async {
  final (overrides, _) = await agentsWorld(variant, withAgents: withAgents);
  return Shot(
    overrides: overrides,
    home: Opener(open: (context, _) => showAgents(context)),
    act: (tester) async {
      await settle(tester);
      await act?.call(tester);
    },
  );
}

void main() {
  setUpAll(setUpScreenshots);

  screen('agents', area: 'agents', english: true, build: _agents);
  screen(
    'agents-empty',
    area: 'agents',
    build: (variant) => _agents(variant, withAgents: false),
  );
  screen(
    'agent-profile',
    area: 'agents',
    build: (variant) =>
        _agents(variant, act: (tester) => tester.tap(find.text('Nizz').first)),
  );
}
