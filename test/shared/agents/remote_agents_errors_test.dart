import 'dart:io';

import 'package:colmenis/shared/community/community.dart';
import 'package:colmenis/shared/hosted/account_identity_store.dart';
import 'package:colmenis/shared/hosted/builderlab_account.dart';
import 'package:colmenis/shared/hosted/hosted_environment.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/remote_agents_fixture.dart';

/// Adds the runtime's refusals to the fake registry.
class _Registry extends FakeRegistry {
  _Registry() : super(bound: fakeOwner.public);

  /// Rejects a route as the account client reports a 404 or 409.
  ({String route, int status, String code})? rejection;

  /// A `register-agent` status that creates nothing.
  int? registrationStatus;

  /// The agent is unattested until `attest-agent` accepts it.
  void _setAgentStatus(int status) => listed = [
    for (final row in listed) {...row, 'status': status},
  ];

  @override
  Future<Map<String, dynamic>> post(
    String path,
    Map<String, dynamic> body, {
    String? expectedSubject,
  }) async {
    final refused = rejection;
    if (refused != null && path == '/v3/beekeeper/${refused.route}') {
      calls.add(refused.route);
      lastRejectedRequest = (path: path, status: refused.status);
      lastRejectionCode = refused.code;
      if (refused.route == 'attest-agent') _setAgentStatus(1);
      throw AccountFailure.rejected;
    }
    if (path == '/v3/beekeeper/attest-agent') _setAgentStatus(2);
    if (path == '/v3/beekeeper/register-agent' && registrationStatus != null) {
      return {'status': registrationStatus};
    }
    // The setup's agent ID, unlike the one the base fake expects.
    if (path == '/v3/beekeeper/delete-agent' && body['agent_id'] == 'agent') {
      calls.add('delete-agent');
      if (deleteStatus != 2) listed = [];
      return {'status': deleteStatus};
    }
    return super.post(path, body, expectedSubject: expectedSubject);
  }
}

Community _community() => Community.create(
  name: 'Test',
  relayUrl: 'wss://test.${HostedEnvironment.communitySuffix}',
  pubkey: fakeOwner.public,
  nsec: fakeOwner.nsec,
);

Future<RelayFakeController> _controller(_Registry registry) async {
  final subject = registry.account!.subject;
  final store = AccountIdentityStore().forSubject(subject);
  if (await store.read() == null) await store.create(fakeOwner.nsec);
  final controller = RelayFakeController(registry);
  addTearDown(() {
    controller.dispose();
    controller.relayAuth.dispose();
  });
  return controller;
}

Future<bool> _create(RelayFakeController controller) => controller.create(
  _community(),
  'Scout',
  modelId: 'test-model',
  reasoningEffort: 'high',
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  // Nothing here opens a socket: relay publication is faked.
  HttpOverrides.global = null;
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    SharedPreferences.setMockInitialValues({});
  });

  _Registry registry() {
    final value = _Registry();
    addTearDown(value.dispose);
    return value;
  }

  for (final (status, code, deleted, message) in [
    (409, 'owner_refused', 1, 'refused to activate'),
    (404, 'not_found', 3, 'no longer exists'),
  ]) {
    test('a setup refused with $code can be discarded', () async {
      final server = registry()
        ..rejection = (route: 'attest-agent', status: status, code: code)
        ..deleteStatus = deleted;
      final controller = await _controller(server);

      expect(await _create(controller), isFalse);
      expect(controller.failure, contains(message));

      // The refusal survives an app restart.
      final restarted = await _controller(server);
      await restarted.run(restarted.refresh);
      expect(restarted.canDiscardPending, isTrue);

      expect(await restarted.discardPending(), isTrue);
      expect(server.calls, contains('delete-agent'));
      expect(restarted.pending, isNull);
      expect(restarted.agents, isEmpty);

      server.rejection = null;
      expect(await _create(restarted), isTrue);
    });
  }

  test('a refused setup stays when its agent cannot be deleted', () async {
    final server = registry()
      ..rejection = (route: 'attest-agent', status: 409, code: 'owner_refused')
      ..deleteStatus = 2;
    final controller = await _controller(server);

    expect(await _create(controller), isFalse);
    expect(await controller.discardPending(), isFalse);
    expect(controller.failure, contains('organization admin'));
    expect(controller.pending, isNotNull);
  });

  test('a refused setup whose agent is active by now is kept', () async {
    final server = registry()
      ..rejection = (route: 'attest-agent', status: 409, code: 'owner_refused');
    final controller = await _controller(server);
    expect(await _create(controller), isFalse);

    server.listed = [
      {'agent_pubkey': fakeAgent, 'agent_id': 'agent', 'status': 2},
    ];
    expect(await controller.discardPending(), isFalse);
    expect(controller.failure, contains('active now'));
    expect(server.calls, isNot(contains('delete-agent')));
    expect(controller.pending, isNotNull);
  });

  test('a setup activated on retry can no longer be discarded', () async {
    final server = registry()
      ..rejection = (route: 'attest-agent', status: 409, code: 'owner_refused');
    final controller = await _controller(server);
    expect(await _create(controller), isFalse);

    server
      ..rejection = null
      ..failInstructions = true;
    expect(await _create(controller), isFalse);
    expect(controller.canDiscardPending, isFalse);
  });

  for (final (code, message) in [
    ('model_not_offered', 'no longer offers the chosen model'),
    ('name_conflict', 'already have an agent with this name'),
    ('invalid_state', 'suspended, revoked or not active'),
    ('internal_detail', '(HTTP 409). Try again.'),
  ]) {
    test('a rejected update explains $code', () async {
      final server = registry()
        ..listed = [
          {'agent_pubkey': fakeAgent, 'agent_id': 'agent', 'status': 2},
        ];
      final controller = await _controller(server);
      await controller.run(controller.refresh);
      server.rejection = (route: 'update-agent', status: 409, code: code);

      final saved = await controller.updateModel(
        community: _community(),
        pubkey: fakeAgent,
        model: (await controller.modelCatalog()).first,
        effort: 'high',
        isCurrent: () => true,
      );

      expect(saved, isFalse);
      expect(controller.failure, contains(message));
      expect(controller.failure, isNot(contains(code)));
    });
  }

  test('a model save without a reported model status succeeds', () async {
    final server = registry()
      ..listed = [
        {'agent_pubkey': fakeAgent, 'agent_id': 'agent', 'status': 2},
      ];
    final controller = await _controller(server);
    await controller.run(controller.refresh);
    server
      ..ignoreModelUpdate = true
      ..listed = [
        {
          'agent_pubkey': fakeAgent,
          'agent_id': 'agent',
          'status': 2,
          'model_id': 'test-model',
          'reasoning_effort': 'high',
        },
      ];

    final saved = await controller.updateModel(
      community: _community(),
      pubkey: fakeAgent,
      model: (await controller.modelCatalog()).first,
      effort: 'high',
      isCurrent: () => true,
    );

    expect(saved, isTrue);
  });

  for (final (status, message) in [
    (2, 'not available in this community'),
    (3, 'setup on your account is unfinished'),
    (4, 'agent limit is reached'),
    (5, 'already have an agent with this name'),
    (9, 'did not create this agent'),
  ]) {
    test('registration status $status is explained', () async {
      final server = registry()..registrationStatus = status;
      final controller = await _controller(server);

      expect(await _create(controller), isFalse);
      expect(controller.failure, contains(message));
      expect(controller.failure, isNot(contains('($status)')));
      expect(controller.canDiscardPending, isTrue);
    });
  }
}
