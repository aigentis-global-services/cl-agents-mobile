import 'dart:ui';

/// The person's Idioma choice (D107.1): Sistema, Español or English.
enum LanguagePreference {
  system('system'),
  spanish('es'),
  english('en');

  const LanguagePreference(this.storageValue);

  /// The value saved in `shared_preferences`.
  final String storageValue;

  /// The saved choice, or [system] when nothing valid is saved.
  static LanguagePreference fromStorage(String? value) =>
      LanguagePreference.values.firstWhere(
        (preference) => preference.storageValue == value,
        orElse: () => LanguagePreference.system,
      );
}

const _spanish = Locale('es');
const _english = Locale('en');

/// The language the UI uses (D103, D107.1).
///
/// With [spanishEnabled] off (D116) it is always English. Otherwise an
/// explicit choice wins. For Sistema, the first device language that is
/// Spanish or English decides; a device that is neither (for example `fr` or
/// `pt-BR`) gets Spanish, the product default (D103.5).
Locale resolveAppLocale({
  required LanguagePreference preference,
  required List<Locale> deviceLocales,
  required bool spanishEnabled,
}) {
  if (!spanishEnabled) return _english;
  switch (preference) {
    case LanguagePreference.spanish:
      return _spanish;
    case LanguagePreference.english:
      return _english;
    case LanguagePreference.system:
      for (final locale in deviceLocales) {
        if (locale.languageCode == 'es') return _spanish;
        if (locale.languageCode == 'en') return _english;
      }
      return _spanish;
  }
}

/// The regional locale `intl` formats with (D108): `es_MX` or `en_US`.
String formattingLocaleName(Locale locale) =>
    locale.languageCode == 'es' ? 'es_MX' : 'en_US';

/// The language-only tag sent as `Accept-Language` (D103.2).
String acceptLanguageTag(Locale locale) => locale.languageCode;

/// The language the app currently shows, readable outside the widget tree
/// (HTTP clients and formatters that have no `BuildContext`).
///
/// `appLocaleProvider` is the only writer. The defaults are what the app does
/// with Spanish off: English and no `Accept-Language` header.
abstract final class ActiveLocale {
  static Locale _locale = _english;
  static String? _acceptLanguage;

  /// The UI language.
  static Locale get locale => _locale;

  /// The regional locale for `intl`.
  static String get formattingName => formattingLocaleName(_locale);

  /// The `Accept-Language` value, or null while Spanish is off (D116).
  static String? get acceptLanguage => _acceptLanguage;

  /// Records the language the provider resolved.
  static void update(Locale locale, {required bool sendsAcceptLanguage}) {
    _locale = locale;
    _acceptLanguage = sendsAcceptLanguage ? acceptLanguageTag(locale) : null;
  }

  /// Back to the Spanish-off defaults, for tests.
  static void reset() => update(_english, sendsAcceptLanguage: false);
}
