import 'dart:convert';

import 'package:colmenis/shared/agents/agent_draft_routes.dart';
import 'package:colmenis/shared/agents/agent_drafts.dart';
import 'package:colmenis/shared/hosted/account_identity_store.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/agent_draft_fixture.dart';
import '../../helpers/remote_agents_fixture.dart';

const _update = '/v3/beekeeper/update-agent-draft';
const _approve = '/v3/beekeeper/approve-agent-draft';
const _attest = '/v3/beekeeper/attest-agent';
const _catalog = '/v3/beekeeper/get-model-catalog';

AgentDraftForm _edited() => const AgentDraftForm(
  name: ' Renamed ',
  purpose: 'Find sources',
  instructions: 'Cite every source.',
  modelId: 'test-model',
  reasoningEffort: 'high',
  channelIds: ['11111111-1111-1111-1111-111111111111'],
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    SharedPreferences.setMockInitialValues({});
  });

  Future<(RelayFakeController, FakeRegistry)> signedIn([
    List<Map<String, dynamic>>? drafts,
  ]) async {
    final registry = FakeRegistry(bound: fakeOwner.public)
      ..draftRows = drafts ?? [draftJson()];
    await AccountIdentityStore().forSubject(fakeSubject).create(fakeOwner.nsec);
    final controller = RelayFakeController(registry);
    addTearDown(() {
      controller.dispose();
      controller.relayAuth.dispose();
      registry.dispose();
    });
    // As the Agents page does: the registry is loaded before drafts are read.
    await controller.run(controller.refresh);
    return (controller, registry);
  }

  group('listing', () {
    test('reads the pending drafts, quietly when it cannot', () async {
      final (controller, registry) = await signedIn();
      await controller.refreshDrafts();
      expect(controller.drafts.map((draft) => draft.id), ['draft-1']);

      registry.failDraftList = true;
      await controller.refreshDrafts();
      expect(controller.drafts, hasLength(1));
      expect(controller.failure, isEmpty);

      registry.signedIn = false;
      await controller.refreshDrafts();
      expect(controller.drafts, isEmpty);
    });
  });

  group('model catalog', () {
    test(
      'carries the purpose and locale, and reads the recommendation',
      () async {
        final (controller, registry) = await signedIn();
        registry.recommendation = {
          'model_id': 'test-model',
          'reasoning_effort': 'high',
          'explanation': 'Test model: fast and cheap.',
        };
        registry.models = [
          {
            'id': 'test-model',
            'display_name': 'Test model',
            'supported_reasoning_efforts': ['low', 'high'],
            'purposes': ['code'],
            'cost_tier': 'low',
            'description': 'Fast and cheap.',
            'available': true,
          },
        ];
        final catalog = await controller.modelCatalogFor(
          purpose: 'code',
          locale: 'en',
        );
        expect(registry.bodies[_catalog], {'purpose': 'code', 'locale': 'en'});
        expect(
          catalog.recommendation!.explanation,
          'Test model: fast and cheap.',
        );
        expect(catalog.recommendationUnavailable, isNull);
        expect(catalog.models.single.description, 'Fast and cheap.');
      },
    );

    test('reports why nothing is recommended', () async {
      final (controller, registry) = await signedIn();
      registry.recommendationUnavailable = 'none_available';
      final catalog = await controller.modelCatalogFor();
      expect(catalog.recommendation, isNull);
      expect(catalog.recommendationUnavailable, 'none_available');
    });

    test('an old catalog still loads, with the old request', () async {
      final (controller, registry) = await signedIn();
      final models = await controller.modelCatalog();
      expect(models.map((model) => model.id), ['test-model', 'other-model']);
      expect(registry.bodies[_catalog], isEmpty);
      expect(models.every((model) => model.available), isTrue);
    });
  });

  group('save', () {
    test('sends the edited form and keeps the stored draft', () async {
      final (controller, registry) = await signedIn();
      await controller.refreshDrafts();
      final saved = await controller.saveAgentDraft(
        controller.drafts.single,
        _edited(),
      );
      expect(registry.bodies[_update], {
        'draft_id': 'draft-1',
        'changes': {
          'agent_name': 'Renamed',
          'purpose': 'Find sources',
          'agent_instructions': 'Cite every source.',
          'model_id': 'test-model',
          'reasoning_effort': 'high',
          'channel_ids': ['11111111-1111-1111-1111-111111111111'],
        },
      });
      expect(saved!.form.name, 'Renamed');
      expect(controller.drafts.single.form.name, 'Renamed');
    });

    test('words a model the community no longer offers', () async {
      final (controller, registry) = await signedIn();
      await controller.refreshDrafts();
      registry.draftRefusal = (
        status: 409,
        code: 'model_not_offered',
        reason: null,
      );
      expect(
        await controller.saveAgentDraft(controller.drafts.single, _edited()),
        isNull,
      );
      expect(controller.failure, contains('no longer offers the chosen model'));
      expect(controller.drafts, hasLength(1));
    });
  });

  group('approve', () {
    test('sends the changes, then attests the created agent in the '
        "draft's community", () async {
      final (controller, registry) = await signedIn();
      await controller.refreshDrafts();
      final approval = await controller.approveAgentDraft(
        controller.drafts.single,
        form: _edited(),
      );
      expect(approval!.agentPubkey, fakeAgent);
      expect(approval.agentName, 'Renamed');
      expect(approval.registered, isTrue);
      expect(registry.bodies[_approve]!['changes']['agent_name'], 'Renamed');
      final attest = registry.bodies[_attest]!;
      expect(attest['agent_pubkey'], fakeAgent);
      expect(attest['community_url'], 'wss://acme-sales.relay.colmenis.ai');
      final tag = jsonDecode(attest['owner_auth_tag_json'] as String) as List;
      expect(tag[0], 'auth');
      expect(tag[1], fakeOwner.public);
      expect(
        registry.calls,
        containsAllInOrder([
          'approve-agent-draft',
          'attest-agent',
          'publish-policy',
        ]),
      );
      expect(controller.drafts, isEmpty);
    });

    test(
      'an update draft is approved without changes or attestation',
      () async {
        final (controller, registry) = await signedIn([
          draftJson(action: 'update'),
        ]);
        await controller.refreshDrafts();
        final approval = await controller.approveAgentDraft(
          controller.drafts.single,
          form: _edited(),
        );
        expect(approval, isNotNull);
        expect(registry.bodies[_approve], {'draft_id': 'draft-1'});
        expect(registry.calls, isNot(contains('attest-agent')));
        expect(controller.drafts, isEmpty);
      },
    );

    test(
      'tells a person who may not create agents here to ask an admin',
      () async {
        final (controller, registry) = await signedIn();
        await controller.refreshDrafts();
        registry.draftRefusal = (
          status: 403,
          code: 'authorization_denied',
          reason: 'agent_creation',
        );
        expect(
          await controller.approveAgentDraft(
            controller.drafts.single,
            form: _edited(),
          ),
          isNull,
        );
        expect(
          controller.failure,
          'You cannot create agents in this community. '
          'Ask a community admin for permission.',
        );
        expect(controller.drafts, hasLength(1));
        expect(registry.calls, isNot(contains('attest-agent')));
      },
    );

    test('words each refusal of the runtime', () async {
      final (controller, registry) = await signedIn();
      await controller.refreshDrafts();
      final expected = {
        'model_not_offered': 'no longer offers',
        'limit_reached': 'agent limit',
        'draft_expired': 'expired',
        'draft_resolved': 'already resolved',
        'name_conflict': 'already have an agent',
        'community_unavailable': 'not available right now',
      };
      for (final entry in expected.entries) {
        registry.draftRefusal = (status: 409, code: entry.key, reason: null);
        await controller.approveAgentDraft(controller.drafts.single);
        expect(controller.failure, contains(entry.value), reason: entry.key);
      }
    });
  });

  test('reject resolves the draft', () async {
    final (controller, registry) = await signedIn();
    await controller.refreshDrafts();
    expect(await controller.rejectAgentDraft(controller.drafts.single), isTrue);
    expect(registry.bodies['/v3/beekeeper/reject-agent-draft'], {
      'draft_id': 'draft-1',
    });
    expect(controller.drafts, isEmpty);
  });
}
