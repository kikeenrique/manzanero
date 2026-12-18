# Verification: iPhone and iPad simulators

What was observed on iPhone and iPad simulators, and the runs that covered several simulator families at once. Part of the [verification record](readme.md).

## Safari on a simulator, by selector

2026-11-21, evening, `manzanero-research-phone` (iPhone 17, iOS 27.2), Xcode 27.2. A test page typed into Safari's address bar as a `data:` URL (no website): a heading "Ready", a field labelled Email and a Send button whose click writes "Clicked " and the field's text into the heading. `simctl openurl` refuses a `data:` URL (LSApplicationWorkspaceErrorDomain error 115). The page's process was 85695 (`WebViewProcessID` in Safari's tree), Safari's 85662.

Before the change:

| Command | Result |
| --- | --- |
| `tree` | Safari only: no page element |
| `tree --pid 85695` | The page: Ready, Email, Send. Send's frame 8, 188, 97 × 69, where the screenshot draws it |
| `wait --label Send --pid 85695` | `condition-met` |
| `press --label Send`, `set-value --label Email …` | Refused before input: no match in the snapshot |
| the same with `--pid 85695` | Refused before input: "requested PID differs from foreground application process and does not host it" |
| `tap` on the field, `type 'tap ok'`, `tap` on Send | The heading read "Clicked tap ok": the page could be used by points all along |

After it (`acceptsShownProcess` on the simulator platform):

| Command | Result |
| --- | --- |
| `set-value --label Email web-1 --pid 85695` | `acknowledged`, `valueMatches: false`, the field unchanged, as with a web input on the phone |
| the field changed to "zz" by taps and keys, then `press --label Send --pid 85695` | `accepted`, `selection: explicit-pid-shown-by-frontmost-or-centre-hit`, `hostPid: 85662`; the heading went from "Clicked tap ok" to "Clicked zz" |

No offset was needed for the hit: Safari's remote element spans the whole screen from 0, 0. Not run: a web view that does not start at the screen's corner (an app's `WKWebView` under a bar), `scroll` on a page, and Safari on the phone, which has only been seen in Chrome.

## A search on an iPhone simulator, and a table row's two objects

On 2026-11-20, a new simulator of this project's own, `manzanero-research-phone` (iPhone 17, iOS 27.2), macOS 27.2.1, Xcode 27.2, with the iOS probe built by `build-run` and launched with `-ProbeList YES` ([list probe](../internals/probe-app.md#list-probe)). The tree held 18 of the lists' 100 elements at launch: rows 1 to 13 and the first columns.

| Command | Result |
| --- | --- |
| `scroll --id probe.list.col.35 --search 80 --toward right`, then `--id probe.list.col.3 --toward left` | `postcondition-verified` in 16 and 15 steps |
| `scroll --id probe.list.row.55 --search 80`, then `--id probe.list.row.2 --toward up` | The rows were found and brought on screen in 4 and 16 steps, and the check afterwards failed: "target centre hit is another native element" |
| `press --id probe.list.row.31` and `press --label "Row 32"`, rows on screen | Refused before any input with the same sentence |
| What the hit test at a row's centre answered | An element with the row's identifier, label and frame, visible, and another object than the tree's: the tree holds the `UITableViewCell`, and UIKit answers a hit with its own element for that row |

The guard compared objects only. It now also accepts a hit in the same process that has the target's frame and its identifier, or its label when the target has no identifier (`DirectAccessibilityAction.sameElement`; the live label is attribute 3). A view that merely covers the target has neither, and a row with another identifier or label is still refused. After the change, on the same simulator:

| Command | Result |
| --- | --- |
| `press --id probe.list.row.31`, `press --label "Row 32"` | `accepted`, and `wait --id probe.list.last --until value` met `row-31` and `row-32` |
| `scroll --search 80` to row 58 down, row 2 up, column 38 right, column 2 left | `postcondition-verified` each: 2, 16, 16 and 17 steps |

So `scroll --search` works in four directions on an iPhone simulator, and plain table rows can be pressed there. The collection view's cells answered a hit with the tree's own object and needed no change.

Not shown: a plain table row on a physical iPhone, where the same guard runs and nothing was tried; an iPad; a list whose rows do not share an edge; a table row hidden under another view with the same frame and no identifier or label, which the rule refuses by construction and no app showed.

## Simulator input and accessibility

**2026-11-15**, one simulator: iPhone 17e (390 × 844 points at 3×), iOS 27.2 runtime (24B8117), headless (Simulator.app not running). Host macOS 27.2.1 (26B131), Xcode 27.2 (27B52), CoreSimulator 1174.21, Swift 6.4.2. The simulator was booted for the run and shut down afterwards; no other simulator and no physical device was contacted. Apps: the project's probe app and Settings. Route and limits: [simulator input](../guides/simulator-input.md).

| Command | Observed |
| --- | --- |
| `doctor` | `simulator-input` (18 interfaces) and `simulator-accessibility` (22) available |
| Any command on the shut-down simulator | `tree` refused with `device-not-ready` before any connection |
| `tree` | Probe: 9 nodes, the three readouts with their JSON values and `nativeAttributes["3003"]` = the probe's bundle identifier. Settings: 133 nodes. Lock screen: 105 nodes. Home Screen: failed, the full-depth SpringBoard snapshot came back empty after about 3 s (depth 4: 0.39 s, depth 10: 2.0 s in a separate experiment) |
| `press-id probe.touch.reset` | Accepted; the probe session changed and no touch was recorded |
| `press-label Appearance`, later `press-label General` | Settings navigated (screenshot, and a wait for the next page's row) |
| `scroll-id com.apple.settings.standBy` | Native true, postcondition verified; the row moved from y 799 to y 377 (screenshot) |
| `wait-id probe.touch.summary` | `condition-met` in one poll, 0.10 s |
| `wait-id` for a missing identifier, `--timeout 2` | Exit 124, `timed-out` after 5 polls, 2.04 s |
| `wait-label "Reset probe" --until enabled --timeout 0` | Met |
| `wait-label General` started 1.5 s before `simctl launch` of Settings | Met after 8.5 s and 13 polls, following the process change (two PIDs observed) |
| `wait-label Dark` in Settings' Appearance | Timed out `not-visible`: the SwiftUI static text reports visibility false while its row reports true |
| `tap`, `long-press`, `swipe`, `drag` on the probe | Delivered at the requested positions; see the runner results below. Tap at (0.5, 0.45): received (0.5, 0.44984), held 0.074 s. 0.8 s long press held 0.800 s. 0.8 s drag: 30 moves, 0.802 s |
| `tap` on a Home Screen icon | Opened the probe |
| `button home` | Returned to the Home Screen (screenshot) |
| `button lock` | Display black; the frontmost process became SpringBoard's lock screen |
| `button home` on the dark display, then `swipe 0.5 0.99 0.5 0.4 0.3` | Lock screen shown, then unlocked back to the probe |
| `tap` on Settings search, `type 'Wi-Fi 5'` | The field read `Wi-Fi 5` |
| `key backspace` twice, `key return` | The field read `Wi-Fi`; return submitted the search ("No Results") |
| SIGINT / SIGTERM during a 5 s `long-press` | Exit 130 / 143; the probe recorded the contact `ended` after 0.95 s / 1.0 s, none left down |
| `tap` while another process held a 3 s `long-press` | Refused immediately with `device-busy` naming the holder; a concurrent `wait-id` (no lease) was met |
| `--platform simulator` runner, built-in plan | 6 single-contact actions delivered; multi-contact ones refused, measured `missing`, run stopped after 3 consecutive dispatch failures (expected) |
| Runner, 8 single-contact actions × 5 | 40/40 delivered; start error median 0.0001, max 0.0005; hold error median +0.6 ms, max +5.4 ms ([details](../internals/probe-touch-runner.md#simulator-runs)) |
| `mise run test:mcp-live` (real stdio MCP session) | Passed: `get_ui_tree`, `press_element` reset, `tap`, `wait_for_element` reading one new gesture, `screenshot`, `record_screen`, synthetic `request_handoff`, `get_screen` (accessibility method). Run twice, once in each foreground-selection state below |

Findings beyond the research:

- The project's own request archives unarchive with secure coding into the framework's `AXPTranslatorRequest`, and the archived responses decode with the physical decoder unchanged ([research open question 3](../archive/simulator-input-research.md#open-questions-and-the-experiment-that-settles-each)).
- Client type 2 is what makes a hit test over an empty area work: with type 0 it failed with error 8, with type 2 it returned the container; at an element centre both returned the element.
- **Frontmost selection is not always available.** After the first boot the frontmost request answered within seconds. After a second fresh boot it answered with no application for at least 15 minutes, whatever was in front (Home Screen, probe, Settings), also through Apple's own `AXPTranslator` layer, while centre hits and explicit-PID trees worked. The session therefore falls back to a centre hit with client type 2 and reports which was used (`foregroundSelection`). The single-contact runner pass and the MCP check were repeated in that state and passed.
- Twelve taps and swipes sent with no drain before disconnect all arrived; the 380 ms drain is kept from IDB's measurement on another model, not from evidence here.
- The first request after boot was slow (about 3 s for the first tree) only on the first boot.

Not observed: rotation or landscape, iPad or other families, other runtimes or Xcode versions, two contacts or more, Unicode entry, volume buttons, and a simulator under Xcode's own UI tests or with Simulator.app open.

**Second run and physical re-check, 2026-11-15 at `7b1bfbd`.** A separate run on the same simulator repeated the refusal when shut down, `tree` (9 probe nodes), `press-id probe.touch.reset`, a `tap` sent at (0.3, 0.6) and recorded by the probe at (0.3, 0.59992), a 0.4-second `swipe` recorded with exact endpoints and 16 moves, both waits (met, and exit 124), `screen auto` on Settings (accessibility, 141 nodes) and `button home`. The probe's recent-gestures readout was read through the tree here for the first time, about 500 bytes for two gestures.

Because the accessibility code shared with the phone was refactored, the iPhone 13 mini was re-checked with the same build: `tree` (137 nodes, both cleanups acknowledged), `press-label`, `wait-id` met and timed out with exit 124, `scroll-id` with its postcondition verified (a row moved from y 793 to 416), `screen auto`, `swipe`, a 2-second native recording (39 frames) and `button home` all behaved as before. A `scroll-id` for a row that the lazy Settings list had not yet created was refused before sending with "no match", which is the documented limit, not a change.

## Two contacts on the simulator

**2026-11-16**, same iPhone 17e simulator, iOS 27.2 runtime (24B8117), Xcode 27.2 (27B52), macOS 27.2.1, headless; the probe app in front. `pinch 0.5 0.5 0.2 0.5 0.6` was recorded as two simultaneous contacts (`maxActive` 2) from (0.4, 0.5) and (0.6, 0.5) to (0.2504, 0.5) and (0.7504, 0.5). The measurement runner with `--platform simulator` and a four-action plan (a 0.6 s spread and a 0.4 s inward pinch, two parallel upward paths over 0.5 s, two paths moving apart over 0.8 s), five rounds: 20 of 20 actions and 40 of 40 contacts `delivered`, all through the recent-gestures readout; `maxActive` 2 in every action; start error median 0.0003, max 0.0005; end error median 0.0004, max 0.0082; hold error median +0.5 ms, max +9.2 ms; foreground identity matched on all 21 readbacks.

## Three to five contacts on the simulator

**2026-11-16**, same simulator and versions. The simulator's `universalhidservice` answered the phone's Universal HID requests; it lists two touchscreens, one per display, and only the primary display's delivered (details in [research open question 1](../archive/simulator-input-research.md#open-questions-and-the-experiment-that-settles-each)). `multi-tap 0.3 0.45 0.5 0.45 0.7 0.45` reached the probe as three simultaneous contacts at (0.3, 0.44984), (0.5, 0.44984) and (0.7, 0.44984), held 0.082 s, through service 257. The built-in measurement plan over five rounds: 70 of 70 actions and 145 of 145 contacts delivered, every scheduled contact count (one to five) reached; start error at most 0.0005; absolute hold error median 0.7 to 3.0 ms per contact count, max 20.5 ms ([table](../internals/probe-touch-runner.md#simulator-runs)). The display information request (`getdisplayinfo`) needs the device identifier and the host CoreDevice version (651.32 here); without either it answered with a `CoreDevice.ActionError` naming the missing key.

## Rotation and iPad on the simulator

**2026-11-16**, iPhone 17e (390 × 844 points at 3×) and iPad mini (A17 Pro) (744 × 1133 points at 2×), both on the iOS 27.2 runtime (24B8117), headless; same host and Xcode. The probe app was rebuilt for iPhone and iPad (full screen) and launched with `-ProbeAllowRotation YES`; the device orientation was changed through the simulator's `devicecontrol.orientation` service (`changeOrientation`). Route and mapping: [simulator input](../guides/simulator-input.md#how-it-works).

Findings, each from direct readback of the probe:

- `getdisplayinfo` reported `nativeOrientation: rot0` on both models and `currentOrientation` `rot270` (landscape left), `rot90` (landscape right), `rot180` (iPad upside down). With the iPhone turned upside down, the interface stayed `rot90`.
- Before mapping, a raw digitizer tap at (0.2, 0.3) in landscape left landed at (0.30016, 0.8) of the 844 × 390 interface and (0.7, 0.6) at (0.59992, 0.3): the digitizer is portrait-native. After mapping, `tap 0.2 0.3` landed at (0.19984, 0.3) in landscape left and right on the iPhone and at (0.2, 0.3) ± 0.0003 in all four orientations on the iPad; multi-tap, pinch and swipe likewise.
- The tree's frames were interface points in landscape. `press-id probe.touch.reset` failed at the centre-hit guard with error 8 until hit points were mapped to native points; afterwards it was accepted in every orientation on both models. `set-value-id probe.text.field` matched in landscape on both models (after the probe's field moved to the top of the screen in landscape; lower down it reported itself not visible).

Measurement runner, built-in plan, five rounds each (70 actions, 145 contacts per run), all through the recent-gestures readout with identity matched on every readback:

| Simulator | Orientation | Delivered | Contacts | Start error median / max per contact count 1, 2, 3, 4, 5 | Absolute hold error max per contact count (ms) |
| --- | --- | --- | --- | --- | --- |
| iPhone 17e | portrait | 70/70 | 145/145 | 0.0002/0.0002, 0.0004/0.0005, 0.0001/0.0002, 0.0001/0.0001, 0.0004/0.0004 | 20.5, 19.3, 4.0, 4.1, 4.8 |
| iPhone 17e | landscape left | 70/70 | 145/145 | 0.0004/0.0005, 0.0001/0.0004, 0.0002/0.0004, 0.0002/0.0002, 0.0001/0.0004 | 4.2, 13.3, 3.6, 4.2, 4.7 |
| iPhone 17e | landscape right | 70/70 | 145/145 | 0.0004/0.0005, 0.0001/0.0004, 0.0002/0.0004, 0.0002/0.0002, 0.0001/0.0004 | 14.9, 3.2, 2.0, 1.9, 2.4 |
| iPad mini | portrait | 70/70 | 145/145 | 0.0001/0.0003, 0.0001/0.0002, 0.0003/0.0003, 0.0003/0.0003, 0.0002/0.0002 | 12.3, 12.3, 7.8, 1.9, 2.2 |
| iPad mini | landscape left | 70/70 | 145/145 | 0.0003/0.0003, 0.0002/0.0003, 0.0002/0.0003, 0.0002/0.0002, 0.0001/0.0003 | 3.7, 4.1, 2.3, 1.9, 2.6 |

Every scheduled contact count was reached in every action. Median absolute hold errors were 0.7 to 3.0 ms. Not run: the runner in upside-down and landscape-right on the iPad (single taps, multi-taps, swipes and presses were checked there by hand), other iPad models, Split View or windowed iPad apps (the probe requires full screen), and orientation changes during an action (the two display reads would refuse a change between them, not one during sending).

## Volume buttons and the Home Screen tree on the simulator

**2026-11-16**, iPhone 17e, same versions. Volume: one press of usage 233 (the phone's volume-up) on the button service showed the system volume HUD with its level raised; usage 234 lowered it to empty. `button volume-up` through Manzanero returned `dispatched`. Both are now accepted on simulators.

Home Screen (second page, SpringBoard in front): with raw snapshot requests, depth 6 answered in 0.53 to 0.63 s, 8 in 0.87 to 0.99 s, 9 in 1.25 s, 10 in 1.8 to 2.5 s (with the page's icons and the dock; depth 8 and 9 lacked the dock), 12 came back empty after 3.0 s. Directly after an empty full-depth answer, every snapshot of SpringBoard, at any depth, came back empty within a millisecond, three rounds out of three; about three seconds later depth 10 answered again. With the shallow retry, `tree` on the Home Screen returned 123 nodes (22 records cut at the limit) in 12.5 s and 11.6 s, of which 8.1 s and 7.8 s were waiting. `wait-label Probe` was met in one poll (11.9 s in all). `press-label Probe` was refused at the exact centre-hit guard with "target centre hit is another native element"; `wait-label Settings` timed out because that icon was on the other page (visible false).

## Unicode entry by set-value on the simulator

**2026-11-16**, same simulator and versions, with the probe's new text field (`probe.text.field`, readout `probe.text.value`). `set-value-id probe.text.field 'mañana 🚀 中 héllo'` returned `acknowledged` with `valueMatches: true`, and the readout showed exactly that text (23 UTF-8 bytes, 16 scalars). Then ten values in a row (one ASCII letter, accented Latin, emoji, CJK, Greek, Hebrew, Devanagari, a skin-tone ZWJ emoji sequence, and 301 characters) each matched in the receipt and in the readout's byte count; three more by label (`set-value-label "Probe text field" …`, including Japanese and a family emoji) also matched. `type ' ok 5'` and `key backspace` afterwards appended at the caret of the focused field, so HID typing and set-value combine as documented.

Refusals: a `set-value-id` on the summary readout (a static text) was refused at the settable query with nothing sent. With the first probe build the set-value focused the field and the on-screen keyboard covered it; the next set-value was refused by the visibility guard (`stage=live-attributes`). The probe field now has no on-screen keyboard. Physical `set-value-*` is refused before any device query.

Paste: `printf … | simctl pbcopy <UUID>` exited 0 three times, and `simctl pbpaste` each time returned 13 characters of other text, not the copied text (the content was not recorded). `simctl pbinfo` listed one item with promised `public.utf8-plain-text`, `public.html`, RTF types and `com.apple.coredevice.dtpasteboardd.sync`. Simulator `paste` stays refused.

Also observed: after the probe's XCUITest suite ran on this simulator (6 of 6 tests passed, including a new text-field test), every snapshot of the probe came back empty within 1 ms, also after relaunching the probe; frontmost and application requests answered. A reboot cleared it. In about the first minute after the reboot, four snapshots came back empty; then 20 of 20 trees in a row succeeded.

## Keyboard layouts on the simulator

**2026-11-16**, the build committed as `76a322d`; the German row and the first Latin American row ran on the same code before its keyboard type changed from ANSI to ISO (German's table is the same in both), one iPhone 17e simulator, iOS 27.2 runtime (24B8117), headless (no Simulator or DeviceHub window opened). Host macOS 27.2.1 (26B131), Xcode 27.2 (27B52), Swift 6.4.2; host input source Spanish – ISO. The simulator was booted for the run with `manzanero boot` and shut down afterwards; no other simulator was touched. No physical device was contacted. Research and design: [keyboard layouts](../archive/keyboard-layouts.md).

Method: the simulator's hardware layout was set by writing an input mode with an explicit `hw=` into `AppleKeyboards` (global domain) and into `KeyboardLastUsed` and `KeyboardsCurrentAndNext` of `com.apple.keyboard.preferences` with `xcrun simctl spawn <UUID> defaults write`, then the probe app was relaunched. The probe's field was focused with `set-value-id probe.text.field x` and emptied with `key backspace`; the text was sent with `type --layout <name> --simulator <UUID> -- '<text>'`, and the readout `probe.text.value` was read from `tree`. "Exact" means the readout's `text` equalled the requested string code point for code point.

| Simulator input mode | Command | Readout | Receipt `deviceLayout` |
| --- | --- | --- | --- |
| `es_ES@sw=QWERTY-Spanish;hw=Spanish - ISO` | `type --layout spanish-iso 'Año Ñandú ¿Qué? ¡Sí! €5 ç <º> @# à ü'` (106 events) | Exact: dead acute and grave (`ú é í à`), dead diaeresis (`ü`), Shift (`Ñ ¿ Q`), Option (`€ @ #`), `<` on HID 53 and `º` on HID 100 | `matches` |
| same | `type --layout spanish-iso 'ok → no'` | Unchanged; refused with exit 64: "cannot type '→' (U+2192), character 4 …", pointing to set-value | — |
| `de_DE@sw=QWERTZ-German;hw=German` | `type 'hello'` (no layout, so `us`) | Unchanged; refused with exit 64: "uses the german hardware keyboard layout, not us. Pass --layout german …" | — |
| same | `type --layout german 'Grüße, Straße! @ € ê ÄÖÜ y<z> {[\|]} ~'` | Exact: `ß` and umlauts on their own keys, `y`/`z` swapped back, Option `@ € { [ \| ] } ~`, dead circumflex `ê` | `matches` |
| `es_419@sw=QWERTY-Spanish;hw=Latin American` | first build (ANSI keyboard type): `type --layout latin-american '\|°¬ ñÑ ¿? á'` | `<>≤ ñÑ ¿? á`: HID 53 typed the ISO table's `<`, `>`, `≤` instead of the ANSI `\|`, `°`, `¬` | `matches` |
| same | after switching the tables to the ISO type: `type --layout latin-american '<>≤ \|°¬ ñÑ ¿? á'` | Exact | `matches` |
| `fr_FR@sw=AZERTY-French;hw=French` | `type --layout french 'Ça va? àéèùç ê ë 1234 @#€ AZERTY qw'` | Exact: AZERTY letters, Shift digits, dead circumflex and diaeresis, Option `€` | `matches` |
| `en_US@sw=QWERTY;hw=Automatic` (the simulator's default) | ``type 'Ab9!z;[ ~`"<>?'``, then `type ' mañana café über ß €'` | Exact: US ASCII, Option dead keys (`ñ é ü`), Option `ß` and Shift+Option `€` | `not-checked` (`hw=Automatic`) |
| `de_DE@sw=QWERTZ-German;hw=Automatic` | MCP `type_text` over a real stdio session, `platform: simulator`, `layout: german`, `Grüße @ ê` | Exact; `isError: false` | `not-checked` (`hw=Automatic`) |

Other observations, from the research on the same simulator (details in [keyboard layouts](../archive/keyboard-layouts.md#where-the-layout-comes-from)):

- With `hw=Automatic`, `de_DE` typed German and `es_ES` Spanish – ISO, but the multilingual `es_419@…;hw=Automatic;ml=120` typed US.
- A layout change reached the probe only after it was relaunched; a running probe kept the previous layout.
- An explicit `hw=German` in an `es_ES` mode typed German: the explicit value wins over the language.
- The host's Spanish – ISO input source did not change what the simulator typed.

Not verified: any physical device (only US ASCII has ever been typed on a phone); layouts other than the five above; Shift+Option dead keys outside US; input-method layouts (Japanese, Chinese, Korean); Caps Lock on; texts near the 2048-event limit; other runtimes and Xcodes. The simulator's keyboard preferences were restored to their earlier values (`en_US@sw=QWERTY;hw=Automatic`, no `AppleKeyboards`) after the run.

## Layout detection

**2026-11-16**, macOS 27.2.1 (26B131), Xcode 27.2 (27B52), 262 keyboard layouts on the Mac; the probe was 12 keys in 215 groups. Each run used the probe app's `probe.text.field`; the result was checked against the app's own readout `probe.text.value`. Guide: [finding the layout](../guides/physical-typing.md#finding-the-layout-detect-layout).

**Simulator**: one iPhone 17e, iOS 27.2 runtime (24B8117), booted for the run and shut down afterwards. The hardware layout was set as for the [typing checks](#keyboard-layouts-on-the-simulator) (input mode written with `defaults write`, app relaunched) and restored afterwards to the earlier preferences (`en_US@sw=QWERTY;hw=Automatic`, no `AppleKeyboards`; iOS had changed `DictationLanguagesEnabled` on its own and that was put back too).

| Simulator input mode | Arrived | Result | `deviceSetting` | Restore |
| --- | --- | --- | --- | --- |
| `en_US@sw=QWERTY;hw=Automatic` (the default) | `` [`o\'#q=z^;5 `` | `ambiguous`: the ten US-like layouts | `automatic` | `cleared-to-original`, confirmed; readout empty |
| `es_ES@sw=QWERTY-Spanish;hw=Spanish - ISO` | `` `<oç´·q¡z&ñ5 `` | `detected`, `--layout spanish-iso` | `explicit`, agrees | `cleared-to-original`, confirmed |
| `de_DE@sw=QWERTZ-German;hw=German` | `ü<o#ä§q´y&ö5` | `ambiguous`: `abc-qwertz`, `austrian`, `german` | `explicit`, agrees | `cleared-to-original`, confirmed |
| `fr_FR@sw=AZERTY-French;hw=French` | `` ^<o`ù3a-w6m( `` | `ambiguous`: `abc-azerty`, `belgian`, `french`, `french-numerical` | `explicit`, agrees | `cleared-to-original`, confirmed |
| French, field holding `hola señor ✓`, through MCP `detect_keyboard_layout` over a real stdio session | as above | `ambiguous`, `isError: false` | `explicit` | `set-value`, confirmed; readout `hola señor ✓` |
| SIGINT 3 s into a run | — | Exit 130, during the first set-value (not sent) | — | `unchanged`, confirmed |
| SIGINT 4.6 s into a run, after the probe was typed | — | Exit 130 | — | `set-value`, confirmed; readout `hola señor ✓` |

Each run took about 7 seconds. The two dead keys in the Spanish probe that do not compose (grave before `<`, acute before `·`) arrived as `UCKeyTranslate` predicts. After the setting was put back to `hw=Automatic` without relaunching the app, one more run still came back with the French group (`deviceSetting: automatic`): detection reports what the running app applies, which is what `type` will meet, not what the setting says.

**Phone**: iPhone 13 mini (iOS 27.2.1, wired), the probe app in front, the field holding `<>≤ ºª\` from earlier checks.

| Command | Observed |
| --- | --- |
| `detect-layout --id probe.text.field` | 8.7 s. Arrived `` `<oç´·q¡z&ñ5 ``; `detected`, `--layout spanish-iso`; restore `set-value` after 13 backspaces, confirmed; the readout showed `<>≤ ºª\` again |
| `set-value … x`, `key backspace`, then `type --layout spanish-iso` with `` ¿Qué? ¡Sí! "x" (p) [a] {b} <c> #1 $2 %3 &4 /5 =6 +7 *8 ^9 ~0 @€ºª\\|;:,._-'¨ç `` (76 characters, 226 events) | The readout's text equalled the requested string: 76 scalars, 86 UTF-8 bytes |
| `set-value … '<>≤ ºª\'` | The field's earlier text put back; `valueMatches: true` |

Not covered: other phones and phone layouts (only Spanish – ISO, which this phone uses), fields other than the probe's (autocorrecting, SwiftUI, web), MCP against the phone, input-method layouts, and a phone whose iOS ships a different table from the Mac's.

## Selectors that are not exact

2026-11-21, `manzanero-research-phone`, the probe's list screen. `press --label 'row 1' --match contains` was refused before anything was sent, listing ten matches (Row 1, Row 10 to Row 13 and five more), as an ambiguous exact selector is. `press --label '^Row 12$' --match regex` was accepted and the probe's `Last:` label read `row-12`. `wait --id list.row.3 --match contains --timeout 2` met `visible`. `scroll --id 'probe\.list\.row\.5[0-9]$' --match regex --index 1 --search 10` found `probe.list.row.50` in four steps and verified its postcondition. `press --label '(' --match regex` exited 64 with "not a valid regular expression". Not run on a device; the physical commands share the selector code with the simulator's.

## Other simulator families

## Simulator completeness run: iPad, iPhone Duo and Apple Watch

2026-11-21, at the human owner's request: every command family on an iPad mini (A20 Pro), briefly an iPad Pro 13-inch (M5), the iPhone Duo (`manzanero-research-duo`), an Apple Watch Series 12 (`manzanero-research-watch`) and an Apple Watch Ultra 4 (`manzanero-research-watch-ultra`). Runtimes iOS 27.2 (24B8117) and watchOS 27.2 (24S118), Xcode 27.2, macOS 27.2.1, the build of that afternoon (with `launch` options and `--match`, before the settings commands). Run by a delegated agent of laia-LLM. The iOS probe was installed on the iPads and the Duo, a text-field app on the Ultra, and both were removed afterwards. No sound, volume key or `--audio`.

| Commands | iPad mini | iPhone Duo | Watch Series 12 | Watch Ultra 4 |
| --- | --- | --- | --- | --- |
| Find and check | works | works | works | works |
| Touch | partly: a four-path `multi-drag` was cancelled by iPadOS after 0.09 s (also 0.13 s for a one-second one, and on the iPad Pro); two, three and five paths arrived whole at the probe | works, folded and unfolded, against the probe | works (`tap`, `swipe`, `long-press` effects seen); the multi-contact commands moved the interface, with no way to count contacts | as the Series |
| Buttons and keys | works (`home`, `lock`, `key`); `side`, `action`, `wake` refused | works; `wake` refused | partly: `home` works, `side` opens Control Center, `action` and `lock` do nothing, `key` and `wake` refused | partly: `home`, `side` work, `action` opened "Choose Action", `lock` does nothing |
| Text | works (`type`, `detect-layout`, `set-value`); `paste` refused | works, folded and unfolded | partly: `type` refused, `set-value` changes only the reported value; `detect-layout` was not refused and left `x` in the field (refused since, below) | as the Series |
| Accessibility read | works, the Home Screen too; `wait` visible, gone, value, a timeout's exit 124, `--match contains` and `regex` | partly: Home Screen tree empty, as recorded; one error 17 two seconds after a launch on a fresh boot, gone three seconds later | works | works |
| Accessibility act | works: `press --label 'row 1' --match contains --index 1`, and a regex with `--index 3` pressed Row 3 | partly: `press` in the letterboxed probe failed with error 8, as recorded (built since, below) | works (`press`, `scroll --id`, `set-value`) | works |
| `scroll --search` | works, four directions | works, four directions, unfolded | works, up and down (Website Data in 4 steps) | fails: "the list stopped moving after 1 search step(s)", in Settings and Settings › General |
| Pictures, `record` | works | works, with and without `--display` | works | works; `screen ocr` reads nothing of the large-digit face |
| Apps | works; `--relaunch -- -ProbeList YES`, `--language es` and `--env A=1` were seen in the process's arguments and environment | works; the first `open-url` after its prompt looked lost, because `wait --until value` on `probe.url` timed out; rechecked the same day, the URL had arrived (the tree read `1 manzanero-probe://first`) while the wait answered `not-visible`: on the folded Duo's 466 × 678 screen the probe's `probe.url` reports itself not visible at y 460, and a value wait needs a visible element. Read the value from `tree` there | install, uninstall and `open-url` not run | works; `open-url` of a scheme nothing handles fails (error 115) |
| `console`, `last-crash`, `logs`, `handoff --until`, `batch` | works (`build-run` too, 13 s) | works | works | works |

Other observations: on the Duo a `tap` after `button lock` was dispatched where the iPad refused it as display off, and it took three `button home` presses to leave the lock screen; on the watch a Maps location prompt stayed up after `terminate` and caught later touches; simulator `screenshot`, `boot`, `shutdown`, `install` and `uninstall` print no JSON; `unfold` was seen after four display reads and `fold` after eighteen.

Changed after the run, the same day: `detect-layout` is refused on a watch with the keyboard refusal, and was checked so on `manzanero-research-watch`. A letterboxed app on the Duo is pressed by moving the hit check by the window's centred offset ([guide](../guides/iphone-duo.md#the-inner-display-unfolded)): `press --id probe.log.emit` was accepted and `set-value --id probe.text.field` wrote "duo ok". The Ultra's search was reproduced in Settings (`com.apple.NanoSettings`), and the guess first written here (every row already on screen) was wrong: General's row sat at y 255 of 257, mostly below the edge. The search anchors on elements without children, here the rows' texts, and a watch shrinks rows towards the list's edges, so the texts started at x 42.5, 43.8 and 85 and only two shared a line; that pair's lowest text was on screen, so its scroll moved nothing and the search stopped. The rows themselves, which all start at x 2, are now candidates too (before the texts when no texts form a list, after them otherwise). Afterwards `scroll --label Bluetooth --search 15` found Bluetooth in 5 steps on the Ultra and in 4 on the Series 12, and Website Data was found in Settings › General on the Ultra.

**The four-path drag on the iPad, looked at again** the same evening, on the iPad mini (A20 Pro) simulator (iOS 27.2) with the iOS probe installed by `build-run`, each drag after `press --id probe.touch.reset`, the probe's summary read from `tree`:

| Paths, iPadOS's gesture settings | What the probe received |
| --- | --- |
| Four, upward, both switches on (the default) | Nothing: the iPad went to its Home Screen, iPadOS's four-finger gesture |
| Two, three and five, upward, both switches off | Every contact began, moved 27 to 30 times and ended |
| Four, upward, with Settings › Multitasking & Gestures › Four & Five Finger App Switching off | 4 began, 4 cancelled after one move each |
| Four, with Productivity Gestures off as well: upward, downward, sideways, close together, over 0.6 s and over 3 s | The same each time, cancelled after one move |
| Four contacts that do not move (start and end alike) | 4 began, 4 ended, none cancelled |
| The same four paths on `manzanero-research-phone` (iPhone, iOS 27.2) | 4 began, 120 moves, 4 ended |

So iPadOS cancels four moving contacts whatever their direction, with both of its gesture switches off, and lets five through; four contacts that stay put are not cancelled, and an iPhone takes the same four paths whole. The tool sends them as it sends two, three and five. Which recognizer of iPadOS claims them is not known; the switches were put back on and the probe removed afterwards.

Three simulators created for this work, headless (Simulator.app not opened): `manzanero-research-tv` (Apple TV 4K (4th generation) at 1080p, tvOS 27.2, 24K150), `manzanero-research-watch` (Apple Watch Series 12 (46mm), watchOS 27.2, 24S118) and `manzanero-research-duo` (iPhone Duo, iOS 27.2, 24B91016s). Host macOS 27.2.1 (26B131), Xcode 27.2 (27B52). No physical device was contacted. Background and the first pass are in [the research](../archive/other-families-research.md); the commands are described in [Apple TV](../guides/apple-tv.md), [Apple Watch](../guides/apple-watch.md) and [iPhone Duo](../guides/iphone-duo.md).

## Simulator closing runs of 2026-11-22

Items left open on the roadmap that need no hardware, run by laia-LLM on simulators only (host macOS 27.2.1, Xcode 27.2). No physical device was contacted.

**`batch` with touch steps on an iPhone simulator** (`manzanero-research-phone`, iOS 27.2, the iOS probe in front). One batch of seven steps: `press --id probe.touch.reset`, `tap`, `double-tap`, `swipe` (0.3 s), `multi-tap` with two points, `long-press` (0.6 s), `wait --until visible`. `status: completed`, seven of seven, each step's receipt from `coresimulator-dtuhid`. The probe then read five gestures, six contacts began and six ended, none cancelled, `maxActive` 2, the swipe with 14 moves, each at its point to within 0.0002. The long press was not among them: it was aimed at y 0.75, which is inside the probe's text field (y 642 to 682 of 874 points), which takes the touch itself; a plain `tap` there was not counted either, and a long press at y 0.6 was. A step with a missing operand (`swipe` without its seconds, `wait --until exists`) was refused before anything ran, as designed.

**`fold` straight after boot, nothing else booted** (`manzanero-research-duo`, iOS 27.2, the phone simulator shut down first, so the Duo was the only simulator booted on the Mac). Right after `bootstatus` returns, the display information reads `backlightState: unknown`, then both `LCD` and `LCD-1` `activeOn` for about six seconds, then the folded state on its own, with the hinge at 0 throughout. With the 10 s bound (40 reads), in three boots of `fold`, `unfold`, `fold`, `unfold`: three of six folds were not observed, the first of a boot and twice the second, about 25 s after boot; one was observed at read 38. One missed fold was followed with `displays`: it had settled 14 s after it was sent. Once settled (a minute after boot), six folds of six were observed after 13 or 14 reads, 3 to 5 s. So it was neither load nor other simulators: a Duo that has just booted folds slowly, up to 14 s. The bound became 20 s (80 reads). With it, in seven boots: every first fold was observed, five of them after 41 to 46 reads (11 to 13 s), which the old bound would have missed. One fold, 13 s after a boot, was not observed: the hinge read 0 and both displays stayed `activeOn` for over 40 s more, so the simulator itself stayed between states; the receipt said `displayObserved: false` and the next `unfold` was observed after two reads. One `unfold` 15 s after a boot was not observed within 20 s either, and the next fold was. The receipt is right in both cases; nothing is resent, as designed.

**`scroll --search` on a list whose rows share no edge** (`manzanero-research-phone`, the iOS probe with `-ProbeList YES -ProbeListStagger YES`: each row's label at its own x, about 13 rows in the tree, none below or above the screen). Three faults, fixed that evening:

| Run | Before | After |
| --- | --- | --- |
| `--search 40` to row 55 | Failed after 30 s with "no reply within 0.1 seconds": on a simulator the session had the standard 30 s whatever the search's steps, where a physical one has 30 s plus 3 s a step. It now has the search's allowance | Ran out its 40 steps, then (below) reached row 55 in 18 s, `postcondition-verified` |
| Four searches of four steps down | The list went to rows 11–23, then back up to rows 1–13: a step that moved the list back counted as progress | A backward move is a failed try; row 55 in 18 s and row 60 in 20 s |
| `--search 40 --toward up` from row 60 | Stopped after 4 steps: with every row a line of its own, the highest candidates were the `Last` label and the strip's columns, which move nothing upward | Leaving out elements that form a list the other way, from rows 48–60 to row 1 in 50 steps over two runs (48 s) |

Row 1 and row 60 were then pressed and `probe.list.last` read `row-1` and `row-60`. A staggered step moves about one row upward and four downward, because the table holds no rows beyond the screen. With the final code the plain list and strip still searched in four directions (row 55 in 6 s, row 1 in 19 s, columns 38 and 2 in about 20 s), and so did the tvOS probe on `manzanero-research-tv` (row 35 in 9 s, row 1 in 21 s, columns 28 and 2 in 13 and 14 s).

**`set-value` on a SwiftUI field** (`manzanero-research-phone`, the iOS probe's new [SwiftUI form](../internals/probe-app.md#swiftui-form-probe), a `TextField` with a label and an identifier). `set-value --id probe.swiftui.field 'Año café'`: `acknowledged`, `valueMatches: true`, and the app's bound value read `Año café` with one change. `set-value --label 'Probe name' second`: the same, bound value `second`, two changes. So on iOS the request reaches a SwiftUI field's binding, unlike on watchOS, where it changes the field's text without the bound value ([other families](../guides/apple-watch.md#digital-crown-and-side-button-apple-watch)).

**Watch typing in other keyboard languages** (`manzanero-research-watch`, Apple Watch Series 12, watchOS 27.2, its language set with `defaults write -g AppleLanguages` and `AppleLocale` and rebooted, then put back to its original `en-US, en-ES, es-ES` and `en_US@rg=eszzzz`). In German the keyboard is QWERTZ with Ü, Ö and Ä, and every function key is labelled in German: the first `type 'Zoey 42!'` typed `Zoey` and stopped at the space, whose key is labelled `Leerzeichen`. The keys' identifiers are not translated (`shift`, `more`, `space`, `delete`), nor their classes; with keys named by them ([other families](../guides/apple-watch.md#digital-crown-and-side-button-apple-watch)), `type 'Zoey 42! a[1]#€x & b'` left Contacts' Vorname, Prénom and First name reading exactly that, in German, French and English. A `type` sent two seconds after pressing the field once found no keyboard yet; it now waits up to three seconds for it, and one sent at once typed `Al 7`. With no field pressed it still refuses with nothing sent. No contact was saved.

**`--index` in a two-column layout, and a regression fixed** (`manzanero-research-duo` unfolded, Settings in its two-column layout). `press --label General` listed five matches, the third the visible sidebar row; `press --label General --index 3` and even `press --id com.apple.settings.general` then failed with "target centre hit is another native element". Settings' root reported its frame as 669 × 951, unrotated, in the 951 × 669 interface, and the letterbox correction of 2026-11-21 took that for a narrow window and moved the hit by (141, −141). With the check requiring a window that fits inside the interface, `--index 3` pressed General, `press --label Accessibility --index 1` opened Accessibility (its VoiceOver row in the tree), and the letterboxed probe (root 469 × 669) was still pressed by `probe.touch.reset` and `probe.log.emit`.

## Press refused on the Duo and the Apple TV: the hit-test client type

**2026-11-16**, `manzanero-research-duo` (Settings) and `manzanero-research-tv` (Settings). Reproduced: `press --label General` on the Duo was refused at `stage=target-hit` with `target centre hit is another native element`. With temporary diagnostics, the fresh snapshot had two `General` nodes: the row (visible, 362 × 52 pt) and its static text child (visibility false), so the selector had already chosen the row as the only visible match. The hit test at the row's centre, sent with client type 2 as the simulator bridge then did for every hit, answered with an unrelated zero-size, invisible container near the top of the tree, not the row or its text. Sent with client type 0 (what the physical route sends for element hits) it answered with the row, and the press was accepted and Settings opened General (a wait for `About` was met). After the change (element hits type 0, the process-selection centre hit still type 2):

| Simulator | Command | Observed |
| --- | --- | --- |
| Duo | `press --label General`, then `press --label About` | Both accepted; the tree then showed the About page |
| Duo | `scroll --label "44,15 GB"` on About | Native true, the text moved from y 628 to 590; postcondition `failed` on visibility (the SwiftUI static text reports not visible, as noted in [simulator input](../guides/simulator-input.md#observed-limits)) |
| TV | `press --label "Video and Audio"` | Accepted; the tree then showed the Video and Audio page (`VIDEO`, `AUDIO`, `CALIBRATION`) |

The selector, duplicate-match rule and press guards in `DirectAccessibilityAction` are unchanged and physical requests are unchanged. Not re-checked: the iPhone 17e simulator (in use elsewhere), where type 2 had worked; the Home Screen icon press refused there by the same guard may have the same cause.

## A Face ID prompt on a simulator

**2026-11-24**, `manzanero-research-phone` (iOS 27.2), the iOS probe with its new [biometric button](../internals/probe-app.md#biometric-probe). Face ID was disabled on the simulator at the start (`settings --biometrics state`).

| Step | Observed |
| --- | --- |
| `settings --biometrics on`, then the probe's value | `biometry=faceID`: the app sees Face ID enrolled |
| `press --id probe.biometrics.request` | Accepted; the screenshot showed the probe with no prompt drawn, the tree's foreground process changed, and the probe's value was not readable until it ended |
| `simctl spawn … notifyutil -p com.apple.BiometricKit_Sim.pearl.match`, later `settings --biometrics match` | The probe's value `success` |
| A press and `pearl.nomatch` | The "Face Not Recognized / Try Again" alert with Try Face ID Again and Cancel, drawn in the screenshot. Not in the default tree (SpringBoard's, two labels); in `LocalAuthenticationUIService`'s (`tree --pid`): `com.apple.localauthentication.ax.authentication.alert`, `….button.cancel`, `….button.try-again` |
| `press --id com.apple.localauthentication.ax.authentication.button.cancel --pid <that process>` | Accepted; the probe's value `failed:-2` (user cancel) |
| The same through the tool: press, `settings --biometrics nomatch`, `wait --id ….button.cancel --pid … --until visible`, `press` it | `posted`, `condition-met`, `accepted`; `failed:-2` |
| Press, `settings --biometrics match` | `success` |
| `settings --biometrics match --device <UDID>` | Refused, `unsupported-operation`, nothing contacted |
| `settings --biometrics off` | `enabled: false`, as the simulator was found |

## Element handles on a simulator

**2026-11-23**, `manzanero-research-phone` (iOS 27.2), the iOS probe in front.

| Step | Observed |
| --- | --- |
| Two `tree` reads in separate sessions | Every node's `handle` the same in both (14 nodes; the reset button `ax:86455:d5af…`) |
| `press --handle <reset button's handle>` | `status: accepted`, selector `by: handle`; the probe's session changed from `acf05f88288e1c67` to `916a636351de2cea`, as a press of the reset button does |
| `launch --relaunch` of the probe, then `press --handle` with the old handle | Refused before sending (`ambiguous-or-missing-target`, `inputSent: none`, stage `first-snapshot`): the new process has new handles |
| `wait --handle <current handle> --until visible` and `wait --handle <old handle> --until gone` | `condition-met`, reasons `visible` and `absent` |

## Hold on a simulator

**2026-11-23**, `manzanero-research-phone` (iOS 27.2), the iOS touch probe in front, `batch --simulator` with the new simulator stream (`ADCSimulatorPerformLiveDigitizerReports`). The probe's own readouts, read from screenshots, are the ground truth.

| Batch | Observed |
| --- | --- |
| `hold 0.5 0.5`, `tap 0.2 0.3`, `release`, sent at once after a `launch --relaunch` of the probe | Receipt: 7 reports, release confirmed by the barrier. The probe recorded nothing: it was not yet taking touches |
| The same, a minute later | One gesture of two contacts: c0 (0.500, 0.500) for 0.106 s and c1 (0.200, 0.300) for 0.081 s, both ended |
| `hold 0.5 0.6`, `wait --id probe.touch.reset --until visible`, `tap 0.3 0.7`, `release` | The wait failed after 12 s: the simulator returned no accessibility snapshot of the probe. The hold had sent 49 reports (48 refreshes) and was released by the failed step, confirmed; the probe recorded one contact at (0.500, 0.600) for 12.107 s, ended. A plain `tree` with nothing held failed the same way, so the hold was not the cause; VoiceOver had been switched on and off on that simulator earlier the same evening (`settings --voiceover`), and after `simctl shutdown` and `boot` the tree read 14 nodes |
| The same after the restart | The wait was met (`visible`) while the contact was down; the probe recorded one gesture: c0 (0.500, 0.600) for 0.165 s and c1 (0.300, 0.700) for 0.081 s, both ended; release confirmed |

## The new tools over MCP

**2026-11-16**, a real stdio `manzanero mcp` session fed from a file, against the three simulators at once: `list_displays` (Duo), `press_remote play-pause` (TV probe), `rotate_crown 200` (watch probe) and `screenshot` with `display: LCD` (Duo). All four answered `isError: false`; over six sessions the probes counted every Play/Pause and moved the crown value by exactly 1.0 per call, and the PNG was written. When the first `tools/call` followed `notifications/initialized` with no pause, it sometimes got no response at all (in about half of eight such sessions, each time a `list_displays` call; the same `list_displays` alone also answered in one run and not in another, and two sessions starting with `inspect_device` answered). With a one-second pause after initialization three sessions in a row answered every call. This looked like a startup race in the MCP session, not in these tools; it was one, and is fixed ([MCP calls sent without waiting](iphone.md#mcp-calls-sent-without-waiting)).

## Key combinations and the new keys on a simulator

**2026-11-26**, `manzanero-research-phone` (iPhone 17, iOS 27.2), Xcode 27.2 (27B52), macOS 27.2.1; the iOS probe launched with `-ProbeSwiftUI YES`, its field pressed by accessibility so the software keyboard was up. The field's value and the probe's bound value, read from the tree, are the ground truth.

| Step | Observed |
| --- | --- |
| `type 'hello world'`, then `key a --modifier command`, then `type X` | Receipt `route: keyboard-schedule`, `modifiers: [command]`, `sampleCount: 4`; the field and the bound value read `X`: Command-A selected the whole text and the typed letter replaced it |
| `key b --modifier shift`, `key 7`, `key minus` | `XB7-`: Shift-B typed a capital, the digit and the minus key their US characters |
| `key home`, `key delete-forward`, `key backspace` | `XB7`: Home did not move the caret in this single-line field (delete-forward at the end deleted nothing; backspace took the minus) |
| `key left`, `key delete-forward` | `XB`: delete-forward removed the character after the caret |
| `key left --modifier command`, `key f5`, `key period` | `.XB`: Command-Left moved the caret to the start, F5 changed nothing visible, the period went in at the start |
| `key f13`, `key a --modifier hyper` | Refused before any input (`usage`) |

## Dismissing the software keyboard on a simulator

**2026-11-26**, `manzanero-research-phone` (iPhone 17, iOS 27.2), Xcode 27.2 (27B52), macOS 27.2.1, looking for what a `hide-keyboard` command could send. Whether the keyboard was up was read from the foreground app's tree, where the simulator's keyboard is part of the app's own hierarchy: a `UIRemoteKeyboardWindow` with a `UIInputSetHostView` (328 points high at y 546), `UIKeyboardLayoutStar` and 32 visible key elements (`UIAccessibilityElementKBKey`, with identifiers such as `shift`, `delete`, `space`, `Return`); with the keyboard down the tree had none of them. A focused text field's traits also carry one more bit (2097152) while it is being edited. Screenshots matched each reading.

| Field | Sent | Keyboard afterwards |
| --- | --- | --- |
| The iOS probe's SwiftUI field (`-ProbeSwiftUI YES`), empty, pressed by accessibility | `key escape` | Still up |
| The same | `key return` | Gone (single-line SwiftUI field; the field kept its value) |
| Settings' search field, empty, pressed by `--with-value Search` | `key return` | Still up: the keyboard's search key is disabled while the field is empty |
| The same | `key escape` | Still up |
| The same | `swipe` down over the suggestions list | Still up |
| The same | `swipe` down from the keyboard's prediction bar | Still up |
| The same | `tap` on the empty area between the list and the field | Still up |
| The same | `press --label close` (the search's own close button) | Gone, and the search closed |

Hardware-keyboard events did not hide the software keyboard either: it stayed up after each key. So the one generic key that dismissed it, Return, also submits a single-line field and would put a newline into a multi-line one, and in an empty search field it does nothing. No command was built: `hide-keyboard` is listed as not built in the [roadmap](../roadmap.md#not-built).

## fill on a simulator

**2026-11-26**, `manzanero-research-phone` (iPhone 17, iOS 27.2), Xcode 27.2 (27B52), macOS 27.2.1. The field's value, and in the probe its bound value, read from a fresh tree after each command, are the ground truth.

| Field | Command | Observed |
| --- | --- | --- |
| The iOS probe's SwiftUI field (`-ProbeSwiftUI YES`), empty | `fill --id probe.swiftui.field 'Año café 🚀'` | `route: set-value`, `status: filled`, exit 0; field and bound value `Año café 🚀`, one change |
| The same field, holding that text | `fill --keys --id probe.swiftui.field 'hello there'` | Steps press `accepted`, select-all and type `dispatched`; read back by handle, `valueMatches: true`, `filled`; field and bound value `hello there` |
| The same | `fill --keys --label 'Probe name' 'ñ→'` | Refused before any input: the us layout cannot type `→` |
| The probe's bound-value text (not a field) | `fill --id probe.swiftui.bound x` | Refused at the settable check, nothing sent, with the hint to `--keys`; the field unchanged |
| Settings' search field showing `Wi` | `fill --keys --with-value Wi Wi-Fi` | `filled`: the handle read back `Wi-Fi` although the value selector no longer matched; the search's own close button then closed it |

One `fill --keys --with-value Search` sent right after relaunching Settings, which reopened on another page, failed at the press with nothing sent (no match).

## Sliders on a simulator

**2026-11-26**, `manzanero-research-phone` (iPhone 17, iOS 27.2), Xcode 27.2 (27B52), macOS 27.2.1. Two sliders: the iOS probe's new SwiftUI `Slider` (`-ProbeSwiftUI YES`, `probe.swiftui.slider`, 0...100, the app's value shown by `probe.swiftui.level`), a `UISlider` in the tree with the adjustable trait (4096) and value `25%`; and Settings › Accessibility › Display & Text Size › Larger Text, whose cell `DYNAMIC_TYPE_SLIDER` (370 points wide, a small and a large "A" at its ends) holds a `PSSegmentableSlider` (330 points wide) with twelve steps (Larger Accessibility Sizes was already on), both reporting the step as a percentage (`27%` for Large).

Accessibility set-value, sent with the existing `set-value`:

| Slider | Sent | Observed |
| --- | --- | --- |
| Settings' text-size cell | `set-value --id DYNAMIC_TYPE_SLIDER --index 1 50%` | `acknowledged`, `valueMatches: false`; the value stayed `27%` and the text size Large, and the screenshot showed `50%` written over the cell's small "A" label until Settings was relaunched |
| The probe's slider | `set-value` with `60%`, `60` and `0.6` | Each `acknowledged`, `valueMatches: false`; the screenshot showed the thumb near 60 % while the accessibility value stayed `25%` and the app's value 25 |

Drags, measured before the command was written: a `drag` of about ten points that started on the thumb moved nothing; the same move preceded by a 24-point lead-in away and back, sent as one `gesture`, moved it. Over four lead-in gestures between 113 and 139 points the value moved 9 to 10 points further than the finger's travel over the track (15.5 points in from each end) predicted.

`slider`, as built (at most four drags, each aiming short by the last drag's surplus):

| Slider | Command | Observed |
| --- | --- | --- |
| Probe | `slider --id probe.swiftui.slider 70` from 25 | `reached` at 68 in two drags; the app's value 67.6 |
| Probe | `0`, then `100` | `reached` at 0 and at 100, one drag each |
| Probe | `80 --tolerance 1`, `20`, `35 --tolerance 1`, `90`, `50`, `65 --tolerance 1`, `10` | All `reached` (81, 22, 34, 88, 50, 65, 10) in three or four drags; intermediate values overshot and undershot by up to 9 points |
| Settings | `slider --id DYNAMIC_TYPE_SLIDER 27 --tolerance 4` from 18 % (Medium) | The inner slider was taken (its handle in the receipt); `reached` 27 in two drags (36, then 27); `settings` read the text size as Large again |

Earlier builds of the loop are not recorded as results: one that scaled corrections by the drags' ratio oscillated (80 from 100: 72, 84, 76), one that aimed short by the mean surplus stopped outside a tolerance of 1 (80 from 45: 89, 86, 82), and one that used the cell's frame for a stepped slider missed the thumb (`not-moved`). During these runs the text size was changed by a drag to Extra Extra Large and then to Medium, and set back to Large by the last `slider` above.

## A simulated hardware keyboard hides the software keyboard

**2026-11-26**, `manzanero-research-phone` (iPhone 17, iOS 27.2), Xcode 27.2 (27B52), macOS 27.2.1. The human owner's proposal after the [dismissal search](#dismissing-the-software-keyboard-on-a-simulator): make the simulator count a hardware keyboard as attached, as Device Hub's per-simulator "Simulate Hardware Keyboard" switch does. Answer: **yes**, the software keyboard is hidden while the state is on, in every field tried, and comes back when it is switched off.

**The call and its argument**, read from the binaries before any call. `-[SimDevice setHardwareKeyboardEnabled:keyboardType:error:]` (CoreSimulator) sends the BOOL and the byte through the simulator's host-support MIG interface (`host_support_mig_keyboard_set_enabled`) to `CoreSimulatorBridge` in the simulator, which calls GraphicsServices' `GSEventSetHardwareKeyboardAttachedWithCountryCodeAndType(enabled, 0, keyboardType)` on its main queue (country code 0). The same GraphicsServices call is made by the simulator's `SimulatorHID.framework` when an Indigo keyboard message carries keyboard type 204, 205 or 206, passing the type minus 204; so the byte takes 0, 1 or 2, which are IOKit's HID standard keyboard types `kIOHIDStandardTypeANSI`, `ISO` and `JIS` (`IOHIDKeys.h`). That reading is inferred from the code paths; on the simulator 0, 1 and 2 each hid the keyboard alike. CoreSimulator has no matching getter (its only keyboard selectors are this one and `setKeyboardLanguage:error:`), and no other binary searched (Xcode 27.2's shared frameworks, Device Hub, the developer private frameworks) names the selector, so how Device Hub's switch (DeviceKit's `simulateHardwareKeyboard`) reaches the simulator was not established. While the simulator is shut down the call fails: "Unable to lookup in current state: Shutdown" (`SimError` 405).

The keyboard was read from the foreground app's tree: the keyboard host (`UIInputSetHostView`), `UIKeyboardLayoutStar` and the 38 key elements (`UIAccessibilityElementKBKey`) stay in the tree in both states, so what tells them apart is their frame and `visible`. Screenshots matched each reading.

| Step | Observed |
| --- | --- |
| Default state, the iOS probe's SwiftUI field (`-ProbeSwiftUI YES`) pressed | Keyboard up: host at y 546, 328 points high, 32 of 38 keys visible; the field carries the editing trait bit |
| The call with `YES`, type 0, the field still focused | Within 1.5 s the keyboard left the screen: host and layout below the 874-point screen (y 874 and 918), every key `visible: false`, the input assistant bar off screen too. The field kept focus (editing bit, caret drawn). Nothing else was left on the screen: no accessory bar, no shortcuts bar |
| `type hello` | `dispatched`; the field and its bound value read `hello`, keyboard still hidden |
| `set-value --id probe.swiftui.field 'Año café'` | `acknowledged`; field and bound value `Año café` |
| The probe relaunched, the field pressed again | Editing bit set, keyboard host off screen, no key visible |
| Settings' search field pressed | Focused with its caret, the search bar stayed at the bottom of the screen where it sits with no keyboard; host off screen, no key visible. `type Hardware` entered the text ("No Results") |
| Settings › General › Keyboard | A **Hardware Keyboard** row under Keyboards, which is absent in the default state |
| The probe's SwiftUI field: `fill --keys … 'hello there'`, `fill … 'Año'` | `filled` both times (routes `keys` and `set-value`), `valueMatches: true` |
| `detect-layout --id probe.text.field` (the reference field) | `arrived` `` [`o\'#q=z^;5 ``, the US group of layouts, as in the default state. In the SwiftUI field it read smart quotes (`’`) and listed layouts only after undoing them, which is that field's autocorrection, not the setting |
| The simulator shut down and booted again | Off: the field pressed after the boot showed the software keyboard (32 keys visible). The state does not survive a reboot |
| The call with `YES`, type 1, the field focused; then `NO` | Keyboard hidden; with `NO` it came back in the still focused field (32 keys visible, screenshot) |
| The same with type 2, then `NO` | The same |
| With the state off, Settings relaunched | No Hardware Keyboard row; the search field pressed showed the keyboard (32 keys visible) |

The same day, after `settings --hardware-keyboard` was built on this call: with the probe's SwiftUI field focused and the keyboard up, `settings --hardware-keyboard on` answered `status: set` (exit 0) and the keyboard left the screen (no key visible); `type abc` filled the field and its bound value; `settings --hardware-keyboard off` answered `set` and the keyboard came back in the still focused field (32 keys visible, screenshot). `doctor` listed `simulator-hardware-keyboard` as available.

The simulator was left with the state off, as found. Not tried: an iPad simulator (whose keyboard and Hardware Keyboard settings differ), a multi-line field, a web field, and the keyboard's language with the state on (Settings' Hardware Keyboard page was not opened).


## Sliders after the lead-in in small steps

**2026-11-26**, `manzanero-research-phone` (iPhone 17, iOS 27.2), Xcode 27.2 (27B52), macOS 27.2.1, the probe's SwiftUI slider (`-ProbeSwiftUI YES`, 323 points of travel for the thumb's centre). The slider's corrections had been found wasteful on a phone ([record](iphone.md#key-fill-slider-and-frames---stdout-on-the-phone)), and a first fix (long and short drags' surpluses kept apart) still left two of fourteen targets unreached here: a correction that planned half a point of travel moved the value 7.

**What a drag's shape does**, measured with `gesture` sequences from 50%, two or three times each, as the thumb's movement beyond the finger's own travel:

| Lead-in | Travel planned | Beyond the finger's travel |
| --- | --- | --- |
| One jump of 24 points away and back (as built) | 120 points | 16 to 17 points |
| The same | 15 points | 8 points, and once 21 |
| The same, with 300 ms at rest before lifting | 120, 15 | The same: the pause changes nothing |
| None | 120 points, 30 points | 3 to 4 points short, 12 points short |
| 16 points away and back in 2-point steps every 20 ms | 15 points | 9.5, 9.5, 9.5 |
| The same, 24 and 12 points | 15 points | 9.5 to 9.9; 7.9 to 9.5 |
| The same, 16 points | 8 points backward | 9.6 to 11.9 |
| The same | 120 points | 17 to 20.5 |
| The same | None | 11, 18, 20 |

So the slider takes hold of the contact once it has moved about 10 points and keeps that distance to it. With the lead-in as one jump, the hold fell at the far point on some drags and on the way back on others; in small steps it falls at the same place. A contact that ends where it began is the one unsteady case, and a long drag adds about as much again.

**`slider` rebuilt on that**: a lead-in of 16 points in 2-point steps, a first drag that aims short by 10 points, later ones by what the last drag of their kind added (a correction may end behind its own start), and no drag that ends within 4 points of where it began. Sixteen targets in a row, each from the last: 70, 0, 100, 30, 50, 90, 10, 65, 33, 67, 5, 95, 48, 52, 97, 3. All `reached` within the default tolerance of 2 (eleven of them within 1), seven in one drag and nine in two.


## A SwiftUI panel over a map, 2026-11-26

**2026-11-26**, `manzanero-research-phone` (iPhone 17, iOS 27.2, 24B8117), Xcode 27.2 (27B52), macOS 27.2.1, the iOS probe's [sheet screen](../internals/probe-app.md#sheet-probe). An agent in another project had reported, from a SwiftUI app whose bottom panel rests at a low detent over a map, that `press --id` refused a button that a `tap` at its centre opened, that `tree` gave it `visible: false`, and that a `wait --label` timed out while the label was on the screen.

**Which ingredient matters.** The panel was tried four ways, with `tree`, `press`, `wait` and a direct reading of the live attributes and of accessibility's hit test at each element's centre (an opt-in test against the simulator's session, not kept):

| Panel | Behind it | Panel's `List` rows, tick, "Advance" | "Open details" (in the panel, outside the list) | Button covered by the panel |
| --- | --- | --- | --- | --- |
| System sheet at a 300-point detent | Plain background | `visible: true`; `press --id probe.sheet.advance` accepted and the tick turned over | Visible; `press` accepted, `Presses: 1` | `visible: false`; `press` refused, the hit at its centre answered `Row 2` |
| System sheet | MapKit `Map` | Visible | Visible | Not visible; the map's points of interest under the sheet not visible either |
| Custom overlay at the bottom of a `ZStack` | Plain background | Visible | Visible | Not visible |
| Custom overlay | MapKit `Map` | **`visible: false`**, live attribute 32 false too; the hit test at each centre answered the map (`MKBasicMapView`'s `VKMapView`, label "Map", frame 0,0 402x874) | Visible, hit answered itself | **`visible: true`**, and the hit at its centre answered the button itself |

So the fault needs both a custom overlay and the map behind it, and touches what is inside the panel's `List` (a UIKit collection view hosted by SwiftUI), not the panel's other content. Accessibility then places the map over the list and the covered button over both: its visibility and its hit test agree with each other and disagree with the screen. A screenshot showed the list drawn over the map, and real touches went by what is drawn: two `tap`s at the centre of "Advance" turned the tick from 1 to 3.

**What the tool did with it**, before the change: `press --id probe.sheet.advance` refused at stage `live-attributes` with the message reported ("target enabled/visible state is unavailable, changed or unsuitable"); a `wait` for the tick's label never met `visible`; and `press --id probe.sheet.covered` was **accepted** and activated the covered button (`Covered button (1)`), because every guard read it as a visible element whose centre answers itself.

**After the change** (refusals that say which check failed and what the centre answers; `wait`'s `timeoutDetail` and `--until present`):

| Step | Observed |
| --- | --- |
| `press --id probe.sheet.advance`, overlay and map | Refused, nothing sent: "accessibility reports the element not visible (snapshot and live visibility attributes false); 1 element matched the selector. Accessibility's hit test at its centre answers another element (label 'Map', frame 0,0 402x874), which accessibility places over this one. …" |
| `wait --id probe.sheet.row.1 --timeout 3` | Exit 124; `timeoutDetail`: "1 element matched the selector (1 path in the tree); the condition was not met: not-visible. … answers another element (label 'Map', frame 0,0 402x874) … --until present waits for the element whatever accessibility says of its visibility." |
| `wait --label 'Tick <n+1>' --until present --timeout 30` | Met after 13.4 s, when the probe's timer turned the label over |
| `press --id probe.sheet.covered`, overlay and map | Still accepted, and it activated the covered button: nothing in accessibility's answers tells it from a visible button |
| System sheet, plain background: `press --id probe.sheet.button`, `press --id probe.sheet.advance`, `wait --label 'Tick <n+1>'` (default `visible`) | Accepted (`Presses: 1`; tick 1 to 2), and met after 17.3 s |
| System sheet: `press --id probe.sheet.covered` | Refused; the message names `Row 2` (`probe.sheet.row.2`) as what accessibility answers at its centre |

Not reproduced here: the report's own screen (a system sheet over a map, as far as its description goes), which this probe's system sheet over a map did not misread. Not tried: a `ScrollView` instead of a `List` in the panel, other map content, an iPad simulator, and any physical device; the physical route reads the same attributes and makes the same hit test ([guide](../guides/direct-accessibility.md#when-accessibility-says-not-visible)), so the same app would presumably read the same way on a phone.


## A wait longer than a minute, 2026-11-26

**2026-11-26**, `manzanero-research-phone` (iPhone 17, iOS 27.2, 24B8117), Xcode 27.2 (27B52), macOS 27.2.1, the probe's sheet screen as a system sheet. After `wait --timeout` was raised from 60 to 600 seconds: `wait --label 'Tick 4' --timeout 120`, started at `Tick 0` with the label turning over every 20 s, was met after 83.0 s and 114 polls in one session (exit 0). Not run: a wait of the full ten minutes, and any wait over a minute on a physical device.

Later: both ran on the iPhone 13 mini on 2026-11-27 ([four minutes](iphone.md#a-wait-of-several-minutes-and-drag-and-swipe-without-a-duration-2026-11-27), [ten](iphone.md#press---tap-if-hidden-in-landscape-a-wait-of-ten-minutes-and-the-first-read-after-a-page-load-in-safari-2026-11-27)).


## drag without a duration, 2026-11-26

**2026-11-26**, `manzanero-research-phone` (iPhone 17, iOS 27.2, 24B8117), Xcode 27.2 (27B52), macOS 27.2.1, the iOS probe's touch surface. After the duration became optional: `drag 0.3 0.45 0.7 0.45` was received as one contact from (0.300, 0.450) to (0.700, 0.450) lasting 0.501 s with 28 moves, and `drag 0.3 0.45 0.7 0.45 2` as the same path lasting 2.002 s, as before. The `--dry-run` plan of the first shows the operands with `0.5` added.


## type's layout report on a default simulator, 2026-11-26

**2026-11-26**, `manzanero-research-phone` (iPhone 17, iOS 27.2, 24B8117), Xcode 27.2 (27B52), macOS 27.2.1, the probe's SwiftUI form, the simulator's keyboard preferences untouched (`en_US@sw=QWERTY;hw=Automatic`) and its simulated hardware keyboard off. After the receipt's wording changed: `type 'hello 9'` into the pressed field gave `deviceLayout.status: automatic`, with the reason that the setting names no layout to compare with `us`, that this is not a fault, and that `detect-layout` finds the layout the app applies; the bound value read `hello 9`. Resolving `Automatic` was not attempted: the runtime's tables had predicted German and Spanish – ISO but not the multilingual `es_419` mode, which typed US ([typing on simulators](#keyboard-layouts-on-the-simulator)).


## `press --tap-if-hidden` on a simulator, 2026-11-27

**2026-11-27**, `manzanero-research-phone` (iPhone 17, iOS 27.2, 24B8117), Xcode 27.2 (27B52), macOS 27.2.1, the iOS probe's [sheet screen](../internals/probe-app.md#sheet-probe), rebuilt that day with its `List taps: <n>` count (`probe.sheet.listTaps`). Each reading below is a fresh `tree`, taken seconds apart, well inside the tick's own 20-second turn; screenshots were looked at before and after.

| Screen | Step | Observed |
| --- | --- | --- |
| Overlay over the map | `tree` | `probe.sheet.advance`, the tick and the rows `visible: false`, as on 2026-11-26: the probe's new count did not change the fault |
| Overlay over the map | `press --id probe.sheet.advance` | Refused as before, nothing sent: not visible, the hit at its centre answered `label 'Map', frame 0,0 402x874`; `Tick 0` stayed |
| Overlay over the map | `press --id probe.sheet.advance --tap-if-hidden`, twice | Exit 0, `route: tap-at-frame-centre`, `accessibilityPress: false`, `accessibility: {visible: false, hitAtCentre: another-element, hitElement: label 'Map', frame 0,0 402x874}`, point 341, 696.8 in a 402 x 874 interface (normalized 0.848, 0.797). `Tick 0` to `Tick 1` to `Tick 2`, `List taps` 0 to 1 to 2, the covered button's count 0 throughout; the screenshot showed the list drawn over the map |
| Overlay over the map | `press --id probe.sheet.covered --tap-if-hidden` | Refused, nothing sent: accessibility reads that button (wrongly) visible and its centre answers it, so a plain press takes it. The flag does not catch this opposite fault |
| System sheet, plain background | `press --id probe.sheet.covered` | Refused as before; the hit at its centre answered `Row 2` (`probe.sheet.row.2`, frame 8,744 386x50) |
| System sheet, plain background | `press --id probe.sheet.covered --tap-if-hidden` | Exit 0; `hitElement` `Row 2`. The tap went to the panel's list over the button: `List taps` 0 to 1, `Covered button (0)` unchanged. The screenshot showed the button under the panel's rows |
| System sheet, plain background | `press --id probe.sheet.button` (no flag) | Unchanged: `status: accepted`, `nativeAccepted: true`, `Presses` 0 to 1 |
| System sheet, plain background | `press --id probe.sheet.button --tap-if-hidden` | Refused, nothing sent, as an element a plain press takes; `Presses` stayed 1 |

Not run: a landscape interface (unit tests cover the point's normalization and a letterboxed window's offset), an iPad simulator, and any physical device.

Later: on the iPhone 13 mini on 2026-11-27, in portrait and in both landscapes ([portrait](iphone.md#the-probes-sheet-screen-on-the-phone-2026-11-27), [landscape](iphone.md#press---tap-if-hidden-in-landscape-a-wait-of-ten-minutes-and-the-first-read-after-a-page-load-in-safari-2026-11-27)). The same phone read the panel over the map as this simulator does.

## A scripted debugger attach to the probe, toward `views`

**2026-11-27**, `manzanero-research-duo` (the project's iPhone Duo simulator, iOS 27.2), Xcode 27.2 (27B52, `lldb-2103.0.34.407`), macOS 27.2.1, on the human owner's word for this first step. The question: is a scripted attach dependable enough to build a view-hierarchy command on? The probe, a debug build, was launched with `simctl launch`, which gives its process ID, and then three times in a row:

```sh
xcrun lldb --batch -o "process attach --pid <pid>" \
  -o 'expression -l objc -O -- (id)[[[[UIApplication sharedApplication] windows] firstObject] recursiveDescription]' \
  -o 'process detach'
```

| Run | Exit | Time | Result |
| --- | --- | --- | --- |
| 1 | 0 | 21.6 s | Attached (the process stopped with `SIGSTOP`), printed the hierarchy, `Process <pid> detached` |
| 2 | 0 | 5.8 s | The same |
| 3 | 0 | 6.3 s | The same |

The expression printed the window and every view under it with what accessibility does not give: classes (`UIWindow`, `UITransitionView`, `UIDropShadowView`, the probe's own `ProbeApp.ProbeSurfaceView`, `UITextField`, `UITextFieldLabel`), frames in their parents' coordinates, autoresizing masks, gesture recognizers, background colours and each view's layer. After the third detach the process was still running and a `tree` read the probe's ten identifiers, so an attach and a detach leave the app as it was.

So the attach is dependable on a simulator, at about six seconds a capture once the debugger has started once, during which the app is stopped. Not tried: constraints and a picture per layer, which need a longer expression or Apple's own support library; a SwiftUI screen; the same on a physical device, through `lldb`'s `device select` and `device process attach`; and what happens to an input or a recording in flight while the app is stopped.

Later: the stages below tried each of these, and the `views` command built from them is on the branch `research/views`, not on `main` ([roadmap](../roadmap.md#not-built)).

## The keyboard type in `detect-layout` and `type` on a simulator, 2026-11-27

**2026-11-27**, `manzanero-research-phone` (iPhone 17, iOS 27.2, 24B8117), Xcode 27.2 (27B52), macOS 27.2.1 (26B131), the build that compares every layout under the ANSI, ISO and JIS keyboard types (on this Mac 262 layouts give 387 tables; the probe is the same 12 keys as before). The iOS probe's `probe.text.field`, each result read back from `probe.text.value`; screenshots before and after. The simulator was not rebooted.

**Setting the layout.** The method of the [earlier runs](#keyboard-layouts-on-the-simulator), an explicit `es_419@sw=QWERTY-Spanish;hw=Latin American` written with `defaults write` and the probe relaunched, was not applied: `detect-layout` still came back with the US group, and a Control-Space did not switch to it; iOS rewrote `KeyboardsCurrentAndNext` to `en_US` and emoji. With the simulated hardware keyboard attached, Settings › General › Keyboard › Hardware Keyboard listed English (US) and Spanish (Latin America), each on `Automatic`, and **no keyboard type row** (the phone's page has one). Choosing Latin American for English (US) there did not change `KeyboardLastUsed`; writing `en_US@sw=QWERTY;hw=Latin American` first into `AppleKeyboards`, `KeyboardLastUsed` and `KeyboardsCurrentAndNext` and relaunching the probe did.

**The simulated keyboard's type does not change the table.** With Latin American in force, `settings --hardware-keyboard on` with the byte 0 (ANSI, the tool's), then 1 and 2 (a temporary build), each followed by `detect-layout`, and once with the probe relaunched after the call: every arrival was ``´<o}{#q¿z&ñ5``, the ISO table (HID 53 gave `<`; ANSI gives `|`). With the US layout, 2 (JIS) and 0 both gave ``[`o\'#q=z^;5``, the ISO table (JIS gives ``@`o]:#q^z&;5``), also after a relaunch. So the simulator cannot show the ANSI or JIS tables, and `settings --hardware-keyboard` was left without a type option.

| Simulator input mode | Command | Result |
| --- | --- | --- |
| `en_US@sw=QWERTY;hw=Automatic` (the default) | `detect-layout --id probe.text.field` | `ambiguous`, the US-like group; arrived ``[`o\'#q=z^;5``; `keyboardTypeStatus: per-layout` (`us`, `abc`, `canadian`, `us-extended`, `unicode-hex-input`: `determined`, `keyboardTypes [ansi, iso]`, `--keyboard-type iso`; `australian`, `dutch`, `brazilian`, `polish-pro`, `turkish-qwerty`: `not-needed`); restore `cleared-to-original`, confirmed |
| `en_US@sw=QWERTY;hw=Latin American` | `detect-layout` | `detected`, `latin-american`; arrived ``´<o}{#q¿z&ñ5``; `keyboardTypeStatus: determined`, `keyboardTypes [iso, jis]`, `keyboardType: iso`, `typeOptions: --layout latin-american --keyboard-type iso`, `typeTextFields {layout: latin-american, keyboard_type: iso}`; `deviceSetting` explicit, agrees; restore confirmed |
| same | `type --layout latin-american '<>\|°'` (no type) | `keyboardType: iso`, 12 samples; the field held exactly `<>\|°` |
| same | the same with `--keyboard-type iso`, then with `--keyboard-type jis` | `iso` and `jis`, 12 samples each; exactly `<>\|°` both times |
| same | `type --layout latin-american --keyboard-type ansi '\|°'` | `keyboardType: ansi`, 6 samples (HID 53, Shift+53); the field held `<>`: the ANSI table's keys into an ISO simulator, as predicted |
| same | `type --layout latin-american --keyboard-type ansi '<'` | Refused, exit 64, nothing sent: "The latin-american keyboard layout under the ANSI keyboard type cannot type '<'" |
| `es_ES@sw=QWERTY-Spanish;hw=Spanish - ISO` | `detect-layout` | `detected`, `spanish-iso`; arrived ``` `<oç´·q¡z&ñ5 ```; `keyboardTypeStatus: not-needed`, `keyboardType: null`, `typeOptions: --layout spanish-iso` |

Put back: `AppleKeyboards` deleted, `KeyboardsCurrentAndNext` two `en_US@sw=QWERTY;hw=Automatic`, the keys iOS and Settings had added (`KeyboardLastUsed`, `KeyboardLastUsedForLanguage`, `KeyboardLayoutLastUsedForKeyboard`, `KeyboardInputModeUpdateDate`) deleted and `DictationLanguagesEnabled` written back; the exported `com.apple.keyboard.preferences` then equalled the export taken before the run. The simulated hardware keyboard was switched off, Settings closed, and the probe relaunched on its default screen, where `detect-layout` again arrived as US.

## A simulated hardware keyboard on an iPad simulator, 2026-11-27

**2026-11-27**, `manzanero-research-ipad`, created for this run with `create-simulator` (iPad mini (A20 Pro), iOS 27.2, 24B8117), booted with `boot`, the probe installed from its existing simulator build, and shut down again at the end; Xcode 27.2 (27B52), macOS 27.2.1. The interface is 756 x 1158 points, portrait. The iOS probe's SwiftUI form (`-ProbeSwiftUI YES`). The keyboard was read from the foreground app's tree, as on the [iPhone simulator](#a-simulated-hardware-keyboard-hides-the-software-keyboard): keys (`UIAccessibilityElementKBKey`) and their `visible`, the keyboard host (`UIInputSetHostView`) and the input assistant (`TUISystemInputAssistantView`); a screenshot matched each reading.

| Step | Observed |
| --- | --- |
| Default state, the field pressed | Keyboard up: host at y 818, 340 points high; the shortcuts bar on top of it (`SystemInputAssistantView`, 55 high, undo, redo and paste on the left, three prediction cells in the centre); 38 of 43 keys visible |
| `settings --hardware-keyboard on`, the field still focused | `status: set`. The keyboard and the shortcuts bar left the screen: the host 17 points high at y 1141 and not visible, no key in the tree. The field kept focus (editing trait, caret drawn). No floating bar or minimised keyboard took its place. The only mark at the bottom was a short curve in the bottom-right corner, which the keyboard had covered before and which is not in the tree (the window's corner, inferred) |
| `type hello` | `dispatched`; field and bound value `hello`; the keyboard's keys back in the tree, none visible |
| `set-value --id probe.swiftui.field 'Año café'` | `acknowledged`; field and bound value `Año café` |
| `fill --id probe.swiftui.field --keys 'hello there'`, then `fill … 'Año'` | `filled` both times (routes `keys` and `set-value`), `valueMatches: true`; the screenshot showed `Año` and no keyboard |
| Settings › General › Keyboard | A **Hardware Keyboard** row beside Keyboards and Text Replacement. General also listed a Trackpad row |
| Settings › … › Hardware Keyboard (read, nothing changed) | English (US) "Automatic — U.S." and Spanish (Latin America) "Automatic — Latin American", Modifier Keys, Auto-Capitalization, Auto-Correction, the "." shortcut and "Press … for Emoji" (the globe key drawn as an image). **No keyboard type row**, as on the iPhone simulator |
| `settings --hardware-keyboard off`, the field focused | `set`. A tree about a second later showed a floating bar at the bottom (`inputAssistantView`, 70.5 high at y 1087.5; in the screenshot a narrow bar with three empty cells and a microphone), no key visible; a tree some seconds later had the whole keyboard back (host at y 818, 340 high, 38 keys visible) in the still focused field |
| On and off again | The same: hidden with `on`, back with `off` |
| With the state off, Settings › General › Keyboard | No Hardware Keyboard row |

So the iPad simulator behaves as the iPhone simulator does: the software keyboard and its shortcuts bar leave while the state is on, with nothing left in their place, text still goes in by `type`, `set-value` and `fill`, and Settings gains its Hardware Keyboard page. On the way back the iPad showed its floating assistant bar for a moment before the full keyboard. Not tried: the floating keyboard (pinched small) and the split keyboard before the state was switched on, landscape, and a Stage Manager window.

## Trees larger than 512 nodes on a simulator, 2026-11-27

**2026-11-27**, `manzanero-research-phone` (iPhone 17, iOS 27.2, 24B8117), Xcode 27.2 (27B52), macOS 27.2.1, the build that returns a tree in part (`tree --max-nodes`, [how large a tree can be](../guides/direct-accessibility.md#how-large-a-tree-can-be)) and the probe rebuilt with its [many-elements screen](../internals/probe-app.md#many-elements-probe) (`-ProbeMany <n>`) and installed on that simulator. A screenshot showed the count, the press count and the deep button at the top and the first labels below.

**600 labels** (635 nodes; the deep button 9 levels down, the labels 8):

| Command | Observed |
| --- | --- |
| `tree` | 512 nodes, `maxNodes: 512`, `truncated: true`, `truncation` `nodesKept` 512, `totalNodes` 635, `depthLimited: false`; `childrenOmitted` on four nodes (21 on the section being read when the bound was reached, 50 on each later section, 1 on the wrapper above the deep button); neither the deep button nor the last label listed. 319 KB of JSON |
| `tree --max-nodes 2048` | 635 nodes, `truncated: false`, no `truncation`; the deep button and `probe.many.item.600` listed. 395 KB |
| MCP `get_ui_tree` without and with `max_nodes: 2048` | The same two results, `isError: false` |
| `screen tree` | `method: accessibility`, its `hierarchy` the same 512 nodes, `truncated: true`, `totalNodes` 635 |
| `press --id probe.many.deep` | `accepted`; `wait --id probe.many.presses --until value --value 1` met, and the screenshot read "Presses: 1". The button is node 634 of 635 in the tree's order |
| `wait --id probe.many.item.600 --until present` | Met, 4.1 s |
| `press --id probe.many.item.600` | Refused, nothing sent: not visible (it is below the screen), the guard every press has |

**Larger screens.** With 1,500 labels (1,553 nodes) `tree` returned 512 of 1,553, `tree --max-nodes 2048` all 1,553 (969 KB), and `press --id probe.many.deep` was `accepted`. With 2,000 labels the simulator's full-depth snapshot and its depth-10 retries came back empty for 12 s and `tree --max-nodes 2048` was refused; a `press` then got no answer from the simulator within its 5 s request timeout. With 2,200 labels (about 2,250 nodes) the snapshot arrived and was refused by the archive decoder, `press` included: "value limit exceeded: more than 100000 values". With 2,500 and 3,500 labels the simulator answered nothing within its time budget. On a screen of 600 labels just launched, one full-depth snapshot came back empty and the tree was read at depth 10 (`shallowSnapshot`); the next reads were whole.

So the bound behaves as built: a larger tree is listed in part from its top with the count of what was left out, `--max-nodes` reads it whole, and the selector commands find elements past the 512th node. What stops a read before the 2048 nodes is the simulator's own time budget and the decoder's 100,000 values. The refusal of a tree past 2048 nodes by the selector commands is unit-tested only: no screen reached it here without being refused first by one of those budgets. The probe was relaunched without options afterwards.

## The held forms of `settings --hardware-keyboard` on a simulator, 2026-11-27

**2026-11-27, about 15:10 local time**, `manzanero-research-phone` (iOS 27.2), macOS 27.2.1 (26B131), Xcode 27.2 (27B52), with the build that gives a device `settings --hardware-keyboard` in two held forms and maps them onto the simulator's own call ([guide](../guides/device-settings.md#a-hardware-keyboard-on-a-device)). The probe's SwiftUI form, its field pressed and the software keyboard up (`q` `visible: true`). The simulator was not restarted.

| Command | Observed |
| --- | --- |
| `batch` `settings --hardware-keyboard on`, `tree --max-nodes 2048`, `fill --id probe.swiftui.field Sim`, `settings --hardware-keyboard off`, `wait --label q --until visible --timeout 10` | Exit 0, `completed`; the tree had `q` `visible: false`; the `off` step `release: switched-off`; the wait met with `q` visible |
| `settings --hardware-keyboard on --hardware-keyboard-seconds 3` | `status: released`, `releasedBy: deadline`, `release: switched-off`. A tree read at once still had `q` `visible: false`; a `wait --label q --until visible` right after met in 0.17 s: the keyboard was still animating back |

A first try of the batch failed at its `wait` because the field had been pressed before the relaunched probe was up, so no keyboard had been showing; the keyboard was switched on and off as above all the same. The simulator was left with its hardware keyboard off (the last call made was off) and the probe relaunched without options.

## `views` stage 1: one capture that returns everything, 2026-11-27

**2026-11-27**, `manzanero-research-phone` (iPhone 17, iOS 27.2, 24B8117), Xcode 27.2 (27B52, `lldb-2103.0.34.407`), macOS 27.2.1 (26B131), the probe (a debug build) on its default UIKit screen. The question: can one attach return the whole view hierarchy, its Auto Layout constraints and a picture per layer, as data, and leave the app as it was?

**Apple's support library.** `libViewDebuggerSupport.dylib` is not in this Xcode's `usr/lib` (nor in the platforms' `Developer/usr/lib`); Xcode 27.2 carries `DebugHierarchyFoundation.framework` and `DebugHierarchyKit.framework` in `SharedFrameworks`, which are the Mac side. Nothing in the app was found to ask, so the capture is the tool's own expression, with nothing private in it.

**The expression.** Objective-C++ evaluated by `lldb` in the app on its main thread, after `@import UIKit`. It walks every window of every connected `UIWindowScene` depth-first with an explicit stack and builds one dictionary: per view its class, address (as an identifier for that capture), parent and subviews in order, frame, frame in window coordinates (`convertRect:toView:nil`), bounds, hidden, alpha, opaque, clips-to-bounds, user interaction, tag, accessibility identifier, label and `isAccessibilityElement`, the layer's class and z-position, the number of sublayers that belong to no view, `translatesAutoresizingMaskIntoConstraints`, `hasAmbiguousLayout`, and the constraints the view holds (class, first and second item as a view, a layout guide or another object, attributes and relation as numbers, multiplier, constant, priority, active, identifier). With pictures, each view that is not hidden, not transparent and at least one point wide and high is rendered alone: its layer's presentation copy (`presentationLayer`), with the presentation copies of its subviews' layers hidden for the render and put back after, through `renderInContext:` into a `UIGraphicsImageRenderer` (standard range, PNG). Only copies are touched: a view whose presentation copy is missing, or whose sublayers are not copies, is skipped. Bounds: 5,000 views, 20,000 constraints and 10 s for the walk; 300 pictures, 24 MiB of PNG, 2,048 pixels on the longer side (the scale is lowered to fit) and 20 s for the pictures; strings past 512 characters are cut; non-finite numbers become 0. What was skipped is counted by reason. The result is one buffer, a fixed 39-byte header with its length, the JSON and the PNGs after it, handed to the main thread's autorelease pool (`CFAutorelease`), so it is freed when the app runs again; the Mac reads it from the app's memory (`memory read --binary --outfile`, and later the Python `SBProcess.ReadMemory`) before the detach.

Names in the expression must not collide with symbols of the process: `d`, `r` and `s` did ("Multiple internal symbols found for 'd'"), so every name has a prefix. lldb compiles expressions as Objective-C++ under ARC with Objective-C exceptions disabled (`@try` is refused), and sends to `id` need a cast.

| Step | Observed |
| --- | --- |
| Capture without pictures, default screen | Exit 0; 10 views (window, transition view, drop shadow view, `ProbeApp.ProbeSurfaceView`, `UITextField` and its five subviews), no constraints (the probe sets its frames by hand), none ambiguous; the walk took 0.8 ms in the app; 4.3 s for the whole `lldb` run |
| The field against `tree` | The capture's window frame of `probe.text.field` was 16, 642, 370 x 40, the frame `tree` read for it |
| Capture with pictures, three times | Exit 0 each, 4.1 to 4.3 s; 8 pictures (2 views skipped as empty), 0.16 s of rendering, 247 KB in all. The surface view's picture showed the readouts and the reset box drawn by the view itself and no text field; the field's placeholder label alone showed "text probe" |
| Where the time goes (timestamps from `lldb`'s script interpreter) | Attach 2.8 to 2.9 s, `@import UIKit` 0.04 s, the expression (compile and run) 1.1 s, reading and detaching 0.01 s. The app is stopped from the attach until the detach, so about 4 s |
| The app afterwards | Running (`ps` state `S`); a screenshot showed the field drawn as before; a `tap` was recorded (`began 1`, `ended 1`) in the same probe session |
| The field focused with `abc` typed in it | The first form of the picture pass was interrupted by an Objective-C exception ("internal ObjC exception breakpoint(-6)"; the process was returned to its state before the expression). Narrowed down call by call: setting `hidden` on the presentation copy of a layer with an animation running (the text cursor's blink) raises it. The pass now skips such a view (`animatedSubviewLayer`) and the capture succeeded: 21 pictures, the keyboard's `UITextEffectsWindow` included as a second window |

So the capture holds on a simulator: one attach, one expression, about 4 s with the app stopped, the hierarchy and pictures as data, and the app running after. Not public API in the expression: none was needed; what UIKit keeps privately (the view debugger's own properties, the reason for an ambiguity) is left out.

Later: the command built on this expression is on the branch `research/views`, not on `main` ([roadmap](../roadmap.md#not-built)).

## `views` stage 2: SwiftUI screens through UIKit's views, 2026-11-27

**2026-11-27**, the same simulator, Xcode and probe, with the expression of stage 1 changed in one point found here: a view rendered alone now hides only the sublayers that belong to its subviews and keeps the others, because SwiftUI draws its text and shapes in plain sublayers of a hosting view and the first form gave a blank picture for the hosting view.

| Screen | Observed |
| --- | --- |
| SwiftUI form (`-ProbeSwiftUI YES`), 2 s after launch | No connected scene and no window yet: an empty result. Captured again later: |
| SwiftUI form | 21 views. A `_UIHostingView` of the probe's `FormView` holding two `UIKitPlatformViewHost` views: one with a `SwiftUI.UIKitTextField` (and the text field's usual subviews), one with a `UISlider` (its glass track and thumb as plain `UIView`s and a `_UILiquidLensView`). The texts "SwiftUI form probe", `Bound: ""`, `Changes: 0` and `Level: 25` have no view: they are in the hosting view's own 4 plain sublayers, and the hosting view's picture showed them, without the field and the slider. No view carried an accessibility identifier: `probe.swiftui.field` is not on the `UIKitTextField`; only the placeholder label carried a label (`Name`). No constraints |
| Sheet screen (`-ProbeSheet YES`) | 48 views in one window: the content's hosting view (no subviews), a second `UITransitionView` with the sheet's `UIDropShadowView`, a `PresentationHostingController` view, the `List` as a `SwiftUI.UpdateCoalescingCollectionView` with five `ListCollectionViewCell`s on screen, each with a `CellHostingView`, four separators, the scroll indicator, and two `_UIGrabber`s. The first cell's hosting view's picture showed "Tick 0" and "Advance". 12 constraints on the window and transition views (`NSAutoresizingMaskLayoutConstraint` with attributes outside the public enumeration, 32 and 33, and `NSLayoutConstraint`s of `UIDimmingView`), none ambiguous. No `probe.sheet.*` identifier on any view. 45 pictures, 0.16 s |

So a SwiftUI screen comes out as its hosting views, the UIKit views SwiftUI uses for some controls (text fields, sliders, lists) and its cells, with frames; a SwiftUI text, button or shape has no view of its own and appears only in its hosting view's picture. Accessibility identifiers set in SwiftUI are not on any view, so matching a SwiftUI element to a `tree` node goes by frame. Useful for what UIKit does on a SwiftUI screen (hosting, cells, keyboards, sheets), not as a SwiftUI element tree.

Later: the command built from these stages is on the branch `research/views`, not on `main` ([roadmap](../roadmap.md#not-built)).

## `views` stage 3: what the stop does to things in flight, 2026-11-27

**2026-11-27**, the same simulator, Xcode and probe. The app was held stopped by `lldb` (attached, then sleeping in its script interpreter for 10 to 25 s before the detach) while other commands ran; the capture's own runs were then interrupted at several moments.

| While the app was stopped | Observed |
| --- | --- |
| `tap 0.5 0.4` | `dispatched` in 0.9 s. Delivered after the detach: the probe recorded it (`began 1`, `ended 1`) with a duration of 0.080 s, the tap's own |
| `type abc` into the focused field | `dispatched`. After the detach the field held `abc` (3 edits) |
| `screenshot` | Written in about a second; it showed the screen as it was when the app stopped (the text not yet there) |
| `record` of 3 s | Exit 0 after 4 s, a movie of the stopped screen |
| `wait --id probe.text.field --timeout 8` | Exit 1 after 15 s, past its own timeout: "the simulator returned no snapshot data for this application, at full depth and at depth 10 for 12.0 seconds; a large hierarchy such as the Home Screen's can exceed …", a misleading reason |

| Interrupting the debugger | Observed |
| --- | --- |
| SIGINT to `lldb` during the attach, the import, the expression or the read (five moments, 0.5 to 4 s) | Each capture ran to its end ("Interrupted" printed, the remaining commands still run), the detach followed, `lldb` exited 0.5 to 4.2 s after the signal, and the app ran on |
| SIGINT to `lldb` during an expression that loops 15 s | The expression finished, the next command failed, `lldb` quit and detached; the app ran on |
| A failing command in `--batch` | `lldb` stops running the commands that follow and quits; quitting detaches an attached process, which ran on |
| SIGTERM to `lldb`, once while it held the app stopped in its script interpreter | `lldb` exited and the app was left stopped (`T`), with no debugger; a later attach and detach resumed it |
| SIGTERM twice and SIGKILL twice, during a capture | The app ran on each time |
| A capture whose picture pass raised an exception, followed by the walk alone in the same attach, five times | Each returned the walk; after one of the five detaches the app was left stopped (`T`) and a tap was not delivered until SIGCONT resumed it. Four plain captures right after left it running |

So: input sent during the stop is not lost on a simulator, it waits and arrives when the app runs again, with its timing; a screenshot or a recording shows the frozen screen; accessibility reads fail, and say the wrong reason. What the command must do follows from it. It takes the device's lease for the capture, as input and recording do, so that no other command of the tool sends input into a stopped app or waits on its tree meanwhile; quarantine does not apply, since nothing is pressed. On an interrupt or a deadline it sends `lldb` SIGINT and waits for the detach, never SIGTERM or SIGKILL first, and afterwards it checks that the app runs and resumes it if it was left stopped.

Later: the command was built that way and is on the branch `research/views`, not on `main` ([roadmap](../roadmap.md#not-built)).

## Lookups refuse a shallow snapshot (2026-11-27)

`manzanero-research-phone` (iPhone 17, iOS 27.2), Xcode 27.2 (27B52), with the Home Screen in front after `button home`. Until this change a lookup ran in a snapshot read only to depth 10, where an element deeper than the cut read as absent.

| Command | Result |
| --- | --- |
| `tree`, first read of the Home Screen | 150 nodes, `shallowSnapshot` with `maxDepth: 10`, 16 records cut, 7.8 s waited |
| `tree`, eight later reads | Seven at full depth, 200 nodes each, no `shallowSnapshot`; one between them shallow again, 150 nodes and 16 records cut |
| `wait --label Maps --timeout 20` | Refused after 14.5 s on its second poll, exit 1, `ambiguous-or-missing-target`, `inputSent: none`: "The simulator answered this application's accessibility tree only to depth 10 …, with 16 element(s) cut there … An element is never looked for in part of a tree …". Its first poll had a full-depth answer, in which two elements matched |
| `wait --label NoSuchIcon --until gone --timeout 20` | Met in 2.9 s at full depth, in the whole tree |
| `press --label Maps` | Refused at full depth: two matches, both hidden with empty frames, which the 150-node read may not have listed |
| `wait --label Calendar --timeout 20`, four times | Timed out each time, exit 124, six polls at full depth: two elements matched in the whole tree |
| `wait --label Search --timeout 30`, five times, a `tree` after each | Met in one poll each, 2.9 to 3.1 s, at full depth; each tree 200 nodes |

So a Home Screen's full-depth snapshot is at the edge of the simulator's three-second budget on this simulator: it answered in most reads and came back empty in three, two of them a `tree`'s and one the second poll of a wait whose first had been answered. That refusal was seen before the lookups asked at full depth a second time; the second read was added because of it, and in the nine waits run after (29 polls) no full-depth read came back empty, so the second read and the refusal that follows it are covered by unit tests only (`aLookupAsksAtFullDepthAgainBeforeRefusing`, `aLookupRefusesAShallowSnapshotWithRecordsCut`). The probe was put back in front with `launch` afterwards; the simulator was not restarted.

## A tree of more values than the decoder takes, read in part (2026-11-27)

`manzanero-research-phone` (iPhone 17, iOS 27.2), Xcode 27.2 (27B52), the probe launched with `-ProbeMany <n>` through `simctl launch --terminate-running-process`. Until this change a snapshot of more than 100,000 archive values was refused whole, `tree` included ("value limit exceeded"). The decoder now reads a snapshot's records breadth first and stops before the budget.

| Screen | Command | Result |
| --- | --- | --- |
| 2,200 labels | `tree`, `tree --max-nodes 2048`, four reads | The simulator returned no snapshot, at full depth and at depth 10 for 12 s: its own time budget, before any decoding. On 2026-11-27 earlier this size had arrived once |
| 2,100 labels | `tree --max-nodes 2048`, twice | The same |
| 1,900 labels | `tree --max-nodes 2048`, twice | 1,728 nodes each, `truncated: true`, `truncation` with `maxNodes` 2048, `nodesKept` 1728, `totalNodes` 1960 or 1961, `valueLimited: true`, and the note "The application's tree has more values than one read decodes (100000); the first 1728 nodes in the tree's order are listed of 1961 … No --max-nodes reads more of it …"; `childrenOmitted` on seven nodes; the deep button, the last node in the tree's order, not listed. 1.08 MB of JSON |
| 1,900 labels | `tree` | 512 nodes, `truncated: true`, `totalNodes` 1961, `valueLimited: false` (the bound ended the list, not the budget). 318 KB |
| 1,900 labels | `screen tree` | `method: accessibility`, the same 512 of 1,961 |
| 1,900 labels | `wait --id probe.many.item.1 --timeout 5` | Refused after 4.7 s on its first poll, `ambiguous-or-missing-target`, `inputSent: none`: "The application's accessibility tree has more values than one read decodes (100000), more than one read takes whole. An element is never looked for in part of a tree …" |
| 1,900 labels | `press --id probe.many.deep`, four times | Each time the simulator returned no snapshot for 12 s, so the press was refused as `transport-failed` with nothing sent; the refusal by the value budget was not reached by a press |

So on a simulator the window is narrow: at 1,900 labels the snapshot arrived in five reads of nine, and at 2,100 and more in none. What the decoder kept, 1,728 nodes, is where 98,000 values ended for this screen's plain labels. The refusal of a lookup was seen for `wait`; for `press`, `scroll` and `set-value` it is unit-tested only (`aTreeOfMoreValuesThanTheDecoderTakesIsRefusedBySelectorCommands`). The probe was relaunched without options afterwards; the simulator was not restarted.

## Command chords on a simulator, and what Command-V pastes (2026-11-28)

`manzanero-research-phone` (iPhone 17, iOS 27.2), Xcode 27.2 (27B52), the probe's default screen, its text field focused with `press --id probe.text.field`. The question open since 2026-11-21 was what a simulator does with a Command chord from its keyboard service, after a Command-V sent that way had inserted nothing.

| Step | Observed |
| --- | --- |
| `type abc`, then `key a --modifier command` and `key c --modifier command` | Each `dispatched`; `clipboard` then read "abc": the selection was copied |
| `key right`, then `key v --modifier command` | The field held "abcabc" (a screenshot and the field's value): the chord pasted |
| `printf 'XYZ ñ' \| devicectl device pasteboard copy -d <UUID>` | "Copied 1 item(s)"; `clipboard` and `simctl pbpaste` read "XYZ ñ"; `simctl pbinfo` listed the item's three text types as `Promised` |
| `key v --modifier command`, twice | `dispatched`; the field still "abcabc", no prompt in the tree |
| `printf PBC \| simctl pbcopy <UUID>` | Exit 0; `pbpaste`, `pbinfo` and `clipboard` still gave the promised "XYZ ñ" |
| `key v --modifier command` | The field still "abcabc" |

So the chord is not the fault: Command-A, Command-C and Command-V from the keyboard service do what they do from a keyboard, and text copied inside the simulator is pasted. What Command-V does not paste is text put on the pasteboard from the Mac: `devicectl` leaves it as promised data, which every reader on the Mac's side resolves and the app's paste does not, and `simctl pbcopy` does not replace it. The field was emptied afterwards with Command-A and `key backspace`.

## The simulated hardware keyboard with the floating and split keyboards, in landscape and in a window on an iPad simulator, 2026-11-28

`manzanero-research-ipad` (iPad mini (A20 Pro), iOS 27.2, 24B8117), Xcode 27.2 (27B52). The simulator was shut down; laia-LLM booted it for this run with `xcrun simctl boot <UUID>` and shut it down again at the end, after a last `settings --hardware-keyboard off`. The probe was already installed; it was launched with `-ProbeSwiftUI YES` and its SwiftUI field (`probe.swiftui.field`) was pressed, which put the software keyboard up. Each look is a screenshot and a `tree --max-nodes 2048`, read as in the [earlier iPad run](#a-simulated-hardware-keyboard-on-an-ipad-simulator-2026-11-27): the key elements (`UIAccessibilityElementKBKey`), their frame and `visible`, and the keyboard host (`UIInputSetHostView`). The interface is 756 x 1158 points in portrait. The first `wait` after the boot was refused at its process selection ("semantic refusal or notification in request response (error 18)", `stage=select-process`); the same wait a moment later was met.

Docked in portrait, as a reference: host 756 x 340 at y 818, 38 of 43 keys visible, as recorded on 2026-11-27.

**Floating keyboard.**

| Command | Observed |
| --- | --- |
| `long-press 0.931 0.952 1.2` on the keyboard key | Nothing changed after the lift: the key's menu shows only while the contact is down |
| `pinch 0.5 0.85 0.6 0.2 0.6` over the keyboard | The floating keyboard: host 320 x 322.5 at (217, 661.5), 31 of 37 keys visible (`q` 32 wide), a prediction bar on top and a row with the globe, a grabber and the microphone at the bottom |
| `settings --hardware-keyboard on` | `set`. No key visible; the keys are laid out again at the docked size below the screen (`q` 72.5 wide at y 1167.5); the host is 14 points high at y 1144, `visible: false`. The screenshot showed no keyboard, but a grey band along the screen's bottom edge where that host is, and the window's corner curve |
| `type hello`, `fill --id probe.swiftui.field 'Año flot'`, `type ' ok'` | `dispatched`; `filled` (route `set-value`, `valueMatches: true`); `wait --until value --value 'Año flot ok'` met in 0.17 s |
| `settings --hardware-keyboard off` | `set`. A tree at once: no key visible; `wait --label q --until visible` met in 0.99 s. The keyboard came back **floating**, at about the same place (host 320 x 314.5 at (217, 669.5), 31 keys visible), with predictions for the field's text. Its bottom row (globe, grabber, microphone) stayed blank in this screenshot and in one taken seconds later |
| `pinch 0.5 0.72 0.15 0.7 0.6` over the floating keyboard | Docked again |

**Split keyboard.** iPadOS 27.2 offers it on this iPad model.

| Command | Observed |
| --- | --- |
| `batch` `hold 0.931 0.952`, `wait --label Split --until present`, `screenshot`, `tree`, `release` | Completed; while the key was held its menu showed **Undock**, **Split** and **Floating** (in the tree and the screenshot) |
| `gesture`: one contact held 1.3 s on the keyboard key, moved in four steps onto Split, held 0.2 s and lifted | The split keyboard: two halves in one full-width panel, host 756 x 336 at y 811, 39 of 43 keys visible (`q` at x 1, `t` at x 205, `y` at x 441, `p` at x 645, each 51 wide) |
| `settings --hardware-keyboard on` | `set`. No key visible; the keys keep the split layout below the screen (y 1165); no `UIInputSetHostView` in the tree. The screenshot showed no keyboard, only a faint line at the bottom edge and the corner curve |
| `fill --id probe.swiftui.field --keys 'split one'`, `type ' two'` | `filled` (route `keys`: the press, Command-A, typing and the read-back); `wait --until value --value 'split one two'` met |
| `settings --hardware-keyboard off` | `set`; `wait --label q --until visible` met in 1.7 s. The keyboard came back **split**, with the same frames (host at y 811, 336 high, 39 keys visible) |
| The key's menu, then a slide onto Merge; the menu again, then Dock | The split keyboard's menu offered Merge, Dock and Merge, Floating. Merge gave a whole keyboard 12 points above the docked place, whose menu offered Dock, Split, Floating; Dock put it back at y 818, 340 high |

**Landscape.**

| Command | Observed |
| --- | --- |
| `rotate landscape-left`, the field still focused | The tree's display 1158 x 756, `rot270`; docked keyboard: host 1158 x 428 at y 328, 38 of 43 keys visible (`q` 103.5 x 86 at (4, 393)) |
| `settings --hardware-keyboard on` | `set`; `wait --label q --until gone` met in 0.05 s. No key visible; the keys below the screen at y 766, the host 14 high at y 742, not visible. The screenshot showed no keyboard |
| `set-value --id probe.swiftui.field 'Año land'`, `type ' ok'`, `fill … --keys 'landscape keys'` | `acknowledged`; the wait for `Año land ok` met; `filled` (route `keys`, `valueMatches: true`) |
| `settings --hardware-keyboard off` | `set`; `wait --label q --until visible` met in 1.6 s; the landscape keyboard back with the same frames, 38 keys visible |
| `rotate portrait` | Portrait again |

**A window (Windowed Apps).** Settings › Multitasking & Gestures already had **Windowed Apps** chosen, with apps opening full screen; nothing was changed to get a window.

| Command | Observed |
| --- | --- |
| `press --label 'Hide keyboard'`, then `drag 0.972 0.982 0.70 0.62 1.0` from the window's corner curve | The probe became a window of about 374 x 491 points near the centre, with the Home Screen's wallpaper and Dock around it. The probe declares `UIRequiresFullScreen`; the window was made all the same |
| `press --id probe.swiftui.field` | **Refused**, nothing sent: "Invalid accessibility response: semantic refusal or notification in request response (error 8). AX press state=not-sent, stage=target-hit". The tree gives the probe's window as 375 x 491 at (0, 0) and the field at (24, 70.5): the window's own coordinates, without the window's place on the screen (about (191, 276) in the screenshot), so the hit test asks about another point |
| `tap 0.5 0.314`, the field's place in the screenshot | The field focused; the docked keyboard across the whole screen, over the window's lower part: host at y 818, 340 high, 38 keys visible. The keyboard's frames are in screen coordinates |
| `settings --hardware-keyboard on` | `set`. No key element in the tree at all; the host 17 high at y 1141, not visible. The screenshot showed no keyboard, the Dock back at the bottom and the caret in the field |
| `type ' win'` | The wait for `landscape keys win` met |
| `set-value --id probe.swiftui.field …`, `fill --keys …`, `fill …` (set-value route) | Each refused at `stage=target-hit` with the same error 8, nothing sent, as `press` was with the hardware keyboard off: the window, not the keyboard |
| `settings --hardware-keyboard off` | `set`; `wait --label q --until visible` met in 1.5 s; the docked keyboard back, 38 keys visible; the field still `landscape keys win` |

**Stage Manager.** Chosen in Settings › Multitasking & Gestures (`press --id com.apple.settings.multitaskingAndGestures.stageManager`).

| Command | Observed |
| --- | --- |
| `launch` of the probe | The probe's window in the centre at the size it had, Settings in the recent-apps strip on the left; the field kept focus and the docked keyboard was up (38 keys visible) |
| `settings --hardware-keyboard on` | `set`; no key element in the tree, the host 17 high at y 1141, not visible; the screenshot showed no keyboard and the Dock |
| `type ' stage'`; `set-value --id probe.swiftui.field x` | The wait for `landscape keys win stage` met; `set-value` refused at `target-hit`, error 8, as in Windowed Apps |
| `settings --hardware-keyboard off` | `set`; the keyboard back docked in 1.35 s, 38 keys visible |

Put back afterwards: Windowed Apps chosen again (`press --id com.apple.settings.multitaskingAndGestures.windowedApps`); the page then also listed a Menu Bar section ("Automatically Show And Hide Menu Bar", on) that its first reading had not shown, and nothing was changed in it. The probe's window was dragged out to the full screen again, after which `press --id probe.swiftui.field` was `accepted`. The keyboard was docked, the interface in portrait, the hardware keyboard switched off once more and the probe relaunched without options before the shutdown. While the probe's window was over a full-screen Settings, one `wait --id probe.swiftui.field --until present` timed out; that was not looked into.

So the state does the same in every arrangement tried: whichever form the software keyboard has, floating, split, docked in landscape, or under a windowed app in either multitasking mode, it leaves the screen with `on`, the field keeps focus, `type`, `set-value` and `fill` enter text (where the window lets selectors work at all), and with `off` it comes back in the form it had: floating at its place, split as split. Hidden, the keys stay in the tree below the screen with `visible: false`, laid out at the docked size for a floating keyboard and in halves for a split one; in a window they leave the tree altogether. A floating keyboard leaves a 14-point band of its host drawn at the bottom edge while the tree says it is not visible. Apart from the keyboard, a windowed app's elements come with frames in the window's coordinates, so `press`, `set-value` and `fill` are refused there at the hit test; a `tap` at a place read from a screenshot works.

## Element lookups in a windowed app on an iPad simulator, 2026-11-28

`manzanero-research-ipad` (iPad mini (A20 Pro), iOS 27.2), Xcode 27.2, the simulator and settings of [the section before](#the-simulated-hardware-keyboard-with-the-floating-and-split-keyboards-in-landscape-and-in-a-window-on-an-ipad-simulator-2026-11-28): Windowed Apps chosen, apps opening full screen. laia-LLM booted it for this run and shut it down at the end. The probe was launched with `-ProbeSwiftUI YES` and made a window by dragging its corner (`drag 0.972 0.982 0.70 0.62 1.0`); a window was moved by dragging its top edge. Each look is a screenshot and a `tree --max-nodes 2048`; a window's place on the screen was read off the screenshot (pixels halved) only to check the tool's numbers, never as an input. The coordinate questions were settled first with a temporary opt-in test that opened the simulator session and sent single hit tests, snapshots and attribute reads (no input); it was removed before the commit.

**What is in which space.** The probe in a 375 x 486 window at (191, 279) of the 756 x 1158 portrait screen:

| Read | Observed |
| --- | --- |
| Snapshot frames of the probe's own windows (`UIWindow`, `UITextEffectsWindow`, the root's children) and of everything under them | The window's own coordinates: each window at (0, 0), 375 x 486; the field at (24, 70.5), 327 x 34 |
| The probe's `UIRemoteKeyboardWindow`, with the software keyboard up | (0, 0), 756 x 1158, with its keyboard host at (0, 818), 756 x 340: screen points, as recorded before |
| The probe's root (`UIApplication`) | 375 x 486 at (0, 0) in portrait; in landscape 486 x 375, the window's size in the display's native orientation, while its windows were 375 x 486 |
| The live frame attribute (21) of the element a hit test answered | (24, 70.5), 327 x 34: the window's coordinates, as the snapshot |
| A hit test (client type 0) at the field's centre on the screen, (378.5, 366.5) | Answered the field itself |
| The same at the field's centre in the window's coordinates, (187.5, 87.5) | Refused, error 8; with client type 2 it answered SpringBoard's `AppSwitcherContentView` |
| What the application or window elements say of the window's place | Nothing, in the attributes the tool reads (label, frame, identifier, visibility) |
| SpringBoard's tree, reached by a container hit at a screen corner (`com.apple.springboard`, 87 to 129 nodes, 0.6 to 1.3 s per snapshot) | An `SBReusableSnapshotItemContainer` labelled with the app's name, identifier `card:<bundle id>:sceneID:<bundle id>-default`, visible, frame (191, 279, 375, 486); several views around it carry the same rectangle, some half a point off |

With the window moved to (56, 529), the card read (56, 529, 375, 486), the probe's frames were unchanged, and a hit test at the field's centre on the screen, (243.5, 616.5), answered the field. While the probe's keyboard was up, container hits at the two bottom corners answered the probe (its keyboard window covers the screen) and the top corners SpringBoard.

In landscape left (`rot270`), with the window at about (392.5, 78.5) and portrait-shaped (374 x 485 in the screenshot), the card read (192, 392, 486, 375): native portrait points, the space hit tests take, which the hit mapping's inverse turns into interface (392, 78, 375, 486). Turning the simulator with the probe in a window brought the probe up full screen in landscape the first time; it was windowed again by its corner.

**Two windows.** Settings launched over the windowed probe and made a window in front at (191, 279); the probe's window, behind it, was drawn scaled: its card was 371.9 x 482 while its windows were 375 x 486. A hit test on the probe's visible part answered the probe's element, framed in its window's coordinates. The frontmost-application request named the probe while Settings was in front, also after a tap on Settings' window, so `tree` and every lookup went to the probe; this was not looked into further.

**The fix.** So the simulator's answer is self-consistent and the fault was the tool's: it hit-tested a window point as a screen point. The window's place is read once per command from SpringBoard's card for the application, and only where it was measured: on an iPad simulator, for an application whose root is smaller than the display (`SimulatorAccessibilitySession.placingWindow`). The window's elements are then reported in screen points (each of the application's windows of the card's size, with its subtree, is moved by the card's place in interface points; the root's frame becomes the window's rectangle; a screen-sized window such as the keyboard's is left alone), and their live frame attribute is moved the same way, so a hit test at a frame's centre, a `tap` at a frame's centre from a tree, `scroll`'s checks, `slider`'s drags and the point `press --tap-if-hidden` taps are all on the screen. `applicationWindows` in the result gives the window's frame and its source. Nothing is inferred: without exactly one card for the application whose size is that of one of its windows (a window behind another, drawn scaled, has none) frames stay the window's, `applicationWindows` says why, and a refused hit test says that the window's place was not read. Such an application is never taken as letterboxed either. An iPhone, an iPhone Duo (whose letterboxed windows keep their centred offset), an Apple TV, a watch and every physical device read as before. A physical iPad was not run.

**Windowed, with the fix.**

| Command | Observed |
| --- | --- |
| `tree`, the window in landscape at (392, 78) | `applicationWindows` placed, frame (392, 78, 375, 486); the field at (416, 148.5), where the screenshot has it |
| `press --id probe.swiftui.field` | `accepted`; the caret in the field and the keyboard up; the form moved up above the keyboard (field at (416, 119)), and the keys kept their screen frames (`q` at (4, 393)) |
| `set-value … 'Año win'`; `fill … 'fill win'`; `fill … --keys 'keys win'` | `acknowledged`; `filled` (route `set-value`, `valueMatches: true`); `filled` (route `keys`) |
| `slider --id probe.swiftui.slider 70` | `reached`, 72 |
| `scroll --id probe.swiftui.level` | `postcondition-verified` |
| `press --label 'Hide keyboard'` | `accepted`, the keyboard gone |
| `press --id probe.swiftui.bound --tap-if-hidden` | Refused, nothing sent: accessibility reports the label visible and its hit test at the centre answers it, so a plain press takes it |
| The same in portrait, the window at (62, 524): `press`, `set-value`, `fill --keys 'p keys'`, `slider … 30`, `scroll` | `accepted`, `acknowledged`, `filled`, `reached` at 28, `postcondition-verified`; the screenshot showed `p keys` and Level 28 |
| The window dragged to (182, 240): `tree` | Placed (182, 240); the field at (206, 310.5), where the screenshot has it |
| `tap 0.48876 0.28282`, the field's centre from that tree | The field focused, the keyboard up |
| `set-value … 'moved win'`, `press --label 'Hide keyboard'`, `press --id probe.swiftui.field` | `acknowledged` (the screenshot showed `moved win`), `accepted`, `accepted` |
| The window resized to 574 x 918 at (182, 240), then dragged to (0, 0) | `tree` placed it at each, read again because the root's size changed |
| The probe behind Settings' window (the two-window case above), `tree` and `press --id probe.swiftui.field` | `applicationWindows` placed `false`: "SpringBoard's card for <bundle id> is 371.914 x 482.0 points and no window of the application has that size; a window behind another is drawn scaled"; the press refused at `stage=target-hit`, nothing sent, with error 8 followed by "The application is in a window whose place on the screen was not read (…)" |

**Full screen, with the fix.** No `applicationWindows` and no SpringBoard read.

| Orientation | Observed |
| --- | --- |
| Portrait | Root 756 x 1158; the field at (24, 92.5); `press` `accepted`, `set-value` `acknowledged`, `fill --keys` `filled`, `slider … 60` `reached` at 61, `scroll` `postcondition-verified` |
| Landscape left | Root 1158 x 756; the field at (24, 92.5), 1110 wide; the same five commands with the same results, `slider … 40` `reached` at 41 |

Put back afterwards: Settings dragged back to full screen and quit; the probe dragged back to full screen in portrait, relaunched without options and checked by a screenshot; the hardware keyboard was not switched on in this run; Windowed Apps left chosen as found; the simulator shut down. Stage Manager was not run again with the fix.

## The Web Inspector's route on a simulator, 2026-11-28

`manzanero-research-phone` (iPhone 17, iOS 27.2, runtime 24B91016s), Xcode 27.2 (27B52), already booted and not restarted. First stage of the [web inspection research](../archive/web-inspection-research.md): no command was built. The vehicle was the opt-in test `WebInspectorSimulatorProbeTests` (Foundation and POSIX sockets, no other process than `xcrun simctl getenv`), sending only listings and one read-only `Runtime.evaluate`.

`xcrun simctl getenv <UUID> RWI_LISTEN_SOCKET` named a unix-domain socket of the shape `/private/var/tmp/com.apple.launchd.<random>/com.apple.webinspectord_sim.socket`, mode `srw-rw-rw-`, owned by the Mac's user; `webinspectord` was running in the simulator (`launchctl list`). A plain `connect` was accepted, with no handshake, no TLS and no entitlement. Each message both ways was a binary property list behind its length as four big-endian bytes, a dictionary with `__selector` and `__argument`. The daemon's log said, for each connection, `Simulator: Received Client Connection`, `Received Pending Client Connection: <_RWIRelayClientTCPConnection: …>` and `Finalized Client Connection`, and nothing else about the session.

| Sent | Answered |
| --- | --- |
| `_rpc_reportIdentifier:` with `WIRConnectionIdentifierKey` (a UUID chosen by the client, repeated in every later message) | `_rpc_reportCurrentState:` (`WIRAutomationAvailabilityAvailable`), `_rpc_reportConnectedApplicationList:`, `_rpc_reportConnectedDriverList:` (empty) |
| `_rpc_getConnectedApplications:` | `_rpc_reportConnectedApplicationList:` again: `WIRApplicationDictionaryKey`, keyed `PID:<pid>`, each with bundle identifier, name, `WIRIsApplicationActiveKey`, `…ProxyKey`, `…ReadyKey`, automation availability and a PNG icon of about 3.8 KB |
| `_rpc_forwardGetListing:` with `WIRApplicationIdentifierKey` | `_rpc_applicationSentListing:` with `WIRListingKey`, keyed by page number: `WIRPageIdentifierKey`, `WIRTypeKey`, `WIRTitleKey`, `WIRURLKey`, `WIRHostApplicationIdentifierKey`, `WIROverrideNameKey` |
| `_rpc_forwardSocketSetup:` with the application, the page, `WIRSenderKey` (a session UUID) and `WIRMessageDataTypeChunkSupportedKey` 0 | `_rpc_applicationSentData:` with `WIRDestinationKey` (the session), `WIRMessageDataTypeKey` `WIRMessageDataTypeFull` and `WIRMessageDataKey`, data holding `{"method":"Target.targetCreated","params":{"targetInfo":{"targetId":"page-7","type":"page"}}}` |
| `_rpc_forwardSocketData:` with `WIRSocketDataKey`, data holding `Target.sendMessageToTarget` with that `targetId` and the inner `Runtime.evaluate` (`returnByValue`) as a JSON string | `{"result":{},"id":1}`, then `Target.dispatchMessageFromTarget` whose `message` held the evaluation's result |
| `_rpc_forwardDidClose:` with the application, the page and the session | Nothing |

What was listed and answered:

| Situation | Listing | Evaluation of title, address and first button's text |
| --- | --- | --- |
| The probe without options in front | Only a system daemon (`com.apple.fitcored`), with no pages | Not run |
| The probe with `-ProbeWeb YES` (its `WKWebView` sets `isInspectable`) | The probe, one page: `WIRTypeWebPage`, title empty, URL `about:blank` (the page is loaded with `loadHTMLString` and no base URL); and its web content process, as `process-com.apple.WebKit.WebContent` with no pages (the daemon's log calls it an extension of the probe) | `" \| about:blank \| Top button"`, the probe's page |
| The same, the evaluation sent without the `Target` wrapper | As above | Error -32601, "'Runtime' domain was not found": a page's session needs `Target.sendMessageToTarget` |
| Safari launched on its one tab, not yet loaded | Safari, one page, `about:blank` | `" \| about:blank \| "` |
| Safari with a `data:` page typed into the address bar (`simctl openurl` and `open-url` refuse `data:`, error 115, as on 2026-11-21) | Safari, one page: title "Inspector check", URL the `data:` address | `"Inspector check \| data:text/html,… \| Check button"` |

Every run took 4.2 s, nearly all of it the test's fixed four-second wait for listings. Two sessions to Safari's page about six seconds apart were both answered: no gate between sessions was seen on the simulator. The listing named the `data:` page while the address bar showed only "data:". Nothing on the screen changed during a session (no highlight was requested).

Put back afterwards: Safari's tab on `about:blank` (it had been found on an unloaded `data:` tab from 2026-11-21), confirmed by a listing; the probe relaunched without options and in front, checked by a screenshot; the hardware keyboard not touched; no simulator booted, shut down or restarted.

## Windowed apps under Stage Manager and the frontmost answer with two windows, iPad simulator, 2026-11-28

`manzanero-research-ipad` (iPad mini (A20 Pro), iOS 27.2, runtime 24B8117), Xcode 27.2 (27B52). laia-LLM booted it for this run, chose Stage Manager in Settings › Multitasking & Gestures with the tool's own `press` after a tree, chose Windowed Apps again at the end and shut it down. The probe ran with `-ProbeSwiftUI YES`; Settings was the second app. Each step was looked at with a screenshot and a `tree --max-nodes 2048`; SpringBoard's cards were read with `tree --pid <SpringBoard>`. What the frontmost request, hit tests and application attributes answer was read with a temporary opt-in test that opened the simulator session and sent only reads (frontmost, application, hit tests with client types 2 and 0, attributes 3, 8, 19, 25, 27, 32 and, on a focused element, 21, 28, 32); it was removed before the commit.

**SpringBoard's cards under Stage Manager.** The same `card:<bundle id>:sceneID:<bundle id>-default` elements as in Windowed Apps, with one difference: the card of the window in front reads `visible: false`, with the window's own frame, and every card behind it reads `visible: true` and `value` "Active", scaled (371.9 x 482 for the probe's 375 x 486 window; 573.8 x 709 and 642.4 x 987.5 for Settings' windows), or once at the window's own size (the probe at (0, 0) behind Settings). A Settings card in the strip on the left read visible, 63.8 x 175.4. The placement built that morning took visible cards only, so under Stage Manager every lookup was refused before the change below:

| Probe alone on the stage, portrait, before the change | Observed |
| --- | --- |
| `tree` | `applicationWindows` placed `false`: "SpringBoard shows no card for com.lemambo.manzanero.probeapp" |
| `press`, `set-value`, `fill` by `--id probe.swiftui.field` | Refused, nothing sent: "Invalid accessibility response: semantic refusal or notification in request response (error 8). The application is in a window whose place on the screen was not read (SpringBoard shows no card for com.lemambo.manzanero.probeapp); its frames are in the window's own coordinates, so a hit test at an element's centre asks about another point. A tap at a point from a screenshot acts without the lookup. AX press state=not-sent, stage=target-hit" (`set-value` for the other two) |
| `slider --id probe.swiftui.slider 70` | `not-moved`: it dragged at the slider's frame in the window's coordinates, which was wallpaper on the screen (nothing changed); `slider` does not refuse an unplaced window |
| `scroll --id probe.swiftui.level` | `postcondition-failed`, with the same sentence in `postconditionFailure` |

**The change.** `SimulatorAccessibilitySession.window(from:)` takes a card whatever its visibility; exactly one card for the application whose size is that of one of its windows is still required, so a scaled card behind another window places nothing. Two unit tests: a hidden card with another application's scaled card beside it places the window and a press hits it on the screen; a hidden scaled card leaves it unplaced.

**Stage Manager, with the change.**

| Situation | Command | Observed |
| --- | --- | --- |
| Probe alone, the right half of the stage (Move & Resize), portrait | `tree` | Placed at (382, 0), 375 x 1035; the field at (406, 92.5), where the screenshot has it |
| The same | `tap 0.75331 0.09456`, the field's centre from that tree | The field focused (`wait --until focused` met), the keyboard up |
| The same | `press`, `set-value … AloneSM`, `fill … AloneFill`, `fill --keys … AloneKeys`, `slider … 60`, `scroll`, `press --label 'Hide keyboard'` | `accepted`, `acknowledged`, `filled` (set-value), `filled` (keys), `reached` at 61, `postcondition-verified`, `accepted`; the screenshot showed AloneKeys and Level 61 |
| Probe alone, landscape left | `tree` | Placed at (392, 78), 375 x 486; the field at (416, 148.5), where the screenshot has it |
| The same | `press`, `set-value`, `fill`, `fill --keys`, `slider … 35`, `scroll`; `tap 0.50043 0.21892` from the tree | `accepted`, `acknowledged`, `filled`, `filled`, `reached` at 34, `postcondition-verified`; the tap focused the field |
| Probe at (0, 0) and Settings at (136, 301) on one stage, Settings in front, the probe frontmost | `tree`; `press`, `set-value`, `fill`, `slider … 70`, `scroll` | Probe placed at (0, 0), its card full size; the commands `accepted`, `acknowledged`, `filled`, `reached`, `postcondition-verified` on its visible part |
| The same | `fill --keys … SMkeys` | `mismatch`: the press was `accepted` but Settings kept the window focus, so the typed keys did not reach the probe's field. Pressed by accessibility, the probe's field showed its text selected while Settings' window controls stayed coloured and no keyboard came up; a touch on the probe (here the slider's drag) brought its window to the front, after which `fill --keys` was `filled` |
| The probe brought in front of Settings | `press`, `set-value`, `fill`, `fill --keys`, `slider … 30`, `scroll` | `accepted`, `acknowledged`, `filled`, `filled`, `reached` at 28, `postcondition-verified` |
| Landscape, Settings dragged onto the probe's stage, in front at (0, 0) | `tree` | The frontmost request named Settings; placed at (0, 0), 577 x 713; `press --label General` `accepted` and General opened |
| Portrait, Settings in front at (136, 301), frontmost | `tree` | Placed at (136, 301), 577 x 713 |
| Any window, with `--pid` | `tree --pid <Settings>`, `wait --pid <Settings> --label …` | Frames in the window's own coordinates and no `applicationWindows`: with `--pid` the window's place is not read (the display is read only by the foreground selection, which `--pid` skips), and nothing in the result says so |

**Which application is "frontmost" with two windows.**

| Mode and step | Frontmost request | Centre hit and other reads |
| --- | --- | --- |
| Stage Manager: probe alone on a stage, Settings dragged from the strip onto it (Settings in front, its window past the right edge) | The probe | Container and element hits at the screen centre answered Settings, on the probe's visible part the probe |
| Then a tap on Settings' title text, a tap in Settings' search field (the keyboard up for it), `launch com.apple.Preferences` (already running), a tap on Settings' window controls | The probe after each | Settings' application attribute 19 (focused element) named its search field while it had the caret (its live visibility, 32, true); the probe's 19 was empty, and Settings' 19 was empty again once the probe was in front. Attributes 3, 8, 25, 27 and 32 of both applications told nothing about which window was in front |
| Settings alone on a stage (tapped in the strip) | Settings | — |
| The probe dragged from the strip onto Settings' stage (the probe in front) | The probe | Then a tap on Settings brought it in front: still the probe |
| Landscape: Settings dragged onto the probe's stage | Settings | — |
| Windowed Apps: Settings in front at (136, 301), the probe behind at (382, 0) | Settings | Both cards visible and full size |
| A tap on the probe (the probe in front) | Settings | Settings' card now scaled (573.8 x 709), so `tree` refused to place Settings ("SpringBoard's card for com.apple.Preferences is 573.763 x 709.0 points and no window of the application has that size; a window behind another is drawn scaled") |
| A tap on Settings' window controls, `launch` of the running probe, `launch --relaunch` of the probe (a new process, in front) | Settings after each | A `wait` for the probe's field then timed out, reading Settings |

**What follows.** Under Stage Manager the window in front, alone or with another window on the stage, is placed and every lookup works on it in portrait and landscape, once its card is taken whatever its visibility; a window behind is placed only when its card is drawn at the window's size. The frontmost request does not follow the window in front: it kept its answer through taps in either window (a text field's focus included), window-control presses and launches, and changed only when a stage was built or rebuilt (a stage of one app; an app dragged onto a stage, which it named twice out of three times). No read the session already makes says reliably which window is in front: the centre hit names whatever covers the centre, card visibility and scale differ between the two modes and are not always set, the order of the cards in SpringBoard's tree put the front window's card first in the four Stage Manager reads but did not change in Windowed Apps when the probe came in front, and the focused-element attribute names an element only while a field holds the caret. The status bar's app name did follow the window in front, but it is not in the trees read here. `tree --pid` and `wait --pid` of a windowed app report its frames in the window's coordinates without saying so; `slider` on an unplaced window drags where the frames say instead of refusing; an accessibility press on a window behind does not bring it in front, so keys typed after it go elsewhere. Not fixed here.

Put back afterwards: Windowed Apps chosen again in Settings (screenshot); Settings made full screen and quit; the probe made full screen in portrait and relaunched without options (screenshot; its tree had no `applicationWindows`); the hardware keyboard not touched; the simulator shut down. No other simulator and no physical device received anything.

## The iPhone Duo simulator's Home Screen tree, tried again, 2026-11-28

`manzanero-research-duo` (iPhone Duo, iOS 27.2, the same runtime as before), Xcode 27.2 (27B52), booted for this and shut down afterwards; folded, hinge angle 0. No newer runtime was installed: the human owner asked for the read to be tried again as it is.

| When | Command | Result |
| --- | --- | --- |
| The first two minutes after the boot | `tree`, Home Screen and then Settings in front | Refused for both: error 8 and then error 17 at `stage=select-process`, or no snapshot. A simulator's accessibility is not up yet in that time, as recorded before |
| After that, Settings in front | `tree`, four times | 122 nodes each |
| The Home Screen in front (`button home`, a screenshot showed it) | `tree --max-nodes 2048`, five times | Refused each time at once: "semantic refusal or notification in request response (error 17)", `AX tree stage=select-process` |
| The same | `tree --pid <SpringBoard>`, three times | No snapshot in 12 to 15 s each, at full depth and at depth 10, `stage=snapshot` |
| The same | `wait --label Settings --timeout 15` | Refused: error 17 at `stage=select-process` |

So nothing changed on this runtime: an app's tree reads, and the Home Screen's does not, by either way of naming it. It stays a fault of this simulator to be tried on the next runtime.

## The two refusals a lookup owed on a simulator: the value budget and the second full-depth read, 2026-11-28

`manzanero-research-phone` (iPhone 17, iOS 27.2), Xcode 27.2 (27B52). Two runs the earlier records left to unit tests: [the value budget](#a-tree-of-more-values-than-the-decoder-takes-read-in-part-2026-11-27) had been seen to refuse a `wait` only, and [the shallow snapshot](#lookups-refuse-a-shallow-snapshot-2026-11-27) had refused before lookups asked at full depth a second time.

**The value budget**, the probe launched with `-ProbeMany 1900`, five rounds of `press --id probe.many.deep`, `scroll --id probe.many.deep` and `set-value --id probe.many.item.1 x`:

| Round | Each of the three |
| --- | --- |
| 1 | No snapshot from the simulator in 13 to 16 s: `transport-failed`, `inputSent: none`, `stage=first-snapshot` |
| 2 | Refused by the budget in 13 to 14 s: `ambiguous-or-missing-target`, `inputSent: none`, "… more values than one read decodes …", `stage=first-snapshot` |
| 3 to 5 | The same refusal in 3 to 5 s |

**The second full-depth read**, on the Home Screen: a `swipe` between its last page and the App Library, and at once `wait --label NoSuchLabel --until gone --timeout 30`, eight times. A `tree` read right after such a swipe had come back shallow (136 nodes, 4 records cut) and the next two whole (217 nodes), so the first read after the screen changes is the one whose full-depth snapshot comes back empty.

| Lookups | Result |
| --- | --- |
| Four | Refused in 6 to 15 s on the first poll, `ambiguous-or-missing-target`, `inputSent: none`: "The simulator answered this application's accessibility tree only to depth 10 (its full-depth snapshot came back empty, twice), with 36 element(s) cut there …" (4 elements on the App Library's side) |
| Two | Met in 9 and 14 s on the first poll, in the whole tree: the time of an empty full-depth read, the wait for the shallow answer and a second full-depth read that answered, which is inferred from the time and not read |
| Two | No snapshot at all in 12 and 16 s (`transport-failed`), at full depth and at depth 10 |

So both refusals happen as built, with nothing sent, and the second full-depth read does spare a refusal when the simulator has caught up. The probe was relaunched without options and left in front; the simulator was not restarted.

## `tree` and `wait` with `--pid`, and `slider` on a window whose place was not read, iPad simulator, 2026-11-28

`manzanero-research-ipad` (iPad mini (A20 Pro), iOS 27.2, runtime 24B8117), Xcode 27.2 (27B52), Windowed Apps chosen as found. laia-LLM booted it for this run and shut it down at the end; `manzanero-research-phone`, booted, received nothing. The two faults [the Stage Manager record](#windowed-apps-under-stage-manager-and-the-frontmost-answer-with-two-windows-ipad-simulator-2026-11-28) left open were fixed and run. Each step was looked at with a screenshot and a `tree --max-nodes 2048`.

**The changes.**

- `tree --pid` and `wait --pid`: the display was read only by the foreground selection, which `--pid` skips, so the session's hit mapping was never set and `placingWindow` returned every snapshot unchanged. The simulator session now holds a display read of its own (`SimulatorAccessibilitySession.readsDisplay`, set by `DirectSimulatorAccessibility.execute`), which the first snapshot that needs a window placed calls when the command has read no display; the placement after it is the one without `--pid`. The physical route, the tree's `display` field (still absent with `--pid`) and what `--pid` accepts are unchanged; `press`, `scroll` and `set-value` read the display in any case and were already placed with `--pid`.
- `slider` on an unplaced window: the refusal is in `SliderCommand.read`, the tree read the slider makes before its first drag and after each one. A tree whose application has `applicationWindows` with `placed: false` is refused there, before any drag, with the opening the hit-test refusal uses (`ApplicationWindow.unplacedText`). It was put there because that read is the slider's own: the composite adds no request and no guard to the `tree` and `gesture` steps it runs through `CommandService.perform`, and it still only drags.
- `press --tap-if-hidden` was the other command that acts at a frame without a hit test it relies on: its locate step read the hit at the centre, did not rely on it, and would have tapped the frame's centre, a window point, elsewhere on the screen. `DirectAccessibilityAction.locateForTap` now refuses an unplaced window after the live checks and before that hit, with the same opening. Watch typing taps keys read from trees but runs on a watch only; `scrub` on an Apple TV only.
- Unit tests: `tree --pid` and `wait --pid` place a window in portrait and landscape; `press --pid` places and an unplaced window is reported and refused with `--pid`; a full-screen iPad application with `--pid` makes the same three requests as before; `press --tap-if-hidden` refuses an unplaced window with no element hit sent; `slider`'s read refuses an unplaced window of the tree's application (and not another application's) and no gesture is sent.

**Placed window, with `--pid`.** The probe (`-ProbeSwiftUI YES`) opened in a window at (382, 0), 375 x 1035.

| Command | Observed |
| --- | --- |
| `tree --pid <probe>` | `selection: explicit-pid`; `applicationWindows` placed, (382, 0, 375, 1035); the field at (406, 92.5), 327 x 34, where the screenshot has it |
| `wait --pid <probe> --id probe.swiftui.field` | `condition-met`, `applicationWindows` placed, the field's frame (406, 92.5) |
| `press --pid`, `set-value --pid … 'pid win'`, `scroll --pid` on the probe's field and level | `accepted`, `acknowledged` (the screenshot and the tree showed `Bound: "pid win"`), `postcondition-verified` |
| `slider --id probe.swiftui.slider 70` (no `--pid`) | `reached`, 72; the screenshot showed Level 72 |
| The probe behind a Settings window that did not cover it, and in front of it at 375 x 664.5, `tree --pid <probe>` | Placed each time: its card was drawn at the window's size |

**Unplaced window.** The probe made full screen (its window controls' green button), a window by its corner (`drag 0.972 0.982 0.70 0.62 1.0`, placed at (191, 279), 375 x 486), then Settings launched over it: the probe stayed the frontmost application and its card was 371.9 x 482, so its place was not read.

| Command | Observed |
| --- | --- |
| `tree`, `tree --pid <probe>` | `applicationWindows` `placed: false`: "SpringBoard's card for com.lemambo.manzanero.probeapp is 371.914 x 482.0 points and no window of the application has that size; a window behind another is drawn scaled"; the field at (24, 70.5), the window's coordinates |
| `wait --pid <probe> --id probe.swiftui.field` | `condition-met`, with the same `placed: false` |
| `slider --id probe.swiftui.slider 70` | Refused, `ambiguous-or-missing-target`, `inputSent: none`: "slider: The application is in a window whose place on the screen was not read (…); its frames are in the window's own coordinates, so a drag computed from them would land on another point of the screen. Nothing was sent." |
| `press --id probe.swiftui.level --tap-if-hidden` | Refused, `inputSent: none`, `stage=live-attributes`: "… so the centre of the element's frame is another point of the screen and a tap there would land elsewhere. Nothing was sent." |
| `press --pid`, `set-value --pid … unplaced` | Refused at the hit test, `inputSent: none`, error 8 followed by "The application is in a window whose place on the screen was not read (…)" |
| A look afterwards | The tree and the screenshot still showed `Bound: "full pid"` and Level 40: nothing had changed |

**Full screen, with the change.** The probe full screen in portrait: `tree` and `tree --pid` without `applicationWindows`, the field at (24, 92.5), 708 x 34 in both; `wait --pid` `condition-met`; `press --pid`, `set-value --pid … 'full pid'`, `scroll --pid` `accepted`, `acknowledged`, `postcondition-verified`; `slider … 40` `reached` at 40; `press` without `--pid` `accepted` (the screenshot showed `full pid` and Level 40).

**Found on the way, not changed.** `slider --pid` is refused on every route before anything is sent: "The accessibility tree has no node list or display bounds." A tree with `--pid` has no `display` field (a `--pid` tree reads no display on the physical route either), and `slider` takes the interface size from it.

Put back afterwards: Settings made full screen by its green button and quit; the probe made full screen in portrait, relaunched without options and checked by a screenshot and a tree without `applicationWindows`; the hardware keyboard not touched; Windowed Apps left chosen; the simulator shut down. At the start of this run the probe had opened in a window at (382, 0), not full screen.

## `tree --pid` reports the display, and `slider --pid` on an iPhone simulator, 2026-11-28

`manzanero-research-phone` (iOS 27.2), already booted and left booted; Xcode 27.2, macOS 27.2.1. No other simulator received anything. On the human owner's go-ahead of that day, the fault [recorded above](#tree-and-wait-with---pid-and-slider-on-a-window-whose-place-was-not-read-ipad-simulator-2026-11-28) was fixed: a tree read with `--pid` now reads the display once, before the accessibility requests, and reports it as `display`; it still makes no foreground selection (no frontmost request) and no recheck. On a simulator the display is CoreSimulator's screen, which `--pid` trees on an iPad already read for window placement; the tree now reads it first, so that placement no longer needs the session's own read. Where the read fails the tree is returned without `display` and with `displayUnavailable`.

The probe was launched with `-ProbeSwiftUI YES`; its pid was read from a `wait --id probe.swiftui.slider` result.

| Step | Observed |
| --- | --- |
| Screenshot before | The SwiftUI form probe, Level 25, the thumb at a quarter |
| `tree --pid <probe>` | `selection: explicit-pid`; `display` with bounds 402 x 874, `displayId` 0, `rot0`, point scale 3, the same as a tree without `--pid`; no `displayUnavailable`; the slider's value `25%` |
| `slider --id probe.swiftui.slider 70 --pid <probe>` | Exit 0, `reached`: two drags, 25 to 75 and 75 to 69, `observedPercent` 69 within the default tolerance of 2 |
| `tree --pid <probe>` after, and a screenshot | The slider's value `69%`; the screenshot showed Level 69 and the thumb moved right |

An iPad simulator's windowed app was not run again (no iPad simulator was booted, and the task booted none); the unit tests hold that a `--pid` tree there still places a window or reports it unplaced, and that `slider` refuses an unplaced window from the tree it reads. Afterwards the probe was relaunched without options.

## `web pages` and `web read` on an iPhone simulator, 2026-11-28

`manzanero-research-phone` (iPhone 17, iOS 27.2), Xcode 27.2 (27B52), macOS 27.2.1; already booted, not restarted, and no other simulator or device received anything. The commands of the second stage of [web view inspection](../guides/web-pages.md), built on the [research](#the-web-inspectors-route-on-a-simulator-2026-11-28)'s route, run from the repository's binary. Pages: the probe's own (`launch … --relaunch -- -ProbeWeb YES`) and Safari, on its tab at `about:blank` and on a `data:` page typed into its address bar with `press --label Address`, `type` and `key return` (`data:text/html,<title>Inspector check</title><h1>Web read check</h1><p>Hello from a data page.</p><button>Check button</button>`).

| Command | Observed |
| --- | --- |
| `web pages --dry-run`, `web read … --dry-run` | Plans with the `simctl getenv` invocation, the messages and, for `web read`, the five expressions; nothing contacted |
| `web pages --device <UDID>` | Exit 64: "the route to a physical device's Web Inspector is not built. Nothing was contacted." |
| `web pages`, the probe in front with its web view | Three applications: `com.apple.fitcored` (no pages), Safari (page 1, `about:blank`) and the probe (page 1, `web-page`, empty title, `about:blank`); every application's listing answered, none marked `listingAnswered: false` |
| `web read com.lemambo.manzanero.probeapp` | Title empty, URL `about:blank`, `readyState` `complete`, text `"Web probe\nTop button Web field \nBottom button"` (45 units, not cut) |
| `tree --pid <the probe's page>` (the `processIdentifier` of its `AXRemoteElement`) | Labels "Web probe", "Top button", "Web field" (value "Type here", the placeholder) and "Bottom button": the same words as the text; no title or address |
| `web pages` after the `data:` page | Safari's page 1: title "Inspector check", URL the whole `data:` address with its spaces as `%20` |
| `web read com.apple.mobilesafari` | Title "Inspector check", that URL, `complete`, text `"Web read check\n\nHello from a data page.\n\nCheck button"` (53 units) |
| `tree --pid <WebViewProcessID>`, `tree` of Safari, a screenshot | The page's tree had the heading, the paragraph and the button; Safari's address field read `data:` and the screenshot showed "data:" in the address bar, the heading, the paragraph and the button |
| `web read com.apple.mobilesafari 9` | Refused, exit 1, `ambiguous-or-missing-target`: "Page 9 is not listed for Safari (…); its pages: 1 (web-page, "Inspector check", data:…). Nothing was read." |
| `web read com.apple.fitcored` | Refused: "… lists no pages; nothing was read." |
| `web read com.example.none --error-format json` | Refused, `inputSent: none`, `retry: safe`, the listed applications named, Safari's web content process among them as `process-com.apple.WebKit.WebContent` with no pages |
| A second Safari tab (the tab overview's New Tab button), then `web read com.apple.mobilesafari` | Refused: "Safari (…) has 2 pages; name one: 1 (…), 2 (web-page, "", about:blank). Nothing was read." |
| `web read com.apple.mobilesafari 2` | First run refused: "The page's answer to the textLength read is not a number." The empty page's length, 0, decodes as an `NSNumber` that Swift's `is Bool` also matches; the check now asks Core Foundation for a boolean, with a unit test. Then: empty title, `about:blank`, `complete`, empty text, `textLength` 0 |
| The two MCP tools in process (`WebInspectorSimulatorProbeTests` with `MANZANERO_WEBINSPECTOR_SIMULATOR` and the probe's bundle) | `list_web_pages` and `read_web_page` returned the same listing and the same read as the CLI |
| `web read` of the probe started in the background with `terminate` of the probe beside it; then twelve reads in a row with a `terminate` beside them | Every read refused with the probe not listed: `terminate` took the application out of the listing before a session was set up. The application going away inside a session was not caught on the simulator and is held by unit tests only |

Put back afterwards: the data tab closed (its close button answered a hit test with the tab's own view, so it was closed with `press --tap-if-hidden`), leaving Safari on one tab at `about:blank`, confirmed by `web pages`; the probe relaunched without options and in front, confirmed by a screenshot; the hardware keyboard not touched.

## Five rough edges from the skill's tests (2026-11-28)

**2026-11-28**, `manzanero-research-phone` (iPhone 17, iOS 27.2), Xcode 27.2 (27B52), macOS 27.2.1, the probe (`com.lemambo.manzanero.probeapp`). Four agents that tried the skill in `skills/manzanero/` on a simulator that day all met the same five rough edges, and the human owner asked for them to be fixed. The simulator was booted for this run (it had been shut down) and shut down at the end; no other simulator and no device was used, except a second simulator created for check 1 and deleted again.

**1. A simulator by name** ([guide](../guides/simulator-input.md#a-simulator-by-name)):

| Command | Observed |
| --- | --- |
| `tree --simulator manzanero-research-phone --dry-run` | The plan's `device` was the name, with `simulatorName` and `simulatorResolution`; nothing looked up |
| `tree --simulator manzanero-research-phone`, just after the boot | Resolved and reached the simulator: the Home Screen's snapshot came back empty at full depth and at depth 10 for 12 s (the known limit of a fresh boot) |
| `launch com.lemambo.manzanero.probeapp --simulator manzanero-research-phone`, then `tree --simulator manzanero-research-phone --max-nodes 3` | The probe's tree; `device` and `resolvedSimulatorUUID` the UUID, `simulatorName` the name |
| `tree --simulator nonesuch-xyz` | Exit 1: "No available simulator is named "nonesuch-xyz" (names are compared exactly, case and spaces included). See devices --simulators, or give the simulator's UUID; nothing was sent." |
| No two simulators on this Mac shared a name, so `create-simulator manzanero-research-phone --type "iPhone 18 Pro"` made a second one; then `tree --simulator manzanero-research-phone` | Exit 1, `ambiguous-or-missing-target`, `retry: no`: "2 available simulators are named "manzanero-research-phone": manzanero-research-phone (iOS 27.2, Shutdown, `<UUID>`); manzanero-research-phone (iOS 27.2, Booted, `<UUID>`). Give the UUID of the one meant; nothing was sent." The second simulator was deleted with `xcrun simctl delete <UUID>` straight after |

**2. `devices --simulators` narrowed:**

| Command | Observed |
| --- | --- |
| `devices --simulators --booted` | Two simulators: the research phone and another project's booted simulator, nothing else |
| `devices --simulators --name manzanero-research-phone` | That one simulator |
| `devices --simulators --name nope` | `{"devices": {}}`, exit 0 |
| `devices --simulators`, compared with `xcrun simctl list devices available --json` | Identical, byte for byte (362 lines) |
| `devices --booted` | Exit 64: "--booted and --name filter simulators: add --simulators. Physical devices are not filtered." |

**3. `traitNames`** ([guide](../guides/direct-accessibility.md#tree-output-and-consistency)). The values of the public `UIAccessibilityTraits` constants were printed on this simulator by a small program compiled for it (the SDK header declares them without values): button 1, link 2, image 4, selected 8, playsSound 16, keyboardKey 32, staticText 64, summaryElement 128, notEnabled 256, updatesFrequently 512, searchField 1024, startsMediaSession 2048, adjustable 4096, allowsDirectInteraction 8192, causesPageTurn 16384, tabBar 32768, header 65536, supportsZoom 2^46, toggleButton 2^53. A `tree` of the probe: its buttons (`probe.touch.reset`, `probe.log.emit`, `probe.permission.request`, `probe.biometrics.request`; `traits` 8589934593) carried `traitNames` `["button"]`; its readouts (`probe.touch.summary`, `probe.text.value` and the others; 8589935168) `["staticText", "updatesFrequently"]` and `probe.url` (8589934656) `["staticText"]`, none of them `button`; the text field (146029150208) and the containers (8589934592) an empty list, their bits (33, and 18 and 37 for the field) having no public name.

**4. `launch --wait-front`** ([guide](../guides/direct-accessibility.md#waiting-for-a-launched-app-launch---wait-front)):

| Run | Observed |
| --- | --- |
| Six `batch` runs of `[["launch","com.lemambo.manzanero.probeapp","--relaunch"],["tree","--max-nodes","3"]]`, without the option | The tree step failed all six times: "Foreground application AX process changed during observation; no tree returned.. AX tree stage=selection-recheck". It read another process first, and its recheck caught the change |
| Five pairs of separate commands, `launch … --relaunch` then `tree` | The probe all five times: the second process starts late enough |
| `launch … --relaunch` alone, without the option | `com.lemambo.manzanero.probeapp: <pid>` and the line `note: The app may not be in front yet: …` |
| Ten `batch` runs of `[["launch","com.lemambo.manzanero.probeapp","--relaunch","--wait-front"],["tree","--max-nodes","3"]]` | Status `in-front` all ten times, after 2 looks and 0.67 to 0.72 s; `processesObserved` was SpringBoard's PID then the probe's every time, and the tree that followed was the probe's (`application.pid` the launched PID, label "Probe") |

**5. `slider` and its tolerance** ([guide](../guides/direct-accessibility.md#setting-a-slider-slider)). The agent's report: 70 with the default tolerance of 2 gave `reached` and `observedPercent` 72 while the probe's readout said 72.5. `SliderCommand` reads the slider element's accessibility value (text such as `72%`) with its decimals when there are any (`72,5 %` is 72.5) and compares that number with the tolerance; it rounds nothing. The question was therefore whether the element gives the decimals. The probe launched with `--relaunch --wait-front -- -ProbeSwiftUI YES`, then `slider --id probe.swiftui.slider <target>` and a `tree` after each, reading `probe.swiftui.slider`'s value and `probe.swiftui.level`'s (the app's value, with one decimal):

| Target | Status, `observedPercent` | Slider element's value | App's value |
| --- | --- | --- | --- |
| 70 (from 25) | reached, 72, one drag | `72%` | 72.4 |
| 70 again | already-there, 72, no drag | `72%` | 72.4 |
| 33 | reached, 31 | `31%` | 31.5 |
| 70 | reached, 72 | `72%` | 72.2 |
| 50 | reached, 52 | `52%` | 52.1 |
| 45 | reached, 46 | `46%` | 45.8 |
| 60 | reached, 59 | `59%` | 58.6 |
| 85 | reached, 86 | `86%` | 85.7 |
| 20 | reached, 20 | `20%` | 20.3 |
| 64 | reached, 65 | `65%` | 64.9 |

The SwiftUI slider's accessibility value is a whole percentage, rounded to the nearest (45.8 is `46%`, 58.6 `59%`; 31.5 read `31%`, which the one-decimal readout leaves undecided). The tool is right by what it can read, so this was not a fault and no logic changed: `slider`'s help, `set_slider`'s `tolerance` and the guide now say that the percentage is the element's own value, which an app may round, so the app's value can sit up to half a point beyond the tolerance, and a unit test pins the comparison with and without decimals.

Left on the simulator: the probe relaunched without options and in front; the simulator then shut down.

## Switches and secret fields on the controls probe, 2026-11-30

**2026-11-30**, `manzanero-research-phone` (iPhone 17, iOS 27.2), Xcode 27.2 (27B52), macOS 27.2.1, manzanero 0.2.0 built from `main`, the probe (`com.lemambo.manzanero.probeapp`) installed by `build-run` and relaunched with `-ProbeControls YES` ([controls probe](../internals/probe-app.md#controls-probe)). The simulator had been shut down and was booted for this run; no other simulator and no device was used. Every state below was read from a fresh `tree` after the command, from the probe's readouts. The text was made up for the run: a 10-character string in a file with a trailing newline, a 4-character one piped by `printf`, and a 6-character one in a file.

**Switches** ([guide](../guides/direct-accessibility.md#pressing-a-switch)):

| Command | Observed |
| --- | --- |
| `press --id probe.controls.toggle` (SwiftUI `Toggle` in a `Form` row; traits `button`, `toggleButton`, value `0`) | `status: accepted`; the readout went from `Toggle: off` to `Toggle: on`, and the element's value to `1`. A second press turned it off again |
| `press --id probe.controls.switch` (the `UISwitch`, the accessory view of a table row) | Refused before anything was sent (exit 1, `stage=live-attributes`): the switch reads not visible, and the hit test at its centre answers the row (`probe.controls.switchRow`, label "Probe switch"). The readout stayed `Switch: off` |
| `press --id probe.controls.switchRow` (the row; traits `button`, `toggleButton`, value `0`) | `status: accepted`; `Switch: on`. A second press: `Switch: off` |
| `press --id probe.controls.switch --tap-if-hidden` | `route: tap-at-frame-centre`, `status: tapped`; `Switch: on` |

UIKit folds a table row's `UISwitch` into the row's own element, which carries the switch's traits and value: a press by the row's identifier flips it, and the switch's own identifier is refused as covered.

**Secret fields from a file or standard input** ([guide](../guides/physical-typing.md#passwords-and-other-secret-text)):

| Command | Receipt | Readout afterwards |
| --- | --- | --- |
| `fill --id probe.controls.secure --text-file <file>` (UIKit, `isSecureTextEntry`) | `status: filled`, `route: set-value`, `requestedCharacters: 10`, `readBack: {readBack: masked, maskedLengthMatches: true, valueMatches: null}`; the set-value step `readBackUTF8Bytes: 30` (ten bullets) | `UIKit secure: 10 characters`. The software keyboard came up |
| `fill --id probe.controls.swiftuiSecure --text-file <file>`, keyboard up | Exit 1, nothing sent: the field reads not visible and its centre's hit test answers a keyboard key. The probe's form sits under the keyboard on this phone, so `settings --hardware-keyboard on` was set for the rest of the run and `off` at its end | Unchanged |
| The same, keyboard hidden | `status: filled`, the same masked read-back, `maskedLengthMatches: true` | `SwiftUI secure: 10 characters` |
| `fill --id probe.controls.plain --text-file <file>` | `status: filled`, `readBack: {valueMatches: true}`, no `readBackValue` | `Plain: 10 characters` |
| `press --id probe.controls.plain`, then `printf '<10 characters>\n' \| type --text-file -` | `status: dispatched`, `characterCount: 10` | `Plain: 20 characters`: appended, and the trailing newline was not typed as Return |
| `press` on each secure field, then the same `type` | `dispatched` | Both still 10, which could not tell a lost typing from a replaced text, so: |
| With the SwiftUI field still focused, `printf '<4 characters>' \| type --text-file -` | `dispatched` | `SwiftUI secure: 14 characters` |
| `press --id probe.controls.secure`, the same 4; then 4 more | `dispatched` | `UIKit secure: 4`, then `8 characters` |
| `press --id probe.controls.swiftuiSecure`, the same 4 | `dispatched` | `SwiftUI secure: 4 characters` |
| `set-value --id probe.controls.secure --text-file <6-character file>`, and the same for `probe.controls.swiftuiSecure` | Each `status: acknowledged`, `requestedUTF8Bytes: 6`, `readBack: masked`, `readBackUTF8Bytes: 18`, `maskedLengthMatches: true`, `valueMatches: null` | `UIKit secure: 6`, `SwiftUI secure: 6 characters`; the UIKit field's tree value six bullets |

Both secure fields, UIKit's and SwiftUI's, replace their whole text with the first key typed after they take the focus again, and append after that, as a person's typing does; a plain field appends. A `type` into a secure field that already holds text therefore leaves only what was typed; `fill` and `set-value` replace the value either way.

None of the three strings appeared in a receipt or on stderr: a `grep` for each over the kept stdout and stderr of every `fill`, `set-value` and 10-character `type` found no match, and the 4-character `type` runs wrote nothing on stderr (their stdout was not kept). The only place one appeared was the plain field's value in a `tree`, which is that field's own text; the secure fields' values read as bullets.

Left on the simulator: the probe in front on its controls screen, the switch on, the toggle off, the hardware keyboard setting off; the simulator still running.

## Gestures by element on the touch probe, 2026-11-30

**2026-11-30**, `manzanero-research-phone` (iPhone 17, iOS 27.2), Xcode 27.2, macOS 27.2.1, manzanero built from `main` with `long-press`, `double-tap`, `multi-tap`, `swipe` and `drag` taking a selector instead of coordinates ([guide](../guides/direct-accessibility.md#gestures-by-element)). The probe (`com.lemambo.manzanero.probeapp`) was relaunched on its default touch screen (402 x 874 points, portrait), whose readouts are accessibility elements over the full-screen touch view; each effect below is the probe's own `probe.touch.last-gesture` or `probe.touch.recent-gestures` readout, read from a fresh `tree` after the command. `probe.touch.recent-gestures` has the frame 16,292 370x92, so its centre is (201, 338), normalized (0.5, 0.38673); `probe.touch.summary`'s is (201, 110), (0.5, 0.12586). No other simulator and no device was used.

| Command | Receipt | What the probe recorded |
| --- | --- | --- |
| `long-press --id probe.touch.recent-gestures 1.2` | exit 0, `operation: long-press`, `status: dispatched`, `holdSeconds: 1.2`; `element.route: gesture-at-frame-centre`, `element.normalized` (0.5, 0.38673) | One contact from and to [0.5, 0.38673], 0 moves, 1.2011 s |
| `double-tap --id probe.touch.recent-gestures` | `operation: gesture` (the coordinate form's), `dispatched` | Two gestures, each one contact at [0.5, 0.38673], 0.062 s and 0.062 s |
| `multi-tap --id probe.touch.recent-gestures --contacts 3` | `operation: multi-tap`, `dispatched` | One gesture of three contacts at once (`maxActive: 3`), at x 0.4005, 0.5 and 0.5995, y 0.38673, 0.083 s: 40 points apart, the largest spacing, inside the 370-point frame |
| `swipe --id probe.touch.recent-gestures --toward up --travel 0.2` | `dispatched`, `element.points.travelClamped: false` | From [0.5, 0.38673] to [0.5, 0.18688], 22 moves, 0.501 s |
| `drag --label 'Probe recent gestures' --toward right --travel 0.4 1` | `dispatched` | From [0.5, 0.38673] to [0.89967, 0.38673], 30 moves, 1.002 s |
| `batch` of `swipe --id probe.touch.recent-gestures --toward down --travel 1 0.3`, `double-tap --id probe.touch.summary`, `hold 0.5 0.9`, `release` | `status: completed`, 4 steps; the swipe's `travelClamped: true` | From [0.5, 0.38673] to [0.5, 1] (stopped at the edge), 0.303 s; then two taps at [0.5, 0.12586]; then the hold's contact at [0.5, 0.90008] |
| `batch` of `hold 0.5 0.9`, `long-press --id probe.touch.summary 1`, `release` | Exit 64 before anything ran: "batch step 2: long-press by element touches with a contact of its own and cannot run while the contact of step 1 is held; its coordinate form joins the hold. Nothing was run." | Nothing |

Then on the sheet screen over a map (`-ProbeSheet YES -ProbeSheetOverlay YES -ProbeSheetMap YES`, [probe](../internals/probe-app.md#sheet-probe)), where accessibility misreads the panel ([a SwiftUI panel over a map](#a-swiftui-panel-over-a-map-2026-11-26)):

| Command | Receipt | Readouts afterwards |
| --- | --- | --- |
| `long-press --id probe.sheet.advance 0.5` | Exit 1, nothing sent: "long-press by element: Native AX press: target enabled/visible state is unsuitable: accessibility reports the element not visible …; Accessibility's hit test at its centre answers another element (label 'Map', frame 0,0 402x874) …", `state=not-sent, stage=live-attributes` | `Tick 0`, `List taps: 0` |
| `double-tap --id probe.sheet.row.2` | The same refusal, nothing sent | Unchanged |
| `double-tap --id probe.sheet.covered` (the button under the panel, which accessibility reports visible with its centre answering itself) | `dispatched`: every press guard passed | `List taps: 2`, `Covered button (0)`: both taps went to the panel's list drawn over the button |

So the gestures by element keep the press guards and their faults alike: an element a press refuses is refused, and the button accessibility wrongly reports visible is passed, as `press` passes it, and the touches land on what is drawn there.

## hit on the probe's sheet screens, 2026-11-30

**2026-11-30**, the same simulator, Xcode, macOS and build as [above](#gestures-by-element-on-the-touch-probe-2026-11-30), with the read-only `hit <x> <y>` ([guide](../guides/direct-accessibility.md#what-a-tap-would-reach-hit)). The points are the centres of elements read from a fresh `tree`, normalized to the 402 x 874 interface. Nothing was sent; the probe's counts were not read because nothing could change them.

On the panel over a map (`-ProbeSheet YES -ProbeSheetOverlay YES -ProbeSheetMap YES`), where accessibility misreads the panel ([a SwiftUI panel over a map](#a-swiftui-panel-over-a-map-2026-11-26)):

| Point | The element there | What `hit` answered |
| --- | --- | --- |
| 0.5, 0.699275 | `probe.sheet.button`, "Open details", on the screen above the panel (visible) | Itself: label "Open details", identifier `probe.sheet.button`, traitNames `button`, its frame 141,594 120x34.3; `inApplicationTree: true`, `treeMatch: same-object`, `answeredByApplicationProcess: true` |
| 0.848259, 0.797292 | `probe.sheet.advance`, in the panel (reported not visible) | Another element: label "Map", no identifier, traitNames empty, frame 0,0 402x874, in the tree (`same-object`): the map that accessibility places over the panel |
| 0.500415, 0.888825 | `probe.sheet.covered`, under the panel (reported visible) | The covered button itself, "Covered button (0)", `button`, `same-object`: accessibility's answer, while a real touch there reaches the panel drawn over it (two taps by element there counted as list taps, [above](#gestures-by-element-on-the-touch-probe-2026-11-30)) |
| 0.5, 0.923341 | `probe.sheet.row.2`, in the panel (reported not visible) | "Map" |
| 0.5, 0.3 | The map, above the panel | "Map" |

With the panel as a system sheet over the map (`-ProbeSheet YES -ProbeSheetMap YES`), which accessibility reads correctly:

| Point | The element there | What `hit` answered |
| --- | --- | --- |
| 0.500415, 0.888825 | `probe.sheet.covered`, under the sheet (reported not visible) | The sheet's `probe.sheet.row.2`, "Row 2", traitNames `staticText`, frame 8,744 386x49.9: the row drawn over the button |
| 0.834398, 0.758854 | `probe.sheet.advance` (visible) | Itself, `button`, `same-object` |
| 0.834398, 0.758854 with `--pid` SpringBoard's | The same | The same element, pid of the probe, compared with SpringBoard's tree: `application.selection: explicit-pid`, `inApplicationTree: false`, `treeMatch: none`, `answeredByApplicationProcess: false`, `traitNames` absent with the reason, and the note that another process answered |

Also: `hit` as a `batch` step (`status: completed`, the step's `treeMatch: same-object`); `--dry-run` on the simulator and on the fixture device (`readOnly: true`, `deviceLease: not taken (observation)`); `hit 1.5 0.5` refused with exit 64 before anything was looked up; and `--pid 1` (launchd, which has no accessibility tree) failed at `stage=snapshot` after the simulator's 12-second snapshot budget, with nothing sent.

So `hit` reports accessibility's own answer at a point, the same one the press guards rely on, including where it is wrong: on the overlay over the map it names the map over the panel and the button under it, which is what press's refusals and its passes rest on.

Left on the simulator: the probe relaunched on its default touch screen; the simulator still running.

## A selector narrowed by trait on the probe's form, 2026-11-30

**2026-11-30**, `manzanero-research-phone` (iPhone 17, iOS 27.2), Xcode 27.2, macOS 27.2.1, manzanero built from `main` with `--trait` on the selector commands ([guide](../guides/direct-accessibility.md#current-guarded-native-press)). The probe was rebuilt with the [same-label pair](../internals/probe-app.md#swiftui-form-probe) and launched with `-ProbeSwiftUI YES -ProbeSameLabel YES`. Its tree listed two elements labelled "Save" with no identifier: a text at 24,328 37x20 with `traitNames` `staticText` (`traits` 8589934656: bit 6 and the unnamed bit 33) and the button at 24,365 61x34 with `button` (8589934593), both visible. The button's count is `probe.swiftui.saves`, read with `wait --until value` after each command.

| Command | Result | `Saves` afterwards |
| --- | --- | --- |
| `press --label Save` | Exit 1, nothing sent: "selector has multiple distinct or inconsistent matches: 2 elements (no identifier, visible, frame 24,328 37x20, traits staticText; no identifier, visible, frame 24,365 61x34, traits button). Select one by a unique identifier, by a trait only it carries with --trait, or by its position in this list with --index." | 0 |
| `press --label Save --trait link` | Exit 1, nothing sent: "selector has no match in the fresh bounded snapshot that carries every trait asked for (link)" | 0 |
| `press --label Save --trait button` | `status: accepted`, `nativeAccepted: true`; the receipt's `selector` carries `traits: ["button"]` | 1 |
| `wait --label Save --trait staticText --timeout 2` | `condition-met`, `matchCount: 1`, the element the text | 1 |
| `press --label sav --match contains --trait button --index 1` (`sav` also matches the text "Save" and the readout "Saves: 1", which the trait leaves out) | `accepted` | 2 |
| `press --label Save --trait staticText --index 2` | Exit 1, nothing sent: "selector index 2 is beyond the 1 matching element(s)", the one listed being the text | 2 |
| `press --label Save --trait button --tap-if-hidden` | Exit 1, nothing sent: the button reads visible and its centre answers it, so a plain press takes it | 2 |
| `double-tap --label Save --trait button` | `dispatched`, `element.route: gesture-at-frame-centre` | 4 |
| `batch` of `press --label Save --trait button` and a `wait` for 5 | `completed`, the press `accepted` | 5 |
| `slider --label "Probe level" --trait adjustable 60` | `reached`, `observedPercent: 61`, the receipt's selector with `traits: ["adjustable"]` | – |
| `slider --label "Probe level" --trait button 60` | Exit 1, nothing sent: "the selector matches 0 elements in a fresh tree" | – |
| `fill --label "Probe name" --trait staticText abc` | Exit 1, nothing sent: set-value's "no match … that carries every trait asked for (staticText)": the field is not a static text | – |

So the trait tells the button from the text with the same label without `--index` or a handle, a trait no match carries is a refusal that names it, and `--index` counts among what the filter kept. The MCP `traits` field was checked by unit tests only (its argument mapping and the parse of what it builds), not through a live MCP host.

Left on the simulator: the probe on its SwiftUI form; the simulator still running.

## Compact tree output on the probe, 2026-11-30

**2026-11-30**, the same simulator, Xcode, macOS and probe build as [above](#a-selector-narrowed-by-trait-on-the-probes-form-2026-11-30), manzanero built from `main` with `tree --compact` ([guide](../guides/direct-accessibility.md#tree-output-and-consistency)). Each screen was read twice in a row, `tree` and then `tree --compact`, with the simulator given by name; sizes are the bytes written to stdout.

| Probe screen (launch arguments) | Nodes | `tree` | `tree --compact` | Compact share |
| --- | --- | --- | --- | --- |
| SwiftUI form with the same-label pair (`-ProbeSwiftUI YES -ProbeSameLabel YES`) | 15 | 11,561 | 3,370 | 29 % |
| Default touch screen | 15 | 12,524 | 4,336 | 35 % |
| Sixty-row list (`-ProbeList YES`) | 97 | 61,043 | 14,358 | 24 % |
| Many elements (`-ProbeMany 600`), default bound | 512 of 635 | 345,744 | 101,783 | 29 % |
| The same, `--max-nodes 2048` | 635 | 428,236 | 126,076 | 29 % |
| `screen tree` on the SwiftUI form (with `screen --compact`) | 15 | 12,960 | 3,873 | 30 % |

What was seen in the compact output:

- Both forms parsed as JSON. The compact one put each top-level field on a line and each node on a line of its own (38 lines for the form's 15 nodes), so `grep probe.swiftui.saves` printed that node whole: `{"frame":[24,415,64.33,20.33],"handle":"ax:…","id":"n14","identifier":"probe.swiftui.saves","label":"Saves: 5","parentId":"n5","traitNames":["staticText"],"value":"5","visible":true}`.
- The two "Save" elements differed only by `traitNames` (`staticText`, `button`), as in the full form; empty `traitNames` and the unnamed bit 33 in `traits` were left out.
- `application`, `display`, `foregroundSelection`, `screen`, `nodeCount`, `maxNodes`, `truncated`, `cleanup` and the given name's `simulatorName` were kept, with `view: compact`; the limitations, `atomic`, `rootStabilityScope`, `referenceScope`, `parsedHierarchy`, `experimental` and `schemaVersion` were not.
- On the many-elements screen at the default bound: `nodeCount: 512`, `maxNodes: 512`, `truncated: true` and the `truncation` object (`nodesKept: 512`, `totalNodes: 635`, its note) as in the full form, and `childrenOmitted` on 5 nodes. With `--max-nodes 2048`: `nodeCount: 635`, `truncated: false`.
- `tree --compact --dry-run` planned the tree with `view: compact`; a `batch` step `["tree","--compact"]` completed and carried the compact tree in the batch's receipt; a `press --label Save --trait button` right after read its own tree and was `accepted`. MCP `get_ui_tree`'s and `get_screen`'s `compact` were checked by unit tests only, not through a live MCP host.

Left on the simulator: the probe on its SwiftUI form; the simulator still running.

## Open-ended recording on the probe, 2026-11-30

**2026-11-30**, `manzanero-research-phone` (iPhone 17, iOS 27.2), Xcode 27.2, macOS 27.2.1, manzanero built from `main` with `record` without seconds ([guide](../guides/recording.md#open-ended-recording)). The probe was in front on its SwiftUI form. Each recording was started in the background from an agent's shell, the probe was acted on meanwhile (taps, a swipe, a tap into the name field, which raised the software keyboard, and `type abc`), and the tool's own process was then sent the signal with `kill`. Movies were read with `avmediainfo` and with an AVFoundation script that decoded every sample and saved the first and last pictures.

| Command | Stopped by | Exit | Receipt | Movie |
| --- | --- | --- | --- | --- |
| `record <path>.mp4 --simulator <UUID>` | SIGINT after about 8 s | 0 | `status: recorded`, `openEnded: true`, `limitSeconds: 300`, `stopCause: interrupted`, `backend: simctl` | 8.517 s, H.264 1206 × 2622; one decoded sample, because the screen did not change (the taps landed on empty parts of the form) |
| The same, the field tapped during it | SIGTERM after about 5 s | 0 | as above | 5.165 s, 70 decoded samples from 0 to 5.155 s; the first picture without the keyboard, the last with it up and the caret in the field |
| `record <path>.mp4 30 --simulator <UUID>` | SIGINT after about 5 s | 130 | none on stdout; stderr `Recording interrupted: 5.4 s movie kept at <path> (partial).` | 5.365 s, kept at the destination |
| `record <path>.mp4 --simulator <UUID>`, left alone | the 300 s limit | 0 | as above with `stopCause: limit` | 300.013 s, 3011 decoded samples from 0 to 299.87 s |

stderr began with the tool's own line (`SIGINT received; stopping the recording and finishing its movie. …`, or `SIGTERM …`) and then `simctl`'s `Recording completed. Writing to disk.`, so the recorder finished its movie in each case. After the interrupted fixed recording stderr also carried the older `Recording cancelled. Investigation artifacts: <path>` line, with the movie already kept at the destination. Not run: an open-ended recording on a device with `--backend coredevice` (owed, see the roadmap) and SIGKILL, which no handler sees.

## Writing the clipboard on the probe, 2026-11-30

**2026-11-30**, the same simulator, Xcode and macOS as [above](#open-ended-recording-on-the-probe-2026-11-30), manzanero built from `main` with `clipboard --set` and `--text-file` ([guide](../guides/device-settings.md)). The probe was in front on its SwiftUI form.

| Command | Result |
| --- | --- |
| `clipboard --set "Clipboard ñ ✓ 42"` | `status: written`, `text: {bytes: 19, characters: 16}`; the text itself appeared nowhere in the receipt |
| `clipboard` | `text: "Clipboard ñ ✓ 42"`, `bytes: 19`, `contentType: public.utf8-plain-text` |
| `press --id probe.swiftui.field`, `key a --modifier command`, `key backspace` | the field emptied (`value` back to its placeholder, `Bound: ""`) |
| `key v --modifier command` | `dispatched`; the field stayed empty and `Changes` did not move. A screenshot showed the software keyboard's suggestion bar offering the text, with "Paste from dtpasteboardd" under it |
| `tap 0.5 0.652` on that suggestion, placed from the screenshot (the bar is not in the tree) | the field's `value` and `Bound:` read `Clipboard ñ ✓ 42`, `Changes` up by one |
| `printf 'from stdin €\n' \| clipboard --text-file -`, then `clipboard` | `bytes: 14, characters: 12`; read back as `from stdin €`, the line ending dropped |
| `batch '[["clipboard","--text-file","<file>"],["clipboard"]]'` | `completed`; the first step `written` with `bytes: 9`, the second read the file's text back |
| `clipboard --set x --dry-run` | the `devicectl device pasteboard copy … --json-output -` invocation and `standardInput` naming only the size |

So the write reaches the simulator's pasteboard, which its keyboard offers to paste, while Command+V sent through the simulator's keyboard service still pastes nothing there, as on 2026-11-21. MCP `write_clipboard` was checked by unit tests only, not through a live MCP host; a device run is owed (see the roadmap).

Left on the simulator: the probe on its SwiftUI form with the pasted text in its field; the clipboard holding `file text`; the simulator still running.

## slider's refusal names the traits, 2026-11-30

**2026-11-30**, the same simulator and probe screen as [above](#writing-the-clipboard-on-the-probe-2026-11-30). After `slider`'s refusal of a selector that matches nothing was made to name the traits asked for, as the other selector commands' refusals do, `slider --label "Probe level" --trait button 60` exited 1 with `slider: the selector matches no element that carries every trait asked for (button) in a fresh tree. Nothing was sent.` (on [the trait run](#a-selector-narrowed-by-trait-on-the-probes-form-2026-11-30) it had said only that the selector matches 0 elements).

## `press --label Save --index 1` accepted with nothing done, 2026-11-30

**2026-11-30, afternoon**, `manzanero-research-phone` (iPhone 17, iOS 27.2), Xcode 27.2 (27B52), macOS 27.2.1, manzanero built from `main`, the probe relaunched with `-ProbeSwiftUI YES -ProbeSameLabel YES` ([probe](../internals/probe-app.md#swiftui-form-probe)). Earlier that day `press --label Save --index 1`, reported as run with and without `--trait button`, had twice answered `accepted` while `probe.swiftui.saves` stayed at 1. Each count below is the `Saves:` readout from a fresh `tree` after the command.

| Command, situation | Receipt | `Saves` |
| --- | --- | --- |
| `press --label Save --index 1`, twice more later | `accepted`, `nativeAccepted: true`; `target.traitNames: ["staticText"]`, frame 24,328 37x20 | Unchanged each time |
| `press --label Save --trait button --index 1` | `accepted`, the target the button (24,365 61x34, `button`) | Up by one |
| The same after `press --id probe.swiftui.field` and `type abc`, twice | `accepted` | Up by one each time |
| The same with the software keyboard up and an "AutoFill" callout over the form (after `settings --hardware-keyboard off` and a press on the field), twice | `accepted` | Up by one each time |
| `batch` of two such presses | `completed`, both `accepted` | Up by two |
| The same press sent at once after `simctl launch --terminate-running-process` | `accepted` | 1 |

**Cause.** Without `--trait`, `--index` counts every element labelled "Save" in node order, and the first is the probe's static text, not the button. Accessibility accepts the activation of a SwiftUI `Text` and nothing happens, so `press` reports `accepted` for an element whose action did nothing. The receipt could tell: its `target.traitNames` was `staticText`. With `--trait button` the press reached the button in every situation tried (keyboard up, a callout over the form, a field focused, a batch, a press right after launch), so no failure of the trait form was reproduced; the earlier report of it failing could not be matched to any state of the probe, and the press guards were not wrong in any run here: the text is visible and its centre answers itself, so a press on it passes them.

**Change.** A press receipt now carries `targetNote` when the target is marked `staticText`, `image` or `header` and carries none of the traits that say a press acts (`button`, `link`, `toggleButton`, `adjustable`, `keyboardKey`, `searchField`, `tabBar`): `press --label Save --index 1` then answered `accepted` with "The pressed element is marked staticText and carries no trait that says a press acts …", and `press --label Save --trait button` answered without it and counted. It is not a refusal, because an element with a tap handler can lack the button trait and still act ([guide](../guides/direct-accessibility.md#current-guarded-native-press)).

Left on the simulator: the probe on its SwiftUI form; the hardware keyboard setting off; the simulator still running.

## The day's new MCP fields and tools through a live host, 2026-11-30

The MCP server (`manzanero mcp`, built from `main` that day) reconnected in Claude Code after the rebuild, and called by laia-LLM against `manzanero-research-phone` (iPhone 17, iOS 27.2), named by its exact name, with the probe on its SwiftUI form (`-ProbeSwiftUI YES -ProbeSameLabel YES`). Every tool's schema showed the new fields.

| Call | Observed |
| --- | --- |
| `get_ui_tree` with `compact: true` | `view: compact`, 15 nodes, `traitNames` and `[x, y, w, h]` frames; the name resolved to the simulator's UUID with `simulatorName` |
| `press_element` by label `Save` with `traits: ["button"]` | `accepted` on the button (`traitNames: ["button"]`), not the text of the same label |
| `hit_test` at the button's centre (0.1356, 0.4369) | `treeMatch: same-object`, `inApplicationTree: true`, `sent: false` |
| `double_tap` by label `Save`, `traits: ["button"]` | `route: gesture-at-frame-centre` at the button's centre; with the press, the probe's Saves went from 2 to 5 |
| `fill_element` with `text_file` (a made-up string in a file) | `status: filled`, `valueMatches: true`; the result gave counts only |
| `set_element_value` with `text_file` | `acknowledged`, `valueMatches: true` |
| `type_text` with `text_file` | `dispatched`, 12 characters; the field then read the string twice (appended at the caret) |
| `write_clipboard` with `text_file`, then `read_clipboard` | `status: written` with bytes and characters only; the read gave the string back |
| `long_press` and `multi_tap` (2 contacts) by identifier `probe.swiftui.saves`, `drag` by identifier `probe.swiftui.slider` with `toward: right`, `travel: 0.2` | each `dispatched` at the element's centre after press's guards (`step: locate-for-gesture`, `sent: false` for the look). The drag ran 0.5 → 0.7 along the slider's centre line and the slider stayed at 25 %: it started on the track, not on the thumb, which a `UISlider` needs (`slider` drags from the thumb) |
| `type_text` with `text_file: "-"` | refused: "--text-file - reads standard input, which only a command run on its own has: in a batch step or an MCP call, name a file." |

Not run through the host: `get_screen` with `compact`, the `record_screen` refusal of an open-ended form, and a refusal by `traits` with no match.

## hit where no element answers, 2026-11-30

**2026-11-30, evening**, `manzanero-research-phone` (iPhone 17, iOS 27.2), Xcode 27.2, macOS 27.2.1, manzanero built from `main`. The probe in front on its SwiftUI form (`-ProbeSwiftUI YES`), 402 × 874 points, portrait (`rot0`). Nothing was sent by `hit`.

Before the change, with `main` as it was:

| Point | `hit` |
| --- | --- |
| 0.5, 0.02 (the Dynamic Island) | An element of SpringBoard's process: label "Dynamic Island, Empty", frame 138.3,14 125.3x36.7, `visible: false`, `answeredByApplicationProcess: false`, `treeMatch: none` |
| 0.1, 0.02 (the clock) | SpringBoard's element labelled with the time |
| 0.5, 0.99 (the home indicator's strip) | Exit 1: "Simulator hit failed: Invalid accessibility response: semantic refusal or notification in request response (error 8).. AX hit stage=hit. Nothing was sent." |
| 0.5, 0.6 (empty space of the form) | The same failure |

With `hit` reading error 8 as no element and asking once more with the container client type (2) on the same session ([guide](../guides/direct-accessibility.md#what-a-tap-would-reach-hit)):

| Point | `hit` |
| --- | --- |
| 0.5, 0.99 | Exit 0, `element: null`, `hitRefused.deviceError: 8`, `container`: the probe's process, frame 0,0 402x874, no label; `answeredByApplicationProcess: true` |
| 0.5, 0.6 | The same container |
| 0.5, 0.02 | Unchanged: SpringBoard's "Dynamic Island, Empty" |

Then with the software keyboard up (`settings --hardware-keyboard off`, then `press --id probe.swiftui.field`; a `tree` showed the keys visible, `q` at 4.67,597 39.3x54 and `space` at 103.3,759 197.3x54, in the probe's process):

| Point | `hit` |
| --- | --- |
| 0.0605, 0.714 (`q`'s centre) | `q`, `same-object`, in the probe's process |
| 0.5025, 0.8993 (`space`'s centre) | `space`, `same-object` |
| 0.003, 0.714 (left of `q`) | `q` |
| 0.5, 0.96 (under the keys) | `element: null`, error 8; `container` in the probe's process, frame 0,590 402x284: the keyboard's area |

Left on the simulator: the simulated hardware keyboard off, the software keyboard up over the form.

## Gestures by element and hit in landscape on the touch probe, 2026-11-30

**2026-11-30, evening**, `manzanero-research-phone` (iPhone 17, iOS 27.2), Xcode 27.2, macOS 27.2.1, manzanero built from `main` with `hit`'s answer where no element is ([above](#hit-where-no-element-answers-2026-11-30)). The probe relaunched on its default touch screen (`launch --relaunch --wait-front`, `in-front`), which turns with the device; the interface turned with `rotate landscape-left`, then `landscape-right`, then `portrait`. Before acting, a `tree` read the display as 874 × 402 points, `rot270`, and a screenshot showed the probe upright in landscape; the probe's summary read `size: [874, 402]`. Its readouts record points normalized to its own (landscape) view. `probe.touch.recent-gestures` was at 16,292 842x92, centre (437, 338), normalized (0.5, 0.84080); `probe.touch.summary` at 16,64 842x92, centre (0.5, 0.27363). Each effect below is the probe's `probe.touch.last-gesture` or `probe.touch.recent-gestures`, read from a fresh `tree` after the command.

Landscape-left (`rot270`):

| Command | Receipt | What the probe recorded |
| --- | --- | --- |
| `long-press --id probe.touch.recent-gestures 1.2` | `dispatched`, `element.point` (437, 338), `normalized` (0.5, 0.84080), `interface` 874 x 402 `rot270` | One contact at [0.5, 0.8408], 0 moves, 1.2005 s |
| `double-tap --id probe.touch.recent-gestures` | `operation: gesture`, `dispatched` | Two gestures, one contact each at [0.5, 0.8408], 0.062 s and 0.060 s |
| `multi-tap --id probe.touch.recent-gestures --contacts 3` | `dispatched`, contacts at x 0.45423, 0.5, 0.54577 | Three contacts at once (`maxActive: 3`) at those x, y 0.8408: 40 points apart |
| `swipe --id probe.touch.recent-gestures --toward up --travel 0.2` | `dispatched`, end (0.5, 0.64080), `travelClamped: false` | From [0.5, 0.8408] to [0.5, 0.64096], 23 moves, 0.504 s: up on the landscape screen |
| `drag --label 'Probe recent gestures' --toward right --travel 0.4 1` | `dispatched`, end (0.9, 0.84080) | From [0.5, 0.8408] to [0.90008, 0.8408], 30 moves, 1.002 s |
| `swipe --id probe.touch.summary --toward left --travel 1 0.3` | `dispatched`, end (0, 0.27363), `travelClamped: true` | From [0.5, 0.27363] to [0, 0.27363], 15 moves, 0.302 s |

`hit` in the same orientation:

| Point | What `hit` answered |
| --- | --- |
| 0.5, 0.2736 (summary's centre) | `probe.touch.summary`, `same-object`; `point` (437, 109.99) |
| 0.5, 0.8408 (recent's centre) | `probe.touch.recent-gestures`, `same-object` |
| 0.86728, 0.08955 (the field's centre, 658,16 200x40) | `probe.text.field`, `same-object` |
| 0.5, 0.02 (top edge; no status bar is drawn in landscape) | `element: null`, error 8, `container` the probe's, 0,0 874x402 |
| 0.5, 0.99 | The same |

Landscape-right (`rot90`, read from a `tree`): `long-press --id probe.touch.recent-gestures 0.8` landed at [0.5, 0.8408], 0.801 s; `swipe … --toward up --travel 0.3` went from [0.5, 0.8408] to [0.5, 0.54063], up on the screen; `hit 0.5 0.8408` answered `probe.touch.recent-gestures`, `same-object`, `orientation: rot90`.

So in both landscapes every gesture by element landed at the element's centre in the probe's own coordinates, with its shape and spacing as in portrait, `--toward up` moved up the screen as seen, and `hit` at each element's centre answered that element. No fault found. After `rotate portrait`, a `tree` read 402 × 874, `rot0`.

Left on the simulator: portrait, the probe in front on its default touch screen, the simulated hardware keyboard off.

## The remaining new MCP forms through a live host, 2026-11-30

The MCP server reconnected after the `hit` change ("Answer hit where no accessibility element is, instead of failing"), called by laia-LLM against `manzanero-research-phone` with the probe on its touch screen.

| Call | Observed |
| --- | --- |
| `get_screen` with `compact: true`, `method: tree`, `image_include: false` | `status: captured`, `method: accessibility`, the hierarchy in the compact view (`view: compact`, 18 nodes); the PNG saved, the inline image left out as asked |
| `record_screen` without `seconds` | refused by the tool's schema ("Missing parameter: seconds"): the open-ended form is CLI-only, as its description says |
| `press_element` by label (`contains`) with `traits: ["link"]` and no such element | refused at `stage=first-snapshot`, "no match … that carries every trait asked for (link)", `state=not-sent` |
| `hit_test` at (0.5, 0.99), the home indicator's strip | `element: null`, `hitRefused: {deviceError: 8, meaning: "no accessibility element at this point"}`, `container` the probe's full-screen view (same pid), `treeMatch: none`, `sent: false` |

## Windows placed by hit tests against SpringBoard's card, 2026-12-01

`manzanero-research-ipad` (iPad mini (A20 Pro), iOS 27.2), Xcode 27.2 (27B52), macOS 27.2.1. laia-LLM booted it for this run (it was shut down) and shut it down at the end; it was found in Windowed Apps with the probe already in a window. The probe was installed by `build-run` and uninstalled at the end. Each place was read twice from the same window: by SpringBoard's card, as the simulator's session always does, and with `MANZANERO_WINDOW_PLACE=hits`, by the hit tests a device's session now uses ([applications in windows](../guides/direct-accessibility.md#applications-in-windows)).

| Window | Card | Hit tests |
| --- | --- | --- |
| The SwiftUI form in its window, portrait (756 × 1158) | (191, 279, 375, 486) | First run: refused, a region of 374.9 × 453.9: the window's top 32 points refused every container hit (`hit` at y 289 and 300 named no container, at 315 the probe's; outside the window SpringBoard's container answered). With a refused point counted with the application: (191, 279, 375, 486) |
| Moved by its top bar (`drag 0.5007 0.2539 0.30 0.12 1.0`, the bar's place from the card) | (40, 124, 375, 486) | (40, 124, 375, 486) |
| `rotate landscape-left` (1158 × 756, `rot270`) | (392, 78, 375, 486) | (392, 78, 375, 486) |

**A system alert in landscape.** With the simulator in landscape, the probe's notification prompt raised: its "Don’t Allow" read 48 × 140 at (283.5, 435), portrait-shaped, as on the iPad mini, and `press --label "Don’t Allow"` was refused at its hit test with error 8, nothing sent. After `TurnedWindows` was applied to the simulator's session as to a device's, the button read 140 × 48 at (435, 424.5) and the press was `accepted`; the probe read `denied`.

**Control Centre in landscape**, the probe launched with `-ProbeSystemEdges YES`. `swipe 0.97 0.0 0.97 0.4 0.5` left it closed (the swipe began above the probe's window). `swipe 0.95 0.003 0.95 0.5 0.8` and a flick `swipe 0.95 0.003 0.95 0.35 0.15` each opened it: the screen dimmed and its top row (add, power, carrier, battery) was drawn. A plain `tree` was refused at `selection-recheck` while it was open; `tree --pid` of SpringBoard read `SBControlCenterWindow`, visible, 1158 × 756, the interface's shape, with `cc-root-folder-view` at (764, 0, 394, 756): Control Centre is in interface points there, unlike the alert's `SBAlertItemWindow`. SpringBoard's other windows were the interface's shape too, except `UIRootSceneWindow` and `_UISystemGestureWindow`, 1512 × 2316, the panel in pixels, which `TurnedWindows` leaves alone. `button home` closed it.

## v0.3.0 through the skill's simulator flow, reported by another session, 2026-12-01

Reported by a laia-LLM session working on the laia-skills repository, which ran its simulator flow against v0.3.0 and the probe built from the `v0.3.0` tag on an iPhone 18 Pro simulator, iOS 27.2, Xcode 27. This session did not watch the run; the results are as that session reported them. The probe was uninstalled afterwards.

**A value wait on a readout marked not visible.** In the Controls screen (`-ProbeControls YES`), after a press on `probe.controls.switchRow`, `wait --id probe.controls.switchState --until value --value on --timeout 5` timed out with reason `not-visible`, while the readout read "Switch: on" with value `on`: the compact tree listed that row `visible: false` although it was on the screen in the table. `--until present` matched at once. The skill recommended `--until value` without saying it needs a visible match; since this run the skill says so, and a value wait's not-visible timeout says whether the value already matches.

**A swipe from a slider.** `swipe --id probe.swiftui.slider --toward left --travel 0.2` was dispatched and did not move the slider, whose thumb sat at 72%: a swipe by element starts at the element's centre and grabs nothing off it. The skill now says to move a slider with `slider`.

**What behaved as documented:**

- `launch --relaunch --wait-front` with launch arguments ended `in-front`; `MANZANERO_SIMULATOR` worked in place of `--simulator`.
- `tree --compact` was 12 KB against 52 KB for the full tree of the Controls screen (80 nodes).
- `press` flipped the SwiftUI `Toggle` (value 0 to 1). `press --id probe.controls.switch` was refused (not visible; the hit test at its centre answered another element); `hit 0.83 0.164` named `probe.controls.switchRow` with `treeMatch: same-element`, and a press on the row turned the switch on.
- With `-ProbeSwiftUI YES -ProbeSameLabel YES`, `press --label Save` was refused listing both matches, and with `--trait button` it pressed the button ("Saves: 1"); `long-press --label Save --trait staticText 0.8` was dispatched.
- `slider --id probe.swiftui.slider 70` was `reached` at `observedPercent` 72. `fill --id probe.swiftui.field "Año café"` was `filled`, the bound value matching.
- `fill --id probe.controls.secure --text-file <file>` (15 characters and a trailing newline) gave `status: filled`, `readBack: masked`, `maskedLengthMatches: true`; the probe counted 15 characters and the text did not appear in the output. A `batch` with a `fill --text-file` step completed with the bound value matching.
- `double-tap --id probe.swiftui.field` and `multi-tap --id probe.swiftui.level --contacts 2` were dispatched.
- `record <file>.mp4` with no duration, stopped with SIGINT after 34 s, gave `status: recorded`, `stopCause: interrupted`, and the movie was kept.

## `--pid` on a placed window the simulator does not call frontmost, iPad simulator, 2026-12-02

`manzanero-research-ipad` (iPad mini (A20 Pro), iOS 27.2), Xcode 27.2 (27B52), macOS 27.2.1, Windowed Apps chosen as found. laia-LLM booted it for this run (it was shut down) and shut it down at the end. The probe was installed by `build-run`, launched with `-ProbeSwiftUI YES` and uninstalled at the end; Settings was the second app. Each step was looked at with a screenshot and a `tree`. This is the simulator run of [`--pid` on any window](../guides/direct-accessibility.md#web-content), which had run on the iPad mini and in unit tests only.

**Two windows.** The probe opened in a window, placed by its card at (191, 248), 375 × 486. Settings launched full screen over it, and a corner drag (`drag 0.972 0.982 0.55 0.50 1.0`) made it a window in front, placed by its card at (191, 279), 375 × 486. The probe's window behind it was drawn scaled (card 371.9 × 482), so its place was not read. A plain `tree` then selected the probe (`frontmost-or-centre-hit`): the simulator called the probe frontmost while Settings' window was in front, as in the [Stage Manager record](#windowed-apps-under-stage-manager-and-the-frontmost-answer-with-two-windows-ipad-simulator-2026-11-28).

| Command | Observed |
| --- | --- |
| `press --label About` (no `--pid`) | Refused at `stage=first-snapshot`, no match, `state=not-sent`: the lookup went to the probe |
| `press --pid <Settings> --label About` | `accepted`, `application.selection: explicit-pid-placed-window`; the screenshot showed Settings' window on its About page |
| `press --pid <probe> --id probe.swiftui.field` | Refused at `stage=target-hit`, `state=not-sent`, with the sentence of a window whose place was not read ("… a window behind another is drawn scaled … Make the application full screen first."); the probe's tree still read `Bound: ""` |

Put back afterwards: Settings made full screen by its window controls' green button (a `hit` at the controls first named `window-controls:com.apple.Preferences`) and quit; the probe uninstalled; Windowed Apps left chosen; the simulator shut down.

## Window controls, the escape action and a permission alert's buttons, research, 2026-12-02

Research for three possible commands, none built: a `window` command for an iPad window's controls, a `back` command, and a helper for permission alerts (the roadmap's "to be looked at again later"). `manzanero-research-ipad` (iPad mini (A20 Pro), iOS 27.2, 24B8117) and `manzanero-research-phone`, Xcode 27.2 (27B52), macOS 27.2.1; laia-LLM booted each for this run and shut it down at the end, and the probe was installed by `build-run` and uninstalled afterwards. The accessibility presses and the escape action were sent by a temporary opt-in test (one hit test at a point, then one action on what answered), removed before the commit; the action's number was read from Apple's framework first (below), not guessed.

**The action numbers.** The Mac's `AccessibilityPlatformTranslation` builds the same `AXPTranslatorRequest` the tool sends (type 7). With `-[AXPTranslatorRequest setActionType:]` intercepted in a local program and each of `AXPMacPlatformElement`'s actions called, nothing sent anywhere: escape 2 (and `accessibilityPerformAction: AXCancel` 2), decrement 1, increment 3, scroll down by page 6, scroll up by page 12, scroll next page 16, magic tap 15, and `AXScrollToVisible` 11, the number the tool already sends. `AXPress` set no number that way.

**An iPad window's controls** (Windowed Apps, the probe in a 375 × 486 window).

| What | Observed |
| --- | --- |
| SpringBoard's tree, pill collapsed and open | No window-controls element in either; the window's `card:` element is there. The controls are found only by hit tests |
| The pill | An element hit answers `window-controls:<bundle id>` ("Window Controls, Probe"), 41 × 22 at (21, 21) from the window's corner; a container hit answers SpringBoard's 61 × 42 at (11, 11) |
| Accessibility press (action 5) on the pill | Accepted; the pill opened, as a tap opens it |
| The open pill's buttons | `Close-button`, `Minimize-button`, `Zoom-button` (labels Close, Minimize, Zoom), 26 × 26, centres 32.5, 68 and 103.5 points right of the window's left edge, 32 below its top. With the pill collapsed only the pill answers there |
| Accessibility press on `Zoom-button` | The probe full screen (root 756 × 1158) |
| The window dragged to the top-left, its place (0, 0) | The pill under the status bar is pushed down: its frame at y 43, centre about (41.5, 54), as on the iPad mini that day ([record](iphone.md#the-ipad-mini-a-window-beside-the-centre-after-the-on-display-check-2026-12-02)); a hit at y 32 or 42 there answers no pill |
| Accessibility press on `Minimize-button` | The window went, the probe kept running; `launch` brought it back in front at the same place |
| Accessibility press on `Close-button` | The probe's process ended and SpringBoard was frontmost |

So the buttons can be pressed by accessibility once found, with no tap, but they are not in any tree: a command would find them by hit tests down the column 41.5 points in from the window's left edge (one to three hits when the top is hidden), press the pill, then hit and press the button. A fixed offset from the window's place misses when the top is under the status bar. Globe-F was not tried: `key` has no Globe modifier.

**The escape action** (action 2), on `manzanero-research-phone`:

| Where | Observed |
| --- | --- |
| Settings › General, sent to the About row | Accepted (`true`); Settings went back to its root page |
| Settings' root page | `false`, nothing changed |
| The probe's sheet (`-ProbeSheet YES`), sent to its button | `true`, and the sheet stayed: it is presented with `interactiveDismissDisabled()`, so this says nothing about an ordinary sheet |

**A permission alert's buttons**, the probe's notification prompt on `manzanero-research-ipad`. On both freshly booted simulators the prompt took long to appear: the probe's request stayed `status: unknown` and nothing showed for about half a minute (on the phone simulator not at all in the time tried), then a later press showed it. In the foreground tree and in SpringBoard's, "Don’t Allow" and "Allow" are buttons with labels only, no identifier, and the alert's container has none either; so no language-independent name exists for them, and a second language was not tried. `press --label "Don’t Allow"` answered it (`denied`).

## Escape and the window controls, repeated on six simulators, 2026-12-02

The research of [the section before](#window-controls-the-escape-action-and-a-permission-alerts-buttons-research-2026-12-02), repeated to see how dependable it is. Xcode 27.2 (27B52), iOS 27.2 (24B8117), macOS 27.2.1. iPhones: `manzanero-research-phone` (iPhone 17) and two simulators laia-LLM created for this run, an iPhone SE (3rd generation) and an iPhone 18 Pro Max. iPads: `manzanero-research-ipad` (iPad mini (A20 Pro)) and two created for the run, an iPad Pro 13-inch (M5) and an iPad (A16), all three with Windowed Apps already chosen. laia-LLM booted each, shut each down at the end, deleted the four it had created, and uninstalled the probe from the other two. As before, the escape action and the presses on the window controls were sent by a temporary opt-in test (one hit test at a point, then one action on what answered), removed before the commit; every look and every other step was the tool's own `tree`, `hit`, `press`, `drag` and `launch`.

**Escape**, on the probe's new [back screen](../internals/probe-app.md#back-probe) (`-ProbeBack uikit` and `-ProbeBack swiftui`): each round pressed the screen's button, found the target inside what it opened in a fresh tree, sent escape to the element at the target's centre, and read `probe.back.state` and the tree again.

| Case | Sent to | Rounds | Result |
| --- | --- | --- | --- |
| The pushed detail screen | Its button | 5 per toolkit on each iPhone, 3 on each iPad: 48 | `true` every time; the screen popped (`popped`, the detail gone) every time |
| The ordinary sheet | Its button | 48 | `true`; the sheet dismissed every time |
| The alert (Cancel, OK) | The OK button | 48 | `true`; the alert closed by its cancel action (`alert-cancel`) every time, never by OK |
| The root, nothing to go back to | The state label | 12 | `false`, nothing changed |

UIKit (`UINavigationController`, a `.pageSheet` sheet, `UIAlertController`) and SwiftUI (`NavigationStack`, `.sheet`, `.alert`) answered alike. Sent to an alert's OK button, escape chose Cancel. Earlier the same day a sheet with `interactiveDismissDisabled()` answered `true` and stayed open, so `true` does not say that anything went away.

**The window controls**, on the probe's SwiftUI form in a window: each round looked for the pill with `hit` down the column 41.5 points in from the window's left edge (32, 43, 54 and 65 points below its top), pressed it, waited 0.8 s, checked with `hit` that the button answered at its offset (32.5, 68 or 103.5 points), pressed it, and read the result: Zoom by the probe in front with no window, Minimize by another application in front with the probe still running, Close by the probe's process gone. Even rounds moved the window to the top-left, under the status bar; odd rounds left it in the middle of the screen.

| | iPad mini (A20 Pro) | iPad Pro 13-inch (M5) | iPad (A16) |
| --- | --- | --- | --- |
| Display (points) | 756 × 1158 | 1032 × 1376 | 820 × 1180 |
| Window | 375 × 486 | 474 × 520 | 385 × 486 |
| Pill found, mid-screen / top-left | 32 / 43 points below the window's top | 32 / 43 | 32 / 43 |
| Pill and button presses | 15 rounds, 15 as intended | 15, 15 | 15, 15 |

The offsets were the same on all three models, the button answered at its offset in every round, and no press was refused.

**What hid the pill.** On the probe's default touch screen (`prefersStatusBarHidden` and `prefersHomeIndicatorAutoHidden`, and the edges' system gestures deferred) no pill answered: an element hit at its place was refused with error 8, at the top-left and mid-screen, also after a tap in the window and with `-ProbeSystemEdges YES`, which gives the edges back. So an app that hides the status bar or the home indicator showed no window controls; which of the two does it was not separated. The first two runs of the rounds failed this way because a script fault had relaunched the probe on that screen, which a hit refused with error 8 showed.

**The corner drag that makes a window** is a point 21 points in from the screen's bottom-right corner on each model; the fractions used on the iPad mini (`drag 0.972 0.982 …`) missed the corner on the larger screens.

## `back` and `window` through an MCP host, in a batch, under the status bar and on an Apple Watch, 2026-12-03

The checks the roadmap owed after the commands were built. Xcode 27.2, iOS 27.2 and watchOS 27.2 simulators: `manzanero-research-phone` (iPhone 17), `manzanero-research-ipad` (iPad mini (A20 Pro), portrait, 756 × 1158 points) and `manzanero-research-watch` (Apple Watch Series 12, 46 mm), booted for this run and shut down after it. The probe's [back screen](../internals/probe-app.md#back-probe) in UIKit on the phone and the iPad; Apple's Watch Settings on the watch.

**Through a live MCP host** (the server reconnected after the build), on the phone: `go_back` at the root failed with "Nothing went back"; after `press_element` on `probe.back.push` it answered `went-back`, `screenChanged: true`, the target from the container hit at (201, 437). On the iPad, `window_control` `minimize` and `zoom` were accepted (below).

**As `batch` steps** (MCP `run_batch`), on the phone: `press` on the sheet's button, a `wait` for the sheet, then `back`: `went-back`, and the state read `sheet-dismissed`. A second batch pressed the alert's button, waited for "Probe alert" and ran `back`, which failed the batch at that step with `ambiguous-or-missing-target`, `inputSent: none`, `retry: safe` and the alert refusal; `press --label Cancel --trait button` closed the alert afterwards. (A `wait --until value` in the first batch timed out because its expected text was the label's, `State: sheet-dismissed`, where the element's value is `sheet-dismissed`: a mistake in the step, not in `back`.)

**A window under the status bar**, on the iPad: the probe's window (375 × 486) dragged by its top bar to (0, 0).

| Step | Observed |
| --- | --- |
| `window_control minimize` (MCP) | `accepted`, 3 hit tests: nothing at 32 points below the window's top, `window-controls:<probe>` at (41.5, 43), `Minimize-button` at (68, 43). A tree then selected SpringBoard; `launch` brought back the same process in the same window at (0, 0) |
| `back` after a push, in that window | `went-back`, `screenChanged: true`, target at the window's centre (187.5, 243) |
| `window close` (CLI) | `accepted`, 3 hit tests, the pill at (41.5, 43); `launch` gave a new process, again in a window at (0, 0) |
| `window_control zoom` (MCP) | `accepted`, 3 hit tests, `Zoom-button` at (103.5, 43); a tree then showed the probe filling the screen (root 756 × 1158, no window) |

**An Apple Watch**, Watch Settings (`com.apple.NanoSettings`), launched with `launch --relaunch`. The first `back` at its root was refused: the container hit at the screen's centre answered another process, Carousel, watchOS's host of the app on the screen, while `hit` at the same point answered Settings' own row (`SMART_STACK_ID`). The command was changed the same day: when another process answers the container hit, an element hit at the same point is tried and its element is taken when it is the application's (`target.found: element hit test at the centre`). After the change:

| Case | Observed |
| --- | --- |
| Settings' root | Failed: "Nothing went back" (escape sent to the row from the element hit, answered `false`) |
| `press --label Notifications`, then `back` | `went-back`, `screenChanged: true`; the tree then showed Settings' root. The target came from the container hit, which on the pushed page answered Settings itself |
| Notifications and Smart Stack, two rounds each | 4 of 4 `went-back`, back at the root each time |

`press --label General` was refused before `back` was tried: the row's centre was below the display ("target centre is outside the primary display"), so Notifications and Smart Stack were used.

## A split view pane under the status bar's corner on the iPhone Duo simulator, 2026-12-03

The investigation of the iPhone Duo's refused split view pane ([device record](iphone.md#back-on-the-iphone-duo-and-the-iphone-17-pro-max-2026-12-03)). `manzanero-research-duo` (iPhone Duo, iOS 27.2), booted and unfolded for it and shut down after; the probe's [back screen](../internals/probe-app.md#back-probe).

**Making a split view.** On the Home Screen (whose tree this simulator does not give, so points were read from screenshots), a long press on the probe's icon opened its menu: Edit Home Screen, Remove App and **Open in Split View**. A tap on that item put the probe in the left pane and the Home Screen in the right, where a tap on Safari in the dock filled it. The app opened first takes the left pane: Safari's own menu (Open in Split View above New Tab and the others), then the probe's icon, gave the device's layout, Safari left and the probe right, 469 × 669 at (482, 0) on the 951 × 669 interface.

**What the tool read.** A `tree` without `--pid` read Safari, which the simulator named frontmost; its root reported 669 × 951 (the display, unrotated) and its windows 469 × 669. The probe's root, read with `--pid`, reported 669 × 469 (the pane, unrotated) and its two windows 469 × 669 in interface points, in UIKit and in SwiftUI alike. The window sizes the measurement compares with were right; a turned window was not the cause. `--pid` on the pane was refused at `stage=select-process`, because a simulator outside the iPad family does not place windows; SpringBoard's card route, forced on for a check, failed with error 8.

**The fault.** With `MANZANERO_WINDOW_PLACE=hits` turned on for this simulator, the measurement read exactly what the device had: 392.8 × 666.9 at (482.9, 1.0) and 467.0 × 563.1 at (482.9, 105.0), and placed nothing, at the SwiftUI root too. A log of its 131 hits showed why. The status bar is a block over the inner display's top-right corner (time over Wi‑Fi), answered by another process from x 875.7, down to y 105, and not to the screen's edge: a hit at x 948.4 answered the probe again. On the row 48 points below the region's top the right edge was found at 875.6, a 392.7-point row; on the row 96 down the same two edges were confirmed, and the rule that ends the side search when two rows read the same sides stopped there, before the rows at 144 and 192, which cross the pane whole.

**The change.** That rule no longer applies to a region whose top is within 40 points of the screen's top (`WindowPlace.hiddenTopBand`), where the status bar can cut the first rows alike (`WindowPlace.region`, test `aPaneUnderTheStatusBarsCornerIsPlaced`). `MANZANERO_WINDOW_PLACE=hits` now also turns placing on for a simulator outside the iPad family, and a window placed that way says `source: hit-tests`.

| After the change, the probe in the right pane, `--pid`, `MANZANERO_WINDOW_PLACE=hits` | UIKit | SwiftUI |
| --- | --- | --- |
| `tree --pid` | Placed 469 × 669 at (482, 0) | The same, in 79 hits |
| `back` at the root | Failed: "Nothing went back", from the window's centre | The same |
| Pushed screen, sheet | `went-back`, `screenChanged: true`, `selection: explicit-pid-placed-window`; states `popped`, `sheet-dismissed` | The same |
| Alert | Refused with "Probe alert"; `press --label Cancel --trait button --pid` gave `alert-cancel` | The same |

**The iPad simulator, for agreement** (`manzanero-research-ipad`, booted for it and shut down after): the probe's UIKit window dragged to the top-left, 385 × 519 at (0, 0) by SpringBoard's card. By hits it read 385.0 × 443.9 at (0, 75) and was not placed: the window's top 75 points (status bar and window controls) answer another process, and the simulator's hits route has no reader of the application's elements, which a device uses for a hidden top. The changed rule does not act there (the region starts 75 points down), so this was so before it too. The window was zoomed back to full screen by `window zoom` afterwards.


## Tiling an iPad window, and a full-screen app into split view on the iPhone Duo simulator, 2026-12-03

Asked: the gesture that takes an iPhone Duo's full-screen app into split view, and the same on iPad simulators. Xcode 27, iOS 27.2 runtimes; `manzanero-research-duo` (unfolded, inner display 951 × 669, `rot90`) and `manzanero-research-ipad` (booted for it and shut down after). Every result below was read from a `screenshot`, captured during the gesture where it says "during".

**The Duo simulator, a full-screen app.** No touch sequence from the tool took the app into split view:

| Sent | App | What happened |
| --- | --- | --- |
| Down from the top centre (0.5, 0.006), held 900 ms, then to the left | Probe, `-ProbeBack swiftui` | Nothing, during or after (the probe keeps the screen edges for itself) |
| Up from the home indicator, held, then to the left; a quick swipe up from y 0.9995 | Probe | Nothing; a slow hold scrolled the probe's list |
| Down from the top centre (0.5, 0.003) to 0.2, then to the left | Settings | During: the cover sheet coming down over the app. After the lift: Settings, unchanged |
| Up from the bottom edge (0.5, 0.999) to 0.8, then to the left | Settings | During: Settings' list scrolled. After: Settings |
| Held 700 ms at (0.6, 0.035), just under the top edge, then dragged to the left edge | Settings | Nothing |

A full-screen app on the Duo shows no window controls: hits at 41.5 points in, 0.03 to 0.07 down, answered Settings' own sidebar. SpringBoard's binary in the Duo runtime names the move from a full-screen app into split view with the Home gesture (`SBButterflyHomeGestureToZoomDownWindowingModifier`, `butterflyDropZone…` settings; "Butterfly" is the Duo's windowing there), and SpringBoard has tile commands (`_handleTileLeftCommand:`), which iPadOS's keyboard shortcuts (Globe‑Control‑arrow) reach. A trial build that sent the Globe key on Apple's top-case page (0xFF, usage 3) in the keyboard schedule, not committed, gave nothing for Globe‑Control‑Left nor for Globe‑H (Home on iPadOS): the key does not reach the simulator by that route, or is not taken from it. Split view on the Duo simulator is therefore started from the Home Screen, as recorded in the previous section.

**The iPad simulator, Settings.** Full screen in Windowed Apps, `window zoom` was refused ("not in a window: it fills the screen"); a drag of the resize corner from (0.965, 0.975) to (0.7, 0.7) made a window, 375 × 646 at (124, 199) after it was moved. Then:

- A flick of the top bar from x 0.6 to 0.08 in 200 ms moved the window off the left edge; it was not tiled. A slow drag brought it back.
- A `tap` on the pill opened the controls (`hit` at 103.5 points in answered `Zoom-button`), and `long-press` there for 1.2 s opened a menu: Move & Resize (four icons), Fill & Arrange (four icons) and Enter Slide Over. A `hit` on the first Move & Resize icon answered label `Left`, in SpringBoard's process.
- A `tap` there: 1.5 s and 3.5 s later the window was pushed off the left edge, a strip of it at the edge and the Home Screen in front. A `tap` on the strip brought it back as the left half: `tree` placed it at 375 × 1035, (−1, 0), from SpringBoard's card.
- `window zoom` made it full screen again (`window-controls:com.apple.Preferences`, then `Zoom-button`), and Settings showed its menu bar (File, Edit, View, Window, Help) at the top.

## `window left`, `right`, `top` and `bottom` on an iPad simulator, 2026-12-03

The human owner approved a tiling option for `window` and asked for an accessibility route first. `manzanero-research-ipad` (iOS 27.2), booted for it and shut down after; Apple's Settings and Files apps.

**Apple's description of the iPhone Duo's split view.** Apple's tech talk "Design for iPhone Duo" (2:43 to 2:52) says the Duo's way to run two apps side by side "is built on the iPhone home gesture … Just drag an app to the side to create a split view", which agrees with SpringBoard's code in the previous section: the gesture is the Home gesture, which the tool's touches do not reach.

**The route, read on the Mac, nothing sent.** A local program loaded `AccessibilityPlatformTranslation` and replaced `-[AXPTranslator sendTranslatorRequest:]` with a function that prints the request and answers it itself. `-[AXPMacPlatformElement accessibilityPerformShowMenu]` read attribute 12 (twice, then once when given an answer) and attribute 1, and sent no action, with empty answers and with the Zoom button's real ones; the Mac draws that menu itself. `accessibilityCustomActions` read attribute 13. Requests built with each action number from 0 to 30 described themselves by name: 13 is `AXPActionShowContextMenu` (the others are in the [protocol notes](../internals/accessibility-protocol.md)). The simulator's own translator has the same name in its shared cache.

**On the simulator, by a temporary hook in `window`, not committed.** On Settings' `Zoom-button`, attribute 1 is the activation point (294.5, 225), attribute 12 an integer and attribute 13 (custom actions) empty. Action 13 answered `true` and the tiling menu opened, as a touch hold opens it. A container hit inside the menu answered a `UIVisualEffectView` with no children, and SpringBoard's tree does not hold the menu; element hits over the menu answered, in SpringBoard's process, with labels and no identifiers: "Move & Resize" (184 × 14.5), Left, Right, Top and Bottom (53.5 × 51.5 each, side by side from x 204, 56.5 points under Zoom), "Fill & Arrange", Fill, Left and Right, Arrange thirds and Quarters (the same size, a row 79 points lower), Enter Slide Over (224 × 38), and "Dismiss context menu" over the window's frame. An accessibility press on Left gave what a tap had given: the window pushed off the left edge with the Home Screen in front. A tap on Files' icon then made a split view, Settings on the left half and Files on the right.

**The command**, after it was built, with Settings and Files in that split view:

| Command | Hit tests | Item pressed (label read back) | Result |
| --- | --- | --- | --- |
| `window right` (Settings in front, left half) | 15 | index 1, Right | Settings 375 × 1035 at (382, 0), under Files |
| `window left` (Files in front) | 18 | index 0, Left | Files on the left, Settings on the right, both whole |
| `window top` (Files) | 15 | index 2, Top | Files 756 × 574 at (0, 0) |
| `window bottom` (Files) | 15 | index 3, Bottom | Files 756 × 574 at (0, 584) |

`window zoom` then made Files full screen. `window zoom --pid <Settings>` while Settings was under full-screen Files ended with the snapshot time-budget error; after `launch` brought Settings forward in its window, `window zoom` without `--pid` named full-screen Files and was refused ("fills the screen"), as the foreground choice does with two windows, and `window zoom --pid <Settings>` made Settings full screen.

## Edge gestures with from-edge, 2026-12-04

The human owner asked to see the Duo's full-screen app go into split view, then corrected how laia-LLM started it ("you have to drag slow from bottom"), and chose to build an edge option for what works and to keep reading for the unfolded Duo. `manzanero-research-duo` (iOS 27.2, Xcode 27.2), folded and unfolded with `fold` and `unfold`; `manzanero-research-ipad` (iOS 27.2), booted for the landscape check and shut down after; Apple's Settings and Safari apps.

**The gesture, by a person in Device Hub.** A recording of the unfolded Duo while the human owner made the gesture in Device Hub (Xcode 27's simulator window; Simulator.app is no longer part of Xcode), read two frames a second: Settings full screen; a slow drag up from the bottom shrank it into a card over the wallpaper, with neighbouring cards at the sides; the card moved left and right while held; let go at the left, Settings took the left part of the inner display and the Home Screen the right part; a second drag swapped the sides, and a last one brought Settings back to full screen.

**The tool's drags before the option.** On the unfolded Duo, a one-contact `gesture` from y 0.999 up to 0.75 over 3 s, held 1 s, then left to x 0.15 over 3 s and held 1.5 s, scrolled Settings' About page; so did a `drag` from y 0.999 to 0.7 over 3 s. A first try of the `gesture` with 530 frames was refused before anything was sent (at most 512).

**How Device Hub marks an edge, read on the Mac, nothing sent.** Device Hub links DeviceKit (Xcode's `SharedFrameworks`). DeviceKit's `DigitizerState.detectEdge(location:frame:outsideFramebufferInsets:insideFramebufferInsets:locationIsInFramebuffer:framebufferRect:)` compares the point with the framebuffer's sides and returns a `CoreDevice.DigitizerEdge`, kept for the touch as `initialEdge` and passed to `HIDDigitizer.send(pointOne:pointTwo:eventType:edge:target:)`. The enum lives in CoreDeviceUtilities: its exported enum-case constants hold none 0, top 1, left 2, bottom 3, right 4, and its `rawValue` getter returns the case's tag, so the event's `edge` field is that number. The Indigo digitizer event this tool sends for one and two contacts has had that field all along, set to 0.

**Folded, with the field set by a temporary switch.** On the outer display (`rot0`), a `drag` from y 0.999 to 0.6 over 2 s with `edge` 3 shrank Settings into a card as it moved, and left the app switcher open with Safari's and Settings' cards when lifted. Without the field the same drag scrolls the app.

**Unfolded.** On `LCD-1` the tool's touch goes as Universal HID complete-state reports to the display's own touchscreen (`route: universal-hid`), because Indigo events never reach that display ([iPhone Duo](../guides/iphone-duo.md#the-inner-display-unfolded)); the drags with `edge` 2, 3 and 4 in the Indigo event therefore sent no edge, and scrolled Settings. UniversalHID's `DigitizerReport` has per-contact flags after the five contacts, five bits each (read from `setContactSwipePending` and the setters after it): swipe pending at bit 424 for contact 0, swipe locked 429, swipe up 434, swipe down 439, swipe left 444, swipe right 449. With the bridge's report check relaxed by a temporary switch, a `drag` from y 0.999 to 0.6 over 2 s with each of up, down, left and right set while the contact was down scrolled Settings, and with pending and each direction, and pending alone, nothing visible happened; no app switcher in any of the nine. The flags were a guess at how the edge is carried there, so they were not pursued further. Device Hub imports `UniversalHIDService.createService(descriptor:)`, `send(report:to:)` and `resetGestureState(service:)`, UniversalHID's `DigitizerFilter` and IOHID's digitizer event constructors, which is where the inner display's route is to be read next. The temporary switches were removed.

**The option, as built.**

| Run | Display | `digitizerEdge` | Result |
| --- | --- | --- | --- |
| `drag 0.5 1 0.5 0.6 2 --from-edge bottom`, unfolded | `LCD-1` | — | refused, `unsupported-operation`, nothing sent |
| the same, folded, Settings in front | `LCD`, `rot0` | 3 | Settings shrank into a card; app switcher open when lifted |
| `swipe 0.5 1 0.5 0.5 0.25 --from-edge bottom`, folded | `LCD`, `rot0` | 3 | Home Screen |
| the same swipe on the iPad in `landscape-left`, Settings full screen | `rot270` | 2 | Home Screen |
| the same swipe without `--from-edge`, Settings relaunched (it opened in a window) | `rot270` | — | Settings stayed |

On the folded Duo Safari stayed portrait after `rotate landscape-left`, so a turned interface was run on the iPad only; `rot90` and `rot180` are covered by unit tests of the native-edge choice, not by a run.

## Edge gestures on the iPhone Duo's inner display, 2026-12-04

The continuation the human owner chose ("3"): how Device Hub marks an edge touch on the unfolded Duo's `LCD-1`. `manzanero-research-duo` (iOS 27.2, Xcode 27.2), unfolded with Settings in front, folded once and unfolded again with `fold` and `unfold`; Apple's Settings app.

**A debugger is refused.** With the human owner's word, laia-LLM tried to attach `lldb` to Device Hub to record what it sends while the human owner made the gesture; `task_for_pid` failed (`(os/kern) failure`) with Developer Mode on: Device Hub is Apple-signed without `get-task-allow`, which System Integrity Protection keeps from a debugger. Nothing was attached.

**Read on the Mac instead, nothing sent.** DeviceKit is stripped, so its import stubs were matched to the symbols bound in its `__auth_got` (`dyld_info -fixups`). `DigitizerState.TouchResult.digitizerEvent() -> UniversalHID.DigitizerEvent` builds an IOHID digitizer event and finger event whose event mask is range, touch and identity (and position), plus, when the touch's edge is not none, swipe locked and one direction: swipe down for top, swipe right for left, swipe up for bottom, swipe left for right. Both of its callers pass that event to UniversalHID's `DigitizerFilter.filterEvent`, which returns the reports to send. In the copy of UniversalHID inside CoreDevice (not stripped), `filterEvent` writes the finger event's mask bits into each contact's flags through `DigitizerReport.contactFlagsOffset(from:forIndex:)`: bit 13 (pending) at 424, 18 (locked) at 429, 24 (up) at 434, 25 (down) at 439, 26 (left) at 444, 27 (right) at 449 and 7 (cancel) at 454, for contact 0. So Device Hub sends locked plus the direction in every report of an edge touch, from the touch's first report, and never pending. The earlier tries had set the direction alone, pending, or locked only from the third report.

**Runs.** Before the option, with a temporary switch that set two report bits in every report (removed before the commit):

| Bits | Path | Result |
| --- | --- | --- |
| 429, 434 (locked, up) | `drag 0.5 0.999 0.5 0.55 1.5` | Settings stayed |
| 429, 444 (locked, left) | the same | app switcher, Safari's and Settings' cards |
| 429, 444 | `gesture`: up from y 0.998 to 0.6 in 1.2 s, held 0.5 s, left to x 0.08 in 1 s, held 1 s | split view: Settings in the left pane, the Home Screen in the right |

The interface is turned 90° on `LCD-1` (`displayRotationDegrees` 90), so its bottom edge is the native right edge and the swipe is native left: the direction is the native one, as the Indigo edge value is.

With the option as built (`digitizerEdge` 4 and `reportFlagBits` [429, 444] on `LCD-1`):

| Run | Display | Result |
| --- | --- | --- |
| `drag 0.5 0.995 0.5 0.55 1.5 --from-edge bottom` | `LCD-1` | app switcher |
| `swipe 0.5 0.995 0.5 0.6 0.15 --from-edge bottom` | `LCD-1` | Home Screen |
| `drag 0.5 0.995 0.12 0.5 2.5 --from-edge bottom`, a straight line up and aside | `LCD-1` | app switcher, not split view |
| the held `gesture` above with `--from-edge bottom` | `LCD-1` | split view, Settings left, Home Screen right |
| `gesture` up from y 0.998 to 0.6 in 1.2 s, held 0.5 s, `--from-edge bottom`, folded | `LCD`, `rot0`, `digitizerEdge` 3 | app switcher |

A drag of the divider (x 0.4995) to the right edge brought Settings back to full screen between runs, and a tap on Settings' card left the app switcher. The simulator was left unfolded with Settings in front.

## A window past the screen's side edge placed, and window zoom on an unplaced window, 2026-12-04

`manzanero-research-ipad` (iPad mini (A20 Pro), iOS 27.2, runtime 24B8117), Xcode 27.2 (27B52), macOS 27.2.1, manzanero built from `main` with the two changes the human owner chose that day ([decisions](../decisions.md#owner-decisions-2026-12-04)). The interface is 756 × 1158 points, portrait, Windowed Apps as found. laia-LLM booted the simulator for this run and shut it down at the end. Settings and Files were the apps; the probe was not installed. Each place was read twice, from SpringBoard's card (the default on an iPad simulator) and by hit tests (`MANZANERO_WINDOW_PLACE=hits`), with `tree --pid`.

**Before the change.** Settings, made a 409 × 572 window by a corner drag, was tiled with `window left`. The card put it at (−1, 0), 375 × 1035: half of 756 points less the gap is narrower than the 375 points iPadOS keeps a window, so the tile runs a point past the left edge, as it runs 4.1 points past on the iPad mini ([record](iphone.md#window-tiles-and-back-in-swiftui-on-the-ipad-mini-2026-12-04)). The hit tests read 374.0 × 947.9 at (0, 75) and placed nothing: the top 75 points and the bottom 12 answer another process, and the simulator's measurement read no elements to find the top from.

**After it.** The simulator's hit measurement reads the application's own elements, as a device's does, and a region that touches one side edge of the screen is taken for a window past that edge when one of those elements says so.

| Window (Settings, 375 points wide) | SpringBoard's card | Hit tests |
| --- | --- | --- |
| `window left` | (−1, 0), 375 × 1035 | the same |
| `window right` | (382, 0), 375 × 1035 | the same (382.25 before readings were rounded to half a point) |
| Dragged by its top bar past the left edge | (−127, 278), 375 × 488 | the same |
| Dragged past the right edge | (558, 288), 375 × 488 | the same |
| At (−1, 0) with Files' window over its right side from x 199 | (−1, 0) | Not placed: "read: 199.0 x 948.0 at (0.0, 75.0)" |

In the window at x −127 Settings' rows, 343 points wide, show only their right ends; the first version of the check wanted an element with both side edges on the screen and refused the window. It now takes one visible edge when the place it gives agrees with the window's visible side within 3 points, and an element with both edges visible decides alone. That is what refuses the last row: the region reads as a window 176 points past the left edge would, and Settings' own rows say the window is at x −1.

With the hit measurement, in the window at x 558, `press --id com.apple.settings.general.about --pid <Settings>` was accepted and opened About, and `window zoom` made the window full screen in 2 hit tests. `window left`, `right` and `left` again, each from the tile before, were accepted in 15 to 18 hit tests, and `window zoom` after them filled the screen (root 756 × 1158).

**A tile from a window far past the right edge.** `window left` on the window at x 558 opened the tiling menu, which the screen's edge cut after its third item, and failed with the row not found (3 of 4 items), nothing in the menu pressed. A tap on the wallpaper closed the menu. `window zoom` first is the way.

**`window zoom` on a window that is not placed.** Files with two windows (Command-N) is not placed by the card ("SpringBoard shows 2 cards for com.apple.DocumentsApp or differing frames for one"). With Files the foreground application, `window zoom` found its pill by hit tests along the top of the screen (37 hit tests in all), measured its centre at (240.6, 54.1) for a window at x 199, pressed it and `Zoom-button` at (302.6, 54.1), and the root read 756 × 1158 afterwards. The receipt says `applicationWindow.placed: false` with the reason and `controlsFoundBy: top-band-search`. `window minimize` on an unplaced window was refused with nothing sent.

Two limits seen:

- **A window that is not the one in front does not answer at its pill.** With Files' window over Settings', a hit at Settings' pill answered SpringBoard's card for Settings (`card:com.apple.Preferences:sceneID:…`), not `window-controls:com.apple.Preferences`, and `window zoom` on Settings found no pill and sent nothing.
- **`--pid` does not name an unplaced window's application.** `window zoom --pid <Files>` was refused at `select-process` while the simulator called Settings frontmost, by `--pid`'s rule that the window be placed; it ran once Files was the foreground application.

Files was left with two windows when it was closed.

## window zoom --pid on an unplaced window's application, 2026-12-05

`manzanero-research-ipad` (iPad mini (A20 Pro), iOS 27.2, runtime 24B8117), Xcode 27.2 (27B52), macOS 27.2.1, manzanero built from `main` with `--pid` accepted by `window zoom` for an application whose window is not placed (the human owner's word that day). laia-LLM booted the simulator for this run and shut it down at the end. Settings was tiled left and was the foreground application (`tree` without `--pid`); Files, with two windows, was not placed by the card ("SpringBoard shows 2 cards for com.apple.DocumentsApp or differing frames for one") and had a window in front.

| Command | Observed |
| --- | --- |
| `window minimize --pid <Files>` | Refused at `select-process`, nothing sent: "… is not an application whose window is placed on the screen" |
| `window zoom --pid <Files>`, Files' front window in the middle of the screen | Past the selection; no pill in the top band, nothing sent |
| The same after a drag of that window's top bar to the screen's top | `accepted` in 38 hit tests: `application.selection: explicit-pid-unplaced-window`, `foregroundPid` Settings', the pill pressed at (272.4, 54.1) and `Zoom-button` at (334.4, 54.1); Files' root read 756 × 1158 afterwards |

Before the change the first form of `window zoom --pid <Files>` was refused as `minimize` is ([record](#a-window-past-the-screens-side-edge-placed-and-window-zoom-on-an-unplaced-window-2026-12-04)). The second row is the top band's limit: a window lower on the screen is not found.

## The rest of Zoom's menu, a menu refused when the edge would cut it, and the hit measurement where the card gives no place, 2026-12-05

`manzanero-research-ipad` (iPad mini (A20 Pro), iOS 27.2, runtime 24B8117, 756 × 1158 points in portrait) and `manzanero-research-duo` (iPhone Duo, the same runtime), Xcode 27.2 (27B52), macOS 27.2.1, manzanero built from `main` with the human owner's decisions of that day ("1,2,4. ok to recommended", "5. do all tiles"). laia-LLM booted each simulator for this run and shut it down at the end; the probe was installed on the Duo simulator by `build-run` and uninstalled afterwards. Apps: Settings, Files and Safari.

**The menu, measured.** With a Settings window at (188, 264), Zoom's menu opened by the show-context-menu action is a panel 224 points wide starting 8 points right of the window's left edge. Its two rows hold four items of 53.5 × 51.5 points each, from 13 to 227 points right of the window's left edge: Move & Resize (Left, Right, Top, Bottom) and, 79 points lower, Fill & Arrange (Fill, Left and Right, Arrange thirds, Quarters). One wide item, 224 × 38 points, is 9 points under the lower row: Enter Slide Over. The menu does not move to stay on the screen.

| Command | Observed |
| --- | --- |
| `window fill` on a Settings window | `accepted`, 16 hit tests, item label "Fill"; Settings' root read 756 × 1158 afterwards: full screen, not a window |
| `window halves` on the only window | `accepted`, 16 hit tests, "Left and Right"; the window moved aside and the Home Screen showed to choose the other app; after a tap on Files, Settings read 375 × 1035 at (−1, 0) and Files 375 × 1035 at (382, 0) |
| `window thirds` with Settings, Files and Safari open | `accepted`, 15 hit tests, "Arrange thirds"; three windows 375 points wide overlapped on the 756-point screen, Settings in front at (−65, 0), its controls past the screen's left edge |
| `window quarters --pid <Settings>`, Settings a window over a full-screen Files | `accepted`, 15 hit tests, "Quarters"; Settings 375 × 574 at (−1, 0), Files 375 × 574 at (382, 584), Safari 375 × 574 at (−1, 584), each placed by its card |
| `window slide-over --pid <Settings>` | `accepted`, 17 hit tests, "Enter Slide Over"; Settings read 375 × 1094 at (361, 44) |
| `window slide-over --pid <Settings>` again | `accepted`, 19 hit tests, the same item now labelled "Exit Slide Over"; Settings back at 375 × 574 at (−1, 0) |
| `window left`, `thirds` and `slide-over` on a Settings window dragged to x 544 | Each refused with nothing sent: "its rows of items would span x 557.0 to 771.0 on a screen 756.0 points wide"; `window zoom --pid` right after it was accepted |
| `window quarters` on the Settings window at (−65, 0) | Refused with nothing sent (the controls' column is at x −23.5); the refusal was reworded afterwards to say the controls are past the screen's edge |
| `window zoom --pid` on Settings, Files and Safari afterwards | Each full screen again |

**After `thirds` the card route gave no place.** A container hit at every corner of the screen answered an application, or was refused, so SpringBoard's tree was not reached; before the change of that day a `tree` of any of the three failed outright at `stage=snapshot` with error 8. With the hit measurement as the fallback, and no environment switch, the same `tree` placed Settings at 375 × 1158 at (−65, 0) with `source: hit-tests`, and marked Files and Safari, both partly covered, `placed: false` with both reasons ("no corner of the screen answered SpringBoard …; by hit tests: … (read: 190.7 x 1158.0 at (565.3, 0.0)); another window may cover part of it").

**The iPhone Duo simulator, without `MANZANERO_WINDOW_PLACE=hits`.** Unfolded, with Settings full screen, `tree` read as before (root 669 × 951, no `applicationWindows`). The held `gesture --from-edge bottom` put Settings in the left pane; Safari, then the probe, took the right one. `tree --pid <probe>` placed the probe's pane 469 × 669 at (482, 0) with `source: hit-tests`, and `press --id probe.text.field --pid <probe>` was `accepted` with `application.selection: explicit-pid-placed-window`.

**Found on the same run, and not changed:** Settings and Safari in a pane report a root of the display's size (669 × 951) with windows of 469 × 669 under it, as the record of 2026-12-03 says of Safari. The tool tells a window from the root's size, so it reads those two as full screen and lists no `applicationWindows` for them; the probe, whose root is the pane's size, is placed.

**Not run live:** `window zoom` finding an unplaced window's controls from the application's own elements, below the top band. No window on the simulator was both unplaced and in front that day (a second Safari window did not open by Command-N), so that route is held by its unit test only.

## A pane under a root of the display's size placed, 2026-12-05

`manzanero-research-duo` (iPhone Duo, iOS 27.2, runtime 24B8117), Xcode 27.2 (27B52), macOS 27.2.1, manzanero built from `main` with the change of that day. laia-LLM booted the simulator for this run and shut it down at the end. Apps: Settings and Safari.

Unfolded, the held `gesture --from-edge bottom` put Settings in the left pane, and a tap on Safari's icon in the dock put Safari in the right one.

| Step | Before the change | After it |
| --- | --- | --- |
| `tree --pid <Settings>`, left pane | Root 669 × 951, two windows of 469 × 669 at (0, 0) under it, no `applicationWindows` | `applicationWindows`: placed, 469 × 669 at (0, 0), `source: hit-tests`; the root's frame is the pane's |
| `tree --pid <Safari>`, right pane | Not read on this run; read as full screen on 2026-12-03 and earlier on 2026-12-05 | Placed, 469 × 669 at (482, 0), `source: hit-tests`; `TabOverviewButton` at (879, 587), where the screenshot draws it |
| `press --id TabOverviewButton --pid <Safari>` | Not run | `accepted`, `application.selection: explicit-pid-placed-window`; the tree after it listed the tab overview (Search, Done, Start Page) |
| `tree`, Settings alone and full screen | Root 669 × 951, one window of 951 × 669, no `applicationWindows`, 1.7 s | The same, 1.3 s: a full-screen application whose windows are the display's size is not measured |

A full-screen application with a window of its own smaller than the display at the origin was not found on the simulator; a unit test holds that it is measured once, read as the display's and reported as no window.

**Not run:** an iPad simulator, whose route is unchanged for a root that is not the display's size; a pane with the software keyboard up; a device, whose session still tells a window from its root alone.

## window zoom from the application's own elements, and two stacked windows no longer placed as one, 2026-12-05

`manzanero-research-ipad` (iPad mini (A20 Pro), iOS 27.2, runtime 24B8117, 756 × 1158 points in portrait), Xcode 27.2 (27B52), macOS 27.2.1, manzanero built from `main`. laia-LLM booted the simulator for this run and shut it down at the end. App: Files, which the earlier runs had left with several windows; a corner drag made its full-screen window a window of 375 × 486 at (191, 279), and Command-N opened a second one of the same size in front of it, 55 points lower.

**Found first: the two windows were placed as one.** SpringBoard showed three cards for Files, so the window was measured by hit tests, which read one region of 374.9 × 540.9 at (191, 281.1), the two windows together. A region taller than a window of its width was taken for that window at the region's top, so `tree` said `placed: true`, 375 × 486 at (191, 281), `source: hit-tests`: the back window's place. A hit at (232.5, 313) answered SpringBoard's card for the back window (192.5, 281, 371.9 × 482), and a hit at (232.5, 369) the front window's `window-controls:com.apple.DocumentsApp` at (212, 357), which puts the front window at y 336. Every frame of the front window's elements was therefore 55 points too high in the tree.

**The change.** In a region taller than the window and below the screen's top band, the application's own elements are asked by plain hit tests down two columns of the region; an element whose top edge is found, with its bottom edge its own height below, reads the window's top, and a reading more than 3 points from the region's top means the region is not one window: nothing is placed.

| Command | Observed after the change |
| --- | --- |
| `tree`, the two Files windows stacked | `placed: false`: "SpringBoard shows 3 cards for com.apple.DocumentsApp or differing frames for one; by hit tests: hit tests found no region of the application with the size of one of its windows (read: 374.9 x 540.9 at (191.0, 281.1)); another window may cover part of it" |
| `window zoom` on them | `accepted` in 45 hit tests, `applicationWindow.placed: false`, `controlsFoundBy: element-origin`: the pill pressed at (232.5, 368) and `Zoom-button` at (294.5, 368), the front window's; Files' root read 756 × 1158 afterwards and the screenshot showed it full screen |
| `tree`, one Files window at (191, 279), before and after its search field brought the keyboard up | `placed: true`, 375 × 486 at (191, 279), `source: hit-tests`, both times |
| `tree --pid <Settings>`, a Settings window at the same place, by the card and with `MANZANERO_WINDOW_PLACE=hits` | 375 × 486 at (191, 279) both ways |

**Also seen, unchanged:** with Settings' window alone on the screen the simulator still named Files frontmost, and a `tree` without `--pid` failed at `stage=snapshot` until Files was launched again; Settings' own tree then came back only to depth 10 once, and `back --pid` refused to resolve in it.

**Not run:** a window whose own keyboard reaches it from below (the simulator's keyboard stayed 50 points under the window), which a unit test holds; a device.

## A window with its keyboard over its lower part, and a back window showing under the front one, 2026-12-06

`manzanero-research-ipad` (iPad mini (A20 Pro), iOS 27.2, runtime 24B8117), Xcode 27.2 (27B52), macOS 27.2.1, manzanero built from `main` with the check of 2026-12-05 for two stacked windows. laia-LLM booted the simulator for this run and shut it down at the end. App: Files. Its one window on the screen, 375 × 486, was dragged by its top bar to (191, 375), and a tap in its search field brought the keyboard up from y 818, over the window's last 43 points.

**The check of the day before refused that window.** By hit tests (`MANZANERO_WINDOW_PLACE=hits`) the region read 374.9 × 783.0 at (191, 375), the window and the keyboard under it, and `tree` said `placed: false`, where SpringBoard's card gave 375 × 486 at (191, 375). The element that disagreed was a key: 150.7 × 49 with a frame at y 824, found on the screen at y 824. The keyboard's keys answer as the application's own elements with frames in screen points, so the key read a window top of 0. Such an element is now passed over.

**A second arrangement was still placed as one.** Command-N opened a second window, made 375 × 486 at (191, 279) by a corner drag, over the first one at (191, 375): the back window showed 53 points of its tab bar between the front window and the keyboard. `tree` placed the application at (191, 279), right for the front window and 96 points off for the back one's elements, because no element of the strip had both its edges showing. An element of the application under the window that is not a key is now another window's, and nothing is placed.

| Command | Observed after both changes |
| --- | --- |
| `tree`, one window at (191, 375) with the keyboard over its lower part, by the card and with `MANZANERO_WINDOW_PLACE=hits` | 375 × 486 at (191, 375) and at (191, 374) on a second run, the same both ways each time |
| `tree`, the front window at (191, 279) over the back one at (191, 375), keyboard up | `placed: false`: "SpringBoard shows 2 cards for com.apple.DocumentsApp or differing frames for one; by hit tests: … (read: 374.9 x 879.1 at (191.0, 278.9); 756.0 x 340.0 at (0.0, 818.0)); another window may cover part of it" |
| `window zoom` on them | `accepted` in 23 hit tests, `controlsFoundBy: element-origin`; the front window filled the screen |

Command-W then closed the full-screen window and left the first one, with its keyboard, as the table's first row reads it.

**Not run:** a device, where whether a keyboard's keys answer as the application's elements is unseen.

## A hit test at window controls past the screen's edge answers nothing, 2026-12-06

The same simulator and build, booted by laia-LLM for this and shut down afterwards. A Files window of 375 × 486 was dragged by its top bar to (−89, 374) (SpringBoard's card), so its controls, 41.5 points in from its left edge, were at x −47.5. `window zoom` refused it with nothing sent ("The controls of com.apple.DocumentsApp's window at (-89.0, 374.0) are past the screen's side edge …").

With the command's on-screen guard taken out in a build made for this question and not kept, element hit tests at (−47.5, 406), (−47.5, 417), (−47.5, 428) and (−47.5, 439) each answered no element. The controls answer only where they are drawn on the screen, and they are in no tree, so accessibility alone does not reach the controls of a window past the left edge. The window was dragged back to (191, 374) afterwards.

## A pane's measurement counted, and a remembered place confirmed, on the iPhone Duo simulator (2026-12-08)

`manzanero-research-duo` (iOS 27.2), booted by laia-LLM for this and shut down afterwards, unfolded, with the probe's back screen (`-ProbeBack uikit -ProbeSystemEdges YES`) put into the right split view pane by the held `gesture --from-edge bottom` drawn to the right. The question came from the iPhone Duo, where one `back --pid` in such a pane had taken 86 s ([record](iphone-duo.md#back-full-screen-a-split-view-made-by-the-edge-gesture-and-a-pane-too-slow-to-work-in-2026-12-07-and-08)).

**Counted, in a build with a counter that was not kept.** `tree --pid`, `back --pid` and `press --id probe.back.push --pid` each measured the pane once, with 79 container hit tests and no element hit test, and placed it at 469 × 669 at (482, 0). So every command paid the whole measurement again.

**With the place remembered.** The first `tree --pid <probe>` measured as before (`source: hit-tests`, 1.37 s) and the second said `confirmed: true` with the same frame (0.64 s). The entry it kept held the region read, 482.9 to 950.0 across and 1.0 to 668.1 down, the column 534.9 and the row 145.0: no edge was on the screen's, so the confirmation is 9 hits against 79. After it, in the same pane: `back --pid` at the root answered "Nothing went back"; `press --id probe.back.push --pid` was `accepted`; `back --pid` was `went-back` with `screenChanged: true`.

**Not seen here:** a window that moved between two commands (the tests script it: a window a point aside, two points down, in the other half, covered, and one with the keyboard come up under it are each measured again), and the time on a device, which is what the change is for.


## Xcode 27.3 release candidate: the CI tasks and iOS 27.3 simulators, 2026-12-09

Xcode 27.3 (27C47, Swift 6.4.4), a release candidate, on macOS 27.2.1, manzanero 0.3.0 built from `main` with no source change. The human owner asked for the tool to support and use it; this Mac's untracked pin (`DEVELOPER_DIR` in `.env.local`) was moved from Xcode 27.2 to it. laia-LLM booted each simulator for this run and shut it down at the end, and created two on the new iOS 27.3 runtime (24C64): `manzanero-research-phone-27-3` (iPhone 17) and `manzanero-research-duo-27-3` (iPhone Duo).

| Check | Observed |
| --- | --- |
| `mise tasks validate`, `build`, `check:hardened`, `test` | All passed: no warning, 1341 tests, 17 private-interface capabilities loaded under the hardened runtime; `doctor` reported Xcode 27.3 (27C47) |
| `check:hardened --simulator` on `manzanero-research-phone` (iOS 27.2, 24B8117) | Failed three times at the tree: "Foreground application AX process changed during observation", `stage=selection-recheck`. A tree 2 s after `launch --relaunch` of Settings failed and one 4 s after it read; the task's fixed 2 s pause was replaced with `launch --wait-front`, and it then passed twice (tree, tap, a two-second recording) |
| The same simulator, in Settings | `press --label General`, `wait --id`, `back` (`went-back`) and `swipe` as before |
| `manzanero-research-phone-27-3` (iOS 27.3), right after its first boot | `tree` and `press` refused with accessibility error 18 at `stage=select-process`, and `launch --wait-front` said `front-unknown`; about 20 s later `tree` and `hit` answered |
| The same, in Settings | `press` by label and by identifier, `wait --id`, `back` three times (`went-back`), `swipe`, `web pages` (`webinspectord-simulator`), and `check:hardened --simulator` passed |
| `manzanero-research-duo-27-3` (iOS 27.3), Home Screen | No tree: folded, 30 s after the first boot, error 18 at `stage=select-process`; unfolded, "the simulator returned no snapshot data for this application, at full depth and at depth 10 for 12.0 seconds", as on iOS 27.2 |
| The same, in Settings | `unfold` and `fold` (displays `LCD` and `LCD-1`; the tree's display 951 × 669 unfolded and 466 × 678 folded), a compact tree of 192 nodes, `press --label General` refused for five matches, `press --id` accepted, `back` unfolded and folded returned a result, `tap` dispatched |

Later the same day, at the human owner's request, the project's three simulators on iOS 27.2 (`manzanero-research-phone`, `-ipad` and `-duo`) were deleted, the two created here took the names `manzanero-research-phone` and `manzanero-research-duo`, and a new `manzanero-research-ipad` (iPad mini (A20 Pro)) was created on iOS 27.3 and not booted. The Apple TV and Apple Watch simulators stay on their 27.2 runtimes, the only ones installed. Records before this date that name those three simulators mean the ones on iOS 27.2.

The iPhone 13 mini ran under it later that day, with the probe built by it ([record](iphone.md#the-iphone-13-mini-under-xcode-273-release-candidate-2026-12-09)).

The Apple TV and Apple Watch simulators moved to their 27.3 runtimes the same evening ([record](#the-apple-tv-apple-watch-and-ipad-simulators-on-the-273-runtimes-2026-12-09)).

**Not run:** CI, whose workflows select Xcode 27.2 on the runner.

## The Apple TV, Apple Watch and iPad simulators on the 27.3 runtimes, 2026-12-09

Xcode 27.3 (27C47), macOS 27.2.1, manzanero 0.3.0 built from `main`. Once tvOS 27.3 (24K310) and watchOS 27.3 (24S308) were installed, laia-LLM deleted `manzanero-research-tv-4k` and `manzanero-research-watch-ultra` on their 27.2 runtimes and created them again under the same names on the new ones, booted each for this run and shut it down at the end. `manzanero-research-ipad` (iPad mini (A20 Pro), iOS 27.3, 756 x 1158 points) was booted for the first time, and a fourth iPad simulator was created, `manzanero-research-ipad-mini6` (iPad mini (6th generation), iOS 27.3), whose screen is the paired iPad mini's 744 x 1133 points, so that a side tile runs 4 points past the edge there as on the device.

| Simulator | Observed |
| --- | --- |
| `manzanero-research-tv-4k`, tvOS 27.3, in Settings | `launch --wait-front` in front; a compact tree of 186 nodes; `remote down --report-focus` named the focused row; `remote select` opened it and the next tree showed its screen; `remote menu`, `remote swipe-down` and a screenshot without an error |
| `manzanero-research-watch-ultra`, watchOS 27.3, in Settings | `launch --wait-front` in front; a compact tree of 25 nodes; `crown 100` dispatched; `press --label General` accepted; `back` `went-back`; `tap` and `button side` dispatched |
| `manzanero-research-ipad`, iOS 27.3 | Settings made a window by a corner drag, placed by SpringBoard's card at 375 x 492 at (191, 276); `window left` and `window zoom` accepted; the probe built with Xcode 27.3 and installed by `build-run` |
| `manzanero-research-ipad-mini6`, iOS 27.3 | The probe installed by `build-run`; its window and tiles as in the next section |

## A side tile with the keyboard under it placed, and what a tile costs, 2026-12-09

`manzanero-research-ipad-mini6` (744 x 1133 points) and `manzanero-research-ipad` (756 x 1158), both iOS 27.3 (24C64), Xcode 27.3 (27C47), macOS 27.2.1, manzanero built from `main`. The probe's SwiftUI form (`-ProbeSwiftUI YES`) in a window; each place read twice with `tree --pid`, from SpringBoard's card and by hit tests (`MANZANERO_WINDOW_PLACE=hits`). The simulator's keyboard was hidden and shown with `settings --hardware-keyboard on|off` and a press on the form's field. The fault was the iPad mini's of the same day ([record](iphone.md#the-ipad-mini-in-portrait-side-tiles-placed-the-rest-of-zooms-menu-and-a-keyboard-under-a-window-2026-12-09)); the 744-point simulator gave the device's own sentence.

**Before the change, by hit tests:**

| Arrangement | Observed |
| --- | --- |
| 744 points, left tile with the keyboard under it | Not placed: "read: 370.9 x 1133.0 at (0.0, 0.0); 744.0 x 340.0 at (0.0, 793.0)", the device's sentence; the card said 375 x 1010 at (-4, 0) |
| 744 points, left tile without the keyboard | Not placed: "read: 370.9 x 998.1 at (0.0, 0.0)". The simulator's tile is 1010 points tall and its last 12 answer another process, where the device's tile, 1064 points, read whole |
| 756 points, left tile with the keyboard | Placed at (0, 75), where the card said (-1, 0): a wrong place, not a refusal |
| 756 points, right tile with the keyboard | Not placed: "read: 374.0 x 1083.0 at (382.0, 75.0); 756.0 x 340.0 at (0.0, 818.0)" |

**Four causes, each with a unit test that fails without its fix:**

- With the keyboard up the application lists a window of the screen's width beside the tile's, and a cut region took the first window wider than itself, so an element's reading was compared with a place 373 points off the screen. A cut window is now the narrowest of the wider ones.
- The keyboard's keys answer as the application's own elements with frames in screen points, and one under a tile read the window's left edge as the screen's. Elements are now sampled only above the row where the application's area widens to the far side of the screen.
- A region taller than its window was given its own top unless it started within 40 points of the screen's; the 756-point simulator's tile starts 75 points down with its top at 0. The top is now read from an element within 80 points.
- The probe's form is 230 points at the top of a tile about 1000 points tall and lay between the six samples a column; the top and side readings now make a second pass four times finer when no element answered the first.

A fifth fault showed when a drag by a script undocked the keyboard over a window: the keyboard's region alone, as wide as the screen and short of it, was placed as a 744 x 1133 window at (0, -7) from a key's reading. A window of the display's size is no longer read from such a region when the application has a narrower window.

**After the change,** hits and card agreed in every arrangement: on 744 points the left tile at (-4, 0) and the right at (373, 0), 375 x 1010, with and without the keyboard (once the left tile with the keyboard read y 0.5 by hits); on 756 points the left tile at (-1, 0) and the right at (382, 0), 375 x 1035, with and without it, a free window at 375 x 492 at (191, 276), and the same window lower with the keyboard over its lower part at (191, 392). `slider --id probe.swiftui.slider --pid` by hits with the keyboard up was `reached` in a tile and in the lowered window, and `window zoom` by hits was accepted from each.

**What a tile costs.** Counted on the 744-point simulator by a temporary counter, not kept:

| Window | First `tree --pid` | The next one |
| --- | --- | --- |
| Free, 375 x 486 | 58 hit tests, place kept | 9, the remembered place confirmed |
| Left or right tile | 41 to 55 container hit tests and 59 element hit tests, place not kept | The same again; a `press` in the tile the same |

A tile's place is not remembered because its region is not the window's own height there (a rule of the place memory), so every command measures it from nothing, about 100 requests. At the 0.3 s a request costs on a device that is the 28 s a `tree --pid` took in the iPad mini's right tile. On a simulator the same read takes 0.4 to 1.3 s. The second pass was first made whenever the first gave no reading; it is made only when no element answered, so a window whose elements answer and do not agree costs what it did.

**Not run:** the device. Whether its tile's place is kept (its region read the tile's whole height) was not seen.

## Zoom's menu in landscape, and a tile beside another app, 2026-12-09

`manzanero-research-ipad-mini6` (iOS 27.3, 24C64) turned to landscape with `rotate landscape-left`, 1133 x 744 points, Xcode 27.3 (27C47), manzanero built from `main`. The probe's SwiftUI form in a window with Settings behind it; each place read by SpringBoard's card and by hit tests (`MANZANERO_WINDOW_PLACE=hits`).

| Command | Observed |
| --- | --- |
| `window fill` from a window of 375 x 486 at (379, 91) | Accepted, 16 hit tests, item "Fill"; the probe full screen |
| `window slide-over`, before the fix | Failed: "the wide item under its two rows (Enter Slide Over) was not found", and the menu stayed open. A hit on the item gave its live frame as 38 wide and 224 tall: in landscape the menu's live frames are in the panel's portrait points, and the item was looked for by width |
| `window slide-over`, after the fix | Accepted, 19 hit tests, item "Enter Slide Over": 375 x 680 at (738, 44), card and hits alike. Again: "Exit Slide Over", back at 457 x 486 at (338, 72) |
| `window halves` | Accepted, "Left and Right": card 561.5 x 744 at (0, 0); by hits not placed, "read: 544.5 x 711.9 at (0.0, 32.1)" |
| `window quarters` | Accepted, "Quarters": 561.5 x 486 at (0, 0), card and hits alike |
| `window thirds` | Accepted, "Arrange thirds": card 375 x 744 at (-2, 0); by hits not placed, "read: 354.1 x 744.0 at (0.0, 0.0)" |

**A tile beside another app is not placed by hit tests.** Between two tiled windows SpringBoard puts a divider, an element of its own (`splitview-handle`, "Split View Divider") that answers hits over the whole height of a strip from about 19 points inside the window's edge to about 20 points past it. The window's region therefore reads about 18 points narrower than the window, which matches none of its sizes. The card route places it, so a simulator is not affected; a device, which has only the hit tests, would refuse such a tile. With the quarters arrangement the window was placed, its row read above the divider's reach.

**Not run:** a device; a third app; the row above (left, right, top, bottom) in landscape, which goes the same way as `fill`.

## A side tile's place remembered, and a tile under a split view's divider placed, 2026-12-10

`manzanero-research-ipad-mini6` (iOS 27.3, 24C64, 744 x 1133 points), Xcode 27.3 (27C47), manzanero built from `main`; booted for this run and shut down after it. The probe's SwiftUI form and Settings; places read by SpringBoard's card and by hit tests (`MANZANERO_WINDOW_PLACE=hits`), hit tests counted by a temporary counter, not kept. Both changes are the human owner's decisions of the day ([decisions](../decisions.md#owner-decisions-2026-12-10)).

**A remembered side tile.** A place the region's edges do not give alone is kept with the elements whose edges gave its side and its top, and the next command asks the edges' hits and those elements' again.

| Window, in portrait | First read by hits | The next read, and a `press` |
| --- | --- | --- |
| Left tile, 375 x 1012.5 at (-4, 0) | 41 container hits, 59 element hits, one divider question; the card's place | 7 container hits and 6 element hits; the same place, `press` accepted |
| Right tile, at (373, 0) | 43, 59 and one | 7 and 6; the same place, `press` accepted |

**A tile beside another app, in landscape (1133 x 744).** One element hit two points outside a region that matches no window asks whether SpringBoard's divider (`splitview-handle`) is there; the window is then placed by an element of the application with both side edges showing, hidden no further than 24 points under a divider.

| Arrangement | By the card | By hit tests |
| --- | --- | --- |
| `window halves`: the probe | 561.5 x 744 at (0, 0) | The same; 52 container hits, 34 element hits and one divider question, then 7 and 6 |
| `window halves`: Settings | 561.5 x 744 at (572, 0) | The same; 55, 78 and one, then 8 and 6 |
| `window thirds`: the probe | 375 x 744 at (-2, 0), and at (0, 0) on a later run | The same each time |
| `window thirds`: Settings in the middle | 375 x 744 at (379, 0) | The same, with two divider questions answered yes |
| `window quarters`: the probe | 561.5 x 486 at (0, 0) | The same |

`press --id probe.swiftui.slider --pid` and `slider … 60 --pid` by hits in the half were `accepted` and `reached`.

**Not placed:** Settings in the middle tile while the probe's keyboard covered its lower part: "read: 375.0 x 316.0 at (379.0, 0.0)". Another application's keyboard over a window is a covered window, and it stays refused.

**Not run:** a device.

## A Home Screen tree read whole: the visibility attribute, 2026-12-10

Xcode 27.3 (27C47), macOS 27.2.1, manzanero built from `main` after 0.4.0. `manzanero-research-duo` and `manzanero-research-phone` (both iOS 27.3) were booted for this run, one after the other, and shut down after it. The human owner asked for the iPhone Duo simulator's empty Home Screen tree to be looked at now rather than on a later runtime.

**What takes SpringBoard past the budget.** Each snapshot request was timed with a temporary trace that was not kept.

| Request to SpringBoard, Duo folded, Home Screen | Answer |
| --- | --- |
| Full depth, the ten attributes the tool asks for | Empty after 3.0 s; every request for about 6 s after it empty at once |
| Depth 10, and depth 3, the same attributes | Empty after 3.0 s each |
| Full depth, one attribute alone: 2001, 2002, 2003, 2004, 5019, 2006, 5004, 3003 | 48 to 62 ms, 120 to 163 KB, each |
| Full depth, attribute 2025 (visibility) alone | Empty after 3.0 s |
| Full depth, all but 2025 | 90 ms, 213 KB: the whole tree |

Unfolded, the full-depth request was empty after 3.0 s too, and once SpringBoard had finished the abandoned snapshot (about 6 s) depth 10 answered in 2.4 s and depth 3 in 0.7 s; the 12-second retry was just long enough in two reads of three. SpringBoard's own log has a fault per element on those requests ("Invalid UIScreen coordinate space conversion", from one of the Duo's screens to the other; 48 in a folded request and 184 in an unfolded one), with and without an answer.

A live read of one element's visibility (attribute 32) took 0 to 11 ms for most elements and 20 to 56 ms for about 160 of 534, 157 of them not visible: 9.2 s for the unfolded Home Screen's 534 elements and 11.0 s for the folded one's 453. Twelve visible elements were under an ancestor that is not visible, so an ancestor's answer cannot stand for its descendants'.

**The change.** When a full-depth snapshot comes back empty, the session asks for the whole tree without attribute 2025, once a second while the answers come back empty at once, and reads each element's live visibility into it; an empty answer that took a second or more is the budget again, and only then is the tree asked for at depth 10 as before. A tree read this way says so in `liveVisibility` (`pids`, `reads`, `waitedMilliseconds`). Within one process the simulator's process is remembered, so a later step of a batch asks without the attribute at once.

| Run, Home Screen | Before (0.4.0) | With the change |
| --- | --- | --- |
| Duo folded, `tree` | No snapshot data, after 15 s | 453 nodes, whole, 43 visible; 22.7 and 23.4 s |
| Duo folded, `press --label Settings` | Failed | `accepted`, 36 s; Settings opened |
| Duo folded, a batch: `wait --label Settings`, `wait --label Wallet`, the press, `wait --id com.apple.settings.general --until present` | Failed | Completed in 62 s: the first wait 23.0 s with 8.1 s waited, the second 12.2 s with none |
| Duo unfolded, `tree` | No snapshot data in one read of three; depth 10 only in the others | Whole, 534 live reads, 18.9 s |
| `manzanero-research-phone`, `tree` | No snapshot data, after 15.7 s | 254 nodes, whole, 252 live reads; 16.9 and 17.1 s, 6.1 s of them waiting |
| `manzanero-research-phone`, `press --label Settings` | Failed after 14.4 s | `accepted`, 24.6 s; Settings' General row present |

**Not working, and not looked into.** On the Duo's unfolded Home Screen `wait --label Settings` timed out as not visible: the icon's live visibility is false, its frame is 86.667 × 68 at (516, 288.667), sides swapped as in the panel's portrait points, and the hit test at its centre answers the Photos icon. The tree is listed there, but an icon cannot be pressed by label.

**Cost.** The live reads are most of the time: a lookup on a Home Screen takes 17 to 36 s.

**Not run:** an iPad simulator's Home Screen, a tvOS or watchOS simulator, and a device, whose route is unchanged.

## Overlapping windows on the iPad mini-sized simulator: what a cut window's refusal costs, 2026-12-10

`manzanero-research-ipad-mini6` (iOS 27.3, 744 x 1133 points), Xcode 27.3 (27C47), manzanero built from `main` after 0.4.0; booted for this run and shut down after it. Files, Settings and the probe's SwiftUI form, each in a window, arranged with `window thirds` in portrait, as on the iPad mini on the same day. The requests were counted with a temporary counter that was not kept.

**Where the refusal's time went.** Files' window ran past the right edge, under the middle window on its left: the hits read "184.7 x 1133.0 at (559.3, 0.0)", as on the device. Its elements say the window is at x 436 (two different elements, each from its one edge that shows), which is not where a region at the right edge could be, so it is refused. Eight of the eleven elements sampled were one element, the application's background, and each was measured again by halving: 292 requests for the refusal by the card route and the hits route alike. The probe's window, under Files' on its left, took 114 to 122.

**The change.** A sample that answers an element already measured is passed over, and two elements that agree on a place the region cannot be at end the search: the window is refused at once.

| Read | Before | After |
| --- | --- | --- |
| Files, cut and covered, refused | 292 requests | 148 requests |
| The probe, covered, refused | 114 by hits, 122 by the card | The same |
| Settings, placed at (-67, 0) | 12 by hits, 18 by the card | The same |

In a test with the same shape, 222 element hits before and 102 after. On the iPad mini, at about 0.3 s a hit, the 91.9 s refusal should take about half; not run there.

**Not reproduced: a window under another application's in the same column.** The iPad mini's case is `window quarters` with three windows in portrait. Here the portrait arrangement stayed the thirds one with Settings' controls at x -25.5, where `window` is refused. The drag that freed the iPad mini's window, from 12 points below the window's top edge to the right and a little down, did not move it here, and quarters made in landscape (all three placed there) went back to thirds when the simulator was turned to portrait. Settings relaunched into the same window.

**Also seen.** Settings relaunched into the middle third in landscape was not placed, "read: 356.0 x 744.0 at (379.1, 0.0)", the strips of the two dividers off a 375-point window; the same with the measurement as committed before this change. On 2026-12-10 earlier the middle third was placed through the dividers; a Settings just relaunched may have had no element with both side edges showing.

**Not run:** a device.

## A middle third with no element wholly showing placed, and fewer requests for a cut window, 2026-12-11

`manzanero-research-ipad-mini6` (iOS 27.3, 744 x 1133 points), Xcode 27.3 (27C47), manzanero built from `main`; booted for this run and shut down after it. Files, Settings and the probe's SwiftUI form (`-ProbeSwiftUI YES`), each in a window, arranged by `window thirds` as on 2026-12-10. Places read by hit tests (`MANZANERO_WINDOW_PLACE=hits`) and by the card route, which here always fell through to hit tests: with three windows over the whole screen no corner answers SpringBoard. The requests were counted with a temporary trace that was not kept; a screenshot before each step.

**Settings relaunched into the middle third, in landscape (1133 x 744).** Reproduced: after `launch --relaunch` Settings' window was at x 383 by the screenshot and was not placed, "read: 357.9 x 744.0 at (400.1, 0.0)", by both routes, 226 requests. Both divider questions answered yes. Why: under a divider only an element with both side edges showing was taken (`readSide` with nothing expected), and Settings had none in the sampled columns. Its rows are 343 points wide at x 16, so their left edge (screen x 399) was under the left divider and only their right edge showed; its background shows neither edge; and its title (66.5 points wide) answered element hits over about 133 points, so its two edges were not its width apart and it was passed over, as it should be.

**The change.** Under a divider, two different elements with one edge showing that give the same place (to half a point) stand for one element with both edges showing; the window must still hold the region with no more hidden at a side than the divider reaches. One such element alone still places nothing, and elements that disagree place nothing.

| Read | Before | After |
| --- | --- | --- |
| Settings at x 383 (relaunched), by hits | Not placed, 226 requests | 375 x 744 at (383, 0), 103 requests, then confirmed from memory in 10 |
| Settings at x 379 (relaunched), by the card route | Not placed on 2026-12-10 | 375 x 744 at (379, 0), 105 requests; `press --label General --pid` `accepted`, General opened (screenshot) |

The window was at 379 after one relaunch and at 383 after another; each place read matched the screenshot.

**Fewer requests for one element.** An element that still answers half a point inside the region's edge has no edge inside the region, and one hit now says so where a halving search took nine or ten (the application's background, as wide as its window). A right edge found inside the region puts the left one a frame's width away; when that is at or past the region's left it is not searched for (a Settings row under the divider, 17 hits each).

| Read, in portrait after `thirds` | Before | After |
| --- | --- | --- |
| Files, cut past the right edge and covered on its left, refused ("184.7 x 1133.0 at (559.3, 0.0)") | 145 requests (66 container, 78 element, 1 divider question), both routes | 106 (66, 39, 1), both routes, the same refusal |
| The probe, covered, refused ("251.2 x 1129.1 at (308.1, 2.0)") | 114 to 122 on 2026-12-10 | 109 |
| Settings at (-67, 0) | Placed | Placed, confirmed from memory |

The container hits that find the region (66 for Files) were left as they are.

**A window under another application's in the same column (the iPad mini's quarters in portrait): not reproduced.** Portrait after `thirds` again kept Settings in front at x -67, where `window` is refused because the controls are past the edge, and quarters were not tried from there. `window top --pid` on Settings in landscape (accepted) put it over the top half with the probe's and Files' tiles under it. Files, the column's lower part showing, was read as a region of 373 x 257.9 at (760.1, 486.1); its top was read from its tab bar's button as 0 and it was placed at (758, 0), its window being at 760 by the earlier screenshot: no element gave its side (the tab buttons answer over each other's frames, and the background's and tab bar's left edges are the region's), so the window was centred and kept on the screen, 2 points from where it is. The probe's tile under Settings was not placed ("373.0 x 257.9 at (0.0, 486.1)"). Nothing read Files and Settings as one region.

**Not run:** a device; `window quarters` in portrait.

## The iPhone Duo simulator's Home Screen lists one display's icons, 2026-12-11

`manzanero-research-duo` (iOS 27.3), Xcode 27.3 (27C47), manzanero built from `main`. The simulator was booted for this run, rebooted once (to read the Home Screen again from a fresh boot, after the reads right after a fold kept failing) and shut down after it. Folded is `LCD-0`, the outer display; unfolded the interface is on `LCD-1`, the inner display (951 × 669 points, `rot90`).

**What SpringBoard lists.** Its Home Screen snapshot (under `SBHomeScreenWindow` › `SBHomeScreenView` › `SBIconContentView` › `SBFolderContainerView` › `SBRootFolderView` › `SBIconListModel`) holds the icon views of one display only, and the same element handles are listed folded and unfolded. In this boot it listed the inner display's icons:

| Read, Home Screen | Settings' icon in the tree | Result |
| --- | --- | --- |
| Unfolded | 68 × 86.667 at (729.667, 346), visible | `wait --label Settings` met in 22.6 s |
| Folded | The same element: 86.667 × 68 at (346, 153.333), visible false | `wait --label Settings` timed out, "present but not visible" |

Folded, that frame is the inner icon's in `LCD-1`'s native portrait points, and the outer screen's own Settings icon is not in the tree: `hit` at its drawn place answered another element, 68 × 86.667 at (288.667, 348.333), with `inApplicationTree` false.

The record of 2026-12-10 ([A Home Screen tree read whole](#a-home-screen-tree-read-whole-the-visibility-attribute-2026-12-10), "Not working, and not looked into") is the mirror case. Its unfolded frame, 86.667 × 68 at (516, 288.667), is the outer icon (68 × 86.667 at (288.667, 348.333)) under `LCD-1`'s quarter turn (x = 951 − y, y = x). So that boot listed the outer display's icons: folded worked and unfolded failed. SpringBoard logs "Invalid UIScreen coordinate space conversion" faults from one screen to the other on these requests (same record).

The element listed is on the display that is off, so its visibility false is SpringBoard's correct answer, and the element that could be pressed is not in the tree. The tool's guards stay as they are and no element is taken from a hit test: by the human owner's decision of 2026-12-11 this is recorded as SpringBoard's answer.

**Reads right after a fold.** Right after a `fold`, `tree` and `wait` often failed with "no snapshot data … at full depth and at depth 10", four times in a row for `wait` folded. Likely cause, not confirmed: the empty answers took a second or more, so the session took them for the budget (`budgetAnswer`, `SimulatorAccessibilitySession.swift`) and went on to depth 10 instead of asking without the visibility attribute. After the reboot, for about 8 minutes, eleven `tree` attempts failed with error 8, 17 or 18 at `AX tree stage=select-process`, or with no snapshot data, while a screenshot showed the Home Screen.

**Also seen.** Both unfolded `tree` reads reported SpringBoard as a placed window under `applicationWindows` (951 × 669 at (0, 0), `source: hit-tests`). It changes nothing, but a root of the screen's size is not expected there.

### What chooses the display: a second session the same day

The same simulator, booted again for this session (shut down at its start), rebooted once in it to read the Home Screen unfolded first after a fresh boot, and shut down after it. The hypothesis tested: SpringBoard lists the display the Home Screen was first laid out, or first read, on after the boot. A screenshot was taken before each read.

| Step, time after the boot | Read | Settings' icon in the tree |
| --- | --- | --- |
| Booted (the hinge read 0 degrees, closed, at once); `fold`; one `tree` at 36 s, then one a minute, seven in all, to 11 min | Folded, every `tree` refused: "no snapshot data … at full depth and at depth 10", about 25 s each | None read |
| `unfold`; `tree` at 11.5 min | Unfolded, whole, 538 live reads, 25 s | 86.667 × 68 at (516, 288.667), visible false: the outer display's icon, as on 2026-12-10 |
| Unfolded, `hit` at the drawn Settings icon (761.8, 376) | Another element `Settings`, 86.667 × 68 at (346, 153.333), visible, `inApplicationTree` false: the inner icon, in `LCD-1`'s native points | |
| `fold`; `tree`; `hit` at the outer Settings icon | Both refused, no snapshot data | None read |
| `unfold`, `reboot`: the hinge read 0 degrees, closed, again after it; `unfold` at once, before any read; `tree` 30 s after the reboot | Unfolded, whole, 23 s | 86.667 × 68 at (516, 288.667), visible false: the outer display's icon again |
| `fold`; `tree` | Refused, no snapshot data | None read |

So the display is not the one first read: in both boots the first tree that answered was read unfolded and still listed the outer display. Both boots of this session started folded (a `reboot` also left the hinge at 0 degrees), and both listed the outer display, so "the display the Home Screen was laid out on at the boot" still fits this session's two boots; it does not explain the earlier boot of the same day, which listed the inner display's icons, and how that boot started is not known. Still open.

**The refusals.** This session had no burst of `select-process` errors after a boot: every folded read, from 36 s to 11 min after the boot and after either fold, was refused with no snapshot data, and every unfolded read answered, at 11.5 min and at 30 s after a reboot. So the folded failure here did not wear off with time and was not only "right after a fold". In those refusals the session asked without the visibility attribute and then went to depth 10, which it does only when an empty answer took a second or more (`budgetAnswer`); whether the first request without the attribute waited for the abandoned snapshot, and so looked like the budget, was not timed.

## Folded Home Screen reads: the first request without the visibility attribute waits behind the abandoned snapshot, 2026-12-11

Xcode 27.3 (27C47), macOS 27.2.1, manzanero built from `main`. `manzanero-research-duo` (iOS 27.3) was booted for this run, to time the folded Home Screen reads that the sections above saw refused, and shut down after it. It booted folded (hinge 0 degrees, closed). Each snapshot request was timed with a temporary trace that was not kept.

**After the boot.** A `tree` 5 s after the boot was refused at `AX tree stage=select-process` with error 8, and one 20 s later with error 17. From 47 s after the boot on, every read reached SpringBoard.

**A folded `tree` before the change, request by request** (one read; the others in this section have the same shape):

| Request to SpringBoard, folded Home Screen | Took | Answer |
| --- | --- | --- |
| Full depth, with the visibility attribute (2025) | 3.01 s | Empty |
| Full depth without 2025, six times, a second apart | 1 to 3 ms each | Empty |
| Full depth without 2025, the seventh | 3.01 s | Empty: taken for the budget |
| Depth 10 with 2025, six times, a second apart | 2 to 4 ms each | Empty |
| Depth 10 with 2025 | 3.01 s | Empty |
| Depth 10 with 2025, three more | 2 to 3 ms each | Empty; refused at 12 s, "no snapshot data … at full depth and at depth 10", 25 s in all |

**What the request after the answers at once is waiting for.** Read with only requests without 2025 after the first one, a second apart:

| Sequence | Result |
| --- | --- |
| Without 2025 first, nothing before it | Whole in 0.32 s, 213 KB |
| With 2025 (3.0 s, empty), then without 2025, twice in two processes | Five answers empty at once; one empty after 3.01 s; five more at once; then whole in 0.19 and 0.17 s (18.4 s from the first request, both times) |
| With 2025 (3.0 s, empty), 12 s with no request, then without 2025 | Whole in 0.19 s |
| With 2025 (3.0 s, empty), 8 s with no request, then without 2025 | Empty after 3.01 s; 8 s later whole in 0.17 s |

So the request without the attribute is not over the budget folded: the answers at once stop before SpringBoard has finished the snapshot it abandoned, and the first request after them waits behind the rest of it and comes back empty when the budget runs out. The session took that answer for the budget (`budgetAnswer`) and went to depth 10, whose requests SpringBoard answers the same way. Unfolded the first request after the answers at once was whole (in 1.05 s), which is why every unfolded read answered.

**The change.** The first empty answer without the attribute that takes a second or more is asked again, after the same one-second pauses; only a second one is the budget, when the tree is read at depth 10 as before (`SimulatorAccessibilitySession.staleBudgetAnswers`). Nothing else in the route changed: a snapshot with the attribute is still asked for first, each element's visibility is still its live attribute 32, an element that refuses the read keeps none, and the device route is unchanged.

| Run, with the change | Result |
| --- | --- |
| Folded `tree`, two reads, with the trace | Whole, 454 nodes, 452 live reads; 33 and 32 s, 15.3 s of them waiting; the empty answer after 3.01 s asked again, the next whole in 0.18 and 0.17 s |
| Folded `tree`, two reads, the final build (after a `hinge 90` and a `fold`: two `fold`s from the inner display had left `LCD-1` awake with the hinge at 0 degrees) | Whole, 455 nodes, 453 live reads; 24 and 28 s, 8.5 and 9.1 s waiting |
| Folded `wait --label Settings` | Met in 35.9 s, 15.3 s waiting |
| Unfolded `tree`, with the trace and with the final build | 540 nodes (512 listed by the default bound), 546 and 570 live reads; 21 and 24 s, 7.4 and 8.6 s waiting, no answer asked again |
| Unfolded `wait --label Settings` | Timed out as "present but not visible", with the new sentence on SpringBoard listing one display's icons |
| Unfolded `press --label Settings` | Refused as not visible, nothing sent, with the same sentence |
| Settings opened by `launch`, unfolded, `tree` twice | 192 nodes, no live reads; 5 and 2 s |

In this boot SpringBoard listed the outer display's icons, as in the second session above: folded, Settings' icon was 68 × 86.667 at (288.667, 348.333) and visible; unfolded the same element read 86.667 × 68 at (516, 288.667) and not visible. Two `tree`s sent while the `launch` of Settings was still arriving failed, one with "no snapshot data … at full depth and at depth 10" and one with the foreground process changed during the read; once a screenshot showed Settings in front, both reads answered.

**Not run:** an iPhone or iPad simulator's Home Screen with the change, and a device, whose route is unchanged.

## The first seconds after a boot: no frontmost application and a refused centre hit, 2026-12-12

Xcode 27.3 (27C47), macOS 27.2.1, manzanero built from `main`. `manzanero-research-duo` (iOS 27.3, 24C64) was booted for this run, shut down and booted once more (two boots, the most this run allowed), and shut down after it. Both boots started folded. From each boot on, a `tree` and a `hit 0.5 0.5` were sent in turn, about 20 s apart, until both answered; a temporary trace, not kept, printed each accessibility request's type, error and time.

| Boot | Sent at, after the boot | Result |
| --- | --- | --- |
| First | `tree` at 0 s, `hit` at 3 s | Both refused at `stage=select-process` with error 8: the frontmost request (type 4) answered with no application, and the container hit at the screen centre (type 6, client type 2) was refused with error 8 |
| First | `tree` at 23 s, `hit` at 54 s | Both answered: frontmost again no application, the centre hit SpringBoard; the Home Screen's tree whole |
| Second | `tree` at 1 s, `hit` at 3 s | The same two refusals, error 8 from the centre hit |
| Second | `tree` at 24 s, `hit` at 57 s | Both answered, as in the first boot |

A screenshot in the first minute after the first boot showed the Home Screen, its app icons still blank. The simulator's log puts SpringBoard's accessibility server (`Starting server … com.apple.accessibility.AXSpringBoardServer`) 10 s after the first boot and 8 s after the second, after the refusals and before the answers. The frontmost request named no application in every read of either boot, and never refused. Errors 17 and 18 were not seen, so which request answers them is still not known; the frontmost request still fails a command when it refuses.

So in both boots the refusal was the simulator's accessibility not being up yet, and lasted less than 23 s. The eight minutes of 2026-12-11 ([record](#the-iphone-duo-simulators-home-screen-lists-one-displays-icons-2026-12-11)) were not seen again.

**The change.** A refused centre hit after no frontmost application used to fail with the bare "semantic refusal or notification in request response (error 8)". It now says what was refused and why (`SimulatorAccessibilitySession.notAnswering`): "The simulator named no frontmost application and refused the hit test at the screen centre (error 8), so no process could be selected. A simulator answers so while its accessibility is not up yet, as in the first seconds after a boot, although a screenshot already shows the screen; a later read may answer. Nothing was sent." It is `transport-failed` with nothing sent, still at `stage=select-process`, and nothing is asked again: a wait inside the command would not have covered the eight minutes of 2026-12-11. Unit-tested for `tree`, `wait` and `hit`; not run against a fresh boot, since the second boot was the last one this run allowed.

## What a Home Screen lookup's time is spent on, 2026-12-12

Xcode 27.3 (27C47), macOS 27.2.1, manzanero built from `main` after 0.4.0. `manzanero-research-duo` (iOS 27.3) was booted for this run (`simctl bootstatus` printed "Data Migration Failed", and the simulator reached Booted and answered) and shut down after it; it was folded, on its Home Screen. `manzanero-research-phone` no longer exists in the Mac's simulator list, so the simplest Home Screen was not measured. Times were taken with a temporary trace around the live visibility reads, which was removed before the final build; nothing in the tool changed.

**Where the time goes.** Each command is a process of its own, so each pays the whole sequence: the full-depth snapshot with the visibility attribute, empty after about 3 s; then about 15 s (`waitedMilliseconds`) until a snapshot without the attribute answers, while SpringBoard finishes the snapshot it abandoned; then one live read of attribute 32 per element of SpringBoard, 462 of them.

| Command, Duo folded, Home Screen | Wall time | Live reads | `waitedMilliseconds` |
| --- | --- | --- | --- |
| `tree` | 33.1 s | 462 in 14.0 s | 15,278 |
| `wait --label Settings` (condition met) | 34.1 s | 462 in 15.1 s | 15,222 |
| `press --label Settings` (accepted) | 57.5 s | 924, two passes of 18.8 and 17.6 s | 15,288 |

The press reads the tree twice, because it resolves the target in two snapshots and compares their identity; each read completes every element's visibility. A tree read afterwards showed Settings open, and `button home` brought the Home Screen back. A tree of Settings read later made no live reads; the first one, right after Settings launched, made 234 (3.3 s), because Settings' first full-depth snapshot came back empty while it was starting.

**Concurrent live reads do not help.** The same 462 reads sent from several threads through the bridge's one-request exchange, each with its own reply: one in flight took 13.8 s (median 39 ms a request), four in flight 14.3 s (median 141 ms). The simulator serves them one at a time.

**No request reads many elements' visibility at once.** The attribute request the tool sends (`AccessibilityRequest.attributes`, kind 5) names one element. No other form was found in the tool's code, Apple's framework was not read for one in this run, and no guessed request was sent.

**What is left.** Two ways to shorten a lookup there, neither built: a lookup that reads live visibility only for the elements its selector matches (about 15 s of a `wait` and 36 s of a `press` here), and keeping, across processes, which simulator process answers only without the attribute (about 18 s of every command).

## A Home Screen lookup reads its matches' visibility only, 2026-12-12

Xcode 27.3 (27C47), macOS 27.2.1, manzanero built from `main` with the change below. `manzanero-research-duo` (iOS 27.3) was booted for this run (`simctl bootstatus` printed "Data Migration Failed" again, and the simulator reached Booted and answered about a minute later) and shut down after it; it was folded, on its Home Screen, and SpringBoard listed the folded display's icons, Settings among them, visible.

**The change.** A `press`, `scroll`, `set-value` and `wait`, and the press's `--tap-if-hidden` and gesture steps, consult no visibility but their selector's matches'. Their session now leaves each element's live visibility unread when a snapshot answers only without the visibility attribute, and reads it for every match of the selector, all of them, before any visibility is used. `tree` and every other reader still read every element's.

| Command, Duo folded, Home Screen | Before (2026-12-12, above) | After | Live reads after | `waitedMilliseconds` after |
| --- | --- | --- | --- | --- |
| `tree` | 33.1 s, 462 reads | 35.5 s | 462 (`matchesOnly: false`) | 15,274 |
| `wait --label Settings` (condition met, one match) | 34.1 s, 462 reads | 19.0 s | 1 | 15,284 |
| `press --label Settings` (accepted) | 57.5 s, 924 reads | 19.5 s | 2, one per snapshot | 15,342 |

A tree read after the press had Settings (`com.apple.Preferences`) in front, 130 nodes and no live reads; `button home` brought the Home Screen back, seen in a screenshot. What is left of each lookup is the wait for the snapshot SpringBoard abandoned, about 15 s, and the first snapshot's 3 s budget, which a process pays once.

## A simulator's visibility memory kept across commands, 2026-12-12

Xcode 27.3 (27C47), macOS 27.2.1, manzanero built from `main` with the change below. `manzanero-research-duo` (iOS 27.3) was booted for this run (`simctl bootstatus` printed "Data Migration Failed" again, and the simulator answered) and shut down after it; its Home Screen was in front, folded or unfolded not noted. No input was sent.

**The change.** Which simulator process answers a snapshot only without the visibility attribute is kept in `simulator-visibility.json` beside the leases, by simulator, process identifier and the process's start time, read with `sysctl` (the human owner's decision of 2026-12-12). A simulator's processes are the Mac's own: SpringBoard's identifier in `ps` was the one the tree reported. A later command with a matching entry asks without the attribute first and still reads visibility live.

| Separate command, Home Screen | Wall time | `waitedMilliseconds` | Live reads |
| --- | --- | --- | --- |
| `wait --label Settings`, first (no file; it wrote one entry) | 19.24 s | 15,239 | 1 (`matchesOnly: true`) |
| `wait --label Settings`, second | 0.67 s | 0 | 1 (`matchesOnly: true`) |
| `tree --max-nodes 50` | 13.70 s | 0 | 462 (`matchesOnly: false`) |

The wait for the snapshot SpringBoard abandoned is gone from every command after the first; what is left of a `tree` there is the live read of every element's visibility.

## `devicectl`'s rarely used reads on Xcode 27.3, a simulator (2026-12-14)

On `manzanero-research-phone` (iPhone 17, iOS 27.3), booted for this and shut down after: `clipboard --set manzanero-check` (through `devicectl device pasteboard copy`) exit 0, `status: written`, and `clipboard` read the same text back. `reboot` goes through `simctl reboot`, not `devicectl`: exit 0, the simulator booted again, and nothing was printed on stdout. `profile` and `paste` are physical only and were not run.

## A receipt where `simctl` prints nothing, on Xcode 27.3 (2026-12-14)

On `manzanero-research-phone` (iPhone 17, iOS 27.3 runtime), Xcode 27.3, macOS 27.2.1, which was shut down: booted for this run through the tool and shut down again through it at the end. The other booted simulators on the Mac belong to other work and the probe app was not installed on any of them, so none was used.

- `boot --simulator manzanero-research-phone`: exit 0, and stdout carried the receipt instead of nothing: `operation: boot`, `platform: simulator`, `device` the resolved UUID, `simulatorName: manzanero-research-phone`, `executable: /usr/bin/xcrun`, `arguments: ["simctl", "boot", <UUID>]`, `exitCode: 0`, `stdout: ""`, `verified: false` and the note that it says what was sent, not what happened. `xcrun simctl list devices` then listed the simulator as Booted.
- `terminate com.lemambo.manzanero.probeapp --simulator <UUID>`, the probe not being installed: `xcrun failed (3)` with simctl's "found nothing to terminate", exit 1; a failure is not turned into a receipt.
- `shutdown --simulator <UUID>`: exit 0, the same receipt for `shutdown` (no `simulatorName`, the UUID being given); `xcrun simctl list devices` then listed it as Shutdown.

## Two `fold`s from the inner display, not reproduced (2026-12-14)

Xcode 27.3 (27C47), macOS 27.2.1, manzanero built from `main`. `manzanero-research-duo` (iPhone Duo, iOS 27.3, 24C64) was booted for this run, because both this check and the next one need it (`simctl bootstatus` printed "Data Migration Failed" again, and the simulator answered), and shut down after both. The question was the one of 2026-12-11 ([record](#folded-home-screen-reads-the-first-request-without-the-visibility-attribute-waits-behind-the-abandoned-snapshot-2026-12-11)): two `fold`s sent from the inner display had left `LCD-1` awake with the hinge at 0 degrees.

The simulator booted folded. The first `displays` after the boot read both `LCD` and `LCD-1` `activeOn` with the hinge at 0 (`hinge` gave `activeDisplay: null`); a read about 15 s later had `LCD-1` `off`. Each sequence below started from `unfold` (observed in 2 to 5 reads), and each was followed by three or four `displays` and one `hinge`:

| Sequence, from unfolded | First `fold` | Second `fold` | Afterwards |
| --- | --- | --- | --- |
| Home Screen; one `fold`, `displays` and `hinge`, then the second | `displayObserved: true`, 14 reads | `displayObserved: true`, 1 read | `LCD` `activeOn`, `LCD-1` `off`, angle and mechanical angle 0 |
| Home Screen; the two sent back to back | 14 reads | 1 read | The same |
| Settings in front (drawing a blank window, as on 2026-11-22) | 17 reads | 1 read | The same |
| Two started at the same moment, in two processes | 17 reads | Refused, nothing sent: "Device is controlled by another manzanero process (pid …, fold). Wait for it to finish or stop it; no input sent." | The same |
| Home Screen, a `tree` of it running in another process | 53 reads, about 13 s | 1 read | The same; the `tree` failed at `stage=display-recheck`, "Display geometry/orientation changed during observation" |
| Home Screen, two `tree`s running | 14 reads | 1 read | The same; both `tree`s failed the same way |
| Settings and Safari in split view | 18 reads | 1 read | The same |

So in seven sequences `LCD-1` never stayed awake. The code agrees with that: `fold` sends 0 degrees and then reads the display information until `LCD` is awake and `LCD-1` off (`SimulatorHinge.execute`), so a `fold` whose receipt says `displayObserved: true` saw that state, and a `fold` on a folded simulator sees it at the first read and returns. The receipts of 2026-12-11 were not kept, so whether the first `fold` then was observed, or ran out its 20 s bound with `displayObserved: false` and its note, is not known; a `tree` running beside a fold made it take 53 reads here, still inside the bound. No cause was found and nothing in the tool changed.

## The hit tests of a lone command in a split view pane, counted (2026-12-14)

The same simulator and build, unfolded, after the check above. `launch com.apple.Preferences`, then the held `gesture --from-edge bottom` drawn to the left ([guide](../guides/iphone-duo.md#split-view-on-the-inner-display)) put Settings in the left pane and the Home Screen in the right one, and a `tap` at Safari's dock icon, its point read from a screenshot, put Safari in the right pane; a screenshot showed both. Each accessibility request was counted with a temporary trace on the simulator session's requests, removed before the final build; nothing in the tool changed.

| Lone command | Requests | Hit tests | Other |
| --- | --- | --- | --- |
| `tree --pid <Safari>`, the first in this boot | 115 | 111: 64 container hits measuring the pane (the screen centre, 5 of the search grid until one reached Safari, then its four edges, three lower rows and a corner) and 47 plain hits (one for the divider, 46 along two rows reading Safari's own elements' edges) | 2 application, 1 attribute (the divider's identifier), 1 snapshot; no frontmost request; placed 469 × 669 at (482, 0), `source: hit-tests` |
| `tree --pid <Safari>`, the next | 15 | 12: 9 container hits on each side of the remembered edges, 3 plain | 2 application, 1 snapshot; `confirmed: true` |
| `wait --id NewTabButton --pid <Safari>` | 17 | 12, as the confirmation above | `condition-met`; no frontmost request |
| `tree`, no `--pid` | 94 | 88, measuring Settings' pane for the first time | 2 frontmost requests (selection and recheck), each naming Settings, which was taken |

Each command took about a second. **The 48 hits that ask whether the application the device names frontmost is on the display are not sent on a simulator**: the simulator's session takes the frontmost application it is told and hit-tests the screen centre only when none is named (`SimulatorAccessibilitySession.foregroundProcess`); the grid is the device session's (`AccessibilitySession.foregroundProcess`, through `WindowPlace.reaches`). They can only be counted on a device. On a device, `tree` and `wait` with `--pid` select no foreground process, and the actions (`press`, `set-value`, `back`, `window`) select it even with `--pid` and again after acting, which is where the 48 of a lone `press --pid` came from on 2026-12-08 ([record](iphone-duo.md#where-a-pane-commands-time-went-and-three-cuts-2026-12-08)).

## iOS 26.5 on a simulator: what runs on an iOS older than 27, 2026-12-14

Xcode 27.3 (27C47), macOS 27.2.1, the iOS 26.5 runtime (23F77), manzanero built from `main`. By the human owner's decision of 2026-12-14, the method of [the tvOS 26 Apple TV HD's record](apple-tv.md#the-apple-tv-hd-on-tvos-2661-what-runs-on-a-device-older-than-27-2026-12-13). The simulator `manzanero-research-phone-26` (iPhone 17, iOS 26.5) was created for this with `create-simulator --type "iPhone 17" --runtime com.apple.CoreSimulator.SimRuntime.iOS-26-5`, booted with `boot`, rebooted once with `reboot` (to check that command) and shut down at the end; it is kept, shut down. No other simulator was touched. The probe was built and installed with `build-run`.

**The display information.** What blocked most commands is the simulator's `dtdeviceinfod` answer (read with `devicectl device info displays --device <UUID>`, whose answer has the shape the tool reads): the one display, `LCD`, primary, 1206 × 2622 pixels at scale 3, `rot0`, has **no `uniqueId`** and gives `backlightState: unknown`, while the answer's top-level `backlightState` is `off`, with the screen on and the probe drawn on it (read from a screenshot). It answered the same after the reboot. The iOS 27 simulators' answers the tool was built on name the display's identifier and give `activeOn` (not read again on 27 that day). `simctl io screenshot` prints a display UUID, but that is the framebuffer port's, not the display's `uniqueId`, and iOS 26.5 names its display `PurpleMain` instead of a UUID ([below](#another-source-for-the-ios-265-displays-identifier-and-awake-state-2026-12-14)).

At first every tree, `hit` and touch command failed on that answer: "The simulator's display information has no single primary display with a known orientation and identifier; nothing was sent" (`AX tree stage=display`; `launch --wait-front` came back `front-unknown` with the same sentence). The identifier names the Universal HID touchscreen only, so the tool was changed the same day: a display without `uniqueId` is read (an identifier that is there must still be a UUID), and only a touch sent as reports to a touchscreen (`gesture`, `multi-tap`, `multi-drag` of three or more paths, a `hold`, a touch on an unfolded iPhone Duo's inner display) refuses without it, with nothing sent. An unknown awake state is not taken as awake: touch is refused as before, now with a sentence that says the display information gives no awake state, as an iOS 26 simulator's does. The results after the change:

| Command | Result |
| --- | --- |
| `create-simulator`, `boot`, `devices --simulators --booted --name manzanero-research-phone-26`, `reboot`, `shutdown` | work |
| `details`, `processes` | refused as on every simulator: "Unsupported simulator operation" (physical-device commands) |
| `apps` | works |
| `build-run` of the probe (install and launch), `uninstall` | work; after `uninstall` the probe was gone from `apps`, and a second `build-run` installed it again |
| `launch --wait-front`, `launch --relaunch … -- -ProbeBack uikit` (and the other probe screens) | work: `in-front` in 0.2 s; before the change `front-unknown` |
| `terminate` | works |
| `open-url 'manzanero-probe://hello?n=26'` | works: iOS asked "Open in “Probe”?", as on 27; the tree read the alert and `press --label Open --trait button` answered it; `probe.url` then read the URL |
| `tree`, `tree --compact`, `tree --pid` | work after the change: the probe's 15 nodes, `selection: frontmost-or-centre-hit`, frontmost named |
| `tree` of the Home Screen | works: 197 nodes in 13 s, read without the visibility attribute (`liveVisibility`, 197 reads), as on 27. A tree read within a second of `button home` still read the probe (18 nodes): the frontmost answer during the transition |
| `wait` (`--until value` too), `press --id`, `press --label … --trait button`, `scroll --id probe.list.row.45 --search 20` (3 steps, `postcondition-verified`), `set-value` with accents and a check mark (`valueMatches: true`), `fill` (`route: set-value`, read back) | work |
| `hit 0.5 0.5` | works: the probe's element, pid named |
| `back` on the probe's pushed screen and sheet | works: `went-back`, the state read `popped` and `sheet-dismissed`; on its alert refused, by design, with the sentence that names the alert |
| `tap`, `swipe`, `drag`, `long-press`, `double-tap`, `pinch`, `multi-tap`, `gesture`, `swipe --from-edge bottom`, `double-tap --id`, `long-press --id`, `slider` | refused, nothing sent: "The simulator's display information gives no awake state for its display (an iOS 26 simulator's gives none, awake or not), so touch is refused there" (`display-off`, `inputSent: none`) |
| `button home`, `button volume-up`, `key escape`, `key backspace`, `type` | work: Home reached the Home Screen (screenshot); typed text reached the focused field; `deviceLayout: not-checked`, "The simulator records no current input mode" |
| `detect-layout --id probe.text.field` | works: `automatic`, the US-compatible candidates |
| `settings --hardware-keyboard on`, `off` | work (`status: set`, `stateReadable: false`), left off |
| `screenshot`, `screen` (accessibility, 18 nodes), `record <path> 3` | work |
| `logs --bundle <probe> --last 600` | works: 2000 entries, all the probe's |
| `console <probe> --seconds 5` | works: the probe's stdout tail |
| `last-crash --bundle`, `--process ProbeApp`, `crashes` after `-probeCrash abort` and `-probeCrash trap` | the probe died (the Home Screen in a screenshot after the abort), and the calls made a few seconds after each crash answered `found: false`: both reports were written, late, after those calls ([below](#the-ios-265-crash-reports-written-late-not-missing-2026-12-14)); repeated the same day, `last-crash` and `crashes` found both crashes |
| `web pages`, `web read <probe> 1` on `-ProbeWeb YES` | work: the probe's page, `about:blank`, text "Web probe … Top button Web field … Bottom button", as on 27 |
| `settings` (read), `settings --appearance dark`, `light` | work |
| `rotate landscape-left`, `rotate portrait` | work: `devicectl` read back landscape left (display `rot270`); the probe and Settings, portrait only on an iPhone, stayed upright |
| `location 48.8566,2.3522`, `location --clear`, `status-bar --time 9:41`, `status-bar --clear` | work |
| `clipboard --set "clip 26 ✓"`, `clipboard` | work: read back exactly |
| `batch` of `launch --relaunch --wait-front`, `wait`, `set-value`, `press`, `tree` | works: `completed`, five steps |
| `mise run test:mcp-live <UUID>` with the probe in front | handshake, `list_devices`, `get_ui_tree` and `press_element` passed; the test failed at its check that the probe counted one gesture after the MCP `tap`, which the CLI's refusal of touch accounts for (the MCP tap's own result was not read) |
| `doctor` | works (host check) |

So on an iOS 26.5 simulator everything but touch runs: trees, waits and the accessibility actions, keys, buttons and typing, captures, logs, apps, web pages, settings and batches. Touch stops at the display information, which on 26.5 gives no awake state: the tool does not take an unknown state as awake, so every touch command, the gestures by element and `slider` are refused with a sentence and nothing sent. A Universal HID touch would also lack the touchscreen's identifier, which 26.5 does not send.

### The iOS 26.5 crash reports: written late, not missing, 2026-12-14

Looked into the same evening, at the human owner's request, with Xcode 27.3 (27C47), macOS 27.2.1 (26B131), the iOS 27.3 runtime (24C64) on `manzanero-research-phone` and the iOS 26.5 runtime (23F77) on `manzanero-research-phone-26`, both iPhone 17, manzanero built from `main`. Each simulator was booted with `boot` for this run, the probe installed with `build-run`, crashed with `launch com.lemambo.manzanero.probeapp --relaunch … -- -probeLogToken <token> -probeCrash abort` and then `trap`, uninstalled with `uninstall` (gone from `apps`), and the simulator shut down with `shutdown`. No other simulator was touched. The Mac's crash reporter was read with `/usr/bin/log show` (`ReportCrash`, `ReportCrashService`, `osanalyticshelper`, `Problem Reporter`, the kernel's corpse lines) and `defaults read com.apple.CrashReporter`.

**The earlier reports were there.** Before anything was sent, `~/Library/Logs/DiagnosticReports` (top level, listed by time) held two probe reports from the afternoon's run, both platform 7, bug type 309, the probe's bundle identifier, and a `procPath` in the iOS 26.5 simulator's device folder: the `abort` (`EXC_CRASH`, `SIGABRT`) and the `trap` (`EXC_BREAKPOINT`, `SIGTRAP`). Their files were written at 18:22:53 and 18:22:54, while the crashes were at 18:22:27.6 and 18:22:44.3 (the kernel's "Corpse allowed 1 of 5" and "2 of 5" lines). The Mac's log of the afternoon tells why:

- The `abort`: `ReportCrashService` began parsing the corpse at 18:22:27.8 and opened a connection to `coresymbolicationd`; it then read the probe's bundle in the simulator and, at 18:22:51.5, the probe's build folder (the `build-run` DerivedData), logged a symbolication footprint warning at 18:22:51.3, and only at 18:22:53.3 asked `osanalyticshelper` to create the file ("Saved type 309 report (1 of max 25)"). Its own timing line: `logGenerationTiming: RCS elapsedTime=25.571 for ProbeApp`.
- The `trap`: `ReportCrash` logged an "external sync request, waiting for 1 active threads" at 18:22:42 while the first report was still being built; the second corpse was parsed only at 18:22:53.6, when the first was done, and its report took 0.97 s.
- `manzanero` itself ran at 18:22:32 to 18:22:34 and at 18:22:49 to 18:22:50 (its own log lines; the log does not name the command), so the `last-crash` and `crashes` calls made a few seconds after each crash came before both files existed, and answered `found: false` rightly. A `crashes --since 1h` on the 26.5 simulator in this run counted those two reports with the two new ones.

**iOS 27.3.** The `abort` at 18:41:59.6: the report appeared between 18:42:08 and 18:42:13 by a listing every 5 s, `elapsedTime=9.142` ("3 of max 25"), with the same `coresymbolicationd` connection and footprint warning; the `trap` at about 18:42:34: written by 18:42:40. `last-crash --bundle com.lemambo.manzanero.probeapp --since <before the launch>` then found each (`SIGABRT`, `Abort trap: 6`, `deviceMatch: procPath`; `SIGTRAP`), and `crashes --since 10m` grouped them as `EXC_CRASH (SIGABRT) at __pthread_kill` and `EXC_BREAKPOINT (SIGTRAP) at _assertionFailure(_:_:file:line:flags:)`, one each.

**iOS 26.5, again.** The `abort` at 18:44:26.6: a `last-crash` run at 18:44:28 answered `found: false`; the report was written at 18:44:28.7 (`elapsedTime=2.034`), and the next `last-crash` found it (`SIGABRT`, `deviceMatch: procPath`). The `trap` at 18:44:38.9: written in 0.53 s, found by `last-crash` (`SIGTRAP`); `crashes --since 1h` counted 4 crashes in the two signatures, two each. Nothing differs from 27.3 in where or how the report is written.

**No pop-up holds a report back.** A screenshot of each simulator taken about two seconds after the crash showed the Home Screen, with no alert in the simulator. On the Mac, `Problem Reporter` (macOS's crash notice) was launched each time only after the report had been saved (for example 18:42:09.5, after the save at 18:42:08.8; 18:44:28.8 after 18:44:28.7), was not running when the processes were listed afterwards, and nothing in the log shows the reporter waiting on it. No throttling line was logged: the "max 25" count is per process per day and reached 3 here. `defaults read com.apple.CrashReporter` holds only boot identifiers and an urgent-submission counter (no `DialogType` or other setting that changes reporting). `Retired/` and the simulator's own data were not needed: every report was at the top level.

**Cause.** Not an iOS 26 difference and not the tool: the Mac's `ReportCrashService` writes a simulator app's report after symbolicating it, which took 25.6 s for the first crash of a freshly built probe that afternoon (9.1 s on 27.3 in this run, 0.5 to 2 s once warm), and a second crash waits for the first. A `last-crash` or `crashes` call made sooner answers `found: false`, as the [guide](../guides/app-logs.md#last-crash) says; the guide's "about two seconds" was the warm case. No code was changed.

### Another source for the iOS 26.5 display's identifier and awake state, 2026-12-14

Looked into the same evening, at the human owner's request, with Xcode 27.3 (27C47), macOS 27.2.1, the iOS 26.5 runtime (23F77) on `manzanero-research-phone-26` and the iOS 27.3 runtime (24C64) on `manzanero-research-phone`, both iPhone 17, manzanero built from `main`. Each simulator was booted with `boot` for this run and shut down with `shutdown` at the end; no app was installed and no other simulator was touched. No binary was disassembled: only what Apple's tools print was read. "Awake" and "off" below are what a screenshot (`simctl io screenshot`) showed; `button lock` on both runtimes leaves the dimmed always-on Lock Screen, not a black screen.

**The display identifier.** `xcrun simctl io <UUID> enumerate` lists CoreSimulator's ports. The display port UUID (`com.apple.framebuffer.display`, display class 0, the one `simctl io screenshot` names in its "Defaulting to display" note) is **not** the display's `uniqueId`: on 27.3 it was a UUID different from the `uniqueId` `dtdeviceinfod` gave. The framebuffer server port (`com.apple.framebuffer.server`) lists "Connected Screens", and there LCD's `Unique ID` on 27.3 **is** the `uniqueId` `dtdeviceinfod` gives, character for character (TVOut, Wireless and Resizable have UUIDs of their own). On 26.5 the same field for LCD is `PurpleMain` (Device Name `PurpleMain`; TVOut `PurpleTVOut`; only Wireless has a UUID), not a UUID. So iOS 26.5 does not name its display with a UUID at all, and nothing read says whether its Universal HID touchscreen is named by `PurpleMain`. The earlier note that `simctl io screenshot` knows the display's identifier was wrong: it prints the framebuffer port's UUID.

**The awake state.** Each candidate was read after `button lock` and after `button home` (the first press wakes to the Lock Screen, the second unlocks to the Home Screen), three cycles or more per runtime:

| Candidate | iOS 26.5 | iOS 27.3 |
| --- | --- | --- |
| `dtdeviceinfod` answer (`devicectl device info displays`, whole answer) | identical in every state: display `backlightState: unknown`, top-level `off`, no `uniqueId`; nothing else changes | display and top-level `activeOn` awake, `inactiveOn` locked |
| `simctl spawn <UUID> notifyutil -g com.apple.springboard.hasBlankedScreen` | `1` locked, `0` awake, but late: 0 for about 1.5 to 2.5 s after the lock (a series every 0.5 s read `000111…` and `001111…`, three times), while the screenshot already showed the dimmed Lock Screen at 2 s in the first cycle | follows `backlightState` with a lag both ways: `1` with `activeOn` on the first read after a wake (the screenshot showed the awake Lock Screen), `0` with `activeOn` just after a lock; in one cycle `0` on five reads over about 10 s after two home presses while `backlightState` stayed `inactiveOn` (no screenshot taken then) |
| `com.apple.springboard.lockstate`, `lockcomplete` | `1` locked and on the awake Lock Screen, `0` unlocked: the lock, not the display | same |
| `com.apple.iokit.hid.displayStatus` | `0` in every state | `0` in every state |
| `com.apple.backboardd.backlight.changed` | `100` in every state | `100` in every state |
| `simctl io enumerate` "Power state" of the ports | `On` in every state | not compared |

None counts: the lock state is not the awake state, two notify keys never change, and `hasBlankedScreen` (SpringBoard's word for its dimmed Lock Screen) lags the display by up to about 2.5 s in both directions on both runtimes and disagreed with `backlightState` over a whole cycle once on 27.3, so it would let a touch through to a screen going dark or refuse one on a screen awake. The touch guard was left as it was: every touch stays refused on iOS 26.5 with the sentence above.

**The identifier made optional only before iOS 27** (the human owner's decision). The tool's CoreSimulator lookup (`ADCOpenSimulatorDevice`) reads no runtime; the runtime the tool already knows is simctl's list (`simctl list devices available --json`, which names a simulator's names are resolved against). A display information answer without `uniqueId` now reads that list (only then) and is accepted only when it names the simulator's runtime with a major version older than 27; on 27 or later it is refused with the sentence of before ("no single primary display with a known orientation and identifier"), and a runtime the list does not name, or of another shape, is refused too. Live, after the change: `hit 0.5 0.5` read the Home Screen's element on 26.5 (runtime `iOS 26.5` from the list) and on 27.3 (its `uniqueId` read, the list not asked), and `tap 0.5 0.5` on 26.5 was still refused with the awake-state sentence, nothing sent.

### Why the iOS 26.5 display answer has no awake state and no identifier: `dtdeviceinfod`'s own code and log, 2026-12-14

Read the same evening with Xcode 27.3 (27C47), macOS 27.2.1 and the iOS 26.5 runtime (23F77) on `manzanero-research-phone-26`, booted for this read and shut down after it. The `dtdeviceinfod` that answers a simulator's display information is not part of the runtime: CoreSimulator puts the same binary into every iOS runtime (`/Library/Developer/PrivateFrameworks/CoreSimulator.framework/Versions/A/Resources/Platforms/iphoneos/usr/libexec/dtdeviceinfod`, launched by `com.apple.coredevice.dtdeviceinfod.plist` there). It is a thin action server; the display reading is in the `CoreDeviceUtilities.framework` beside it (`DisplayManager`), read with Hopper, `otool -L`, `nm -m` and `strings`.

- **Where the awake state comes from.** `DisplayManager` reads it from BacklightServices (`BLSBacklight`, `sharedBacklight`, `backlightState`, observed through `BLSBacklightStateObserving`), weakly linked, together with `BLSDisplayReference` and `referenceForCADisplay:` for one display's backlight, and has a sentence for when the class is missing ("Unable to detect backlight state. BLSBacklight symbol not found"). The iOS 26.5 runtime's BacklightServices exports `BLSBacklight` and `BLSBacklightChangeEvent`, and has `sharedBacklight` and `backlightState`, but has neither `BLSDisplayReference` nor `referenceForCADisplay:`.
- **What it did on iOS 26.5**, from the simulator's own log (`simctl spawn <UUID> log show`, process `dtdeviceinfod`): right after the boot, `backlightServicesState()` said "unknown backlight state" twice, `timeBoxedRead` said "com.apple.coredevice.backlight-read exhausted this gather's budget; using last known values" twice, and 0.2 s after the second it said "backlight is off" once. Every display answer before and after that line still said `backlightState: unknown backlight state`, and no further backlight read was logged in the next minute while `displays` was asked three more times, each answering `unknown`. So on iOS 26.5 the backlight read runs past its time box, its late answer is not taken into the answers, and it is not asked again.
- **Where the identifier goes.** The same answers carry `uniqueId: nil`, `name: "LCD"`, `deviceName: "PurpleMain"`. `DisplayManager`'s strings include "No simulator descriptor matched CADisplay name", which suggests it looks the display up by its CADisplay name; how it fills `uniqueId` was not read in its code. On 26.5 the display has no UUID anywhere read (the framebuffer server's `Unique ID` is `PurpleMain`, above).

So both gaps are in Apple's `dtdeviceinfod` running on an older runtime, not in what the tool asks: no field of its answer, and no other source read so far, gives a 26.5 simulator's awake state reliably. Whether the 26.5 runtime's Universal HID touchscreen answers to `PurpleMain` is in `dtuhidd` (beside `dtdeviceinfod`), not read yet.

### `dtdeviceinfod`'s display update stream and the lock state against the dimming, 2026-12-14

Measured the same evening with Xcode 27.3 (27C47), macOS 27.2.1 (26B131), `devicectl` 699.4, the iOS 26.5 runtime (23F77) on `manzanero-research-phone-26` and the iOS 27.3 runtime (24C64) on `manzanero-research-phone`, both iPhone 17, manzanero built from `main`. Each simulator was booted with `simctl boot` for this run and shut down with `simctl shutdown` after it; no app was installed, no touch was sent and no other simulator was touched. The only inputs were `manzanero button lock` and `button home`. Screens were read with `simctl io <UUID> screenshot` and reduced to a mean luminance (0 to 255) by a small ImageIO script: on 26.5 the dimmed Lock Screen read 44, the awake Lock Screen 154 and the Home Screen 177; on 27.3 68, 117 and 138. Times below are host times; a screenshot or a one-shot read is placed in the interval between its start and its end (0.3 to 0.7 s each), so a lag is given as at least the gap from the end of the first sample that showed the change.

**The update stream needs no new code.** Apple's own tool streams it: `devicectl device info displays --device <UUID> --stream` "prints the current value on subscription and again on each change" (its help). The simulator's `dtdeviceinfod` log names what it answers: a connection on `com.apple.coredevice.feature.displayinfoupdates`, the action `DisplayInfoUpdatesActionImplementation`, a `DisplayInfoProvider` subscriber added, and each element pushed on the side channel (`CoreDevice.XPCMessageKey.sideChannelStatus` › `pushing` › `elements`, the shape of the hinge stream) with the display list, the orientation and `current: true`. No bridge call was added.

**Test 1, the stream, on iOS 26.5: fail.** Two subscriptions, the first about 3 minutes after the boot (three cycles of lock, home, home over 77 s, screenshots 1 s and 4 s after each press) and the second 10 minutes after it (three cycles over 60 s). Each answered once, about 0.3 s after subscribing, with the one-shot read's values (display `backlightState: unknown`, top-level `backlight is off`) and never again, while every screenshot showed each press take effect (dimmed 44 after every lock, awake Lock Screen 154 after the first home, Home Screen 177 after the second). The simulator's `dtdeviceinfod` log tells why: its `backlightServicesState()` logged "unknown" twice and "backlight is off" three times within 2 s of the first display read after the boot, and no backlight state again in the 13 minutes after, through 11 locks and their wakes; no new state was read, and no element followed. A subscriber other than `devicectl`'s, added at that first read, stayed listed throughout (not identified).

**Test 1 on iOS 27.3: pass once the simulator had settled, not right after the boot.** About 1 minute after the boot (three cycles) the first element said `unknown backlight state`, the next said `on and active` 1.0 s after the first lock had returned (the screenshot showed the dimmed Lock Screen), and of the six changes after that the stream reported four: no element for the second wake nor the third lock; screenshots took up to 13 s each then. About 3 minutes after the boot (five cycles, with one-shot reads and screenshots in parallel) the first element, 0.1 s after subscribing, said `on and active`, and every one of the ten changes came once and right: `on and inactive` 1.09 to 1.37 s after `button lock` returned (0.08 to 0.16 s after the lock state's notification, below), `on and active` 0.47 to 0.51 s after the first `button home` returned. Every one-shot read (`devicectl device info displays`, 228 reads, one every 0.35 s) agreed with the stream. The display's `backlightState` itself lags the screen at a lock: a screenshot already showed the dimmed Lock Screen at least 0.23 to 0.57 s before the stream's `inactive`, in each of the five locks.

**Test 2, "unlocked implies awake".** `com.apple.springboard.lockstate` was read two ways at once: `simctl spawn <UUID> notifyutil -g` back to back (one read every 0.37 s on 26.5, 0.24 s on 27.3: the spawn is the cost) and `simctl spawn <UUID> notifyutil -v -w`, which prints each change with the simulator's own time (within 20 ms of the host's). Each lock posted `1` once and each unlock `0` once; the polls never disagreed with the notifications. Screenshots ran back to back (0.6 to 0.7 s each); on 27.3 one-shot `devicectl` reads ran beside them.

| Five locks | iOS 26.5 | iOS 27.3 |
| --- | --- | --- |
| `lockstate` → 1 after `button lock` returned | 0.99 to 1.00 s (2.03 to 2.13 s after it was sent) | 0.99 to 1.20 s |
| Dimming already in a screenshot before `lockstate` → 1 | at least 0.30, 0.51, 0.51, 0.58, 0.84 s (the dimming began at least 1.1 to 1.5 s before) | at least 0.07, 0.24, 0.28, 0.37, 0.47 s |
| `lockstate` read `0` while a screenshot showed the dimmed or dimming screen | yes, in 4 of 5 locks: 1 or 2 polls read `0` after a screenshot had ended dimmed (for example two after one reading 47) | yes, in 4 of 5 locks, 1 or 2 polls each |
| Against the display's `backlightState` | none to compare | stream `inactive` 0.08 to 0.16 s after `lockstate` → 1; the first one-shot read answering `inactive` started 0.20 s before to 0.03 s after it: a tie at this resolution |
| After wake and unlock | `1` on the awake Lock Screen, `0` at the unlock (the second home) | same |

So `lockstate` is not a safe stand-in for "awake": on both runtimes it turns 1 about 1 s after the lock command returns, after a screenshot already showed the screen dimming (at least 0.07 to 0.84 s across the ten locks, 0.3 s or more in seven), so a touch guarded by it would be let through to a screen already going dark. It is the right way round only for the wake (still 1 on the awake Lock Screen, which refuses touch on an awake screen rather than allowing one on a dark screen). Against `backlightState` on 27.3 the two change within about 0.2 s of each other, and `backlightState` itself lags the screen by at least 0.2 to 0.6 s. Test 2 fails on both runtimes against the screen; against `backlightState` it is not shown either way.

**No simulator locks or dims by itself.** Left unlocked on the Home Screen and untouched, sampled every 31 s: iOS 26.5 for 5.4 minutes (11 samples), `lockstate` 0 and the Home Screen at full brightness (177) in every one; iOS 27.3 for 5.2 minutes (11 samples), `lockstate` 0 and the Home Screen at full brightness (138) in every one.

**Result.** No source tested gives a 26.5 simulator's awake state: `dtdeviceinfod`'s stream reports none (it never learns of a change), and the lock state lags the dimming by the same order as `hasBlankedScreen` did. On 27.3 the stream is a faithful push form of the one-shot read once the simulator has settled. The touch guard was not changed: every touch stays refused on iOS 26.5.

### Touch on an iOS 26.5 simulator through SpringBoard's lock state, 2026-12-14

Run the same evening, after the human owner's decision to let SpringBoard's lock state stand in for the awake state where the display information gives none ([guide](../guides/simulator-input.md#an-ios-26-simulator)), with Xcode 27.3 (27C47), macOS 27.2.1, the iOS 26.5 runtime (23F77) on `manzanero-research-phone-26` and the iOS 27.3 runtime (24C64) on `manzanero-research-phone`, both iPhone 17, manzanero built from `main` with the change. Each simulator was booted with `boot` for this run, the probe installed with `build-run`, uninstalled with `uninstall` at the end (gone from `apps`) and the simulator shut down with `shutdown`. No other simulator was touched. Each touch was checked against the probe's `probe.touch.last-gesture` readout, read by `tree`.

`notifyutil -g com.apple.springboard.lockstate` through `simctl spawn` printed `com.apple.springboard.lockstate 0` and a newline on the unlocked 26.5 simulator, the shape the tool reads.

| Command on iOS 26.5 | Result |
| --- | --- |
| `tap 0.5 0.45` | `awakeSource: springboard-lockstate`; the probe counted one contact at (0.5, 0.45), 0.08 s |
| `long-press 0.5 0.45 1.0` | one contact, 1.0 s, no moves |
| `swipe 0.3 0.5 0.7 0.5 0.3` | one contact from 0.30 to 0.70, 15 moves, 0.30 s |
| `drag 0.3 0.55 0.7 0.6 0.8` | one contact from (0.30, 0.55) to (0.70, 0.60), 30 moves, 0.80 s |
| `pinch 0.5 0.5 0.2 0.5 0.4` | two contacts, `maxActive` 2, from 0.40 and 0.60 out to 0.25 and 0.75, 0.40 s |
| `long-press --id probe.touch.summary 1.0` | one contact at the element's centre (0.5, 0.126), 1.0 s |
| `drag --id probe.touch.summary --toward down` | one contact from (0.5, 0.126) to (0.5, 0.376), 0.50 s |
| `double-tap 0.5 0.45` | refused, nothing sent (the probe's count unchanged): on a simulator it is a Universal HID `gesture`, which needs the display's identifier ("names no identifier for its display") |
| `slider 70 --id probe.swiftui.slider` (`-ProbeSwiftUI YES`) | refused the same way, nothing sent; the app's level stayed 25 |
| `button lock`, then `tap 0.5 0.45` | the lock state read `0` straight after `button lock` returned and `1` after a screenshot (which still showed the probe); a second screenshot showed the dimmed Lock Screen; the tap was refused with the locked sentence ("Press button home twice …"), `display-off`, nothing sent |
| `button home` (once), then `tap` | lock state `1` on the awake Lock Screen; the tap refused the same way |
| `button home` again, then `tap` | lock state `0`; a screenshot showed the probe with 0 gestures (the refused taps reached nothing); the tap went, gesture 1 at (0.5, 0.45) |

`multi-drag` with two paths and `swipe --from-edge` go by Indigo as `pinch` and `swipe` do, and were not run. On iOS 27.3 one `tap 0.5 0.45` went with `awakeSource: display-backlight`: the display gave its awake state, so the lock state was not read, and the probe counted the contact at (0.5, 0.45).

### The iOS 26.5 simulator's touchscreen: `CoreDevice touchscreen(nil)`, 2026-12-14

Xcode 27.3 (27C47), macOS 27.2.1, the iOS 26.5 runtime (23F77) on `manzanero-research-phone-26` and the iOS 27.3 runtime (24C64) on `manzanero-research-phone`, both iPhone 17. Both simulators were booted with `simctl boot` for this run, the probe installed with `build-run` (the 27.3 one only for the last row), uninstalled with `simctl uninstall` at the end and both simulators shut down. No other simulator was touched; no physical device was.

**What the Universal HID service lists.** `displays --simulator` now gives `touchscreens`, read with the readiness barrier and the one `connectedServices` request the touch path sends before it picks a touchscreen. The full descriptors were dumped once, every key:

| | iOS 26.5 | iOS 27.3 |
| --- | --- | --- |
| Touchscreens (page 13, usage 4, `DeviceTypeHint` `Digitizer`, `Built-In`) | one: `CoreDevice touchscreen(nil)`, `_ServiceID` 257, no `displayUUID` key | two: `CoreDevice touchscreen(<LCD's uniqueId>)`, 257, and `CoreDevice touchscreen(<Resizable's uniqueId>)`, 260, each with a `displayUUID` key equal to the identifier in its Product |
| Other services | `CoreDevice keyboard` (512), `CoreDevice mainScreenButtons` (1026, page 11), `CoreDevice avpCustom` (1280, page 0xFF61) | the same three and `CoreDevice touchscreenGesture` (1281, page 1 usage 2, `Trackpad`) |
| Displays (`displays`) | LCD (`PurpleMain`, primary, 1206 × 2622), TVOut and Wireless (both 0 × 0); no `uniqueId` on any | LCD (`primary`), TVOut, Wireless, Resizable (all but LCD 0 × 0); LCD's and Resizable's `uniqueId` are the ones the two touchscreens name (`display` 1 and 4 in `touchscreens`) |

Besides `Product`, `_ServiceID`, the usages and `displayUUID`, a descriptor carries `DeviceUsagePairs`, `Transport` (`CoreDevice`), `UniversalControlVirtualService`, `UniversalControlBuiltIn` and a `_CoreDevice_codablePropertyStorage` copy of the same keys; no key names a display by name, device name or screen ID. On 27.3 the touchscreen's Product equals `CoreDevice touchscreen(<uniqueId>)` of the LCD, as the bridge has matched it. On 26.5 the one touchscreen's Product is the same name with `nil` where the identifier goes, and the descriptor has no `displayUUID`: it reads as the name given to a display with no identifier, which is what the display information says of its one display with a framebuffer. Nothing in it names `PurpleMain`. That the service's code formats a missing identifier as `nil` was not read in its code; the tie rests on the listing and the display information above.

**Decision.** Where the display information gives no `uniqueId` (accepted only on a runtime older than 27), a touch sent as reports goes to the touchscreen named `CoreDevice touchscreen(nil)` when the interface is on the primary display and that display is the only one with a framebuffer, and the service is still chosen only when exactly one has that exact name. With a second display with a framebuffer and no identifier, or no such service, or two, it is refused with nothing sent. iOS 27 is unchanged.

**Live on iOS 26.5**, each checked against the probe's `probe.touch.last-gesture` readout by `tree`; every receipt gave `surfaceID` 257 and `awakeSource: springboard-lockstate`:

| Command | Result |
| --- | --- |
| `double-tap 0.5 0.6` | the summary went from 0 to 2 gestures, 2 began and 2 ended |
| `multi-tap 0.3 0.6 0.7 0.6` | one gesture, two contacts at (0.30, 0.60) and (0.70, 0.60), `maxActive` 2, 0.08 s |
| `multi-tap 0.3 0.55 0.5 0.65 0.7 0.55` | one gesture, three contacts at the three points, `maxActive` 3 |
| `gesture` (one contact, (0.3, 0.6) to (0.7, 0.7) in 150 ms, up at 250 ms) | one contact from (0.30, 0.60) to (0.70, 0.70), 1 move, 0.25 s |
| `batch [["hold","0.4","0.6"],["tap","0.6","0.6"],["release"]]` | `holding`, `dispatched`, `released`; one gesture: the held contact at (0.40, 0.60) for 0.88 s and the tap's at (0.60, 0.60) inside it, `maxActive` 2 |
| `slider 70 --id probe.swiftui.slider` (`-ProbeSwiftUI YES`) | `reached`, observed 71 %; the app's level read 71.2 (25 before) |

**Live on iOS 27.3**: `multi-tap 0.3 0.6 0.7 0.6` went to `surfaceID` 257, the LCD's touchscreen named by its UUID, with `awakeSource: display-backlight`; the probe counted two contacts at the two points.

## Xcode 27.3 final: the same build as the release candidate, 2026-12-15

Xcode 27.3 as released by Apple, installed in place of the release candidate, on macOS 27.2.1 (26B131), manzanero 0.5.0 built from `main` with no source change. Its build is 27C47, the release candidate's ([record](#xcode-273-release-candidate-the-ci-tasks-and-ios-273-simulators-2026-12-09)), so every record made with 27C47 since 2026-12-09 stands for the final release. This Mac's untracked pin (`DEVELOPER_DIR` in `.env.local`) was moved to the final app; until then every `xcrun` call, `git` through its shim included, failed with "missing DEVELOPER_DIR path", because the release candidate's app had been removed. No simulator or device was used.

| Check | Observed |
| --- | --- |
| `xcodebuild -version` | Xcode 27.3, build 27C47 |
| `mise tasks validate`, `build`, `check:hardened`, `test` | All passed: no error or warning, 1466 tests, 17 private-interface capabilities loaded under the hardened runtime |
| GitHub's `xcode-27` runner image (its readme, last changed 2026-11-27, image 20261123.0387.2) | Offers Xcode 27.0, 27.1 (default) and 27.2, not 27.3; CI and the release workflow stay on 27.2 |
| The same image on 2026-12-18 (image 20261216.0451.1) | Lists Xcode 27.3 (27C47) at `/Applications/Xcode_27.3.app`; both workflows moved to it. The first CI run on it (run 50330655717, commit `ad561ac`) selected it, recorded Xcode 27.3 build 27C47, and passed `mise tasks validate`, `build` (no warning), `check:hardened` and `test` (1466 tests, no warning) in 7 min 34 s |

## The MCP server on Swift MCP SDK 1.0.0, through a live host, 2026-12-18

Xcode 27.3 (27C47), macOS 27.2.1, manzanero built from `main` with the SDK moved from 0.12.1 to 1.0.0 ([dependencies](../internals/dependencies.md)) and the server configured to serve only the revisions opened with `initialize` ([MCP](../guides/mcp.md)). `mise tasks validate`, `build`, `check:hardened` and `test` passed with no warning, 1467 tests. The host was Claude Code in a one-shot run (`claude -p` with a configuration naming only the debug build's `mcp`, the tools allowed limited to `list_devices` and `doctor`). No simulator or device received input; three simulators were already booted for other work and were only listed.

| Call | Observed |
| --- | --- |
| Connection, `tools/list` | The host connected over stdio and offered the tools |
| `list_devices` `platform simulator`, `booted true` | A result, not an error: the booted simulators by runtime |
| `doctor` | A result, not an error: Xcode, CoreDevice and CoreSimulator available |
| `list_devices` `platform physical`, `booted true` | An error result with the refusal's sentence: "--booted and --name filter simulators: add --simulators. Physical devices are not filtered." |

Not run through a host: the handoff form (elicitation), cancellation of a call in progress, and calls ordered per device; each is covered by unit tests on the new SDK.
