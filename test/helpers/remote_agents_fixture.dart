import 'dart:async';
import 'dart:convert';

import 'package:colmenis/shared/agents/remote_agents.dart';
import 'package:colmenis/shared/hosted/account_identity_store.dart';
import 'package:colmenis/shared/hosted/builderlab_account.dart';
import 'package:colmenis/shared/hosted/hosted_relay_auth.dart';
import 'package:colmenis/shared/relay/relay.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nostr/nostr.dart' as nostr;

final fakeOwner = nostr.Keys('0' * 63 + '1');
final fakeAgentKeys = nostr.Keys('0' * 63 + '2');
final fakeAgent = fakeAgentKeys.public;
const fakeSubject = 'remote-owner';

/// Fakes only the Builderlab network boundary.
class FakeRegistry extends BuilderlabAccountClient {
  FakeRegistry({this.bound, bool signedIn = true}) : _signedIn = signedIn {
    _changes.value = signedIn ? fakeSubject : null;
  }
  String? bound;
  bool _signedIn;
  String _subjectValue = fakeSubject;
  final _changes = ValueNotifier<String?>(null);

  bool get signedIn => _signedIn;
  set signedIn(bool value) {
    _signedIn = value;
    _changes.value = value ? _subjectValue : null;
  }

  String get subject => _subjectValue;
  set subject(String value) {
    _subjectValue = value;
    if (_signedIn) _changes.value = value;
  }

  @override
  ValueListenable<String?> get subjectChanges => _changes;
  bool failInstructions = false;
  bool ignoreModelUpdate = false;
  List<Map<String, dynamic>> models = [
    {
      'id': 'test-model',
      'display_name': 'Test model',
      'supported_reasoning_efforts': ['low', 'high'],
    },
    {
      'id': 'other-model',
      'display_name': 'Other model',
      'supported_reasoning_efforts': ['max'],
    },
  ];
  Map<String, dynamic>? recommendedSelection;
  Completer<void>? catalogGate;
  bool failCatalog = false;
  bool failListing = false;
  bool rejectRegistration = false;
  bool loseRegistration = false;
  bool refuseRegistration = false;
  ({int status, String? code})? refusal;

  /// Pending drafts `list-agent-drafts` returns, as the runtime's JSON.
  List<Map<String, dynamic>> draftRows = [];

  /// Makes every draft route fail like the runtime: a 403 with its `code` and
  /// `reason`, or a 400/404/409/422 with its `code`.
  ({int status, String? code, String? reason})? draftRefusal;
  Map<String, dynamic>? recommendation;
  String? recommendationUnavailable;
  bool failDraftList = false;
  Object deleteStatus = 1;
  final calls = <String>[];
  final bodies = <String, Map<String, dynamic>>{};
  List<Map<String, dynamic>> listed = [];

  @override
  BuilderlabAccount? get account => signedIn
      ? BuilderlabAccount(subject: subject, expiresAt: DateTime.utc(2030))
      : null;

  /// Holds [restore] open so a test can observe a cold-start restoration.
  Completer<void>? restoreGate;

  @override
  Future<BuilderlabAccount?> restore() async {
    await restoreGate?.future;
    return account;
  }

  @override
  Future<Map<String, dynamic>> currentIdentity() async => {
    'identity': {'pubkey_hex': bound},
  };
  @override
  Future<Map<String, dynamic>> post(
    String path,
    Map<String, dynamic> body, {
    String? expectedSubject,
  }) async {
    if (expectedSubject != null && account?.subject != expectedSubject) {
      throw AccountFailure.differentAccount;
    }
    calls.add(path.split('/').last);
    bodies[path] = body;
    switch (path) {
      case '/v3/beekeeper/get-model-catalog':
        await catalogGate?.future;
        if (failCatalog) throw StateError('Catalog unavailable.');
        return {
          'models': models,
          'recommended_selection': ?recommendedSelection,
          'recommendation': ?recommendation,
          'recommendation_unavailable': ?recommendationUnavailable,
        };
      case '/v3/beekeeper/list-agent-drafts':
        if (failDraftList) throw AccountFailure.unavailable;
        return {'drafts': draftRows};
      case '/v3/beekeeper/update-agent-draft':
      case '/v3/beekeeper/approve-agent-draft':
      case '/v3/beekeeper/reject-agent-draft':
        final draftRefused = draftRefusal;
        if (draftRefused != null) {
          if (draftRefused.status == 403) {
            lastRefusal = (path: path, code: draftRefused.code);
            lastRefusalReason = draftRefused.reason;
            throw AccountFailure.denied;
          }
          lastRejectedRequest = (path: path, status: draftRefused.status);
          lastRejectionCode = draftRefused.code;
          throw AccountFailure.rejected;
        }
        final draftRow = draftRows.firstWhere(
          (d) => d['draft_id'] == body['draft_id'],
        );
        final draftChanges = body['changes'] as Map<String, dynamic>?;
        final draftForm = {
          ...(draftRow['form'] ?? draftRow['payload']) as Map<String, dynamic>,
          ...?draftChanges,
        };
        final draftStatus = path.endsWith('reject-agent-draft')
            ? 'rejected'
            : path.endsWith('approve-agent-draft')
            ? 'approved'
            : 'pending';
        final draftStored = {
          ...draftRow,
          'status': draftStatus,
          'form': draftForm,
        };
        if (draftStatus == 'pending') {
          draftRows = [
            for (final d in draftRows)
              if (d['draft_id'] == draftRow['draft_id']) draftStored else d,
          ];
          return {'draft': draftStored};
        }
        draftRows = [
          for (final d in draftRows)
            if (d['draft_id'] != draftRow['draft_id']) d,
        ];
        return {
          'draft': draftStored,
          if (draftStatus == 'approved')
            'agent': {
              'agent_id': 'agent',
              'agent_name': draftForm['agent_name'],
              'agent_pubkey': fakeAgent,
              'status': 'unattested',
            },
        };
      case '/v3/beekeeper/list-agents':
        if (failListing) throw StateError('Registry unavailable.');
        return {'status': 1, 'agents': listed};
      case '/v3/beekeeper/register-agent':
        final refused = refusal;
        if (refused != null) {
          if (refused.status == 403) {
            lastRefusal = (path: path, code: refused.code);
            throw AccountFailure.denied;
          }
          lastRejectedRequest = (path: path, status: refused.status);
          throw AccountFailure.rejected;
        }
        if (refuseRegistration) throw AccountFailure.rejected;
        if (rejectRegistration) {
          return {'status': 'REGISTER_AGENT_STATUS_NAME_TAKEN'};
        }
        listed.add({
          'agent_pubkey': fakeAgent,
          'agent_id': 'agent',
          'agent_name': body['agent_name'],
          'status': 'BEEKEEPER_AGENT_STATUS_ACTIVE',
        });
        // The server committed the identity, but the response never arrived.
        if (loseRegistration) throw StateError('Connection lost.');
        return {'status': 1, 'agent_pubkey': fakeAgent, 'agent_id': 'agent'};
      case '/v3/beekeeper/attest-agent':
        return {'status': 'ATTEST_AGENT_STATUS_ACTIVE'};
      case '/v3/beekeeper/update-agent':
        if (failInstructions) throw StateError('instructions unavailable');
        if (body.containsKey('model_id') && !ignoreModelUpdate) {
          listed = [
            for (final row in listed)
              if (row['agent_pubkey'] == body['agent_pubkey'])
                {
                  ...row,
                  'model_id': body['model_id'],
                  'reasoning_effort': body['reasoning_effort'],
                  'model_selection_status': 1,
                }
              else
                row,
          ];
        }
        return {};
      case '/v3/beekeeper/delete-agent':
        expect(body, {'agent_id': 'remote-id'});
        return {'status': deleteStatus};
      default:
        throw StateError('Unexpected request: $path');
    }
  }
}

/// Fakes only relay publication; registry logic stays real.
class RelayFakeController extends RemoteAgentController {
  RelayFakeController(FakeRegistry account, {super.onCreated})
    : super(
        account: account,
        keys: AccountIdentityStore(),
        relayAuth: HostedRelayAuth(account),
      );
  bool rejectRemoval = false;
  FakeRegistry get registry => account as FakeRegistry;

  @override
  Future<void> publishPolicy(String relay, Map<String, dynamic> setup) async {
    registry.calls.add('publish-policy');
  }

  @override
  Future<void> removePolicy(String relay, String pubkey) async {
    registry.calls.add('remove-registration');
    if (rejectRemoval) throw StateError('Relay rejected deletion');
  }
}

/// A signed agent profile carrying [owner]'s attestation under [conditions].
NostrEvent signedAgentProfile(
  nostr.Keys agent,
  nostr.Keys owner, {
  String conditions = '',
  String content = '{}',
}) {
  final pubkey = agent.public;
  final digest = sha256
      .convert(utf8.encode('nostr:agent-auth:$pubkey:$conditions'))
      .toString();
  final auth = [
    'auth',
    owner.public,
    conditions,
    nostr.Schnorr.sign(secretKey: owner.secret, message: digest),
  ];
  return NostrEvent.fromJson(
    nostr.Event.from(
      kind: 0,
      content: content,
      secretKey: agent.secret,
      createdAt: 100,
      tags: [auth],
    ).toMap(),
  );
}
