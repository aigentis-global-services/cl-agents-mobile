import 'package:flutter/cupertino.dart';

import '../theme/theme.dart';
import '../l10n/l10n.dart';

/// Borderless community address field used by both landing and Add entry.
class IosCommunityLinkInput extends StatelessWidget {
  const IosCommunityLinkInput({
    super.key,
    required this.controller,
    this.focusNode,
    this.inputKey = const Key('community-link-input'),
    this.placeholder,
    this.autofocus = false,
    this.enabled = true,
    this.onChanged,
    this.onSubmitted,
  });

  final TextEditingController controller;
  final FocusNode? focusNode;
  final Key inputKey;
  final String? placeholder;
  final bool autofocus;
  final bool enabled;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;

  @override
  Widget build(BuildContext context) => CupertinoTextField(
    key: inputKey,
    controller: controller,
    focusNode: focusNode,
    autofocus: autofocus,
    enabled: enabled,
    placeholder: placeholder ?? context.l10n.commonCommunityLinkPlaceholder,
    placeholderStyle: context.textTheme.titleLarge?.copyWith(
      color: CupertinoColors.placeholderText.resolveFrom(context),
    ),
    keyboardType: TextInputType.url,
    textInputAction: TextInputAction.go,
    autocorrect: false,
    enableSuggestions: false,
    padding: const EdgeInsets.symmetric(vertical: Grid.xs),
    style: context.textTheme.titleLarge?.copyWith(
      color: context.colors.onSurface,
    ),
    cursorColor: context.colors.primary,
    decoration: null,
    onChanged: onChanged,
    onSubmitted: onSubmitted,
  );
}
