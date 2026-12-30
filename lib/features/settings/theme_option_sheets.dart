import 'dart:async';

import '../../shared/l10n/l10n.dart';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:colmenis/shared/theme/colmenis_icons.dart';

import '../../shared/theme/theme.dart';
import '../../shared/widgets/modal_presentation.dart';
import '../../shared/widgets/duo_toolbar.dart';
import '../../shared/widgets/adaptive_conversation_pane.dart';

const appearanceModeOptions = <({ThemeMode mode, String label, IconData icon})>[
  (mode: ThemeMode.light, label: 'Light', icon: ColmenisIcons.sun),
  (mode: ThemeMode.dark, label: 'Dark', icon: ColmenisIcons.moon),
  (mode: ThemeMode.system, label: 'System', icon: ColmenisIcons.sunMoon),
];

String appearanceModeLabel(AppLocalizations l10n, ThemeMode mode) =>
    switch (mode) {
      ThemeMode.light => l10n.settingsAppearanceLight,
      ThemeMode.dark => l10n.settingsAppearanceDark,
      ThemeMode.system => l10n.settingsAppearanceSystem,
    };

/// The localized name of the chat color at [index].
String chatColorName(AppLocalizations l10n, int index) =>
    switch (chatColorChoices[index].name) {
      'Gray' => l10n.settingsChatColorGray,
      'Chartreuse' => l10n.settingsChatColorChartreuse,
      'Flame' => l10n.settingsChatColorFlame,
      'Magenta' => l10n.settingsChatColorMagenta,
      'Iris' => l10n.settingsChatColorIris,
      'Cobalt' => l10n.settingsChatColorCobalt,
      'Jade' => l10n.settingsChatColorJade,
      final name => name,
    };

Future<void> showAccentColorPickerSheet({
  required BuildContext context,
  required ColorScheme colorScheme,
  required int selectedIndex,
  required ValueChanged<int> onSelected,
}) => showColmenisModalBottomSheet<void>(
  context: context,
  title: context.l10n.settingsChatColor,
  showDragHandle: true,
  builder: (_) => _AccentColorPicker(
    compact:
        DuoToolbarScope.maybeOf(context)?.strip != null &&
        usesConversationPanes(context),
    colorScheme: colorScheme,
    initialIndex: selectedIndex,
    onSelected: onSelected,
  ),
);

class _AccentColorPicker extends HookWidget {
  const _AccentColorPicker({
    required this.colorScheme,
    required this.compact,
    required this.initialIndex,
    required this.onSelected,
  });

  final ColorScheme colorScheme;
  final bool compact;
  final int initialIndex;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    final selected = useState(initialIndex);
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          Grid.gutter,
          Grid.xxs,
          Grid.gutter,
          Grid.xs,
        ),
        child: Align(
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: compact ? 320 : double.infinity,
            ),
            child: GridView.builder(
              key: const ValueKey('accent-selection-grid'),
              shrinkWrap: true,
              primary: false,
              padding: EdgeInsets.zero,
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 4,
                crossAxisSpacing: Grid.xxs,
                mainAxisSpacing: Grid.xs,
              ),
              itemCount: chatColorChoices.length,
              itemBuilder: (context, index) => _AccentSheetOption(
                index: index,
                color: chatColorForScheme(colorScheme, index),
                selected: selected.value == index,
                onTap: () {
                  unawaited(HapticFeedback.selectionClick());
                  selected.value = index;
                  onSelected(index);
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _AccentSheetOption extends StatelessWidget {
  const _AccentSheetOption({
    required this.index,
    required this.color,
    required this.selected,
    required this.onTap,
  });

  final int index;
  final Color color;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    label: context.l10n.settingsChatColorNamed(
      chatColorName(context.l10n, index),
    ),
    button: true,
    selected: selected,
    child: InkResponse(
      key: ValueKey('accent-option-$index'),
      onTap: onTap,
      radius: 36,
      child: Center(
        child: Container(
          key: ValueKey('accent-swatch-$index'),
          width: 64,
          height: 64,
          padding: const EdgeInsets.all(5),
          decoration: BoxDecoration(
            color: color,
            shape: BoxShape.circle,
            border: Border.all(color: context.colors.outlineVariant),
          ),
          child: selected
              ? DecoratedBox(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: color.computeLuminance() > 0.55
                          ? const Color(0xFF111111)
                          : Colors.white,
                      width: 3,
                    ),
                  ),
                )
              : null,
        ),
      ),
    ),
  );
}
