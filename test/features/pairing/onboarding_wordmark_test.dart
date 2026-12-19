import 'package:colmenis/features/pairing/pairing_page/onboarding_wordmark.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Future<Image> showWordmark(WidgetTester tester, {required bool dark}) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: SizedBox(
            width: 320,
            height: 320 * 326 / 777,
            child: OnboardingWordmark(dark: dark),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return tester.widget<Image>(find.byType(Image));
  }

  String assetName(Image image) => (image.image as AssetImage).assetName;

  testWidgets('shows the color lockup unaltered on light backgrounds', (
    tester,
  ) async {
    final image = await showWordmark(tester, dark: false);

    expect(assetName(image), 'assets/images/colmenis-wordmark.png');
    expect(image.color, isNull);
    expect(image.colorBlendMode, isNull);
    expect(find.bySemanticsLabel('Colmenis'), findsOneWidget);
  });

  testWidgets('shows the reversed lockup unaltered on dark backgrounds', (
    tester,
  ) async {
    final image = await showWordmark(tester, dark: true);

    expect(assetName(image), 'assets/images/colmenis-wordmark-reversed.png');
    expect(image.color, isNull);
    expect(image.colorBlendMode, isNull);
  });

  testWidgets('draws no effect and schedules no animation frames', (
    tester,
  ) async {
    await showWordmark(tester, dark: false);

    expect(
      find.descendant(
        of: find.byType(OnboardingWordmark),
        matching: find.byType(CustomPaint),
      ),
      findsNothing,
    );
    expect(tester.binding.hasScheduledFrame, isFalse);
  });
}
