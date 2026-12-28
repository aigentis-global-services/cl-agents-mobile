import 'package:colmenis/shared/animated_avatar.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const posterUrl = 'https://relay.example/media/poster.png';
  const animationUrl = 'https://relay.example/media/animation.png?loop=1';

  test('parses the selected poster and animated PNG URLs', () {
    final url = buildAnimatedAvatarUrl(posterUrl, animationUrl);

    final parsed = parseAnimatedAvatarUrl(url);

    expect(parsed?.posterUrl, posterUrl);
    expect(parsed?.animationUrl, animationUrl);
  });

  test('builds the shared desktop and mobile fragment format', () {
    expect(
      buildAnimatedAvatarUrl(posterUrl, animationUrl),
      '$posterUrl#buzz-anim=${Uri.encodeComponent(animationUrl)}',
    );
  });

  test('rejects malformed and non-http animated avatar URLs', () {
    expect(parseAnimatedAvatarUrl(posterUrl), isNull);
    expect(parseAnimatedAvatarUrl('$posterUrl#buzz-anim='), isNull);
    expect(parseAnimatedAvatarUrl('$posterUrl#buzz-anim=%E0%A4%A'), isNull);
    expect(parseAnimatedAvatarUrl('$posterUrl#buzz-anim=%'), isNull);
    expect(
      parseAnimatedAvatarUrl(
        '$posterUrl#buzz-anim=${Uri.encodeComponent('javascript:alert(1)')}',
      ),
      isNull,
    );
    expect(
      parseAnimatedAvatarUrl(
        'data:image/png;base64,xx#buzz-anim='
        '${Uri.encodeComponent(animationUrl)}',
      ),
      isNull,
    );
  });

  test('maps a pack URL saved with the previous host to the current one', () {
    const path = 'avatars/a/poster/b/c.png';
    const legacy = 'https://dwwgwmfqqjotj.cloudfront.net/$path';
    const current = 'https://assets.colmenis.ai/$path';
    expect(canonicalAvatarUrl(legacy), current);
    expect(canonicalAvatarUrl(current), current);
    expect(
      canonicalAvatarUrl('$legacy?v=1#buzz-anim=x'),
      '$current?v=1#buzz-anim=x',
    );
    expect(usesInsetAgentArtwork(legacy), isTrue);
    for (final other in [
      'https://relay.example/$path',
      'https://dwwgwmfqqjotj.cloudfront.net.evil.example/$path',
      'https://evil.example/?u=$legacy',
      'http://dwwgwmfqqjotj.cloudfront.net/$path',
      'https://dwwgwmfqqjotj.cloudfront.net/other/a.png',
    ]) {
      expect(canonicalAvatarUrl(other), other);
    }
  });

  test('only HTTP(S) URLs, in any case, can be preset artwork', () {
    const preset = 'assets.colmenis.ai/avatars/a/poster/b/c.png';
    expect(usesInsetAgentArtwork('https://$preset'), isTrue);
    expect(usesInsetAgentArtwork('HTTPS://$preset'), isTrue);
    expect(usesInsetAgentArtwork(r'https:\\' + preset), isTrue);
    expect(usesInsetAgentArtwork(r'https:/\' + preset), isTrue);
    expect(usesInsetAgentArtwork(r'https:\/' + preset), isTrue);
    expect(usesInsetAgentArtwork('http://$preset'), isFalse);
    expect(usesInsetAgentArtwork(' https://$preset'), isFalse);
    expect(
      usesInsetAgentArtwork('data:image/png;base64,${'A' * 1000}'),
      isFalse,
    );
    expect(usesInsetAgentArtwork(''), isFalse);
    expect(usesInsetAgentArtwork(null), isFalse);
    expect(
      usesInsetAgentArtwork(buildAnimatedAvatarUrl(posterUrl, animationUrl)),
      isTrue,
    );
  });
}
