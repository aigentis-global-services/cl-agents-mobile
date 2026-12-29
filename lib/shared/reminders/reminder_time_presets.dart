/// Reminder time presets shared by the "Remind me later" sheet.
///
/// Mirrors `desktop/src/features/reminders/lib/timePresets.ts` — same labels,
/// same "always strictly in the future" guarantee.
library;

import '../../l10n/app_localizations.dart';
import '../../l10n/app_localizations_en.dart';

class ReminderTimePreset {
  final String Function(AppLocalizations l10n) _text;
  final int Function() getTimestamp;

  const ReminderTimePreset({
    required String Function(AppLocalizations l10n) text,
    required this.getTimestamp,
  }) : _text = text;

  /// The English label, for logs and tests.
  String get label => labelFor(AppLocalizationsEn());

  /// The label in the language of [l10n].
  String labelFor(AppLocalizations l10n) => _text(l10n);
}

int _nowSeconds() => DateTime.now().millisecondsSinceEpoch ~/ 1000;

/// Next occurrence of [dayOffset] days from now at 9am local time. If that
/// instant is already past, roll to the following day so the result is
/// always in the future.
int nextDayAt9am(int dayOffset, {DateTime? now}) {
  final current = now ?? DateTime.now();
  var target = DateTime(
    current.year,
    current.month,
    current.day + dayOffset,
    9,
  );
  if (!target.isAfter(current)) {
    target = DateTime(target.year, target.month, target.day + 1, 9);
  }
  return target.millisecondsSinceEpoch ~/ 1000;
}

/// Days until next Monday (1-7), matching the desktop preset semantics.
int daysUntilNextMonday(DateTime now) {
  final days = (DateTime.monday - now.weekday) % 7;
  return days == 0 ? 7 : days;
}

final List<ReminderTimePreset> reminderTimePresets = [
  ReminderTimePreset(
    text: (l10n) => l10n.remindersPreset30Minutes,
    getTimestamp: () => _nowSeconds() + 30 * 60,
  ),
  ReminderTimePreset(
    text: (l10n) => l10n.remindersPreset1Hour,
    getTimestamp: () => _nowSeconds() + 60 * 60,
  ),
  ReminderTimePreset(
    text: (l10n) => l10n.remindersPreset3Hours,
    getTimestamp: () => _nowSeconds() + 3 * 60 * 60,
  ),
  ReminderTimePreset(
    text: (l10n) => l10n.remindersPresetTomorrow,
    getTimestamp: () => nextDayAt9am(1),
  ),
  ReminderTimePreset(
    text: (l10n) => l10n.remindersPresetNextMonday,
    getTimestamp: () => nextDayAt9am(daysUntilNextMonday(DateTime.now())),
  ),
];

/// Combine a picked date and time into a future Unix timestamp (seconds), or
/// null when the instant is not strictly in the future — the shared guard for
/// the custom picker so a past time never fires immediately.
int? combineCustomDateTime(DateTime date, int hour, int minute) {
  final target = DateTime(date.year, date.month, date.day, hour, minute);
  final timestamp = target.millisecondsSinceEpoch ~/ 1000;
  if (timestamp <= _nowSeconds()) return null;
  return timestamp;
}
