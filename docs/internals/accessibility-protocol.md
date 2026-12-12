# Accessibility protocol reference

This page records the AXP/DTX contracts used by the native physical backend and their provenance. For normal commands and selector behavior, use [native accessibility](../guides/direct-accessibility.md).

The exact service is `com.apple.accessibility.axAuditDaemon.remoteAXService`. The older `remoteserver.shim.remote` audit service is not an interchangeable full-tree endpoint. Advertising a service does not establish working authorization or transport.

## Session and request flow

The host answers `hostAPIVersion` with 7 and requires device API version 26. Those are protocol versions, not the iOS release number.

After attempting `clientNeedsAccessibility: true`, requests are keyed archives passed to `processDataFromHost:`. Semantic responses arrive separately through `processDataFromRemoteDevice:`; DTX call acknowledgements are not semantic results.

| Request | Type/action | Purpose |
| --- | --- | --- |
| Application root | Type 1, positive PID | Get the application's translation token |
| Descendant snapshot | Type 2, attribute 52 | Read native snapshot data |
| Settable query | Type 3, attribute 53 | Whether an element's value can be set (`set-value`) |
| Frontmost application | Type 4 | Foreground selection: a simulator's, an Apple TV's, and since 2026-12-01 a phone's and an iPad's, beside the centre hit ([foreground selection](../guides/direct-accessibility.md#foreground-selection-on-a-device)). An answer with no result or a refusal names no application |
| Live attributes | Type 5, IDs 21/25/27/32, plus 28 for `wait --until focused` | Frame, identifier, enabled, visible and focused state |
| Point selection | Type 6 | Select a native identity/process at a logical point; client type 2 (container) for the display-centre process hit and for the hit tests that measure a window's place (`WindowPlace`), 0 for element hits. With client type 0 the device answers error 8 at a point where no element is; `hit` reads that as no element and asks once more with client type 2 for the enclosing container ([`hit`](../guides/direct-accessibility.md#what-a-tap-would-reach-hit)) |
| Press | Type 7, action 5 | One native press |
| Scroll-to-visible | Type 7, action 11 | One native scroll request |
| Escape (`back`) | Type 7, action 2 | Sent to the element a container hit test answers at the application's centre ([`back`](../guides/direct-accessibility.md#going-back-back)) |
| Show context menu (`window left\|right\|top\|bottom`) | Type 7, action 13 | Sent to an iPad window's `Zoom-button`: opens the tiling menu a held Zoom opens ([tiling](../guides/direct-accessibility.md#tiling-a-window-to-one-half)). The number is Apple's: an `AXPTranslatorRequest` built on the Mac with action 13 describes itself as `AXPActionShowContextMenu` (every number 0 to 30 was described that way on 2026-12-03, nothing sent; 4 is perform-custom-action, 7 to 10 scroll left, right, to first and to last, 14 an announcement's completion, 17 previous page, 18 and above none). The Mac's own `accessibilityPerformShowMenu` sends no action: it reads the traits and the activation point and draws a menu on the Mac |
| (not sent) | Type 7, action 1 decrement, 3 increment, 6 and 12 page down and up, 16 next page, 15 magic tap | Read from the Mac's `AccessibilityPlatformTranslation` (`AXPMacPlatformElement`'s actions, 2026-12-02); escape went back a navigation level in Settings on a simulator ([record](../verification/simulators.md#window-controls-the-escape-action-and-a-permission-alerts-buttons-research-2026-12-02)) |
| Set value | Type 8, attribute 53, parameter `value` | Replace an element's whole value |

On an Apple TV, simulated or physical, the tree also reads attribute 19 (focused UI element) on the application to mark the focused node ([other families](../guides/apple-tv.md#focus-in-the-tree-and-in-waits)). The same requests go to a simulator through CoreSimulator instead of DTX ([simulator input](../guides/simulator-input.md#how-it-works)).

Snapshot options request attributes `[2001,2002,2003,2004,5019,2006,2025,5003,5004,3003]`, parent-to-child traversal, depth 48 and child/array caps 512. A simulator session leaves 2025 (visibility) out after a full-depth snapshot came back empty, and reads live attribute 32 instead: each element's for `tree` and the other full readers, only the selector's matches' for a lookup, and none for `hit` and `launch --wait-front`'s look ([simulator input](../guides/simulator-input.md#how-it-works)). Host normalization separately bounds the tree at 32 levels and at 2048 nodes for a whole read; `tree` returns at most `--max-nodes` of them (default 512) and marks a larger tree `truncated` ([how large a tree can be](../guides/direct-accessibility.md#how-large-a-tree-can-be)).

Outgoing token encoding preserves unsigned 64-bit object identity, bounded opaque data and Apple's wire spelling `didPopuldateAppInfo`. Tokens are not exposed as public reusable handles.

## Response matching

Only one semantic request is outstanding per session. The reader first checks bounded response metadata; unrelated request types are ignored without expanding their results. This matters because unrelated type-11 notifications observed during point selection contained non-finite values.

Matching replies still require valid archives, finite relevant values, expected request/attribute/status and appropriate target identity. Application roots must retain positive PID/object identity and application flag. Snapshots are followed by another application lookup.

Type-5 replies can have nil associated translation, and type-7 replies have nil translation. There is no demonstrated sequence/target correlator for those nil results. A supplied translation must match; the single-request guard does not eliminate every delayed same-type reply risk.

A native Boolean/integer 0/1 action result is different from UI effect. Selector guards and postconditions are described in [direct-accessibility.md](../guides/direct-accessibility.md).

## DTX framing

`AccessibilityDTX` checks message headers before body reads, exact payload/auxiliary lengths, fragment correlation and supported kinds.

- Maximum body: 16 MiB; maximum fragments: 64.
- A fragmented initial header declares combined size without carrying the body.
- Subsequent fragments must agree on identifiers, conversation, channel, reply expectation and count; sizes must sum exactly.
- Payload kinds: acknowledgement 0, invocation 2, archived object 3, error 4. Raw DATA 1 and unsupported/compressed kinds fail.
- Auxiliary dictionaries use low-byte tag `0xf0`. Upper header metadata is opaque; observed values included `0x3f0` and `0xb9f0`. It is never an allocation size.

An earlier type mapping confused object/error values; literal wire fixtures now check them independently. Reply correlation alone does not make an error reply successful.

## Data-only archive decoding

Incoming archives are interpreted as data, never instantiated as device-supplied Objective-C classes. The typed internal representation preserves opaque tokens for fresh requests. The public inspector redacts opaque data to byte counts and remains structural.

| Bound | Limit |
| --- | --- |
| Input per archive | 16 MiB |
| Nested archives | Four total |
| Expanded values / archive table | 100000 each |
| Expanded content | 32 MiB |
| Public wrapper depth | 64 |
| Internal protocol wrapper depth | 512 |
| Raw binary-plist object count | One million |

Validation rejects cycles, dangling references, invalid classes, mismatched dictionary arrays, duplicate decoded keys, non-finite numbers and invalid UID widths/values. Traversal uses a bounded explicit work stack rather than unbounded Swift recursion. These custom limits do not audit Foundation's parser allocations.

Snapshot normalization validates declared children, native rectangles and scalar metadata. Repeated identities on distinct paths remain occurrences; foreign-process references are allowed only as explicit leaf references, not foreign subtrees, except at the root: a hosted process (web content) answers rooted at its host's `AXRemoteElement`, which is accepted with the process's own elements beneath ([web content](../guides/direct-accessibility.md#web-content)). Geometry stays in logical points; there is no inferred XCUIElementType or generic hittability mapping.

## Saving and inspecting a callback

Current offline inspection is available without a device or helper:

```sh
manzanero decode-ax-archive tmp/accessibility.plist
```

MCP `decode_accessibility_archive` takes the same local `path`. Known Foundation wrappers are expanded; unknown objects retain `className`/`fields`. The result retains `parsedHierarchy: false`; it does not turn an arbitrary callback into an actionable UI tree.

The old live `ax-snapshot` capture depended on the idevice executable. It has been removed from the CLI (it now fails as an unsupported physical-device operation) and its former MCP `get_accessibility_archive` tool from the catalogue. Historical capture saved a new mode-0600 file or returned base64, with `parsedHierarchy: false`; it required correlated disable acknowledgement.

## Cleanup and uncertainty

The native session attempts `clientNeedsAccessibility: false` after attempted subscription, including ambiguous enable. It uses bounded independent cleanup and reports acknowledged/unconfirmed outcomes separately from useful result data. Closing a socket or receiving an acknowledgement does not independently prove device-side subscription teardown.

See [native session limits](../guides/direct-accessibility.md#ownership-deadlines-and-failures) and [verification](../verification/readme.md).

## Provenance

The request/response research follows pinned MIT [ipb protocol notes](https://github.com/ipbtools/ipb/blob/8c227a10710dad479852aa0203de729fed57471b/docs/protocol.md), earlier project-owned Rust AX code, retained phone callbacks and installed Apple interfaces. The [ipb notice](../../ThirdParty/ipb-LICENSE.txt) is retained. The earlier Rust path used pinned [idevice DTX](https://github.com/jkcoxson/idevice/blob/89702099f4d7552f704f93b4526756abda319ceb/idevice/src/services/dvt/message.rs); that path has been removed (git history keeps it).

No proprietary device-control binary is linked or packaged. Required implementation-reference notices remain in `ThirdParty/`.
