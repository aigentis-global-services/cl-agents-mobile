part of '../theme_picker_page.dart';

const _appearanceOrder = [ThemeMode.light, ThemeMode.dark, ThemeMode.system];
const _appearanceMotionDuration = Duration(milliseconds: 150);
const _appearanceMotionCurve = Cubic(0.23, 1, 0.32, 1);

class _ThemePreviewExperience extends HookConsumerWidget {
  const _ThemePreviewExperience();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final inRail = DuoToolbarScope.maybeOf(context)?.strip != null;
    final stored = ref.read(communityThemeProvider);
    final draftMode = useState(stored.mode);
    final draftAccent = useState(chatColorIndex(stored.accent));
    final platformBrightness = MediaQuery.platformBrightnessOf(context);
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final brightness = switch (draftMode.value) {
      ThemeMode.light => Brightness.light,
      ThemeMode.dark => Brightness.dark,
      ThemeMode.system => platformBrightness,
    };
    final selectedEntry = findTheme(
      brightness == Brightness.dark ? colmenisDarkThemeName : colmenisThemeName,
    )!;
    final selectedBaseScheme = brightness == Brightness.dark
        ? darkColorScheme
        : lightColorScheme;

    void cycleAppearance() {
      final index = _appearanceOrder.indexOf(draftMode.value);
      unawaited(HapticFeedback.selectionClick());
      draftMode.value = _appearanceOrder[(index + 1) % _appearanceOrder.length];
    }

    void chooseColor() => showAccentColorPickerSheet(
      context: context,
      colorScheme: selectedBaseScheme,
      selectedIndex: draftAccent.value,
      onSelected: (index) => draftAccent.value = index,
    );

    void applySelection() {
      unawaited(HapticFeedback.mediumImpact());
      ref
          .read(communityThemeProvider.notifier)
          .setPreference(
            CommunityThemePreference(
              theme: draftMode.value == ThemeMode.dark
                  ? colmenisDarkThemeName
                  : colmenisThemeName,
              accent: chatColorChoices[draftAccent.value].wireValue,
              followSystem: draftMode.value == ThemeMode.system,
            ),
          );
      Navigator.of(context).pop();
    }

    void close() {
      unawaited(HapticFeedback.lightImpact());
      Navigator.of(context).pop();
    }

    final scaffold = FrostedScaffold(
      useUtilitySurfaceTheme: true,
      appBar: FrostedAppBar(
        automaticallyImplyLeading: false,
        centerTitle: true,

        nativeLeading: IosNavigationAction(
          label: context.l10n.settingsPreviewClose,
          symbol: 'xmark',
          onPressed: close,
        ),
        nativeActions: [
          IosNavigationAction(
            label: context.l10n.settingsPreviewSet,
            onPressed: applySelection,
          ),
        ],
        leading: _ThemePreviewCloseButton(onPressed: close),
        title: Text(context.l10n.settingsPreviewTitle),
        actions: [_ThemePreviewSetButton(onPressed: applySelection)],
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(height: frostedAppBarHeight(context)),
          Expanded(
            child: _ThemePreviewPage(
              theme: selectedEntry,
              mode: draftMode.value,
              accentIndex: draftAccent.value,
              platformBrightness: platformBrightness,
            ),
          ),
          if (inRail) SizedBox(height: frostedAppBarHeight(context)),
          if (!inRail)
            SafeArea(
              top: false,
              minimum: const EdgeInsets.only(bottom: Grid.xs),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                  Grid.gutter,
                  Grid.twelve,
                  Grid.gutter,
                  0,
                ),
                child: Row(
                  children: [
                    SizedBox(
                      width: 64,
                      child: _PreviewSheetCircleAction(
                        key: const ValueKey(
                          'theme-preview-accent-action-button',
                        ),
                        semanticLabel: context.l10n.settingsChatColor,
                        color: chatColorForScheme(
                          selectedBaseScheme,
                          draftAccent.value,
                        ),
                        onTap: chooseColor,
                      ),
                    ),
                    Expanded(
                      child: Text(
                        appearanceModeLabel(context.l10n, draftMode.value),
                        textAlign: TextAlign.center,
                      ),
                    ),
                    SizedBox(
                      width: 64,
                      child: _AppearanceCycleAction(
                        mode: draftMode.value,
                        reduceMotion: reduceMotion,
                        onTap: cycleAppearance,
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
    final portal = useMemoized(() => OverlayPortalController()..show());
    return OverlayPortal(
      overlayLocation: OverlayChildLocation.rootOverlay,
      controller: portal,
      overlayChildBuilder: (context) {
        final scope = DuoToolbarScope.maybeOf(context);
        final strip = scope?.strip;
        if (strip == null) return const SizedBox.shrink();
        final window =
            View.of(context).physicalSize / View.of(context).devicePixelRatio;
        final wide = usesConversationPanes(
          context,
          strip: strip,
          windowSize: window,
        );
        final controls = [
          _PreviewSheetCircleAction(
            key: const ValueKey('theme-preview-accent-action-button'),
            semanticLabel: context.l10n.settingsChatColor,
            color: chatColorForScheme(selectedBaseScheme, draftAccent.value),
            onTap: chooseColor,
          ),
          _AppearanceCycleAction(
            mode: draftMode.value,
            reduceMotion: reduceMotion,
            onTap: cycleAppearance,
          ),
        ];
        if (wide) {
          return Positioned(
            left: strip.side == FoldStripSide.left ? strip.width : 0,
            right: strip.side == FoldStripSide.right ? strip.width : 0,
            bottom: mobileTabBarBottom(context),
            height: mobileTabBarHeight,
            child: Offstage(
              offstage:
                  !(scope?.active ?? true) ||
                  !(ModalRoute.isCurrentOf(context) ?? true),
              child: Row(
                key: const ValueKey('theme-preview-bottom-row'),
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  controls[0],
                  const SizedBox(width: Grid.xs),
                  controls[1],
                ],
              ),
            ),
          );
        }
        return Positioned(
          left:
              IosNavigationMetrics.of(
                context,
              ).railCenter(window, strip.rect.center.dx) -
              32,
          top: strip.rect.bottom - strip.bottomClearance - 132,
          width: 64,
          child: Offstage(
            offstage:
                !(scope?.active ?? true) ||
                !(ModalRoute.isCurrentOf(context) ?? true),
            child: Column(
              key: const ValueKey('theme-preview-rail-bottom'),
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  height: 60,
                  child: _PreviewSheetCircleAction(
                    key: const ValueKey('theme-preview-accent-action-button'),
                    semanticLabel: context.l10n.settingsChatColor,
                    color: chatColorForScheme(
                      selectedBaseScheme,
                      draftAccent.value,
                    ),
                    onTap: chooseColor,
                  ),
                ),
                SizedBox(
                  height: 60,
                  child: _AppearanceCycleAction(
                    mode: draftMode.value,
                    reduceMotion: reduceMotion,
                    onTap: cycleAppearance,
                  ),
                ),
              ],
            ),
          ),
        );
      },
      child: scaffold,
    );
  }
}

class _ThemePreviewPage extends StatelessWidget {
  const _ThemePreviewPage({
    required this.theme,
    required this.mode,
    required this.accentIndex,
    required this.platformBrightness,
  });

  final ThemeColors theme;
  final ThemeMode mode;
  final int accentIndex;
  final Brightness platformBrightness;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(
      Grid.gutter,
      Grid.xxs,
      Grid.gutter,
      DuoToolbarScope.maybeOf(context)?.strip != null ? Grid.xxs : 0,
    ),
    child: DecoratedBox(
      key: ValueKey('theme-preview-page-${theme.name}'),
      decoration: BoxDecoration(
        color: context.colors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(Radii.container),
      ),
      child: Padding(
        padding: const EdgeInsets.all(Grid.xs),
        child: FittedBox(
          key: ValueKey('theme-full-preview-${theme.name}'),
          fit: BoxFit.contain,
          alignment: Alignment.center,
          child: _ThemeDevicePairPreview(
            theme: theme,
            mode: mode,
            accentIndex: accentIndex,
            platformBrightness: platformBrightness,
          ),
        ),
      ),
    ),
  );
}

class _ThemeDevicePairPreview extends StatelessWidget {
  const _ThemeDevicePairPreview({
    required this.theme,
    required this.mode,
    required this.accentIndex,
    required this.platformBrightness,
  });

  final ThemeColors theme;
  final ThemeMode mode;
  final int accentIndex;
  final Brightness platformBrightness;

  @override
  Widget build(BuildContext context) {
    final brightness = switch (mode) {
      ThemeMode.light => Brightness.light,
      ThemeMode.dark => Brightness.dark,
      ThemeMode.system => platformBrightness,
    };
    final previewTheme = mobileAppearanceTheme(
      brightness,
      chatColorChoices[accentIndex].wireValue,
    );

    return Row(
      key: ValueKey('theme-device-pair-preview-${theme.name}'),
      mainAxisSize: MainAxisSize.min,
      children: [
        _PreviewDeviceFrame(
          key: ValueKey('theme-full-home-${theme.name}'),
          theme: previewTheme,
          semanticLabel: context.l10n.settingsHomePreview,
          child: const _FigmaHomeScreen(),
        ),
        const SizedBox(width: 72),
        _PreviewDeviceFrame(
          key: ValueKey('theme-full-chat-${theme.name}'),
          theme: previewTheme,
          semanticLabel: context.l10n.settingsChatPreview,
          child: const _FigmaChatScreen(),
        ),
      ],
    );
  }
}

class _ThemePreviewCloseButton extends StatelessWidget {
  const _ThemePreviewCloseButton({required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    if (defaultTargetPlatform == TargetPlatform.iOS) {
      return IosGlassNavigationButton(
        key: const ValueKey('theme-preview-close'),
        icon: IosGlassNavigationIcon.close,
        semanticLabel: context.l10n.settingsPreviewClosePreview,
        onPressed: onPressed,
        width: 44,
        height: 44,
        foregroundColor: navigationPrimaryForeground(context),
      );
    }
    return SizedBox.square(
      dimension: 44,
      child: IconButton(
        key: const ValueKey('theme-preview-close'),
        tooltip: context.l10n.settingsPreviewClosePreview,
        onPressed: onPressed,
        style: IconButton.styleFrom(
          padding: EdgeInsets.zero,
          backgroundColor: context.colors.surfaceContainerHighest,
          foregroundColor: navigationPrimaryForeground(context),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(Radii.dialog),
          ),
        ),
        icon: const Icon(ColmenisIcons.x, size: 24),
      ),
    );
  }
}

class _ThemePreviewSetButton extends StatelessWidget {
  const _ThemePreviewSetButton({required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final foreground = navigationPrimaryForeground(context);
    if (defaultTargetPlatform == TargetPlatform.iOS) {
      return IosGlassNavigationAction(
        key: const ValueKey('theme-preview-set'),
        label: context.l10n.settingsPreviewSet,
        width: 64,
        height: 44,
        foregroundColor: foreground,
        onPressed: onPressed,
      );
    }
    return Material(
      key: const ValueKey('theme-preview-set'),
      color: context.colors.surfaceContainerHighest,
      borderRadius: BorderRadius.circular(Radii.full),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onPressed,
        child: SizedBox(
          height: 44,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: Grid.xs),
            child: Center(
              child: Text(
                context.l10n.settingsPreviewSet,
                style: context.textTheme.labelLarge?.copyWith(
                  color: foreground,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PreviewSheetCircleAction extends StatelessWidget {
  const _PreviewSheetCircleAction({
    super.key,
    required this.semanticLabel,
    required this.onTap,
    required this.color,
  });

  final String semanticLabel;
  final VoidCallback onTap;
  final Color color;

  @override
  Widget build(BuildContext context) {
    if (defaultTargetPlatform == TargetPlatform.iOS) {
      return IosGlassNavigationButton(
        icon: IosGlassNavigationIcon.colorSwatch,
        semanticLabel: semanticLabel,
        onPressed: onTap,
        width: 64,
        height: 54,
        controlSize: 54,
        buttonCenterX: 32,
        foregroundColor: context.colors.onSurface,
        swatchColor: color,
      );
    }
    return Semantics(
      label: semanticLabel,
      button: true,
      child: InkResponse(
        onTap: onTap,
        radius: 30,
        child: Center(
          child: SizedBox.square(
            dimension: 54,
            child: Container(
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                color: context.colors.surfaceContainerHighest,
                shape: BoxShape.circle,
                border: Border.all(
                  color: context.colors.outlineVariant,
                  strokeAlign: BorderSide.strokeAlignOutside,
                ),
              ),
              child: DecoratedBox(
                key: const ValueKey('theme-preview-accent-swatch'),
                decoration: BoxDecoration(color: color, shape: BoxShape.circle),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _AppearanceCycleAction extends StatelessWidget {
  const _AppearanceCycleAction({
    required this.mode,
    required this.reduceMotion,
    required this.onTap,
  });

  final ThemeMode mode;
  final bool reduceMotion;
  final VoidCallback onTap;

  IconData get _icon => switch (mode) {
    ThemeMode.light => ColmenisIcons.sun,
    ThemeMode.dark => ColmenisIcons.moon,
    ThemeMode.system => ColmenisIcons.sunMoon,
  };

  IosGlassNavigationIcon get _iosIcon => switch (mode) {
    ThemeMode.light => IosGlassNavigationIcon.sun,
    ThemeMode.dark => IosGlassNavigationIcon.moon,
    ThemeMode.system => IosGlassNavigationIcon.systemAppearance,
  };

  @override
  Widget build(BuildContext context) {
    final semanticLabel = context.l10n.settingsAppearanceModeHint(
      appearanceModeLabel(context.l10n, mode),
    );
    if (defaultTargetPlatform == TargetPlatform.iOS) {
      return IosGlassNavigationButton(
        key: const ValueKey('theme-preview-appearance-action-button'),
        icon: _iosIcon,
        semanticLabel: semanticLabel,
        onPressed: onTap,
        width: 64,
        height: 54,
        controlSize: 54,
        buttonCenterX: 32,
        foregroundColor: context.colors.onSurface,
      );
    }
    return Semantics(
      label: semanticLabel,
      button: true,
      child: InkResponse(
        key: const ValueKey('theme-preview-appearance-action-button'),
        onTap: onTap,
        radius: 30,
        child: Container(
          width: 54,
          height: 54,
          decoration: BoxDecoration(
            color: context.colors.surfaceContainerHighest,
            shape: BoxShape.circle,
            border: Border.all(color: context.colors.outlineVariant),
          ),
          child: AnimatedSwitcher(
            key: const ValueKey('theme-preview-appearance-switcher'),
            duration: reduceMotion ? Duration.zero : _appearanceMotionDuration,
            switchInCurve: _appearanceMotionCurve,
            switchOutCurve: Curves.easeInOutCubic,
            layoutBuilder: (currentChild, previousChildren) => Stack(
              alignment: Alignment.center,
              children: [...previousChildren, ?currentChild],
            ),
            transitionBuilder: (child, animation) => FadeTransition(
              opacity: animation,
              child: ScaleTransition(
                scale: Tween(begin: 0.82, end: 1.0).animate(animation),
                child: child,
              ),
            ),
            child: Icon(
              _icon,
              key: ValueKey('theme-appearance-${mode.name}'),
              size: 24,
              color: context.colors.onSurface,
            ),
          ),
        ),
      ),
    );
  }
}
