import 'dart:ui';

import 'package:intl/intl.dart';

import 'locale_resolution.dart';

// Locale-aware date and number formats (D108). Every function takes the
// language explicitly and defaults to the one the app shows.
//
// Date data for `es_MX` must be loaded first: `main` calls
// `initializeDateFormatting()`.

/// "Tuesday" / "martes".
DateFormat weekdayFormat(Locale? locale) => DateFormat('EEEE', _name(locale));

/// "Tuesday, March 31" / "martes, 31 de marzo".
DateFormat weekdayMonthDayFormat(Locale? locale) =>
    DateFormat.MMMMEEEEd(_name(locale));

/// "March 31, 2025" / "31 de marzo de 2025".
DateFormat monthDayYearFormat(Locale? locale) =>
    DateFormat.yMMMMd(_name(locale));

/// "2:34 PM" / "2:34 p.m.". An explicit pattern keeps English as it was.
DateFormat messageTimeFormat(Locale? locale) =>
    DateFormat('h:mm a', _name(locale));

/// The end of a status, "Thu, Apr 23 · 2:34 PM" / "jue, 23 abr · 2:34 p.m.".
String formatStatusUntil(DateTime value, [Locale? locale]) {
  final name = _name(locale);
  final pattern = name.startsWith('es')
      ? 'EEE, d MMM · h:mm a'
      : 'EEE, MMM d · h:mm a';
  return DateFormat(pattern, name).format(value);
}

/// A plain number: `1,234.56` in both `en-US` and `es-MX`.
String formatNumber(num value, [Locale? locale]) =>
    NumberFormat.decimalPattern(_name(locale)).format(value);

/// A USD amount (spend and budgets stay in USD, D108): `$1,234.56` in
/// English, `USD 1,234.56` in Spanish.
String formatUsd(num value, [Locale? locale]) {
  final name = _name(locale);
  if (name.startsWith('es')) {
    return 'USD ${NumberFormat('#,##0.00', name).format(value)}';
  }
  return NumberFormat.currency(locale: name, symbol: r'$').format(value);
}

String _name(Locale? locale) =>
    locale == null ? ActiveLocale.formattingName : formattingLocaleName(locale);
