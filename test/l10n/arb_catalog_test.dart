import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Guards the catalogs (ADR localization-adr.md, D110): every English key
/// exists in Spanish, with the same arguments and plural shape, and nothing
/// extra is left behind in Spanish.
Map<String, String> _messages(String path) {
  final json =
      jsonDecode(File(path).readAsStringSync()) as Map<String, dynamic>;
  return {
    for (final entry in json.entries)
      if (!entry.key.startsWith('@')) entry.key: entry.value as String,
  };
}

/// Names of the arguments in an ICU message, including those inside plural
/// and select branches. A brace right after a selector (`other{Agents}`,
/// `=1{…}`) opens a branch, not an argument.
Set<String> _arguments(String message) {
  final names = <String>{};
  final expression = RegExp(
    r'(?<![\w=])\{\s*(\w+)\s*(?:,\s*(plural|select)\b|\})',
  );
  for (final match in expression.allMatches(message)) {
    names.add(match.group(1)!);
  }
  return names;
}

/// The `plural`/`select` blocks must all have an `other` branch.
bool _hasOther(String message) {
  final block = RegExp(r'\{\s*\w+\s*,\s*(plural|select)\s*,');
  return block
      .allMatches(message)
      .every((_) => message.contains(RegExp(r'\bother\s*\{')));
}

void main() {
  final en = _messages('lib/l10n/app_en.arb');
  final es = _messages('lib/l10n/app_es.arb');

  test('every English key exists in Spanish', () {
    expect(en.keys.toSet().difference(es.keys.toSet()), isEmpty);
  });

  test('Spanish has no keys the English template lacks', () {
    expect(es.keys.toSet().difference(en.keys.toSet()), isEmpty);
  });

  test('arguments match per message', () {
    for (final key in en.keys.where(es.containsKey)) {
      expect(_arguments(es[key]!), _arguments(en[key]!), reason: key);
    }
  });

  test('plural and select blocks have an other branch', () {
    for (final entry in [...en.entries, ...es.entries]) {
      expect(_hasOther(entry.value), isTrue, reason: entry.key);
    }
  });

  test('keys are sorted lowerCamelCase and documented in English', () {
    final keys = en.keys.toList();
    expect(keys, [...keys]..sort());
    final raw =
        jsonDecode(File('lib/l10n/app_en.arb').readAsStringSync())
            as Map<String, dynamic>;
    for (final key in keys) {
      expect(key, matches(RegExp(r'^[a-z][a-zA-Z0-9]*$')));
      expect(raw['@$key'], isA<Map<String, dynamic>>(), reason: key);
      expect((raw['@$key'] as Map)['description'], isNotEmpty, reason: key);
    }
  });
}
