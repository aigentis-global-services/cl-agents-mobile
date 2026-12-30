import 'package:flutter_test/flutter_test.dart';

import 'agents_harness.dart';

void main() {
  testWidgets('lists a new agent before its profile is published', (
    tester,
  ) async {
    final registeredHere = 'a' * 64;
    final elsewhere = 'b' * 64;
    final harness = await AgentsHarness.create();
    harness.registry.listed = [
      {
        'agent_pubkey': registeredHere,
        'agent_id': 'new',
        'agent_name': 'Fresh',
        'status': 2,
      },
      {
        'agent_pubkey': elsewhere,
        'agent_id': 'other',
        'agent_name': 'Elsewhere',
        'status': 2,
      },
    ];

    await harness.open(tester, directory: [registeredHere]);

    expect(find.text('Fresh'), findsOneWidget);
    // A registry entry alone is not membership of this community.
    expect(find.text('Elsewhere'), findsNothing);
  });
}
