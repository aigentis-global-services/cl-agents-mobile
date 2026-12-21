part of 'deep_link.dart';

/// A link that accepts an invitation to an organization: a page on the
/// organization's Builderlab or its single sign-on host, opened in the
/// browser. Accepting needs no token from the app, and the app never reads or
/// forwards one: the invitation is bound to the invited account by the
/// Builderlab, so the member only has to sign in afterwards.
///
/// Two shapes are accepted, both only in an internal build:
/// - the HTTPS page itself, as pasted from the invitation email;
/// - `colmenis://organization-invitation?url=<percent-encoded HTTPS page>`.
class OrganizationInvitationDeepLink extends ColmenisDeepLink {
  /// Creates a link to the invitation [page].
  const OrganizationInvitationDeepLink(this.page);

  /// The HTTPS page to open. It may carry an action token in its query, so it
  /// is never logged.
  final Uri page;

  @override
  bool operator ==(Object other) =>
      other is OrganizationInvitationDeepLink && other.page == page;

  @override
  int get hashCode => page.hashCode;

  @override
  String toString() => 'OrganizationInvitationDeepLink(${page.host})';
}

/// Hosts an invitation page may be on for a build whose Builderlab is
/// [builderlabOrigin]: that Builderlab, and the single sign-on host beside it
/// (`builderlab.<domain>` pairs with `sso.<domain>`).
Set<String> organizationInvitationHosts(Uri builderlabOrigin) {
  final host = builderlabOrigin.host.toLowerCase();
  const prefix = 'builderlab.';
  return {
    host,
    if (host.startsWith(prefix) && host.length > prefix.length)
      'sso.${host.substring(prefix.length)}',
  };
}

/// Parses an invitation link; anything else, or any link in a build without an
/// organization, is not one. [origin] defaults to the build's Builderlab.
OrganizationInvitationDeepLink? parseOrganizationInvitationDeepLink(
  Uri uri, {
  Uri? origin,
}) {
  final builderlab = origin ?? OrganizationEnvironment.origin;
  if (builderlab == null) return null;
  final Uri? page;
  if (isDeepLinkScheme(uri.scheme)) {
    if (uri.host != 'organization-invitation' ||
        uri.path.isNotEmpty ||
        uri.hasFragment ||
        uri.userInfo.isNotEmpty ||
        uri.hasPort) {
      return null;
    }
    final params = uri.queryParametersAll;
    final pages = params['url'];
    if (params.length != 1 || pages == null || pages.length != 1) return null;
    page = Uri.tryParse(pages.single);
  } else {
    page = uri;
  }
  if (page == null ||
      page.scheme != 'https' ||
      page.host.isEmpty ||
      page.userInfo.isNotEmpty ||
      page.hasFragment ||
      (page.hasPort && page.port != 443) ||
      !organizationInvitationHosts(builderlab).contains(page.host)) {
    return null;
  }
  // Community invite links on these hosts keep their own handler.
  if (parseInviteDeepLink(page) != null) return null;
  return OrganizationInvitationDeepLink(page);
}

/// Converts a pasted invitation link, with or without its `https://`.
OrganizationInvitationDeepLink? parseOrganizationInvitationInput(
  String input, {
  Uri? origin,
}) {
  final raw = input.trim();
  if (raw.isEmpty || raw.length > 4096 || RegExp(r'\s').hasMatch(raw)) {
    return null;
  }
  final uri = Uri.tryParse(raw.contains('://') ? raw : 'https://$raw');
  return uri == null
      ? null
      : parseOrganizationInvitationDeepLink(uri, origin: origin);
}
