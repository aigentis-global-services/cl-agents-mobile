import '../deeplink/deep_link.dart';
import 'builderlab_account.dart';
import 'organization_environment.dart';

/// One organization the signed-in account belongs to, as the organization's
/// Builderlab lists it (`v1/colmenis/organizations/list`).
class OrganizationSummary {
  const OrganizationSummary({
    required this.id,
    required this.slug,
    required this.name,
    required this.status,
    required this.role,
    this.hostPrefix,
  });

  final String id;
  final String slug;
  final String name;

  /// `provisioning`, `active`, `suspended` or `offboarding`. Only an `active`
  /// organization admits its members to its communities.
  final String status;

  /// The member's role: `owner`, `admin` or `member`.
  final String role;

  /// Prefix of the hosts of the organization's communities
  /// (`<hostPrefix>-<community>.<relay domain>`). Null until an operator or the
  /// default derivation sets one.
  final String? hostPrefix;

  bool get active => status == 'active';

  /// Whether [host] is a community host of this organization.
  ///
  /// A host prefix has no hyphen, so the first hyphen of the host's first
  /// label ends it unambiguously.
  bool ownsHost(String host) {
    final prefix = hostPrefix;
    if (prefix == null || prefix.isEmpty) return false;
    final label = host.toLowerCase().split('.').first;
    return label.startsWith('$prefix-') && label.length > prefix.length + 1;
  }
}

/// A community the account is a member of, listed for the organization
/// selectors. Listing never grants admission; entering still goes through the
/// build's admission checks.
class OrganizationCommunityEntry {
  const OrganizationCommunityEntry({
    required this.relayUrl,
    required this.name,
    this.organizationId,
    this.id,
  });

  /// Canonical `wss://<host>` address.
  final String relayUrl;
  final String name;

  /// Set when the Builderlab says which organization owns the community
  /// (`organization_id` on `communities/joined`); otherwise inferred from the
  /// host by [organizationOf].
  final String? organizationId;

  /// The Builderlab's community id, when it sends one.
  final String? id;

  String get host => Uri.parse(relayUrl).host;

  AddCommunityDeepLink get link =>
      AddCommunityDeepLink(relayUrl: relayUrl, name: name);
}

/// The account's active organizations and communities.
class OrganizationDirectory {
  const OrganizationDirectory({
    this.organizations = const [],
    this.communities = const [],
  });

  final List<OrganizationSummary> organizations;
  final List<OrganizationCommunityEntry> communities;

  /// The organization that owns the community at [relayUrl], or null for one
  /// no listed organization claims (for example a community that predates
  /// organizations).
  OrganizationSummary? organizationOfRelay(String relayUrl) {
    final host = Uri.parse(relayUrl).host;
    final entry = communities.where((c) => c.host == host).firstOrNull;
    return organizationOfHost(
      organizations,
      host,
      organizationId: entry?.organizationId,
    );
  }

  /// The Builderlab id of the community at [relayUrl], or null when unlisted.
  String? communityIdOfRelay(String relayUrl) {
    final host = Uri.parse(relayUrl).host;
    return communities.where((c) => c.host == host).firstOrNull?.id;
  }

  /// The listed communities of [organization].
  List<OrganizationCommunityEntry> communitiesOf(
    OrganizationSummary organization,
  ) => [
    for (final community in communities)
      if (organizationOfRelay(community.relayUrl)?.id == organization.id)
        community,
  ];

  /// Whether the community at [relayUrl] shows while [active] is the selected
  /// organization. Communities no organization claims always show, so one that
  /// predates organizations is never stranded.
  bool showsRelay(OrganizationSummary? active, String relayUrl) {
    if (active == null) return true;
    final owner = organizationOfRelay(relayUrl);
    return owner == null || owner.id == active.id;
  }
}

/// The organization owning [host]: the one named by [organizationId] when the
/// Builderlab says so, else the one whose host prefix matches.
OrganizationSummary? organizationOfHost(
  List<OrganizationSummary> organizations,
  String host, {
  String? organizationId,
}) {
  if (organizationId != null) {
    return organizations.where((o) => o.id == organizationId).firstOrNull;
  }
  return organizations.where((o) => o.ownsHost(host)).firstOrNull;
}

/// The caller's organizations, sorted as the Builderlab returns them. Throws
/// [AccountFailure] when the list cannot be read, including a Builderlab that
/// does not serve organizations (`rejected`).
Future<List<OrganizationSummary>> loadOrganizations(
  BuilderlabAccountClient account,
) async {
  final response = await account.post('/v1/colmenis/organizations/list', {});
  final rows = response['organizations'];
  if (response['error'] != null || rows is! List) {
    throw AccountFailure.invalidResponse;
  }
  final organizations = <OrganizationSummary>[];
  for (final row in rows) {
    if (row is! Map<String, dynamic>) throw AccountFailure.invalidResponse;
    final id = row['id'];
    final slug = row['slug'];
    final name = row['name'];
    final status = row['status'];
    final role = row['role'];
    final prefix = row['host_prefix'];
    if (id is! String ||
        id.isEmpty ||
        slug is! String ||
        slug.isEmpty ||
        name is! String ||
        name.trim().isEmpty ||
        status is! String ||
        role is! String ||
        (prefix != null && prefix is! String)) {
      throw AccountFailure.invalidResponse;
    }
    organizations.add(
      OrganizationSummary(
        id: id,
        slug: slug,
        name: name,
        status: status,
        role: role,
        hostPrefix: prefix as String?,
      ),
    );
  }
  return List.unmodifiable(organizations);
}

/// Active communities the account joined, on relays this build trusts.
/// Entries on other hosts are skipped, never an error, so one foreign row
/// cannot hide the rest. [protects] defaults to the build's relay domains.
Future<List<OrganizationCommunityEntry>> loadOrganizationCommunities(
  BuilderlabAccountClient account, {
  bool Function(Uri relay)? protects,
}) async {
  final trusted = protects ?? OrganizationEnvironment.protects;
  final response = await account.post('/v1/colmenis/communities/joined', {});
  final rows = response['communities'];
  if (response['error'] != null || rows is! List) {
    throw AccountFailure.invalidResponse;
  }
  final communities = <String, OrganizationCommunityEntry>{};
  for (final row in rows) {
    if (row is! Map<String, dynamic>) throw AccountFailure.invalidResponse;
    final archived = row['archived_at'];
    if (archived != null) {
      if (archived is! String || archived.isEmpty) {
        throw AccountFailure.invalidResponse;
      }
      continue;
    }
    final host = row['normalized_host'];
    final name = row['name'];
    final organizationId = row['organization_id'];
    final id = row['id'];
    if (host is! String ||
        name is! String ||
        name.trim().isEmpty ||
        (organizationId != null && organizationId is! String)) {
      throw AccountFailure.invalidResponse;
    }
    final relay = Uri.tryParse(host.contains('://') ? host : 'wss://$host');
    if (relay == null ||
        relay.scheme != 'wss' ||
        !RegExp(r'^[a-z0-9]+(?:[.-][a-z0-9]+)*$').hasMatch(relay.host) ||
        relay.userInfo.isNotEmpty ||
        relay.hasQuery ||
        relay.hasFragment ||
        (relay.path.isNotEmpty && relay.path != '/') ||
        (relay.hasPort && relay.port != 443)) {
      throw AccountFailure.invalidResponse;
    }
    if (!trusted(relay)) continue;
    final canonical = Uri(scheme: 'wss', host: relay.host);
    communities.putIfAbsent(
      canonical.host,
      () => OrganizationCommunityEntry(
        relayUrl: canonical.toString(),
        name: name,
        organizationId: organizationId as String?,
        id: id is String ? id : null,
      ),
    );
  }
  return List.unmodifiable(communities.values);
}
