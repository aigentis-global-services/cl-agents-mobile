import 'package:colmenis/features/channels/message_content/link_normalizer.dart';
import 'package:colmenis/shared/deeplink/deep_link.dart';
import 'package:colmenis/shared/me/me_chat_title.dart';
import 'package:flutter_test/flutter_test.dart';

// Messages already stored on relays carry links written with the scheme used
// before the rename. They keep opening in the app; new links use `colmenis://`.
void main() {
  const channel = '580ca78b-9dae-46f3-8854-bd671853ba32';
  const id = 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';

  test('the app scheme is colmenis and the legacy scheme still opens', () {
    expect(deepLinkScheme, 'colmenis');
    expect(isDeepLinkScheme('colmenis'), isTrue);
    expect(isDeepLinkScheme(legacyDeepLinkScheme), isTrue);
    expect(isDeepLinkScheme('https'), isFalse);
    expect(isDeepLinkScheme(null), isFalse);
  });

  test('new links use the colmenis scheme', () {
    expect(
      buildMessageLink(channelId: channel, messageId: id),
      startsWith('colmenis://message?'),
    );
  });

  test('parses legacy channel, message, join and entity links', () {
    expect(
      parseColmenisDeepLink(Uri.parse('buzz://channel/$channel')),
      const ChannelDeepLink(channelId: channel),
    );
    expect(
      parseMessageDeepLink(Uri.parse('buzz://message?channel=$channel&id=$id')),
      const MessageDeepLink(channelId: channel, messageId: id),
    );
    expect(
      parseInviteDeepLink(
        Uri.parse('buzz://join?relay=wss%3A%2F%2Frelay.example.com&code=abc'),
      ),
      const InviteDeepLink(relayUrl: 'wss://relay.example.com', code: 'abc'),
    );
    expect(
      parseEntityDeepLink(
        Uri.parse('buzz://repo?owner=${'b' * 64}&d=platform'),
      ),
      isNotNull,
    );
  });

  test('parses a legacy agent creation link', () {
    expect(
      parseAgentCreationDeepLink(Uri.parse('buzz://agent/new?card=av_1')),
      const AgentCreationDeepLink('av_1'),
    );
  });

  test('autolinks legacy bare links in message text', () {
    const url = 'buzz://message?channel=channel-1&id=message-1';
    expect(normalizeBareLinks('See $url'), 'See [$url]($url)');
  });

  test('drops a leading legacy source link from a Solo chat title', () {
    expect(
      startingMeChatTitle('buzz://message?channel=c&id=m Summarize this'),
      'Summarize this',
    );
  });
}
