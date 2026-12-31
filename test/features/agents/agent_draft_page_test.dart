import 'package:colmenis/features/agents/agent_draft_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/agent_draft_fixture.dart';
import '../../helpers/remote_agents_fixture.dart';
import 'agent_draft_harness.dart';

/// These tests never touch the identity store, so several fit in one file.
void main() {
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    SharedPreferences.setMockInitialValues({});
  });

  Future<(RelayFakeController, FakeRegistry)> makeController() async {
    final registry = FakeRegistry(bound: fakeOwner.public);
    final controller = RelayFakeController(registry);
    addTearDown(() {
      controller.dispose();
      controller.relayAuth.dispose();
      registry.dispose();
    });
    return (controller, registry);
  }

  Map<String, dynamic> proposal({bool model = false}) => draftJson(
    communityUrl: draftCommunityUrl,
    payload: {
      'agent_name': 'Research helper',
      'purpose': 'Find sources for the sales team',
      'agent_instructions': 'Cite every source.',
      'channel_ids': [draftChannelId],
      if (model) ...{'model_id': 'other-model', 'reasoning_effort': 'max'},
    },
  );

  String fieldText(WidgetTester tester, String key) =>
      tester.widget<TextField>(find.byKey(Key(key))).controller!.text;

  testWidgets('prefills the form and the recommendation, community read-only', (
    tester,
  ) async {
    final (controller, registry) = await makeController();
    registry.recommendation = {
      'model_id': 'test-model',
      'reasoning_effort': 'high',
      'explanation': 'Test model: quick and affordable.',
    };
    await openDraftPage(tester, controller, parsedDraft(proposal()));

    expect(fieldText(tester, 'draft-name'), 'Research helper');
    expect(
      fieldText(tester, 'draft-purpose'),
      'Find sources for the sales team',
    );
    expect(fieldText(tester, 'draft-instructions'), 'Cite every source.');
    expect(find.widgetWithText(InputChip, 'General'), findsOneWidget);
    expect(find.byKey(const Key('draft-community')), findsOneWidget);
    expect(find.text(Uri.parse(draftCommunityUrl).host), findsOneWidget);
    expect(find.byKey(const Key('draft-recommendation')), findsOneWidget);
    expect(find.textContaining('quick and affordable'), findsOneWidget);
    // The recommendation is preselected, with its effort.
    expect(find.text('Test model'), findsOneWidget);
    expect(find.text('high'), findsOneWidget);
    expect(registry.bodies['/v3/beekeeper/get-model-catalog'], {
      'locale': 'en',
    });
    expect(enabled(tester, 'draft-accept'), isTrue);
    expect(enabled(tester, 'draft-save'), isTrue);
  });

  testWidgets('warns when the agent will join a shared channel', (
    tester,
  ) async {
    final (controller, _) = await makeController();
    await openDraftPage(
      tester,
      controller,
      parsedDraft(proposal()),
      linkedChannel: true,
    );
    expect(find.byKey(const Key('linked-agent-warning')), findsOneWidget);
  });

  testWidgets('a draft that names a model keeps it over the recommendation', (
    tester,
  ) async {
    final (controller, registry) = await makeController();
    registry.recommendation = {
      'model_id': 'test-model',
      'reasoning_effort': 'high',
      'explanation': 'Test model: quick.',
    };
    await openDraftPage(tester, controller, parsedDraft(proposal(model: true)));
    expect(find.text('Other model'), findsOneWidget);
    expect(find.text('max'), findsOneWidget);
  });

  testWidgets('validates as register-agent does and removes channels', (
    tester,
  ) async {
    final (controller, _) = await makeController();
    await openDraftPage(tester, controller, parsedDraft(proposal()));

    await tester.enterText(find.byKey(const Key('draft-name')), 'Bad name!');
    await tester.pump();
    expect(find.textContaining('Use 1 to 64 letters'), findsOneWidget);
    expect(enabled(tester, 'draft-accept'), isFalse);
    expect(enabled(tester, 'draft-save'), isFalse);

    await tester.enterText(find.byKey(const Key('draft-name')), 'Scout');
    await tester.enterText(find.byKey(const Key('draft-instructions')), '   ');
    await tester.pump();
    expect(find.text('Add instructions for the agent.'), findsOneWidget);
    expect(enabled(tester, 'draft-accept'), isFalse);

    await tester.enterText(find.byKey(const Key('draft-instructions')), 'Go.');
    await tester.enterText(find.byKey(const Key('draft-purpose')), 'x' * 201);
    await tester.pump();
    expect(find.text('Use at most 200 characters.'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('draft-purpose')), 'Fine');
    await tester.pump();
    expect(enabled(tester, 'draft-accept'), isTrue);

    final chip = find.byKey(const ValueKey('draft-channel-$draftChannelId'));
    await tester.ensureVisible(chip);
    await tester.tap(find.descendant(of: chip, matching: find.byType(Icon)));
    await tester.pump();
    expect(chip, findsNothing);
    expect(
      find.text('The agent will not be added to any channel.'),
      findsOneWidget,
    );
  });

  testWidgets('Save sends the edits to update-agent-draft', (tester) async {
    final (controller, registry) = await makeController();
    registry.draftRows = [proposal()];
    await controller.refreshDrafts();
    await openDraftPage(tester, controller, controller.drafts.single);
    await tester.enterText(find.byKey(const Key('draft-name')), 'Scout');
    await tester.pump();
    await tester.ensureVisible(find.byKey(const Key('draft-save')));
    await tester.tap(find.byKey(const Key('draft-save')));
    await tester.pumpAndSettle();
    final changes =
        registry.bodies['/v3/beekeeper/update-agent-draft']!['changes'] as Map;
    expect(changes['agent_name'], 'Scout');
    expect(changes['channel_ids'], [draftChannelId]);
    expect(find.text('Proposal saved.'), findsOneWidget);
  });

  testWidgets('Accept stays disabled, with the reason, when no model '
      'qualifies', (tester) async {
    final (controller, registry) = await makeController();
    registry.recommendationUnavailable = 'budget_reached';
    registry.models = [
      {
        'id': 'test-model',
        'display_name': 'Test model',
        'supported_reasoning_efforts': ['low', 'high'],
        'available': false,
      },
    ];
    await openDraftPage(tester, controller, parsedDraft(proposal()));
    expect(enabled(tester, 'draft-accept'), isFalse);
    expect(
      tester.widget<Text>(find.byKey(const Key('draft-accept-blocker'))).data,
      contains('budget'),
    );
    expect(find.textContaining('Unavailable now.'), findsOneWidget);
    // Rejecting stays possible.
    expect(enabled(tester, 'draft-reject'), isTrue);
  });

  testWidgets('an update draft is a read-only review', (tester) async {
    final (controller, _) = await makeController();
    await openDraftPage(
      tester,
      controller,
      parsedDraft(draftJson(action: 'update', communityUrl: draftCommunityUrl)),
    );
    expect(find.byType(TextField), findsNothing);
    expect(find.text('Cite every source.'), findsOneWidget);
    expect(find.text('Approve'), findsOneWidget);
    expect(enabled(tester, 'draft-accept'), isTrue);
    expect(find.byKey(const Key('draft-save')), findsNothing);
    expect(find.byType(AgentDraftPage), findsOneWidget);
  });

  testWidgets('Reject asks first, then resolves the draft', (tester) async {
    final (controller, registry) = await makeController();
    registry.draftRows = [proposal()];
    await controller.refreshDrafts();
    bool? result;
    await openDraftPage(
      tester,
      controller,
      controller.drafts.single,
      onResult: (value) => result = value,
    );
    await tester.ensureVisible(find.byKey(const Key('draft-reject')));
    await tester.tap(find.byKey(const Key('draft-reject')));
    await tester.pumpAndSettle();
    expect(find.text('Reject this proposal?'), findsOneWidget);
    await tester.tap(find.byKey(const Key('draft-reject-confirm')));
    await tester.pumpAndSettle();
    expect(registry.calls, contains('reject-agent-draft'));
    expect(result, isTrue);
    expect(controller.drafts, isEmpty);
  });
}
