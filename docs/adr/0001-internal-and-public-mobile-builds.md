# Internal and public mobile builds

The mobile app is built either as a [public build](../../CONTEXT.md#public-build) or as an [internal build](../../CONTEXT.md#internal-build), chosen by an explicit build-time setting, `BUZZ_DISTRIBUTION=internal|public`. Each build trusts exactly one Builderlab, named by `BUZZ_BUILDERLAB_URL`, and sends that Builderlab's relay assertions only to the relays listed in `BUZZ_BUILDERLAB_RELAYS`. With none of these set, the app is a Nostr-only development build. The former `BUZZ_AUTH_DOMAINS`, `BUZZ_ORGANIZATION_URL` and `BUZZ_ORGANIZATION_RELAYS` settings stop the app at startup with a migration error rather than silently produce a Nostr-only build. A public build keeps QR pairing and multiple communities. An internal build takes one or more relay domains and reaches only the communities of its organizations, each on its own host under those domains (`<host_prefix>-<community>.relay.dev.colmenis.ai`): its first screen offers a single "Sign in" button that goes to the organization's single sign-on, with no QR pairing and no way to add a community by link. Once signed in, a member who belongs to several organizations chooses the active organization, and the communities of that organization, from selectors that list what the organization's Builderlab reports (`organizations/list` and `communities/joined`); switching never ends the session. Signing out removes the communities from the device but keeps their key there. Communities that a previous build saved on other relays stay stored but hidden.

We chose this so that an organization's members cannot reach public communities from the organization's app, and the public app cannot reach an organization's communities, while the app keeps a single Builderlab session. The public build needs no knowledge of any organization: an organization's relay already rejects clients that cannot present its Builderlab's assertion, so the public build relies on that rejection instead of a list of organization hosts.

## Considered options

- **One build that supports both Builderlabs at once.** This was the previous design. It needed separate account and organization settings and two concurrent sessions, and it let an organization's app sign in to the public Builderlab from its first screen.
- **Inferring the build kind from the Builderlab URL.** Rejected because it requires a table of known Builderlab hosts in code and breaks for any organization not in that table. The explicit `BUZZ_DISTRIBUTION` setting lets any organization ship its own internal build against its own Builderlab.

## Consequences

Upgrading an internal build that had joined public communities or signed in to the public Builderlab clears that public session and hides those communities. Their saved keys stay on the device.

An internal build has no QR pairing, so it cannot receive a member's key from another device. When the organization's Builderlab already binds an identity to the member, Sign in uses that key from this device or restores it from the Builderlab's key backup. An identity the Builderlab never backed up cannot be restored, and Sign in says so rather than creating a new identity.

On iOS, the native sign-in browser currently opens only Builderlab's own hosts, so an internal build's `BUZZ_BUILDERLAB_URL` must be a Builderlab tenant until that allowlist follows build configuration.

## Amendment (2026-12-20): several relay hosts, organization and community selectors

An internal build used to take exactly one relay host and had no switcher. The organization model gives every community its own host (`<host_prefix>-<community>.relay.<env>.colmenis.ai`), and a person can belong to several organizations, so one fixed host no longer names the communities a member reaches. Changes:

- `BUZZ_BUILDERLAB_RELAYS` of an internal build takes one or more domains and matches each domain and its subdomains, as a public build does. The Colmenis environments set the shared relay domain (`relay.colmenis.ai`, `relay.dev.colmenis.ai`), so every community host is covered. The same rule applies to the iOS notification extension, which receives these domains.
- The relay trust boundary is the domain list plus the Builderlab's admission: assertions go only to hosts under the listed domains, and the Builderlab issues one only for a community the account belongs to. The shared relay root itself is no community and is denied.
- The active organization is derived from the active community (the organization whose host prefix, or whose `organization_id` when the Builderlab reports it, owns the community). Choosing another organization switches to one of its communities, saved on the device or entered through the organization's admission flow, so it never signs out.
- Communities no listed organization claims, and every community while the Builderlab cannot list organizations, stay visible: a Builderlab that predates the organization routes keeps working as a single-community build.
- Joining stays by organization only: there is still no QR pairing and no community link. Members enter communities the Builderlab lists for them.

### A member with no organization

A signed-in account that belongs to no organization and holds no community (`account_status: ACCOUNT_STATUS_NEEDS_ORGANIZATION` on `v1/auth/me`) gets a screen instead of a join: organizations are created in the desktop and web apps, never on mobile (v1). The screen offers "Check again" (re-reads the account, and again when the app returns to the foreground), "Sign out", and an invitation link field.

An invitation is accepted in the browser, on a page of the build's Builderlab or of the single sign-on host beside it (`builderlab.<domain>` pairs with `sso.<domain>`). The app opens such a page only after the member confirms, from a pasted link or from `colmenis://organization-invitation?url=<HTTPS page>`, and never reads, stores or forwards the invitation's token. No universal link is registered yet, so a tapped email link opens the browser, not the app. The app lists no pending invitations: `v1/colmenis/organizations/list` returns only active memberships and no route lists the caller's invitations.
