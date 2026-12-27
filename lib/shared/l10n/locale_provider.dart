import 'package:flutter/widgets.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../theme/theme_provider.dart';
import 'locale_resolution.dart';
import 'localization_flags.dart';

export 'locale_resolution.dart' show ActiveLocale, LanguagePreference;

/// `shared_preferences` key of the Idioma choice (D107.1), named like
/// desktop's `colmenis-locale.v1`.
const languagePreferenceKey = 'colmenis-locale.v1';

/// Whether Spanish selection and detection are on (D116). Tests override it.
final spanishLocalizationEnabledProvider = Provider<bool>(
  (ref) => spanishLocalizationCompiled,
);

/// The device's preferred languages, kept current while the app runs.
final deviceLocalesProvider =
    NotifierProvider<DeviceLocalesNotifier, List<Locale>>(
      DeviceLocalesNotifier.new,
    );

class DeviceLocalesNotifier extends Notifier<List<Locale>>
    with WidgetsBindingObserver {
  @override
  List<Locale> build() {
    final binding = WidgetsBinding.instance..addObserver(this);
    ref.onDispose(() => binding.removeObserver(this));
    return binding.platformDispatcher.locales;
  }

  @override
  void didChangeLocales(List<Locale>? locales) {
    state = locales ?? WidgetsBinding.instance.platformDispatcher.locales;
  }
}

/// The saved Idioma choice. Ignored while Spanish is off.
final languagePreferenceProvider =
    NotifierProvider<LanguagePreferenceNotifier, LanguagePreference>(
      LanguagePreferenceNotifier.new,
    );

class LanguagePreferenceNotifier extends Notifier<LanguagePreference> {
  @override
  LanguagePreference build() => LanguagePreference.fromStorage(
    ref.read(savedPrefsProvider).getString(languagePreferenceKey),
  );

  /// Applies [preference] now and saves it.
  Future<void> select(LanguagePreference preference) async {
    state = preference;
    await ref
        .read(savedPrefsProvider)
        .setString(languagePreferenceKey, preference.storageValue);
  }
}

/// The language the UI uses (D103, D107.1), also published to [ActiveLocale]
/// for code without a `BuildContext`. Writing it here is idempotent: the
/// value is a pure function of the provider's inputs.
final appLocaleProvider = Provider<Locale>((ref) {
  final enabled = ref.watch(spanishLocalizationEnabledProvider);
  final locale = resolveAppLocale(
    preference: ref.watch(languagePreferenceProvider),
    deviceLocales: ref.watch(deviceLocalesProvider),
    spanishEnabled: enabled,
  );
  ActiveLocale.update(locale, sendsAcceptLanguage: enabled);
  return locale;
});
