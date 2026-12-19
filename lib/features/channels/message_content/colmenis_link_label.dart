import 'dart:math' as math;

import '../../../shared/deeplink/deep_link.dart';

/// The short label a Colmenis channel, message, repo, pull request or issue link
/// shows in place of its URL, or null for any other link. [channelName] gives
/// a channel's display name, or null when it is unknown.
String? colmenisLinkLabel(
  ColmenisDeepLink? link,
  String? Function(String channelId) channelName,
) => switch (link) {
  ChannelDeepLink(:final channelId) => colmenisChannelLabel(
    channelId,
    channelName,
  ),
  MessageDeepLink(:final channelId, :final messageId) =>
    '${colmenisChannelLabel(channelId, channelName)} · ${shortColmenisId(messageId)}',
  EntityDeepLink(type: 'repo', :final repository) => repository,
  EntityDeepLink(:final repository, :final eventId) =>
    '$repository · ${shortColmenisId(eventId ?? '')}',
  _ => null,
};

/// [channelId]'s display name, or its first 8 characters when unknown.
String colmenisChannelLabel(
  String channelId,
  String? Function(String channelId) channelName,
) => channelName(channelId) ?? shortColmenisId(channelId);

/// The first 8 characters of an id, as Colmenis links show it.
String shortColmenisId(String id) => id.substring(0, math.min(8, id.length));
