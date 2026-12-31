# Modifications

Derived from Block, Inc.'s Buzz (Apache-2.0); renamed and modified by aiGentis.

`LICENSE` and all upstream copyright headers ("Copyright 2026 Block, Inc.")
are unchanged. Modified by aiGentis - Gentis Global Services, 2026. Colmenis
Mobile is developed independently; upstream changes are no longer merged.

- Product name: the app, its code and its documentation are named Colmenis.
  The Dart package is `colmenis` (and `colmenis_secp256k1`), the iOS Swift
  package is `ColmenisPushKit`, the Android Kotlin package is
  `com.colmenis.mobile` and the iOS app binary is `Colmenis.app`.
- App identifiers: Android `applicationId` and the iOS release bundle
  identifier are `com.colmenis.mobile`; the iOS debug bundle identifier is
  `com.colmenis.dev.mobile`. App group and keychain access group follow the
  bundle identifier. The browser sign-in callback scheme is
  `com.colmenis.mobile`.
- Deep links use `colmenis://`. Links with the scheme used before the rename
  still open, because messages already stored on relays carry them.
- Build-time defines are `COLMENIS_*` (`config/colmenis/*.json`).
- Builderlab account routes are under `/api/goose/v1/colmenis/`.
- The iOS and Android sign-in allow-lists accept only exact Colmenis
  Builderlab hosts and the `/api/goose/v1/auth/login` path. Release builds
  allow only `builderlab.colmenis.ai`; the dev and local hosts are compiled in
  for Debug builds only (`#if DEBUG` on iOS, `BuildConfig.DEBUG` on Android).
- Internal build defines per environment in `config/colmenis/`, with
  `mobile-run-colmenis` and `mobile-build-android-colmenis` recipes. Default
  hosted community suffix for builds without a Builderlab is
  `relay.colmenis.ai`.
- Brand (REQ-001): app icons, adaptive icon, splash screens and the in-app
  mark and wordmark come from the Colmenis A1 v3.1 brand kit; light `primary`
  is Navy `#0A2431`, the `AppColors` accent and dark-mode `tertiary` are
  Honey `#DDA04A`.
- Wire-format values that relays, Builderlab, the push gateway or other
  clients already store or verify keep their original strings behind named
  constants. They are listed in [docs/REBRAND_KEEP.md](docs/REBRAND_KEEP.md).
- Localization foundation (COL-297): `flutter_localizations` and `gen_l10n` with
  ARB catalogs in `lib/l10n/`, an Idioma setting and `Accept-Language` behind
  `COLMENIS_LOCALIZATION_ES`, locale-aware date and number formats in
  `lib/shared/l10n/`, `CFBundleLocalizations` (iOS) and `locales_config.xml`
  (Android).
- Remote agent errors (COL-262): refusals are worded by `error.code` and
  registration status, a setup whose activation the server refuses can be
  discarded, new agents are listed before their profile is published, and a
  missing model status is not reported as a failed save.
- Agent avatar packs (data residency, 2026-12-27): the pack images and
  animations load from `assets.colmenis.ai` instead of Block's CDN, with the
  same paths and unmodified files. Pictures saved with the earlier address are
  mapped to the new host when read; stored profiles are not rewritten.
