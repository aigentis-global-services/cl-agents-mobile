import '../storage/serial_queue.dart';

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'package:http/http.dart' as http;
import 'package:colmenis/shared/http/app_http_client.dart';

import '../storage/secure_storage.dart';

import 'hosted_environment.dart';
import 'bounded_http_response.dart';
import 'clock_hint.dart';
import '../relay/relay_session.dart';
import 'account_identity_store.dart';
import '../l10n/accept_language_client.dart';

/// Errors contain no response bodies, credentials, or recovered private keys.
/// Only [AccountFailure.signedOut] means "no session"; every other failure
/// leaves the account state unknown.
enum AccountFailure {
  signedOut,
  denied,
  accountSetupRequired,
  unavailable,
  invalidResponse,
  storage,

  /// Login completed for a different account than the stored session.
  differentAccount,

  /// The server definitively refused this request (400/404/409/422); sending
  /// it again unchanged cannot succeed.
  rejected,

  /// Backup recovery needs a fresh sign-in started with
  /// `purpose=nsec_recovery` (403 `step_up_required`). The session itself
  /// stays valid.
  stepUpRequired,
}

class BuilderlabAccount {
  const BuilderlabAccount({
    required this.subject,
    required this.expiresAt,
    this.email,
    this.needsAccountSetup = false,
    this.needsOrganization = false,
  });
  final bool needsAccountSetup;

  /// The account belongs to no organization and holds no community
  /// (`ACCOUNT_STATUS_NEEDS_ORGANIZATION`). Organizations are created on
  /// desktop or web; mobile only waits for an invitation to be accepted.
  final bool needsOrganization;
  final String subject;
  final String? email;
  final DateTime expiresAt;
}

/// Builderlab's CLI and NIP-FA adapter use the same server-side CLI credential.
/// This client uses the native header, never a browser cookie. Browser handoff
/// is deliberately a separate boundary: an app link is not an account session.
///
/// One session per device, scoped to its account subject. A login for another
/// subject is refused until the caller clears the session and every fact it
/// holds for the previous subject.
class BuilderlabAccountClient {
  /// [accountOrigin] defaults to the hosted account environment. An
  /// organization client uses its own trusted origin and session record.
  BuilderlabAccountClient({
    http.Client? httpClient,
    FlutterSecureStorage? storage,
    Uri? accountOrigin,
    this.onSessionChanged,
    DateTime Function() now = DateTime.now,
  }) : _now = now,
       // Accept-Language (D107.4); always the UI language (en while Spanish is off).
       _http = AcceptLanguageClient(httpClient ?? newAppHttpClient()),
       _storage = storage ?? defaultStorage,
       accountOrigin = accountOrigin ?? origin;

  /// Device-only: the session never syncs or restores onto another device.
  @visibleForTesting
  static const defaultStorage = accountSecureStorage;

  static final origin = HostedEnvironment.origin;
  final Uri accountOrigin;

  /// Receives the session credential each time one is adopted, and null when
  /// it is cleared or a restore finds no session. Only a trusted owner of
  /// [accountOrigin]'s session may set it, for example to share the session
  /// with the notification extension. A failed clear fails the operation that
  /// cleared, so a signed-out session is never left shared; a failed share of
  /// an adopted session is retried at the next adopt.
  final Future<void> Function(String? credential)? onSessionChanged;
  static const _prefix = '/api/goose';

  /// Remote-agent registry routes, shared with desktop.
  /// Safe request diagnostics: no headers, credentials, bodies or user data.
  ({String path, int status})? lastRejectedRequest;

  /// The path and stable `error.code` of the last 403, for callers that word
  /// a refusal by route. No bodies or user data.
  ({String path, String? code})? lastRefusal;

  /// The stable `error.reason` of the last 403, when it names one (for
  /// example `agent_creation`). Cleared with [lastRefusal] by callers.
  String? lastRefusalReason;

  /// The stable `error.code` of the last 400/404/409/422 rejection, when the
  /// body names one (for example `draft_expired`). No bodies or user data.
  String? lastRejectionCode;

  /// Runs [operation], giving it the clock hint of the last refusal (403) that
  /// its own requests to any account client received: how many minutes the
  /// local clock looked off from the server's `Date` when its headers arrived,
  /// when far enough to explain it. See [clockHintMinutes]. Requests made
  /// outside [operation] never supply it.
  static Future<T> observingRefusals<T>(
    Future<T> Function(int? Function() clockHint) operation,
  ) {
    final evidence = _RefusalEvidence();
    return runZoned(
      () => operation(() => evidence.clockHint),
      zoneValues: {_RefusalEvidence: evidence},
    );
  }

  // The local wall clock, compared with a refusal's `Date`.
  final DateTime Function() _now;

  /// Runs [operation] with its Builderlab requests naming [host] (a
  /// community host, no scheme) in `x-colmenis-community`. With
  /// [organizationId] (the Keycloak organization that owns the community) they
  /// also send `x-colmenis-organization`, which the server checks against the
  /// community. The organization is never sent without a community.
  static Future<T> inCommunity<T>(
    String host,
    Future<T> Function() operation, {
    String? organizationId,
  }) => runZoned(
    operation,
    zoneValues: {
      _communityHeaderKey: host,
      _organizationHeaderKey: organizationId,
    },
  );

  static const _communityHeaderKey = #colmenisCommunityHeader;
  static const _organizationHeaderKey = #colmenisOrganizationHeader;

  static const _beekeeperRoutes = {
    '/v3/beekeeper/list-agent-drafts',
    '/v3/beekeeper/update-agent-draft',
    '/v3/beekeeper/approve-agent-draft',
    '/v3/beekeeper/reject-agent-draft',
    '/v3/beekeeper/get-model-catalog',
    '/v3/beekeeper/register-agent',
    '/v3/beekeeper/update-agent',
    '/v3/beekeeper/delete-agent',
    '/v3/beekeeper/attest-agent',
    '/v3/beekeeper/list-agents',
  };

  /// Agent listings carry each agent's instructions (up to 20,000 characters
  /// apiece), so they get room for many full agents; every other route keeps
  /// the default bound.
  static int _responseLimit(String path) =>
      path == '/v3/beekeeper/list-agents' ||
          path == '/v3/beekeeper/list-agent-drafts'
      ? 4 * 1024 * 1024
      : 65536;

  /// Sessions are scoped per origin so staging never reads production state.
  late final _storageKey =
      'colmenis_hosted_session_${accountOrigin.host.replaceAll('.', '_')}_v1';
  final http.Client _http;
  final FlutterSecureStorage _storage;
  String? _credential;
  // The adopted credential while the notification extension lacks its copy.
  String? _unshared;
  bool _sharing = false;
  BuilderlabAccount? _account;
  // The session that last signed out, in memory only, so push-stop requests
  // already pending can still reach their relays for a short while.
  ({String credential, DateTime until})? _signedOut;
  final _queue = SerialQueue();
  // Session storage changes, kept apart from [_queue] so signing out never
  // waits behind a pending account request.
  final _storageQueue = SerialQueue();
  // Advances at each sign-out, so a request already in flight cannot adopt or
  // save a session afterwards.
  int _sessionEpoch = 0;

  /// How long after sign-out [pushStopAssertion] can still issue.
  static const pushStopWindow = Duration(minutes: 10);
  bool _disposed = false;

  /// Signed-out sessions not yet revoked with `v1/auth/logout`. Kept in
  /// secure storage so a sign-out the app never finished, for example
  /// because it was killed inside [pushStopWindow], is revoked at the next
  /// launch by [revokePendingSignOuts].
  late final _pendingLogoutKey =
      'colmenis_hosted_pending_logout_${accountOrigin.host.replaceAll('.', '_')}_v1';

  // Completed by [dispose], so a revocation waiting for the window stops.
  final _windowWaits = <Completer<void>>{};

  BuilderlabAccount? get account => _account;

  /// The signed-in subject, notifying when an account signs in, out or changes.
  ValueListenable<String?> get subjectChanges => _subject;
  final _subject = ValueNotifier<String?>(null);

  /// Changes whenever a verified session is adopted, including the same subject.
  /// Consumers can retry work refused before reauthentication or account setup.
  ValueListenable<int> get sessionChanges => _sessionGeneration;
  final _sessionGeneration = ValueNotifier<int>(0);

  /// A cold restore reveals the saved login that pending relay calls belong
  /// to. Only replacing that login or clearing it invalidates those calls.
  int get relayLogin => _relayLogin;
  int _relayLogin = 0;

  // A socket may reconnect after the first sign-in or a same-member refresh.
  // A sign-out breaks continuity even if that member signs back in.
  int _reconnectFrom = 0;
  bool canReconnectSince(int login) =>
      login >= _reconnectFrom && login < _relayLogin && _account != null;

  /// Runs operations one at a time in call order, so a callback exchange that
  /// arrives during startup restore waits instead of failing.
  Future<T> _serial<T>(Future<T> Function() operation) {
    final result = _queue.run(() {
      if (_disposed) throw AccountFailure.unavailable;
      return operation();
    });
    return result;
  }

  /// Locally retained account for recording offline edits only. This does not
  /// authorize network requests; those still require a verified session.
  Future<String?> retainedSubject() async {
    if (_disposed) throw AccountFailure.unavailable;
    final current = account;
    if (current != null) return current.subject;
    // Local edits must not queue behind a network restore that may be offline.
    final generation = _sessionGeneration.value;
    final record = await _readRecord();
    if (_disposed) throw AccountFailure.unavailable;
    if (generation != _sessionGeneration.value) return retainedSubject();
    return record?.subject;
  }

  /// Concurrent callers share one restore, so a second one cannot replace the
  /// account the first adopted while its callers still hold that session.
  Future<BuilderlabAccount?> restore() =>
      _restoring ??= _restore().whenComplete(() => _restoring = null);
  Future<BuilderlabAccount?>? _restoring;
  Future<BuilderlabAccount?> _restore() => _serial(() async {
    // Read behind any sign-out still clearing, so this never adopts the
    // session it is deleting.
    final (epoch, record) = await _storageQueue.run(
      () async => (_sessionEpoch, await _readRecord()),
    );
    if (record == null) {
      // Retries a removal that failed after an earlier sign-out.
      await _unshare();
      return null;
    }
    try {
      final verified = await _verify(record.credential);
      // Signed out while the check was pending.
      if (epoch != _sessionEpoch) return null;
      if (verified.subject != record.subject) {
        throw AccountFailure.invalidResponse;
      }
      return _adopt(record.credential, verified);
    } on AccountFailure catch (failure) {
      if (failure == AccountFailure.signedOut) {
        await _clearSince(epoch);
        return null;
      }
      rethrow;
    }
  });

  /// Receives a one-use code only from a validated browser callback. PKCE is
  /// verified by Builderlab; state and callback origin are checked by the caller.
  /// [isCurrent] is checked just before the session is saved, so a caller can
  /// abandon an exchange without it later replacing a newer session.
  Future<BuilderlabAccount> exchange({
    required String code,
    required String verifier,
    bool Function()? isCurrent,
  }) {
    // Taken at the call, so an exchange queued before a sign-out can never
    // sign back in after it.
    final epoch = _sessionEpoch;
    return _serial(() async {
      if (epoch != _sessionEpoch) throw AccountFailure.unavailable;
      if (code.isEmpty ||
          !RegExp(r'^[A-Za-z0-9._~-]{43,128}$').hasMatch(verifier)) {
        throw AccountFailure.invalidResponse;
      }
      final stored = await _readRecord();
      final result = await _request(
        '/v1/auth/login/exchange',
        body: {'code': code, 'code_verifier': verifier},
      );
      final credential = result['session_credential'];
      if (credential is! String ||
          credential.isEmpty ||
          credential.length > 512) {
        throw AccountFailure.invalidResponse;
      }
      final verified = await _verify(credential);
      if (DateTime.tryParse(
            result['expires_at'] is String
                ? result['expires_at'] as String
                : '',
          ) !=
          verified.expiresAt) {
        throw AccountFailure.invalidResponse;
      }
      if (stored != null && stored.subject != verified.subject) {
        throw AccountFailure.differentAccount;
      }
      final record = jsonEncode({
        'origin': accountOrigin.toString(),
        'credential': credential,
        'subject': verified.subject,
        'expires_at': verified.expiresAt.toIso8601String(),
      });
      // Saved and adopted as one storage change, so a sign-out lands wholly
      // before or after it.
      return _storageQueue.run(() async {
        if (_disposed ||
            epoch != _sessionEpoch ||
            (isCurrent != null && !isCurrent())) {
          throw AccountFailure.unavailable;
        }
        try {
          await _storage.write(key: _storageKey, value: record);
          if (await _storage.read(key: _storageKey) != record) {
            throw AccountFailure.storage;
          }
        } catch (_) {
          throw AccountFailure.storage;
        }
        return _adopt(credential, verified, reauthenticated: true);
      });
    });
  }

  /// An unreadable record is a storage failure, never an absent session: its
  /// subject is unknown, so only an explicit [clearLocalSession] may drop it.
  Future<({String credential, String subject})?> _readRecord() async {
    final String? saved;
    try {
      saved = await _storage.read(key: _storageKey);
    } catch (_) {
      throw AccountFailure.storage;
    }
    if (saved == null) return null;
    try {
      final value = jsonDecode(saved);
      if (value is Map<String, dynamic> &&
          value['origin'] == accountOrigin.toString() &&
          value['credential'] is String &&
          value['subject'] is String) {
        return (
          credential: value['credential'] as String,
          subject: value['subject'] as String,
        );
      }
    } on FormatException {
      // Falls through to the storage failure below.
    }
    throw AccountFailure.storage;
  }

  BuilderlabAccount _adopt(
    String credential,
    BuilderlabAccount verified, {
    bool reauthenticated = false,
  }) {
    if (_disposed) throw AccountFailure.unavailable;
    final changed =
        reauthenticated ||
        _credential != credential ||
        _account?.needsAccountSetup != verified.needsAccountSetup;
    if (reauthenticated || (_credential != null && _credential != credential)) {
      _relayLogin++;
      if (_account != null && _account!.subject != verified.subject) {
        _reconnectFrom = _relayLogin;
      }
    }
    _credential = credential;
    // Assigned before notifying, so subject listeners see the new account.
    _account = verified;
    _subject.value = verified.subject;
    if (changed) _sessionGeneration.value++;
    _unshared = credential;
    _share();
    return verified;
  }

  /// Shares the adopted credential with the notification extension. Sharing is
  /// push enrichment and must never gate sign-in, so a failure is retried by
  /// the next account request instead of being thrown.
  void _share() {
    final share = onSessionChanged;
    final credential = _unshared;
    if (share == null || credential == null || _sharing) return;
    _sharing = true;
    unawaited(
      share(credential)
          .then((_) {
            if (_unshared == credential) _unshared = null;
          })
          .catchError(
            (Object error) => debugPrint('Session share failed: $error'),
          )
          .whenComplete(() {
            _sharing = false;
            // A newer credential adopted while this write was in flight still needs sharing.
            final pending = _unshared;
            if (pending != null && pending != credential) _share();
          }),
    );
  }

  Future<BuilderlabAccount> _verify(String credential) async {
    final result = await _request('/v1/auth/me', credential: credential);
    final subject = result['subject'];
    final expiry = result['expires_at'];
    final parsed = expiry is String ? DateTime.tryParse(expiry) : null;
    if (subject is! String || subject.isEmpty || parsed == null) {
      throw AccountFailure.invalidResponse;
    }
    if (!parsed.isAfter(DateTime.now().toUtc())) throw AccountFailure.signedOut;
    final status = result['account_status'];
    final needsSetup = status == 'ACCOUNT_STATUS_NEEDS_DETAILS';
    return BuilderlabAccount(
      subject: subject,
      email: result['email'] is String ? result['email'] as String : null,
      expiresAt: parsed,
      needsAccountSetup: needsSetup,
      needsOrganization: status == 'ACCOUNT_STATUS_NEEDS_ORGANIZATION',
    );
  }

  /// Saves the person's explicit language choice (`es` or `en`) to the
  /// account, `POST v1/auth/locale` (localization ADR D107.2). Does nothing
  /// without a session and never fails: the choice already applies on this
  /// device, and the next explicit choice retries.
  Future<void> saveLocale(String locale) => _serial(() async {
    final credential = _credential;
    if (credential == null) return;
    try {
      await _request(
        '/v1/auth/locale',
        credential: credential,
        body: {'locale': locale},
      );
    } catch (_) {
      // Silent by design.
    }
  });

  /// Public identity metadata only. Private-key recovery belongs to the identity
  /// storage owner, which must derive and verify the key before any persistence.
  Future<Map<String, dynamic>> currentIdentity() =>
      post('/v1/colmenis/nostr-identities/current', {});

  /// Saves a successfully admitted destination to the same account, even if
  /// another session operation was queued before this request runs.
  Future<void> rememberCommunity(
    String relay, {
    required String expectedSubject,
  }) async {
    final result = await _post('/v1/colmenis/known-communities/add', {
      'community_url': relay,
    }, expectedSubject: expectedSubject);
    if (result['error'] != null) throw AccountFailure.rejected;
  }

  /// Edits only the account's saved destination list; relay membership and
  /// credentials are unchanged. Both operations are idempotent.
  Future<void> updateKnownCommunity(
    String relay, {
    required bool removed,
    required String expectedSubject,
  }) async {
    final result = await post(
      '/v1/colmenis/known-communities/${removed ? 'remove' : 'add'}',
      {'community_url': relay},
      expectedSubject: expectedSubject,
    );
    if (result['error'] != null) throw AccountFailure.rejected;
  }

  /// Authenticated JSON POST to a Colmenis account route on the fixed origin. The
  /// credential never leaves this client. A 401 clears the stored session only
  /// when the session check also rejects it; otherwise it is [AccountFailure.denied].
  Future<Map<String, dynamic>> post(
    String path,
    Map<String, dynamic> body, {
    String? expectedSubject,
  }) => _post(path, body, expectedSubject: expectedSubject);

  Future<Map<String, dynamic>> _post(
    String path,
    Map<String, dynamic> body, {
    String? signingKey,
    String? expectedSubject,
  }) {
    if (!RegExp(r'^/v1/colmenis(/[a-z0-9_-]+)+$').hasMatch(path) &&
        !_beekeeperRoutes.contains(path)) {
      throw ArgumentError.value(
        path,
        'path',
        'not an allowed Builderlab route',
      );
    }
    // A restore or sign-in ahead of this request may replace the credential,
    // even for the same subject. Relay identity lookups and assertions are
    // bound to the login that was current when they were requested.
    final requestedLogin =
        path == '/v1/colmenis/nostr-identities/current' ||
            path == '/v1/colmenis/identity/assertions'
        ? relayLogin
        : null;
    return _serial(() async {
      final epoch = _sessionEpoch;
      final credential = _credential;
      if (credential == null) throw AccountFailure.signedOut;
      if (requestedLogin != null && requestedLogin != relayLogin) {
        throw AccountFailure.denied;
      }
      _share();
      if (expectedSubject != null && _account?.subject != expectedSubject) {
        throw AccountFailure.denied;
      }
      try {
        return await _request(
          path,
          credential: credential,
          body: body,
          signingKey: signingKey,
        );
      } on AccountFailure catch (failure) {
        if (failure == AccountFailure.denied &&
            _account?.needsAccountSetup == true) {
          throw AccountFailure.accountSetupRequired;
        }
        if (failure != AccountFailure.signedOut) rethrow;
      }
      // Routes also answer 401 for authorization failures, so only a rejected
      // session check ends the session.
      try {
        await _verify(credential);
      } on AccountFailure catch (failure) {
        if (failure == AccountFailure.signedOut) await _clearSince(epoch);
        rethrow;
      }
      throw AccountFailure.denied;
    });
  }

  /// Proves the saved key. The issuer may establish its first account binding;
  /// conflicting or retired bindings are refused atomically by the backend.
  Future<Map<String, dynamic>> relayAssertion(
    String relay,
    String nsec, {
    required String expectedSubject,
  }) => _post(
    '/v1/colmenis/identity/assertions',
    {
      'relay_url': relay,
      'nostr_pubkey': AccountIdentityStore.publicKeyForNsec(nsec),
    },
    signingKey: nsec,
    expectedSubject: expectedSubject,
  );

  /// A relay assertion from the session that signed out within
  /// [pushStopWindow], for a push-stop request only. That session is never
  /// stored, shared or used for anything else, so it cannot sign back in.
  Future<Map<String, dynamic>> pushStopAssertion(String relay, String nsec) =>
      _serial(() async {
        final signedOut = _signedOut;
        if (signedOut == null || !DateTime.now().isBefore(signedOut.until)) {
          _signedOut = null;
          throw AccountFailure.signedOut;
        }
        final pubkey = AccountIdentityStore.publicKeyForNsec(nsec);
        // Never creates a binding: the key must already belong to the account.
        final current = await _request(
          '/v1/colmenis/nostr-identities/current',
          credential: signedOut.credential,
          body: {},
        );
        final identity = current['identity'];
        if (identity is! Map || identity['pubkey_hex'] != pubkey) {
          throw AccountFailure.denied;
        }
        return _request(
          '/v1/colmenis/identity/assertions',
          credential: signedOut.credential,
          body: {'relay_url': relay, 'nostr_pubkey': pubkey},
          signingKey: nsec,
        );
      });

  /// Runs at once, without waiting for pending account requests; none of them
  /// can adopt or save a session after it.
  Future<void> clearLocalSession() {
    if (_disposed) return Future.error(AccountFailure.unavailable);
    _sessionEpoch++;
    return _storageQueue.run(_clear);
  }

  /// Ends a session a request found rejected, unless a sign-out already did.
  Future<void> _clearSince(int epoch) => _storageQueue.run(() async {
    if (epoch == _sessionEpoch) await _clear();
  });
  Future<void> _clear() async {
    // A session saved but not yet restored (an offline launch) still backs
    // the push stops that follow, so read it before deleting it.
    var signedOut = _credential;
    if (signedOut == null) {
      try {
        signedOut = (await _readRecord())?.credential;
      } on AccountFailure {
        // Unreadable: there is no credential to keep.
      }
    }
    // Nothing may share the credential again while it is being removed.
    _unshared = null;
    // Attempt both removals so one failure never leaves the other copy live.
    var failed = false;
    try {
      await _storage.delete(key: _storageKey);
    } catch (_) {
      failed = true;
    }
    try {
      await _unshare();
    } on AccountFailure {
      failed = true;
    }
    if (failed) {
      // The record may already be gone, so an unrestored session's credential
      // must survive for the retry's push stops.
      if (_credential == null && signedOut != null) {
        _signedOut = (
          credential: signedOut,
          until: DateTime.now().add(pushStopWindow),
        );
      }
      // The account stays signed in, so the extension gets its copy back.
      _unshared = _credential;
      _share();
      throw AccountFailure.storage;
    }
    if (signedOut != null) {
      _signedOut = (
        credential: signedOut,
        until: DateTime.now().add(pushStopWindow),
      );
      await _rememberPendingLogout(signedOut);
    }
    _credential = null;
    _unshared = null;
    _account = null;
    _reconnectFrom = ++_relayLogin;
    if (!_disposed) {
      _subject.value = null;
      _sessionGeneration.value++;
    }
  }

  /// Ends the session that last signed out with `v1/auth/logout`, once
  /// [pushStopsDone] completes or [pushStopWindow] closes, whichever comes
  /// first; at once without [pushStopsDone]. Push stops cannot use it
  /// afterwards. A request that fails leaves it to [revokePendingSignOuts].
  Future<void> revokeSignedOutSession({Future<void>? pushStopsDone}) async {
    final signedOut = _signedOut;
    if (signedOut == null || _disposed) return;
    // One revocation per session, however many sign-outs ask for it.
    if (!_revoking.add(signedOut.credential)) return;
    try {
      await _revokeAfterPushStops(signedOut, pushStopsDone);
    } finally {
      _revoking.remove(signedOut.credential);
    }
  }

  final _revoking = <String>{};

  Future<void> _revokeAfterPushStops(
    ({String credential, DateTime until}) signedOut,
    Future<void>? pushStopsDone,
  ) async {
    final remaining = signedOut.until.difference(DateTime.now());
    if (pushStopsDone != null && remaining > Duration.zero) {
      final windowClosed = Completer<void>();
      _windowWaits.add(windowClosed);
      final timer = Timer(remaining, () {
        if (!windowClosed.isCompleted) windowClosed.complete();
      });
      try {
        await Future.any([
          pushStopsDone.then<void>((_) {}, onError: (Object _) {}),
          windowClosed.future,
        ]);
      } finally {
        timer.cancel();
        _windowWaits.remove(windowClosed);
      }
    }
    if (_disposed) return;
    if (_signedOut?.credential == signedOut.credential) _signedOut = null;
    await _logout(signedOut.credential);
  }

  /// Revokes the sessions whose sign-out the app never finished. Call once
  /// at launch; a session still serving push stops in this run is skipped.
  Future<void> revokePendingSignOuts() async {
    if (_disposed) return;
    final List<String> pending;
    try {
      pending = await _storageQueue.run(_readPendingLogouts);
    } catch (_) {
      return;
    }
    for (final credential in pending) {
      if (_disposed) return;
      if (credential == _signedOut?.credential) continue;
      await _logout(credential);
    }
  }

  /// `POST v1/auth/logout` for [credential], with no body. Any answer but an
  /// error means the server no longer holds it (204, or a redirect); so does
  /// 401. Otherwise it stays pending for the next launch.
  Future<void> _logout(String credential) async {
    if (_disposed) return;
    var revoked = false;
    try {
      final request =
          http.Request(
              'POST',
              accountOrigin.replace(path: '$_prefix/v1/auth/logout'),
            )
            ..followRedirects = false
            ..headers['X-BB-Session-Credential'] = credential;
      final response = await _http
          .send(request)
          .timeout(const Duration(seconds: 30));
      await response.stream.drain<void>();
      revoked = response.statusCode < 400 || response.statusCode == 401;
    } catch (_) {
      // Offline or unavailable: retried at the next launch.
    }
    if (revoked) await _forgetPendingLogout(credential);
  }

  Future<List<String>> _readPendingLogouts() async {
    final saved = await _storage.read(key: _pendingLogoutKey);
    if (saved == null) return [];
    final value = jsonDecode(saved);
    return value is List ? value.whereType<String>().toList() : [];
  }

  /// Best effort: a session left unrecorded still expires on its own.
  Future<void> _rememberPendingLogout(String credential) async {
    try {
      final pending = await _readPendingLogouts();
      if (pending.contains(credential)) return;
      await _storage.write(
        key: _pendingLogoutKey,
        value: jsonEncode([...pending, credential]),
      );
    } catch (_) {
      // Unrecorded: only this run's revocation ends it early.
    }
  }

  Future<void> _forgetPendingLogout(String credential) => _storageQueue.run(
    () async {
      try {
        final rest = (await _readPendingLogouts())
            .where((pending) => pending != credential)
            .toList();
        if (rest.isEmpty) {
          await _storage.delete(key: _pendingLogoutKey);
        } else {
          await _storage.write(key: _pendingLogoutKey, value: jsonEncode(rest));
        }
      } catch (_) {
        // A second revocation at the next launch is harmless.
      }
    },
  );

  Future<void> _unshare() async {
    final share = onSessionChanged;
    if (share == null) return;
    try {
      await share(null);
    } catch (_) {
      throw AccountFailure.storage;
    }
  }

  Future<Map<String, dynamic>> _request(
    String path, {
    String? credential,
    Map<String, dynamic>? body,
    String? signingKey,
  }) async {
    try {
      final request =
          http.Request(
              body == null ? 'GET' : 'POST',
              accountOrigin.replace(path: '$_prefix$path'),
            )
            ..followRedirects = false
            ..headers['Accept'] = 'application/json';
      if (credential != null) {
        request.headers['X-BB-Session-Credential'] = credential;
      }
      if (body != null) {
        request.headers['Content-Type'] = 'application/json';
        request.headers['Origin'] = accountOrigin.toString();
        final community = Zone.current[_communityHeaderKey];
        if (community is String && community.isNotEmpty) {
          request.headers['x-colmenis-community'] = community;
          final organization = Zone.current[_organizationHeaderKey];
          if (organization is String && organization.isNotEmpty) {
            request.headers['x-colmenis-organization'] = organization;
          }
        }
        request.body = jsonEncode(body);
        if (signingKey != null) {
          request.headers['Authorization'] = buildNip98AuthHeader(
            method: 'POST',
            url: request.url.toString(),
            bodyBytes: request.bodyBytes,
            nsec: signingKey,
          );
        }
      }
      var refused = false;
      final http.Response response;
      try {
        response = await boundedHttpResponse(
          _http,
          request,
          maxBytes: _responseLimit(path),
          onHeaders: (headers) {
            if (headers.statusCode != 403) return;
            refused = true;
            final evidence = Zone.current[_RefusalEvidence];
            if (evidence is _RefusalEvidence) {
              evidence.clockHint = clockHintMinutes(
                headers.headers['date'],
                _now(),
              );
            }
          },
        );
      } catch (_) {
        // The status is the answer; a lost or oversized body does not change it.
        if (refused) throw AccountFailure.denied;
        rethrow;
      }
      if (kDebugMode && response.statusCode >= 400) {
        debugPrint(
          'Builderlab ${accountOrigin.host} ${request.method} $path: HTTP ${response.statusCode} contentType=${response.headers['content-type']?.split(';').first}',
        );
      }
      if (response.statusCode == 401) throw AccountFailure.signedOut;
      if (response.statusCode == 403) {
        lastRefusal = (path: path, code: _refusalCode(response));
        lastRefusalReason = _errorField(response, 'reason');
        throw _refusalCode(response) == 'step_up_required'
            ? AccountFailure.stepUpRequired
            : AccountFailure.denied;
      }
      if (const {400, 404, 409, 422}.contains(response.statusCode)) {
        lastRejectedRequest = (path: path, status: response.statusCode);
        lastRejectionCode = _refusalCode(response);
        throw AccountFailure.rejected;
      }
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw AccountFailure.unavailable;
      }
      final value = jsonDecode(utf8.decode(response.bodyBytes));
      if (value is! Map<String, dynamic>) throw AccountFailure.invalidResponse;
      return value;
    } on AccountFailure {
      rethrow;
    } on FormatException {
      throw AccountFailure.invalidResponse;
    } catch (_) {
      throw AccountFailure.unavailable;
    }
  }

  /// A 403 body's `error.code`, or null when it has none. Never logged: only
  /// the stable code is compared.
  static String? _refusalCode(http.Response response) =>
      _errorField(response, 'code');

  /// A string field of the error envelope, or null. Never logged.
  static String? _errorField(http.Response response, String field) {
    try {
      final value = jsonDecode(utf8.decode(response.bodyBytes));
      final error = value is Map ? value['error'] : null;
      final text = error is Map ? error[field] : null;
      return text is String ? text : null;
    } catch (_) {
      return null;
    }
  }

  void dispose() {
    _disposed = true;
    for (final wait in _windowWaits) {
      if (!wait.isCompleted) wait.complete();
    }
    _credential = null;
    _signedOut = null;
    _account = null;
    _subject.dispose();
    _sessionGeneration.dispose();
    _http.close();
  }
}

/// What [BuilderlabAccountClient.observingRefusals] collects for one operation.
class _RefusalEvidence {
  int? clockHint;
}
