import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../../organization_app_entry.dart';
import '../../shared/community/community.dart';
import '../../shared/community/community_provider.dart';
import '../../shared/deeplink/deep_link.dart';
import '../../shared/deeplink/pending_deep_link_provider.dart';
import '../../shared/hosted/hosted_community_connection.dart';
import '../../shared/hosted/shared_channels.dart';
import '../../shared/l10n/l10n.dart';
import '../../shared/theme/colmenis_icons.dart';
import '../../shared/theme/theme.dart';
import '../../shared/widgets/app_list.dart';
import '../../shared/widgets/app_list_card.dart';

/// The page that admits this device to a host community it has not saved.
final sharedChannelCommunityEntryProvider =
    Provider<Widget Function(String relayUrl)>(
      (ref) =>
          (relayUrl) => OrganizationAppEntry(targetRelay: relayUrl),
    );

/// Opens [shared] on its host community, entering that community first when
/// this device has not saved it. The channel itself is opened by the deep-link
/// dispatcher once the community is active.
Future<void> openSharedChannel(
  ProviderContainer container,
  NavigatorState navigator,
  SharedChannel shared,
) async {
  Future<Community?> saved() async {
    final communities = await container.read(communityListProvider.future);
    final host = relayIdentity(shared.relayUrl);
    return communities
        .where((item) => relayIdentity(item.relayUrl) == host)
        .firstOrNull;
  }

  var community = await saved();
  if (community == null) {
    final entry = container.read(sharedChannelCommunityEntryProvider);
    if (!navigator.mounted) return;
    await navigator.push(
      MaterialPageRoute<void>(builder: (_) => entry(shared.relayUrl)),
    );
    // Null when the person backed out or the host refused them.
    community = await saved();
  }
  if (community == null) return;
  container
      .read(pendingDeepLinkProvider.notifier)
      .openLink(
        ChannelDeepLink(channelId: shared.channelId, communityId: community.id),
      );
}

/// "Shared channels", listed next to the person's communities. Renders nothing
/// while there are none or the Builderlab does not serve channel links.
class SharedChannelsSection extends ConsumerWidget {
  const SharedChannelsSection({super.key, required this.onSelect});

  final ValueChanged<SharedChannel> onSelect;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final channels = ref.watch(sharedChannelsProvider).value ?? const [];
    if (channels.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: Grid.md),
      child: AppListCard(
        key: const Key('shared-channels-section'),
        horizontalPadding: 0,
        label: context.l10n.channelsSharedSection,
        children: [
          for (final shared in channels)
            AppListRow(
              key: Key('shared-channel-${shared.linkId}'),
              icon: ColmenisIcons.hash,
              title: shared.channelName ?? context.l10n.channelsSharedUnnamed,
              subtitle:
                  '${shared.hostOrganizationName} · '
                  '${shared.hostCommunityName}',
              trailing: const Icon(ColmenisIcons.chevronRight, size: 18),
              onTap: () => onSelect(shared),
            ),
        ],
      ),
    );
  }
}
