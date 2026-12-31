/// The agent registry and relay facts behind the Agents screens.
library;

import 'package:colmenis/shared/agents/remote_agents.dart';
import 'package:colmenis/shared/hosted/account_identity_store.dart';
import 'package:colmenis/shared/relay/relay.dart';
import 'package:colmenis/shared/relay/relay_author_provider.dart';
import 'package:hooks_riverpod/misc.dart';
import 'package:nostr/nostr.dart' as nostr;

import '../../helpers/agent_draft_fixture.dart';
import '../../helpers/remote_agents_fixture.dart';
import 'harness.dart';
import 'world.dart';

class _AgentsRelay extends QuietRelay {
  _AgentsRelay(this.registered);

  final List<nostr.Keys> registered;

  @override
  Future<List<NostrEvent>> fetchHistory(
    NostrFilter filter, {
    Duration timeout = const Duration(seconds: 8),
  }) async {
    if (filter.kinds.contains(30177)) {
      return [
        for (final agent in registered)
          NostrEvent.fromJson(
            nostr.Event.from(
              kind: 30177,
              content: '{"name":"Agent"}',
              secretKey: fakeOwner.secret,
              createdAt: 1,
              tags: [
                ['d', agent.public],
                ['runtime', 'block.claude-code/claude-code'],
              ],
            ).toMap(),
          ),
      ];
    }
    if (filter.kinds.contains(0)) {
      return [
        for (final agent in registered)
          if (filter.authors?.contains(agent.public) ?? false)
            signedAgentProfile(
              agent,
              fakeOwner,
              content: '{"name":"${people[agent.public]!.displayName}"}',
            ),
      ];
    }
    return [];
  }
}

Map<String, dynamic> proposal() => draftJson(
  name: 'Analista de cuentas',
  agentName: 'Nizz',
  communityUrl: community().relayUrl,
  expiresAt: DateTime.now()
      .toUtc()
      .add(const Duration(days: 7))
      .toIso8601String(),
  payload: {
    'agent_name': 'Analista de cuentas',
    'purpose': 'Resumir el estado de cada cuenta antes de las juntas',
    'agent_instructions':
        'Revisa los canales del equipo comercial y entrega un resumen breve '
        'con pendientes y riesgos.',
    'channel_ids': [generalId],
  },
);

/// The overrides for a signed-in owner of [withAgents] agents, and the
/// controller the Agents screens take.
Future<(List<Override>, RelayFakeController)> agentsWorld(
  Variant variant, {
  bool withAgents = true,
}) async {
  final registry = FakeRegistry(bound: fakeOwner.public)
    ..models = [
      {
        'id': 'standard',
        'display_name': 'Claude Sonnet',
        'supported_reasoning_efforts': ['low', 'high'],
      },
    ]
    ..draftRows = [if (withAgents) proposal()];
  final keys = withAgents ? [nizzKeys, salesKeys] : <nostr.Keys>[];
  registry.listed = [
    for (final agent in keys)
      {
        'agent_pubkey': agent.public,
        'agent_id': agent.public.substring(0, 8),
        'agent_name': people[agent.public]!.displayName,
        'status': 'BEEKEEPER_AGENT_STATUS_ACTIVE',
        'model_id': 'standard',
        'reasoning_effort': 'high',
      },
  ];
  final overrides = await world(
    variant,
    registry: registry,
    withAgents: withAgents,
    relay: () => _AgentsRelay(keys),
  );
  await AccountIdentityStore()
      .forSubject(registry.account!.subject)
      .create(fakeOwner.nsec);
  final controller = RelayFakeController(registry);
  return (
    [
      ...overrides,
      remoteAgentControllerProvider.overrideWithValue(controller),
      relayAuthorProvider(
        community().relayUrl,
      ).overrideWith((ref) async => 'e' * 64),
    ],
    controller,
  );
}
