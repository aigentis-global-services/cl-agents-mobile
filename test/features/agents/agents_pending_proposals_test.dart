import 'package:colmenis/shared/agents/remote_agents.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/agent_draft_fixture.dart';
import 'agents_harness.dart';

void main() {
  testWidgets('Agents lists the pending proposals behind a count', (
    tester,
  ) async {
    final h = await AgentsHarness.create();
    if (!supportsRemoteAgents(h.community)) return;
    h.registry.draftRows = [
      draftJson(),
      draftJson(id: 'draft-2', name: 'Second'),
    ];
    await h.open(tester, directory: [existingDesktopKeys.public]);

    final entry = find.byKey(const Key('pending-proposals'));
    expect(entry, findsOneWidget);
    expect(
      find.descendant(of: entry, matching: find.text('2')),
      findsOneWidget,
    );

    await tester.tap(entry);
    await tester.pumpAndSettle();
    expect(find.text('Research helper'), findsOneWidget);
    expect(find.text('Second'), findsOneWidget);
    expect(find.textContaining('Proposed by Jarvis'), findsNWidgets(2));
    expect(find.textContaining('Expires in'), findsNWidgets(2));
  });
}
