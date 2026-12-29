# Changelog

All notable changes to Colmenis Mobile are recorded here. The history before
the fork is kept in git.

## Unreleased

- Internal builds no longer open the hidden connection menu on the Sign in landing (two-finger double tap or accessibility action) and reject every incoming pairing code except a desktop recovery code, so no identity can enter outside organization sign-in. Ported from block/buzz-mobile e29805fb (#339).
- Agents lists pending agent proposals (drafts that an agent submitted on your
  behalf) with a count badge. A new-agent proposal opens as an editable form
  (name, purpose, instructions, channels, model and effort, with the catalog's
  recommendation and each model's availability) that you can save, accept or
  reject; accepting creates and attests the agent and adds it to the listed
  channels. An agent change opens as a read-only review with Approve and
  Reject. It talks to the runtime's `*-agent-draft` Beekeeper routes and the
  recommendation fields of `get-model-catalog` (`docs/server-contract.md` in
  the workspace, COL-447 and COL-448).
- A relay request that started under a previous login can no longer present its saved key with the next account's relay assertion: identity lookups and assertion requests are bound to the login that was current when they were requested, and a result that arrives after a sign-out or account switch is dropped instead of reused. Ported from block/buzz-mobile 66118797 (#343, with the login-bound request check of #366).
- Channels get a Files screen (channel details, Files): folders and breadcrumbs,
  upload from the document picker, new folder, rename or move, delete with
  confirmation, download and open, indexing state badges, live updates, and
  for owners and admins the knowledge switch and the upload setting. Guests and
  archived channels are read-only. It talks to the relay's channel-files routes
  (`docs/architecture/channel-knowledge-adr.md` in the workspace).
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
- Message edits (kind 40003) now apply only when the edit is signed by the original message's signer, or by the author a relay-signed message names (`actor` or first `p` tag, once the relay's NIP-11 signing key confirms the relay signed it). A third party's edit can no longer change how someone else's message renders, and an edit's target is its first `e` tag. Owner edits of an agent's messages are not applied yet. Ported by hand, security behaviour only, from block/buzz-mobile ca0e4423 (block/buzz#9887).
