# Native physical accessibility

Physical AX trees, exact-selector presses, scroll-to-visible and bounded selector waits run in `manzanero` against Apple interfaces. No device helper is required. Trees, presses, scrolls and waits have scoped CLI/MCP evidence in Settings and the probe app on iPhone 13 mini. Broad app and device coverage is unfinished. `set-value`, which uses the same selection and guards, is described in [physical typing](physical-typing.md) and [simulator input](simulator-input.md#unicode-text-set-value).

The same trees, selector actions and waits run on a booted simulator through CoreSimulator; see [simulator input and accessibility](simulator-input.md) for how process selection and cleanup differ there. For wire contracts and decoder limits, see [protocol reference](../internals/accessibility-protocol.md). For the paired tunnel and directory bootstrap, see [transport](../internals/transport.md).

## Current native tree route

```sh
manzanero tree --device <hardware-UDID>
manzanero tree --pid <positive-PID> --device <hardware-UDID>
```

Without PID, the operation selects the process hit at the logical centre of the display the interface is on (the primary display, except on an unfolded iPhone Duo, [iPhone Duo](iphone-duo.md#a-physical-iphone-duo)), then rechecks that process and the display geometry after capture. This requires that display to be awake. A panel mounted natively landscape, as an iPad mini's is (`nativeOrientation: rot270`), is taken as mounted since 2026-11-24: the interface's turn is the sum of the two orientations, as touch takes it ([record](../verification/iphone.md#first-run-on-a-physical-ipad-the-ipad-mini-6th-generation)). Until 2026-11-21 its current orientation had to be portrait too, and on a phone turned to landscape `tree` and every selector command failed with "native AX centre selection requires portrait geometry" (seen on the iPhone 13 mini, 2026-11-17). Since then a turned interface (`rot90`, `rot180`, `rot270`) is accepted: the display's bounds are taken the way the interface is turned, as the tree's frames are, and each hit point is mapped into the display's native portrait points before it is sent, the mapping a simulator was measured to need in landscape and the one touch already uses. On the iPhone 13 mini the same evening, in both landscapes, `tree`, `press`, `set-value` and `scroll --search` ran and a `tap` at a row's centre from the tree reached the row, so the mapping holds on the phone ([record](../verification/iphone.md#phone-session-of-2026-11-21-the-days-new-commands-landscape-and-a-recording)). A wrong mapping would be refused at the hit check ("target centre hit is another native element"), never pressed elsewhere; the tree and waits do not depend on it, because the display's centre is the same point either way. An overlay or embedded process can be selected; the result is not a combined system/application tree. A system alert is such an overlay: while a permission prompt is up, the tree is the alert's, and when it is answered the tree is the app's again. Answering one needs no command of its own: `press --label '^Allow' --match regex` presses whichever Allow button the alert shows (Allow, Allow Once, Allow While Using App), and `press --label "^Don.t Allow$" --match regex` refuses (the label is spelled with a curly apostrophe, `Don’t`, which an exact `--label "Don't Allow"` does not match). Checked on an iPhone simulator on 2026-11-21 against the probe's notification prompt: the tree listed `Allow` and `Don’t Allow`, the regex press was accepted, and the alert was gone from the next tree. Selecting by identifier is not possible there: on a fresh iPhone 17e simulator (iOS 27.2) the same prompt's title, message, `Allow` and `Don’t Allow` carried no identifier at all, only labels; the prompt is SpringBoard's, in its app-switcher window, not the app's. (On that simulator's first boot the probe's request went unanswered for about a minute and the prompt came only after a relaunch.) On a device in another language, read the buttons' labels from the tree first. Deciding a permission is the human owner's call. A web page is another ([web content](#web-content)).

An explicit PID permits background inspection and does not verify foreground selection. PIDs must be positive Int32 values. Since 2026-11-28 a `--pid` tree reads the display once, before subscribing, and reports it as `display`, the same field a tree without `--pid` has, so a reader of the tree (`slider`) has the interface's size; on a simulator it is the simulator's screen, as without `--pid`. That read selects nothing and is not repeated after the snapshot: a `--pid` tree still makes no foreground selection and no recheck of the centre process or of the display. On a physical device whose display is known to be off (its backlight reads `off`, as `readiness`'s `displayPower: off`) a `--pid` tree is refused before any accessibility request, with the refusal a tree without `--pid` gives: `Direct physical tree failed: Primary display is off or its awake state is unknown. … no point query sent.. AX tree stage=display. …`, code `display-off`, `inputSent: none`. A dark phone's application answers no snapshot: on the iPhone 13 mini on 2026-11-28 a `--pid` tree on a dark display, read on as first built, failed at `stage=snapshot` with "request returned no data" on both attempts ([record](../verification/iphone.md#tree---pid-on-a-dark-display-2026-11-28)). Where the read fails or cannot tell (the query errors, an answer that cannot be read, an awake state that is unknown) the tree is read all the same, without `display`, and `displayUnavailable` says why. An Apple TV's external display has no backlight state and is never refused by this; a simulator is unchanged. MCP `get_ui_tree` defaults to `platform: physical`.

The selector commands with `--pid` (`press`, `scroll`, `set-value`, and so `fill`'s steps) read the display before anything else whether or not `--pid` is given, and refuse at `stage=display` on any display not read as awake, off or unknown: stricter than the tree, and consistent with it on a dark display. `slider --pid` reads `--pid` trees, so it is refused with them. Since 2026-11-28 `wait --pid` on a physical device reads the display once, before its first poll and before any accessibility request, as a `--pid` tree does: on a display known to be off it is refused with the refusal a `wait` without `--pid` gives there (`Direct physical wait failed: Primary display is off or its awake state is unknown. … AX wait stage=display, polls=0, …`, code `display-off`, `inputSent: none`). A read that fails or cannot tell lets the wait go on as before; that read selects nothing, is not repeated and is not reported, an Apple TV's external display is never refused by it, and a simulator's wait is unchanged. Before the change its polls would have met the empty snapshot of a dark display until the session failed or the wait timed out. A display that goes off during a wait is not watched for, with or without `--pid`: a wait without `--pid` reads the display only before its first poll and once after its last (a timeout reports `displayRecheck: unavailable: Primary display is off …`, a met condition is refused), and a `--pid` wait has no recheck, so a poll on a display gone dark meets the empty snapshot and the wait ends as a session failure at `stage=snapshot` (code read on 2026-11-28; not run on a dark device).

The route resolves fresh CoreDevice hardware identity, retains an Apple tunnel assertion, discovers the current exact-address RSD directory, validates its device/service identity, then opens raw AX DTX. It reads application → snapshot → application and discards the result if the root identity changed.

## Tree output and consistency

Output includes `format: accessibility-tree`, `parsedHierarchy: true`, `snapshotId`, application selection, nodes, coordinate space and separate cleanup results.

Nodes carry available labels, identifiers, values, frames and native metadata. Frames use device logical points, not pixels or normalized HID coordinates. IDs are paths within one snapshot; they are not reusable action handles. Repeated native identities can occur on different paths.

**Handles.** Since 2026-11-23 every node also carries a `handle`, `ax:<pid>:<objectID in hex>`: the live element it was read from. `press`, `scroll`, `set-value` and `wait` take it with `--handle` (MCP `by: handle`) in place of `--id`, `--label` or `--with-value`, and act on that same element in their fresh snapshot, with the same guards as any selector; two elements with the same label are told apart by it without `--index`. A handle no node of the fresh snapshot has is refused before anything is sent ("the handle's element is not in the fresh bounded snapshot"), and `wait --handle … --until gone` is met by it. It takes no `--match` or `--index`, and `detect-layout`, `handoff --until` and the Inspector's press route on an Apple TV do not take it. On `manzanero-research-phone` (iOS 27.2) with the probe: two separate trees gave every node the same handle; `press --handle` on the reset button reset the probe; after the probe was relaunched the old handle was refused; `wait --handle` was met as `visible` for a current handle and `absent` for the old one ([record](../verification/simulators.md#element-handles-on-a-simulator)). A handle lasts as long as its element: a list that reuses its rows, or an app that rebuilds a view, gives new ones, so read a fresh tree after the screen changes. The same ran on the iPhone 13 mini on 2026-11-24, with `set-value --handle` too ([record](../verification/iphone.md#phone-session-of-2026-11-24-handles-the-cost-of-a-tree-symbols-and-voiceover)).

`atomic: false` and `rootStabilityScope: application-identity` describe the limited recheck. Descendants can change during capture. Visibility/frame metadata does not establish generic hittability or complete offscreen coverage.

The normalizer validates declared children and refuses malformed snapshots; how much of a large tree is returned is [below](#how-large-a-tree-can-be). Raw translation tokens stay internal.

A failed tree names the step it failed in, as `press` and `wait` do, after the error and before the subscription cleanup: `Direct physical tree failed: Accessibility socket deadline exceeded.. AX tree stage=application-recheck. Subscription cleanup: …` (`Simulator tree failed: …` on a simulator). The stages, in order: `display` (the display read before subscribing; with `--pid` only a physical display known to be off fails here, and a read that fails or cannot tell is reported in `displayUnavailable`), `start`, `select-process` (the centre hit), `application`, `snapshot`, `normalize`, `focused-element` (an Apple TV's tree only), then the rechecks after the snapshot: `application-recheck`, `selection-recheck` (the centre hit again) and `display-recheck`. A physical tree tried again on a new connection quotes the first attempt's text, stage included. A refused `--pid` names no stage, since nothing was asked of the device.

### How large a tree can be

`tree` returns at most `--max-nodes` nodes (MCP `get_ui_tree` `max_nodes`): 512 by default, at most 2048. A tree with more, or with levels deeper than 32, is returned in part, and `screen` shows the same part with its default bound:

- What is kept is the first nodes in the tree's own order. Nodes are listed breadth first, level by level, so every listed node's parent is listed and the part is the top of the hierarchy.
- The result says so: `truncated: true` (false otherwise), `maxNodes`, and a `truncation` object with `nodesKept`, `totalNodes` (every record of the snapshot the device sent, counted without being read; null when one past the kept part is malformed), `depthLimited`, `valueLimited` (the list ends where the decoder's value budget did, before the bound asked for: see below) and a `note`. Each listed node that lost children has `childrenOmitted`, how many.
- An element missing from a truncated tree may be in the part left out. Raise `--max-nodes`, or read a narrower process with `--pid` (a web page's own process, for example).

**Selector commands never look an element up in part of a tree.** `press`, `scroll`, `set-value`, `wait`, `fill`, `slider`, `detect-layout` and `handoff --until` read the whole tree up to 2048 nodes and 32 levels, whatever `tree`'s default, and refuse a larger one before anything is sent (`ambiguous-or-missing-target`, "An element is never looked for in part of a tree…", naming `tree --max-nodes` and `--pid`). So a match is never counted unique, and a `wait --until gone` or a `no-match` is never reported, on the strength of a part. `--handle` goes through the same read: it is safe in a tree of any size the read takes, and refused past it like the others. `fill`'s and `detect-layout`'s read-back trees are whole reads too.

**What bounds a tree before the 2048.** A device answers a snapshot whole, whatever the bound, so the bound protects what the tool normalizes and prints, not the device's work. Two other budgets stop a snapshot first:

- The archive decoder takes at most 100,000 values. A node with every attribute the request asks for is about 62 values, a plain label about 44, so the budget ends from about 1,600 to 2,200 nodes on. That limit is unchanged: it bounds what a device's answer may make the tool hold. Since 2026-11-27 such a snapshot is no longer refused whole: the decoder reads a snapshot's records in the tree's own order, breadth first, and stops at 2,049 records or 2,000 values before the budget, whichever comes first, counting what it left out without decoding it. `tree` then lists the first nodes as for any tree in part; when the budget ended the list before `--max-nodes` did, `truncation.valueLimited` is true, `nodesKept` is below `maxNodes`, and no `--max-nodes` reads more of that tree. The selector commands refuse it as they refuse a tree past the bound ("… has more values than one read decodes (100000) …"). Two limits remain that refuse a snapshot whole: an archive of more than 100,000 objects or 16 MiB, and one record that alone is larger than the budget.
- A simulator answers a full-depth snapshot within about three seconds or not at all, and that one does refuse the tree whole, `tree` included.
- A simulator answers a full-depth snapshot within about three seconds or not at all. A larger tree is read again at depth 10 (`shallowSnapshot` in the result), and one that takes too long even then is refused. Near 2,000 nodes a simulator's snapshot timed out. A shallow snapshot with records cut is itself a tree in part: `tree` returns it and says so, and the selector commands refuse it after one more full-depth read (see [simulator input](simulator-input.md#how-it-works)).

2048 is set from the first of these: no snapshot past it can be decoded with full attributes, and the 1.3 MB of JSON it prints is still a size an agent can take. Measured on a simulator with the probe's [many-elements screen](../internals/probe-app.md#many-elements-probe) ([record](../verification/simulators.md#trees-larger-than-512-nodes-on-a-simulator-2026-11-27); the tree past the value budget, [record](../verification/simulators.md#a-tree-of-more-values-than-the-decoder-takes-read-in-part-2026-11-27)) and on the iPhone 13 mini, where a screen of 2,500 elements or more is also at the edge of what the phone answers in time ([record](../verification/iphone.md#trees-past-512-nodes-and-past-the-decoders-value-budget-on-the-phone-2026-11-27)).

### Web content

**On a simulator** the browser is the foreground application and the page is a process it shows, the reverse of a phone. Safari's tree names the page's process twice: as `WebViewProcessID=<n>` in its tab's identifier and as the `processIdentifier` of its `AXRemoteElement` (which reported itself hidden while the page was on screen). Give that PID:

```sh
manzanero tree --pid <page> --simulator <UUID>
manzanero press --label Send --pid <page> --simulator <UUID>
```

Since 2026-11-21, by the human owner's word, `press`, `scroll`, `set-value` and `wait` accept on a simulator a PID that one of the foreground application's remote elements shows with a frame (`AccessibilityPlatform.acceptsShownProcess`); the receipt says `application.selection: explicit-pid-shown-by-frontmost-or-centre-hit` and gives Safari's PID as `hostPid`. Since 2026-11-25, by the human owner's word, a phone or iPad accepts it too, for an app's web view embedded in native content: the app holds the display centre and its web view's remote element names the page's process, which is neither the centre process nor its host (the probe's `-ProbeWebEmbedded YES`; [record](../verification/iphone.md#a-web-view-embedded-in-native-content)). An Apple TV keeps the rule below. Every other guard is unchanged, the hit test at the target's centre included; on Safari's page the frames were already in screen points, because its web view starts at the screen's top-left corner, so the hit needed no offset. A web view that does not start there was checked on 2026-11-22 with the iOS probe's web screen ([web probe](../internals/probe-app.md#web-probe), a `WKWebView` 40 points in from every edge): the first snapshot any client reads of the page has its frames relative to the web view ("Top button" at (12, 95)), and every later one has them in screen points ((52, 249)), however long after the page appeared the first read comes. So the simulator session reads the first snapshot of a page (a snapshot rooted at a remote element) twice in each command and uses the second (`SimulatorAccessibilitySession.snapshot`). With that, `tree --pid`, `press`, `scroll` and a press on the field then `type` worked on the page, a press on the page's very first read included ([record](../verification/iphone.md#web-content-in-an-apps-own-inset-web-view)). Without `--pid` nothing changed: Safari's tree stops at the remote element, so a selector for a page element has no match. Taps at points and `type` worked on the page before and still do ([record](../verification/simulators.md#safari-on-a-simulator-by-selector)). `set-value` is acknowledged by a web input and does not change it, as on the phone: press the field, then `type`.

What follows is the phone.

A web page is drawn by a content process of its own, inside the browser's or app's `WKWebView`. Once the page's accessibility is awake, the display centre belongs to that process, and its application snapshot comes back rooted at the host's `AXRemoteElement` with the page's elements beneath. The normalizer accepts that one shape: the root node then carries `externalProcessReference: true` and the host's PID in `processIdentifier`, and `application.pid` is the content process. Seen with Chrome on one iPhone 13 mini ([verification](../verification/iphone.md#web-content-on-the-phone)).

What follows from it:

- The tree is the page alone. The browser's own controls are in the browser's tree (`tree --pid <browser>`), which stops at the remote element. To act on them while the page holds the display centre, give the browser's PID: `press`, `scroll` and `set-value` accept `--pid` when it is the process that hosts the display-centre one, which is read from the page's root (`processIdentifier`). The receipt then reports `application.selection: explicit-pid-hosting-centre-hit-test` and the page's PID as `hostedPid`. Any other PID is still refused, and every later guard is unchanged: the hit test at the target's centre must answer the target itself. On the iPhone 13 mini a press of Safari's page-menu button by its identifier and Safari's PID opened the menu ([record](../verification/iphone.md#safari-on-the-phone-apples-iphone-page-the-browsers-own-controls-and-loads-into-new-content-processes-2026-11-27)).
- The first read after a page loads can still select the browser, before the page's accessibility has started (seen with Chrome after a form reloaded its page). Read again, or `wait` for an element of the page. In Safari on the phone, 27 loads within Apple's site, each read at once, never selected the browser; Safari kept one content process across them ([record](../verification/iphone.md#press---tap-if-hidden-in-landscape-a-wait-of-ten-minutes-and-the-first-read-after-a-page-load-in-safari-2026-11-27)). Nor did the first read after a load into a new content process, three of them across two sites; one failed once and succeeded on the tool's own retry ([record](../verification/iphone.md#safari-on-the-phone-apples-iphone-page-the-browsers-own-controls-and-loads-into-new-content-processes-2026-11-27)).
- A page of more than 512 accessibility nodes is returned in part by `tree`, and whole with `--max-nodes` up to 2048 ([how large a tree can be](#how-large-a-tree-can-be)). Before that bound existed, Apple's iPhone page on the phone was refused whole; with it, `tree` listed 512 of its 779 nodes and `--max-nodes 2048` all of them.
- `press`, `scroll` and `wait` use the same selection, so they act on the page. A link or a field usually shares its label with the text inside it or with its HTML label; when the visible-one rule does not settle that, the selector is ambiguous and web elements carry no identifier to fall back on. Use `--index`.
- `set-value` is acknowledged by a web input but did not change it (`valueMatches: false`). Press the field, then `type`.
- An app's own `WKWebView` that does not start at the screen's corner works as a browser does: on the phone the first read of the probe's inset web view already had screen points, and `press`, `scroll` both ways and a press on the field then `type` worked on it (2026-11-22, [record](../verification/iphone.md#web-content-in-an-apps-own-inset-web-view)).
- `scroll` on a page: a page scrolls with an animation, and read at once after the scroll request its target was hidden in the snapshot and shown by its live attributes, which failed the check afterwards. Since 2026-11-22 the check reads the tree until the target's frame and visibility stop changing (at most six reads, 150 ms apart) before it checks; verified on the phone and on a simulator.
- Focusing a field can zoom the page, and an element can then be wider than the display (a 392-point field on a 375-point display). `press` used to refuse it ("target is not wholly inside the primary display"); since 2026-11-17 it accepts an element that reaches past an edge when its centre is on the display and the hit test there answers the element. It ran on the phone on 2026-11-22 with the probe's zooming web page: a field zoomed to 361 points from x 56, past the right edge, was pressed and typed into ([record](../verification/iphone.md#selector-by-value-detect-layout-index-masked-read-back-and-the-display-note)).

### Applications in windows

An iPad application in a window smaller than the screen (Windowed Apps, Stage Manager) answers with frames in its window's own coordinates, while hit tests take screen points. On an iPad simulator the tree reports such a window's elements in screen points, with the window's frame in `applicationWindows`, and every guard works on them unchanged; where the window's place cannot be read, frames stay the window's and lookups are refused at the hit test, saying why, and `slider` and `press --tap-if-hidden`, which act at a frame without a hit test, refuse before sending anything with the same sentence ([simulator input](simulator-input.md#how-it-works)). This holds in Windowed Apps and under Stage Manager. With two windows open, `tree` and every lookup without `--pid` address the application the simulator calls frontmost, which does not follow the window in front (a tap, a window-control press or a launch leaves it as it was); read `application.pid` and `applicationWindows` before acting, and look at a screenshot. With `--pid`, `tree`, `wait` and the selector commands place a window, or refuse on it, exactly as without `--pid`. An accessibility press on a window behind another does not bring it in front, so keys typed afterwards go to the window in front; a `tap` on the window does. A physical iPad's windows have not been run, and its route does not read window places.

## Current guarded native press

```sh
manzanero press --id com.example.control --device <UDID>
manzanero press --label 'Exact label' --device <UDID>
# An element with neither identifier nor label, by its exact current value:
manzanero press --with-value 'Buscar' --device <UDID>
# Optional PID: the display-centre process, or the process that hosts it (a browser around a page):
manzanero press --id com.example.control --pid <pid> --device <UDID>
```

Give exactly one of `--id`, `--label` or `--with-value`. `--with-value` compares the element's current value, which is all a search field showing only its placeholder has (the Settings search field); the value changes as soon as something is typed, so read the tree first. `press`, `scroll`, `set-value`, `wait`, `fill`, `slider` and `handoff --until` take it; `detect-layout` does not, because its probe changes the field's value. MCP `press_element` takes `device`, `by: identifier|label|value`, `text` and optional positive `pid`, and `tap_if_hidden` for `--tap-if-hidden`, which taps the frame's centre of an element accessibility reports hidden or covered while it is drawn in front ([below](#tapping-the-frames-centre-press---tap-if-hidden)). Selector text is exact/case-sensitive unless `--match` says otherwise (below), `1...4096` UTF-8 bytes without NUL; it may begin with `-`, and text that spells one of the global options (`--dry-run`, `--error-format`, `--help`, `--version`) is attached with `=` (`--label=--help`). Pairing files are unsupported.

Before one native press, the operation requires:

1. An awake interface display (its interface may be turned) and its centre-selected process or, with `--pid`, the process that hosts it or one a remote element of it shows (below).
2. The same unique native target in two fresh snapshots.
3. Matching live identifier/frame and known enabled/visible state.
4. A positive-size frame whose centre is on the display and hits that exact target. The frame may reach past an edge. On an Apple TV, physical or simulated, the hit test is left out: there is no pointer, and the system process can answer it ([Apple TV](apple-tv.md#a-physical-apple-tv)).
5. Rechecked application root, centre process and display geometry.

Repeated paths for one identity are accepted only when the full native attributes agree. Different matching identities, foreign processes, hidden/disabled/ambiguous targets and mismatches are refused. When several distinct elements match and the visible-one rule does not settle it, the failure lists up to five of them with their identifier, visibility and frame (`… multiple distinct or inconsistent matches: 5 elements (identifier 'com.apple.settings.general', visible, frame 20,254 280x52; …). Select one by a unique identifier, or by its position in this list with --index`), so the call can be repeated with `--id` or `--index`. Nothing is chosen for the caller.

**`--index <n>`** (MCP `index`) chooses among several matches when no identifier tells them apart, as on web pages, where a field shares its label with its HTML label. It takes the nth distinct matching element, counted from 1 in the tree's node order, which is the order the failure lists them and the order of `tree`'s node IDs. `press`, `scroll`, `set-value`, `wait`, `fill`, `slider`, `detect-layout` and `handoff --until` take it. With it the visible-one rule is not applied and a hidden element is not skipped: the position is taken as given. A position beyond the matches is refused with the list. Every guard after the choice still applies to the chosen element: the second snapshot must give the same identity at that position, and live state, frame and hit are checked as usual. The receipt's `selector` carries the `index`. A position is not an identity: content that gains or loses an earlier match moves it to another element, so read the tree or the failure's list first, and prefer `--id` when an identifier exists.

**`--match exact|contains|regex`** (MCP `match`) says how the text is compared with the field `--id`, `--label` or `--with-value` names. `exact`, the default, is the whole field, case-sensitive. `contains` finds the text anywhere in the field, ignoring case and diacritics (`--label cafe --match contains` matches "Mi CAFÉ"). `regex` is an ICU regular expression (`NSRegularExpression`) found anywhere in the field, case-sensitive: anchor it with `^…$` for a whole field, and start it with `(?i)` to ignore case. A pattern that does not compile is a usage error before any device is contacted. `press`, `scroll` (with `--search` too), `set-value`, `wait`, `fill` and `slider` take it, and so does a press by the Inspector's cursor on an Apple TV; `detect-layout` and `handoff --until` stay exact. The mode changes only which elements match: ambiguity, `--index` and every guard after the choice work as for an exact selector, so a loose pattern is usually refused with the list of its matches and settled with `--index`. The receipt's `selector` carries `match` when it is not exact. Run on an iPhone simulator and, for `press --match regex` and an MCP `press_element` with `match: contains`, on the iPhone 13 mini ([record](../verification/iphone.md#phone-session-of-2026-11-21-the-days-new-commands-landscape-and-a-recording)).

```sh
manzanero press --label 'row 1' --match contains --index 1 --simulator <UUID>
manzanero scroll --id 'probe\.list\.row\.5[0-9]$' --match regex --index 1 --search 10 --device <UDID>
```

Only then is one type-7/action-5 request submitted with a fresh token. No coordinate fallback, stale snapshot handle, automatic retry or replay is used. Sequential guards reduce stale targeting but do not make the action atomic or implement XCTest's full hittability calculation.

Native true returns `status: accepted`, `nativeAccepted: true` and `effectVerified: false`. Inspect a fresh image/tree afterward. Errors preserve whether the action was not sent, submitted, refused or accepted, together with stage/cleanup uncertainty.

A refusal at the live-state guard (stage `live-attributes`) says which check failed (not enabled, an attribute unavailable, visibility changed between the snapshot and the live read, or reported not visible) and how many elements matched the selector. For an element reported not visible it also reads, once, what accessibility's hit test answers at the element's centre, by label, identifier and frame; a refusal at the hit guard names the element the hit answered the same way. `press`, `scroll` and `set-value` share these guards and these messages; nothing is sent in either case.

### When accessibility says not visible

The visibility a tree reports is the app's own accessibility answer (snapshot attribute 2025, live attribute 32), not something the tool computes, and the hit test that `press` makes is the same accessibility model's. Both can be wrong together. On an iOS 27.2 simulator a SwiftUI `List` inside a panel drawn over a MapKit `Map` (a custom overlay at the bottom of a `ZStack`) was drawn and took real taps, while accessibility reported its rows and the button in it not visible and answered a hit test at their centres with the map; a button drawn under the panel was reported visible, and its own centre answered with itself ([record](../verification/simulators.md#a-swiftui-panel-over-a-map-2026-11-26)). The same panel as a system sheet, or without the map, read correctly. The iPhone 13 mini (iOS 27.2.1) read all three variants the same way, and `press`, `press --tap-if-hidden` and `wait` behaved there as on the simulator ([record](../verification/iphone.md#the-probes-sheet-screen-on-the-phone-2026-11-27)); the system sheet over the map read correctly there too ([record](../verification/iphone.md#mcp-type_text-and-detect_keyboard_layout-with-a-layout-and-the-system-sheet-over-the-map-2026-11-27)). The probe's sheet screen reproduces it (`-ProbeSheet YES -ProbeSheetOverlay YES -ProbeSheetMap YES`, [probe](../internals/probe-app.md#sheet-probe)).

So the guards cannot tell such content from a covered element, and they are not loosened: `press`, `scroll` and `set-value` refuse it, and the refusal says what the hit test answered (`… answers another element (label 'Map', frame 0,0 402x874), which accessibility places over this one`). What to do instead:

- To act on it, look at a fresh screenshot and, if the element is in front, run `press --tap-if-hidden` (below), or `tap` its frame's centre: either sends a real touch, which goes by what is drawn.
- To wait for it, `wait --until present`: exactly one matching element in the tree, whatever its visibility.
- The opposite fault is not caught either: an element accessibility wrongly reports visible, whose centre answers itself, passes every guard. In that probe screen `press` activated the button under the panel. Look at a screenshot before pressing in a screen built like this.

#### Tapping the frame's centre: `press --tap-if-hidden`

```sh
manzanero press --id probe.sheet.advance --tap-if-hidden --simulator <UUID>
```

`--tap-if-hidden` (MCP `press_element` with `tap_if_hidden: true`; also as a `batch` step) is the caller saying that the element is drawn in front although accessibility says otherwise. It sends a real tap at the centre of the element's frame instead of an accessibility press, in two steps, each run as it would alone:

1. **Read only.** The element is chosen exactly as `press` chooses it (one match, `--index`, `--match`, `--handle` and `--pid` unchanged) in two snapshots, and must be enabled, with its live identifier and frame matching the snapshot, a live visibility attribute that agrees with the snapshot, and its frame's centre on the display (the interface display, with a letterboxed window's offset as for the hit guard). One hit test is made at that point and the application and display are rechecked. What is not relied on is only accessibility's visibility and its hit test answering the element: both are read and reported. When both say a press can take the element (visible, and the centre answers it), the flag refuses with nothing sent: a plain `press` takes it, with its checks. So the flag acts only where `press` would refuse at the visibility or the hit guard, and is never a way around a press that would work. A failure here sends nothing.
2. **The tap.** The `tap` request at that point, normalized to the current interface, with its own lease, guards and [quarantine](native-input.md#quarantine-after-an-uncertain-release); the tap route maps it to the display's orientation as it maps any `tap`. On the iPhone 13 mini in both landscapes the point, given in the turned interface, landed on the element ([record](../verification/iphone.md#press---tap-if-hidden-in-landscape-a-wait-of-ten-minutes-and-the-first-read-after-a-page-load-in-safari-2026-11-27)). Another process can act between the two steps.

The receipt (`route: tap-at-frame-centre`, `status: tapped`, exit 0) says it was a tap and not an accessibility press (`accessibilityPress: false`), which checks were not relied on (`checksNotReliedOn: visibility, centre-hit`) and what they answered (`accessibility`: `visible`, `hitAtCentre` `the-element` or `another-element`, `hitElement` by label, identifier and frame), the point (`point` in interface points, `normalized`, `interface`), a `note` in words, the read step's own record (`locate`) and the tap's receipt (`tap`). It never says `postcondition-verified` or `nativeAccepted`: `effectVerified` is false, as for any tap.

**What it can hit.** With those guards set aside, the tap lands on whatever is really drawn at that point. On an element that is truly covered it goes to the covering view: on the probe's system-sheet screen, where accessibility reads the covered button correctly (not visible, its centre answered by `Row 2`), `press --id probe.sheet.covered --tap-if-hidden` tapped the panel's list, and the covered button's count did not change ([record](../verification/simulators.md#press---tap-if-hidden-on-a-simulator-2026-11-27)). The iPhone 13 mini did the same, and on the overlay over the map the flag's tap advanced the tick where a plain `press` was refused ([record](../verification/iphone.md#the-probes-sheet-screen-on-the-phone-2026-11-27)). That is the caller's risk, which is why the flag is never implied: look at a fresh screenshot first. The opposite fault (an element wrongly reported visible whose centre answers itself) is refused by the flag as pressable, and a plain `press` still activates it.

Refused on an Apple TV, physical or simulated, which is driven by focus and has no touch, and on an Apple Watch: the flag is for iPhone and iPad screens; on a watch, tap a point read from a screenshot. Inside a `batch` it is refused while a `hold` is down, because its tap is a contact of its own. `scroll` and `set-value` have nothing like it: they act through accessibility, which has no point to go by.

## Current native scroll-to-visible

```sh
manzanero scroll --id com.example.row --device <UDID>
manzanero scroll --label 'Exact row label' --device <UDID>
```

Optional PID and selection rules match press, including `--with-value` and `--index`. MCP `scroll_to_element` uses `device`, `by: identifier|label|value`, `text` and optional `pid`, `index` and `match`.

The target must already be materialized in the bounded snapshot and resolve to the same unique identity twice. Live state/frame/identifier and application/display guards precede one type-7/action-11 request. Offscreen geometry is allowed at this stage. Without `--search` the operation does not look through an unmaterialized list; it never presses the row or synthesizes swipes.

### Searching a list that loads its rows: `--search`

```sh
manzanero scroll --id probe.tv.row.35 --search 40 --simulator <UUID>
```

A list that loads its rows as it moves holds only the rows near the screen in the tree, so a row further down has no node to select. `--search <steps>` (1...200; MCP `search`) looks forward for it before the guards above. Each step reads the tree; if the selector has no match, it asks for the lowest element of a list to be scrolled into view with the same type-7/action-11 request, waits for the tree to stop changing (a scroll is animated, and the next rows load after it; at most six reads 150 ms apart), and looks again. The search ends when the selector matches, when no anchor moves the tree along the search's axis (the end of the list), or when the steps run out; the last two fail as `target-unresolved` and say how many steps were taken. The normal scroll to the target then runs, and the result adds `search: {steps, maximum, toward}`.

`--toward up`, `left` or `right` (MCP `toward`) makes the search move that way instead of down; the anchor is then the highest, leftmost or rightmost element:

```sh
manzanero scroll --id probe.tv.row.1 --search 60 --toward up --simulator <UUID>
manzanero scroll --id probe.tv.col.28 --search 60 --toward right --simulator <UUID>
```

How the anchor is chosen, and why:

- Only elements that have no children, that carry a label, an identifier or a value, and that are no taller or wider than the display. Scrolling to the list itself put a list back at its top, a strip as wide as the display reaches further right than its last column, and the probe's tree holds unnamed hidden backdrops the size of the display.
- A screen can hold several lists, so the furthest element of all may belong to another one. Elements are grouped by where they start across the axis (the rows of one list share an x, the columns of one strip a y; their parents do not say, because each row has a parent of its own), and each group offers its furthest element. A group with one element is not a list along this axis and is left out when another remains: without that, a search downward scrolled to the columns of a strip below the list and moved the strip sideways.
- When no group holds a list along the axis, as in a staggered list whose rows each start at their own x, every element is a group of its own. Then elements that share a position along the axis with others at another start (a strip of columns, in a search up or down) are left out, so the search does not spend its tries on another list.
- The candidates are tried in turn, the group that moved last first and then by reach, at most four at one position. Only movement along the axis, the search's way, counts: content moving up in a search downward. A step that moves the list back counts as a failed try; until 2026-11-22 it counted as progress, and a search down a staggered list was walked back to its top.
- Hidden elements get no preference. An earlier version tried them first: the probe's rows have hidden parts on screen, and a hidden row above the screen moved a search downward back up.

It moves one way only, and it does not move the list back when it fails. A target already in the tree takes no step. Run on one tvOS 27.2 simulator against the [tvOS probe](../internals/probe-app.md#tvos-probe), whose list held 13 of 40 rows. With the list alone on screen, `--search 40` reached row 35 in 22 steps and about 8 seconds, the scroll verified, and a `press` on that row was recorded by the probe. With the list and a strip of thirty columns on screen, on 2026-11-18: down to row 35 in 10 steps, up to row 1 in 28, right to column 28 in 16, left to column 1 in 18, each with the scroll verified and the other list left where it was; a search for a row that does not exist stopped by itself at row 40. On an iPhone simulator (iOS 27.2) against the iOS probe's [list screen](../internals/probe-app.md#list-probe), on 2026-11-20: down to row 58, up to row 2, right to column 38 and left to column 2, each verified ([record](../verification/simulators.md#a-search-on-an-iphone-simulator-and-a-table-rows-two-objects)). Since then it ran on the iPhone 13 mini, on iPad, Duo and watch simulators and on the physical Apple TV ([status](../status.md)).

A `UITableView` keeps rows below the screen in the tree and almost none above it, so on the iOS probe's sixty-row list a search downward from the top reaches row 60 in 4 steps and a search upward from the bottom needs 16 to reach row 1 on a simulator; on the phone 15 were not enough ([record](../verification/iphone.md#phone-session-of-2026-11-21-the-days-new-commands-landscape-and-a-recording)). Give a search upward a larger budget.

After native true or false, one read-only observation re-resolves the target and checks enabled/visible state, matching frame/identifier, a centre that is on the display and hits the exact target (the frame may reach past an edge, as for press), and application/display stability.

- Passing observation: `status: postcondition-verified`, `postconditionVerified: true`.
- Completed native reply but failed observation: `status: postcondition-failed`, `postconditionVerified: false`, with `postconditionFailure`.

The latter is a structured result with exit zero: callers must inspect the status. `nativeResult`, `before`/`after` and postcondition remain separate. Native false can describe an already-visible target. These AX checks are not independent pixel verification; `verified` remains false.

## Filling a field: `fill`

```sh
manzanero fill --id <identifier> 'Año café 🚀' --simulator <UUID>
manzanero fill --keys --label 'User name' --layout spanish-iso 'mañana' --device <UDID>
manzanero fill --with-value Search 'Wi-Fi' --keys --device <UDID>
```

`fill (--id|--label|--with-value|--handle) [--pid] [--match] [--index] [--keys [--layout <name>]] <text>` is one command for what otherwise takes three or four: press the field, empty it, enter the text, read it back. It selects as `press` does and runs existing operations, each as it would alone, with its own guards, lease and quarantine; another process can therefore act between two of them.

Two routes, and the caller chooses:

- **set-value** (the default): one [`set-value`](simulator-input.md#unicode-text-set-value) replaces the whole value and reads it back. Any Unicode text up to 65536 UTF-8 bytes, no keyboard layout, no autocorrection, nothing typed at a caret; it reaches a SwiftUI field's binding on iOS. An element that does not report its value settable is refused with nothing sent, and the message points to `--keys`.
- **keys** (`--keys`): `press` the element (it takes the focus), `key a --modifier command` (select all), [`type`](physical-typing.md) the text in `--layout` (default `us`), a 300 ms pause, then a fresh `tree` of the pressed element's application, read by the element's [handle](#tree-output-and-consistency) from the press's receipt, so a `--with-value` selector still finds the field after its value changed. The app receives real key events, so fields that act on each keystroke, and web inputs, which acknowledge `set-value` without changing ([web content](#web-content)), take it this way. The text must be one the layout types (1...512 characters), checked before anything is sent.

Neither route falls back to the other: a press and typing on an element that is not a text field would type into whatever has the focus, and after input nothing is tried again. A failure after the press is reported with `inputSent: possible`.

The receipt has `route`, `steps` (each step's own receipt), `readBack` and `status`: `filled` (exit 0) when the field reads the text, `mismatch` (exit 1) when it reads otherwise (`readBackValue` on the keys route, a `note` on the set-value route), `unconfirmed` (exit 1) when it could not be read (`readBack: not-read` or `not-found`; a press by the Accessibility Inspector's cursor on an Apple TV names no handle). A secure field reads back as one bullet per character: `readBack: masked` with `maskedLengthMatches`, and `valueMatches` null; a matching length counts as filled. On the keys route Command-A selects all in UIKit and SwiftUI fields; a field that ignores it gets the text added to what it held, which the read-back shows as a mismatch.

Refused on an Apple Watch, where keyboard events do not arrive and `set-value` does not reach the app's binding. `fill` works as a [batch](gesture-sequences.md) step. MCP: `fill_element` (`by`, `text`, `match`, `index`, `pid`, `value`, `keys`, `layout`, `keyboard_type`); `mismatch` and `unconfirmed` are answers there, not tool errors.

## Setting a slider: `slider`

```sh
manzanero slider --id probe.swiftui.slider 70 --simulator <UUID>
manzanero slider --id DYNAMIC_TYPE_SLIDER 27 --tolerance 4 --device <UDID>
```

`slider (--id|--label|--with-value|--handle) [--pid] [--match] [--index] [--tolerance <points>] <percent>` drags a slider to a percentage (0...100, with or without `%`) and reads the value back. It selects in a fresh tree: one element (or the one `--index` or `--handle` names) that carries the adjustable trait (4096), is wider than tall, and reports its value as a percentage, as system sliders do. When the match is a table cell holding a slider (Settings' text size), the innermost adjustable element with the same value inside it is used, since its frame is the slider's own; later reads follow that element's handle.

Accessibility `set-value` is not used. System sliders answered the settable query and acknowledged the request without changing their value: a SwiftUI slider's thumb moved while the app's value and the accessibility value stayed put, and a Settings slider cell put the text into one of its labels ([record](../verification/simulators.md#sliders-on-a-simulator)).

So the thumb is dragged, as a person drags it, by one [gesture sequence](gesture-sequences.md) per drag: one contact down on the point where the current value puts the thumb's centre (the frame's ends less 15.5 points, half a system thumb), 16 points away from the target and back in steps of 2 points every 20 ms (a short move straight from rest moved nothing), then to its end point in 0.6 s, a frame every 30 ms. The value is read again by handle after 400 ms. A slider takes hold of the contact once it has moved about 10 points, during that lead-in, and from then on the thumb keeps that distance to the finger; so the thumb ends about 10 points beyond the finger's own travel, toward the target, and nearer 20 for a long drag. The first drag aims short by 10 points, each later one by what the last drag of its kind (25 percentage points or more, or a shorter correction) was seen to add, and a correction with less to go than that ends behind its own start. A target of 0 or 100 is dragged past the end. At most four drags; on a simulator and on an iPhone 13 mini every target tried took one or two ([simulator](../verification/simulators.md#sliders-after-the-lead-in-in-small-steps), [phone](../verification/iphone.md#slider-after-the-lead-in-in-small-steps-and-frames-by-name)). The lead-in's small steps matter: as one jump of 24 points and back, which it was at first, the slider took hold at the far point on some drags and on the way back on others, the thumb ended 8 or 24 points beyond the finger, and no correction could count on either. A slider with images at its ends (its track drawn inset) is reached by the corrections.

The receipt has `requestedPercent`, `startPercent`, `observedPercent`, `tolerancePercent` (default 2), the element's `handle` and each drag (`fromX`, `toX`, `y` normalized, `beforePercent`, `afterPercent`), and `status`: `already-there` (nothing sent) or `reached`, exit 0; `not-reached` (a stepped slider may have no step within the tolerance: widen it) or `not-moved` (the first drag did not catch the thumb, or the slider does not move), exit 1. A right-to-left or vertical slider is not handled; a vertical one is refused. With `--pid` every tree the slider reads is a `--pid` tree, which carries `display` since 2026-11-28; before that date `slider --pid` was refused on every route before anything was sent ("The accessibility tree has no node list or display bounds."), and it still is when the display cannot be read (`displayUnavailable` in the tree), with nothing sent; on a physical display known to be off its first tree is refused (`display-off`), with nothing sent. An unplaced window is refused with `--pid` as without it ([applications in windows](#applications-in-windows)). MCP: `set_slider` (`percent`, `tolerance`); a `batch` step, but not while a `hold` is down, because its drags are touches of their own.

## Bounded wait for a selector condition

```sh
manzanero wait --id com.example.button --device <UDID>
manzanero wait --label 'Loading' --until gone --timeout 20 --device <UDID>
manzanero wait --id com.example.field --pid <pid> --until value --value 'Done' --interval 1 --device <UDID>
```

MCP `wait_for_element` takes `device`, `by: identifier|label|value|handle`, `text` and optional `pid`, `match`, `index`, `until`, `value`, `timeout_seconds` and `interval_seconds`. It is annotated read-only. On the iPhone 13 mini, `visible`, `gone`, `enabled`, `disabled` and `value` were each met in Settings, and timeouts exited 124 ([verification](../verification/iphone.md#remaining-phone-checks-keys-files-waits-prompts-and-a-live-mcp-session)), and `present` on the probe's sheet screen ([record](../verification/iphone.md#the-probes-sheet-screen-on-the-phone-2026-11-27)); `focused` on an Apple TV simulator and the Apple TV 4K ([other families](apple-tv.md#focus-in-the-tree-and-in-waits)).

The wait polls inside one AX session until a condition holds or the timeout expires. It sends no input, takes no per-device lease and is not paused by a pending handoff, the same as `tree`. Each poll is a fresh, non-atomic, bounded snapshot evaluated with the exact selector matcher that press and scroll use.

| `--until` | Met when |
| --- | --- |
| `visible` (default) | Exactly one matching identity exists in the selected process and its snapshot visibility is true, and the live visibility attribute does not disagree. |
| `gone` | No path matches, or every matching path is explicitly not visible. |
| `enabled` / `disabled` | `visible`, plus the live enabled attribute (27) is true / false. |
| `value` | `visible`, plus the snapshot value is exactly the `--value` string. `--value` alone implies `--until value`. |
| `focused` | `visible`, plus the live focused attribute (28) is true. Accepted on every platform; checked on an Apple TV simulator and on one physical Apple TV 4K, where focus moves with `remote`. |
| `present` | Exactly one matching identity exists in the selected process, whatever its visibility; no live attribute is read. For content accessibility reports not visible although it is drawn ([above](#when-accessibility-says-not-visible)). |

Visibility is the native snapshot attribute, not hittability or pixel evidence. A missing visibility or enabled attribute never satisfies a condition other than `present`, including `gone`. Non-string values never match `--value`.

Options may come in any order. `--id`, `--label`, `--with-value` and `--value` take the next argument as their value even when it begins with `-`; attach a value that spells a global option with `=`, as for press. With `--pid`, the selector cannot be exactly `--until`, `--value`, `--timeout` or `--interval`: the wait reads its options after the selector by name.

| Option | Range | Default |
| --- | --- | --- |
| `--timeout` | 0...600 seconds; 0 checks once | 10 |
| `--interval` | 0.25...5 seconds | 0.5 |

The loop polls, stops if the condition is met, stops if the deadline has passed, and otherwise sleeps until the next interval or the deadline, whichever comes first. A poll therefore always runs at or after the deadline unless one poll overran it. The number of polls is also capped at `timeout/interval + 2`.

The cap was 60 s until 2026-11-26, which was short for a label that turns over once a minute. Nothing below the wait needs it: the session's budgets grow with the poll bound (below), each request keeps its own short deadline, and an MCP call has no time limit of its own. Ten minutes is the cap now; on the iPhone 13 mini one wait ran to that deadline (600.8 s, 500 polls) and another was met after 522.8 s, both on the tool's own tunnel with the Mac's connection healthy afterwards ([record](../verification/iphone.md#press---tap-if-hidden-in-landscape-a-wait-of-ten-minutes-and-the-first-read-after-a-page-load-in-safari-2026-11-27)). A longer watch is a loop of waits, which is what `handoff --until` does with a 3-second wait every 2 seconds; a wait holds its accessibility session, and on a physical device Apple's tunnel or the tool's own, for its whole length.

### Selection while waiting

- **Without PID:** the display geometry is read once before subscribing. The display must be awake, as for `tree`. Every poll then re-selects the process at the display centre, so an app launch or a sheet from another process is followed. The result reports the PID of the last poll, `processesObserved` (distinct PIDs, at most 16) and `processChanges`. A met condition is reported only after the application identity and centre process are rechecked within the poll and the display geometry is read again and found unchanged. A display that changed or turned off before the result is a failure. On a timeout the recheck is reported as `displayRecheck`.
- **With PID:** that process is observed even if it is in the background. No display query is made. If the PID exits, the application request fails, which ends the session. The wait then reports a failure, not `gone`, because a dead process cannot be told apart from a transport fault.
- If the application identity changes between the snapshot and its recheck, that poll counts as not met (`selection-changed`) and the wait continues.

### Ambiguity

Several distinct matching identities do not satisfy `visible`, `enabled`, `disabled` or `value`, with one exception: when exactly one match is visible and every other is explicitly not visible, the visible one is the element. Settings rows need this, because a row and the hidden text inside it share a label. `matchCount` still reports all of them. With `--index` the element at that position stands for the selector instead: `gone` is then met when that element is hidden or there is no element at that position, and the other conditions report `no-match` while there is none. Otherwise the poll reports `reason: ambiguous` with `matchCount`, and polling continues, because transitions often show the old and new screens together. A match whose visibility is unknown always keeps the result ambiguous. Repeated paths for one identity count as one element when their attributes agree. `matchPaths` gives the raw path count. For `gone`, every match must be hidden, however many there are. A match that is a reference into another process is reported as `foreign-process` and does not satisfy a positive condition.

### Results and exit codes

| Outcome | CLI | MCP |
| --- | --- | --- |
| Condition met | exit 0, JSON `status: condition-met` | `isError: false` |
| Timeout | exit 124, JSON `status: timed-out` | `isError: false`; a timeout is an answer |
| Validation, transport or session failure, display change | exit 1, diagnostic on stderr | `isError: true` |
| SIGINT / SIGTERM, MCP cancellation or EOF | 130 / 143 after cleanup | request cancelled |

Both structured outcomes include `conditionMet`, `polls`, `elapsedSeconds`, `selector`, `condition`, `application`, `processesObserved`, the last poll's `observation` (`pid`, `reason`, `detail`, `matchCount`, `matchPaths`, `foreignProcessMatches`, `element`), `cleanup` and `connectionCleanup`. `element` gives the identifier, label, value, hint, frame (logical points), traits, visible and live `enabled` of the unique match, or null. A timeout also gives `timeoutReason` and `timeoutDetail`, one sentence saying how many elements matched, in how many paths, and why the condition was not met (`1 element matched the selector (1 path in the tree); the condition was not met: not-visible. The element is present but not visible.`). When the last poll's element was reported not visible, the wait reads once what accessibility's hit test answers at its centre, adds it to `timeoutDetail` and to the element as `atCentre`, and names `--until present`. Reasons include `no-match`, `ambiguous`, `not-visible`, `visibility-unknown`, `value-differs`, `not-enabled`, `still-enabled`, `enabled-unknown`, `live-visibility-differs`, `still-visible`, `foreign-process` and `selection-changed`.

Failures name the stage (`display`, `start`, `select-process`, `application`, `snapshot`, `live-attributes`, `selection-recheck`, `interval`, `centre-hit`, `display-recheck`), the poll count, the elapsed time, the last observation and the subscription cleanup. Tunnel assertion release is appended as for other native AX operations. Oversized or malformed snapshots fail rather than match a partial tree. Cancellation, whether during a poll or between polls, runs the same subscription disable and tunnel release and writes a diagnostic to stderr. The CLI wait is covered by the physical-input signal scope.

### One session, budgets and the service queue

Repeated requests in one `AccessibilitySession` are supported: press already reads two snapshots, attributes, hits and rechecks in one session. The constraint is the session's whole-life budget. By default it is 120 seconds (30 until 2026-11-22), 256 frames and 40 MiB of callbacks, which suits one observation or action; a `scroll --search` adds 3 s, 32 frames and 2 MiB a step. A wait creates its session with scaled limits: `timeout + 30 s`, `64 + 16 × maximum polls` frames and `max(40 MiB, 4 MiB × maximum polls)` callback bytes. Each request has four seconds to be answered, except a snapshot, which has 40 s since 2026-11-22: with Control Centre open over an app, each snapshot of SpringBoard took 8 to 20 s on the iPhone 13 mini and every read failed at four seconds ([record](../verification/iphone.md#hold-and-act-on-the-phone-and-the-apple-tv-without-a-person)). Cleanup keeps its own allowance. A failed or timed-out request still closes the session, and the wait does not reconnect.

The command service runs on its own serial queue. A wait holds that queue only while a poll's blocking requests run, which is at most a few seconds for each request. The interval between polls is an asynchronous sleep, so other calls to the same MCP server or service can run between polls instead of queueing for the whole wait.

### Observed and still unverified

Observed on the iPhone 13 mini: a wait for a visible Settings row was met on its first poll in about 1 s, and a `tree` of the Home screen (245 nodes) took about 5 s. A label wait on a row whose label includes its value matched only the hidden inner text and reported `not-visible`; use the identifier for such rows. One wait reported `subscriptionStop: unconfirmed` while its tunnel release was acknowledged; the cause is unknown.

Not yet observed on a device:

- whether the phone sends unsolicited callbacks while a subscription idles between polls, which would consume the frame and byte budgets;
- how the application request fails for an exited PID;
- whether snapshot visibility tracks on-screen state during animations.

## Ownership, deadlines and failures

One session has one outstanding semantic request. Carrier acknowledgements do not satisfy AX reads/actions. Matching result type, target, attributes and semantic status are checked; some nil-translation attribute/action replies lack a demonstrated sequence/target correlator, so one-outstanding-request ownership remains important.

The AX session uses a 120-second overall read budget, four-second phases (40 s for a snapshot's answer), 256 frames, 40 MiB callback bytes and at most eight queued results. A wait scales the overall budgets to its poll bound (see above). Cleanup has an independent three-second/32-frame allowance and attempts subscription disable even after ambiguous enable.

A `tree` or a wait whose own tunnel ended under it (the cable pulled) is run once more on a new connection, and its result then carries `retriedAfter`, the first attempt's failure; commands that send input are never run again. `detect-layout` reports the route of its last accessibility request in `route`, and a `handoff` that watches for an element reports each look's in `observation.route`, with the same fields. A failed physical accessibility command says its route in its message (`Route: serviceDirectory=own-tunnel, ownTunnelLink=network.`). Every physical result also carries `serviceDirectory`: `opened` when the command read the device's service directory, `reused-port` when it connected to the accessibility port an earlier command of the same process had read from it, `reused-saved-port` when an earlier process had saved it, `own-tunnel` when the command ran on the tool's own tunnel, with `ownTunnelLink` saying whether the device was reached on its `cable` or on the `network` (the default; `MANZANERO_OWN_TUNNEL=0` turns it off; [why it matters](../internals/transport.md#the-cost-of-this-route)).

Successful observations can retain uncertain subscription cleanup. Inspect `cleanup.subscriptionStop`, `confirmed` and diagnostics, plus separate `connectionCleanup.tunnelAssertionRelease`. An acknowledgement is not independent proof of device-side teardown.

Cancellation propagates after cleanup attempts. No operation is replayed. `press`, `scroll` and `set-value` take the device lease, so they are refused as `device-quarantined` while the device is [quarantined](native-input.md#quarantine-after-an-uncertain-release); they hold nothing themselves and never cause a quarantine. `tree` and `wait` are not affected. Blocking private calls, force exit, crashes/disconnection and delayed same-type replies retain uncertainty.

## Evidence and earlier failures

The current Network route returned Settings trees through diagnostic, CLI and real MCP, including omitted-PID foreground selection and PNG/tree inspection. Exact identifier/label presses navigated General ↔ Información. Scroll moved a Settings row; a later MCP already-visible check returned native false with a passing postcondition and unconfirmed unsubscribe. With a paste-permission prompt showing, `tree` returned the prompt's title and buttons (owned by SpringBoard) and `press --label` on its decline button dismissed it; the earlier refusal there (error 8) came from the hit test at an empty display centre, now asked with the container client type.

Earlier CoreDevice named-socket, raw RSD inventory and Apple relay attempts failed before subscription; their code has since been removed. Error 4000/underlying POSIX 83 did not identify a missing UI Automation setting or establish a private entitlement requirement. The later Network route succeeded; those earlier failures were not converted into evidence for the new route.

See [verification](../verification/readme.md) for environment and scope, and [status](../status.md) for the devices and simulators these commands have run on. Other apps, interrupted actions and reliable recovery remain unverified or incomplete.

## Diagnostics

```sh
mise run test:mcp-physical <UDID> <pid>
mise run test:mcp-foreground <UDID>
mise run test:mcp-press <UDID> identifier com.example.control
mise run test:mcp-scroll <UDID> com.example.row
```

Read/press/scroll tests have different effects. Use their help and inspect private captures where visual effect matters. The historical idevice AX implementation has been removed; old helper-backed results are migration evidence, not current execution instructions.
