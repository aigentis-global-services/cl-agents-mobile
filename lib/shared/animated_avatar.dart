/// Artwork scale inside an animated agent's unchanged avatar frame.
const animatedAvatarArtworkScale = 0.85;

// Animated avatar URL scheme shared with the desktop client.
//
// The static poster is the normal selected frame. The animated PNG URL lives
// in the fragment so clients that do not understand the scheme render only
// the poster:
//
//   posterUrl#buzz-anim=encodedAnimationUrl
// Wire format, kept for compatibility with stored events.
const _animatedAvatarSeparator = '#buzz-anim=';

/// The host that serves the bundled avatar packs.
const avatarAssetsHost = 'assets.colmenis.ai';

/// Where the same files were loaded from before, under the same paths. Saved
/// profiles still carry these URLs, so they are mapped when read.
const _legacyAvatarAssetsPrefix =
    'https://dwwgwmfqqjotj.cloudfront.net/avatars/';

/// Points a pack URL saved with the previous host at [avatarAssetsHost],
/// keeping its path, query and fragment. Every other value is unchanged.
String canonicalAvatarUrl(String url) =>
    url.startsWith(_legacyAvatarAssetsPrefix)
    ? 'https://$avatarAssetsHost/avatars/'
          '${url.substring(_legacyAvatarAssetsPrefix.length)}'
    : url;

/// The static poster and animated image URLs encoded in an avatar URL.
class AnimatedAvatarDescriptor {
  const AnimatedAvatarDescriptor({
    required this.posterUrl,
    required this.animationUrl,
  });

  final String posterUrl;
  final String animationUrl;
}

/// Builds the desktop-compatible animated-avatar URL from a static poster and
/// an animated image.
String buildAnimatedAvatarUrl(String posterUrl, String animationUrl) =>
    '$posterUrl$_animatedAvatarSeparator${Uri.encodeComponent(animationUrl)}';

/// Parses the Colmenis animated-avatar fragment scheme from [url].
///
/// Returns `null` when the poster or animation URL is missing, malformed, or
/// does not use HTTP(S).
AnimatedAvatarDescriptor? parseAnimatedAvatarUrl(String? url) {
  if (url == null || !_startsWithHttp(url)) return null;

  final separatorIndex = url.indexOf(_animatedAvatarSeparator);
  if (separatorIndex <= 0) return null;

  final posterUrl = url.substring(0, separatorIndex);
  final encodedAnimationUrl = url.substring(
    separatorIndex + _animatedAvatarSeparator.length,
  );
  if (encodedAnimationUrl.isEmpty) return null;

  final String animationUrl;
  try {
    animationUrl = Uri.decodeComponent(encodedAnimationUrl);
  } on ArgumentError {
    return null;
  } on FormatException {
    return null;
  }

  if (!_isHttpUrl(posterUrl) || !_isHttpUrl(animationUrl)) return null;
  return AnimatedAvatarDescriptor(
    posterUrl: posterUrl,
    animationUrl: animationUrl,
  );
}

/// Whether [url] has an HTTP(S) scheme, checked without reading the rest of
/// it. Avatars are checked on every build, and a `data:` profile picture of
/// 100 KB costs about a millisecond to scan and parse. The authority is left to
/// `Uri`, which also accepts backslashes there.
bool _startsWithHttp(String url) {
  final head = url.substring(0, url.length < 6 ? url.length : 6).toLowerCase();
  return head.startsWith('http:') || head.startsWith('https:');
}

bool _isHttpUrl(String value) {
  final uri = Uri.tryParse(value);
  return uri != null &&
      (uri.scheme == 'http' || uri.scheme == 'https') &&
      uri.host.isNotEmpty;
}

/// Character presets can be saved as plain poster URLs without colmenis-anim.
/// Keep photographs and ordinary emoji avatars at their existing size.
bool usesInsetAgentArtwork(String? url) {
  if (url == null || !_startsWithHttp(url)) return false;
  if (parseAnimatedAvatarUrl(url) != null) return true;
  final uri = Uri.tryParse(canonicalAvatarUrl(url));
  return uri != null &&
      uri.scheme == 'https' &&
      uri.host == avatarAssetsHost &&
      RegExp(r'^/avatars/[^/]+/poster/[^/]+/[^/]+\.png$').hasMatch(uri.path);
}
