import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:colmenis/shared/theme/theme.dart';
import 'package:colmenis/shared/widgets/frosted_app_bar.dart';
import 'package:colmenis/shared/widgets/frosted_scaffold.dart';
import 'package:colmenis/shared/widgets/navigation_backdrop.dart';

const _colmenisGradient = LinearGradient(
  begin: Alignment.topCenter,
  end: Alignment.bottomCenter,
  colors: [Color(0xFFE6E6B6), Color(0xFFC4D0DA)],
);

void main() {
  group('Colmenis theme catalog entries', () {
    test('keep the stored community theme names', () {
      // Wire format shared with desktop through the community theme event.
      expect(colmenisThemeName, 'buzz');
      expect(colmenisDarkThemeName, 'buzz-dark');
    });

    test('show the product name in the picker', () {
      expect(findTheme(colmenisThemeName)!.displayName, 'Colmenis');
      expect(findTheme(colmenisDarkThemeName)!.displayName, 'Colmenis Dark');
      expect(findTheme('github-light')!.displayName, 'Github Light');
    });

    test('both halves are in the catalog', () {
      expect(findTheme(colmenisThemeName), isNotNull);
      expect(findTheme(colmenisDarkThemeName), isNotNull);
    });

    test('borrow the GitHub palettes', () {
      final colmenis = findTheme(colmenisThemeName)!;
      final github = findTheme('github-light')!;
      expect(colmenis.bg, github.bg);
      expect(colmenis.fg, github.fg);
      expect(colmenis.comment, github.comment);

      final colmenisDark = findTheme(colmenisDarkThemeName)!;
      final githubDark = findTheme('github-dark')!;
      expect(colmenisDark.bg, githubDark.bg);
      expect(colmenisDark.fg, githubDark.fg);
      expect(colmenisDark.comment, githubDark.comment);
    });

    test('are a light/dark pair', () {
      expect(findTheme(colmenisThemeName)!.isDark, isFalse);
      expect(findTheme(colmenisDarkThemeName)!.isDark, isTrue);
      expect(themePairFor(colmenisThemeName), colmenisDarkThemeName);
      expect(themePairFor(colmenisDarkThemeName), colmenisThemeName);
    });

    test('appear as a single System-mode option labelled "Colmenis"', () {
      final paired = themeGroups().paired.map((t) => t.name);
      expect(paired, contains(colmenisThemeName));
      expect(paired, isNot(contains(colmenisDarkThemeName)));
      expect(pairedThemeLabel(colmenisThemeName), 'Colmenis');
    });

    test('resolve across brightnesses like any other pair', () {
      expect(
        effectiveTheme(colmenisThemeName, ThemeMode.dark)?.name,
        colmenisDarkThemeName,
      );
      expect(
        effectiveTheme(colmenisDarkThemeName, ThemeMode.light)?.name,
        colmenisThemeName,
      );
    });
  });

  group('theme threading', () {
    Widget harness(ThemeData theme) => MaterialApp(
      theme: theme,
      home: Builder(
        builder: (context) => FrostedScaffold(
          backgroundGradient: context.appColors.topSectionGradient,
          appBar: const FrostedAppBar(title: Text('Home'), alwaysFrosted: true),
          body: const SizedBox.expand(),
        ),
      ),
    );

    testWidgets('AppTheme carries the gradient to the top section', (
      tester,
    ) async {
      await tester.pumpWidget(
        harness(AppTheme.light(topSectionGradient: _colmenisGradient)),
      );

      final background = tester.widget<DecoratedBox>(
        find.byKey(const ValueKey('frosted-scaffold-pinned-gradient')),
      );
      expect((background.decoration as BoxDecoration).gradient, isNotNull);
      expect(find.byType(NavigationBackdrop), findsOneWidget);
    });

    testWidgets('non-Colmenis themes keep the frosted surface fill', (
      tester,
    ) async {
      await tester.pumpWidget(harness(AppTheme.light()));

      expect(
        find.byKey(const ValueKey('frosted-scaffold-pinned-gradient')),
        findsNothing,
      );
      expect(find.byType(NavigationBackdrop), findsOneWidget);
    });

    testWidgets('Colmenis section labels use 80% neutral foreground', (
      tester,
    ) async {
      await tester.pumpWidget(
        harness(AppTheme.light(topSectionGradient: _colmenisGradient)),
      );

      final context = tester.element(find.text('Home'));
      expect(
        navigationSectionForeground(context),
        Colors.black.withValues(alpha: 0.8),
      );
    });

    testWidgets('navigation roles inherit non-Colmenis theme tokens', (
      tester,
    ) async {
      const primaryForeground = Color(0xFF123456);
      const secondaryForeground = Color(0xFF789ABC);
      const searchSurface = Color(0xFFDEF012);
      final theme = ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.purple).copyWith(
          onSurface: primaryForeground,
          onSurfaceVariant: secondaryForeground,
          surfaceContainerHighest: searchSurface,
        ),
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          home: const Scaffold(body: SizedBox()),
        ),
      );

      final context = tester.element(find.byType(SizedBox));
      expect(navigationPrimaryForeground(context), primaryForeground);
      expect(navigationSecondaryForeground(context), secondaryForeground);
      expect(navigationSectionForeground(context), secondaryForeground);
      expect(navigationSearchSurface(context), const Color(0xFFF0F0F0));
      expect(
        navigationDivider(context, 0.15),
        primaryForeground.withValues(alpha: 0.15),
      );
    });
  });

  group('isColmenisTheme', () {
    test('matches only the Colmenis pair', () {
      expect(isColmenisTheme(colmenisThemeName), isTrue);
      expect(isColmenisTheme(colmenisDarkThemeName), isTrue);
      expect(isColmenisTheme('github-light'), isFalse);
      expect(isColmenisTheme(''), isFalse);
    });
  });
}
