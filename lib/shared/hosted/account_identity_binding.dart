import 'package:colmenis/shared/crypto/event_signing.dart';

import '../deeplink/deep_link.dart';
import 'account_identity_store.dart';
import 'builderlab_account.dart';

const _challengeFields = [
  'challenge_id',
  'nonce',
  'verification_code',
  'origin',
  'expires_at',
];

/// Binds [nsec]'s key to [account]'s signed-in member with the kind 24243
/// ceremony (`nostr-identities/challenge`, then `verify`), the one the
/// public build's hosted flow runs. The issuer binds no key on a bare
/// assertion request, so an account with no binding proves its key here
/// before its first assertion.
///
/// A key another account holds is refused with [AccountFailure.rejected];
/// a challenge for another origin, or a verification that names another
/// key, with [AccountFailure.invalidResponse].
Future<void> bindAccountIdentity(
  BuilderlabAccountClient account,
  String nsec, {
  required String expectedSubject,
}) async {
  final origin = account.accountOrigin.toString();
  final challenge = await account.post(
    '/v1/colmenis/nostr-identities/challenge',
    {'origin': origin},
    expectedSubject: expectedSubject,
  );
  final fields = <String, String>{};
  for (final key in _challengeFields) {
    final value = challenge[key];
    if (value is! String || value.isEmpty) {
      throw AccountFailure.invalidResponse;
    }
    fields[key] = value;
  }
  // Signing a challenge for another origin would bind the key there.
  if (fields['origin'] != origin ||
      DateTime.tryParse(fields['expires_at']!) == null) {
    throw AccountFailure.invalidResponse;
  }
  final keys = AccountIdentityStore.keysForNsec(nsec);
  final event = signNostrEvent(
    kind: 24243,
    content: '',
    // Exactly these tags, in this order (server-contract §4).
    tags: [
      ['challenge_id', fields['challenge_id']!],
      ['nonce', fields['nonce']!],
      ['verification_code', fields['verification_code']!],
      ['audience', nostrIdentityAudience],
      ['action', 'bind_nostr_identity'],
      ['protocol', nostrIdentityProtocol],
      ['version', '1'],
      ['origin', fields['origin']!],
      ['expires_at', fields['expires_at']!],
    ],
    secretKey: keys.secret,
  );
  final verified = await account.post('/v1/colmenis/nostr-identities/verify', {
    'challenge_id': fields['challenge_id'],
    'nonce': fields['nonce'],
    'signed_payload': event.toJson(),
  }, expectedSubject: expectedSubject);
  final identity = verified['identity'];
  if (verified['error'] != null ||
      identity is! Map ||
      identity['pubkey_hex'] != keys.public) {
    throw AccountFailure.invalidResponse;
  }
}
