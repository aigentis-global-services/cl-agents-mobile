import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Guards the iOS `.strings` catalogs (ADR localization-adr.md, D110): every
/// English key exists in Spanish with the same format specifiers, nothing
/// extra is left behind in Spanish, and every plain `String(localized:)`
/// literal in the Swift sources has an English entry.
const _tables = <String, List<String>>{
  'ios/Runner': ['Localizable', 'InfoPlist', 'AppShortcuts'],
  'ios/NotificationService': ['Localizable'],
};

final _entry = RegExp(r'"((?:[^"\\]|\\.)*)"\s*=\s*"((?:[^"\\]|\\.)*)"\s*;');
final _specifier = RegExp(r'%(?:\d+\$)?(?:l+d|@|d|s)');

/// The entries of a `.strings` file; a key seen twice goes in [duplicates].
/// Parsing runs while tests are declared, where `expect` is not allowed.
Map<String, String> _parse(String path, List<String> duplicates) {
  final source = File(
    path,
  ).readAsStringSync().replaceAll(RegExp(r'/\*.*?\*/', dotAll: true), '');
  final entries = <String, String>{};
  for (final match in _entry.allMatches(source)) {
    final key = match.group(1)!;
    if (entries.containsKey(key)) duplicates.add('$path: $key');
    entries[key] = match.group(2)!;
  }
  return entries;
}

List<String> _specifiers(String message) => [
  for (final match in _specifier.allMatches(message))
    match.group(0)!.replaceAll(RegExp(r'\d+\$'), ''),
]..sort();

void main() {
  for (final MapEntry(key: target, value: tables) in _tables.entries) {
    for (final table in tables) {
      group('$target $table.strings', () {
        final duplicates = <String>[];
        final en = _parse('$target/en.lproj/$table.strings', duplicates);
        final es = _parse('$target/es.lproj/$table.strings', duplicates);

        test('is not empty', () => expect(en, isNotEmpty));

        test('has no duplicate keys', () => expect(duplicates, isEmpty));

        test('Spanish has every English key', () {
          expect(en.keys.toSet().difference(es.keys.toSet()), isEmpty);
        });

        test('Spanish has no extra keys', () {
          expect(es.keys.toSet().difference(en.keys.toSet()), isEmpty);
        });

        test('Spanish is translated and keeps the format specifiers', () {
          for (final entry in en.entries) {
            final spanish = es[entry.key];
            if (spanish == null) continue;
            expect(spanish.trim(), isNotEmpty, reason: entry.key);
            expect(
              _specifiers(spanish),
              _specifiers(entry.key),
              reason: 'specifiers of ${entry.key}',
            );
          }
        });
      });
    }

    test('$target Swift literals have an English entry', () {
      final en = _parse(
        '$target/en.lproj/Localizable.strings',
        [],
      ).keys.toSet();
      final literal = RegExp(r'String\(localized: "((?:[^"\\]|\\.)*)"\)');
      final missing = <String>{};
      for (final file in Directory(target).listSync(recursive: true)) {
        if (file is! File || !file.path.endsWith('.swift')) continue;
        for (final match in literal.allMatches(file.readAsStringSync())) {
          final key = match.group(1)!;
          // Interpolated keys are formatted by the compiler (`%@`, `%lld`).
          if (key.contains(r'\(')) continue;
          if (!en.contains(key)) missing.add(key);
        }
      }
      expect(missing, isEmpty);
    });
  }
}
