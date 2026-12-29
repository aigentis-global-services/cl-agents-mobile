import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../l10n/locale_resolution.dart';
import 'hosted_relay_auth.dart';

/// Saves an explicit Idioma choice to the signed-in accounts (D107.2).
/// Sistema is not saved: the account keeps its last explicit language.
/// Tests override it.
final accountLocaleSaverProvider =
    Provider<Future<void> Function(LanguagePreference)>((ref) {
      return (preference) async {
        if (preference == LanguagePreference.system) return;
        final clients = [
          ref.read(builderlabAccountProvider),
          ref.read(organizationAccountProvider),
        ];
        for (final client in clients) {
          await client?.saveLocale(preference.storageValue);
        }
      };
    });
