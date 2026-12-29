import 'dart:convert';
import 'dart:io';

import 'package:colmenis/l10n/app_localizations.dart';
import 'package:colmenis/l10n/app_localizations_en.dart';
import 'package:colmenis/l10n/app_localizations_es.dart';
import 'package:colmenis/shared/l10n/error_messages.dart';
import 'package:flutter_test/flutter_test.dart';

/// `test/fixtures/error_codes.json` is the shared list of every
/// `error.code` and `error.reason` BuilderLab and the runtime return
/// (localization ADR D111). A new code in the fixture fails here until the
/// catalog has its text.
void main() {
  final fixture =
      jsonDecode(File('test/fixtures/error_codes.json').readAsStringSync())
          as Map<String, dynamic>;
  final services = (fixture['services'] as Map<String, dynamic>)
      .cast<String, Map<String, dynamic>>();
  final AppLocalizations en = AppLocalizationsEn();
  final AppLocalizations es = AppLocalizationsEs();

  // Codes whose server message already names the specific problem; without a
  // known reason the client shows `error.message` (see localizedErrorMessage).
  final verbatim = <String>{
    for (final service in services.values)
      ...(service['verbatim_message_codes'] as List<dynamic>? ?? const [])
          .cast<String>(),
  };
  const sampleLimit = 3;

  test('every code of both services has a catalog text', () {
    final codes = <String>{
      for (final service in services.values)
        ...(service['codes'] as List<dynamic>).cast<String>(),
    }..removeAll(verbatim);
    expect(codes, isNotEmpty);
    for (final code in codes) {
      for (final l10n in [en, es]) {
        expect(
          localizedErrorMessage(l10n, code: code, limit: sampleLimit),
          isNotEmpty,
          reason: code,
        );
      }
    }
  });

  test('verbatim codes keep the server message', () {
    for (final code in verbatim) {
      expect(localizedErrorMessage(en, code: code), isNull, reason: code);
    }
  });

  test('every code and reason pair has a catalog text', () {
    final pairs = [
      for (final service in services.values)
        for (final entry
            in (service['reasons'] as List<dynamic>? ?? const [])
                .cast<Map<String, dynamic>>())
          (code: entry['code'] as String, reason: entry['reason'] as String),
    ];
    expect(pairs, isNotEmpty);
    for (final pair in pairs) {
      for (final l10n in [en, es]) {
        expect(
          localizedErrorMessage(
            l10n,
            code: pair.code,
            reason: pair.reason,
            limit: sampleLimit,
          ),
          isNotEmpty,
          reason: '${pair.code}/${pair.reason}',
        );
      }
    }
  });
}
