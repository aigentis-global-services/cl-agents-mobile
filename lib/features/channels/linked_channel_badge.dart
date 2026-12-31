import 'package:flutter/widgets.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../../shared/community/community_provider.dart';
import '../../shared/hosted/builderlab_account.dart';
import '../../shared/hosted/hosted_relay_auth.dart';
import '../../shared/hosted/organization_selection.dart';
import '../../shared/hosted/shared_channels.dart';
import '../../shared/l10n/l10n.dart';
import 'channels_provider.dart';

/// Organization of each external participant of a linked channel, by
/// lowercase public key. Empty for a channel without the relay's `linked`
/// mark, which asks the Builderlab nothing.
final externalOrganizationsProvider = FutureProvider.autoDispose
    .family<Map<String, String>, String>((ref, channelId) async {
      final account = ref.watch(organizationAccountProvider);
      if (account == null) return const {};
      final linked = ref.watch(
        channelByIdProvider(
          channelId,
        ).select((channel) => channel?.isLinked ?? false),
      );
      if (!linked) return const {};
      void changed() => ref.invalidateSelf(asReload: true);
      account.subjectChanges.addListener(changed);
      ref.onDispose(() => account.subjectChanges.removeListener(changed));
      try {
        final community = await ref.watch(activeCommunityProvider.future);
        if (!ref.mounted || community == null) return const {};
        final session = account.account ?? await account.restore();
        if (!ref.mounted || session == null) return const {};
        final directory = await ref.watch(organizationDirectoryProvider.future);
        if (!ref.mounted) return const {};
        var communityId = directory.communityIdOfRelay(community.relayUrl);
        if (communityId == null) {
          final shared = await ref.watch(sharedChannelsProvider.future);
          if (!ref.mounted) return const {};
          final host = Uri.parse(community.relayUrl).host;
          communityId = shared
              .where((item) => Uri.parse(item.relayUrl).host == host)
              .firstOrNull
              ?.hostCommunityId;
        }
        if (communityId == null) return const {};
        return await loadLinkedParticipants(
          account,
          communityId: communityId,
          channelId: channelId,
        );
      } on AccountFailure {
        return const {};
      }
    });

/// The "External · organization" label for [pubkey] in [channelId], or null.
String? watchExternalBadge(
  BuildContext context,
  WidgetRef ref,
  String channelId,
  String pubkey,
) {
  final organization = ref.watch(
    externalOrganizationsProvider(
      channelId,
    ).select((value) => value.value?[pubkey.toLowerCase()]),
  );
  return organization == null
      ? null
      : context.l10n.channelsExternalBadge(organization);
}
