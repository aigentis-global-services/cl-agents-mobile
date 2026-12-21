# Changelog

All notable changes to Colmenis Mobile are recorded here. The history before
the fork is kept in git.

## Unreleased

- Rename the app, its packages, identifiers and documentation to Colmenis.
  Android and iOS app identifiers change to `com.colmenis.mobile`
  (`com.colmenis.dev.mobile` for iOS debug builds), so the app installs as a
  new app next to earlier builds.
- Deep links use `colmenis://`; links written before the rename still open.
- Build-time defines are `COLMENIS_*`.
- Adopt the Colmenis mobile asset kit v1 and sign in once on a device without
  the account key.
- Internal builds accept several relay domains, one host per community, and
  offer organization and community selectors that switch without signing out
  (ADR 0001 amendment).
- Internal builds show a screen for a signed-in account with no organization:
  organizations are created on desktop or web, and an invitation link can be
  pasted or opened from `colmenis://organization-invitation` (COL-319).
