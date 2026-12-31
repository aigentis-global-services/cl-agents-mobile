import 'dart:async';

import '../../shared/l10n/l10n.dart';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:colmenis/shared/theme/colmenis_icons.dart';

import '../../shared/mentions/agent_identity_provider.dart';
import '../../shared/relay/relay_closed_policy.dart';
import '../../shared/theme/theme.dart';
import '../../shared/widgets/sheet_action_section.dart';
import '../../shared/widgets/avatar_image.dart';
import '../../shared/widgets/colmenis_loading_indicator.dart';
import '../../shared/widgets/frosted_app_bar.dart';
import '../../shared/widgets/frosted_scaffold.dart';
import '../../shared/widgets/load_error_view.dart';
import '../../shared/widgets/modal_presentation.dart';
import '../channels/compose_bar.dart';
import '../channels/channel_identity_names_provider.dart';
import '../channels/linked_channel_badge.dart';
import '../channels/message_content.dart';
import '../../shared/profile/user_cache_provider.dart';
import '../../shared/profile/user_profile.dart';
import '../profile/user_profile_sheet.dart';
import 'forum_models.dart';
import 'forum_provider.dart';

/// Full-screen page showing a forum post and its replies.
class ForumThreadPage extends HookConsumerWidget {
  final String channelId;
  final String postEventId;
  final String? currentPubkey;
  final bool isMember;
  final bool isArchived;

  const ForumThreadPage({
    super.key,
    required this.channelId,
    required this.postEventId,
    required this.currentPubkey,
    required this.isMember,
    required this.isArchived,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final threadAsync = ref.watch(
      forumThreadProvider((channelId: channelId, eventId: postEventId)),
    );

    // Periodic refresh (every 10s, matching desktop). A settled deadline
    // pauses polling; reopening the thread is the explicit retry.
    useEffect(() {
      final provider = forumThreadProvider((
        channelId: channelId,
        eventId: postEventId,
      ));
      // Only a deadline already settled when this surface mounts is a
      // reopen; a first load that fails after mounting is not retried.
      // Hooks run effects during build, so defer the invalidation past it.
      if (isSettledRelayDeadline(ref.read(provider))) {
        Future.microtask(() {
          if (context.mounted) ref.invalidate(provider);
        });
      }
      final timer = Stream.periodic(const Duration(seconds: 10)).listen((_) {
        if (!isSettledRelayDeadline(ref.read(provider))) {
          ref.invalidate(provider);
        }
      });
      return timer.cancel;
    }, [channelId, postEventId]);

    final isOwnPost =
        threadAsync
            .whenData(
              (t) =>
                  currentPubkey != null &&
                  t.post.pubkey.toLowerCase() == currentPubkey!.toLowerCase(),
            )
            .value ??
        false;

    return FrostedScaffold(
      appBar: FrostedAppBar(
        title: Text(context.l10n.forumThreadTitle),
        actions: [
          if (isOwnPost)
            IconButton(
              onPressed: () =>
                  _showPostActions(context, ref, threadAsync.value!),
              tooltip: context.l10n.forumPostActions,
              icon: const Icon(ColmenisIcons.ellipsis),
            ),
        ],
      ),
      body: threadAsync.when(
        // A retry from an error shows loading, not the stale error and its Retry.
        skipLoadingOnRefresh: !threadAsync.hasError,
        loading: () => Padding(
          padding: EdgeInsets.only(top: frostedAppBarHeight(context)),
          child: Center(
            child: ColmenisLoadingIndicator(
              size: 44,
              semanticLabel: context.l10n.forumLoadingThread,
            ),
          ),
        ),
        error: (e, _) => Padding(
          padding: EdgeInsets.only(top: frostedAppBarHeight(context)),
          child: LoadErrorView(
            message: context.l10n.forumFailedToLoadThread,
            onRetry: () => ref.invalidate(
              forumThreadProvider((channelId: channelId, eventId: postEventId)),
            ),
          ),
        ),
        data: (thread) => _ThreadContent(
          thread: thread,
          channelId: channelId,
          currentPubkey: currentPubkey,
          isMember: isMember,
          isArchived: isArchived,
        ),
      ),
    );
  }

  void _showPostActions(
    BuildContext context,
    WidgetRef ref,
    ForumThreadResponse thread,
  ) {
    showColmenisModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: IconTheme.merge(
          data: const IconThemeData(size: 22),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              Grid.gutter,
              0,
              Grid.gutter,
              Grid.xs,
            ),
            child: SheetActionSection(
              children: [
                ListTile(
                  leading: const Icon(ColmenisIcons.copy),
                  title: Text(sheetContext.l10n.forumCopyText),
                  onTap: () {
                    Navigator.of(sheetContext).pop();
                    Clipboard.setData(ClipboardData(text: thread.post.content));
                  },
                ),
                ListTile(
                  leading: Icon(
                    ColmenisIcons.trash2,
                    color: sheetContext.colors.error,
                  ),
                  title: Text(
                    sheetContext.l10n.forumDeletePost,
                    style: TextStyle(color: sheetContext.colors.error),
                  ),
                  onTap: () {
                    Navigator.of(sheetContext).pop();
                    _confirmDeletePost(context, ref, thread.post.eventId);
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _confirmDeletePost(BuildContext context, WidgetRef ref, String eventId) {
    showColmenisDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(dialogContext.l10n.forumDeletePost),
        content: Text(dialogContext.l10n.forumCannotBeUndone),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(dialogContext.l10n.forumCancel),
          ),
          FilledButton(
            onPressed: () async {
              Navigator.of(dialogContext).pop();
              await deleteForumEvent(
                ref,
                channelId: channelId,
                eventId: eventId,
              );
              if (context.mounted) {
                Navigator.of(context).pop();
              }
            },
            style: FilledButton.styleFrom(
              backgroundColor: dialogContext.colors.error,
            ),
            child: Text(dialogContext.l10n.forumDelete),
          ),
        ],
      ),
    );
  }
}

class _ThreadContent extends HookConsumerWidget {
  final ForumThreadResponse thread;
  final String channelId;
  final String? currentPubkey;
  final bool isMember;
  final bool isArchived;

  const _ThreadContent({
    required this.thread,
    required this.channelId,
    required this.currentPubkey,
    required this.isMember,
    required this.isArchived,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Background media delivery may outlive this route's WidgetRef.
    final providerContainer = ProviderScope.containerOf(context, listen: false);
    final forumDelivery = ForumEventDelivery.capture(providerContainer);
    final post = thread.post;
    final replies = thread.replies;

    // Preload profiles for all participants and tagged mentions.
    final allPubkeys = useMemoized(() {
      final pks = <String>{
        post.pubkey.toLowerCase(),
        ...post.mentionPubkeys.map((pubkey) => pubkey.toLowerCase()),
      };
      for (final reply in replies) {
        pks
          ..add(reply.pubkey.toLowerCase())
          ..addAll(reply.mentionPubkeys.map((pubkey) => pubkey.toLowerCase()));
      }
      return pks.toList()..sort();
    }, [post, replies]);
    final allPubkeysKey = allPubkeys.join('\u0000');

    useEffect(() {
      if (allPubkeys.isNotEmpty) {
        ref.read(userCacheProvider.notifier).preload(allPubkeys);
      }
      return null;
    }, [allPubkeysKey]);

    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: EdgeInsets.only(
              top: frostedAppBarHeight(context),
              bottom: Grid.xs,
            ),
            children: [
              _OriginalPost(post: post, currentPubkey: currentPubkey),

              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: Grid.gutter,
                  vertical: Grid.xxs,
                ),
                child: Row(
                  children: [
                    Icon(
                      ColmenisIcons.messageSquare,
                      size: 16,
                      color: context.colors.onSurfaceVariant,
                    ),
                    const SizedBox(width: Grid.half),
                    Text(
                      context.l10n.forumRepliesCount(replies.length),
                      style: context.textTheme.labelMedium?.copyWith(
                        color: context.colors.onSurfaceVariant,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),

              // Reply list
              if (replies.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(Grid.sm),
                  child: Text(
                    context.l10n.forumNoRepliesYet,
                    style: context.textTheme.bodyMedium?.copyWith(
                      color: context.colors.onSurfaceVariant,
                    ),
                    textAlign: TextAlign.center,
                  ),
                )
              else
                for (final reply in replies)
                  _ReplyRow(
                    reply: reply,
                    currentPubkey: currentPubkey,
                    channelId: channelId,
                    rootEventId: post.eventId,
                  ),
            ],
          ),
        ),

        // Reply composer
        if (isMember && !isArchived)
          ComposeBar(
            channelId: channelId,
            hintText: context.l10n.forumReplyHint,
            onSend:
                (
                  content,
                  mentionPubkeys, {
                  mediaTags = const <List<String>>[],
                }) => forumDelivery.createReply(
                  channelId: channelId,
                  parentEventId: post.eventId,
                  content: content,
                  mentionPubkeys: mentionPubkeys,
                  mediaTags: mediaTags,
                ),
          ),
      ],
    );
  }
}

class _OriginalPost extends ConsumerWidget {
  final ForumPost post;
  final String? currentPubkey;

  const _OriginalPost({required this.post, required this.currentPubkey});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pk = post.pubkey.toLowerCase();
    final profile =
        ref.watch(userCacheProvider.select((cache) => cache[pk])) ??
        ref.read(userCacheProvider.notifier).get(pk);
    final displayName = watchChannelIdentityLabel(ref, post.channelId, pk);
    final externalBadge = pk == currentPubkey?.toLowerCase()
        ? null
        : watchExternalBadge(context, ref, post.channelId, pk);

    final userCache = ref.watch(userCacheProvider);
    final agentMentionPubkeys = agentPubkeysWithProfileOwners(
      knownAgentPubkeys: ref.watch(agentMentionPubkeysProvider(post.channelId)),
      profileOwnedAgentPubkeys: [
        for (final profile in userCache.values)
          if (profile.ownerPubkey != null) profile.pubkey,
      ],
    );
    final mentionNames = mentionNamesWithDirectoryLabels(
      mentionPubkeys: post.mentionPubkeys,
      profileMentionNames: _buildMentionNames(post.mentionPubkeys, userCache),
      directoryDisplayNames: ref.watch(agentDirectoryDisplayNamesProvider),
      agentMentionPubkeys: agentMentionPubkeys,
    );
    final mentionLabels = watchChannelIdentityLabels(
      ref,
      post.channelId,
      post.mentionPubkeys,
    );

    return Padding(
      padding: const EdgeInsets.all(Grid.xs),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              GestureDetector(
                onTap: () => showUserProfileSheet(
                  context,
                  post.pubkey,
                  names: channelIdentityNamesProvider(post.channelId),
                ),
                child: _Avatar(
                  key: ValueKey('forum-original-avatar-${post.eventId}'),
                  profile: profile,
                  pubkey: post.pubkey,
                  radius: 16,
                  isAgent: agentMentionPubkeys.contains(pk),
                ),
              ),
              const SizedBox(width: Grid.xxs),
              Expanded(
                child: Row(
                  children: [
                    Expanded(
                      child: GestureDetector(
                        onTap: () => showUserProfileSheet(
                          context,
                          post.pubkey,
                          names: channelIdentityNamesProvider(post.channelId),
                        ),
                        child: AuthorName(
                          name: displayName,
                          badge: externalBadge,
                        ),
                      ),
                    ),
                    const SizedBox(width: Grid.xxs),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: Grid.xxl),
                      child: Text(
                        formatRelativeTime(post.createdAt),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: messageTimestampTextStyle.copyWith(
                          color: context.colors.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: Grid.xxs),
          MessageContent(
            content: post.content,
            mentionNames: mentionNames,
            mentionLabels: mentionLabels,
            agentMentionPubkeys: agentMentionPubkeys,
            tags: post.tags,
            baseStyle: messageBodyTextStyle.copyWith(
              color: context.colors.onSurface,
            ),
            onMentionTap: (pubkey) => showUserProfileSheet(
              context,
              pubkey,
              names: channelIdentityNamesProvider(post.channelId),
            ),
          ),
        ],
      ),
    );
  }
}

class _ReplyRow extends ConsumerWidget {
  final ThreadReply reply;
  final String? currentPubkey;
  final String channelId;
  final String rootEventId;

  const _ReplyRow({
    required this.reply,
    required this.currentPubkey,
    required this.channelId,
    required this.rootEventId,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pk = reply.pubkey.toLowerCase();
    final profile =
        ref.watch(userCacheProvider.select((cache) => cache[pk])) ??
        ref.read(userCacheProvider.notifier).get(pk);
    final displayName = watchChannelIdentityLabel(ref, channelId, pk);
    final externalBadge = pk == currentPubkey?.toLowerCase()
        ? null
        : watchExternalBadge(context, ref, channelId, pk);

    final userCache = ref.watch(userCacheProvider);
    final agentMentionPubkeys = agentPubkeysWithProfileOwners(
      knownAgentPubkeys: ref.watch(agentMentionPubkeysProvider(channelId)),
      profileOwnedAgentPubkeys: [
        for (final profile in userCache.values)
          if (profile.ownerPubkey != null) profile.pubkey,
      ],
    );
    final mentionNames = mentionNamesWithDirectoryLabels(
      mentionPubkeys: reply.mentionPubkeys,
      profileMentionNames: _buildMentionNames(reply.mentionPubkeys, userCache),
      directoryDisplayNames: ref.watch(agentDirectoryDisplayNamesProvider),
      agentMentionPubkeys: agentMentionPubkeys,
    );
    final mentionLabels = watchChannelIdentityLabels(
      ref,
      channelId,
      reply.mentionPubkeys,
    );

    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: Grid.gutter,
        vertical: Grid.xxs,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              GestureDetector(
                onTap: () => showUserProfileSheet(
                  context,
                  reply.pubkey,
                  names: channelIdentityNamesProvider(channelId),
                ),
                child: _Avatar(
                  key: ValueKey('forum-reply-avatar-${reply.eventId}'),
                  profile: profile,
                  pubkey: reply.pubkey,
                  radius: 12,
                  isAgent: agentMentionPubkeys.contains(pk),
                ),
              ),
              const SizedBox(width: Grid.xxs),
              Expanded(
                child: Row(
                  children: [
                    Expanded(
                      child: GestureDetector(
                        onTap: () => showUserProfileSheet(
                          context,
                          reply.pubkey,
                          names: channelIdentityNamesProvider(channelId),
                        ),
                        child: AuthorName(
                          name: displayName,
                          badge: externalBadge,
                        ),
                      ),
                    ),
                    const SizedBox(width: Grid.xxs),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: Grid.xxl),
                      child: Text(
                        formatRelativeTime(reply.createdAt),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: messageTimestampTextStyle.copyWith(
                          color: context.colors.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              SizedBox(
                width: 28,
                height: 28,
                child: IconButton(
                  onPressed: () => _showActions(context, ref),
                  icon: Icon(
                    ColmenisIcons.ellipsis,
                    size: 16,
                    color: context.colors.onSurfaceVariant,
                  ),
                  padding: EdgeInsets.zero,
                  visualDensity: VisualDensity.compact,
                ),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.only(left: 32, top: Grid.half),
            child: MessageContent(
              content: reply.content,
              mentionNames: mentionNames,
              mentionLabels: mentionLabels,
              agentMentionPubkeys: agentMentionPubkeys,
              tags: reply.tags,
              baseStyle: messageBodyTextStyle.copyWith(
                color: context.colors.onSurface,
              ),
              onMentionTap: (pubkey) => showUserProfileSheet(
                context,
                pubkey,
                names: channelIdentityNamesProvider(channelId),
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _showActions(BuildContext context, WidgetRef ref) {
    final isOwn =
        currentPubkey != null &&
        reply.pubkey.toLowerCase() == currentPubkey!.toLowerCase();

    showColmenisModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: IconTheme.merge(
          data: const IconThemeData(size: 22),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              Grid.gutter,
              0,
              Grid.gutter,
              Grid.xs,
            ),
            child: SheetActionSection(
              children: [
                ListTile(
                  leading: const Icon(ColmenisIcons.copy),
                  title: Text(sheetContext.l10n.forumCopyText),
                  onTap: () {
                    Navigator.of(sheetContext).pop();
                    Clipboard.setData(ClipboardData(text: reply.content));
                  },
                ),
                if (isOwn)
                  ListTile(
                    leading: Icon(
                      ColmenisIcons.trash2,
                      color: sheetContext.colors.error,
                    ),
                    title: Text(
                      sheetContext.l10n.forumDeleteReply,
                      style: TextStyle(color: sheetContext.colors.error),
                    ),
                    onTap: () {
                      Navigator.of(sheetContext).pop();
                      _confirmDelete(context, ref);
                    },
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _confirmDelete(BuildContext context, WidgetRef ref) {
    showColmenisDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(dialogContext.l10n.forumDeleteReply),
        content: Text(dialogContext.l10n.forumCannotBeUndone),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(dialogContext.l10n.forumCancel),
          ),
          FilledButton(
            onPressed: () async {
              Navigator.of(dialogContext).pop();
              await deleteForumEvent(
                ref,
                channelId: channelId,
                eventId: reply.eventId,
                rootEventId: rootEventId,
              );
            },
            style: FilledButton.styleFrom(
              backgroundColor: dialogContext.colors.error,
            ),
            child: Text(dialogContext.l10n.forumDelete),
          ),
        ],
      ),
    );
  }
}

class _Avatar extends StatelessWidget {
  final UserProfile? profile;
  final String pubkey;
  final double radius;
  final bool isAgent;

  const _Avatar({
    super.key,
    required this.profile,
    required this.pubkey,
    required this.radius,
    required this.isAgent,
  });

  @override
  Widget build(BuildContext context) {
    final initial =
        profile?.initial ?? (pubkey.isNotEmpty ? pubkey[0].toUpperCase() : '?');
    final avatarUrl = profile?.avatarUrl;

    return AvatarImage(
      imageUrl: avatarUrl,
      radius: radius,
      backgroundColor: context.controlSurface,
      fallback: Text(
        initial,
        style: TextStyle(
          fontSize: radius * 0.75,
          fontWeight: FontWeight.w600,
          color: context.colors.onPrimaryContainer,
        ),
      ),
      isAgent: isAgent,
    );
  }
}

Map<String, String> _buildMentionNames(
  List<String> mentionPubkeys,
  Map<String, UserProfile> userCache,
) {
  final names = <String, String>{};
  for (final pk in mentionPubkeys) {
    final p = userCache[pk.toLowerCase()];
    if (p?.displayName != null) {
      names[pk.toLowerCase()] = p!.displayName!;
    }
  }
  return names;
}
