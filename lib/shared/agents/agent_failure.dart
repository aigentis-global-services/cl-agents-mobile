import '../../l10n/app_localizations.dart';
import '../../l10n/app_localizations_en.dart';
import '../widgets/active_app_localizations.dart';

export '../widgets/active_app_localizations.dart';

/// A [StateError] whose message the person reads. [message] is the English
/// text; [localized] words the same failure in another language, so a
/// controller can keep a plain string and still follow the Idioma choice.
class AgentFailure extends StateError {
  AgentFailure(String Function(AppLocalizations l10n) text)
    : _text = text,
      super(text(AppLocalizationsEn()));

  final String Function(AppLocalizations l10n) _text;

  String localized(AppLocalizations l10n) => _text(l10n);
}
