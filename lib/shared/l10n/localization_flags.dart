/// Whether Spanish is selectable and detected (ADR localization-adr.md, D116).
///
/// Every distributed build turns it on: `config/colmenis/{local,dev,prod}.json`
/// set `COLMENIS_LOCALIZATION_ES=true` (D116, COL-499). A build
/// without it, such as `flutter test`, stays English with no Idioma setting,
/// no `Accept-Language` header, and the device language ignored.
const spanishLocalizationCompiled = bool.fromEnvironment(
  'COLMENIS_LOCALIZATION_ES',
);
