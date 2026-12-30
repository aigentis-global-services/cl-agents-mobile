import 'package:colmenis/features/settings/settings_page.dart';
import 'package:colmenis/l10n/app_localizations.dart';
import 'package:colmenis/shared/hosted/account_locale.dart';
import 'package:colmenis/shared/l10n/locale_provider.dart';
import 'package:colmenis/shared/theme/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _pump(
  WidgetTester tester, {
  required bool enabled,
  Map<String, Object> stored = const {},
  List<LanguagePreference>? saved,
}) async {
  PackageInfo.setMockInitialValues(
    appName: 'Colmenis',
    packageName: 'com.colmenis.mobile',
    version: '0.16.0',
    buildNumber: '1',
    buildSignature: '',
  );
  SharedPreferences.setMockInitialValues(stored);
  final prefs = await SharedPreferences.getInstance();
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(420, 1400);
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        savedPrefsProvider.overrideWithValue(prefs),
        accountLocaleSaverProvider.overrideWithValue(
          (preference) async => saved?.add(preference),
        ),
        spanishLocalizationEnabledProvider.overrideWithValue(enabled),
        deviceLocalesProvider.overrideWith(
          () => _Device(const [Locale('en', 'US')]),
        ),
      ],
      child: Consumer(
        builder: (context, ref, _) => MaterialApp(
          theme: AppTheme.light(),
          locale: ref.watch(appLocaleProvider),
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          home: SettingsPage(
            profileHeader: const SizedBox.shrink(),
            identityRecoveryPageBuilder: (_) => const SizedBox.shrink(),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

class _Device extends DeviceLocalesNotifier {
  _Device(this.locales);
  final List<Locale> locales;
  @override
  List<Locale> build() => locales;
}

void main() {
  tearDown(ActiveLocale.reset);

  testWidgets('flag off: no language section and English text', (tester) async {
    await _pump(tester, enabled: false);
    expect(find.byKey(const Key('settings-language-system')), findsNothing);
    expect(find.text('Sign out'), findsOneWidget);
  });

  testWidgets('flag on: choosing Spanish translates the page and persists', (
    tester,
  ) async {
    await _pump(tester, enabled: true);
    expect(find.byKey(const Key('settings-language-system')), findsOneWidget);

    await tester.tap(find.byKey(const Key('settings-language-es')));
    await tester.pumpAndSettle();

    expect(find.text('Cerrar sesión'), findsOneWidget);
    expect(find.text('Idioma'), findsOneWidget);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('colmenis-locale.v1'), 'es');

    await tester.tap(find.byKey(const Key('settings-language-system')));
    await tester.pumpAndSettle();
    expect(find.text('Sign out'), findsOneWidget);
    expect(
      LanguagePreference.fromStorage(prefs.getString('colmenis-locale.v1')),
      LanguagePreference.system,
    );
  });

  testWidgets('an explicit choice is saved to the account, Sistema is not', (
    tester,
  ) async {
    final saved = <LanguagePreference>[];
    await _pump(tester, enabled: true, saved: saved);

    await tester.tap(find.byKey(const Key('settings-language-es')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('settings-language-en')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('settings-language-system')));
    await tester.pumpAndSettle();

    expect(saved, [LanguagePreference.spanish, LanguagePreference.english]);
  });
}
