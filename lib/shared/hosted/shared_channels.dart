import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'builderlab_account.dart';
import 'hosted_relay_auth.dart';
import 'organization_environment.dart';

/// A channel of another community that this person reaches as a guest of its
/// host community (linked channels, `v1/colmenis/channel-links/mine`).
class SharedChannel {
  const SharedChannel({
    required this.linkId,
    required this.hostCommunityId,
    required this.hostCommunityName,
    required this.relayUrl,
    required this.hostOrganizationName,
    required this.channelId,
    this.channelName,
  });

  final String linkId;
  final String hostCommunityId;
  final String hostCommunityName;

  /// Canonical `wss://<host>` address of the host community.
  final String relayUrl;
  final String hostOrganizationName;
  final String channelId;

  /// As the relay last reported it; may be unknown.
  final String? channelName;
}

/// The relays a shared channel may live on.
final sharedChannelTrustProvider = Provider<bool Function(Uri relay)>(
  (ref) => OrganizationEnvironment.protects,
);

/// The channels shared with the signed-in person. Rows on relays this build
/// does not trust are skipped.
Future<List<SharedChannel>> loadSharedChannels(
  BuilderlabAccountClient account, {
  required bool Function(Uri relay) trusted,
}) async {
  final response = await account.post('/v1/colmenis/channel-links/mine', {});
  final rows = response['channels'];
  if (response['error'] != null || rows is! List) {
    throw AccountFailure.invalidResponse;
  }
  final channels = <SharedChannel>[];
  for (final row in rows) {
    if (row is! Map<String, dynamic>) throw AccountFailure.invalidResponse;
    final host = row['community_host'];
    final name = row['channel_name'];
    final fields = [
      row['link_id'],
      row['host_community_id'],
      row['host_community_name'],
      row['host_organization_name'],
      row['channel_id'],
      host,
    ];
    if (fields.any((field) => field is! String || field.isEmpty) ||
        (name != null && name is! String)) {
      throw AccountFailure.invalidResponse;
    }
    final relay = Uri.tryParse('wss://$host');
    if (relay == null || relay.host != host || !trusted(relay)) continue;
    channels.add(
      SharedChannel(
        linkId: row['link_id'] as String,
        hostCommunityId: row['host_community_id'] as String,
        hostCommunityName: row['host_community_name'] as String,
        relayUrl: relay.toString(),
        hostOrganizationName: row['host_organization_name'] as String,
        channelId: (row['channel_id'] as String).toLowerCase(),
        channelName: name as String?,
      ),
    );
  }
  return List.unmodifiable(channels);
}

/// The organization of each key that holds a link grant of the channel, by
/// lowercase public key (`v1/colmenis/channel-links/participants`).
Future<Map<String, String>> loadLinkedParticipants(
  BuilderlabAccountClient account, {
  required String communityId,
  required String channelId,
}) async {
  final response = await account.post(
    '/v1/colmenis/channel-links/participants',
    {'community_id': communityId, 'channel_id': channelId},
  );
  final rows = response['participants'];
  if (response['error'] != null || rows is! List) {
    throw AccountFailure.invalidResponse;
  }
  final organizations = <String, String>{};
  for (final row in rows) {
    if (row is! Map<String, dynamic>) throw AccountFailure.invalidResponse;
    final pubkey = row['pubkey'];
    final organization = row['organization_name'];
    if (pubkey is! String || organization is! String) {
      throw AccountFailure.invalidResponse;
    }
    organizations[pubkey.toLowerCase()] = organization;
  }
  return Map.unmodifiable(organizations);
}

/// The shared channels of the signed-in account. Empty without a session, in
/// a build without an organization, and when the Builderlab does not serve
/// channel links (404) or cannot answer: the section then stays hidden.
final sharedChannelsProvider = FutureProvider.autoDispose<List<SharedChannel>>((
  ref,
) async {
  final account = ref.watch(organizationAccountProvider);
  if (account == null) return const [];
  final trusted = ref.watch(sharedChannelTrustProvider);
  void changed() => ref.invalidateSelf(asReload: true);
  account.subjectChanges.addListener(changed);
  ref.onDispose(() => account.subjectChanges.removeListener(changed));
  try {
    final session = account.account ?? await account.restore();
    if (!ref.mounted || session == null) return const [];
    final channels = await loadSharedChannels(account, trusted: trusted);
    if (!ref.mounted || account.account?.subject != session.subject) {
      return const [];
    }
    return channels;
  } on AccountFailure {
    return const [];
  }
});
