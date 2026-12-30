import 'package:flutter/material.dart';

import '../../shared/l10n/l10n.dart';

import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../../shared/mentions/agent_identity_provider.dart';
import '../../shared/profile/user_cache_provider.dart';
import '../../shared/theme/theme.dart';
import '../../shared/widgets/avatar_image.dart';
import 'agent_typing_bubble.dart';
import 'channel_identity_names_provider.dart';
import 'channel_typing_provider.dart';
import 'typing_avatar_cluster.dart';

/// One pending reply, shared by everyone currently typing.
class InlineAgentTyping extends ConsumerWidget {
  const InlineAgentTyping({
    super.key,
    required this.channelId,
    required this.entries,
    this.previewAvatars = const {},
    this.knownAgents = const {},
  });
  final String channelId;
  final List<TypingEntry> entries;
  final Map<String, Widget> previewAvatars;

  /// Lowercase pubkeys known to be agents, such as the user's own.
  final Set<String> knownAgents;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final keys = entries.map((entry) => entry.pubkey.toLowerCase()).toSet();
    if (keys.isEmpty) return const SizedBox.shrink();
    // Bound profile resolution and avatar construction independently of fanout.
    final visibleKeys = keys.take(keys.length > 4 ? 3 : 4).toList();
    final profiles = ref.watch(userCacheProvider);
    final bots = ref.watch(agentMentionPubkeysProvider(channelId));
    final labels = watchChannelIdentityLabels(
      ref,
      channelId,
      visibleKeys.where((key) => !previewAvatars.containsKey(key)),
    );
    final name = previewAvatars.containsKey(visibleKeys.first)
        ? context.l10n.channelsDemoAgent
        : labels[visibleKeys.first] ?? context.l10n.channelsSomeone;
    final title = keys.length == 1
        ? name
        : context.l10n.channelsTypingNames(name, keys.length - 1);
    return Semantics(
      liveRegion: true,
      label: keys.length == 1
          ? context.l10n.channelsTypingOne(name)
          : context.l10n.channelsTypingMany(name, keys.length - 1),
      child: ExcludeSemantics(
        child: Padding(
          padding: const EdgeInsets.only(top: Grid.xs, bottom: Grid.xxs),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              TypingAvatarCluster(
                count: keys.length,
                avatars: {
                  for (final key in visibleKeys)
                    key:
                        previewAvatars[key] ??
                        AvatarImage(
                          key: ValueKey('inline-agent-typing-$key'),
                          imageUrl:
                              (profiles[key] ??
                                      ref
                                          .read(userCacheProvider.notifier)
                                          .get(key))
                                  ?.avatarUrl,
                          radius: messageAvatarSize / 2,
                          isAgent:
                              knownAgents.contains(key) ||
                              bots.contains(key) ||
                              (profiles[key]?.isAgent ?? false),
                          backgroundColor: context.controlSurface,
                          fallback: Text(
                            profiles[key]?.initial ??
                                key.substring(0, 1).toUpperCase(),
                          ),
                        ),
                },
              ),
              const SizedBox(width: messageAvatarContentGap),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(left: Grid.xs),
                      child: Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: messageUsernameTextStyle.copyWith(
                          color: context.colors.onSurface,
                          fontSize: 13.1,
                          height: 17 / 13.1,
                        ),
                      ),
                    ),
                    const SizedBox(height: Grid.xxs),
                    const AgentTypingBubble(),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
