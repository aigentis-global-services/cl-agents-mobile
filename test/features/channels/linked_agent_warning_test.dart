import 'package:colmenis/features/channels/add_members_sheet.dart';
import 'package:colmenis/features/channels/channel_management_provider.dart';
import 'package:colmenis/features/channels/linked_channel_badge.dart';
import 'package:colmenis/l10n/app_localizations.dart';
import 'package:colmenis/l10n/app_localizations_es.dart';
import 'package:colmenis/shared/profile/user_cache_provider.dart';
import 'package:colmenis/shared/profile/user_profile.dart';
import 'package:colmenis/shared/relay/relay.dart';
import 'package:colmenis/shared/theme/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../../helpers/recipient_directory_session.dart';

class _Cache extends UserCacheNotifier {
  @override
  Map<String, UserProfile> build() => const {};

  @override
  UserProfile? get(String pubkey) => null;

  @override
  Future<bool> preload(List<String> pubkeys) async => true;
}

final _person = 'a' * 64;
final _agent = 'b' * 64;
const _warningKey = ValueKey('linked-agent-warning');

Future<void> _pick(
  WidgetTester tester, {
  required bool linked,
  required String name,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        userCacheProvider.overrideWith(_Cache.new),
        channelMembersProvider('channel').overrideWith((ref) async => []),
        relaySessionProvider.overrideWith(
          () => RecipientDirectorySession(
            {_person: 'Alice', _agent: 'Scout'},
            agents: {_agent},
          ),
        ),
      ],
      child: MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: AddChannelMembersSheet(
            channelId: 'channel',
            existingPubkeys: const {},
            isLinked: linked,
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  await tester.enterText(
    find.byKey(const ValueKey('add-channel-members-search')),
    name,
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
  await tester.pumpAndSettle();
  expect(find.byKey(_warningKey), findsNothing);
  await tester.tap(find.text(name).last);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('warns when an agent is picked for a shared channel', (
    tester,
  ) async {
    await _pick(tester, linked: true, name: 'Scout');
    expect(find.byKey(_warningKey), findsOneWidget);
    expect(find.textContaining('dedicated agent'), findsOneWidget);
  });

  testWidgets('does not warn for a person', (tester) async {
    await _pick(tester, linked: true, name: 'Alice');
    expect(find.byKey(_warningKey), findsNothing);
  });

  testWidgets('does not warn in a channel that is not shared', (tester) async {
    await _pick(tester, linked: false, name: 'Scout');
    expect(find.byKey(_warningKey), findsNothing);
  });

  testWidgets('the warning is translated to Spanish', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        locale: const Locale('es'),
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: const [Locale('es')],
        home: const Scaffold(body: LinkedAgentWarning()),
      ),
    );
    await tester.pumpAndSettle();
    final es = AppLocalizationsEs();
    expect(find.text(es.channelsLinkedAgentWarning), findsOneWidget);
    expect(es.channelsLinkedAgentWarning, contains('agente dedicado'));
    expect(es.channelsSharedChannel, 'Canal compartido');
  });
}
