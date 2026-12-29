import 'package:colmenis/features/pairing/pairing_page.dart';
import 'package:colmenis/features/pairing/pairing_provider.dart';
import 'package:colmenis/shared/hosted/organization_environment.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../../helpers/controllable_pairing_socket.dart';
import '../../helpers/widget_helpers.dart';

/// The `internal` build admits identities only through organization SSO.
/// The internal cases run as an internal build, for example:
/// `--dart-define=COLMENIS_DISTRIBUTION=internal`
/// `--dart-define=COLMENIS_BUILDERLAB_URL=https://id.example.org`
/// `--dart-define=COLMENIS_BUILDERLAB_RELAYS=colmenis.example.org`
void main() {
  final internal = OrganizationEnvironment.enabled;
  final skipInternal = internal ? false : 'needs an internal build';

  group('isDesktopRecoveryCode', () {
    test('accepts only nostrpair links with mode=recover', () {
      expect(isDesktopRecoveryCode('nostrpair://abc?mode=recover'), isTrue);
      expect(isDesktopRecoveryCode('nostrpair://abc'), isFalse);
      expect(isDesktopRecoveryCode('nostrpair://abc?mode=pair'), isFalse);
      expect(isDesktopRecoveryCode('colmenis://abc?mode=recover'), isFalse);
      expect(
        isDesktopRecoveryCode('nostrpair://abc?mode=recover&x=%FF'),
        isFalse,
      );
    });
  });

  group('connection landing', () {
    Future<void> openLanding(
      WidgetTester tester, {
      VoidCallback? signIn,
    }) async {
      await tester.binding.setSurfaceSize(const Size(393, 852));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        WidgetHelpers.testable(
          child: PairingPage(
            connectionLanding: true,
            showConnectionOptions: false,
            onSignIn: signIn,
          ),
        ),
      );
      // The welcome animation never settles.
      await tester.pump(const Duration(seconds: 1));
    }

    testWidgets('a landing without Sign in still reveals the menu', (
      tester,
    ) async {
      await openLanding(tester);
      await _twoFingerDoubleTap(tester, const Offset(196, 400));
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Use a pairing code'), findsOneWidget);
    });

    testWidgets('the Sign in landing has no hidden connection menu', (
      tester,
    ) async {
      await openLanding(tester, signIn: () {});
      await _twoFingerDoubleTap(tester, const Offset(196, 400));
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Use a pairing code'), findsNothing);
    });
  });

  group('internal build pairing', () {
    late int socketsCreated;
    late ProviderContainer container;
    late PairingNotifier notifier;

    setUp(() {
      socketsCreated = 0;
      notifier = PairingNotifier(
        socketFactory:
            ({
              required wsUrl,
              required ephemeralPrivkey,
              required onMessage,
              required onDisconnected,
            }) {
              socketsCreated++;
              return ControllablePairingSocket(
                ephemeralPrivkey: ephemeralPrivkey,
                onMessage: onMessage,
                onDisconnected: onDisconnected,
              );
            },
      );
      container = ProviderContainer(
        overrides: [pairingProvider.overrideWith(() => notifier)],
      );
      container.read(pairingProvider);
    });

    tearDown(() => container.dispose());

    for (final code in [
      'nostrpair://abc?secret=00&relay=wss%3A%2F%2Fp.example&v=1',
      'nostrpair://abc?mode=pair',
      'colmenis://pair?x=1',
      'eyJyZWxheVVybCI6Imh0dHBzOi8vcmVsYXkuZXhhbXBsZSJ9',
    ]) {
      test('rejects incoming code $code before any socket', () async {
        await notifier.pair(code);
        final state = container.read(pairingProvider);
        expect(socketsCreated, 0);
        expect(state.status, PairingStatus.error);
        expect(state.errorMessage, 'Scan a desktop recovery code.');
      });
    }

    test('lets a desktop recovery code past the guard', () async {
      await notifier.pair(
        'nostrpair://'
        '09b3065e3570a3a4054660dccd66e12774a99a904fdb0ca02dbc6c3136249506'
        '?secret=abcdef0123456789abcdef0123456789abcdef0123456789abcdef0123456789'
        '&relay=wss%3A%2F%2Fpairing.example.com&v=1&mode=recover',
      );
      expect(
        container.read(pairingProvider).errorMessage,
        isNot('Scan a desktop recovery code.'),
      );
    });
  }, skip: skipInternal);
}

/// The shared helper settles at the end, which the welcome animation never
/// does, so this one pumps a fixed time instead.
Future<void> _twoFingerDoubleTap(WidgetTester tester, Offset position) async {
  for (final time in [100, 200]) {
    final first = await tester.createGesture();
    final second = await tester.createGesture();
    await first.down(position, timeStamp: Duration(milliseconds: time));
    await second.down(
      position + const Offset(40, 0),
      timeStamp: Duration(milliseconds: time + 5),
    );
    await first.up(timeStamp: Duration(milliseconds: time + 20));
    await second.up(timeStamp: Duration(milliseconds: time + 25));
  }
  await tester.pump(const Duration(milliseconds: 500));
}
