import 'dart:convert';

import 'package:colmenis/shared/hosted/builderlab_account.dart';
import 'package:colmenis/shared/hosted/organization_identity.dart';
import 'package:colmenis/shared/hosted/self_hosted_entry.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nostr/nostr.dart' as nostr;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final expiry = DateTime.now()
      .toUtc()
      .add(const Duration(days: 1))
      .toIso8601String();
  final verifier = List.filled(43, 'a').join();
  final keys = nostr.Keys.generate();
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  List<int> hexBytes(String hex) => [
    for (var i = 0; i < hex.length; i += 2)
      int.parse(hex.substring(i, i + 2), radix: 16),
  ];

  /// A signed-in account whose recovery route answers with [recovery].
  Future<(BuilderlabAccountClient, List<String>)> account(
    http.Response Function() recovery,
  ) async {
    final calls = <String>[];
    final client = BuilderlabAccountClient(
      httpClient: MockClient((request) async {
        final path = request.url.path;
        if (path.endsWith('/exchange')) {
          return http.Response(
            jsonEncode({'session_credential': 'secret', 'expires_at': expiry}),
            200,
          );
        }
        if (path.endsWith('/me')) {
          return http.Response(
            jsonEncode({'subject': 'member', 'expires_at': expiry}),
            200,
          );
        }
        calls.add(path);
        return recovery();
      }),
    );
    await client.exchange(code: 'code', verifier: verifier);
    return (client, calls);
  }

  http.Response backups() => http.Response(
    jsonEncode({
      'backups': [
        {
          'backup_id': 'b-1',
          'nostr_pubkey': keys.public,
          'secret_key': base64Url
              .encode(hexBytes(keys.secret))
              .replaceAll('=', ''),
        },
      ],
      'failed_backup_ids': <String>[],
    }),
    200,
  );

  test('steps up before asking for the bound key', () async {
    final (client, calls) = await account(backups);
    final order = <String>[];
    final nsec = await recoverOrganizationKey(
      client,
      keys.public,
      stepUp: () async {
        order.add('step-up');
        expect(calls, isEmpty);
        return true;
      },
    );
    expect(order, ['step-up']);
    expect(calls, ['/api/goose/v1/colmenis/nsec-backups/recovery']);
    expect(nsec, keys.nsec);
  });

  test('a retry after a failed recovery steps up again', () async {
    var answer = http.Response('{}', 503);
    final (client, calls) = await account(() => answer);
    var stepUps = 0;
    Future<bool> stepUp() async {
      stepUps++;
      return true;
    }

    await expectLater(
      recoverOrganizationKey(client, keys.public, stepUp: stepUp),
      throwsA(AccountFailure.unavailable),
    );
    answer = backups();
    expect(
      await recoverOrganizationKey(client, keys.public, stepUp: stepUp),
      keys.nsec,
    );
    expect(stepUps, 2);
    expect(calls, hasLength(2));
  });

  test('an abandoned step-up never asks for backups', () async {
    final (client, calls) = await account(backups);
    await expectLater(
      recoverOrganizationKey(client, keys.public, stepUp: () async => false),
      throwsA(OrganizationRecoveryFailure.stepUpAbandoned),
    );
    expect(calls, isEmpty);
  });

  test('a step-up the tenant no longer honors is its own failure', () async {
    final (client, _) = await account(
      () => http.Response(
        jsonEncode({
          'error': {'code': 'step_up_required', 'message': 'x'},
        }),
        403,
      ),
    );
    await expectLater(
      recoverOrganizationKey(client, keys.public, stepUp: () async => true),
      throwsA(OrganizationRecoveryFailure.stepUpExpired),
    );
  });

  test('a tenant without backups still means nothing to restore', () async {
    final (client, _) = await account(
      () => http.Response(
        jsonEncode({
          'error': {'code': 'backups_unavailable', 'message': 'x'},
        }),
        404,
      ),
    );
    expect(
      await recoverOrganizationKey(
        client,
        keys.public,
        stepUp: () async => true,
      ),
      isNull,
    );
  });

  group('deviceNeedsOrganizationRecovery', () {
    test('is true on a device with no saved identity', () async {
      expect(await deviceNeedsOrganizationRecovery(SelfHostedEntry()), isTrue);
    });

    test('is false when a community holds a key', () async {
      FlutterSecureStorage.setMockInitialValues({
        'colmenis_communities': jsonEncode([
          {'name': 'Org', 'nsec': keys.nsec, 'pubkey': keys.public},
        ]),
      });
      expect(await deviceNeedsOrganizationRecovery(SelfHostedEntry()), isFalse);
    });

    test('is false when the inventory cannot be read', () async {
      FlutterSecureStorage.setMockInitialValues({
        'colmenis_communities': 'not json',
      });
      expect(await deviceNeedsOrganizationRecovery(SelfHostedEntry()), isFalse);
    });
  });
}
