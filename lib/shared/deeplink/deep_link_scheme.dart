/// URL scheme of the app's deep links (`colmenis://channel/<id>`, ...).
const deepLinkScheme = 'colmenis';

/// Scheme of deep links written before the product was renamed.
///
/// Wire format, kept for compatibility with stored events: messages, QR codes
/// and web handoff pages already carry links with this scheme. The app still
/// opens them but never writes new ones.
const legacyDeepLinkScheme = 'buzz';

/// Matches the scheme part of a deep link at the start of a string.
const deepLinkSchemePattern = '(?:colmenis|buzz)://';

/// Whether [scheme] (already lowercase, as [Uri] normalizes it) is one of the
/// app's deep-link schemes.
bool isDeepLinkScheme(String? scheme) =>
    scheme == deepLinkScheme || scheme == legacyDeepLinkScheme;

/// Whether [text] starts with a deep link, ignoring case.
bool startsWithDeepLink(String text) {
  final lower = text.toLowerCase();
  return lower.startsWith('$deepLinkScheme://') ||
      lower.startsWith('$legacyDeepLinkScheme://');
}
