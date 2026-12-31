import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../../shared/community/community_provider.dart';
import '../../shared/hosted/builderlab_account.dart';
import '../../shared/hosted/hosted_relay_auth.dart';
import '../../shared/hosted/organization_selection.dart';
import '../../shared/hosted/shared_channels.dart';
import '../../shared/l10n/l10n.dart';
import '../../shared/theme/colmenis_icons.dart';
import '../../shared/theme/theme.dart';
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

/// Warning shown when an agent is added to a linked channel (D134): the
/// agent's workspace and memory are shared across all its channels.
class LinkedAgentWarning extends StatelessWidget {
  const LinkedAgentWarning({super.key});

  @override
  Widget build(BuildContext context) => Row(
    key: const ValueKey('linked-agent-warning'),
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Icon(
        ColmenisIcons.triangleAlert,
        size: 16,
        color: context.appColors.warning,
      ),
      const SizedBox(width: Grid.xxs),
      Expanded(
        child: Text(
          context.l10n.channelsLinkedAgentWarning,
          style: context.textTheme.bodySmall,
        ),
      ),
    ],
  );
}

/// An author's name followed by the external organization badge, if any.
class AuthorName extends StatelessWidget {
  const AuthorName({super.key, required this.name, this.badge});

  final String name;
  final String? badge;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Flexible(
        child: Text(
          name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: messageUsernameTextStyle,
        ),
      ),
      if (badge case final badge?) ...[
        const SizedBox(width: Grid.half),
        Flexible(
          child: Text(
            badge,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: messageMetadataTextStyle.copyWith(
              color: context.colors.onSurfaceVariant,
            ),
          ),
        ),
      ],
    ],
  );
}
