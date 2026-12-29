import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:colmenis/shared/theme/colmenis_icons.dart';

import '../theme/theme.dart';
import 'colmenis_navigation_metrics.dart';
import 'duo_toolbar.dart';
import 'ios_glass_navigation_button.dart';
import '../l10n/l10n.dart';

/// A titled sheet header with balanced actions and an exactly centered title.
class ColmenisSheetHeader extends StatelessWidget {
  const ColmenisSheetHeader({
    super.key,
    this.title,
    this.titleKey,
    this.leading,
    this.trailing,
    this.onClose,
    this.showDragHandle = false,
  });

  final String? title;
  final Key? titleKey;
  final Widget? leading;
  final Widget? trailing;

  /// Overrides route dismissal while retaining the standard close control.
  final VoidCallback? onClose;
  final bool showDragHandle;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(
        top: Grid.xxs,
        left: Grid.gutter,
        right: Grid.gutter,
        bottom: Grid.xs,
      ),
      child: SizedBox(
        height: colmenisNavigationRowHeight,
        child: Stack(
          alignment: Alignment.topCenter,
          children: [
            if (showDragHandle) const _SheetDragHandle(),
            if (title case final title?)
              Positioned(
                left: 64,
                right: 64,
                bottom: 0,
                height: 44,
                child: Center(
                  child: Text(
                    title,
                    key: titleKey ?? const ValueKey('colmenis-sheet-title'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: context.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            if (trailing != null || !DuoSheetCloseScope.of(context))
              Align(
                alignment: Alignment.bottomRight,
                child: trailing ?? _SheetCloseButton(onClose: onClose),
              ),
            if (leading case final leading?)
              Align(alignment: Alignment.bottomLeft, child: leading),
          ],
        ),
      ),
    );
  }
}

class _SheetCloseButton extends StatelessWidget {
  const _SheetCloseButton({this.onClose});
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) {
    void closeSheet() {
      unawaited(HapticFeedback.lightImpact());
      if (onClose != null) {
        onClose!();
      } else {
        Navigator.of(context).pop();
      }
    }

    if (Theme.of(context).platform == TargetPlatform.iOS) {
      return IosGlassNavigationButton(
        key: const ValueKey('colmenis-sheet-ios-glass-close'),
        icon: IosGlassNavigationIcon.close,
        semanticLabel: context.l10n.commonCloseSheet,
        onPressed: closeSheet,
        width: colmenisNavigationActionSize,
        height: colmenisNavigationActionSize,
        foregroundColor: context.colors.primary,
      );
    }

    return SizedBox.square(
      dimension: colmenisNavigationActionSize,
      child: IconButton(
        tooltip: context.l10n.commonCloseSheet,
        onPressed: closeSheet,
        style: IconButton.styleFrom(
          padding: EdgeInsets.zero,
          backgroundColor: context.colors.surfaceContainerHighest,
          foregroundColor: context.colors.primary,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(Radii.dialog),
          ),
        ),
        icon: const Icon(ColmenisIcons.x, size: 24),
      ),
    );
  }
}

class _SheetDragHandle extends StatelessWidget {
  const _SheetDragHandle();

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: MaterialLocalizations.of(context).modalBarrierDismissLabel,
      container: true,
      button: true,
      onTap: () => Navigator.of(context).pop(),
      child: Container(
        key: const ValueKey('colmenis-sheet-drag-handle'),
        width: 32,
        height: 4,
        decoration: BoxDecoration(
          color: context.colors.onSurfaceVariant.withValues(alpha: 0.4),
          borderRadius: BorderRadius.circular(Radii.full),
        ),
      ),
    );
  }
}
