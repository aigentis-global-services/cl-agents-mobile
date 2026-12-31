import 'dart:convert';

import 'package:colmenis/features/channels/channel.dart';
import 'package:colmenis/features/channels/channels_provider.dart';
import 'package:colmenis/features/channels/linked_channel_badge.dart';
import 'package:colmenis/shared/community/community.dart';
import 'package:colmenis/shared/community/community_provider.dart';
import 'package:colmenis/shared/hosted/builderlab_account.dart';
import 'package:colmenis/shared/hosted/hosted_relay_auth.dart';
import 'package:colmenis/shared/hosted/organization_directory.dart';
import 'package:colmenis/shared/hosted/organization_selection.dart';
import 'package:colmenis/shared/hosted/shared_channels.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:hooks_riverpod/misc.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

const _host = 'acme-sales.relay.example.org';

bool _trusted(Uri relay) => relay.host.endsWith('.relay.example.org');

Map<String, Object?> _row({
  String link = 'link-1',
  String host = _host,
  String? name = 'key-accounts',
}) => {
  'link_id': link,
  'host_community_id': 'community-sales',
  'host_community_name': 'Sales',
  'community_host': host,
  'relay_url': 'wss://$host',
  'host_organization_name': 'Acme',
  'channel_id': 'channel-1',
  'channel_name': name,
  'partner_community_id': 'community-support',
};

Channel _channel({required bool linked}) => Channel(
  id: 'channel-1',
  name: 'key-accounts',
  channelType: 'stream',
  visibility: 'private',
  description: '',
  createdBy: 'creator',
  createdAt: DateTime(2026),
  memberCount: 2,
  isLinked: linked,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final expiry = DateTime.now()
      .toUtc()
      .add(const Duration(days: 1))
      .toIso8601String();
  final requests = <(String, Object?)>[];

  setUp(requests.clear);

  /// A signed-in account whose Builderlab answers [route]; a null reply is the
  /// 404 of a route that is not served.
  Future<BuilderlabAccountClient> signedIn(
    Map<String, Object?>? Function(String path) route,
  ) async {
    FlutterSecureStorage.setMockInitialValues({});
    final client = BuilderlabAccountClient(
      accountOrigin: Uri.parse('https://id.example.org'),
      httpClient: MockClient((request) async {
        final path = request.url.path.replaceFirst('/api/goose', '');
        final Map<String, Object?>? body;
        if (path == '/v1/auth/login/exchange') {
          body = {'session_credential': 'secret', 'expires_at': expiry};
        } else if (path == '/v1/auth/me') {
          body = {'subject': 'member', 'expires_at': expiry};
        } else {
          requests.add((path, jsonDecode(request.body)));
          body = route(path);
        }
        return http.Response(
          jsonEncode(body ?? {'error': 'not_found'}),
          body == null ? 404 : 200,
          headers: {'content-type': 'application/json'},
        );
      }),
    );
    await client.exchange(code: 'one-use', verifier: 'a' * 43);
    addTearDown(client.dispose);
    return client;
  }

  group('loadSharedChannels', () {
    test('reads the channels and skips untrusted hosts', () async {
      final account = await signedIn(
        (_) => {
          'channels': [_row(), _row(link: 'link-2', host: 'other.example.net')],
        },
      );
      final channels = await loadSharedChannels(account, trusted: _trusted);

      expect(requests.single.$1, '/v1/colmenis/channel-links/mine');
      final channel = channels.single;
      expect(channel.relayUrl, 'wss://$_host');
      expect(channel.channelName, 'key-accounts');
      expect(channel.hostOrganizationName, 'Acme');
      expect(channel.hostCommunityId, 'community-sales');
    });

    test('accepts a channel without a name', () async {
      final account = await signedIn(
        (_) => {
          'channels': [_row(name: null)],
        },
      );
      final channels = await loadSharedChannels(account, trusted: _trusted);
      expect(channels.single.channelName, isNull);
    });
  });

  test('participants map lowercase keys to their organization', () async {
    final account = await signedIn(
      (_) => {
        'participants': [
          {
            'pubkey': 'ABC',
            'organization_name': 'Globex',
            'community_name': 'Support',
            'link_id': 'link-1',
          },
        ],
      },
    );
    final participants = await loadLinkedParticipants(
      account,
      communityId: 'community-sales',
      channelId: 'channel-1',
    );
    expect(participants, {'abc': 'Globex'});
    expect(requests.single.$2, {
      'community_id': 'community-sales',
      'channel_id': 'channel-1',
    });
  });

  ProviderContainer container(
    BuilderlabAccountClient account, {
    bool linked = true,
    String? directoryCommunityId = 'community-sales',
  }) {
    final result = ProviderContainer(
      overrides: [
        organizationAccountProvider.overrideWithValue(account),
        sharedChannelTrustProvider.overrideWithValue(_trusted),
        channelByIdProvider(
          'channel-1',
        ).overrideWith((ref) => _channel(linked: linked)),
        activeCommunityProvider.overrideWith(
          (ref) async => Community(
            id: 'local',
            name: 'Sales',
            relayUrl: 'wss://$_host',
            addedAt: DateTime(2026),
          ),
        ),
        organizationDirectoryProvider.overrideWith(
          (ref) async => OrganizationDirectory(
            communities: [
              if (directoryCommunityId != null)
                OrganizationCommunityEntry(
                  relayUrl: 'wss://$_host',
                  name: 'Sales',
                  id: directoryCommunityId,
                ),
            ],
          ),
        ),
      ],
    );
    addTearDown(result.dispose);
    return result;
  }

  Future<T> read<T>(
    ProviderContainer container,
    ProviderListenable<AsyncValue<T>> provider,
    Refreshable<Future<T>> future,
  ) {
    container.listen(provider, (_, _) {});
    return container.read(future);
  }

  test('a Builderlab without channel links shows no shared channels', () async {
    final account = await signedIn((_) => null);
    final channels = await read(
      container(account),
      sharedChannelsProvider,
      sharedChannelsProvider.future,
    );
    expect(channels, isEmpty);
  });

  Future<Map<String, String>> externals(ProviderContainer container) => read(
    container,
    externalOrganizationsProvider('channel-1'),
    externalOrganizationsProvider('channel-1').future,
  );

  Map<String, Object?> participants() => {
    'participants': [
      {'pubkey': 'abc', 'organization_name': 'Globex'},
    ],
  };

  test('a linked channel reads its external participants', () async {
    final account = await signedIn((_) => participants());
    expect(await externals(container(account)), {'abc': 'Globex'});
    expect(requests.single.$1, '/v1/colmenis/channel-links/participants');
  });

  test('a channel without the linked mark asks nothing', () async {
    final account = await signedIn((_) => participants());
    expect(await externals(container(account, linked: false)), isEmpty);
    expect(requests, isEmpty);
  });

  test(
    'a host community missing from the joined list uses the shared list',
    () async {
      final account = await signedIn(
        (path) => path.endsWith('/mine')
            ? {
                'channels': [_row()],
              }
            : participants(),
      );
      expect(await externals(container(account, directoryCommunityId: null)), {
        'abc': 'Globex',
      });
      expect(requests.last.$2, {
        'community_id': 'community-sales',
        'channel_id': 'channel-1',
      });
    },
  );
}
