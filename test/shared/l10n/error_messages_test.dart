import 'package:colmenis/l10n/app_localizations.dart';
import 'package:colmenis/l10n/app_localizations_en.dart';
import 'package:colmenis/l10n/app_localizations_es.dart';
import 'package:colmenis/shared/l10n/error_messages.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final AppLocalizations en = AppLocalizationsEn();
  final AppLocalizations es = AppLocalizationsEs();

  test('maps code and reason to the catalog (D111.2)', () {
    expect(
      localizedErrorMessage(
        es,
        code: 'authorization_denied',
        reason: 'agent_creation',
      ),
      'No tienes permiso para crear agentes en esta comunidad.',
    );
    expect(
      localizedErrorMessage(
        en,
        code: 'authorization_denied',
        reason: 'agent_creation',
      ),
      'You do not have permission to create agents in this community.',
    );
  });

  test('fills the limit parameter and pluralizes', () {
    String message(int limit) => localizedErrorMessage(
      es,
      code: 'limit_reached',
      reason: 'max_agents_per_member',
      limit: limit,
    )!;
    expect(message(1), 'Llegaste al límite de 1 agente.');
    expect(message(5), 'Llegaste al límite de 5 agentes.');
  });

  test('a code without a reason maps by code alone', () {
    expect(
      localizedErrorMessage(en, code: 'organization_suspended'),
      'The organization of this community is suspended.',
    );
  });

  test('returns null for unknown codes so the caller shows error.message', () {
    expect(localizedErrorMessage(en, code: 'brand_new_code'), isNull);
    expect(
      localizedErrorMessage(en, code: 'limit_reached', reason: 'other'),
      isNull,
    );
    expect(
      localizedErrorMessage(
        en,
        code: 'limit_reached',
        reason: 'max_agents_per_member',
      ),
      isNull,
      reason: 'the limit parameter is required',
    );
  });

  test('every code shown to people has an entry in both languages', () {
    const shown = [
      (code: 'authorization_denied', reason: 'agent_creation', limit: null),
      (code: 'limit_reached', reason: 'max_agents_per_member', limit: 3),
      (code: 'organization_suspended', reason: null, limit: null),
    ];
    for (final entry in shown) {
      for (final l10n in [en, es]) {
        expect(
          localizedErrorMessage(
            l10n,
            code: entry.code,
            reason: entry.reason,
            limit: entry.limit,
          ),
          isNotEmpty,
          reason: '${entry.code}/${entry.reason}',
        );
      }
    }
  });
}
