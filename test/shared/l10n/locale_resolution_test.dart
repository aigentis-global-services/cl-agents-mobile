import 'dart:ui';

import 'package:colmenis/shared/l10n/locale_resolution.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('resolveAppLocale', () {
    test(
      'is English whatever the preference or device when Spanish is off',
      () {
        for (final preference in LanguagePreference.values) {
          expect(
            resolveAppLocale(
              preference: preference,
              deviceLocales: const [Locale('es', 'MX')],
              spanishEnabled: false,
            ),
            const Locale('en'),
          );
        }
      },
    );

    test('an explicit choice wins over the device', () {
      expect(
        resolveAppLocale(
          preference: LanguagePreference.spanish,
          deviceLocales: const [Locale('en', 'US')],
          spanishEnabled: true,
        ),
        const Locale('es'),
      );
      expect(
        resolveAppLocale(
          preference: LanguagePreference.english,
          deviceLocales: const [Locale('es', 'MX')],
          spanishEnabled: true,
        ),
        const Locale('en'),
      );
    });

    test('System follows a Spanish or English device', () {
      Locale resolve(List<Locale> device) => resolveAppLocale(
        preference: LanguagePreference.system,
        deviceLocales: device,
        spanishEnabled: true,
      );
      expect(resolve(const [Locale('es', 'ES')]), const Locale('es'));
      expect(resolve(const [Locale('en', 'GB')]), const Locale('en'));
      expect(resolve(const [Locale('fr'), Locale('en')]), const Locale('en'));
    });

    test('a device that is neither Spanish nor English gets Spanish', () {
      Locale resolve(List<Locale> device) => resolveAppLocale(
        preference: LanguagePreference.system,
        deviceLocales: device,
        spanishEnabled: true,
      );
      expect(resolve(const [Locale('fr')]), const Locale('es'));
      expect(resolve(const [Locale('pt', 'BR')]), const Locale('es'));
      expect(resolve(const []), const Locale('es'));
    });
  });

  group('LanguagePreference storage', () {
    test('round-trips and defaults to System', () {
      for (final preference in LanguagePreference.values) {
        expect(
          LanguagePreference.fromStorage(preference.storageValue),
          preference,
        );
      }
      expect(LanguagePreference.fromStorage(null), LanguagePreference.system);
      expect(LanguagePreference.fromStorage('xx'), LanguagePreference.system);
    });
  });

  test('formatting locales are regional (D108)', () {
    expect(formattingLocaleName(const Locale('es')), 'es_MX');
    expect(formattingLocaleName(const Locale('en')), 'en_US');
  });

  test('Accept-Language is the language-only tag (D103.2)', () {
    expect(acceptLanguageTag(const Locale('es')), 'es');
    expect(acceptLanguageTag(const Locale('en', 'US')), 'en');
  });
}
