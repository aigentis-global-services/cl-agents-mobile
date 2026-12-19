# Rename KEEP list

The app, its code and its documentation are named Colmenis. A few strings
from the product's earlier name remain because other systems already store or
verify them. Each lives behind a named constant with a "wire format" comment;
do not add new ones. Changing any of them needs a coordinated change with
desktop, the relay, Builderlab or the push gateway, plus a plan for the data
already stored.

## Nostr events stored on relays

| Value | Constant | Why it stays |
| --- | --- | --- |
| `buzz://` links | `legacyDeepLinkScheme` (`lib/shared/deeplink/deep_link_scheme.dart`), iOS `Info.plist`, `AndroidManifest.xml` | Messages, QR codes and web handoff pages already carry them. The app opens them and writes only `colmenis://`. |
| `buzz.solo` | `soloChannelLabel` (Dart `channel.dart`, Swift `ColmenisPushPresentationCache`) | NIP-CL label of Solo chats. |
| `buzz.agent.instructions` | `agentInstructionsArtifactType` | Artifact type and UUIDv5 seed of channel agent instructions. |
| `Buzz Huddle (buzz.huddles/v1)` | `huddleDescriptionPrefix` | Description of a Huddle's hidden backing channel; desktop matches the prefix. |
| `buzz:custom-emoji` | `customEmojiSetDTag` | d-tag of a member's custom emoji set. |
| `buzz:workflow` | `workflowTagName`, Swift `PushLease` | Tag the relay puts on workflow messages. |
| `buzz-me-kit-v1` | `MeGroups.tag` | Personal project and chat placement record shared with desktop. |
| `#buzz-anim=` | `_animatedAvatarSeparator` | Fragment of animated avatar URLs in profiles. |
| `buzz.codex/codex` | `_codexRuntime` | Runtime id desktop publishes for Codex agents. |
| `buzz`, `buzz-dark` | `colmenisThemeName`, `colmenisDarkThemeName` | Theme names in the community theme event shared with desktop. The picker shows "Colmenis". |

## Builderlab, relay and push gateway protocols

| Value | Constant | Why it stays |
| --- | --- | --- |
| `buzz:nostr-identity`, `buzz-nostr-identity` | `nostrIdentityAudience`, `nostrIdentityProtocol` | Signed into the identity binding event. Builderlab accepts these and the `colmenis` values; `TODO(rename-cleanup)` marks the switch. |
| `/buzz` | `nostrIdentityCallbackPath` | Builderlab web page that receives the binding result. |
| `buzz/nsec-backup/v1`, `buzz/nsec-backup/aad/v1` | HPKE `info` (Swift, Kotlin), `_backupAadLabel` | Key backups already stored are sealed with these labels. |
| `buzz-push-v1` | `pushLeaseExtension` | NIP-11 extension relays advertise for push leases. |
| `buzz.push.*.v1`, `https://push.buzz.xyz` | `ColmenisPushTranscript` | App Attest transcript domains and the fixed NIP-PL audience origin; protocol bytes, never contacted. |

## Data and third-party content

| Value | Where | Why it stays |
| --- | --- | --- |
| `/buzzies/` in avatar URLs | `agent_avatar_catalog.dart`, `_beesCdnPath` | Paths of the Bees avatar pack on the avatars CDN. |
| `brand-topbuzz` glyph | `assets/fonts/TablerIcons.ttf` | Third-party Tabler icon font. |
| Test vectors | `test-fixtures/*.json`, `ios/ColmenisPushKit/Tests/.../Fixtures` | Cross-client and push gateway vectors, replayed byte for byte. |

## History

`docs/adr/` records decisions as they were made, and git keeps the changelog
from before the fork. `LICENSE`, the vendored libsecp256k1 sources and
`MODIFICATIONS.md` keep the upstream attribution required by Apache-2.0.
