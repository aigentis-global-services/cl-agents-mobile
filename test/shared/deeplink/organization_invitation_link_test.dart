import 'package:colmenis/shared/deeplink/deep_link.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final origin = Uri.parse('https://builderlab.dev.colmenis.ai');
  const keycloakPage =
      'https://sso.dev.colmenis.ai/realms/colmenis/login-actions/action-token'
      '?key=token&client_id=builderlab';

  OrganizationInvitationDeepLink? parse(String raw) =>
      parseOrganizationInvitationDeepLink(Uri.parse(raw), origin: origin);

  test('the Builderlab and its single sign-on host are the only hosts', () {
    expect(organizationInvitationHosts(origin), {
      'builderlab.dev.colmenis.ai',
      'sso.dev.colmenis.ai',
    });
    expect(
      organizationInvitationHosts(Uri.parse('https://builderlab.colmenis.ai')),
      {'builderlab.colmenis.ai', 'sso.colmenis.ai'},
    );
    expect(
      organizationInvitationHosts(Uri.parse('https://identity.example.org')),
      {'identity.example.org'},
    );
  });

  test('an HTTPS page on a trusted host is an invitation', () {
    final link = parse(keycloakPage)!;
    expect(link.page, Uri.parse(keycloakPage));
    expect(
      parse('https://builderlab.dev.colmenis.ai/accept?x=1')?.page.host,
      'builderlab.dev.colmenis.ai',
    );
  });

  test('the custom scheme carries the page in one url parameter', () {
    final wrapped = Uri(
      scheme: 'colmenis',
      host: 'organization-invitation',
      queryParameters: {'url': keycloakPage},
    );
    expect(
      parseOrganizationInvitationDeepLink(wrapped, origin: origin)?.page,
      Uri.parse(keycloakPage),
    );
    for (final raw in [
      'colmenis://organization-invitation',
      'colmenis://organization-invitation?url=a&url=b',
      'colmenis://organization-invitation?url=${Uri.encodeComponent(keycloakPage)}&x=1',
      'colmenis://organization-invitation/path?url=${Uri.encodeComponent(keycloakPage)}',
      'colmenis://organization-invitation?url=${Uri.encodeComponent('http://sso.dev.colmenis.ai/x')}',
      'colmenis://organization-invitation?url=${Uri.encodeComponent('https://evil.example.org/x')}',
    ]) {
      expect(parse(raw), isNull, reason: raw);
    }
  });

  test('other hosts, schemes, credentials and ports are refused', () {
    for (final raw in [
      'https://evil.example.org/login-actions/action-token?key=t',
      'https://sso.dev.colmenis.ai.evil.example.org/x',
      'https://notsso.dev.colmenis.ai/x',
      'https://sso.colmenis.ai/x',
      'http://sso.dev.colmenis.ai/x',
      'https://user@sso.dev.colmenis.ai/x',
      'https://sso.dev.colmenis.ai:8443/x',
      'https://sso.dev.colmenis.ai/x#fragment',
    ]) {
      expect(parse(raw), isNull, reason: raw);
    }
  });

  test('a community invite link keeps its own handler', () {
    expect(parse('https://builderlab.dev.colmenis.ai/invite/abc'), isNull);
  });

  test('a build without an organization claims no invitation', () {
    expect(
      parseOrganizationInvitationDeepLink(Uri.parse(keycloakPage)),
      isNull,
    );
    expect(parseColmenisDeepLink(Uri.parse(keycloakPage)), isNull);
  });

  test('pasted input may omit https and is trimmed', () {
    OrganizationInvitationDeepLink? input(String raw) =>
        parseOrganizationInvitationInput(raw, origin: origin);
    expect(input('  $keycloakPage  ')?.page, Uri.parse(keycloakPage));
    expect(
      input('sso.dev.colmenis.ai/realms/colmenis/accept')?.page.host,
      'sso.dev.colmenis.ai',
    );
    expect(input(''), isNull);
    expect(input('two words'), isNull);
    expect(input('${'a' * 5000}.example.org'), isNull);
    expect(input('https://evil.example.org'), isNull);
  });

  test('the link never prints its token', () {
    expect(parse(keycloakPage).toString(), isNot(contains('token')));
  });
}
