import '../../l10n/app_localizations.dart';

/// The name of skin tone [index] (0 is the default yellow, 5 the darkest).
String skinToneLabel(AppLocalizations l10n, int index) => switch (index) {
  1 => l10n.emojiSkinToneLight,
  2 => l10n.emojiSkinToneMediumLight,
  3 => l10n.emojiSkinToneMedium,
  4 => l10n.emojiSkinToneMediumDark,
  5 => l10n.emojiSkinToneDark,
  _ => l10n.emojiSkinToneDefault,
};
