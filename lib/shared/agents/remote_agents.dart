import 'dart:async';
import 'dart:convert';

import 'package:colmenis/shared/crypto/event_signing.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:nostr/nostr.dart' as nostr;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import '../../l10n/app_localizations.dart';
import '../animated_avatar.dart';
import '../community/community.dart';
import 'agent_drafts.dart';
import 'agent_failure.dart';
import 'first_agent_bestie.dart';
import 'owned_agent_directory.dart';
import '../me/default_agent.dart';
import '../me/me_sync.dart';
import '../community/community_provider.dart';
import '../crypto/nip_oa.dart';
import '../hosted/account_identity_store.dart';
import '../hosted/builderlab_account.dart';
import '../hosted/device_identity_source.dart';
import '../hosted/hosted_environment.dart';
import '../hosted/hosted_relay_auth.dart';
import '../relay/nostr_filters.dart';
import '../relay/nostr_models.dart';
import '../relay/relay_provider.dart';
import '../relay/relay_session.dart';
import '../relay/signed_event_relay.dart';
import '../storage/secure_storage.dart';

/// Last authoritative runtime availability, scoped to the Colmenis owner rather
/// than the Builderlab login so signing out cannot revive a deleted runtime.
String _availabilityKey(String owner) =>
    'remote-agent-availability:${HostedEnvironment.origin.host}:$owner';

final savedRemoteAvailabilityProvider = FutureProvider<Set<String>?>((
  ref,
) async {
  final owner = ref.watch(myPubkeyProvider);
  final controller = ref.watch(remoteAgentControllerProvider);
  void changed() => ref.invalidateSelf();
  controller.addListener(changed);
  ref.onDispose(() => controller.removeListener(changed));
  if (owner == null) return null;
  final prefs = await SharedPreferences.getInstance();
  return prefs.getStringList(_availabilityKey(owner))?.toSet();
});

/// Remote agents run on Builderlab, so they exist only in builds with
/// Builderlab enabled and only in hosted communities this build supports.
bool supportsRemoteAgents(Community? community) =>
    HostedEnvironment.enabled &&
    community != null &&
    community.pubkey != null &&
    HostedEnvironment.supportsRelay(Uri.parse(community.relayUrl));

/// Whether a signed-out Builderlab account hides where this community's agents
/// run: remote agents are unlistable until the user signs in, so an agent that
/// is not in the registry is not necessarily desktop-managed.
bool agentLocationUnknown(
  Community? community,
  RemoteAgentController controller,
) => supportsRemoteAgents(community) && controller.account.account == null;

/// Whether to ask the user to sign in to Builderlab: the agent location is
/// unknown and no load is in flight. A cold start's saved-session restore
/// runs inside the controller's refresh, so prompting then would start a
/// needless browser sign-in for a session that is about to be adopted.
bool builderlabSignInNeeded(
  Community? community,
  RemoteAgentController controller,
) => agentLocationUnknown(community, controller) && !controller.busy;

/// Restores a saved Builderlab session once, so a cold start with a stored
/// session shows remote agents without waiting for another sign-in path.
final builderlabRestoreProvider = FutureProvider<void>((ref) async {
  try {
    await ref.watch(builderlabAccountProvider).restore();
  } on Object {
    // Unreachable or rejected sessions stay signed out; sign-in recovers them.
  }
});

/// Whether a Builderlab account is signed in, updating on sign-in and out.
final builderlabSignedInProvider = Provider<bool>((ref) {
  if (HostedEnvironment.enabled) ref.watch(builderlabRestoreProvider);
  final subject = ref.watch(builderlabAccountProvider).subjectChanges;
  void changed() => ref.invalidateSelf();
  subject.addListener(changed);
  ref.onDispose(() => subject.removeListener(changed));
  return subject.value != null;
});

/// Remote agents appear only in supported communities while signed in to
/// Builderlab. Otherwise remote-agent listing, creation and deletion are
/// hidden; the general Agents directory stays available.
final remoteAgentsEnabledProvider = Provider<bool>(
  (ref) =>
      ref.watch(builderlabSignedInProvider) &&
      supportsRemoteAgents(ref.watch(activeCommunityProvider).value),
);

final remoteAgentControllerProvider = Provider<RemoteAgentController>((ref) {
  final controller = RemoteAgentController(
    account: ref.watch(builderlabAccountProvider),
    keys: AccountIdentityStore(),
    onCreated: (community, pubkey) async {
      final sync = ref.read(meSyncProvider);
      if (sync.pubkey != community.pubkey ||
          ref.read(activeCommunityProvider).asData?.value?.id != community.id) {
        throw AgentFailure((l10n) => l10n.agentsErrorCommunityChangedResume);
      }
      await makeFirstAgentBestie(sync, pubkey);
      ref.invalidate(defaultAgentProvider);
    },
    relayAuth: ref.watch(hostedRelayAuthProvider),
  );
  ref.onDispose(controller.dispose);
  return controller;
});

/// Changes when this device publishes or removes a remote agent registration,
/// so caches of the owner's agent inventory can reload.
final remoteAgentRegistrationRevisionProvider = Provider<int>((ref) {
  final controller = ref.watch(remoteAgentControllerProvider);
  final revision = controller.registrationRevision;
  void changed() {
    if (controller.registrationRevision != revision) ref.invalidateSelf();
  }

  controller.addListener(changed);
  ref.onDispose(() => controller.removeListener(changed));
  return revision;
});

/// The active community's remote agents that the signed-in owner's registry
/// reports ACTIVE. Remote workers wake on messages, so this means available,
/// not socket presence.
final availableRemoteAgentsProvider = FutureProvider<Set<String>>((ref) async {
  final community = ref.watch(activeCommunityProvider).asData?.value;
  if (!supportsRemoteAgents(community)) return const {};
  // A reconnect retries a registry load that failed.
  ref.watch(relaySessionProvider.select((session) => session.status));
  final controller = ref.watch(remoteAgentControllerProvider);
  final active = controller.activeAgents;
  final revision = controller.registrationRevision;
  void changed() {
    if (!setEquals(controller.activeAgents, active) ||
        controller.registrationRevision != revision) {
      ref.invalidateSelf();
    }
  }

  controller.addListener(changed);
  ref.onDispose(() => controller.removeListener(changed));
  // Loading notifies listeners, which must not happen during this build.
  scheduleMicrotask(() => controller.load(community!.relayUrl));
  if (active.isEmpty) return const {};
  // The registry is account-wide; only agents live on this relay count.
  return liveCommunityAgents(
    active,
    controller.owner,
    ref.read(relaySessionProvider.notifier).fetchHistory,
  );
});

/// Registry identities with verified owner profiles on this relay. Account-wide
/// registry entries alone are not membership. A deletion interrupted after its
/// relay registration was removed still counts, so it can be retried.
Future<Set<String>> ownedCommunityAgents(
  Set<String> keys,
  String? owner,
  Future<List<NostrEvent>> Function(NostrFilter) fetch,
) async {
  if (keys.isEmpty || owner == null) return {};
  final events = await fetch(NostrFilters.profilesBatch(keys.toList()));
  return {
    for (final event in events)
      if (keys.contains(event.pubkey) &&
          verifiedProfileOaOwnerPubkey(event) == owner)
        event.pubkey,
  };
}

/// The registry agents the Agents page lists in this community: those with a
/// verified owner profile here, and new ones whose profile the server has not
/// published yet but whose listed registration is live here.
Future<Set<String>> registryCommunityAgents(
  Set<String> keys,
  String? owner,
  Future<List<NostrEvent>> Function(NostrFilter) fetch,
) async {
  final published = <String>{};
  final owned = await ownedCommunityAgents(keys, owner, (filter) async {
    final events = await fetch(filter);
    published.addAll(events.map((event) => event.pubkey));
    return events;
  });
  final unpublished = keys.difference(published);
  if (owner == null || unpublished.isEmpty) return owned;
  final registrations = await fetch(
    NostrFilter(
      kinds: const [30177],
      authors: [owner],
      tags: {'#d': unpublished.toList()},
    ),
  );
  return {
    ...owned,
    for (final event in registrations)
      if (event.kind == 30177 &&
          event.pubkey == owner &&
          isListedAgentRegistration(event))
        for (final tag in event.tags)
          if (tag.length > 1 && tag[0] == 'd' && unpublished.contains(tag[1]))
            tag[1],
  };
}

/// Owned agents whose kind 30177 registration is live on this relay, so they
/// can answer here. Only these are presented as available.
Future<Set<String>> liveCommunityAgents(
  Set<String> keys,
  String? owner,
  Future<List<NostrEvent>> Function(NostrFilter) fetch,
) async {
  final owned = await ownedCommunityAgents(keys, owner, fetch);
  if (owned.isEmpty) return {};
  final registrations = await fetch(
    NostrFilter(
      kinds: const [30177],
      authors: [owner!],
      tags: {'#d': owned.toList()},
    ),
  );
  return {
    for (final event in registrations)
      if (event.kind == 30177 && event.pubkey == owner)
        for (final tag in event.tags)
          if (tag.length > 1 && tag[0] == 'd' && owned.contains(tag[1])) tag[1],
  };
}

const _registerPath = '/v3/beekeeper/register-agent';
const _attestPath = '/v3/beekeeper/attest-agent';

/// Words a rejected route, an agent route by its stable `error.code` when
/// that is a known one. Server messages are never shown.
String _rejection(BuilderlabAccountClient account, AppLocalizations l10n) {
  final (:path, :status) = account.lastRejectedRequest!;
  final code = path.startsWith('/v3/beekeeper/')
      ? account.lastRejectionCode
      : null;
  final route = path.split('/').last;
  return switch (code) {
    'owner_refused' => l10n.agentsRefusedOwner,
    'model_not_offered' => l10n.agentsRefusedModelNotOffered,
    'name_conflict' => l10n.agentsRefusedNameConflict,
    'invalid_state' => l10n.agentsRefusedInvalidState,
    'not_found' => l10n.agentsRefusedNotFound,
    'community_mismatch' => l10n.agentsRefusedCommunityMismatch,
    'limit_reached' => l10n.agentsRefusedLimitReached,
    _ when path == _registerPath || path == _attestPath =>
      l10n.agentsFailureRejected(route, status),
    _ => l10n.agentsFailureRejectedRequest(route, status),
  };
}

/// Why `register-agent` answered with a refusal status instead of an agent.
String _registrationRefusal(
  Map<String, dynamic> result,
  AppLocalizations l10n,
) {
  if (hasStatus(result, 'DISABLED', 2)) {
    return l10n.agentsErrorCreationUnavailable;
  }
  if (hasStatus(result, 'REGISTRATIONS', 3)) {
    return l10n.agentsErrorOtherSetupUnfinished;
  }
  if (hasStatus(result, 'AGENTS', 4)) return l10n.agentsErrorAgentLimit;
  if (hasStatus(result, 'CONFLICT', 5)) return l10n.agentsErrorNameInUse;
  return l10n.agentsErrorNotCreated;
}

/// Requires `delete-agent` to report the agent gone; [unconfirmed] words an
/// answer that does not say so.
void _requireDeleted(
  Map<String, dynamic> result,
  String Function(AppLocalizations l10n) unconfirmed,
) {
  final status = result['status'];
  if (status == 1 ||
      status == 3 ||
      status == 'DELETE_AGENT_STATUS_DELETED' ||
      status == 'DELETE_AGENT_STATUS_NOT_FOUND') {
    return;
  }
  throw AgentFailure(
    status == 2 || status == 'DELETE_AGENT_STATUS_DISABLED'
        ? (l10n) => l10n.agentsErrorDeletionDisabled
        : unconfirmed,
  );
}

/// Owner-side registry client for Builderlab remote agents, using the same
/// account and Beekeeper contracts as desktop.
class RemoteAgentController extends ChangeNotifier {
  RemoteAgentController({
    required this.account,
    required AccountIdentityStore keys,
    required this.relayAuth,
    this.onCreated,
  }) : _keys = keys {
    account.subjectChanges.addListener(_accountChanged);
  }

  final BuilderlabAccountClient account;
  final AccountIdentityStore _keys;
  final HostedRelayAuth relayAuth;

  /// Completes community preferences before clearing the resumable setup.
  final Future<void> Function(Community community, String pubkey)? onCreated;

  bool busy = false;
  int _operation = 0;

  /// Why the last [run] failed, or empty.
  String failure = '';
  String? owner;
  List<Map<String, dynamic>> agents = [];
  Map<String, dynamic>? pending;

  /// The agent the latest successful [create] finished, so its caller can
  /// hand off to that exact agent rather than infer it from other state.
  String? created;
  Set<String> deletedAgents = {};

  /// The signed-in person's pending agent drafts, oldest first. Empty until
  /// [refreshDrafts] reads them, and when the server serves none.
  List<AgentDraft> drafts = [];
  String? _scope;
  String? _loadedRelay;
  bool _disposed = false;

  /// The current account's own identity slot.
  AccountIdentityStore get keys {
    final subject = account.account?.subject;
    if (subject == null) throw AccountFailure.signedOut;
    return _keys.forSubject(subject);
  }

  /// Whether the signed-in account's saved state (its binding and any
  /// unfinished setup) has been read since it signed in.
  bool get loadedForCurrentAccount => _scope != null && _scope == _currentScope;

  /// Empty until the signed-in account's own registry has loaded.
  Set<String> get activeAgents => _scope == null || _scope != _currentScope
      ? const {}
      : {
          for (final agent in agents)
            if (agent['status'] == 'BEEKEEPER_AGENT_STATUS_ACTIVE' ||
                agent['status'] == 2)
              agent['agent_pubkey'] as String,
        };

  String? get _currentScope {
    final subject = account.account?.subject;
    return subject == null
        ? null
        : 'remote-agents:${HostedEnvironment.origin.host}:$subject';
  }

  String get _storageScope => _currentScope ?? (throw AccountFailure.signedOut);

  /// Forgets the previous account's registry before showing another's.
  void _clearAccountState() {
    agents = [];
    owner = null;
    pending = null;
    deletedAgents = {};
    drafts = [];
    listingFailed = false;
    registryLoaded = false;
    _scope = null;
  }

  /// Drops another account's registry as soon as the account changes.
  void _accountChanged() {
    if (_scope == null || _scope == _currentScope) return;
    _clearAccountState();
    _loadedRelay = null;
    _notify();
  }

  /// Loads the registry once per community; opening Agents always refreshes.
  /// A failed load is retried on the next call.
  Future<void> load(String relay) async {
    if (_disposed || busy || _loadedRelay == relay) return;
    _loadedRelay = relay;
    if (!await run(refresh) && _loadedRelay == relay) _loadedRelay = null;
  }

  /// Runs one operation at a time and turns its failure into [failure].
  Future<bool> run(Future<void> Function() action) async {
    if (busy || _disposed) return false;
    busy = true;
    account.lastRejectedRequest = null;
    account.lastRefusal = null;
    account.lastRefusalReason = null;
    account.lastRejectionCode = null;
    failure = '';
    final operation = ++_operation;
    notifyListeners();
    try {
      await action();
      return true;
    } catch (error) {
      // Account failures never carry credentials or response bodies.
      final l10n = activeAppLocalizations();
      failure =
          agentDraftFailure(error, account, l10n: l10n) ??
          switch (error) {
            AccountFailure.signedOut => l10n.agentsFailureSignedOut,
            AccountFailure.rejected
                when account.lastRejectedRequest?.path == _registerPath &&
                    account.lastRejectedRequest?.status == 404 =>
              l10n.agentsFailureCommunityUnavailable,
            AccountFailure.denied
                when account.lastRefusal?.path == _registerPath &&
                    account.lastRefusal?.code == 'organization_suspended' =>
              l10n.agentsFailureOrganizationSuspended,
            AccountFailure.denied
                when account.lastRefusal?.path == _registerPath &&
                    account.lastRefusal?.code == 'authorization_denied' =>
              l10n.agentsFailureGuestsCannotCreate,
            AccountFailure.rejected when account.lastRejectedRequest != null =>
              _rejection(account, l10n),
            AccountFailure() => l10n.agentsFailureBuilderlab(error.name),
            AccountIdentityFailure() => l10n.agentsFailureIdentity(error.name),
            AgentFailure() => error.localized(l10n),
            StateError() => error.message,
            _ => l10n.agentsFailureOperation('${error.runtimeType}'),
          };
      return false;
    } finally {
      if (operation == _operation && !_disposed) {
        busy = false;
        notifyListeners();
      }
    }
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  /// Bumped when this device publishes or removes a kind 30177 registration,
  /// which changes availability even when the registry's ACTIVE set does not.
  int registrationRevision = 0;

  void _registrationsChanged() {
    registrationRevision++;
    _notify();
  }

  /// Whether the last registry listing failed, so an outage never reads as
  /// an empty registry.
  bool listingFailed = false;

  /// Whether this account has returned an authoritative registry snapshot.
  bool registryLoaded = false;

  Future<void> refresh() async {
    try {
      await _refresh();
      listingFailed = false;
    } catch (_) {
      listingFailed = true;
      rethrow;
    }
  }

  Future<void> _refresh() async {
    final session = account.account ?? await account.restore();
    if (session == null) {
      _clearAccountState();
      return;
    }
    await ensureBinding();
    final boundOwner = owner!;
    final scope = _storageScope;
    void check() {
      if (_currentScope != scope || owner != boundOwner) {
        throw AgentFailure((l10n) => l10n.agentsErrorAccountChanged);
      }
    }

    final result = await account.post('/v3/beekeeper/list-agents', {
      'include_instructions': true,
    }, expectedSubject: session.subject);
    check();
    requireStatus(result, 'SUCCESS', 1);
    final rows = result['agents'] ?? [];
    if (rows is! List) throw StateError('Invalid agent listing.');
    final listed = [
      for (final row in rows) Map<String, dynamic>.from(row as Map),
    ];
    final prefs = await SharedPreferences.getInstance();
    check();
    final retries = Map<String, dynamic>.from(
      jsonDecode(prefs.getString('$scope:delete-retries') ?? '{}') as Map,
    );
    // A deletion interrupted after its relay registration was removed keeps
    // its row so Delete can be retried.
    for (final retry in retries.values) {
      final row = Map<String, dynamic>.from(retry as Map);
      if (!listed.any(
        (agent) => agent['agent_pubkey'] == row['agent_pubkey'],
      )) {
        listed.add(row);
      }
    }
    registryLoaded = true;
    agents = listed
        .where((row) => !deletedAgents.contains(row['agent_pubkey']))
        .toList();
    if (!await prefs.setStringList(
      _availabilityKey(boundOwner),
      activeAgents.toList(),
    )) {
      throw AgentFailure((l10n) => l10n.agentsErrorSaveAvailability);
    }
  }

  /// Requires this account's saved key to be its current server binding.
  Future<void> ensureBinding() async {
    final subject = account.account?.subject;
    if (subject == null) throw AccountFailure.signedOut;
    if (_scope != _storageScope) _clearAccountState();
    final slot = keys;
    var local = await slot.read();
    final response = await account.currentIdentity();
    if (account.account?.subject != subject) {
      throw AccountFailure.differentAccount;
    }
    if (response['error'] != null) throw AccountFailure.invalidResponse;
    final bound = (response['identity'] as Map?)?['pubkey_hex'];
    // Reconnect restores the login only. A paired/legacy community can already
    // hold the account's bound identity without an account-scoped key slot.
    // Adopt only that exact server-confirmed key; never generate or rebind one.
    if (local == null &&
        bound is String &&
        RegExp(r'^[0-9a-f]{64}$').hasMatch(bound)) {
      void checkCurrent() {
        if (_disposed || account.account?.subject != subject) {
          throw AccountFailure.differentAccount;
        }
      }

      final device = DeviceIdentitySource();
      final choices = await device.choices();
      checkCurrent();
      if (choices.any((choice) => choice.pubkey == bound)) {
        local = await device.adopt(bound, slot, checkCurrent: checkCurrent);
      } else {
        final paired = await _keys.forPairing(bound).read();
        checkCurrent();
        if (paired?.pubkey == bound) {
          local = await slot.adoptSaved(bound, checkCurrent: checkCurrent);
        }
      }
      checkCurrent();
    }
    if (local == null) throw AccountIdentityFailure.absent;
    if (bound != local.pubkey) throw AccountIdentityFailure.mismatch;
    owner = local.pubkey;
    final scope = _storageScope;
    if (_scope == scope) return;
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('$scope:pending');
    final restored = raw == null
        ? null
        : Map<String, dynamic>.from(jsonDecode(raw) as Map);
    if (restored?['hasInstructions'] == true) {
      final instructions = await accountSecureStorage.read(
        key: '$scope:instructions:${restored!['request']}',
      );
      if (instructions == null) {
        // Preferences can outlive device-only secure storage, for example
        // after a device restore. Keep the setup and ask for them again.
        restored['instructionsMissing'] = true;
      } else {
        restored['instructions'] = instructions;
      }
    }
    deletedAgents = prefs.getStringList('$scope:deleted')?.toSet() ?? {};
    pending = restored;
    _scope = scope;
  }

  /// Loads the authenticated service's supported model and effort choices.
  Future<List<RemoteAgentModel>> modelCatalog() async =>
      (await modelCatalogFor()).models;

  /// Loads the catalog with its optional recommendation. [purpose] (`chat`,
  /// `code`, `analysis` or `fast`) and [locale] (`es` or `en`) steer the
  /// recommendation; [communityHost] names the community to offer models for and
  /// [organizationId] the organization that owns it, when known.
  Future<AgentModelCatalog> modelCatalogFor({
    String? purpose,
    String? locale,
    String? communityHost,
    String? organizationId,
  }) async {
    final subject = account.account?.subject;
    if (subject == null) throw AccountFailure.signedOut;
    Future<Map<String, dynamic>> request() => account.post(
      '/v3/beekeeper/get-model-catalog',
      {'purpose': ?purpose, 'locale': ?locale},
      expectedSubject: subject,
    );
    final result = communityHost == null
        ? await request()
        : await BuilderlabAccountClient.inCommunity(
            communityHost,
            request,
            organizationId: organizationId,
          );
    if (account.account?.subject != subject) {
      throw AccountFailure.differentAccount;
    }
    final rows = result['models'];
    if (rows is! List) throw AgentFailure((l10n) => l10n.agentsErrorLoadModels);
    final recommended = result['recommended_selection'];
    final recommendation = AgentModelRecommendation.tryParse(
      result['recommendation'],
    );
    final unavailable = result['recommendation_unavailable'];
    return AgentModelCatalog(
      models: rows
          .map(
            (row) => RemoteAgentModel.fromJson(row, recommended: recommended),
          )
          .toList(),
      recommendation: recommendation,
      recommendationUnavailable: recommendation == null && unavailable is String
          ? unavailable
          : null,
    );
  }

  /// Reads the caller's pending agent drafts. Quiet by design: a server
  /// without drafts, or an outage, leaves the list empty rather than failing
  /// the Agents page.
  Future<void> refreshDrafts() async {
    final subject = account.account?.subject;
    if (subject == null) {
      if (drafts.isNotEmpty) {
        drafts = [];
        _notify();
      }
      return;
    }
    final List<AgentDraft> listed;
    try {
      final result = await account.post(
        '/v3/beekeeper/list-agent-drafts',
        {},
        expectedSubject: subject,
      );
      if (account.account?.subject != subject) return;
      listed = parseAgentDrafts(result['drafts']);
    } catch (_) {
      return;
    }
    drafts = listed;
    _notify();
  }

  /// Saves only an active agent owned by this account, then verifies readback.
  Future<bool> updateModel({
    required Community community,
    required String pubkey,
    required RemoteAgentModel model,
    required String effort,
    required bool Function() isCurrent,
  }) => run(() async {
    final subject = account.account?.subject;
    void check() {
      if (subject == null ||
          account.account?.subject != subject ||
          !isCurrent()) {
        throw AgentFailure((l10n) => l10n.agentsErrorCommunityOrAccountChanged);
      }
    }

    check();
    if (!HostedEnvironment.supportsRelay(Uri.parse(community.relayUrl))) {
      throw AgentFailure((l10n) => l10n.agentsErrorRemoteUnsupported);
    }
    await ensureBinding();
    check();
    if (owner != community.pubkey) throw AccountIdentityFailure.mismatch;
    if (!activeAgents.contains(pubkey)) {
      throw AgentFailure((l10n) => l10n.agentsErrorRefreshBeforeModel);
    }
    final catalog = await modelCatalog();
    check();
    if (!catalog.any(
      (choice) => choice.id == model.id && choice.efforts.contains(effort),
    )) {
      throw AgentFailure((l10n) => l10n.agentsErrorModelGone);
    }
    final result = await account.post('/v3/beekeeper/update-agent', {
      'agent_pubkey': pubkey,
      'model_id': model.id,
      'reasoning_effort': effort,
    }, expectedSubject: subject);
    check();
    if (result['error'] != null) throw AccountFailure.rejected;
    final readback = await account.post('/v3/beekeeper/list-agents', {
      'include_instructions': true,
    }, expectedSubject: subject);
    check();
    requireStatus(readback, 'SUCCESS', 1);
    final rows = readback['agents'];
    if (rows is! List) throw StateError('Invalid agent listing.');
    agents = [
      for (final row in rows) Map<String, dynamic>.from(row as Map),
    ].where((row) => !deletedAgents.contains(row['agent_pubkey'])).toList();
    final saved = agents
        .where((row) => row['agent_pubkey'] == pubkey)
        .firstOrNull;
    // The server omits the status when its model gateway is slow to answer.
    if (saved?['model_id'] != model.id ||
        saved?['reasoning_effort'] != effort ||
        !const {
          null,
          1,
          'MODEL_SELECTION_STATUS_VALID',
        }.contains(saved?['model_selection_status'])) {
      throw AgentFailure((l10n) => l10n.agentsErrorModelNotConfirmed);
    }
  });

  Future<void> _savePending(Map<String, dynamic> value) async {
    final scope = _storageScope;
    final prefs = await SharedPreferences.getInstance();
    final persisted = Map<String, dynamic>.from(value)
      ..remove('instructions')
      ..remove('hasInstructions');
    final instructions = value['instructions'] as String?;
    if (instructions != null && instructions.isNotEmpty) {
      await accountSecureStorage.write(
        key: '$scope:instructions:${value['request']}',
        value: instructions,
      );
      persisted['hasInstructions'] = true;
    }
    if (!await prefs.setString('$scope:pending', jsonEncode(persisted))) {
      throw AgentFailure((l10n) => l10n.agentsErrorSavePending);
    }
    pending = value;
  }

  /// Rejects selections absent from the current server catalog.
  Future<void> validateModel(String modelId, String effort) async {
    final catalog = await modelCatalog();
    if (!catalog.any(
      (model) => model.id == modelId && model.efforts.contains(effort),
    )) {
      throw AgentFailure((l10n) => l10n.agentsErrorModelNotInCatalog);
    }
  }

  /// Registers, activates and enrolls an agent in [community]. A failed
  /// attempt keeps its identity so the next call resumes the same agent.
  Future<bool> create(
    Community community,
    String name, {
    String instructions = '',
    String? pictureUrl,
    String? modelId,
    String? reasoningEffort,
  }) => run(() async {
    if (!HostedEnvironment.supportsRelay(Uri.parse(community.relayUrl))) {
      throw AgentFailure((l10n) => l10n.agentsErrorRemoteUnsupported);
    }
    await ensureBinding();
    if (community.pubkey != owner) {
      throw AgentFailure((l10n) => l10n.agentsErrorWrongAccount);
    }
    final scope = _storageScope;
    created = null;
    final resuming = pending != null;
    final selectedModel = modelId ?? pending?['model_id'] as String?;
    final selectedEffort =
        reasoningEffort ?? pending?['reasoning_effort'] as String?;
    if (selectedModel == null ||
        selectedModel.isEmpty ||
        selectedEffort == null ||
        selectedEffort.isEmpty) {
      throw AgentFailure((l10n) => l10n.agentsErrorChooseModelEffort);
    }
    if (pending == null) {
      final trimmed = name.trim();
      if (!RegExp(r'^[\w .-]{1,64}$').hasMatch(trimmed)) {
        throw AgentFailure((l10n) => l10n.agentsErrorNameFormat);
      }
      if (instructions.trim().length > 20000) {
        throw AgentFailure((l10n) => l10n.agentsErrorInstructionsTooLong);
      }
      await validateModel(selectedModel, selectedEffort);
      await _savePending({
        'name': trimmed,
        'instructions': instructions.trim(),
        'picture': ?pictureUrl,
        'community': community.relayUrl,
        'owner': owner,
        'request': const Uuid().v4(),
      });
    }
    var setup = {
      ...pending!,
      'model_id': selectedModel,
      'reasoning_effort': selectedEffort,
    };
    // A registration whose response was lost may be replayed from any
    // community, so the account learns its identity even if the original
    // community is unavailable. Everything after it needs that community.
    final elsewhere = setup['community'] != community.relayUrl;
    final unknownIdentity =
        setup['pubkey'] == null && setup['registering'] == true;
    if (setup['owner'] != owner || (elsewhere && !unknownIdentity)) {
      throw AgentFailure((l10n) => l10n.agentsErrorFinishInOriginal);
    }
    if (resuming) await validateModel(selectedModel, selectedEffort);
    await _savePending(setup);
    if (setup['instructionsMissing'] == true) {
      if (instructions.trim().length > 20000) {
        throw AgentFailure((l10n) => l10n.agentsErrorInstructionsTooLong);
      }
      setup = {...setup, 'instructions': instructions.trim()}
        ..remove('instructionsMissing');
      await _savePending(setup);
    }
    if (setup['pubkey'] == null) {
      // Once sent, the server may allocate an identity even if the response is
      // lost. Only Resume, with the same idempotency key, can recover it.
      // A picture kept by an earlier build moves to the current host before it
      // is first sent. A replayed registration keeps its original body.
      if (setup['registering'] != true) {
        if (setup['picture'] case final String picture) {
          setup = {...setup, 'picture': canonicalAvatarUrl(picture)};
        }
      }
      setup = {...setup, 'registering': true};
      await _savePending(setup);
      // An explicit rejection allocated nothing, so it can be discarded.
      Future<void> refused() async {
        setup = {...setup}..remove('registering');
        await _savePending(setup);
      }

      final Map<String, dynamic> result;
      try {
        result = await account.post(_registerPath, {
          'agent_name': setup['name'],
          if (setup['picture'] != null) 'agent_picture_url': setup['picture'],
          'idempotency_key': setup['request'],
          'community_url': RelayConfig(
            baseUrl: setup['community'] as String,
          ).wsUrl,
        });
      } on AccountFailure catch (failure) {
        // Both refusals happen before an identity is allocated.
        if (failure == AccountFailure.rejected ||
            failure == AccountFailure.denied) {
          await refused();
        }
        rethrow;
      }
      if (!hasStatus(result, 'UNATTESTED', 1) &&
          result['status'] != null &&
          result['agent_pubkey'] == null) {
        await refused();
        throw AgentFailure((l10n) => _registrationRefusal(result, l10n));
      }
      requireStatus(result, 'UNATTESTED', 1);
      final pubkey = result['agent_pubkey'];
      if (pubkey is! String ||
          !RegExp(r'^[0-9a-f]{64}$').hasMatch(pubkey) ||
          result['agent_id'] is! String) {
        throw AgentFailure((l10n) => l10n.agentsErrorInvalidRegistration);
      }
      setup = {...setup, 'pubkey': pubkey, 'id': result['agent_id']};
      await _savePending(setup);
    }
    if (elsewhere) {
      throw AgentFailure((l10n) => l10n.agentsErrorIdentityRecovered);
    }
    final pubkey = setup['pubkey'] as String;
    final auth = await keys.withKeys(
      (key) async => signOwnerAuthorization(key, pubkey),
    );
    // A retried activation is in doubt again until the server answers.
    if (setup['attestRefused'] == true) {
      setup = {...setup}..remove('attestRefused');
      await _savePending(setup);
    }
    final Map<String, dynamic> result;
    try {
      result = await account.post(_attestPath, {
        'agent_pubkey': pubkey,
        'owner_auth_tag_json': jsonEncode(auth),
        'community_url': RelayConfig(baseUrl: community.relayUrl).wsUrl,
      });
    } on AccountFailure catch (failure) {
      // The server will not activate this agent, so the setup can be discarded.
      if (failure == AccountFailure.rejected &&
          account.lastRejectedRequest?.path == _attestPath &&
          const {
            'owner_refused',
            'not_found',
          }.contains(account.lastRejectionCode)) {
        await _savePending({...setup, 'attestRefused': true});
      }
      rethrow;
    }
    requireStatus(result, 'ACTIVE', 1);
    await account.post('/v3/beekeeper/update-agent', {
      'agent_pubkey': pubkey,
      'agent_instructions': setup['instructions'] ?? '',
      'model_id': setup['model_id'],
      'reasoning_effort': setup['reasoning_effort'],
    });
    await publishPolicy(community.relayUrl, setup);
    _registrationsChanged();
    // Retain the completed registration if the listing refresh fails, so Retry
    // resumes the same identity instead of creating another agent.
    await refresh();
    await onCreated?.call(community, pubkey);
    // Drop the record before its instructions, so an interrupted cleanup never
    // leaves a pending setup whose instructions are gone.
    final prefs = await SharedPreferences.getInstance();
    if (!await prefs.remove('$scope:pending')) {
      throw AgentFailure((l10n) => l10n.agentsErrorClearSetup);
    }
    pending = null;
    await accountSecureStorage.delete(
      key: '$scope:instructions:${setup['request']}',
    );
    created = pubkey;
  });

  /// Whether [pending] provably has no server identity (registration was never
  /// sent, or the server explicitly rejected it), or the server refused to
  /// activate the identity it has.
  bool get canDiscardPending =>
      pending != null &&
      (pending!['attestRefused'] == true ||
          (pending!['pubkey'] == null && pending!['registering'] != true));

  /// Abandons an unfinished setup that never got a server identity, such as
  /// one whose registration the server rejects, or whose activation it
  /// refused; the latter's agent is deleted first, as it would block the next
  /// registration. Other setups that have or may have an identity can only be
  /// resumed, so no registered agent is orphaned.
  Future<bool> discardPending() => run(() async {
    final setup = pending;
    if (setup == null) return;
    if (!canDiscardPending) {
      throw AgentFailure((l10n) => l10n.agentsErrorMayHaveAgent);
    }
    final scope = _storageScope;
    if (setup['pubkey'] case final String pubkey) {
      // Deleting cannot be undone, so an agent activated since is kept.
      final listing = await account.post(
        '/v3/beekeeper/list-agents',
        {},
        expectedSubject: account.account?.subject,
      );
      requireStatus(listing, 'SUCCESS', 1);
      for (final entry in listing['agents'] as List? ?? const []) {
        final row = Map<String, dynamic>.from(entry as Map);
        if (row['agent_pubkey'] == pubkey && hasStatus(row, 'ACTIVE', 2)) {
          throw AgentFailure((l10n) => l10n.agentsErrorActiveNow);
        }
      }
      final result = await account.post('/v3/beekeeper/delete-agent', {
        'agent_id': setup['id'],
      }, expectedSubject: account.account?.subject);
      _requireDeleted(result, (l10n) => l10n.agentsErrorDiscardNotConfirmed);
      agents = agents.where((row) => row['agent_pubkey'] != pubkey).toList();
    }
    final prefs = await SharedPreferences.getInstance();
    if (!await prefs.remove('$scope:pending')) {
      throw AgentFailure((l10n) => l10n.agentsErrorDiscardSetup);
    }
    pending = null;
    await accountSecureStorage.delete(
      key: '$scope:instructions:${setup['request']}',
    );
  });

  /// Publishes the owner's agent registration after attest-agent confirms
  /// activation and enrollment in the requested community.
  Future<void> publishPolicy(String relay, Map<String, dynamic> setup) async {
    final pubkey = setup['pubkey'] as String;
    final picture = setup['picture'] as String?;
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getStringList('$_storageScope:deleting')?.contains(pubkey) ==
        true) {
      throw AgentFailure((l10n) => l10n.agentsErrorDeletionPending);
    }
    await keys.withKeys((key) async {
      // Saved communities may store an https relay URL; sockets need wss.
      final config = RelayConfig(baseUrl: relay, nsec: key.nsec);
      await submitSignedEventOnce(
        wsUrl: config.wsUrl,
        headers: await relayAuth.headers(config, fresh: true),
        nsec: key.nsec,
        kind: 30177,
        content: jsonEncode({
          'name': setup['name'],
          'picture': ?(picture == null ? null : canonicalAvatarUrl(picture)),
          'parallelism': 1,
          'respond_to': 'owner-only',
        }),
        tags: [
          ['d', pubkey],
          ['runtime', 'block.builderlab/builderlab'],
        ],
      );
    });
  }

  /// Removes only this owner's registration in [relay].
  Future<void> removePolicy(String relay, String pubkey) =>
      keys.withKeys((key) async {
        final config = RelayConfig(baseUrl: relay, nsec: key.nsec);
        await submitSignedEventOnce(
          wsUrl: config.wsUrl,
          headers: await relayAuth.headers(config, fresh: true),
          nsec: key.nsec,
          kind: 5,
          content: '',
          tags: [
            ['a', '30177:${key.public}:$pubkey'],
          ],
        );
      });

  /// Deletes an owned runtime only after its registration in [community] is
  /// deleted and a fresh relay read confirms its absence.
  Future<bool> deleteAgent({
    required String pubkey,
    required Community community,
    required bool Function() isCurrent,
    required Future<List<NostrEvent>> Function(NostrFilter) fetch,
  }) => run(() async {
    final subject = account.account?.subject;
    void check() {
      if (!isCurrent() || account.account?.subject != subject) {
        throw AgentFailure((l10n) => l10n.agentsErrorCommunityOrAccountChanged);
      }
    }

    if (!HostedEnvironment.supportsRelay(Uri.parse(community.relayUrl))) {
      throw AgentFailure((l10n) => l10n.agentsErrorRemoteUnsupported);
    }
    check();
    await ensureBinding();
    check();
    final scope = _storageScope;
    // Agents belong to the member who owns them (NIP-OA), not the community.
    final member = community.pubkey;
    if (member == null || owner != member) {
      throw AccountIdentityFailure.mismatch;
    }
    final agent = agents
        .where((row) => row['agent_pubkey'] == pubkey)
        .firstOrNull;
    final id = agent?['agent_id'];
    if (agent == null || id is! String || id.isEmpty) {
      throw AgentFailure((l10n) => l10n.agentsErrorAgentIdMissing);
    }
    // Block only the setup's own agent, or any agent while the setup's
    // identity is unknown, since it could be the one being deleted.
    final setupAgent = pending?['pubkey'];
    if (setupAgent == pubkey ||
        (setupAgent == null && pending?['registering'] == true)) {
      throw AgentFailure((l10n) => l10n.agentsErrorResumeBeforeDelete);
    }
    final prefs = await SharedPreferences.getInstance();
    check();
    final tombstones = prefs.getStringList('$scope:deleting')?.toSet() ?? {};
    tombstones.add(pubkey);
    if (!await prefs.setStringList('$scope:deleting', tombstones.toList())) {
      throw AgentFailure((l10n) => l10n.agentsErrorSaveDeletionIntent);
    }
    final retries = Map<String, dynamic>.from(
      jsonDecode(prefs.getString('$scope:delete-retries') ?? '{}') as Map,
    );
    // Instructions are private, and this retry journal is plain preferences;
    // a retry needs only the row's identity.
    retries[pubkey] = Map<String, dynamic>.from(agent)
      ..remove('agent_instructions');
    if (!await prefs.setString('$scope:delete-retries', jsonEncode(retries))) {
      throw AgentFailure((l10n) => l10n.agentsErrorSaveDeletionRetry);
    }
    check();
    await removePolicy(community.relayUrl, pubkey);
    _registrationsChanged();
    check();
    final remaining = await fetch(
      NostrFilter(
        kinds: const [30177],
        authors: [member],
        tags: {
          '#d': [pubkey],
        },
      ),
    );
    check();
    if (remaining.isNotEmpty) {
      throw AgentFailure((l10n) => l10n.agentsErrorRegistrationRemains);
    }
    final result = await account.post('/v3/beekeeper/delete-agent', {
      'agent_id': id,
    });
    check();
    _requireDeleted(result, (l10n) => l10n.agentsErrorDeletionNotConfirmed);
    final completed = {...deletedAgents, pubkey};
    if (!await prefs.setStringList('$scope:deleted', completed.toList())) {
      throw AgentFailure((l10n) => l10n.agentsErrorCleanupFailed);
    }
    deletedAgents = completed;
    final available =
        prefs.getStringList(_availabilityKey(member))?.toSet() ?? activeAgents;
    available.remove(pubkey);
    if (!await prefs.setStringList(
      _availabilityKey(member),
      available.toList(),
    )) {
      throw AgentFailure((l10n) => l10n.agentsErrorCleanupFailed);
    }
    retries.remove(pubkey);
    if (!await prefs.setString('$scope:delete-retries', jsonEncode(retries))) {
      throw AgentFailure((l10n) => l10n.agentsErrorCleanupFailed);
    }
    agents = agents.where((row) => row['agent_pubkey'] != pubkey).toList();
  });

  @override
  void dispose() {
    _disposed = true;
    account.subjectChanges.removeListener(_accountChanged);
    super.dispose();
  }
}

/// Signs the NIP-OA protocol preimage, not a Nostr event ID.
List<String> signOwnerAuthorization(nostr.Keys owner, String agent) {
  if (!RegExp(r'^[0-9a-f]{64}$').hasMatch(agent) || agent == owner.public) {
    throw StateError('Invalid agent key.');
  }
  final digest = sha256
      .convert(utf8.encode('nostr:agent-auth:$agent:'))
      .toString();
  return [
    'auth',
    owner.public,
    '',
    signSchnorrHex(secretKey: owner.secret, messageHex: digest),
  ];
}

/// Accepts the registry's numeric or `*_<suffix>` enum form, nothing else.
void requireStatus(Map<String, dynamic> result, String suffix, int numeric) {
  if (hasStatus(result, suffix, numeric)) return;
  final status = result['status'];
  throw StateError(
    'Builderlab did not confirm $suffix '
    '(${status is String || status is num ? status : 'missing status'}).',
  );
}

/// Whether [result] reports [suffix] in the registry's numeric or `*_<suffix>`
/// enum form.
bool hasStatus(Map<String, dynamic> result, String suffix, int numeric) {
  final status = result['status'];
  return status == numeric || (status is String && status.endsWith('_$suffix'));
}

/// A service-provided model and its supported reasoning effort values.
class RemoteAgentModel {
  const RemoteAgentModel({
    required this.id,
    required this.name,
    required this.efforts,
    this.recommendedEffort,
    this.purposes = const [],
    this.costTier,
    this.description,
    this.available = true,
  });
  final String id;
  final String name;
  final List<String> efforts;

  /// Set when the service recommends this model, at this effort, for new
  /// agents. Creation guidance only; it never replaces a saved choice.
  final String? recommendedEffort;

  /// What the model suits (`chat`, `code`, `analysis`, `fast`); empty when the
  /// catalog makes no claim.
  final List<String> purposes;

  /// `low`, `medium` or `high`, when the catalog says.
  final String? costTier;

  /// One sentence about the model, when the catalog has one.
  final String? description;

  /// False when the community's budget (or a health check) rules the model
  /// out right now. Catalogs without the field offer every model.
  final bool available;

  /// [recommended] is the catalog's optional `recommended_selection`; a
  /// malformed one, or one naming a pair this model lacks, is ignored.
  factory RemoteAgentModel.fromJson(dynamic value, {dynamic recommended}) {
    if (value is! Map ||
        value['id'] is! String ||
        (value['id'] as String).trim().isEmpty ||
        value['display_name'] is! String ||
        (value['display_name'] as String).trim().isEmpty ||
        value['supported_reasoning_efforts'] is! List) {
      throw StateError('Invalid model catalog.');
    }
    final efforts = value['supported_reasoning_efforts'] as List;
    if (efforts.isEmpty ||
        efforts.any((item) => item is! String || item.trim().isEmpty)) {
      throw StateError('Invalid model catalog.');
    }
    final id = value['id'] as String;
    final recommendedEffort =
        recommended is Map && recommended['model_id'] == id
        ? recommended['reasoning_effort']
        : null;
    return RemoteAgentModel(
      id: id,
      name: value['display_name'] as String,
      efforts: List<String>.from(efforts),
      recommendedEffort: efforts.contains(recommendedEffort)
          ? recommendedEffort as String
          : null,
      purposes: [
        if (value['purposes'] is List)
          for (final purpose in value['purposes'] as List)
            if (purpose is String && purpose.isNotEmpty) purpose,
      ],
      costTier: value['cost_tier'] is String && value['cost_tier'] != ''
          ? value['cost_tier'] as String
          : null,
      description:
          value['description'] is String &&
              (value['description'] as String).trim().isNotEmpty
          ? (value['description'] as String).trim()
          : null,
      available: value['available'] is bool ? value['available'] as bool : true,
    );
  }
}
