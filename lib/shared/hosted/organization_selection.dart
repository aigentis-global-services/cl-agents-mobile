import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../community/community_provider.dart';
import 'builderlab_account.dart';
import 'hosted_relay_auth.dart';
import 'organization_directory.dart';

/// The signed-in account's organizations and communities, from the
/// organization's Builderlab. Empty without a session, in a build without an
/// organization, or while the Builderlab cannot answer: the selectors then
/// stay hidden and every saved community shows, as before organizations.
final organizationDirectoryProvider =
    FutureProvider.autoDispose<OrganizationDirectory>((ref) async {
      final account = ref.watch(organizationAccountProvider);
      if (account == null) return const OrganizationDirectory();
      void changed() => ref.invalidateSelf(asReload: true);
      account.subjectChanges.addListener(changed);
      ref.onDispose(() => account.subjectChanges.removeListener(changed));
      try {
        final session = account.account ?? await account.restore();
        if (!ref.mounted || session == null) {
          return const OrganizationDirectory();
        }
        final organizations = await _orEmpty(loadOrganizations(account));
        final communities = await _orEmpty(
          loadOrganizationCommunities(account),
        );
        if (!ref.mounted || account.account?.subject != session.subject) {
          return const OrganizationDirectory();
        }
        return OrganizationDirectory(
          organizations: organizations,
          communities: communities,
        );
      } on AccountFailure {
        return const OrganizationDirectory();
      }
    });

Future<List<T>> _orEmpty<T>(Future<List<T>> load) async {
  try {
    return await load;
  } on AccountFailure {
    // One unreadable list must not hide the other.
    return const [];
  }
}

/// The organization the member is working in: the one that owns the active
/// community, else the first active one. Null while none is known.
OrganizationSummary? resolveActiveOrganization(
  OrganizationDirectory directory,
  String? activeRelayUrl,
) {
  if (directory.organizations.isEmpty) return null;
  if (activeRelayUrl != null) {
    final owner = directory.organizationOfRelay(activeRelayUrl);
    if (owner != null) return owner;
  }
  return directory.organizations.where((o) => o.active).firstOrNull ??
      directory.organizations.first;
}

/// The selected organization. Derived from the active community, so switching
/// organization is switching community and never touches the sign-in.
final activeOrganizationProvider = Provider.autoDispose<OrganizationSummary?>((
  ref,
) {
  final directory = ref.watch(organizationDirectoryProvider).value;
  if (directory == null) return null;
  final active = ref.watch(activeCommunityProvider).value;
  return resolveActiveOrganization(directory, active?.relayUrl);
});

/// Where switching to an organization leads.
class OrganizationSwitch {
  const OrganizationSwitch._({this.communityId, this.toJoin});

  /// A community of the organization already on this device.
  const OrganizationSwitch.saved(String id) : this._(communityId: id);

  /// A community the account belongs to that this device has not entered yet.
  const OrganizationSwitch.join(OrganizationCommunityEntry community)
    : this._(toJoin: community);

  /// The organization has no community for this account.
  const OrganizationSwitch.none() : this._();

  final String? communityId;
  final OrganizationCommunityEntry? toJoin;
}

/// Chooses the community that represents [organization]: one saved on this
/// device (the first in list order), else the first the account belongs to.
OrganizationSwitch planOrganizationSwitch({
  required OrganizationDirectory directory,
  required OrganizationSummary organization,
  required List<({String id, String relayUrl})> saved,
}) {
  for (final community in saved) {
    if (directory.organizationOfRelay(community.relayUrl)?.id ==
        organization.id) {
      return OrganizationSwitch.saved(community.id);
    }
  }
  final joinable = directory.communitiesOf(organization).firstOrNull;
  return joinable == null
      ? const OrganizationSwitch.none()
      : OrganizationSwitch.join(joinable);
}
