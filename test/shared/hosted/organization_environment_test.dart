import 'package:colmenis/shared/hosted/organization_environment.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const domains = ['relay.example.org', 'relay.example.net'];
  bool matches(String url) =>
      OrganizationEnvironment.matches(Uri.parse(url), domains);

  test('an internal build trusts every community host under its domains', () {
    for (final url in [
      'wss://acme-general.relay.example.org',
      'wss://globex-ops.relay.example.net',
      'wss://relay.example.org',
      'https://ACME-General.relay.example.org/',
    ]) {
      expect(matches(url), isTrue, reason: url);
    }
  });

  test('other hosts, ports and lookalike suffixes are never trusted', () {
    for (final url in [
      'wss://acme-general.relay.example.org.attacker.test',
      'wss://notrelay.example.org',
      'wss://acme-general.relay.example.org:8443',
      'ws://acme-general.relay.example.org',
      'wss://user@acme-general.relay.example.org',
      'wss://acme-general.relay.example.org/path',
      'wss://acme-general.example.org',
    ]) {
      expect(matches(url), isFalse, reason: url);
    }
  });
}
