/// Whether Spanish is selectable and detected (ADR localization-adr.md, D116).
///
/// Build with `--dart-define=COLMENIS_LOCALIZATION_ES=true` in dev and qas.
/// Off, the app behaves as it always has: English, no Idioma setting, no
/// `Accept-Language` header, and the device language is ignored. It flips on
/// everywhere once the sign-in, channels and settings flows are translated.
const spanishLocalizationCompiled = bool.fromEnvironment(
  'COLMENIS_LOCALIZATION_ES',
);
