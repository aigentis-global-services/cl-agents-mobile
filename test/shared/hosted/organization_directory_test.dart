import 'dart:convert';

import 'package:colmenis/shared/hosted/builderlab_account.dart';
import 'package:colmenis/shared/hosted/organization_directory.dart';
import 'package:colmenis/shared/hosted/organization_selection.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

const _acme = OrganizationSummary(
  id: 'org-acme',
  slug: 'acme',
  name: 'Acme',
  status: 'active',
  role: 'owner',
  hostPrefix: 'acme',
);
const _globex = OrganizationSummary(
  id: 'org-globex',
  slug: 'globex',
  name: 'Globex',
  status: 'active',
  role: 'member',
  hostPrefix: 'globex',
);
const _suspended = OrganizationSummary(
  id: 'org-suspended',
  slug: 'initech',
  name: 'Initech',
  status: 'suspended',
  role: 'member',
  hostPrefix: 'initech',
);

OrganizationCommunityEntry _entry(String host, {String? organizationId}) =>
    OrganizationCommunityEntry(
      relayUrl: 'wss://$host',
      name: host.split('.').first,
      organizationId: organizationId,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final expiry = DateTime.now()
      .toUtc()
      .add(const Duration(days: 1))
      .toIso8601String();
  final verifier = List.filled(43, 'a').join();

  Future<BuilderlabAccountClient> signedIn(
    Map<String, Object?> Function(String path) route,
  ) async {
    FlutterSecureStorage.setMockInitialValues({});
    final client = BuilderlabAccountClient(
      accountOrigin: Uri.parse('https://id.example.org'),
      httpClient: MockClient((request) async {
        final path = request.url.path.replaceFirst('/api/goose', '');
        final Map<String, Object?> body;
        if (path == '/v1/auth/login/exchange') {
          body = {'session_credential': 'secret', 'expires_at': expiry};
        } else if (path == '/v1/auth/me') {
          body = {'subject': 'member', 'expires_at': expiry};
        } else {
          body = route(path);
        }
        return http.Response(
          jsonEncode(body),
          200,
          headers: {'content-type': 'application/json'},
        );
      }),
    );
    await client.exchange(code: 'one-use', verifier: verifier);
    addTearDown(client.dispose);
    return client;
  }

  Map<String, Object?> organization(
    String id,
    String slug, {
    String status = 'active',
    String? hostPrefix,
  }) => {
    'id': id,
    'slug': slug,
    'slug_kind': 'standard',
    'host_prefix': hostPrefix,
    'name': slug.toUpperCase(),
    'status': status,
    'plan': 'trial',
    'role': 'member',
    'member_count': 3,
    'community_count': 1,
    'limits': null,
    'steward_pubkey': null,
  };

  group('loadOrganizations', () {
    test('reads the organizations the account belongs to', () async {
      final account = await signedIn(
        (path) => {
          'organizations': [
            organization('a', 'acme', hostPrefix: 'acme'),
            organization('g', 'globex', status: 'suspended'),
          ],
          'correlation_id': 'c',
        },
      );
      final organizations = await loadOrganizations(account);
      expect(organizations.map((o) => o.id), ['a', 'g']);
      expect(organizations.first.hostPrefix, 'acme');
      expect(organizations.first.active, isTrue);
      expect(organizations.last.hostPrefix, isNull);
      expect(organizations.last.active, isFalse);
    });

    test('refuses a malformed row', () async {
      final account = await signedIn(
        (path) => {
          'organizations': [
            {'id': 'a', 'slug': 'acme'},
          ],
        },
      );
      await expectLater(
        loadOrganizations(account),
        throwsA(AccountFailure.invalidResponse),
      );
    });
  });

  group('loadOrganizationCommunities', () {
    bool trusts(Uri relay) => relay.host.endsWith('.relay.example.org');

    test('lists active communities on trusted hosts only', () async {
      final account = await signedIn(
        (path) => {
          'communities': [
            {
              'id': '1',
              'name': 'General',
              'normalized_host': 'acme-general.relay.example.org',
              'archived_at': null,
              'organization_id': 'org-acme',
            },
            {
              'id': '2',
              'name': 'Old',
              'normalized_host': 'acme-old.relay.example.org',
              'archived_at': '2026-12-01T00:00:00Z',
            },
            {
              'id': '3',
              'name': 'Elsewhere',
              'normalized_host': 'other.example.net',
              'archived_at': null,
            },
            {
              'id': '4',
              'name': 'Duplicate',
              'normalized_host': 'ACME-general.relay.example.org',
              'archived_at': null,
            },
          ],
        },
      );
      final communities = await loadOrganizationCommunities(
        account,
        protects: trusts,
      );
      expect(communities.map((c) => c.relayUrl), [
        'wss://acme-general.relay.example.org',
      ]);
      expect(communities.single.name, 'General');
      expect(communities.single.organizationId, 'org-acme');
    });

    test('refuses a row without a host', () async {
      final account = await signedIn(
        (path) => {
          'communities': [
            {'id': '1', 'name': 'General', 'archived_at': null},
          ],
        },
      );
      await expectLater(
        loadOrganizationCommunities(account, protects: trusts),
        throwsA(AccountFailure.invalidResponse),
      );
    });
  });

  group('ownership', () {
    test('a host prefix owns the hosts that start with it and a hyphen', () {
      expect(_acme.ownsHost('acme-general.relay.dev.colmenis.ai'), isTrue);
      expect(_acme.ownsHost('ACME-general.relay.dev.colmenis.ai'), isTrue);
      expect(_acme.ownsHost('acme.relay.dev.colmenis.ai'), isFalse);
      expect(_acme.ownsHost('acme-.relay.dev.colmenis.ai'), isFalse);
      expect(_acme.ownsHost('acmecorp-general.relay.dev.colmenis.ai'), isFalse);
      expect(_globex.ownsHost('acme-general.relay.dev.colmenis.ai'), isFalse);
      const noPrefix = OrganizationSummary(
        id: 'x',
        slug: 'x',
        name: 'X',
        status: 'active',
        role: 'member',
      );
      expect(noPrefix.ownsHost('x-general.relay.dev.colmenis.ai'), isFalse);
    });

    test('an organization_id from the Builderlab wins over the prefix', () {
      final directory = OrganizationDirectory(
        organizations: const [_acme, _globex],
        communities: [
          _entry('acme-moved.relay.example.org', organizationId: 'org-globex'),
        ],
      );
      expect(
        directory.organizationOfRelay('wss://acme-moved.relay.example.org'),
        _globex,
      );
    });

    test(
      'the selected organization hides the others and keeps the unowned',
      () {
        final directory = OrganizationDirectory(
          organizations: const [_acme, _globex],
          communities: [
            _entry('acme-general.relay.example.org'),
            _entry('globex-general.relay.example.org'),
            _entry('legacy.relay.example.org'),
          ],
        );
        expect(directory.communitiesOf(_acme).map((c) => c.host), [
          'acme-general.relay.example.org',
        ]);
        expect(
          directory.showsRelay(_acme, 'wss://acme-general.relay.example.org'),
          isTrue,
        );
        expect(
          directory.showsRelay(_acme, 'wss://globex-general.relay.example.org'),
          isFalse,
        );
        expect(
          directory.showsRelay(_acme, 'wss://legacy.relay.example.org'),
          isTrue,
        );
        expect(
          directory.showsRelay(null, 'wss://globex-general.relay.example.org'),
          isTrue,
        );
      },
    );
  });

  group('the active organization', () {
    final directory = OrganizationDirectory(
      organizations: const [_suspended, _acme, _globex],
      communities: [
        _entry('acme-general.relay.example.org'),
        _entry('globex-general.relay.example.org'),
      ],
    );

    test('follows the active community', () {
      expect(
        resolveActiveOrganization(
          directory,
          'wss://globex-general.relay.example.org',
        ),
        _globex,
      );
    });

    test('falls back to the first active organization', () {
      expect(resolveActiveOrganization(directory, null), _acme);
      expect(
        resolveActiveOrganization(directory, 'wss://legacy.relay.example.org'),
        _acme,
      );
      expect(
        resolveActiveOrganization(const OrganizationDirectory(), null),
        isNull,
      );
    });

    test('switching picks a saved community before one to join', () {
      final plan = planOrganizationSwitch(
        directory: directory,
        organization: _globex,
        saved: const [
          (id: 'saved-acme', relayUrl: 'wss://acme-general.relay.example.org'),
          (
            id: 'saved-globex',
            relayUrl: 'wss://globex-general.relay.example.org',
          ),
        ],
      );
      expect(plan.communityId, 'saved-globex');
      expect(plan.toJoin, isNull);
    });

    test('switching joins a listed community this device lacks', () {
      final plan = planOrganizationSwitch(
        directory: directory,
        organization: _globex,
        saved: const [
          (id: 'saved-acme', relayUrl: 'wss://acme-general.relay.example.org'),
        ],
      );
      expect(plan.communityId, isNull);
      expect(plan.toJoin?.relayUrl, 'wss://globex-general.relay.example.org');
    });

    test('switching to an organization without communities has no target', () {
      final plan = planOrganizationSwitch(
        directory: directory,
        organization: _suspended,
        saved: const [],
      );
      expect(plan.communityId, isNull);
      expect(plan.toJoin, isNull);
    });
  });
}
