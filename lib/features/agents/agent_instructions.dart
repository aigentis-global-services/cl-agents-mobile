import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../shared/community/community_provider.dart';
import '../../shared/l10n/l10n.dart';
import '../../shared/relay/relay.dart';
import '../../shared/relay/relay_author_provider.dart';
import '../../shared/theme/theme.dart';
import '../../shared/widgets/colmenis_loading_indicator.dart';

/// Artifact type, and UUIDv5 name seed, of a channel's agent instructions.
// Wire format, kept for compatibility with stored events.
const agentInstructionsArtifactType = 'buzz.agent.instructions';

/// Reads only the selected owner's community-scoped agent configuration.
final agentInstructionsProvider = FutureProvider.autoDispose
    .family<String?, String>((ref, pubkey) async {
      final community = ref.watch(activeCommunityProvider).asData?.value;
      final owner = community?.pubkey;
      if (owner == null) return null;
      final relay = ref.watch(relaySessionProvider.notifier);
      Future<List<NostrEvent>> query(NostrFilter filter) =>
          relay.queryRelay([filter]);
      final relayAuthor = await ref.watch(
        relayAuthorProvider(community!.relayUrl).future,
      );
      if (relayAuthor == null) return null;
      return loadAgentInstructions(pubkey, owner, relayAuthor, query);
    });

/// Only published config is authoritative; local desktop overrides cannot be
/// inferred from legacy registration or definition prompts.
Future<String?> loadAgentInstructions(
  String pubkey,
  String owner,
  String relayAuthor,
  Future<List<NostrEvent>> Function(NostrFilter) query,
) async {
  final channels = await query(
    NostrFilter(
      kinds: const [39000],
      authors: [relayAuthor],
      tags: {
        '#P': [owner],
        '#t': [pubkey],
      },
    ),
  );
  final configs = channels.where((event) {
    final channel = ChannelData.fromEvent(event);
    return event.kind == 39000 &&
        event.pubkey == relayAuthor &&
        channel.creator == owner &&
        channel.channelType == 'system' &&
        channel.labels.contains('agent-config') &&
        channel.labels.contains(pubkey);
  }).toList();
  if (channels.length >= 100) {
    throw const FormatException('Too many config channels');
  }
  configs.sort((a, b) {
    final left = int.tryParse(a.getTagValue('created_at') ?? '');
    final right = int.tryParse(b.getTagValue('created_at') ?? '');
    final order = left == null
        ? (right == null ? 0 : 1)
        : (right == null ? -1 : left.compareTo(right));
    return order != 0
        ? order
        : (a.getTagValue('d') ?? '').compareTo(b.getTagValue('d') ?? '');
  });
  if (configs.isNotEmpty) {
    final channel = ChannelData.fromEvent(configs.first);
    if (channel.isArchived) return null;
    final id = const Uuid().v5(channel.id, agentInstructionsArtifactType);
    final artifacts = await query(
      NostrFilter(
        kinds: const [45010],
        extensions: const {'artifact': 'current'},
        tags: {
          '#d': [id],
          '#h': [channel.id],
        },
      ),
    );
    if (artifacts.length != 1) return null;
    final event = artifacts.single;
    if (event.kind != 45010 ||
        event.getTagValue('d') != id ||
        event.getTagValue('h') != channel.id ||
        event.getTagValue('type') != agentInstructionsArtifactType ||
        event.getTagValue('ar') != '1' ||
        !['create', 'update', 'restore'].contains(event.getTagValue('op'))) {
      return null;
    }
    final data = jsonDecode(event.content);
    if (data is! Map ||
        data['version'] != 1 ||
        data['text'] is! String ||
        (data['text'] as String).contains('\u0000')) {
      throw const FormatException('Invalid instructions');
    }
    return data['text'] as String;
  }
  return null;
}

/// Read-only instructions, with explicit unavailable and retry states.
///
/// A remote agent's instructions live in its Builderlab registry row, not in
/// published config, so [registryRow] (when set) is the only source. Like
/// desktop, an absent `agent_instructions` field means none are set, and a
/// non-string value is an invalid listing.
class AgentInstructions extends ConsumerWidget {
  const AgentInstructions({required this.pubkey, this.registryRow, super.key});
  final String pubkey;
  final Map<String, dynamic>? registryRow;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final row = registryRow;
    if (row != null) {
      final text = row['agent_instructions'] ?? '';
      return text is String
          ? _InstructionsText(text)
          : Text(l10n.agentsInstructionsLoadFailed);
    }
    final instructions = ref.watch(agentInstructionsProvider(pubkey));
    return instructions.when(
      loading: () => Center(
        child: ColmenisLoadingIndicator(
          semanticLabel: l10n.agentsInstructionsLoading,
        ),
      ),
      error: (_, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(l10n.agentsInstructionsLoadFailed),
          TextButton(
            onPressed: () {
              final community = ref.read(activeCommunityProvider).asData?.value;
              if (community != null) {
                ref.invalidate(relayAuthorProvider(community.relayUrl));
              }
              ref.invalidate(agentInstructionsProvider(pubkey));
            },
            child: Text(l10n.commonRetry),
          ),
        ],
      ),
      data: _InstructionsText.new,
    );
  }
}

class _InstructionsText extends StatelessWidget {
  const _InstructionsText(this.text);
  final String? text;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final text = this.text;
    return SelectableText(
      text == null
          ? l10n.agentsInstructionsUnavailableOnMobile
          : text.trim().isEmpty
          ? l10n.agentsInstructionsEmpty
          : text,
      style: context.textTheme.bodyMedium,
    );
  }
}
