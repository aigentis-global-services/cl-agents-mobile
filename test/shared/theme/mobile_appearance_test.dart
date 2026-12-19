import 'package:colmenis/shared/theme/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('desktop surface and text roles match in both modes', () {
    final light = mobileAppearanceTheme(Brightness.light, 'neutral');
    final dark = mobileAppearanceTheme(Brightness.dark, 'neutral');
    expect(light.colorScheme.surface, const Color(0xFFFFFFFF));
    expect(light.colorScheme.onSurface, const Color(0xFF0A0A0A));
    expect(light.colorScheme.onSurfaceVariant, const Color(0xFF646464));
    expect(light.colorScheme.outline, const Color(0xFFE8E8E8));
    expect(dark.colorScheme.surface, const Color(0xFF000000));
    expect(dark.colorScheme.onSurface, const Color(0xFFFFFFFF));
    expect(dark.colorScheme.onSurfaceVariant, const Color(0xFFC7C7C7));
    expect(dark.colorScheme.outline, const Color(0xFF1A1A1A));
  });

  test('brand roles use the Colmenis palette', () {
    final light = mobileAppearanceTheme(Brightness.light, 'neutral');
    final dark = mobileAppearanceTheme(Brightness.dark, 'neutral');
    expect(colmenisNavy, const Color(0xFF0A2431));
    expect(colmenisHoney, const Color(0xFFDDA04A));
    expect(colmenisWhite, const Color(0xFFFFFFFF));
    // Navy is the brand ink in light mode; white carries it in dark mode.
    expect(light.colorScheme.primary, colmenisNavy);
    expect(light.colorScheme.onPrimary, colmenisWhite);
    expect(dark.colorScheme.primary, colmenisWhite);
    expect(dark.colorScheme.onPrimary, const Color(0xFF000000));
    // Honey is the brand accent. Dark mode also uses it for links (9.6:1 on
    // black); light mode keeps its blue link role because Honey on white is
    // only 2.3:1.
    expect(light.extension<AppColors>()!.accent, colmenisHoney);
    expect(dark.extension<AppColors>()!.accent, colmenisHoney);
    expect(dark.colorScheme.tertiary, colmenisHoney);
    expect(light.colorScheme.tertiary, const Color(0xFF0B5FA8));
  });

  for (final brightness in Brightness.values) {
    test('chat colors do not recolor controls in $brightness', () {
      final base = mobileAppearanceTheme(brightness, 'neutral');
      for (final accent in accentColors) {
        final theme = mobileAppearanceTheme(brightness, accent.wireValue);
        expect(theme.colorScheme, base.colorScheme);
        final fill = theme.extension<ChatColors>()!.outgoing;
        final foreground = theme.extension<ChatColors>()!.foreground;
        final a = fill.computeLuminance();
        final b = foreground.computeLuminance();
        final ratio = a > b ? (a + .05) / (b + .05) : (b + .05) / (a + .05);
        expect(ratio, greaterThanOrEqualTo(4.5));
      }
    });
  }
}
