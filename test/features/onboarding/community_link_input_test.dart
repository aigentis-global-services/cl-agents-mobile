import 'package:colmenis/shared/deeplink/community_link_input.dart';
import 'package:colmenis/shared/deeplink/deep_link.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('normalizes addresses through the existing community parser', () {
    for (final (value, relay) in [
      (' team.relay.colmenis.ai ', 'wss://team.relay.colmenis.ai'),
      ('https://team.relay.colmenis.ai/', 'wss://team.relay.colmenis.ai'),
      ('wss://team.relay.colmenis.ai', 'wss://team.relay.colmenis.ai'),
      ('secondary.example', 'wss://secondary.example'),
      ('relay.example.com:8443', 'wss://relay.example.com:8443'),
    ]) {
      final uri = parseCommunityLinkInput(value)!;
      final link = parseColmenisDeepLink(uri) as AddCommunityDeepLink;
      expect(link.relayUrl, relay, reason: value);
    }
  });

  test('preserves the invite and its destination', () {
    final uri = parseCommunityLinkInput(
      'https://primary.example/invite/fixture',
    )!;
    final link = parseColmenisDeepLink(uri) as InviteDeepLink;
    expect(link.code, 'fixture');
    expect(link.relayUrl, 'wss://primary.example');
  });

  test('rejects unrelated actions and unsafe or incomplete addresses', () {
    for (final value in [
      '',
      'not a link',
      'http://community.example.com',
      'ws://secondary.example',
      'https://user:secret@community.example.com',
      'https://community.example.com/other',
      'https://community.example.com/invite/',
      'https://primary.example/invite/fixture/',
      'https://community.example.com#secret',
      'https://community.example.com?token=secret',
      'https://127.0.0.1',
      'https://community.example.com.',
      'colmenis://channel/580ca78b-9dae-46f3-8854-bd671853ba32',
      'nostrpair://example',
    ]) {
      expect(parseCommunityLinkInput(value), isNull, reason: value);
    }
  });
}
