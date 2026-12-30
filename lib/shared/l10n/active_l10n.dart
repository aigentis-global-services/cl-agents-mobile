import '../../l10n/app_localizations.dart';
import 'locale_resolution.dart';

/// The catalog for the language the app currently shows, for code that has no
/// `BuildContext` (providers and services that word an error). Text built here
/// keeps the language that was active when it was created; widgets should
/// prefer `context.l10n`.
AppLocalizations get activeL10n => lookupAppLocalizations(ActiveLocale.locale);
