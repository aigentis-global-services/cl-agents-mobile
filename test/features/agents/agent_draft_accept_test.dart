import 'package:colmenis/features/channels/channel_management_provider.dart';
import 'package:colmenis/shared/hosted/account_identity_store.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/agent_draft_fixture.dart';
import '../../helpers/remote_agents_fixture.dart';
import 'agent_draft_harness.dart';

class _Actions extends Mock implements ChannelActions {}

/// [AccountIdentityStore] serializes through a static queue whose futures
/// belong to the fake-async zone that created them, so this file holds only
/// one widget test that touches the store.
void main() {
  testWidgets('Accept approves with the edits, attests, then adds the agent to '
      'the channels', (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    SharedPreferences.setMockInitialValues({});
    final registry = FakeRegistry(bound: fakeOwner.public)
      ..draftRows = [
        draftJson(
          communityUrl: draftCommunityUrl,
          payload: {
            'agent_name': 'Research helper',
            'agent_instructions': 'Cite every source.',
            'channel_ids': [draftChannelId],
          },
        ),
      ];
    await AccountIdentityStore().forSubject(fakeSubject).create(fakeOwner.nsec);
    final controller = RelayFakeController(registry);
    addTearDown(() {
      controller.dispose();
      controller.relayAuth.dispose();
      registry.dispose();
    });
    final actions = _Actions();
    when(
      () => actions.addMembers(channelId: draftChannelId, pubkeys: [fakeAgent]),
    ).thenAnswer((_) async {});
    await controller.refreshDrafts();
    bool? result;
    await openDraftPage(
      tester,
      controller,
      controller.drafts.single,
      overrides: [channelActionsProvider.overrideWithValue(actions)],
      onResult: (value) => result = value,
    );

    await tester.enterText(find.byKey(const Key('draft-name')), 'Scout');
    await tester.pump();
    await tester.ensureVisible(find.byKey(const Key('draft-accept')));
    await tester.tap(find.byKey(const Key('draft-accept')));
    await tester.pumpAndSettle();

    expect(
      registry.calls,
      containsAllInOrder(['approve-agent-draft', 'attest-agent']),
    );
    expect(
      (registry.bodies['/v3/beekeeper/approve-agent-draft']!['changes']
          as Map)['agent_name'],
      'Scout',
    );
    expect(
      registry.bodies['/v3/beekeeper/attest-agent']!['community_url'],
      draftCommunityUrl,
    );
    verify(
      () => actions.addMembers(channelId: draftChannelId, pubkeys: [fakeAgent]),
    ).called(1);
    expect(result, isTrue);
    expect(find.text('Created Scout.'), findsOneWidget);
  });
}
