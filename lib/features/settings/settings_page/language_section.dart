part of '../settings_page.dart';

/// Idioma (D107.1): Sistema, Español or English. The choice applies at once
/// and is saved on this device. Shown only while Spanish is on (D116).
class _LanguageSection extends ConsumerWidget {
  const _LanguageSection({this.showHeader = true});

  /// The wide layout's detail pane already titles the section.
  final bool showHeader;

  /// Applies the choice here at once, then saves an explicit one to the
  /// account (D107.2); a failure there is silent.
  Future<void> _select(WidgetRef ref, LanguagePreference preference) async {
    final save = ref.read(accountLocaleSaverProvider);
    await ref.read(languagePreferenceProvider.notifier).select(preference);
    if (preference != LanguagePreference.system) await save(preference);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final selected = ref.watch(languagePreferenceProvider);
    final labels = {
      LanguagePreference.system: l10n.languageSystem,
      LanguagePreference.spanish: l10n.languageSpanish,
      LanguagePreference.english: l10n.languageEnglish,
    };
    final card = AppListCard(
      verticalPadding: Grid.twelve,
      children: [
        for (final preference in LanguagePreference.values)
          AppListRow(
            key: Key('settings-language-${preference.storageValue}'),
            title: labels[preference]!,
            trailing: preference == selected
                ? Icon(
                    ColmenisIcons.check,
                    size: 18,
                    color: context.colors.primary,
                  )
                : const SizedBox(width: 18),
            onTap: () => unawaited(_select(ref, preference)),
          ),
      ],
    );
    if (!showHeader) return card;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            Grid.gutter,
            Grid.xs,
            Grid.gutter,
            0,
          ),
          child: Text(
            l10n.settingsLanguageTitle,
            style: Theme.of(context).textTheme.titleSmall,
          ),
        ),
        card,
      ],
    );
  }
}
