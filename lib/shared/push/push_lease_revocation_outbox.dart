import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:colmenis/shared/crypto/event_signing.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:nostr/nostr.dart' as nostr;

import '../storage/secure_storage.dart';

import '../community/community.dart';
import '../hosted/hosted_relay_auth.dart';
import '../relay/relay_provider.dart';
import '../relay/signed_event_relay.dart';
import 'dev_push_lease.dart';
import 'push_bridge.dart';

const _maxSafeJsonInteger = 9007199254740991;
const _baseRetryDelay = Duration(seconds: 30);
const _maximumRetryDelay = Duration(hours: 6);
const _lowercaseHex64Pattern = r'^[0-9a-f]{64}$';
const _installationIdPattern = r'^[0-9a-f]{32}$';

typedef ColmenisPushLeaseRevocationPublisher =
    Future<void> Function(ColmenisPushLeaseRevocationRecord record);
typedef ColmenisPushLeaseRevocationClock = DateTime Function();
typedef ColmenisPushLeaseRevocationJitter = double Function();
typedef ColmenisPushLeaseRevocationErrorReporter =
    void Function(Object error, StackTrace stackTrace);
typedef ColmenisPushLeaseRevocationWakeScheduler =
    void Function() Function(Duration delay, void Function() wake);

/// Durable state for retracting one precise NIP-PL lease address.
///
/// The signing key is intentionally retained in secure storage only until the
/// relay accepts the tombstone or the old endpoint grant is known to expire.
@immutable
class ColmenisPushLeaseRevocationRecord {
  final String relayUrl;
  final String relayOrigin;
  final String memberPubkey;
  final String nsec;
  final String installationId;

  /// Generation reserved for the next relay attempt.
  final int generation;

  /// Null when the grant is unavailable and its expiry cannot be established.
  final int? expiresAt;
  final int attemptCount;
  final int nextAttemptAt;

  ColmenisPushLeaseRevocationRecord({
    required this.relayUrl,
    required this.relayOrigin,
    required this.memberPubkey,
    required this.nsec,
    required this.installationId,
    required this.generation,
    required this.expiresAt,
    required this.attemptCount,
    required this.nextAttemptAt,
  }) {
    if (canonicalColmenisPushRelayOrigin(relayUrl) != relayOrigin) {
      throw const FormatException(
        'Push revocation relay URL and origin do not match.',
      );
    }
    if (!RegExp(_lowercaseHex64Pattern).hasMatch(memberPubkey)) {
      throw const FormatException(
        'Push revocation member pubkey must be exact lowercase hex.',
      );
    }
    final decoded = nostr.Nip19.decode(payload: nsec);
    if (decoded.prefix != nostr.Nip19Prefix.nsec ||
        decoded.data.length != 64 ||
        derivePublicKeyHex(decoded.data) != memberPubkey) {
      throw const FormatException(
        'Push revocation signing key does not match its member pubkey.',
      );
    }
    if (!RegExp(_installationIdPattern).hasMatch(installationId)) {
      throw const FormatException(
        'Push revocation installation id must be exact lowercase hex.',
      );
    }
    if (generation <= 0 || generation > _maxSafeJsonInteger) {
      throw const FormatException('Push revocation generation is invalid.');
    }
    if ((expiresAt != null && expiresAt! <= 0) ||
        attemptCount < 0 ||
        nextAttemptAt < 0) {
      throw const FormatException('Push revocation retry state is invalid.');
    }
  }

  String get leaseAddress => '$memberPubkey|$relayOrigin|$installationId';

  ColmenisPushLeaseRevocationRecord copyWith({
    int? generation,
    int? expiresAt,
    int? attemptCount,
    int? nextAttemptAt,
  }) => ColmenisPushLeaseRevocationRecord(
    relayUrl: relayUrl,
    relayOrigin: relayOrigin,
    memberPubkey: memberPubkey,
    nsec: nsec,
    installationId: installationId,
    generation: generation ?? this.generation,
    expiresAt: expiresAt ?? this.expiresAt,
    attemptCount: attemptCount ?? this.attemptCount,
    nextAttemptAt: nextAttemptAt ?? this.nextAttemptAt,
  );

  Map<String, dynamic> toJson() => {
    'version': 1,
    'relayUrl': relayUrl,
    'relayOrigin': relayOrigin,
    'memberPubkey': memberPubkey,
    'nsec': nsec,
    'installationId': installationId,
    'generation': generation,
    'expiresAt': expiresAt,
    'attemptCount': attemptCount,
    'nextAttemptAt': nextAttemptAt,
  };

  factory ColmenisPushLeaseRevocationRecord.fromJson(
    Map<String, dynamic> json,
  ) {
    const keys = {
      'version',
      'relayUrl',
      'relayOrigin',
      'memberPubkey',
      'nsec',
      'installationId',
      'generation',
      'expiresAt',
      'attemptCount',
      'nextAttemptAt',
    };
    if (json.keys.toSet().difference(keys).isNotEmpty ||
        keys.difference(json.keys.toSet()).isNotEmpty ||
        json['version'] != 1 ||
        json['relayUrl'] is! String ||
        json['relayOrigin'] is! String ||
        json['memberPubkey'] is! String ||
        json['nsec'] is! String ||
        json['installationId'] is! String ||
        json['generation'] is! int ||
        (json['expiresAt'] != null && json['expiresAt'] is! int) ||
        json['attemptCount'] is! int ||
        json['nextAttemptAt'] is! int) {
      throw const FormatException('Invalid push revocation record.');
    }
    return ColmenisPushLeaseRevocationRecord(
      relayUrl: json['relayUrl'] as String,
      relayOrigin: json['relayOrigin'] as String,
      memberPubkey: json['memberPubkey'] as String,
      nsec: json['nsec'] as String,
      installationId: json['installationId'] as String,
      generation: json['generation'] as int,
      expiresAt: json['expiresAt'] as int?,
      attemptCount: json['attemptCount'] as int,
      nextAttemptAt: json['nextAttemptAt'] as int,
    );
  }
}

class ColmenisPushLeaseRevocationStorage {
  static const _key = 'colmenis_push_lease_revocations_v1';

  final FlutterSecureStorage _secure;

  ColmenisPushLeaseRevocationStorage({FlutterSecureStorage? secure})
    : _secure = secure ?? communitySecureStorage;

  Future<List<ColmenisPushLeaseRevocationRecord>> loadAll() async {
    final raw = await _secure.read(key: _key);
    if (raw == null) return <ColmenisPushLeaseRevocationRecord>[];
    final decoded = jsonDecode(raw);
    if (decoded is! List<dynamic>) {
      throw const FormatException('Push revocation outbox must be a list.');
    }
    final records = [
      for (final value in decoded)
        ColmenisPushLeaseRevocationRecord.fromJson(
          Map<String, dynamic>.from(value as Map),
        ),
    ];
    final addresses = records.map((record) => record.leaseAddress).toSet();
    if (addresses.length != records.length) {
      throw const FormatException(
        'Push revocation outbox contains duplicate lease addresses.',
      );
    }
    return records;
  }

  Future<void> replaceAll(
    Iterable<ColmenisPushLeaseRevocationRecord> records,
  ) async {
    final values = records.toList();
    final addresses = values.map((record) => record.leaseAddress).toSet();
    if (addresses.length != values.length) {
      throw const FormatException(
        'Push revocation outbox contains duplicate lease addresses.',
      );
    }
    if (values.isEmpty) {
      await _secure.delete(key: _key);
      return;
    }
    await _secure.write(
      key: _key,
      value: jsonEncode([for (final record in values) record.toJson()]),
    );
  }
}

/// A durable, single-flight retry coordinator for removed-community leases.
///
/// Every attempt reserves its successor generation and retry time before
/// network I/O. A process death during an ambiguous publication therefore
/// cannot cause an immediate replay or reuse a generation the relay may have
/// accepted.
class ColmenisPushLeaseRevocationOutbox {
  ColmenisPushLeaseRevocationOutbox({
    required this.storage,
    required this.publisher,
    this.now = DateTime.now,
    ColmenisPushLeaseRevocationJitter? jitter,
    this.reportError = reportPushLeaseCleanupError,
    ColmenisPushLeaseRevocationWakeScheduler? scheduleWake,
  }) : jitter = jitter ?? Random.secure().nextDouble,
       scheduleWake = scheduleWake ?? _scheduleTimer;

  final ColmenisPushLeaseRevocationStorage storage;
  final ColmenisPushLeaseRevocationPublisher publisher;
  final ColmenisPushLeaseRevocationClock now;
  final ColmenisPushLeaseRevocationJitter jitter;
  final ColmenisPushLeaseRevocationErrorReporter reportError;
  final ColmenisPushLeaseRevocationWakeScheduler scheduleWake;

  Future<void> _storageTail = Future.value();
  Future<void>? _drain;
  int _wakeGeneration = 0;
  void Function()? _cancelWake;
  bool _started = false;
  bool _disposed = false;
  final _settledWaiters = <Completer<void>>[];

  Future<T> _serialize<T>(Future<T> Function() operation) {
    final result = _storageTail.then((_) => operation());
    _storageTail = result.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    return result;
  }

  /// Completes once no revocation waits to be published: each one was
  /// accepted or its lease expired. One waiting to retry a failed attempt
  /// keeps it open. A sign-out revokes its session after this.
  Future<void> whenSettled() {
    final waiter = Completer<void>();
    unawaited(
      _serialize(() async {
        _settledWaiters.add(waiter);
        _settleIfIdle(await storage.loadAll());
      }).catchError((Object error, StackTrace stackTrace) {
        reportError(error, stackTrace);
      }),
    );
    return waiter.future;
  }

  void _settleIfIdle(List<ColmenisPushLeaseRevocationRecord> records) {
    final currentSeconds = now().millisecondsSinceEpoch ~/ 1000;
    final pending = records.any(
      (record) =>
          record.expiresAt == null || record.expiresAt! > currentSeconds,
    );
    if (pending || _settledWaiters.isEmpty) return;
    for (final waiter in _settledWaiters) {
      if (!waiter.isCompleted) waiter.complete();
    }
    _settledWaiters.clear();
  }

  Future<void> enqueue(ColmenisPushLeaseRevocationRecord record) async {
    await _serialize(() async {
      final records = await storage.loadAll();
      final index = records.indexWhere(
        (candidate) => candidate.leaseAddress == record.leaseAddress,
      );
      if (index >= 0) {
        if (record.generation <= records[index].generation) return;
        records[index] = record;
      } else {
        records.add(record);
      }
      await storage.replaceAll(records);
    });
    if (_started) _scheduleNextWake();
  }

  Future<bool> enqueueCommunity(
    Community community, {
    Future<List<ColmenisPushEndpointGrant>> Function()? readGrants,
  }) async {
    final state = community.pushSubscriptionState;
    final highestGeneration =
        state.generationCursor ?? state.acceptedGeneration;
    if (highestGeneration == null ||
        (!community.pushNotificationsEnabled &&
            state.pendingTombstoneGeneration == null)) {
      return false;
    }
    final nsec = community.nsec;
    if (nsec == null || nsec.isEmpty) {
      throw StateError(
        'Push lease revocation requires a community signing key.',
      );
    }
    final decoded = nostr.Nip19.decode(payload: nsec);
    final memberPubkey = community.pubkey ?? derivePublicKeyHex(decoded.data);
    final relayUrl = canonicalColmenisPushRelayHttpUrl(community.relayUrl);
    final relayOrigin = canonicalColmenisPushRelayOrigin(relayUrl);
    final grants = await (readGrants ?? readColmenisPushEndpointGrants)();
    final matching = grants
        .where((grant) => grant.relayOrigin == relayOrigin)
        .toList();
    if (matching.length > 1 ||
        (matching.isEmpty && community.pushLeaseInstallationId == null)) {
      throw StateError(
        'Expected exactly one endpoint grant for push lease revocation.',
      );
    }
    final currentSeconds = now().millisecondsSinceEpoch ~/ 1000;
    final grant = matching.singleOrNull;
    if (grant != null && grant.expiresAt <= currentSeconds) return false;
    if (highestGeneration + 2 > _maxSafeJsonInteger) {
      throw StateError('Push lease generation is exhausted.');
    }
    await enqueue(
      ColmenisPushLeaseRevocationRecord(
        relayUrl: relayUrl,
        relayOrigin: relayOrigin,
        memberPubkey: memberPubkey,
        nsec: nsec,
        installationId:
            community.pushLeaseInstallationId ?? grant!.installationId,
        generation: highestGeneration + 2,
        expiresAt: grant?.expiresAt,
        attemptCount: 0,
        nextAttemptAt: currentSeconds,
      ),
    );
    return true;
  }

  Future<void> start() async {
    if (_disposed) throw StateError('Push revocation outbox is disposed.');
    if (_started) return trigger();
    _started = true;
    await trigger();
  }

  Future<void> trigger() {
    if (_disposed) return Future.value();
    final active = _drain;
    if (active != null) return active;
    final drain = _drainDue();
    _drain = drain;
    void finish() {
      if (identical(_drain, drain)) _drain = null;
      if (!_disposed) _scheduleNextWake();
    }

    drain.then<void>((_) => finish(), onError: (_, _) => finish());
    return drain;
  }

  Future<void> _drainDue() async {
    while (!_disposed) {
      final record = await _reserveNextDueAttempt();
      if (record == null) return;
      try {
        await publisher(record);
        await _removeAccepted(record);
        pushLeaseCleanupError.value = null;
      } catch (error, stackTrace) {
        reportError(error, stackTrace);
      }
    }
  }

  Future<ColmenisPushLeaseRevocationRecord?>
  _reserveNextDueAttempt() => _serialize(() async {
    final currentSeconds = now().millisecondsSinceEpoch ~/ 1000;
    final records = await storage.loadAll();
    final active = records
        .where(
          (record) =>
              record.expiresAt == null || record.expiresAt! > currentSeconds,
        )
        .toList();
    final due =
        active
            .where((record) => record.nextAttemptAt <= currentSeconds)
            .toList()
          ..sort((left, right) {
            final schedule = left.nextAttemptAt.compareTo(right.nextAttemptAt);
            return schedule != 0
                ? schedule
                : left.leaseAddress.compareTo(right.leaseAddress);
          });
    if (due.isEmpty) {
      if (active.length != records.length) {
        await storage.replaceAll(active);
      }
      _settleIfIdle(active);
      return null;
    }
    final record = due.first;
    if (record.generation >= _maxSafeJsonInteger) {
      throw StateError('Push lease generation is exhausted.');
    }
    final reserved = record.copyWith(
      generation: record.generation + 1,
      attemptCount: record.attemptCount + 1,
      nextAttemptAt: currentSeconds + _retryDelaySeconds(record.attemptCount),
    );
    final index = active.indexWhere(
      (candidate) => candidate.leaseAddress == record.leaseAddress,
    );
    if (index < 0) {
      throw StateError('Reserved push revocation record disappeared.');
    }
    active[index] = reserved;
    await storage.replaceAll(active);
    return record;
  });

  int _retryDelaySeconds(int priorAttempts) {
    final exponent = min(priorAttempts, 20);
    final factor = 1 << exponent;
    final maximumSeconds = min(
      _maximumRetryDelay.inSeconds,
      _baseRetryDelay.inSeconds * factor,
    );
    final half = maximumSeconds ~/ 2;
    return half + (jitter() * (maximumSeconds - half)).floor();
  }

  Future<void> _removeAccepted(ColmenisPushLeaseRevocationRecord attempted) =>
      _serialize(() async {
        final records = await storage.loadAll();
        records.removeWhere(
          (record) =>
              record.leaseAddress == attempted.leaseAddress &&
              record.generation == attempted.generation + 1,
        );
        await storage.replaceAll(records);
        _settleIfIdle(records);
      });

  void _scheduleNextWake() {
    if (!_started || _disposed) return;
    final generation = ++_wakeGeneration;
    _cancelWake?.call();
    _cancelWake = null;
    unawaited(
      _serialize(() async {
        final currentSeconds = now().millisecondsSinceEpoch ~/ 1000;
        final records = await storage.loadAll();
        final active = records
            .where(
              (record) =>
                  record.expiresAt == null ||
                  record.expiresAt! > currentSeconds,
            )
            .toList();
        if (active.length != records.length) {
          await storage.replaceAll(active);
        }
        if (active.isEmpty || generation != _wakeGeneration || _disposed) {
          return;
        }
        final wakeAt = active
            .map(
              (record) => min(
                record.nextAttemptAt,
                record.expiresAt ?? record.nextAttemptAt,
              ),
            )
            .reduce(min);
        final delay = Duration(seconds: max(0, wakeAt - currentSeconds));
        _cancelWake = scheduleWake(delay, () {
          if (generation != _wakeGeneration || _disposed) return;
          _cancelWake = null;
          unawaited(trigger());
        });
      }),
    );
  }

  void dispose() {
    _disposed = true;
    _wakeGeneration += 1;
    _cancelWake?.call();
    _cancelWake = null;
  }
}

void Function() _scheduleTimer(Duration delay, void Function() wake) {
  final timer = Timer(delay, wake);
  return timer.cancel;
}

String canonicalColmenisPushRelayOrigin(String relayUrl) {
  final uri = _colmenisPushRelayUri(relayUrl);
  final scheme = switch (uri.scheme) {
    'https' || 'wss' => 'wss',
    'http' || 'ws' => 'ws',
    _ => throw StateError('Validated relay URL has an unsupported scheme.'),
  };
  return '$scheme://${uri.authority}';
}

String canonicalColmenisPushRelayHttpUrl(String relayUrl) {
  final uri = _colmenisPushRelayUri(relayUrl);
  final scheme = switch (uri.scheme) {
    'https' || 'wss' => 'https',
    'http' || 'ws' => 'http',
    _ => throw StateError('Validated relay URL has an unsupported scheme.'),
  };
  return uri.replace(scheme: scheme, path: '/').toString();
}

Uri _colmenisPushRelayUri(String relayUrl) {
  final uri = Uri.tryParse(relayUrl);
  if (uri == null ||
      !const {'http', 'https', 'ws', 'wss'}.contains(uri.scheme) ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty ||
      (uri.path.isNotEmpty && uri.path != '/') ||
      uri.hasQuery ||
      uri.hasFragment) {
    throw FormatException('Invalid relay URL for push revocation: $relayUrl');
  }
  return uri;
}

Future<void> publishColmenisPushLeaseRevocation(
  ColmenisPushLeaseRevocationRecord record, {
  required HostedRelayAuth relayAuth,
}) async {
  final descriptor = await fetchColmenisPushLeaseDescriptor(record.relayUrl);
  if (descriptor.origin != record.relayOrigin) {
    throw StateError('Relay push origin changed while revocation was pending.');
  }
  final uri = Uri.parse(record.relayUrl);
  final wsUrl = uri
      .replace(scheme: uri.scheme == 'https' ? 'wss' : 'ws')
      .toString();
  await publishColmenisPushLeaseTombstone(
    descriptor: descriptor,
    installationId: record.installationId,
    generation: record.generation,
    nsec: record.nsec,
    memberPubkey: record.memberPubkey,
    submit:
        ({required kind, required content, required tags, createdAt}) async =>
            submitSignedEventOnce(
              wsUrl: wsUrl,
              // A hosted relay refuses the socket upgrade without an assertion.
              headers: await relayAuth.headers(
                RelayConfig(baseUrl: record.relayUrl, nsec: record.nsec),
                background: true,
                fresh: true,
              ),
              nsec: record.nsec,
              kind: kind,
              content: content,
              tags: tags,
              createdAt: createdAt,
            ),
  );
}

final colmenisPushLeaseRevocationStorageProvider =
    Provider<ColmenisPushLeaseRevocationStorage>(
      (ref) => ColmenisPushLeaseRevocationStorage(),
    );

final colmenisPushLeaseRevocationOutboxProvider =
    Provider<ColmenisPushLeaseRevocationOutbox>((ref) {
      final outbox = ColmenisPushLeaseRevocationOutbox(
        storage: ref.read(colmenisPushLeaseRevocationStorageProvider),
        publisher: (record) => publishColmenisPushLeaseRevocation(
          record,
          relayAuth: ref.read(hostedRelayAuthProvider),
        ),
      );
      ref.onDispose(outbox.dispose);
      return outbox;
    });
