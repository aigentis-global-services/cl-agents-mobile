import 'package:flutter/material.dart';

import '../../shared/l10n/l10n.dart';

import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../../organization_app_entry.dart';
import '../../shared/community/community_provider.dart';
import '../../shared/hosted/organization_directory.dart';
import '../../shared/hosted/organization_selection.dart';
import '../../shared/theme/colmenis_icons.dart';
import '../../shared/widgets/app_list.dart';
import '../../shared/widgets/app_list_card.dart';
import '../../shared/widgets/modal_presentation.dart';
import 'channels_provider.dart' show channelsProvider;
import '../../shared/l10n/active_l10n.dart';

/// Whether the member belongs to more than one organization, so choosing
/// between them is meaningful.
bool hasOrganizationChoice(OrganizationDirectory? directory) =>
    directory != null && directory.organizations.length > 1;

/// Makes the community that represents [organization] the active one, without
/// signing out: the account session is shared by every organization.
///
/// A community already saved on this device is switched to; otherwise one the
/// account belongs to is entered through the organization's admission flow.
/// Returns false when the organization has no community for this account.
Future<bool> switchOrganization(
  BuildContext context,
  WidgetRef ref,
  OrganizationSummary organization,
) async {
  final directory = await ref.read(organizationDirectoryProvider.future);
  final stored = await ref.read(communityListProvider.future);
  final plan = planOrganizationSwitch(
    directory: directory,
    organization: organization,
    saved: [for (final c in stored) (id: c.id, relayUrl: c.relayUrl)],
  );
  final id = plan.communityId;
  if (id != null) {
    await ref.read(communityListProvider.notifier).switchCommunity(id);
    ref.invalidate(channelsProvider);
    return true;
  }
  final join = plan.toJoin;
  if (join == null || !context.mounted) return false;
  await Navigator.of(context, rootNavigator: true).push(
    MaterialPageRoute<void>(
      builder: (_) => OrganizationAppEntry(targetRelay: join.relayUrl),
    ),
  );
  return true;
}

/// Lists the member's organizations and switches to the one chosen.
Future<void> showOrganizationSwitcher(
  BuildContext context,
  WidgetRef ref,
) async {
  final directory = await ref.read(organizationDirectoryProvider.future);
  if (!context.mounted) return;
  final active = ref.read(activeOrganizationProvider);
  final messenger = ScaffoldMessenger.maybeOf(context);
  final chosen = await showColmenisModalBottomSheet<OrganizationSummary>(
    context: context,
    title: context.l10n.channelsSwitchOrganizationTitle,
    builder: (sheet) => SafeArea(
      child: SingleChildScrollView(
        child: OrganizationChoices(
          organizations: directory.organizations,
          activeId: active?.id,
          onSelect: (organization) => Navigator.of(sheet).pop(organization),
        ),
      ),
    ),
  );
  if (chosen == null || chosen.id == active?.id || !context.mounted) return;
  final switched = await switchOrganization(context, ref, chosen);
  if (!switched) {
    messenger?.showSnackBar(
      SnackBar(
        content: Text(
          activeL10n.channelsNoCommunityInOrganization(chosen.name),
        ),
      ),
    );
  }
}

/// The member's organizations as rows. Only an active organization can be
/// chosen: a suspended one admits nobody until its operator lifts it.
class OrganizationChoices extends StatelessWidget {
  const OrganizationChoices({
    super.key,
    required this.organizations,
    required this.activeId,
    required this.onSelect,
  });

  final List<OrganizationSummary> organizations;
  final String? activeId;
  final ValueChanged<OrganizationSummary> onSelect;

  @override
  Widget build(BuildContext context) => AppListCard(
    key: const Key('organization-switcher-sheet'),
    children: [
      for (final organization in organizations)
        AppListRow(
          key: Key('organization-row-${organization.id}'),
          icon: ColmenisIcons.users,
          title: organization.name,
          subtitle: organization.active
              ? organization.slug
              : '${organization.slug} · ${organization.status}',
          trailing: organization.id == activeId
              ? const Icon(ColmenisIcons.check, size: 18)
              : null,
          onTap: organization.active ? () => onSelect(organization) : null,
        ),
    ],
  );
}
