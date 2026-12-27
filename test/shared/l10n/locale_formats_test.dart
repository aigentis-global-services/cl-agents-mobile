import 'dart:ui';

import 'package:colmenis/features/channels/date_formatters.dart';
import 'package:colmenis/shared/l10n/locale_formats.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

int _ts(DateTime local) => local.millisecondsSinceEpoch ~/ 1000;

void main() {
  setUpAll(() => initializeDateFormatting());

  const es = Locale('es');
  const en = Locale('en');
  final now = DateTime(2026, 4, 23, 14, 30);

  test('day headings follow the locale (D108)', () {
    final older = _ts(DateTime(2026, 4, 16, 9));
    final lastYear = _ts(DateTime(2025, 3, 31, 9));
    final weekday = _ts(DateTime(2026, 4, 21, 9));
    expect(formatDayHeading(weekday, now: now, locale: en), 'Tuesday');
    expect(formatDayHeading(weekday, now: now, locale: es), 'martes');
    expect(
      formatDayHeading(older, now: now, locale: es),
      'jueves, 16 de abril',
    );
    expect(
      formatDayHeading(lastYear, now: now, locale: es),
      '31 de marzo de 2025',
    );
    expect(formatDayHeading(lastYear, now: now, locale: en), 'March 31, 2025');
  });

  test('message time uses the regional 12-hour clock', () {
    final afternoon = _ts(DateTime(2026, 4, 23, 14, 34));
    expect(formatMessageTime(afternoon, locale: en), '2:34 PM');
    expect(formatMessageTime(afternoon, locale: es), '2:34 p.\u202Fm.');
  });

  test('status end time keeps its English shape and localizes Spanish', () {
    final until = DateTime(2026, 4, 23, 14, 34);
    expect(formatStatusUntil(until, en), 'Thu, Apr 23 · 2:34 PM');
    expect(formatStatusUntil(until, es), 'jue, 23 abr · 2:34 p.\u202Fm.');
  });

  test('numbers use the regional separators and the currency code', () {
    expect(formatNumber(1234.56, en), '1,234.56');
    expect(formatNumber(1234.56, es), '1,234.56');
    expect(formatUsd(1234.56, en), r'$1,234.56');
    expect(formatUsd(1234.56, es), 'USD 1,234.56');
  });
}
