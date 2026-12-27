import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import '../../l10n/app_localizations.dart';
import '../../l10n/app_localizations_en.dart';
import 'localization_flags.dart';

export '../../l10n/app_localizations.dart';

/// The delegates every `MaterialApp` host needs (D105).
const List<LocalizationsDelegate<dynamic>> appLocalizationsDelegates = [
  AppLocalizations.delegate,
  GlobalMaterialLocalizations.delegate,
  GlobalWidgetsLocalizations.delegate,
  GlobalCupertinoLocalizations.delegate,
];

/// The locales a host supports. Spanish stays out until the flag is on
/// (D116), so Flutter's own widgets do not turn Spanish on a Spanish device.
List<Locale> supportedAppLocales({bool? spanishEnabled}) =>
    (spanishEnabled ?? spanishLocalizationCompiled)
    ? AppLocalizations.supportedLocales
    : const [Locale('en')];

extension AppLocalizationsContext on BuildContext {
  /// The catalog for this context. A tree without the delegates, such as a
  /// widget test that pumps a bare `MaterialApp`, gets the English source
  /// text (D103.4).
  AppLocalizations get l10n =>
      Localizations.of<AppLocalizations>(this, AppLocalizations) ??
      AppLocalizationsEn();
}
