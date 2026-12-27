import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import '../push/push_lease_revocation_outbox.dart';

import '../relay/relay_provider.dart';
import '../relay/relay_session.dart';
import 'browser_auth.dart';
import 'builderlab_account.dart';
import 'hosted_relay_auth.dart';

enum OrganizationSessionStatus { checking, signedOut, signingIn, signedIn }

/// Browser sign-in to the build's organization account. A completed sign-in
/// reconnects the relay so its next upgrade carries a fresh assertion. Null
/// unless this build configures an organization.
final organizationSignInProvider = Provider<OrganizationSignIn?>((ref) {
  final account = ref.watch(organizationAccountProvider);
  if (account == null) return null;
  final signIn = OrganizationSignIn(
    account: account,
    browser: BrowserAuth(origin: account.accountOrigin),
    // Only the organization's relay needs a fresh assertion.
    reconnect: () async {
      final config = ref.read(relayConfigProvider);
      if (ref.read(hostedRelayAuthProvider).organizationProtects(config)) {
        await ref.read(relaySessionProvider.notifier).reconnect();
      }
    },
    pushStopsSettled: () =>
        ref.read(colmenisPushLeaseRevocationOutboxProvider).whenSettled(),
  );
  ref.onDispose(signIn.dispose);
  unawaited(signIn.initialize());
  return signIn;
});

class OrganizationSignIn extends ChangeNotifier {
  OrganizationSignIn({
    required this.account,
    required this.browser,
    required this.reconnect,
    this.pushStopsSettled,
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  final BuilderlabAccountClient account;
  final BrowserAuth browser;
  final Future<void> Function() reconnect;

  /// Completes once no push stop still needs the session that signed out.
  /// Without it, an ended session is revoked at once.
  final Future<void> Function()? pushStopsSettled;
  final DateTime Function() _now;

  /// BuilderLab honors a recovery for five minutes after the step-up sign-in.
  /// Using four leaves room for the exchange and the recovery request.
  static const _allowanceLifetime = Duration(minutes: 4);

  /// Whether the attempt in flight was started with `purpose=nsec_recovery`.
  bool _attemptCarriesStepUp = false;

  /// When the saved session's one recovery allowance, if it has one, stops
  /// being trusted. Cleared once spent, and by anything that replaces or ends
  /// the session.
  DateTime? _allowanceUntil;

  OrganizationSessionStatus status = OrganizationSessionStatus.checking;

  /// The last sign-in or session-check failure, cleared by the next attempt.
  Object? failure;

  /// [failure] as a short code shown with the failure message, so a reported
  /// screenshot names the step that failed.
  String? get failureCode => switch (failure) {
    null => null,
    final BrowserAuthFailure f => 'browser-${f.name}',
    final AccountFailure f => 'account-${f.name}',
    final f => throw StateError('Unexpected sign-in failure: $f'),
  };

  final _subscriptions = <StreamSubscription<Object>>[];

  /// Advanced by every start or cancel, so an exchange from an abandoned
  /// attempt can never change the state of a newer one.
  int _attempt = 0;
  bool _initialized = false;
  bool _disposed = false;

  /// The pending [stepUpForRecovery], answered by its own attempt's outcome.
  /// Any newer attempt, cancel, sign-out or dispose answers false.
  Completer<bool>? _stepUp;

  int _nextAttempt() {
    _settleStepUp(false);
    return ++_attempt;
  }

  void _settleStepUp(bool steppedUp) {
    final pending = _stepUp;
    _stepUp = null;
    if (pending != null && !pending.isCompleted) pending.complete(steppedUp);
  }

  /// A sign-out whose session is still saved. Until it is cleared, the
  /// session counts as signed out and the next sign-in clears it first, so a
  /// retired credential is never reused.
  bool _retiring = false;

  Future<void> initialize() async {
    if (_initialized || _disposed) return;
    _initialized = true;
    account.subjectChanges.addListener(_onSubject);
    _subscriptions
      ..add(browser.codes.listen((code) => unawaited(_exchange(code))))
      ..add(browser.failures.listen(_onBrowserFailure));
    // A sign-in or sign-out started meanwhile owns the status.
    final attempt = _attempt;
    await browser.initialize();
    try {
      if (account.account == null) await account.restore();
      if (attempt != _attempt) return;
      _set(_currentStatus());
    } on AccountFailure catch (error) {
      if (attempt != _attempt) return;
      // Unknown, for example offline. Relay connection retries the restore.
      // An unreadable record is kept so the next sign-in can replace it.
      if (error == AccountFailure.storage) failure = error;
      _set(OrganizationSessionStatus.signedOut);
    }
  }

  /// With [forRecovery], the sign-in is started with `purpose=nsec_recovery`,
  /// so its session already holds the one recovery allowance and
  /// [stepUpForRecovery] needs no second login. For a device without the
  /// account's key, where recovery is expected.
  Future<void> signIn({bool forRecovery = false}) =>
      // An unreadable saved session blocks every exchange, and its subject is
      // unknown. Signing in again explicitly replaces only that session.
      _begin(
        clear:
            _retiring ||
            (failure == AccountFailure.storage && account.account == null),
        forRecovery: forRecovery,
      );

  /// Drops only the organization session and signs in again, for an account
  /// the relay refuses for this key. The hosted account is untouched.
  Future<void> changeAccount() => _begin(clear: true);

  Future<void> _begin({required bool clear, bool forRecovery = false}) async {
    if (_disposed || status == OrganizationSessionStatus.signingIn) return;
    // Busy before any await, so a second tap cannot start another attempt.
    final attempt = _nextAttempt();
    _attemptCarriesStepUp = forRecovery;
    failure = null;
    _set(OrganizationSessionStatus.signingIn);
    if (clear) {
      try {
        await account.clearLocalSession();
      } on AccountFailure catch (error) {
        if (attempt != _attempt) return;
        failure = error;
        _set(_currentStatus());
        return;
      }
      _retiring = false;
      _revokeEndedSession();
      if (_disposed || attempt != _attempt) return;
    }
    try {
      await browser.start(const {
        'purpose': 'organization',
      }, purpose: forRecovery ? BrowserAuthPurpose.nsecRecovery : null);
    } on BrowserAuthFailure catch (error) {
      if (attempt != _attempt) return;
      failure = error;
      _set(_currentStatus());
    }
  }

  /// Signs the member in afresh with `purpose=nsec_recovery`, so the new
  /// session may recover the organization's backups once within five
  /// minutes. True once that session is saved; false when there is no
  /// signed-in member, or the sign-in is cancelled, fails, or completes as
  /// another account (whose session is never saved). The member's current
  /// session is kept until the new one replaces it. Each recovery needs its
  /// own step-up: a retry calls this again.
  ///
  /// When the saved session came from a sign-in that already carried the
  /// purpose, within the allowance's lifetime and not yet used, that sign-in
  /// is the step-up: this returns true and spends it, so the next call logs
  /// in again.
  Future<bool> stepUpForRecovery() async {
    if (_disposed ||
        _retiring ||
        account.account == null ||
        status == OrganizationSessionStatus.signingIn) {
      return false;
    }
    final until = _allowanceUntil;
    _allowanceUntil = null;
    if (until != null && _now().isBefore(until)) return true;
    final attempt = _nextAttempt();
    _attemptCarriesStepUp = false;
    final steppedUp = _stepUp = Completer<bool>();
    failure = null;
    _set(OrganizationSessionStatus.signingIn);
    try {
      await browser.start(const {}, purpose: BrowserAuthPurpose.nsecRecovery);
    } on BrowserAuthFailure catch (error) {
      if (attempt == _attempt) {
        failure = error;
        _set(_currentStatus());
        _settleStepUp(false);
      }
    }
    return steppedUp.future;
  }

  /// Ends the organization session, so the next sign-in goes through single
  /// sign-on again.
  Future<void> signOut() async {
    if (_disposed) return;
    final attempt = _nextAttempt();
    _allowanceUntil = null;
    failure = null;
    _set(OrganizationSessionStatus.checking);
    try {
      await account.clearLocalSession();
      _retiring = false;
      _revokeEndedSession();
    } on AccountFailure catch (error) {
      _retiring = true;
      if (attempt != _attempt) return;
      failure = error;
    }
    if (attempt != _attempt) return;
    _set(_currentStatus());
  }

  /// Revokes the session just cleared on the server once the push stops
  /// that follow a sign-out no longer need it. Never delays the caller.
  void _revokeEndedSession() => unawaited(
    account.revokeSignedOutSession(pushStopsDone: pushStopsSettled?.call()),
  );

  Future<void> cancel() async {
    _nextAttempt();
    try {
      await browser.cancel();
    } on BrowserAuthFailure catch (error) {
      failure = error;
    } finally {
      _set(_currentStatus());
    }
  }

  Future<void> _exchange(BrowserAuthCode code) async {
    final attempt = _attempt;
    try {
      await account.exchange(
        code: code.code,
        verifier: code.verifier,
        // A cancelled attempt must never save its account.
        isCurrent: () => !_disposed && attempt == _attempt,
      );
    } on AccountFailure catch (error) {
      if (attempt != _attempt) return;
      failure = error;
      _set(_currentStatus());
      _settleStepUp(false);
      return;
    }
    if (_disposed || attempt != _attempt) return;
    failure = null;
    try {
      await browser.clearIntent();
    } on BrowserAuthFailure catch (error) {
      // The session is saved; a leftover intent must not keep sign-in busy.
      failure = error;
    }
    if (_disposed || attempt != _attempt) return;
    // Only this sign-in's session holds an allowance, and only when it asked
    // for one. A step-up spends its own, in the recovery that follows.
    _allowanceUntil = _attemptCarriesStepUp
        ? _now().add(_allowanceLifetime)
        : null;
    _attemptCarriesStepUp = false;
    _set(OrganizationSessionStatus.signedIn);
    // Recovery must not wait for the relay to reconnect.
    _settleStepUp(true);
    await reconnect();
  }

  void _onBrowserFailure(BrowserAuthFailure error) {
    if (status != OrganizationSessionStatus.signingIn) return;
    failure = error == BrowserAuthFailure.cancelled ? null : error;
    _set(_currentStatus());
    _settleStepUp(false);
  }

  void _onSubject() {
    if (status == OrganizationSessionStatus.signingIn ||
        status == OrganizationSessionStatus.checking) {
      return;
    }
    if (account.account != null) failure = null;
    _set(_currentStatus());
  }

  OrganizationSessionStatus _currentStatus() =>
      account.account == null || _retiring
      ? OrganizationSessionStatus.signedOut
      : OrganizationSessionStatus.signedIn;

  void _set(OrganizationSessionStatus next) {
    if (_disposed) return;
    status = next;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _settleStepUp(false);
    account.subjectChanges.removeListener(_onSubject);
    for (final subscription in _subscriptions) {
      unawaited(subscription.cancel());
    }
    unawaited(browser.dispose());
    super.dispose();
  }
}

/// The relay's refusal for this community and key, if any.
AccountFailure? organizationRelayFailure(
  HostedRelayAuth auth,
  RelayConfig config,
) =>
    auth.failedRelay == config.baseUrl &&
        auth.failedPubkey == pubkeyFromNsec(config.nsec)
    ? auth.failure
    : null;

/// Whether the organization sign-in banner offers an action for [config]. The
/// community switcher closes early on this so the banner is reachable.
bool organizationSignInPromptVisible(
  OrganizationSignIn? signIn,
  HostedRelayAuth auth,
  RelayConfig config,
) {
  if (signIn == null || !auth.organizationProtects(config)) return false;
  return switch (signIn.status) {
    OrganizationSessionStatus.checking => false,
    OrganizationSessionStatus.signingIn ||
    OrganizationSessionStatus.signedOut => true,
    OrganizationSessionStatus.signedIn => switch (organizationRelayFailure(
      auth,
      config,
    )) {
      null || AccountFailure.signedOut || AccountFailure.unavailable => false,
      _ => true,
    },
  };
}
