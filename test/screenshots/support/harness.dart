/// Renders one screen in every requested device, theme and language and writes
/// the PNGs under `build/ui-screenshots/`.
///
/// These files do not end in `_test.dart`, so `flutter test` and the CI test
/// shards skip them; `.github/workflows/ui-screenshots.yml` runs them.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:colmenis/features/channels/channel_detail_page.dart';
import 'package:colmenis/shared/l10n/l10n.dart';
import 'package:colmenis/shared/l10n/locale_resolution.dart';
import 'package:colmenis/shared/theme/theme.dart';
import 'package:colmenis/shared/widgets/colmenis_toast_host.dart';
import 'package:colmenis/shared/widgets/ios_navigation_metrics.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:hooks_riverpod/misc.dart';
import 'package:intl/date_symbol_data_local.dart';

const outputDirectory = 'build/ui-screenshots';
const _emojiFamily = 'NotoColorEmoji';

class Device {
  const Device(this.id, this.size, this.pixelRatio, this.top, this.bottom);

  final String id;
  final Size size;
  final double pixelRatio;

  /// Safe-area insets in logical pixels.
  final double top;
  final double bottom;
}

const iphone = Device('iphone', Size(390, 844), 3, 47, 34);
const android = Device('android', Size(412, 915), 2.625, 24, 24);

class Variant {
  const Variant(this.device, this.brightness, this.language);

  final Device device;
  final Brightness brightness;
  final String language;

  Locale get locale =>
      language == 'es' ? const Locale('es', 'MX') : const Locale('en');

  AppLocalizations get l10n => lookupAppLocalizations(Locale(language));

  String get theme => brightness == Brightness.dark ? 'dark' : 'light';

  String get id => '${device.id}-$theme-$language';
}

List<Variant> _variants({required bool english}) => [
  for (final language in ['es', if (english) 'en'])
    for (final device in [iphone, android])
      for (final brightness in Brightness.values)
        Variant(device, brightness, language),
];

/// What one variant of a screen needs.
class Shot {
  const Shot({required this.overrides, required this.home, this.act});

  final List<Override> overrides;
  final Widget home;

  /// Brings the screen to the captured state, for example by opening a sheet.
  final Future<void> Function(WidgetTester tester)? act;
}

Future<void> setUpScreenshots() async {
  TestWidgetsFlutterBinding.ensureInitialized();
  await initializeDateFormatting();
  await _loadFonts();
}

Future<void> _loadFonts() async {
  Future<ByteData> file(String path) async =>
      ByteData.sublistView(await File(path).readAsBytes());
  Future<void> load(String family, List<Future<ByteData>> fonts) async {
    final loader = FontLoader(family);
    fonts.forEach(loader.addFont);
    await loader.load();
  }

  final manifest =
      jsonDecode(await rootBundle.loadString('FontManifest.json')) as List;
  for (final entry in manifest.cast<Map<String, dynamic>>()) {
    await load(entry['family'] as String, [
      for (final font in (entry['fonts'] as List).cast<Map<String, dynamic>>())
        rootBundle.load(font['asset'] as String),
    ]);
  }
  final material =
      '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts';
  await load('Roboto', [
    for (final weight in ['Regular', 'Medium', 'Bold'])
      file('$material/Roboto-$weight.ttf'),
  ]);
  for (final family in [
    '.SF UI Text',
    '.SF UI Display',
    'CupertinoSystemText',
    'CupertinoSystemDisplay',
    '.AppleSystemUIFont',
  ]) {
    await load(family, [rootBundle.load('assets/fonts/InterVariable.ttf')]);
  }
  await load('monospace', [
    rootBundle.load('assets/fonts/GeistMono-Variable.ttf'),
  ]);
  const emoji = '/usr/share/fonts/truetype/noto/NotoColorEmoji.ttf';
  if (File(emoji).existsSync()) await load(_emojiFamily, [file(emoji)]);
}

ThemeData _theme(Brightness brightness) {
  final theme = mobileAppearanceTheme(brightness, defaultCommunityTheme.accent);
  return theme.copyWith(
    textTheme: theme.textTheme.apply(fontFamilyFallback: [_emojiFamily]),
  );
}

/// Lets real asynchronous work (assets, image decoding) run between frames.
/// Bounded, so an endless animation cannot hang a capture.
Future<void> settle(WidgetTester tester, {int frames = 25}) async {
  for (var i = 0; i < frames; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 4)),
    );
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// Declares the screen [id]. [build] is called once per variant.
void screen(
  String id, {
  required String area,
  required Future<Shot> Function(Variant variant) build,
  bool english = false,
  String? note,
}) {
  testWidgets(id, (tester) async {
    final errors = <String>[];
    final previousOnError = FlutterError.onError;
    FlutterError.onError = (details) =>
        errors.add(details.exceptionAsString().split('\n').first);
    debugDisableShadows = false;
    try {
      for (final variant in _variants(english: english)) {
        errors.clear();
        String? failure;
        try {
          await _capture(tester, id, variant, await build(variant));
          if (find.byType(ErrorWidget).evaluate().isNotEmpty) {
            failure = 'A widget failed to build';
          }
        } catch (error) {
          failure = '$error'.split('\n').first;
        }
        _record(
          id,
          area,
          variant,
          note: note,
          errors: errors,
          failure: failure,
        );
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(minutes: 2));
        while (tester.takeException() != null) {}
      }
    } finally {
      debugDisableShadows = true;
      FlutterError.onError = previousOnError;
      tester.view.reset();
      tester.platformDispatcher.clearPlatformBrightnessTestValue();
    }
  });
}

Future<void> _capture(
  WidgetTester tester,
  String id,
  Variant variant,
  Shot shot,
) async {
  final device = variant.device;
  tester.view.devicePixelRatio = device.pixelRatio;
  tester.view.physicalSize = device.size * device.pixelRatio;
  final padding = FakeViewPadding(
    top: device.top * device.pixelRatio,
    bottom: device.bottom * device.pixelRatio,
  );
  tester.view.padding = padding;
  tester.view.viewPadding = padding;
  tester.platformDispatcher.platformBrightnessTestValue = variant.brightness;
  ActiveLocale.update(variant.locale);

  final boundary = GlobalKey();
  final navigator = GlobalKey<NavigatorState>();
  await tester.pumpWidget(
    ProviderScope(
      key: UniqueKey(),
      retry: (_, _) => null,
      overrides: shot.overrides,
      child: RepaintBoundary(
        key: boundary,
        child: MaterialApp(
          navigatorKey: navigator,
          debugShowCheckedModeBanner: false,
          theme: _theme(variant.brightness),
          locale: variant.locale,
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: supportedAppLocales(spanishEnabled: true),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: true),
            child: ColmenisToastHost(
              child: IosNavigationMetricsHost(
                child: AppMarkdownTheme(
                  child: MobileHuddleShell(
                    navigatorKey: navigator,
                    child: child!,
                  ),
                ),
              ),
            ),
          ),
          home: shot.home,
        ),
      ),
    ),
  );
  await settle(tester);
  final act = shot.act;
  if (act != null) {
    await act(tester);
    await settle(tester);
  }

  final render = boundary.currentContext!.findRenderObject()!;
  await tester.runAsync(() async {
    final image = await (render as RenderRepaintBoundary).toImage(
      pixelRatio: device.pixelRatio,
    );
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    File('$outputDirectory/${_file(id, variant)}')
      ..createSync(recursive: true)
      ..writeAsBytesSync(bytes!.buffer.asUint8List());
  });
}

String _file(String id, Variant variant) => '$id/${variant.id}.png';

void _record(
  String id,
  String area,
  Variant variant, {
  required String? note,
  required List<String> errors,
  required String? failure,
}) {
  File('$outputDirectory/meta/$id--${variant.id}.json')
    ..createSync(recursive: true)
    ..writeAsStringSync(
      jsonEncode({
        'screen': id,
        'area': area,
        'device': variant.device.id,
        'width': variant.device.size.width,
        'height': variant.device.size.height,
        'pixelRatio': variant.device.pixelRatio,
        'theme': variant.theme,
        'language': variant.language,
        'renderedPlatform': 'android',
        'file': _file(id, variant),
        'note': ?note,
        if (errors.isNotEmpty) 'renderWarnings': errors.toSet().toList(),
        'failure': ?failure,
      }),
    );
}

/// [page] pushed onto a route, so it has the back control it has in the app.
Widget pushed(Widget page) => Opener(
  open: (context, _) => unawaited(
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page)),
  ),
);

/// Removes focus, which hides the text selection handle.
Future<void> unfocus(WidgetTester tester) async =>
    FocusManager.instance.primaryFocus?.unfocus();

/// Shows [child] and then runs [open] once, for sheets and dialogs.
class Opener extends ConsumerStatefulWidget {
  const Opener({required this.open, this.child, super.key});

  final void Function(BuildContext context, WidgetRef ref) open;
  final Widget? child;

  @override
  ConsumerState<Opener> createState() => _OpenerState();
}

class _OpenerState extends ConsumerState<Opener> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      // Give providers behind the sheet a frame to resolve first.
      Timer(const Duration(milliseconds: 300), () {
        if (mounted) widget.open(context, ref);
      });
    });
  }

  @override
  Widget build(BuildContext context) => widget.child ?? const Scaffold();
}
