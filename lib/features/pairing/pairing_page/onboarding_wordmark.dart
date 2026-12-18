import 'package:flutter/material.dart';

/// The Colmenis horizontal lockup shown on the welcome screen.
///
/// The brand kit forbids effects and recoloring, so the artwork is drawn as
/// is: the color lockup on light backgrounds, the reversed one on dark.
class OnboardingWordmark extends StatelessWidget {
  /// Whether the wordmark sits on a dark background.
  final bool dark;

  /// Creates the welcome wordmark.
  const OnboardingWordmark({super.key, this.dark = false});

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Colmenis',
      image: true,
      child: ExcludeSemantics(
        child: Image.asset(
          dark
              ? 'assets/images/colmenis-wordmark-reversed.png'
              : 'assets/images/colmenis-wordmark.png',
          fit: BoxFit.contain,
          filterQuality: FilterQuality.medium,
        ),
      ),
    );
  }
}
