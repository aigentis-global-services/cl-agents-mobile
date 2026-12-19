import 'builderlab_account.dart';
import 'hosted_identity_service.dart';
import 'self_hosted_entry.dart';

/// The organization account's bound identity, which its relay admits and
/// nothing else. Null when the account has no binding yet: the tenant binds
/// the key of its first relay assertion.
Future<String?> organizationBoundPubkey(BuilderlabAccountClient account) async {
  final response = await account.currentIdentity();
  final identity = response['identity'];
  if (response['error'] != null) throw AccountFailure.invalidResponse;
  if (identity == null) return null;
  final pubkey = identity is Map ? identity['pubkey_hex'] : null;
  if (pubkey is! String || !RegExp(r'^[a-fA-F0-9]{64}$').hasMatch(pubkey)) {
    throw AccountFailure.invalidResponse;
  }
  return pubkey.toLowerCase();
}

/// Why [recoverOrganizationKey] could not ask for the organization's backups.
enum OrganizationRecoveryFailure {
  /// The step-up sign-in was cancelled or failed; nothing was asked.
  stepUpAbandoned,

  /// The tenant refused the stepped-up session (403 `step_up_required`), for
  /// example because more than five minutes passed. Only a new step-up helps.
  stepUpExpired,
}

/// The bound key from the organization's backups, for a member whose key is
/// not on this device: after signing out, or first use of this device. Null
/// when no openable backup holds that exact key.
///
/// The tenant opens backups only for a session from a fresh sign-in started
/// with `purpose=nsec_recovery`, used once within five minutes, so [stepUp]
/// runs that sign-in first, every call: a retry never reuses an earlier
/// step-up. Recoveries are rate limited, so none is sent without one.
Future<String?> recoverOrganizationKey(
  BuilderlabAccountClient account,
  String bound, {
  required Future<bool> Function() stepUp,
}) async {
  if (!await stepUp()) throw OrganizationRecoveryFailure.stepUpAbandoned;
  final Map<String, dynamic> recovered;
  try {
    recovered = await account.post('/v1/colmenis/nsec-backups/recovery', {});
  } on AccountFailure catch (error) {
    // A tenant without backups refuses definitively.
    if (error == AccountFailure.rejected) return null;
    if (error == AccountFailure.stepUpRequired) {
      throw OrganizationRecoveryFailure.stepUpExpired;
    }
    rethrow;
  }
  return openRecoveredBackups(recovered)?[bound]?.keys.nsec;
}

/// Whether this device holds no key of any account, so entering the
/// organization will need its backup recovered. Then the first sign-in asks
/// for the recovery step-up itself and the member logs in once. An unreadable
/// inventory answers false: a plain sign-in, with the step-up as fallback.
Future<bool> deviceNeedsOrganizationRecovery(SelfHostedEntry entry) async {
  final inventory = await entry.choices();
  return inventory.complete && inventory.choices.isEmpty;
}
