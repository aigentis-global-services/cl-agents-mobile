import 'package:flutter/material.dart';

import 'app_colors.dart';
import 'theme_extensions.dart';

/// Name of the first-party Colmenis theme. Colmenis reuses the GitHub Light palette for
/// every base color; the one thing that sets it apart is a branded gradient
/// painted across the app's top section. Mirrors desktop, where the same
/// gradient fills the sidebar canvas — see `data-colmenis-sidebar` in
/// `desktop/src/shared/styles/globals/theme.css`.
///
/// Wire format, kept for compatibility with stored events: the value is the
/// theme name published in the community theme event and shared with desktop.
const colmenisThemeName = 'buzz';

/// Name of the dark counterpart, which reuses the GitHub Dark palette and the
/// dark-tuned gradient stops. Paired with [colmenisThemeName] in `themePairs`, so
/// the two behave as a single "Colmenis" choice under System mode.
///
/// Wire format, kept for compatibility with stored events.
const colmenisDarkThemeName = 'buzz-dark';

/// Whether [themeName] is either half of the Colmenis pair. Both halves enable the
/// gradient so System mode keeps it on across an OS light/dark switch.
bool isColmenisTheme(String themeName) =>
    themeName == colmenisThemeName || themeName == colmenisDarkThemeName;

/// Whether the current widget tree is using the first-party Colmenis treatment.
bool isColmenisThemeContext(BuildContext context) =>
    Theme.of(context).extension<AppColors>()?.topSectionGradient != null;

/// Primary foreground for the mobile top navigation.
///
/// Every theme uses its own [ColorScheme.onSurface]. Colmenis is the exception:
/// its desktop-matching top gradient needs a neutral black or white foreground
/// rather than the accent-derived color scheme foreground.
Color navigationPrimaryForeground(BuildContext context) {
  final scheme = Theme.of(context).colorScheme;
  if (!isColmenisThemeContext(context)) return scheme.onSurface;
  return scheme.brightness == Brightness.dark ? Colors.white : Colors.black;
}

/// Secondary label and placeholder foreground for the mobile top navigation.
Color navigationSecondaryForeground(BuildContext context) {
  final scheme = Theme.of(context).colorScheme;
  if (!isColmenisThemeContext(context)) return scheme.onSurfaceVariant;
  return navigationPrimaryForeground(context).withValues(alpha: 0.4);
}

/// Channel-section label and icon foreground for the mobile side navigation.
///
/// Section labels need more hierarchy than a placeholder. Colmenis therefore uses
/// a stronger neutral over its gradient, while all other themes preserve their
/// established secondary foreground token.
Color navigationSectionForeground(BuildContext context) {
  final scheme = Theme.of(context).colorScheme;
  if (!isColmenisThemeContext(context)) return scheme.onSurfaceVariant;
  return navigationPrimaryForeground(context).withValues(alpha: 0.8);
}

/// Search-field surface for the mobile top navigation.
Color navigationSearchSurface(BuildContext context) {
  return context.controlSurface;
}

/// A low-contrast navigation divider derived from the active theme foreground.
Color navigationDivider(BuildContext context, double opacity) =>
    navigationPrimaryForeground(context).withValues(alpha: opacity);

/// Desktop navigation ink distinguishes read destinations from unread labels.
Color channelNavigationForeground(BuildContext context, {bool unread = false}) {
  final dark = Theme.of(context).brightness == Brightness.dark;
  return unread
      ? (dark ? const Color(0xFFFFFFFF) : const Color(0xFF262626))
      : (dark ? const Color(0xFFC7C7C7) : const Color(0xFF404040));
}

/// Shared desktop section-heading ink.
Color navigationHeadingForeground(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark
    ? const Color(0xFFC7C7C7)
    : const Color(0xFF525252);

/// Section disclosure controls share the heading's foreground role.
Color navigationAccessoryForeground(BuildContext context) =>
    navigationHeadingForeground(context);

/// Muted destinations remain quieter than ordinary rows and section headings.
Color navigationMetadataForeground(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark
    ? const Color(0xFFA4A4A4)
    : const Color(0xFF5F5F5F);
