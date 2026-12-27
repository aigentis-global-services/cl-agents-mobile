import 'package:colmenis/shared/l10n/locale_provider.dart';
import 'package:colmenis/shared/theme/theme_provider.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Device extends DeviceLocalesNotifier {
  _Device(this.locales);
  final List<Locale> locales;
  @override
  List<Locale> build() => locales;
}

Future<ProviderContainer> _container({
  required bool enabled,
  Map<String, Object> stored = const {},
  List<Locale> device = const [Locale('en', 'US')],
}) async {
  SharedPreferences.setMockInitialValues(stored);
  final prefs = await SharedPreferences.getInstance();
  final container = ProviderContainer(
    overrides: [
      savedPrefsProvider.overrideWithValue(prefs),
      spanishLocalizationEnabledProvider.overrideWithValue(enabled),
      deviceLocalesProvider.overrideWith(() => _Device(device)),
    ],
  );
  addTearDown(container.dispose);
  return container;
}

void main() {
  test('before any provider runs the header is already en', () {
    ActiveLocale.reset();
    expect(ActiveLocale.acceptLanguage, 'en');
  });

  setUp(ActiveLocale.reset);
  tearDown(ActiveLocale.reset);

  test('flag off: always English, and Accept-Language says en', () async {
    final container = await _container(
      enabled: false,
      stored: {'colmenis-locale.v1': 'es'},
      device: const [Locale('es', 'MX')],
    );
    expect(container.read(appLocaleProvider), const Locale('en'));
    expect(ActiveLocale.acceptLanguage, 'en');
  });

  test('flag on: System follows the device', () async {
    final container = await _container(
      enabled: true,
      device: const [Locale('es', 'MX')],
    );
    expect(
      container.read(languagePreferenceProvider),
      LanguagePreference.system,
    );
    expect(container.read(appLocaleProvider), const Locale('es'));
    expect(ActiveLocale.acceptLanguage, 'es');
    expect(ActiveLocale.formattingName, 'es_MX');
  });

  test(
    'flag on: the saved choice is restored and a new one is saved',
    () async {
      final container = await _container(
        enabled: true,
        stored: {'colmenis-locale.v1': 'en'},
        device: const [Locale('es', 'MX')],
      );
      expect(container.read(appLocaleProvider), const Locale('en'));

      await container
          .read(languagePreferenceProvider.notifier)
          .select(LanguagePreference.spanish);

      expect(container.read(appLocaleProvider), const Locale('es'));
      final prefs = container.read(savedPrefsProvider);
      expect(prefs.getString('colmenis-locale.v1'), 'es');
    },
  );
}
