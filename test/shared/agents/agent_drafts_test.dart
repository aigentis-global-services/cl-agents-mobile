import 'package:colmenis/shared/agents/agent_drafts.dart';
import 'package:colmenis/shared/agents/remote_agents.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/agent_draft_fixture.dart';

AgentDraftForm _form({
  String name = 'Scout',
  String instructions = 'Reply concisely.',
  String? purpose,
  String? model = 'fast',
  String? effort = 'low',
  List<String> channels = const [],
}) => AgentDraftForm(
  name: name,
  instructions: instructions,
  purpose: purpose,
  modelId: model,
  reasoningEffort: effort,
  channelIds: channels,
);

RemoteAgentModel _model(
  String id, {
  List<String> efforts = const ['low', 'high'],
  bool available = true,
}) =>
    RemoteAgentModel(id: id, name: id, efforts: efforts, available: available);

void main() {
  group('parsing', () {
    test('reads the form, resolver and community of a draft', () {
      final draft = AgentDraft.tryParse(draftJson())!;
      expect(draft.id, 'draft-1');
      expect(draft.isCreate, isTrue);
      expect(draft.resolver, 'requester');
      expect(draft.form.name, 'Research helper');
      expect(draft.form.channelIds, ['11111111-1111-1111-1111-111111111111']);
      expect(draft.communityHost, 'acme-sales.relay.colmenis.ai');
      expect(draft.requestedByAgentName, 'Jarvis');
      expect(draft.expiresAt, DateTime.utc(2099));
    });

    test('a missing form falls back to the payload, a missing resolver to '
        'the owner', () {
      final draft = AgentDraft.tryParse(
        draftJson(withForm: false, withResolver: false),
      )!;
      expect(draft.form.name, 'Research helper');
      expect(draft.form.instructions, 'Cite every source.');
      expect(draft.resolver, 'owner');
    });

    test('the form wins over the payload', () {
      final draft = AgentDraft.tryParse(
        draftJson(
          form: {'agent_name': 'Edited', 'agent_instructions': 'Other.'},
        ),
      )!;
      expect(draft.form.name, 'Edited');
      expect(draft.payload.name, 'Research helper');
    });

    test('rows without an id, and resolved ones, are skipped', () {
      final resolved = draftJson(id: 'done')..['status'] = 'approved';
      final drafts = parseAgentDrafts([
        draftJson(),
        {'status': 'pending'},
        'junk',
        resolved,
      ]);
      expect(drafts.map((draft) => draft.id), ['draft-1']);
      expect(parseAgentDrafts(null), isEmpty);
    });
  });

  group('changes', () {
    test('send the trimmed form, clearing what is empty', () {
      final changes = _form(
        name: ' Scout ',
        instructions: ' Do it. ',
        purpose: '  ',
        model: null,
        effort: null,
      ).toChanges();
      expect(changes, {
        'agent_name': 'Scout',
        'purpose': null,
        'agent_instructions': 'Do it.',
        'model_id': null,
        'reasoning_effort': null,
        'channel_ids': null,
      });
    });

    test('send the model only as a pair, with the channels', () {
      expect(_form(effort: null).toChanges()['model_id'], isNull);
      final changes = _form(
        purpose: ' Find sources ',
        channels: ['a', 'b'],
      ).toChanges();
      expect(changes['model_id'], 'fast');
      expect(changes['reasoning_effort'], 'low');
      expect(changes['purpose'], 'Find sources');
      expect(changes['channel_ids'], ['a', 'b']);
    });
  });

  group('validation', () {
    final catalog = AgentModelCatalog(
      models: [_model('fast'), _model('broke', available: false)],
    );

    test('accepts a valid form', () {
      expect(validateAgentDraftForm(_form(), catalog: catalog), isEmpty);
    });

    test('names follow register-agent', () {
      for (final bad in ['', '   ', 'a' * 65, 'Scout!', 'tab\tname']) {
        expect(
          validateAgentDraftForm(_form(name: bad)),
          contains(AgentDraftField.name),
          reason: bad,
        );
      }
      for (final good in [' Scout ', 'a.b-c_d 9', 'a' * 64]) {
        expect(
          validateAgentDraftForm(_form(name: good)),
          isNot(contains(AgentDraftField.name)),
          reason: good,
        );
      }
    });

    test('instructions are nonblank and at most 20000 characters', () {
      expect(
        validateAgentDraftForm(_form(instructions: '  ')),
        contains(AgentDraftField.instructions),
      );
      expect(
        validateAgentDraftForm(_form(instructions: 'x' * 20001)),
        contains(AgentDraftField.instructions),
      );
      expect(validateAgentDraftForm(_form(instructions: 'x' * 20000)), isEmpty);
    });

    test('the purpose is one line of at most 200 characters', () {
      expect(validateAgentDraftForm(_form(purpose: '')), isEmpty);
      expect(validateAgentDraftForm(_form(purpose: 'p' * 200)), isEmpty);
      expect(
        validateAgentDraftForm(_form(purpose: 'p' * 201)),
        contains(AgentDraftField.purpose),
      );
      expect(
        validateAgentDraftForm(_form(purpose: 'one\ntwo')),
        contains(AgentDraftField.purpose),
      );
    });

    test('the model must be in the catalog, available and support the '
        'effort', () {
      expect(
        validateAgentDraftForm(_form(model: 'gone'), catalog: catalog),
        contains(AgentDraftField.model),
      );
      expect(
        validateAgentDraftForm(_form(model: 'broke'), catalog: catalog),
        contains(AgentDraftField.model),
      );
      expect(
        validateAgentDraftForm(_form(effort: 'max'), catalog: catalog),
        contains(AgentDraftField.model),
      );
      expect(
        validateAgentDraftForm(_form(effort: null), catalog: catalog),
        contains(AgentDraftField.model),
      );
      // Not loaded yet: the model is left to the server.
      expect(validateAgentDraftForm(_form(model: 'gone')), isEmpty);
      expect(validateAgentDraftForm(_form(model: null, effort: null)), isEmpty);
    });

    test('at most ten distinct channels', () {
      final ids = [for (var i = 0; i < 11; i++) 'c$i'];
      expect(
        validateAgentDraftForm(_form(channels: ids)),
        contains(AgentDraftField.channels),
      );
      expect(
        validateAgentDraftForm(_form(channels: ids.take(10).toList())),
        isEmpty,
      );
    });
  });

  group('model choice', () {
    test('the form model wins, then an available recommendation', () {
      final catalog = AgentModelCatalog(
        models: [
          _model('fast'),
          _model('deep', efforts: ['medium', 'high']),
        ],
        recommendation: const AgentModelRecommendation(
          modelId: 'deep',
          reasoningEffort: 'high',
          explanation: 'Deep: good for analysis.',
        ),
      );
      expect(draftStartingModel(catalog, _form()), ('fast', 'low'));
      expect(draftStartingModel(catalog, _form(model: 'fast', effort: 'max')), (
        'fast',
        'low',
      ));
      expect(draftStartingModel(catalog, _form(model: null, effort: null)), (
        'deep',
        'high',
      ));
      expect(draftStartingModel(catalog, _form(model: 'gone', effort: 'low')), (
        'deep',
        'high',
      ));
    });

    test('an unavailable recommendation is not preselected', () {
      final catalog = AgentModelCatalog(
        models: [_model('deep', available: false)],
        recommendation: const AgentModelRecommendation(
          modelId: 'deep',
          reasoningEffort: 'high',
          explanation: '',
        ),
      );
      expect(draftStartingModel(catalog, _form(model: null, effort: null)), (
        null,
        null,
      ));
    });

    test('Accept is blocked only when no model qualifies and none is '
        'chosen', () {
      final none = AgentModelCatalog(
        models: [_model('fast'), _model('broke', available: false)],
        recommendationUnavailable: 'budget_reached',
      );
      expect(agentDraftAcceptBlocker(none, null, null), contains('budget'));
      expect(agentDraftAcceptBlocker(none, 'broke', 'low'), isNotNull);
      expect(agentDraftAcceptBlocker(none, 'fast', 'low'), isNull);
      expect(agentDraftAcceptBlocker(none, 'fast', 'max'), isNotNull);
      expect(
        agentDraftAcceptBlocker(
          AgentModelCatalog(models: [_model('fast')]),
          null,
          null,
        ),
        isNull,
      );
      expect(agentDraftAcceptBlocker(null, null, null), isNull);
      expect(
        recommendationUnavailableMessage('none_allowed'),
        contains('allows no model'),
      );
    });
  });

  group('catalog models', () {
    test('an old catalog reads as available models with no claims', () {
      final model = RemoteAgentModel.fromJson({
        'id': 'm',
        'display_name': 'M',
        'supported_reasoning_efforts': ['low'],
      });
      expect(model.available, isTrue);
      expect(model.purposes, isEmpty);
      expect(model.costTier, isNull);
      expect(model.description, isNull);
    });

    test('reads purposes, cost tier, description and availability', () {
      final model = RemoteAgentModel.fromJson({
        'id': 'm',
        'display_name': 'M',
        'supported_reasoning_efforts': ['low'],
        'purposes': ['chat', 7, 'code'],
        'cost_tier': 'low',
        'description': ' Fast and cheap. ',
        'available': false,
      });
      expect(model.purposes, ['chat', 'code']);
      expect(model.costTier, 'low');
      expect(model.description, 'Fast and cheap.');
      expect(model.available, isFalse);
    });

    test('a recommendation needs a model and an effort', () {
      expect(AgentModelRecommendation.tryParse(null), isNull);
      expect(AgentModelRecommendation.tryParse({'model_id': 'm'}), isNull);
      final parsed = AgentModelRecommendation.tryParse({
        'model_id': 'm',
        'reasoning_effort': 'low',
        'explanation': 'Because.',
      })!;
      expect(parsed.explanation, 'Because.');
    });
  });

  group('messages', () {
    test('expiry counts days, hours and minutes', () {
      final now = DateTime.utc(2026, 12, 25);
      expect(agentDraftExpiry(null, now), '');
      expect(agentDraftExpiry(DateTime.utc(2026, 12, 24), now), 'Expired');
      expect(
        agentDraftExpiry(DateTime.utc(2026, 12, 31, 12), now),
        'Expires in 6 days',
      );
      expect(
        agentDraftExpiry(DateTime.utc(2026, 12, 26), now),
        'Expires in 1 day',
      );
      expect(
        agentDraftExpiry(DateTime.utc(2026, 12, 25, 3), now),
        'Expires in 3 hours',
      );
      expect(
        agentDraftExpiry(DateTime.utc(2026, 12, 25, 0, 20), now),
        'Expires in 20 minutes',
      );
    });

    test('an approval names the agent and what could not be done', () {
      expect(
        agentDraftApprovalMessage(
          create: true,
          agentName: 'Scout',
          registered: true,
          notAdded: [],
          channelsAttempted: true,
        ),
        'Created Scout.',
      );
      expect(
        agentDraftApprovalMessage(
          create: true,
          agentName: 'Scout',
          registered: true,
          notAdded: ['general', 'ops'],
          channelsAttempted: true,
        ),
        contains('Could not add it to general, ops'),
      );
      expect(
        agentDraftApprovalMessage(
          create: true,
          agentName: 'Scout',
          registered: false,
          notAdded: ['general'],
          channelsAttempted: false,
        ),
        allOf(contains('may not answer'), contains('Add it to general')),
      );
      expect(
        agentDraftApprovalMessage(
          create: false,
          agentName: 'Scout',
          registered: true,
          notAdded: [],
          channelsAttempted: false,
        ),
        'Change approved.',
      );
    });
  });
}
