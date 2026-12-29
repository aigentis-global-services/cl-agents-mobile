import 'package:flutter/material.dart';

import '../../../shared/l10n/l10n.dart';

import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../../../shared/me/me_assistants.dart';
import '../../../shared/theme/theme.dart';
import 'me_assistant_list.dart';

/// Opens immediately with cached assistants; first-load progress stays in-sheet.
class MeAssistantPickerSheet extends ConsumerWidget {
  const MeAssistantPickerSheet({
    super.key,
    required this.selected,
    this.onSelected,
  });
  final String? selected;
  final ValueChanged<String>? onSelected;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final assistants = ref.watch(meAssistantsProvider);
    if (assistants.value case final choices?) {
      return MeAssistantList(
        choices: choices,
        selected: selected,
        onSelected: onSelected,
      );
    }
    return SizedBox(
      height: 240,
      child: Center(
        child: assistants.hasError
            ? TextButton(
                onPressed: () => ref.invalidate(meAssistantsProvider),
                child: Text(context.l10n.channelsMeRetryLoadingAgents),
              )
            : Padding(
                padding: const EdgeInsets.all(Grid.gutter),
                child: CircularProgressIndicator(
                  semanticsLabel: context.l10n.channelsMeLoadingAgents,
                ),
              ),
      ),
    );
  }
}
