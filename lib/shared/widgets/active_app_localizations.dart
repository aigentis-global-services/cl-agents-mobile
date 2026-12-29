import '../../l10n/app_localizations.dart';
import '../l10n/active_l10n.dart';

/// The catalog for the language the app shows now, for code that has no
/// `BuildContext` (controllers, models and formatters). English until
/// Spanish is on (D116). Same catalog as `activeL10n`.
AppLocalizations activeAppLocalizations() => activeL10n;
