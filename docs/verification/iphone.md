# Verification: iPhone and iPad hardware

What was observed on the iPhone 13 mini, the iPhone 17 Pro Max and the iPad mini (6th generation): readiness, input, accessibility, web content and the dated phone sessions. Part of the [verification record](readme.md).

## Discovery and readiness

**2026-11-11 through 2026-11-14 — current Apple-tool route.**

Physical CoreDevice details, app listing, Developer Mode/image preparation and pairing/connection observations were read successfully. The app inventory contained 74 entries including system components; it remains private. Physical inventory is unfiltered CoreDevice JSON and may contain simulators.

An explicitly disabled Developer Mode result blocked developer-operation dispatch with preparation guidance. Missing/unknown state was not treated as enabled.

The latest CLI and real MCP readiness checks reported:

- top-level `status: prerequisitesPresent`;
- `ui.displayPower: off`;
- `ui.passcodeRequired: false`, `ui.unlockedSinceBoot: true`;
- `ui.status: needsUserAction` with a wake instruction.

This verifies state reporting, not current UI unlock or UI Automation permission. The two UI queries are sequential. Wrong/missing identity, malformed Boolean data, ambiguous displays, failures and cancellation have local coverage.

Relevant checkpoints: `182ad0e` (initial readiness), `37ecf0a` (actionable display preflight), `cddd4a0` (separate UI observations). See [readiness](../guides/readiness.md).

## Transient wake, not reliable unattended wake

At `d58a229`, a fresh Apple display read showed off, one native `button lock` dispatch preceded an immediate active-display read, and the next media probe found it off again. The probe stopped before starting a stream. No passcode or unlock action was attempted and no button was replayed.

This is a transient observed state change, not a durable wake/unlock guarantee. Earlier native Home dispatch while off also left the display off. The side button can turn an awake screen off and is not an idempotent wake command.

## Guarded wake

**2026-11-15 — `physical <UDID> wake` at `dbac428`**, iPhone 13 mini with no passcode and Auto-Lock set to Never, macOS 27.2.1, Xcode 27.2 (27B52).

Readiness first reported `ui.displayPower: off`, `passcodeRequired: false`. One `wake` then returned `status: awake` with `displayPowerBefore: off`, `displayPower: on`, `sideButtonPressed: true` and `homePressed: true`, exit 0. A screenshot taken afterwards showed the Home screen, and three further readiness reads over the next seconds still reported the display on. A second `wake` on the lit display returned `already-awake` with both press fields false: nothing was sent.

This was one run on one phone. It does not establish behaviour with a passcode, on a lock screen with a notification or call, after a restart before first unlock, or on other devices. Unlike the earlier bare side-button press, the display stayed on; whether the Home press is what made the difference was not isolated.

The same run was the first on hardware for the command service's own queue, the per-device lease and the prefetched identity details. One side-button press and one Home press were dispatched through them, and the lease file was left zero-length afterwards. That is a single observation, not a two-process lease check.

## First live run of the queue, lease, wait and trimmed bridge

**2026-11-15, after `a59af0c`**, same iPhone 13 mini (iOS 27.2.1, wired), macOS 27.2.1, Xcode 27.2 (27B52). The build included the removal of unreachable bridge paths.

| Check | Observed |
| --- | --- |
| `tree` on the Home screen | 245 nodes in about 5 s; subscription stop and tunnel release acknowledged |
| `button home`, `launch` of Settings, `screenshot` | Dispatched; the screenshot showed Settings |
| Lease across two processes | While one process held an 8 s `long-press`, a second process's `tap` exited 1 at once with `Device is controlled by another manzanero process (pid …, long-press)`. A `tree` from the second process succeeded. After the hold, a `tap` was accepted and the lease file was empty |
| SIGINT during an 8 s `long-press` | Exit 130 with the interruption message and no receipt; the next `tap` was accepted; the screen was unchanged |
| `wait-id` for a visible Settings row | `condition-met` on the first poll in about 1 s |
| `press-id` on that row, then `wait-id … --until gone` | The press was accepted and a screenshot showed the next page; the wait met on its first poll |
| `wait-label` for text that does not exist, 3 s timeout | Exit 124, `timed-out`, 3 polls, cleanup acknowledged |
| `wait-label` for a visible Settings row | First attempt timed out as `ambiguous`: the row and a hidden text node inside it share the label. After the change that accepts one visible match among explicitly hidden ones, it met on the first poll and reported the row's identifier |

One `wait-id` reported `subscriptionStop: unconfirmed` while its tunnel release was acknowledged; the others acknowledged both. The cause was not investigated. Since 2026-11-17 an unconfirmed stop's `diagnostic` also says how long the stop exchange ran (of its 3 s) and how many cleanup frames were read (of 32), which tells a lost acknowledgement from a device still sending callbacks; it has not recurred since.

**Native recording failed.** Five 3-second `--recording-backend coredevice` attempts in a row ended with `exceeded its twelve-second first-frame budget`, `packets=0`, with owned stop, stream absence and tunnel release acknowledged each time. A build of `276ec6c`, the code as it stood before any of this day's changes, failed the same way twice, so the failure is not attributed to those changes. `media-status` reported no running session and support flags 972. The recordings that succeeded on 2026-11-14 have not been reproduced since; the cause is unknown.

**The cause appears to be the macOS firewall.** It was on, with an "allow incoming connections" rule for this project's earlier executable name and path and none for `manzanero`. The opt-in packet probe, which runs the same media code inside Apple's SwiftPM test helper (a process the firewall does allow), received 194 datagrams (about 205 kB) in two seconds from the same phone minutes later, while the `manzanero` executable received none in six attempts. After the owner added a firewall rule for the executable, `doctor` reported `allowed` and recording worked: a 3-second HEVC capture produced 51 source frames at 1136×2464 with every cleanup acknowledged, and nine of eleven 2–3-second captures succeeded in all, including six in a row after a rebuild at the same path. The two failures happened back to back before any packet stage, with `Apple pairing daemon did not select the exact hardware endpoint within the bounded browse`, within about two seconds each. They did not recur; that error now names which browse failure occurred.

Two longer checks followed with the rule in place. A 60-second CLI HEVC capture of a still screen finished in 63 seconds with 1070 source frames, 58 receiver reports sent, 60 sender reports observed and every cleanup acknowledged. The opt-in real-MCP interaction check then recorded 20 seconds (365 source frames, 19/20 report counters) while the same server read the accessibility tree and pressed Home; frames taken from that movie near its start and end show Settings and then the Home screen, and a media status read afterwards reported no session. Within one process the device lease is shared, so input during the server's own recording was accepted. Motion quality and frame pacing were not assessed. One of two probe runs first failed with `mediastreamgetsupportinfo failed: unknown Apple socket failure`; the retry passed. `doctor` now reports the firewall state and a recording that receives no packet names it as the likely cause. Earlier "intermittent startup" results may have had the same cause after a rebuild at a new path; that was not checked.

**Probe app not installed.** `build-run` with `--allow-provisioning-updates` resolved the destination and failed at signing: Xcode reported no account, and the existing wildcard profile does not include this phone. The failure hints named both causes. Nothing about the probe or the touch measurement runner has run on hardware.

These are single observations on one phone. The lease check used one pair of processes and one timing; the interrupt check does not show the contact was released on the device.

## Wider command run on the phone and a simulator

**2026-11-15, through `084b809`**, same iPhone 13 mini and host. Each row is one run unless it says otherwise; effects were checked by screenshot or a follow-up read.

| Command | Observed |
| --- | --- |
| `screen auto`, `screen ocr` | In Settings: accessibility method with 106 nodes; OCR returned the visible Spanish labels |
| `swipe`, `drag` | Scrolled the General list down and back; the tree's row positions changed accordingly |
| `scroll-id` | A partly off-screen row was scrolled into view: native result true, postcondition verified |
| `wait-id … --until enabled` | Met for that row |
| `press-label` | First attempt refused before sending: the row and its hidden text share the label. After the change that accepts one visible match among explicitly hidden ones, it navigated |
| `button volume-up`, `volume-down` | The volume indicator appeared after volume-up; volume-down was dispatched |
| `type`, `key backspace` | `Wifi 12` typed into Settings search and two backspaces left `Wifi `, with matching results listed |
| `paste` | The clipboard was replaced and iOS asked whether Settings may paste. After the operator allowed it, the field read `Wifi mañana 🚀 中` |
| `pinch`, two-path `multi-drag`, two-contact `multi-tap` | In Maps: zoomed out, zoomed in and zoomed out respectively |
| `gesture` (timed double tap) | Zoomed Maps in |
| Three-contact `multi-tap` | Opened the place card under the middle contact, as a single tap would. Not evidence of three contacts |
| `processes`, `terminate` | Maps was terminated by PID and left the process list |
| `open-url` | An https URL opened in the default browser |
| `reports`, `report` | 30 reports listed; one `.ips` (about 290 kB) downloaded and began with its JSON header |
| MCP readiness and Home button checks | Passed |
| MCP foreground check (`get_ui_tree`, `get_screen`) | Failed on the Home screen: its PNG is about 8.9 MB and was left out of the result. Passed after oversized images are sent downscaled |

Two observations about system prompts. The paste prompt is not reachable through accessibility: `press-label` on its button failed before sending with `semantic refusal or notification in request response (error 8)` at process selection, while a coordinate tap worked. And a `wait-label` for a static detail row reported the single match as not visible, so labels of non-interactive rows are not reliable wait targets.

Operator errors during this run, recorded because they changed device state: a 6-second long press meant for a Settings page was sent on the Home screen and put it into edit mode, left with one Home press and no layout change; and a `terminate` was first sent to the PID of the process listed before Maps (`passwordbreachd`, a system daemon) because of a wrong filter on the process list.

**Simulator** (iPhone 17e, iOS 27.2, shut down beforehand and afterwards): `boot`, `apps`, `build-run` of the probe app, `screenshot`, `screen ocr` (read the probe's on-screen counters), `screen auto` (fell back to OCR with the "hierarchy is not available yet" diagnostic), a 3-second `record`, `terminate`, `launch`, `open-url`, `uninstall` and `shutdown` all exited 0 with the expected effect where one was checked. `tap` and `tree` were refused with the unsupported-operation error; that was before [simulator input and accessibility](simulators.md#simulator-input-and-accessibility) existed. The page opened by `open-url` was not checked beyond the foreground change.

## Touch delivery measured with the probe app

**2026-11-15/16**, iPhone 13 mini (iOS 27.2.1, wired), macOS 27.2.1, Xcode 27.2 (27B52). The probe app was signed and installed after the owner registered the phone with the team; `build-run` with `--allow-provisioning-updates` then built, installed and launched it in about 12 seconds.

**Probe readback by hand.** With an explicit PID, `tree` returned the probe's nine nodes, the readouts as JSON values, and attribute 3003 equal to the probe's bundle identifier. A `tap` at (0.5, 0.45) was recorded at (0.50044, 0.44992) with a 0.081 s hold. `press-id probe.touch.reset` started a new session with no touch recorded, so the press activates through accessibility rather than a synthesized tap. `pull` of `Documents/touch-log.jsonl` wrote a single file.

**`tree` without a PID failed on the probe** with `semantic refusal or notification in request response (error 8)`: the display centre of the probe has no accessibility element, and the centre hit test was refused. Process selection now asks with client type 2, which answers with the enclosing container; `tree` then selected the probe's process, and `tree`, `press-label`, waits and `scroll-id` were re-run in Settings with the same results as before. The earlier refusal while a paste prompt was showing may have had the same cause; that was not re-checked.

**Measurement runner, built-in plan** (14 actions: taps, long press, swipe, drag, two-to-five-contact gestures, two timed sequences; evidence from the pulled log, foreground identity matched on every readback):

| Run | Delivered | Notes |
| --- | --- | --- |
| 1 round | 14/14, contacts 29/29 | Three, four and five contacts each arrived as that many simultaneous touches |
| 5 rounds | 66/70 | The four missing actions were all 80 ms taps or multi-taps; nothing was received for them |
| Tap-versus-hold plan, 10 rounds | 33/80 | Taps 8/50, 0.1 s holds 5/10, 0.2 s and 0.4 s holds 20/20. Delivered actions had exact durations, so loss was all-or-nothing |
| Same plan after the fix below, 10 rounds | 80/80 | |
| Built-in plan after the fix, 5 rounds | 70/70, contacts 145/145 | Start error median 0.0004, max 0.0005 of the screen; hold error median +3 ms, max +12 ms |

**Cause of the lost short gestures.** The input connection was cancelled as soon as the completion barrier was acknowledged. That acknowledgement does not mean the device has injected the events: a gesture shorter than about 0.2 s could be discarded whole when the connection closed first, while its receipt still said `dispatched`. The connection now stays open for 400 ms after the barrier. This is the likely explanation of the taps and the Home press that had no visible effect on 2026-11-12/14; the same function sends buttons and keys, which were not separately re-measured. The 400 ms value was a first margin. On 2026-11-16 the tap-versus-hold plan was repeated with shorter waits on a quiet Mac: 50 ms delivered 50 of 80 actions, 100 ms 76 of 76 (the run stopped on an unrelated tunnel error), and 200 ms 80 of 80. The wait is now 200 ms, and the built-in plan then delivered 70 of 70 actions and 145 of 145 contacts. Three earlier attempts at this measurement, made while the Mac's load average was above 20, each stopped early on connection setup failures and are not counted.

These are results from one phone on one iOS version, with the probe in front and nothing else running. They measure what reached a UIKit view, not behaviour in other apps, near screen edges, during animations or in landscape.

## Operation-first grammar on the phone

**2026-11-16, at `184d064`**, after the CLI moved to Swift Argument Parser with typed dispatch. iPhone 13 mini (iOS 27.2.1, wired), macOS 27.2.1, Xcode 27.2 (27B52). Every command below was run through the real CLI in the new grammar, most with the target taken from `MANZANERO_DEVICE`.

| Family | Commands run | Observed |
| --- | --- | --- |
| State | `wake`, `readiness`, `details`, `apps`, `processes`, `media-status` | All exit 0 |
| Accessibility | `tree`, `press --id`, `wait --id`, `wait --label` for a missing label | Seven probe identifiers; press accepted; wait met; the missing label exited 124 |
| Touch | `tap`, `pinch`, three-contact `multi-tap`, `gesture`, `long-press`, `swipe` | The probe recorded six gestures, nine contacts begun and ended, at most three at once, as sent |
| Capture | `screenshot`, `screen`, `record … --backend coredevice` | Screen used the accessibility method; a 3-second recording had 59 source frames |
| Apps and files | `launch`, `files list`, `files pull`, `reports list`, `build-run` | The pulled log had 63 lines; Build & Run reinstalled and launched the probe |
| Diagnostics | `console … -- -probeLogToken N1`, `last-crash --bundle` | The token came back nine times; the earlier abort was found |
| Keys and buttons | `button home`, `key escape` | Dispatched |
| Options | `--dry-run` after the operation; explicit `--device` over the environment; both targets together; `tap 2 0.5` | Plan printed; explicit target used; "Give exactly one of --device or --simulator" with exit 64; the coordinate message with exit 64 |

The measurement runner then delivered 28 of 28 actions and 58 of 58 contacts over two rounds, and the opt-in MCP readiness, foreground and button checks passed. `paste`, `type` into a field, `uninstall`, `files push`, `reports get` and `terminate` were not repeated in the new grammar on the phone; their plans were compared with the earlier grammar's by dry run.

## Unicode entry by set-value on the phone

**2026-11-16**, iPhone 13 mini (iOS 27.2.1, wired), macOS 27.2.1, Xcode 27.2 (27B52), with the probe app's text field (`probe.text.field`, readout `probe.text.value`). This was the first time the settable query (request type 3, attribute 53) and the set-value request (type 8) were sent over the physical accessibility session; both answered with the shapes seen on the simulator.

| Command | Observed |
| --- | --- |
| `set-value --id probe.text.field 'mañana 🚀 中'` | `status: acknowledged`, `valueMatches: true`, 16 bytes requested and read back |
| `set-value --label 'Probe text field'` with accented Latin, typographic quotes, Japanese, a three-person family emoji and Arabic | `valueMatches: true`, 75 bytes requested and read back |
| `tree` afterwards | The app's own readout reported the same text, 75 UTF-8 bytes, 38 scalars, two edits, field focused |
| `set-value --id probe.touch.summary x` (a static text) | Refused at the settable query, `state=not-sent`; nothing sent |

The clipboard was not involved. Not covered: other apps (SwiftUI fields, secure fields, web views, search fields), text longer than 75 bytes, a field under the keyboard, and the MCP tool against the phone.

## Remaining phone checks: keys, files, waits, prompts and a live MCP session

**2026-11-16**, iPhone 13 mini (iOS 27.2.1, wired), macOS 27.2.1, Xcode 27.2 (27B52), with the 200 ms input drain.

| Check | Observed |
| --- | --- |
| Separate key presses | Twelve typed letters were removed by twelve separate `key backspace` calls, and two separate `key space` calls arrived (iOS turned them into ". ", its double-space shortcut) |
| Taps in Settings | Opening and closing Settings search by coordinate tap worked 30 times out of 30, checked through the tree, and the first tap after switching apps worked 6 times out of 6. One earlier tap on the search field had no effect; it did not recur and is unexplained |
| `wait … --until disabled` / `enabled` | On the greyed-out Personal Hotspot row, by identifier: `disabled` met with `enabled: false`; `enabled` timed out as `not-enabled` |
| `wait … --value` | On the Airplane Mode switch: met for its current value `0`, timed out as `value-differs` for another |
| A label wait on a row whose label includes its value | Matched only the hidden inner text and reported `not-visible`. Use the identifier for such rows |
| `files`, `push`, `pull` | In the probe app's container: listed `Documents`, pushed a small file, listed it, and pulled it back byte-identical |
| `uninstall`, then `build-run` without the provisioning flag | The app left the app list, then was reinstalled and launched using the existing profile |
| `tree` and `press-label` with a system prompt showing | With the paste-permission prompt up, `tree` returned 158 nodes selected by the container hit test, 156 of them owned by SpringBoard, including the prompt's title and both buttons. `press-label` on the decline button was accepted and a wait confirmed the prompt was gone. So the earlier refusal with error 8 was the empty-centre hit test, not a protected prompt |

**Live MCP session** (one `manzanero mcp` process over stdio, eleven requests):

| Tool call | Result |
| --- | --- |
| `wake_device` | `already-awake`, not an error |
| `press_button` home | `dispatched` |
| `screenshot`, default options, Home screen | Inline image 724×1568 JPEG, 155 kB, scale 1.554; the saved PNG is 1125×2436 and 9.1 MB. `auto` chose JPEG because the PNG at that size exceeded 1 MiB |
| `screenshot` with `image_format: jpeg`, `image_quality: 0.6` | 95 kB |
| `screenshot` with `image_max_edge: 800` | 369×800, 47 kB |
| `screenshot` asking for the saved resolution as PNG with a 16 MiB cap | The 9.1 MB PNG itself; the response was 12.2 MB |
| `get_screen` with `image_include: false` | Tree result, `inlineImage.included: false`, no image block |
| `wait_for_element` for a missing label, 2 s | `timed-out` with `isError: false` |
| `tap` with x = 2 | `isError: true` with `structuredContent.error.code: usage` |
| `screenshot` with `image_max_edge: 1` | JSON-RPC invalid-params error before any capture |

Not covered: `handoff` with a real prompt, `set_element_value` on a phone (refused at the time; enabled and run later, see [set-value on the phone](#unicode-entry-by-set-value-on-the-phone)), and anything on a second device.

## Web content in an app's own inset web view

2026-11-22, Xcode 27.2, macOS 27.2.1, the iOS probe's new web screen (`-ProbeWeb YES`, [web probe](../internals/probe-app.md#web-probe)): a `WKWebView` 40 points in from the safe area on every side, below a native label.

- **iOS 27.2 simulator** (`manzanero-research-phone`). The web view sat at (40, 154) and the page's process was the one its `AXRemoteElement` named, reached with `--pid`. The page's remote element came into the host's tree some seconds after launch (11 reads of the tree at about three a second, once). The first `tree --pid` of the page then had its frames relative to the web view ("Top button" at (12, 95) and the web area at (0, 0)); the second, 0.3 s later, had them in screen points ((52, 249), web area at (40, 154)), and every later one too. Reading the host's tree twelve more times over five seconds first changed nothing: the first page read was still relative. So it is the first read of the page, not its age. After the fix (the first page snapshot in a command is read twice), a `press --label "Top button" --pid <page>` sent on the page's first read hit (52, 249) and the label read `web-top`. `scroll --label "Bottom button"` moved the page, as a screenshot showed, but its check failed (`target enabled/visible state is unavailable, changed or unsuitable`): read at once, the target was still hidden in the snapshot while its live attributes said it was shown. With the check reading until the target stops moving, `scroll` to the bottom and back to the top both ended `postcondition-verified`, a press on "Bottom button" after the scroll read `web-bottom`, and `press --label "Web field" --index 2`, `type hola` and `wait --until value --value web-field:hola` all succeeded.
- **iPhone 13 mini** (iOS 27.2.1, on the tool's own tunnel over the cable). The web view sat at (40, 142); the page was the display-centre process, as with Chrome and Safari, and its first `tree` already had screen points ("Top button" at (52, 237)). `press` on "Top button", `scroll` down to "Bottom button" and back up (both `postcondition-verified`), `press` on "Bottom button", then `press --label "Web field" --index 2` and `type hola`: a screenshot showed `hola` in the field and the label `Last: web-field:hola`. The button presses were accepted; their effect was not read separately, since the field's value replaced it.

Not shown: a web view in a third-party app, a page that zooms, a horizontal scroll on a page.

## Hold and act on the phone, and the Apple TV without a person

2026-11-22, late afternoon. The iPhone 13 mini on Wi‑Fi, the probe launched with `-ProbeSystemEdges YES`; the Apple TV 4K (tvOS 27.2) on its paired tunnel.

**`hold` and `release` on the phone** ([design](../guides/gesture-sequences.md#holding-a-contact-across-steps)):

| Batch | Result |
| --- | --- |
| `hold 0.3 0.6`, `tap 0.7 0.6`, `tree`, `release`, `tree` | `completed`; during the hold the probe read one contact down (`active: 1`) after the tap had lifted; afterwards one gesture of two contacts, the held one 2.92 s at (0.300, 0.600), the tap 82 ms at (0.700, 0.600); `release: confirmed-by-barrier`, 17 reports, 10 of them refreshes |
| `hold`, `tap` and no release | `releasedBy: end-of-batch`, confirmed; both contacts ended in the probe |
| `hold`, a 40-second `wait` for an element that does not exist, SIGINT after 6 s | Exit 130, the device quarantined, the held contact ended normally in the probe after 3.9 s |
| `hold`, a short swipe opening Control Centre, `wait --id flashlight`, `press --id flashlight`, `wait … --value Brillante`, `press`, `wait … --value No`, `button home`, `release` | `completed` in 151 s: the contact held 147 s through 617 reports while the flashlight was switched on and off and each state read back; the release confirmed. Two earlier tries failed at the press's second snapshot, with the hold released and confirmed (`releasedBy: failed-step 4`) |
| The same with `press --id wifi-button` | The press `accepted`; the next step found no device, the release `unknown`, the device quarantined; the human owner switched Wi‑Fi on again. The probe had the held contact `cancelled` 0.9 s in, when Control Centre opened |

Control Centre's tree could not be read at first: every request had four seconds to be answered, and with Control Centre open each read of SpringBoard (the display-centre process then) took longer. A snapshot's answer may now take 40 s and a session 120 s (it was 30 s); then a `tree` took 21 s and a `press` in Control Centre 37 s. Its controls carry identifiers that do not depend on the language: `wifi-button`, `airplane-button`, `airdrop-button`, `flashlight`, `orientation-lock`, `cc-volume-slider`, `cc-brightness-slider`.

**The Apple TV 4K, no person needed:**

- The pairing two days after it was made: `tree` over `own-tunnel`, `ownTunnelLink: paired`.
- `record … 180 --backend coredevice --audio` on the tvOS probe's still screen, nothing playing: `recorded`, 180 s of video (49 pictures: a still screen sends almost none) and 179.97 s of sound, 18,011 packets with none lost or refused, 174 receiver reports, no restart.
- Swipe durations, sideways between the probe's text field and its rows, counting only swipes that could move the focus: 0.04 to 0.15 s, 0 of 20; 0.2 s (then the default), 3 of 9; 0.3 s, 9 of 11; 0.4 and 0.5 s, 16 of 16. The default became 0.4 s, and four default swipes between two buttons then moved the focus four times.
- `remote sleep` from the screen saver could not run: with the probe in front and no input for 20 minutes, checked every two minutes by screenshot, no screen saver started. Later the Home Screen was in front instead of the probe, for a reason not seen.

## Phone session of 2026-11-22, afternoon: with the human owner at the phone

The same phone, after the morning's runs, with the human owner's hands for the three checks that need them. No Apple TV command was sent.

**Another viewer.** `record … 90 --backend coredevice`; when the human owner opened Device Hub's screen view of the phone, the recording ended at once as `status: partial`, `stopCause: another-viewer`, a 6.7-second movie that plays (111 frames). Device Hub's view left open then refused the next recording ("Another media session is active; no recording started").

**Sound across a pulled cable, a fault and its fix.** The probe with `-ProbeTone YES` (its flash with each round's first beep), the phone on its cable (`ownTunnel: cable`) at about half volume, `record … 60 --backend coredevice --audio`, the human owner pulling the cable some 20 s in and plugging it back 10 s later. The recording recovered (`status: recorded`, one restart, a 7.0-second gap at 17.8 s), but its sound track was one unbroken 53.3 s run while the picture had the gap: after the restart every beep came about seven seconds before its flash, and the beep spacing broke once (1.24 s instead of 1.6 s) where the sound was spliced. `NativeAudioTrack` placed the restarted sound at its arrival, after the gap, but the movie's AAC writer encodes the samples it is given back to back whatever their times, so the gap vanished. The writer now fills a gap with silence (`NativeVideoEncoder.consumeAudio`). The same run with the fix (an 8.5-second gap at 17.4 s): a sound track of 59.97 s; measured from the movie (each flash's rise in brightness against the onset of each round's first beep), the sound trailed the picture by 48 ms at the median before the restart (11 pairs, 43 to 93 ms) and by −2 ms after it (21 pairs, −90 to +52 ms).

**A full ten minutes of logs.** `logs --seconds 590 --pid <probe> --subsystem <probe's> --level debug` ran its whole time (`stopReason: duration`), 119 records received, the probe's emit set kept.

**A lost network path during input, over the probe.** For the probe to record where a held contact ends, the tool itself cut the phone's Wi‑Fi in one `gesture` while contact 0 stayed down in the probe: the probe's new `-ProbeSystemEdges YES` gives the screen edges back, so a second contact can open Control Centre over it. Three lessons came first:
- Control Centre scrolls between its pages with the same drag that opens it: a swipe from the top edge to half the screen opened it and moved on to its second page. A swipe to 0.15 of the height opens page 1, twice of twice. laia-LLM took the page for unpredictable until the human owner pointed this out.
- With the long swipe, the first tap meant for Wi‑Fi landed on the media tile and opened Music, and the second on the second page's layout; that run ended "Input stopped after cancellation or transport failure", with no network loss, and Wi‑Fi stayed on although laia-LLM first read the failure as the cut.
- `tree` times out with Control Centre in front (`code: timeout`, "Accessibility socket deadline exceeded", in 6 s, on a newly opened connection too): each request has four seconds to be answered. Close Control Centre before reading the app.
With a button for Wi‑Fi that the human owner added to page 1, the short swipe and a tap there switched Wi‑Fi off: the gesture failed after 16 s as `input-outcome-unknown` ("the Apple service barrier was not confirmed"), a `tap` afterwards was refused as `device-quarantined` since that moment, and the human owner turned Wi‑Fi on again. The probe then showed why the release point cannot be seen this way: both contacts ended `cancelled` 0.52 s into the gesture, contact 0 at its own place (0.500, 0.600), when Control Centre took the swipe. iOS cancels an app's touches when Control Centre opens over it, so a Wi‑Fi cut made through Control Centre ends the held contact long before the network goes.

## Phone session of 2026-11-22, morning: the owed runs that need no person

iPhone 13 mini (iOS 27.2.1), unlocked, on the network (`ownTunnelUnavailable`: Apple's MobileDevice framework did not list it, so accessibility went over Apple's tunnel, `serviceDirectory: opened` or `reused-saved-port`), the probe built at that morning's commits and installed with `build-run`. No Apple TV command was sent.

| Check | Result |
| --- | --- |
| `console <probe> --seconds 10 -- -probeLogToken B1 -probeBulk 128` | The first attempt failed in `devicectl` ("process identifier of the launched application could not be determined"); the next ran. 133,349 and 133,165 bytes; each tail exactly 65,536 bytes, the stderr tail ending `end lines=2048`, the stdout tail with devicectl's `App terminated due to signal 2.`; lines end in `\r\n` (devicectl's terminal). `-probeBulk 4096`: `stopReason: byteLimit` |
| `set-value` on the [SwiftUI form](../internals/probe-app.md#swiftui-form-probe) by identifier (`Año café`) and by label (`second`) | `acknowledged`, `valueMatches: true`; the bound value followed, one change each, as on a simulator |
| `record … 60 --backend coredevice`, SIGINT after 12 s | Exit 130; "8.8 s movie of 153 source pictures kept … (partial)" on stderr; the file plays: H.264, 1136 × 2464, 154 frames, 8.84 s |
| `frames --count 1000 --seconds 120` on the still SwiftUI form | `stopReason: count`, 1000 frames in 87.4 s, 173 MB, 1125 × 2436, no restart. Meanwhile, from a second process, `record`, `frames` and `tap` were each refused: "Device is controlled by another manzanero process (pid …, frames) … no input sent" |
| `logs --seconds 590` for a group (bundle and process) at debug, filtered to the probe's subsystem | `stopReason: byteLimit` in under seven minutes: a group streams every process, and 256 MiB (750,900 records) arrived; 12 probe entries kept |
| `logs --seconds 590 --pid <probe>` at debug, unfiltered | `stopReason: entryLimit` (2000) after about five minutes of typing and gestures in the probe, whose frameworks log at debug |
| MCP `capture_logs`, `platform: physical`, `pid`, 20 s, with `press --id probe.log.emit` during it | `stopReason: duration`, the emit set at every level with the private value redacted, `processWatch: devicectl` |
| MCP `press_element`, `by: label`, `text: ^Row 1`, `match: regex`, `index: 2`, on the list probe | Row 10 pressed (rows 1 and 10–19 match; 10 is the second), `probe.list.last` read `row-10` |
| The staggered list (`-ProbeListStagger YES`) | Row 55 in 11 steps down (24 s), row 1 in 45 steps up (60 s), both pressed and recorded |
| The probe's framed page (`-ProbeWebFrame YES`) | The page is the display-centre process, so no `--pid`. `press --label 'Frame button'`, `press --with-value 'Frame input'` then `type hola`, and `press --label 'Page button'`, read back from `Last:` by text recognition (`probe.web.last` is in the app's process, not the page's, so a `wait` there timed out): `web-frame-button`, `web-frame-field:hola`, `web-outer`. A first Page button press with the keyboard up was refused at the live-attribute guard |
| System gestures as edge swipes | Up from the bottom edge (from y 0.999 and 1.0, 0.3 and 0.5 s) over Settings: Settings stayed, as on a simulator. Down from the top-right corner: Control Centre opened. Down from the top-left: Notification Centre opened. From the left edge in Settings › General: back to Settings (the app's own gesture). `button home` closed both centres |
| Three contacts in a real recognizer | In the probe's text field after typing `uno dos`, a three-path `multi-drag` to the left undid ` dos` (`uno`), and one to the right redid it: iOS's text editing took three contacts as undo and redo |

## The phone in landscape: keys, several contacts, frames and a recording

2026-11-22, the iPhone 13 mini (iOS 27.2.1), the probe launched with `-ProbeAllowRotation YES` and the phone turned with `rotate landscape-left` (`tree`: `rot270`, 812 × 375), on the tool's own tunnel over the cable; landscape-right at the end.

- **Keys.** `press --id probe.text.field`, `type "ab cd"` (`probe.text.value` read "ab cd"), then `key backspace`, `key left` twice and `key space`: the field read "ab  c", which is what those keys do. `key return` closed the keyboard.
- **Several contacts.** `multi-tap` with three points at y 0.45 arrived as three contacts at (0.30008, 0.44978), (0.5, 0.44978) and (0.69992, 0.44978); with five points from x 0.2 to 0.8 at y 0.4, as five contacts within 0.0002 of each. `pinch 0.5 0.45 0.2 0.5 0.5` arrived as two contacts moving from 0.39984 and 0.60016 to 0.25 and 0.74507, 21 moves each, in 0.504 s. All in the probe's landscape interface coordinates.
- **`frames` and `record --backend coredevice`.** Three frames and an 8-second movie (129 source pictures), both whole and both in the display's native portrait size: frames 1125 × 2436, the movie 1136 × 2464, with the landscape interface sideways in them. The tool does not turn them; a viewer must.

The phone was turned back to portrait afterwards (`rot0`). Later the same day all four were repeated in landscape-right (`rot90`, 812 × 375) with the same results: the field read "ab  c"; three and five contacts arrived within 0.0002 of their points; the pinch went from 0.39984 and 0.60016 to 0.25 and 0.74507 in 23 moves; three 1125 × 2436 frames and an 8-second 1136 × 2464 movie (126 source pictures), the interface sideways the other way. Not shown: a held key, a recording across a rotation.

## A cable pulled during a long press

2026-11-22, the iPhone 13 mini (iOS 27.2.1), the probe's touch surface, the tool's own tunnel over the cable, the human owner at the phone. A run of `long-press 0.5 0.4 10` was started and the human owner pulled the cable a few seconds later. The first press failed 8 s in (exit 1): `input-outcome-unknown`, `inputSent: possible`, `retry: after-inspection`, "Input stopped after cancellation or transport failure; release was attempted for active contacts or keys". Nothing was repeated. Six seconds later, with the cable back, `readiness` answered and a `tap` was refused before sending: `device-quarantined`, naming the `long-press` and the moment of its failure. A `tree` (own tunnel, cable) read the probe: one gesture, one contact, `began` 1, `ended` 1, `cancelled` 0, `active` 0, the contact `ended` after 6.662753 s from (0.50044, 0.39984), with its end position `[0,0]`. `clear-quarantine` cleared the mark, and a `tap 0.5 0.4` then arrived and ended at its own point, (0.50044, 0.39984). The `[0,0]` end matches the killed owner of 2026-11-17. Not shown: a pull during other kinds of input.

**A lost network path, the same night.** The cable out, the phone on Wi‑Fi (the tool's own tunnel was not up yet, `ownTunnelUnavailable: Apple's MobileDevice framework does not list the device`; input goes through Apple's input service either way). A first run of six 10-second `long-press` all completed, because Wi‑Fi stayed on. Then, at the human owner's request that the tool switch Wi‑Fi off itself, one `gesture` in Settings › Wi‑Fi did both: contact 1 tapped the Wi‑Fi switch at (0.825, 0.391) and lifted at 80 ms, contact 0 stayed down on the header card at (0.62, 0.23) and was sent again every 250 ms until 10 s. It failed 13 s after it started (exit 1): `input-outcome-unknown`, `inputSent: possible`, "Input was attempted, but the Apple service barrier was not confirmed. UI effect and release are unknown". With the cable back, a `tap` was refused as `device-quarantined` with `since` at the failure, and a screenshot showed Wi‑Fi off and Settings otherwise unchanged; Settings records no touches, so where contact 0 was released is not known. `clear-quarantine`, then `press --id wifiSettings.powerToggle` switched Wi‑Fi on and `wait --id wifiSettings.currentNetworkConnected --until visible` met its condition: the phone was back on its network. Not shown: a network loss that comes back within the gesture, the release point of a held contact after a network loss.

## Phone session of 2026-11-21: the day's new commands, landscape and a recording

On the iPhone 13 mini (iOS 27.2.1), the evening of 2026-11-21, at the human owner's word, with the probe app. The tool's own tunnel was not available ("Apple's MobileDevice framework does not list the device"), so accessibility ran over Apple's tunnel (`serviceDirectory: reused-saved-port`).

- **`launch` with app arguments** failed at first: `devicectl` read `-ProbeList` as its own short options and its `-t` took `YES` ("The value 'YES' is invalid for '-t <seconds>'"). `console`'s `-ProbeTone YES` had passed only because it has no lowercase `t`. Both now put `--` before the bundle when the app has arguments, as `devicectl`'s help asks; then `launch … --relaunch --env PROBE_X=1 -- -ProbeList YES` opened the list screen.
- **`--match regex`**: `press --label '^Row 4$' --match regex` was accepted and the probe read `row-4`.
- **`terminate <bundle>`** ended the probe (no ProbeApp process afterwards); a second one said "is not running; nothing was terminated".
- **`double-tap 0.5 0.3`**: the probe counted two gestures.
- **Landscape** (the probe launched with `-ProbeAllowRotation YES`, the phone turned with `rotate landscape-left` and `landscape-right`): `tree` read `rot270` with 812 × 375 bounds; `press --id probe.text.field` was accepted in both turns and `set-value` wrote "landscape ok" into it, so the mapping of hit points to native portrait holds on the phone. `press --id probe.touch.reset` was refused in landscape at the hit check and accepted in portrait: in landscape its centre (406, 269) lies inside the frame of `probe.touch.last-gesture` (y 164 to 284), which answers the hit; a layout overlap of the probe, and the guard doing its job. `probe.log.emit` was refused as not visible: at y 400 it is below a 375-point screen. `rotate portrait` turned it back.
- **`location 40.4168,-3.7038`** and **`location --clear`** succeeded. **`paste`** then **`clipboard`** read back "clip ñ 13m" exactly.
- **`status-bar`** is refused by the phone: "The capability “Simulate Status Bar” is not supported by this device" (CoreDevice error 1001); the command now refuses a device before contacting it.
- **`record … 8 --backend coredevice`** made an 8-second movie as before, with `recovery: {restarts: 0, gaps: [], lastPictureHeldFrom: null}` and the device's stop confirmed. Recovery itself (a stream taken away mid-recording) needs the human owner at the phone and did not run.
- **Later the same evening, the small checks.** `open-url manzanero-probe://from-settings` with Settings in front brought the probe forward with the URL (`1 manzanero-probe://from-settings`) and no prompt: the "Open in Probe?" question had been answered on this phone before. A six-step `batch` (two waits, a press, `settings`, `clipboard`, `screenshot`) and an MCP session (`initialize`, then `get_ui_tree`, `read_settings`, `double_tap`, `press_element` with `match: contains`) all succeeded over Apple's tunnel with the phone off its cable, the network route. In landscape (the probe's list with `-ProbeAllowRotation YES`, `rotate landscape-left`): `screenshot` gave 2436 × 1125 pixels, `scroll --id probe.list.row.30 --search 30` found the row in 5 steps, and a `tap` at that row's centre from the tree made the probe read `row-30`, so touch maps the turned interface too. Not run: an action in flight when the cable is pulled, which needs the human owner at the phone.
- **The cable pulled mid-run**, the human owner pulling it at about 15:06:05 and putting it back some 20 s later. A `wait` on the tool's own tunnel (`ownTunnelLink: cable`) lost its tunnel, was run once more as designed, found the tunnel gone ("Apple's MobileDevice framework does not list the device"), ran over Apple's tunnel instead and answered `timed-out` with the first attempt's error in `retriedAfter`; the three waits after it were back on the cable tunnel. A `record … 240 --backend coredevice` that had delivered 101 pictures failed instead of recovering: the restart first closes the lost session and needs its stop confirmed, and with the phone unreachable it was not ("could not confirm the end of a lost session, so it was not restarted: owned stop=false, stream absent=false"), so by the design's rule no second session was opened and the recording failed after 12 s, its pictures discarded. An earlier run of the same, at 15:00 to 15:02, showed nothing because the cable was pulled after it. After the recovery learnt to wait for the device and stop its lost stream by identifier (options A and B, [recovery](../internals/recording-recovery.md)), a pull 62 s into a run kept a 62.6-second movie as `partial` (before the stop by identifier existed), and a pull 27 s into the next one recovered: a 240-second movie, one restart, a 7.2-second gap, clean final stop.
- **An action in flight when the cable is pulled**, later that evening (17:18 to 17:29, at `6b60bb8`), with the probe's list screen in front and the human owner at the phone. A loop relaunched the probe and ran `scroll --id probe.list.row.60 --search 15`, ten times, each search about 11 s and nearly all of it in flight. The human owner pulled the cable at the phone end twice; the Mac's kernel log gives the times (`0x05ac/12a8 (iPhone): hardware connection lost`):

  | Cable out | Search in flight | The search after it |
  | --- | --- | --- |
  | 17:26:57.6, back at 17:27:17 | Failed once as `input-outcome-unknown`, "Accessibility socket deadline exceeded … stage=search … No automatic retry", subscription stop unconfirmed, route `own-tunnel`, `cable`; not run again | Over Apple's tunnel (`serviceDirectory: opened`, `ownTunnelUnavailable`: "Apple's MobileDevice framework does not list the device"), row 60 found; the next three back on the cable tunnel |
  | 17:28:03.3, back at 17:28:19 | The same, at `stage=live-attributes` | Over Apple's tunnel (`reused-saved-port`), row 60 found; the next three back on the cable tunnel |

  So a `scroll` whose tunnel ends under it fails once and is not repeated, as designed; Apple's connection to the phone read `connected (connectable)` afterwards. A first attempt at 17:18 pulled a cable at the Mac's end: the kernel log shows it was the iPad's (`0x05ac/12ab`), on the same Mac, which the tool sent nothing; the phone's tunnel was untouched. The `batch` across a change of link did not run: three batches of thirty steps (`wait`, `press`, `tree` on rows 1 to 10) all ran on the cable tunnel, 90 results of 90, with no pull during them.
- **A search upward on this list takes four times the steps of one downward.** In the same loops, `scroll --id probe.list.row.1 --search 15 --toward up` from the bottom of the list failed six times of six with "selector not found after 15 search step(s)", while the search down to row 60 took 4 steps every time. On `manzanero-research-phone` the same pair failed the same way, and with `--search 60` the search up found row 1 in 16 steps. The table keeps rows below the screen in the tree and almost none above it, so a step upward moves the list three or four rows and a step downward about a screen. Give a search upward a larger budget.
- **Later that evening (about 19:06), with nobody at the phone**, unlocked, the probe's list screen in front, everything on the tool's own tunnel over the cable. Searches in four directions, each `postcondition-verified`: down to row 60 in 4 steps, up to row 1 in 16 (`--search 30`), right to column 38 in 17 and left to column 2 in 17. `record … 8 --backend coredevice`, the first since the recording loop was moved behind `NativeRecordingLink`: `status: recorded`, 8 s, 133 source pictures, the device's stop confirmed and the stream gone, the tunnel assertion released, `recovery.restarts: 0`. And a still screen for a minute: `frames … --count 1000 --seconds 60` with no `--interval` saved every picture that arrived, 650 in 59.9 s, a median of 98 ms apart and at most 119 ms, none 250 ms or more (the probe's list, unchanged throughout; the display dimmed before the run). The same minute with `MANZANERO_KEEP_STREAM=1` kept 1390 packets, whose RTP timestamps are 0 in the first packets and do not read as a 90 kHz clock, so the gaps were taken from the pictures' arrival on the Mac instead.
- **`frames` and a `batch` across a pulled cable**, about 22:00 that night, at `a9fe7e1` plus the error category below, with the human owner at the phone pulling its cable at the phone end; the Mac's kernel log gives the times. A first `frames` run of 90 s saw no pull (none was made during it). Then `frames … --count 1000 --seconds 120 --interval 250`: the cable out at 22:02:28.9, 7.5 s into the run, and back at 22:02:40.6. The run recovered: `recovery: {restarts: 1, gaps: [{atSeconds: 5.619, seconds: 6.866, reason: stream-ended}]}`, the offsets of the saved frames jump by 6.9 s there, 480 frames, `stopReason: duration`, the last session's stop acknowledged and its stream gone. Then three `batch` runs of thirty steps (`wait`, `press` and `tree` on rows 1 to 10): the first two ran whole on the cable tunnel (60 results of 60), and in the third the cable came out at 22:07:53.2 (back at 22:08:07.7) while step 11, `press --id probe.list.row.4`, was opening its connection: it failed before anything was sent ("Accessibility socket deadline exceeded … state=not-sent, stage=start", `inputSent: none`, `retry: safe`), the batch stopped there with `completedSteps: 10, failedStep: 11`, and steps 12 to 30 did not run; nothing was repeated. The phone was listed on the cable tunnel again afterwards. The failure's category read `unclassified`; the accessibility socket's own failures are classified since (a deadline is `timeout`, [errors](../guides/errors.md#unclassified-sites)).
- **Device Hub taking the stream**, about 22:22 that night: a two-minute `record --backend coredevice` of the probe's list, and the human owner opening Device Hub's screen view of the phone. At 15.5 s the stream ended (`stream-ended`); the restart found the device still running a media session, which was Device Hub's, could not stop its own lost one by identifier (not acknowledged: the device had ended it), and so opened nothing and stopped nothing, as designed. The 15.5 seconds captured were kept (`status: partial`, 257 pictures). The tool does not take the screen back from another viewer. Repeated at 22:43 with the human owner watching Device Hub: the stream ended 3.2 s in, the tool kept those 3.2 s (`partial`, 58 pictures) and opened nothing, and Device Hub's view showed the phone live at once, with no freeze or flicker, stayed live, and controlled the phone.
- **Safari on the phone** (Safari named for this check by the human owner), a `data:` page typed into its address bar in the phone's Spanish – ISO layout (heading "Ready", a field labelled Email, a Send button writing "Clicked " and the field's text into the heading). Unlike Chrome, the page's tree is not rooted at the browser's remote element. On the tool's own tunnel: the default `tree` was the page (process 7977; Safari 6891); `wait --label Send` met; `press --label Email` and `type 'phone ok'`, then `press --label Send`, and the heading read "Clicked phone ok"; `set-value --label Email` was acknowledged and changed nothing (`valueMatches: false`), as in Chrome; `press --id TabBarItemTitle --pid 6891`, Safari's own address bar by the browser's PID, was accepted.
- **An interrupt during a recording.** A five-minute `record --backend coredevice` on the Apple TV 4K (the tvOS probe in front, video only) was stopped from the outside after three minutes, at the human owner's request. It printed nothing more, and the Apple TV kept streaming: `record` was not under the CLI's signal scope, so the interrupt ended the process before its stream was stopped. A one-frame `frames` run on the Apple TV replaced that session and stopped cleanly (owned stop acknowledged, stream absent). Since then an in-process recording is under the signal scope: on the phone, SIGINT eight seconds into a recording printed "Interrupted by SIGINT; stopping native recording", exited 130, and reported owned stop true, stream absent true and the tunnel released ([recording](../guides/recording.md#ownership-cleanup-and-publication)).
- **Picture against sound**, about 22:50, the human owner at the phone: the iOS probe with `-ProbeTone YES` and its new flash (white during the first beep of each 1.6-second round, [probe](../internals/probe-app.md#tone-probe)), rebuilt and installed by `build-run`. The phone's volume was at its lowest and nothing was heard until the human owner raised it. `record … 60 --backend coredevice --audio`: a 60-second movie with a video and a sound track, 1033 source pictures. Measured on the Mac from the movie (each flash's rise in mean brightness against the rise of each round's first beep after 0.35 s of quiet), 19 pairs: the sound came before the picture by 192 ms at the median, and by more as the recording went on, about 96 ms over the first ten pairs and 390 ms over the last ten, across 59 s, some 5 ms a second. So the sound and the picture of a recording with `--audio` drift apart. The run also ended `partial`: the movie ran its full 60 s, but the final stop was not acknowledged although the stream was gone ("Owned media stop is unconfirmed"), and that receipt said `audio: false` although the movie has sound. The human owner then asked for the beeps to stop, and the probe was closed. The movie gave the cause: the picture's rounds were 1.59973 s apart, true to the probe's 1.6 s, and the sound's 1.57322 s, 1.7% short, so the sound track was compressed, not delayed. Each 480-sample piece was placed at its RTP timestamp over 48 000 in floating point, truncated to nanoseconds, and the movie writer skips a piece that starts before the previous one's end; replayed on the Mac, that timing put 104 pieces of 6000 (1.73%) a nanosecond early, and the sound after each skipped piece moved 10 ms earlier. Both times are whole-number arithmetic since (480 samples are exactly 10 ms), with a test of a minute of packets in which no piece starts early; the receipt of a kept recording now carries its sound, and an unconfirmed stop says whether the video or the sound went unnamed. Measured again at about 23:10 with the fix, the beeps and the flash, the human owner present: `record … 180 --backend coredevice --audio` gave rounds of 1.59990 s in the picture and 1.60014 s in the sound, so no drift, and the sound 15 to 87 ms after the picture (median 27 ms, 40 ms over the first ten pairs and 29 ms over the last ten). But the sound track held only 29.68 s of the 180 (2968 packets, none lost or refused): the device's sound stream ended about 30 s after it started, while the probe kept playing; the 60-second run before had beeps only in its first half too. The video stream gets an RTCP receiver report every 100 ms and the sound stream none, and a sender that hears nothing back for about 30 s ending its stream is ordinary RTP behaviour; that is the suspected cause, unconfirmed. It also explains the final stop: "video named: yes, sound named: no", the sound stream having ended already, with no stream left afterwards. The recordings with sound of 2026-11-20 were 8 to 60 s and were not checked for this. Both start requests ask for a 30-second timeout, and only the video was answered. The audio stream's start reply names its RTCP sender and receiver as the video's does; the tool now sends receiver reports for it too, on its own socket, on the video's 100 ms beat (best effort: a failure stops them, not the recording). Checked at about 23:35 with the beeps and the flash: `record … 75 --backend coredevice --audio` gave `status: recorded` with a confirmed stop, 75.11 s of sound (7511 packets, none lost) and 71 receiver reports sent for it; all 47 rounds paired, the sound 39 to 117 ms after the picture (median 53 ms; 63 ms over the first ten and 57 ms over the last ten), no drift. The probe was closed afterwards.
- **`settings`**, at the human owner's word: the read (`settings` without options, `devicectl device info appearance`) gave light, Extra Small, increase contrast off, reduce motion off; `settings --appearance dark --text-size small --increase-contrast on` read back as dark, Small, contrast on; `settings --appearance light --text-size extra-small --increase-contrast off` read back exactly as before.

## Phone session of 2026-11-20: a table row, a moving stream, open-url and logs

**2026-11-20, from about 22:05 local time, at `d0c6209`** (the `logs` changes below on top of it), on the human owner's word for the iPhone 13 mini: iOS 27.2.1, unlocked, no passcode asked, portrait, on its cable. macOS 27.2.1, Xcode 27.2 (27B52). The probe app was built and installed again with `build-run` before the session. Every accessibility command ran on the tool's own tunnel (`serviceDirectory: own-tunnel`, `ownTunnelLink: cable`) unless said otherwise. Only the probe app was used.

| Check | Observed |
| --- | --- |
| `press --id probe.list.row.5` on the probe's list screen (launched with `-ProbeList YES` through `devicectl device process launch … -- -ProbeList YES`) | Accepted, and the probe's label read "Last: row-5" in the next tree and on a screenshot. The first press of a plain `UITableViewCell` row on a phone; the guard of 2026-11-20 for a row's second object let it through |
| `frames` (60 pictures, 200 ms apart, `MANZANERO_KEEP_STREAM=1`) and `scroll --id probe.list.row.55 --search 40` in one MCP session | The scroll ran while the stream did (4 steps, `postcondition-verified`) and its answer came first. A second process could not do the same: the `frames` lease refused its scroll, as designed. 435 packets. The saved frames show the list on rows 13–24, 25–36 and 49–60, each picture whole |
| The kept stream, read on the Mac with `ffprobe` and decoded with `ffmpeg` | HEVC Main, 1136 × 2464, 283 pictures, one key frame at the start and no other picture near its size. Pictures 20, 120, 178 and 280 decoded by ffmpeg are whole, with nothing drawn on top of anything. So on this phone the stream does not use VideoToolbox's resolution adaptation, although the tool's offer still carries it for a phone's display: the iPhone's offer is left as it is |
| `open-url 'manzanero-probe://check?n=1'` with the probe in front | `probe.url` read "1 manzanero-probe://check?n=1". No prompt: iOS did not ask, the probe being the app in front. The prompt case (opening the probe from another app) was not run |
| `logs --seconds 15 --bundle <the probe> --level debug`, with `press --id probe.log.emit` twice from a second process | `--bundle` resolved to the probe's PID and executable. 180 records received (73 kB), 179 kept, all of that PID: 151 debug, 9 info, 15 default, 2 error, 3 fault. The probe's own subsystem had 12, six per press (default, info, debug, error, fault and a `<private>` line), with timestamps in UTC that matched the clock. One record did not parse; its cause was not kept, and the result now names the first failure (`firstParseFailure`). `devicectl`'s process table reached stderr; the queries now pass `--quiet` |
| `logs --seconds 10 --process ProbeApp --subsystem <the probe's> --level debug`, one press | 61 records received, 6 kept, 55 filtered out, none failed to parse, stderr empty |
| The same by `--bundle` with `MANZANERO_OWN_TUNNEL=0` | `serviceDirectory: opened`, Apple's tunnel: 61 received, the 6 lines of the press kept |
| SIGINT eight seconds into a 30-second `logs` | Exit 130 within a second, no result on stdout |
| `logs --seconds 30 --bundle <the probe>`, and `terminate` of the probe's PID six seconds in | The relay did **not** end the stream when the process ended: it stayed open and silent until the 30 seconds were up (`stopReason: duration`, no records). So ending a capture with its app needs a check of the tool's own |
| A mistake before that run | A first try took the PID from a `grep` of `processes` and got the process listed before the probe's, 7265: its stream received nothing, and `terminate` was sent to that PID with its output filtered away, so what 7265 was and whether it ended are not known. It was not in the process list afterwards. The phone stayed awake with the probe in front and reported no probe crash. Take a PID from a parsed result, never from neighbouring lines |

Later that night, with the processes chosen as one, a group or all (decision L) on `b9cc943` with the changes committed after it:

| Check | Observed |
| --- | --- |
| `logs --all --seconds 30 --level debug` keeping nothing (`--match` with text no message has), the phone idle | 16,838 records, 5.9 MB: about 560 records and 200 kB a second. 142 did not parse, all of one shape: a record that ends after its message while its subsystem-size field holds a value (`0x9ba40000` in one from `locationd`). Parsed as a record without subsystem, as the reference does; a second run read 21,240 records with none failing |
| `PidList` on the relay, read with a temporary test | On a fresh socket after the check-in: 433 PIDs. A second `PidList` on the same socket: the relay closed it. A fresh socket each time, while a stream ran on another: answered three times of three |
| One process: `logs --seconds 60 --bundle <the probe>`, the probe terminated six seconds in, its PID checked against its executable first | `stopReason: processEnded` three seconds after the terminate, `processWatch: relay`, on the tool's own tunnel |
| The same with `MANZANERO_OWN_TUNNEL=0` | `processEnded` one second after the terminate, `processWatch: devicectl`, `serviceDirectory: opened` |
| A group, `--bundle <the probe> --process locationd --seconds 15 --level debug`, the probe not running and launched four seconds in | `deviceStream: every process`; 3,026 kept of 12,291 received, none failing to parse: 1,332 from `locationd` and 1,694 from the probe, from its first lines at launch; stopped at the default 1 MiB (`byteLimit`) |
| On the project's simulator `manzanero-research-phone`, booted for it and shut down after | `--process SpringBoard --process backboardd`: the predicate joined them with `OR` and both processes' entries came back. `--all --match a`: `eventMessage CONTAINS "a"`, entries from many processes. Both stopped at 2,000 entries |

Not shown: what a relaunch does to a stream, a stream of minutes, records with unusual fields, a second phone.

## Phone session of 2026-11-17

**2026-11-17, at `01988bf`**, the same iPhone 13 mini (unlocked, portrait, reached over `apple-network-rsd`), macOS 27.2.1, Xcode 27.2 (27B52), `devicectl` 651.32.
**Recording and `frames` after the bridge became packet-only.**

| Command | Observed |
| --- | --- |
| `record <new>.mp4 5 --backend coredevice` | Exit 0, `status: recorded`: 1136×2464 `avc1`, 5 s, 78 source frames, `frameDecoded: true`; every cleanup field confirmed. `rtcp.negotiatedFeedback: disabled`, 5 receiver reports sent, 5 sender reports observed |
| `frames <dir> --count 10` | Exit 0: 10 JPEG files of 1125×2436, first frame after 549 ms, about 45 ms apart; the last frame showed the Home Screen as the screenshot did; cleanup acknowledged |

This is the first live reading of `rtcp.negotiatedFeedback`. It was `disabled` in this one session, so a keyframe request (PLI/FIR) has nothing negotiated to ride on. That reading alone did not say the phone refused: the negotiated value needs both sides, and the stock offer does not ask. The [experiment that asked](media.md#an-offer-that-asks-for-rtcp-feedback) settled it the same night.

**A hold whose sender is killed.** Probe app in front, counters reset.

| Step | Observed |
| --- | --- |
| `long-press 0.5 0.5 8`; `tree` about 2 s in | `probe.touch.summary`: `began 1`, `active 1` |
| `kill -KILL` of that process, then `tree` at once (within about a second) and 10 s later | Exit 137. Both reads: `active 0`, `began 1`, `ended 1`, `cancelled 0`. The gesture lasted 2.29 s and ended as `ended`, with its end position reported as `[0,0]`, where an ordinary tap ends where it began |
| `tap 0.5 0.5` | Exit 1, `device-quarantined`, `inputSent: none`, naming `pid …, long-press`; the summary did not change. The `since` time in the message was the time of this refusal, about 20 s after the kill, not the time of the kill |
| `clear-quarantine`, then `tap 0.5 0.5` | `status: cleared` with the reason; the tap was recorded as gesture 2 |

So this phone ended the contact itself when the sending process died, as the simulator did. Not shown: a held key or button (the plan asked for them only if the contact stayed down), a lost cable or network path instead of a dead process, and an app's reaction to a release at `[0,0]`.

**`set-value` outside the probe app.**

| Field | Observed |
| --- | --- |
| Settings search field (a `UISearchBarTextField` inside SwiftUI's search bar host) | Not addressable: the node has neither label nor identifier, only the placeholder as its value. `--label Buscar` found no match; `--label Búsqueda` (the magnifier image) was refused with `precondition-changed`. Nothing was sent |
| A web form in Chrome (username and password inputs) | `tree` failed twice with `transport-failed`, "snapshot root identity mismatch", and `set-value --label Username` failed the same way at its first snapshot. `tree --pid <Chrome>` returned 115 nodes that stop at `WKContentView`, with no element of the page; `set-value --pid <Chrome>` was refused because the display-centre process is a different one. Nothing was sent. Safari was not tried |
| Settings › Wi‑Fi › Other network, `Nombre` (`UITextField`) | `set-value --id Nombre 'prueba ñ€ 日本 🙂'`: `acknowledged`, `valueMatches: true`, 24 bytes; a fresh tree and the screenshot showed the text |
| The same sheet, `Contraseña` (secure `UITextField`) | `acknowledged` with `valueMatches: false`: 17 bytes requested, 42 read back. The tree value was 14 bullets for the 14 characters sent, and the sheet's join button became enabled. The sheet was then cancelled; no network was joined |

A secure field takes the value but reads back as bullets, so `valueMatches` is false there even when the value arrived. No SwiftUI field with a label or identifier was tried. While navigating, one `press` whose selector had no match reported its subscription stop as unconfirmed: "Accessibility socket closed or reached EOF (stop exchange: 3 ms of 3000, 1 of 32 cleanup frames read)". That is the second such report and the first with the stop's timing. Chrome showed two first-run promotions, which were dismissed with "No, gracias" and "Saltar"; the test page was left open in a tab.

**MCP against the phone, calls sent without waiting.** One stdio `manzanero mcp` session; `initialize`, `notifications/initialized` and seven `tools/call` requests written at once: `press_element probe.touch.reset`, then `tap` and `set_element_value probe.text.field` alternating three times, with different points and values.

| Check | Observed |
| --- | --- |
| Answers | All seven `isError: false`, in the order sent |
| Taps | Gestures 1 to 3 in the probe at (0.3, 0.2), (0.5, 0.3), (0.7, 0.4), in that order, about 2.7 s apart |
| Values | `valueMatches: true` three times; `probe.text.value` ended as `tres 日本 🙂` (9 scalars, 16 bytes), the last value sent |

**`console` with debug lines and a small bound.**

| Command | Observed |
| --- | --- |
| `console <probe> --seconds 6 --os-log -- -probeLogToken S1` | The info, default, error and fault lines were mirrored; the debug line was not. The `.private` value arrived unredacted |
| `console <probe> --seconds 30 --os-log --max-bytes 1024`, with `press --id probe.log.emit` eight times from a second process | Nine sets written. `stderrBytes: 4660`, `stderrTail` the last 1024 bytes ending with set 9, `truncated: true`; stdout (598 bytes) whole, with every flushed and unflushed line |

Debug-level lines therefore do not come through physical `console`. An output above the 64 KiB default or the 1 MiB maximum was not produced: the probe has no bulk trigger.

## Selector by value, detect-layout index, masked read-back and the display note

**2026-11-17, night.** Built that evening and run on the same iPhone 17e simulator with the probe app, except the last row.

| Command | Observed |
| --- | --- |
| `wait --with-value adios --timeout 3` | `condition-met`, selector `by: value`, one match |
| `set-value --with-value adios 'por valor'` | `acknowledged`, `valueMatches: true`; the target was `probe.text.field` |
| `press --with-value 'por valor'` | `accepted` |
| `detect-layout --id probe.text.field --index 1` | Ran as without the index; the plan's selector carries `index: 1`, restore confirmed |
| `detect-layout --id probe.text.field --index 2` | Refused, nothing sent: "The tree has 1 elements with identifier 'probe.text.field'; --index 2 is beyond them" |
| Phone, asleep: `screenshot` | Succeeded as before, and the receipt now carries `displayPower: off` and a `displayNote` saying the image is probably black |

Run on the iPhone 13 mini on 2026-11-22, with the human owner's word: the Settings search field, which has neither label nor identifier and only the placeholder "Buscar" as its value, was pressed with `press --with-value Buscar` (selector `by: value`) and `wait --with-value Buscar --until focused` met its condition; a screenshot showed the field focused with the keyboard up. The search was closed by a tap on its unlabelled close button (Escape did not close it). In Settings › Wi‑Fi › Otra…, `set-value --id Contraseña` with a 10-character dummy value was `acknowledged` with `valueMatches: null`, `readBack: masked`, `maskedLengthMatches: true` (30 UTF-8 bytes of bullets read back); the sheet was cancelled and the phone stayed on its network. Later that day, `press` on an element wider than the display ran too, with the probe's zooming web page (`-ProbeWebZoom YES`): the field, 271 points wide before, was focused by a press and iOS zoomed in until it was 361.2 points wide from x 56.0, its right edge 42 points past the 375-point display and its centre on it; a second `press --label "Web field" --index 2` in that state was `accepted` with that frame, and `type zoom` then put "zoom" in the field (screenshot, and the native label `Last: web-field:zoom`). Still unit tests only: a selector action with the PID of the process hosting the display-centre one, and the categories of errors that are not this tool's own.

## Web content on the phone

**2026-11-17, later the same day**, same phone and host, Chrome with public test pages. This follows the web form failure in the session above.

**Cause.** With the failure made to say what it found, three reads in a row reported: asked for application pid 4802, and the snapshot's root was pid 3919 (Chrome), not an application element, class `AXRemoteElement`, with one child. The first read after the page loaded had selected Chrome itself and succeeded with 135 nodes ending at `WKContentView`; from the second read on, the display centre belonged to the content process. So the page's tree was arriving all along, under the browser's remote element, and the normalizer refused its root. It now accepts that shape ([web content](../guides/direct-accessibility.md#web-content)).

| Command, after the change | Observed |
| --- | --- |
| `tree` on the login form page | Exit 0, `application.pid` the content process, 32 nodes: the remote element, `WKAccessibilityWebPageObject`, then the page's headings, text, both fields and the button, with frames |
| `set-value --label Username tomsmith` | Refused as ambiguous, listing three matches (the HTML label, the field and the label's text); no web node carries an identifier. Nothing sent |
| `wait --label '<icon> Login' --until visible`, then `press` with the same label | `condition-met`; press `accepted`, and the page reloaded with its "Your username is invalid!" banner. The label begins with a private-use icon character (U+F090), so `' Login'` alone has no match |
| `tree` right after that reload | Chrome's own tree again (135 nodes): the first read after a page load selected the browser |
| A search page: `tree` twice | Both selected the content process, 131 nodes; almost every link's label appears twice, on the link and on its text |
| `set-value --label 'Buscar con DuckDuckGo' 'prueba ñ€ 日本'` on its search input | `acknowledged`, `valueMatches: false`: the input kept its placeholder. Web inputs report themselves settable but did not take the value |
| `press` with that label, then `type --layout spanish-iso 'prueba ñ'` | The field took focus with the keyboard up; the tree read the input's value as `prueba ñ` and the screenshot showed it |

**`--index`, added the same afternoon** ([guide](../guides/direct-accessibility.md#current-guarded-native-press)), on the login form again:

| Command | Observed |
| --- | --- |
| `wait --label 'Login Page' --index 1` | `condition-met`; the receipt's selector carries `index: 1` |
| `press --label Username` | Refused as before, the message now ending "or by its position in this list with --index" |
| `press --label Username --index 2`, then `type --layout spanish-iso tomsmith` | `accepted` on the 343×33 field, the second of the three matches; the tree read the field's value as `tomsmith` |
| `press --label Password --index 2` with the keyboard up | Refused, nothing sent: "target is not wholly inside the primary display". Focusing the first field had zoomed the page, and the Password field was 392 points wide on a 375-point display |
| `scroll --label Password --index 2` | `nativeResult: true`, `postcondition-failed` (the target's visible state did not hold); the page moved |
| `tap` at the Password field's frame from a fresh tree, `type` the page's published test password, `press` the Login button | The tree read 20 bullets in the field; the site answered "You logged into a secure area!" |

Two earlier attempts in this run failed through the operator's own script, not the tool: one went on typing after the refused press, and one tapped at a frame read before the scroll had moved the page. Chrome's password manager showed a breach notice for the published test password, dismissed with "Entendido". `--index` has not been run on a simulator or through MCP on a device; unit tests cover both parsers. Later: `detect-layout --index` ran on a simulator, on a field without a duplicate ([record](#selector-by-value-detect-layout-index-masked-read-back-and-the-display-note)).

Not shown: Safari, an app's own `WKWebView`, a page with frames, and whether the first read after a load always selects the browser. One of the two presses reported its subscription stop unconfirmed (3 ms, one cleanup frame), the third such report of the day among about thirty selector commands; the others, including failures, were acknowledged.

## Direct physical input

**2026-11-12 through 2026-11-14 — project-owned in-process Apple backends.**

| Operation | Observed result | What remains unproven |
| --- | --- | --- |
| Home | Settings → Home in separate CLI/MCP checks; one later recording captured the transition | Every dispatch, other buttons, exact release |
| Tap/drag | Opened Settings, scrolled lists and navigated after fresh observation | Generic hittability/delivery, rotations, all apps |
| Long press | A 0.8-second Maps-icon hold opened its context menu through CLI/MCP | Universal timing threshold, failure release |
| Two-contact movement | Spread/inward pinch visibly changed Maps zoom through CLI/MCP | General independent paths and all recognizers |
| Timed schedules | Sampled swipe moved Home → App Library; repeated taps and a staggered two-contact spread zoomed Maps | Exact timestamps/individual lifts, broad contact patterns |
| Multi-tap / larger multi-drag | Two-contact MCP tap changed Maps zoom; three/five-path calls completed dispatch/barriers | Independent three/five-contact recognition; four-contact effect |
| ASCII typing | Mixed case, digits and shifted punctuation appeared in Settings search through CLI/MCP, then were cleared | Full layout/punctuation/field and maximum-length coverage |
| Unicode paste / Backspace | Synthetic accented/emoji/CJK text inserted after separate explicit paste-prompt approval; Backspace removed the final character | Other app/permission/layout states; rollback or release on failure |

Maps first-run preparation included explicit temporary permission/onboarding choices during testing. The tool does not automatically approve such prompts. Paste left the clipboard replaced with synthetic text.

Material negative results remain relevant:

- Some taps at visible General text and one Home call had no visible effect despite successful receipts.
- Scrolling and choosing a new target from a fresh image led to later successful navigation. The cause of the earlier misses was not isolated; an overlay was not proved.
- A three-contact attempt opened a place card rather than establishing its intended spread.
- Larger-contact screenshots did not prove independent tracking of every contact.

The project added a readiness barrier before ordinary button down events after mixed outcomes. Later Home checks succeeded, but that does not prove general reliability.

Key direct checkpoints: `5131483`, `98b5db5`, `0250200`, `49aa19a`, `1496281`, `f623d5b`, `6e9be0b`, `4f38e85`, `fb8c29c`, `3dbf7f2`, `1db8c86`, `e8c609f`. Contracts and limits are in [physical input](../guides/native-input.md), [multitouch](../guides/multitouch.md), [sequences](../guides/gesture-sequences.md) and [typing](../guides/physical-typing.md).

## Input cancellation and process shutdown

Local injected clocks/sinks verify full prevalidation, stop-before-future-events, release at last attempted positions, key/modifier release ordering, pre-cancelled no-send behavior and no duplicate release after balanced completion. A real Swift task cancelled during a long keyboard gap interrupted the synchronous scheduler. These establish attempted host ordering, not delivered contacts.

Scoped live iPhone checks cancelled nine-second holds/gestures after about two seconds. Follow-up readiness responses arrived before the uncancelled operation could finish. Screenshots were measured separately because Apple capture latency could hide early cancellation; one initial combined timing check failed and was retained as a failed timing check.

Owned CLI SIGINT/SIGTERM and MCP EOF/SIGINT/SIGTERM hold tests exited normally with 130/143 or EOF 0 after early interruption, without a late normal success response. Context-menu images established that some hold occurred, not exact delivered duration or release.

The MCP registry closes admissions, cancels and drains owned tasks. Local tests cover late admission, repeated shutdown, pending elicitation and the 30-second grace/force-exit path. Force-exit expiry itself was not demonstrated on a live device.

Checkpoints: `63f1c27`, `b34ae14`, `181d699`, `9087b03`. SIGKILL, crashes, cable loss, blocked synchronous calls, interrupted setup, cross-process ownership and quarantine after uncertain release remain unresolved. Text/clipboard changes are not rolled back.

## Quarantine after an uncertain release

**2026-11-17**, `manzanero-research-duo-fold` (iPhone Duo, iOS 27.2, folded), headless; host macOS 27.2.1, Xcode 27.2. Settings in front, then the [probe app](../internals/probe-app.md). No physical device was contacted. Behaviour: [quarantine](../guides/native-input.md#quarantine-after-an-uncertain-release).

| Command | Observed |
| --- | --- |
| `long-press 0.5 0.5 8`, SIGINT after 2 s; then `tap 0.5 0.5` | Exit 130 with the interruption diagnostic; the tap was `dispatched`: an interrupted input releases and leaves no mark |
| `long-press 0.5 0.5 8`, SIGKILL after 2 s; then `tap`, `key escape` | Exit 137; both refused: `code: device-quarantined`, `inputSent: none`, `retry: after-action`, `action: clear-quarantine`, naming `the previous owner (pid …, long-press) exited without releasing the device` and the time |
| `tree`, `screenshot` while quarantined | 103 labels; exit 0: observations and captures still run |
| `clear-quarantine`, then `tap`, then `clear-quarantine` again | `status: cleared` with the reason; `dispatched`; `status: not-quarantined`, `reason: null` |
| Probe app in front: `long-press 0.5 0.5 8`, SIGKILL after 2 s, then `tree` about 10 s later | `probe.touch.summary`: `began 1`, `ended 1`, `cancelled 0`, `active 0`: the simulator ended the contact itself after the sending process died |
| `clear-quarantine` as the first command after a kill, in the first version | `not-quarantined`, because only a new owner looked for the dead owner's note; the next input would then have been refused. `clear-quarantine` now looks for it too (unit-tested; in the live repeat the mark had already been written by a refused input) |

Not shown: anything on a phone, including whether it keeps a contact down after its connection closes; a failure that the bridge reports as an unknown outcome (only injected in tests); an MCP server killed mid-input.

## MCP calls sent without waiting

**2026-11-16**, `iPhone 17e` simulator (iOS 27.2) with Settings in front; macOS 27.2.1 (26B131), Xcode 27.2 (27B52), Swift 6.4.2, MCP Swift SDK 0.12.1. Each session was a fresh `manzanero mcp` process driven by a script that wrote JSON-RPC lines to its stdin and read its stdout; the same script ran against the binary before and after the change ([contract](../guides/mcp.md#calls-sent-without-waiting)).

| Sessions | Before | After |
| --- | --- | --- |
| `initialize`, `notifications/initialized` and one `tools/call` written at once, without waiting for the `initialize` answer: `list_keyboard_layouts` ×10, `list_displays` ×15, `doctor` ×10 | 7 of 35 answered (0, 5 and 2); the rest got no response at all within 5–20 s | 35 of 35 answered |
| The same with the `initialize` answer awaited first (`list_keyboard_layouts` ×10, `list_displays` ×15 and ×5, `doctor` ×1) | 26 of 26 answered | 5 of 5 answered |
| `long_press` (1.5 s), `tap`, `get_ui_tree`, `tap` written at once to the simulator; correct when every call succeeded, the three mutations were answered in the order sent and the tree after the tap sent before it | 19 of 30 correct; in 11 a later call finished first, such as the second `tap` before the first (`[1, 3, 4, 2]`) or the first `tap` before the long press (`[2, 1, 3, 4]`) | 30 of 30 correct |

Cause of the missing answers: the SDK starts each request in a task of its own, so a call could reach its strict initialization check before the `initialize` handler had recorded the session; the SDK discards that rejection instead of answering it. Clients that await the `initialize` answer never met it, which is why a pause after initialization hid it; the earlier session [fed from a file](simulators.md#the-new-tools-over-mcp) did not wait. Cause of the order: the same per-request tasks. Local tests now cover both through a raw in-memory client: requests written behind a held `initialize` are answered, and with a fake command service, per-device order, observations that wait for earlier mutations, an earlier wait that does not hold up a later tap, cancellation of a waiting and of a running call, a capture that lets later input run, a pending handoff that releases its device, and shutdown of waiting calls. With the ordering disabled, four of those tests failed. Pipelined `fold_device` on the Duo and pipelined calls to a physical device were not run.

## Physical accessibility and screen understanding

## Current native route

**2026-11-13/14 — Apple Network/RemoteXPC plus raw AX DTX.**

Diagnostic, CLI and real MCP captured 106 Settings nodes through explicit-PID and omitted-PID selection. A fresh screenshot matched the tree's logical geometry; MCP `get_screen` returned the native tree plus PNG.

The normalizer and guards have local coverage for bounded iterative decoding, node/depth limits, foreign references, target/status mismatches, opaque-token handling and non-atomic root rechecks. An unrelated type-11 notification with non-finite data motivated routing by bounded metadata before expanding matching responses.

A CLI identifier press navigated General → Información; a real MCP label press navigated back. Separate images verified those effects. The normal receipt still reports native acceptance rather than generic UI effect.

A CLI scroll moved a Settings row from outside/near the bottom into view. A later real MCP already-visible case returned native false with unchanged geometry and a passing visibility/hit postcondition. Subscription disable acknowledgement was unconfirmed in that MCP call, while tunnel release was acknowledged. Useful result data did not become cleanup proof.

Checkpoints: `dc85a7f`, `3e286f4`, `ded174a`, `86f0f57`. Broader apps, overlays, rotated/multiple displays, secure content, stable reusable handles and interruption recovery remain incomplete. See [native AX](../guides/direct-accessibility.md).

## Earlier transport/decoder failures

CoreDevice named AX sockets failed before subscription with error 4000, later exposing underlying POSIX 83 (`EDEVERR`). Raw RSD lookup/browse returned zero services even when Apple's inventory advertised AX. Apple `remotectl netcat` also failed before a DTX frame.

One early directory response succeeded, but later connected-FD/control attempts returned `Connection invalid`. Retaining an acknowledged tunnel assertion and copying service mode/version flags did not repair them. Generic TLS-renegotiation logs and differing Apple-tool entitlements did not establish a cause or justify changing phone settings.

Installed caller inspection later identified the unstarted-Network/mode-2 directory bootstrap, which succeeded. Earlier failed modes remain failed diagnostics, not fallbacks. See [transport](../internals/transport.md) and [protocol provenance](../internals/accessibility-protocol.md).

A synthetic deeply nested archive reproduced stack overflow during development; bounded iterative traversal replaced recursive expansion. DTX object/error kind mapping and low-byte auxiliary-tag interpretation were corrected against independent fixtures/references. Parser success alone did not establish a live tree.

## Screenshots and OCR

Awake/unlocked physical PNG capture succeeded at 1125×2436. Initial black captures preceded confirmed wake/unlock; their exact cause was not isolated. An earlier OCR attempt failed with `Failed to create CVPixelBuffer`.

Direct Vision OCR later recognized visible Spanish Settings labels with visually checked normalized bounds. One OCR-guided navigation opened Display & Brightness. Coordinate misses listed above show why text regions cannot be treated as hittable selectors.

The 120-second cooperative OCR deadline, cancellation draining and retained-image fallback have local tests. It is not a hard native cancellation bound. See [screen inspection](../guides/screen-understanding.md).

## Keyboard layouts on the phone

**2026-11-16, at `8d0ec20`**, iPhone 13 mini (iOS 27.2.1, wired), macOS 27.2.1, Xcode 27.2 (27B52), the probe app's text field. No hardware keyboard has been attached to this phone and its hardware-keyboard setting was not changed or looked at; its interface language is Spanish. Before each run the field was emptied with `set-value … x` and `key backspace`; the result is the probe's own readout.

| Command | Requested | Read back |
| --- | --- | --- |
| `type` (default `us`) | `Ab9!z;[ ~"<>? mañana café über ß €` | ``Ab9!zñ`>¨;:_ ma nana caf€e. uber ∫ ˝``: wrong from the first punctuation on |
| `type --layout spanish-iso` | `Año Ñandú ¿Qué? ¡Sí! €5 ç <º> @# à ü` | The same text exactly (dead acute, grave and diaeresis; Shift; Option) |
| `type --layout spanish-iso` | `Ab9!z;[ ~"<>? mañana café über` | The same text exactly |
| `type --layout latin-american` | `<>≤ \|°¬` | `<>≤ ºª\`: the phone is not on that layout, as expected |

What this shows:

- **This phone applies the Spanish – ISO layout to key events**, although nobody chose it; it probably follows the phone's language. The default `us` is therefore wrong on it for most punctuation. Letters, digits and `!` are the same in both layouts, which is why the earlier US-only checks in Settings search looked right.
- Shift, Option and dead keys work on a phone, and the key left of Z (`<`, `>`, `≤`) arrived, so the phone uses the ISO keyboard type like the simulator.
- A wrong layout name types wrong text with exit 0, as documented; the receipt says `deviceLayout: not-read`.

Not covered: changing the phone's layout in Settings (and whether that section exists without a keyboard attached), any layout other than Spanish – ISO, other phones, and MCP `type_text` with a layout against the phone.

Later: the second point's inference was wrong. On 2026-11-27 Settings read this phone's keyboard type as ANSI, and Spanish – ISO types the same under every type, so the key left of Z says nothing of the type ([record](#the-hardware-keyboards-type-row-and-a-layout-after-the-service-is-gone-2026-11-27)).

## A web view embedded in native content

**2026-11-25, evening**, the iOS probe's new `-ProbeWebEmbedded YES` screen: a label at the top, a native button at the screen's centre and a 220-point `WKWebView` along the bottom, as many apps embed one, so the app and not the page holds the display centre. On `manzanero-research-phone` (iOS 27.2) and on the iPhone 13 mini (iOS 27.2.1, the tool's own tunnel on the cable).

| Step | Observed |
| --- | --- |
| `tree`, simulator and phone | The app's native elements and the web view as one opaque element. The first read on the simulator had no page yet; the second, and the first on the phone, had the web view's remote element naming the page's process (`externalProcessReference: true`) |
| Simulator: `press --label "Top button" --pid <page>`, `press --label "Web field" --pid <page> --index 2` and `type hola` | Each accepted (`explicit-pid-shown-by-frontmost-or-centre-hit`); the probe read `web-top`, then `web-field:hola` |
| Simulator: `scroll --label "Bottom button" --pid <page> --search 30`, then `press` | First `postcondition-failed` and a refused press: the keyboard the field had raised covered the whole web view. After `press --label Done` (the keyboard's bar, in the app's tree, not the page's): `postcondition-verified`, the press accepted, the probe read `web-bottom` |
| Simulator and phone: `press --id probe.web.native` | Accepted; the probe read `native` |
| Phone: `tree --pid <page>` | The page's tree, the "Top button" in it |
| Phone: `press --label "Top button" --pid <page>` | Refused before anything was sent: "requested PID differs from display-centre process and does not host it". On a phone `--pid` may name only the display-centre process or the one that hosts it, and an embedded page is neither |

So on a simulator an embedded page was read and acted on like any page, and on a phone it could be read and not acted on: the simulator's wider `--pid` rule (a process one of the foreground app's remote elements shows, with a frame) was the human owner's decision of 2026-11-21 for simulators only.

**Later that evening the human owner extended that rule to phones and iPads** (not an Apple TV). On the iPhone 13 mini, the probe relaunched on the same screen: `press --label "Top button" --pid <page>` accepted with `selection: explicit-pid-shown-by-centre-hit-test` (`web-top`); `press --label "Web field" --pid <page> --index 2` and `type hola` (`web-field:hola`); `press --label Done` to close the keyboard; `scroll --label "Bottom button" --pid <page> --search 30` `postcondition-verified` and its press accepted (`web-bottom`); `press --id probe.web.native` (`native`). Every action on the page went through the same guards as before, the hit test at the target's centre included.

## A second iPhone: the iPhone 17 Pro Max, inside the probe

**2026-11-25, afternoon**, the iPhone 17 Pro Max (iOS 27.2.1) on its cable, named by the human owner for the second-iPhone run under the iPad's privacy rule: the iOS probe installed by `build-run` with the signing already on the Mac (no registration needed), every step inside the probe, captures deleted after reading, the probe uninstalled after the run. Accessibility went over the tool's own tunnel (`serviceDirectory: own-tunnel`, `ownTunnelLink: cable`).

| Step | Observed |
| --- | --- |
| `test:probe-touch --repeat 5` (the built-in plan of 14 actions: taps at three points, a long press, a swipe, a drag, a pinch, two- to five-contact taps, a three-path drag and two gesture sequences), with the 200 ms input drain | 70 of 70 delivered, each with its contact count and the right number down at once; start positions within 0.0001 of the plan and hold times within −0.004 to +0.015 s; the probe counted 145 contacts began and 145 ended, none cancelled or unmatched, nothing dropped from its log; 380 s |
| `press --id probe.text.field`, `type " hello 17"`, `set-value --id probe.text.field "Año ¿qué?"` | `set-value` gave the field exactly `Año ¿qué?`, and typing after it gave `Año ¿qué? hello 17` |
| `screenshot` | 1320 × 2868, `blankImage: false`, the probe whole |
| `record … 5 --backend coredevice`, before a fix | Failed at the first picture: the stream negotiated 1328 × 2880 and coded 1328 × 2896. 2880 rows are already on a 32-pixel boundary, and the decoder accepted only padding up to that boundary |
| The same after the fix (a larger coded size is accepted when it is whole 16-pixel blocks and at most 32 pixels more, `NativeHEVCDecoder.acceptsCodedDimensions`) | `status: recorded`, 86 source pictures in 5 s, a movie of 1328 × 2896 showing the probe whole with nothing stray at the bottom |
| `batch` `[["hold","0.3","0.6"],["tap","0.7","0.6"],["release"]]` | Completed; the probe's last gesture was two contacts, the held one at (0.300, 0.600) for 0.436 s and the tap at (0.700, 0.600) for 0.081 s inside it |

So the 200 ms input drain chosen on the iPhone 13 mini delivers every planned touch on a second, newer phone too, and every command family tried there works inside the probe once the recording accepts this phone's coded size.

## First run on a physical iPad: the iPad mini (6th generation)

**2026-11-24, evening**, an iPad mini (6th generation) (iPadOS 27.2.1), on its cable, with the human owner's word for each step: the device has top privacy restrictions, so everything ran inside the probe app, every capture was deleted after reading, and nothing else on it is recorded here.

| Step | Observed |
| --- | --- |
| `details`, `readiness`, `devicectl device info displays` | Developer mode on, display on, no passcode required. The panel is mounted natively landscape: `nativeOrientation: rot270`, `currentOrientation: rot90`, bounds 2266 × 1488 pixels while held in portrait |
| `tree` | Refused before reading anything: "Invalid, ambiguous or unsupported primary display geometry", since accessibility took every panel as natively portrait. Fixed the same day: the interface's turn is the sum of the two orientations, as touch already took it, and a sideways panel's bounds are read the other way round |
| `tree` of the probe after the fix | On the tool's own tunnel over the cable (`ownTunnelLink: cable`); display 744 × 1133 points, `rot0`; the probe's elements with their frames |
| `press --id probe.touch.reset` | Accepted: the hit-test mapping is right |
| `test:probe-touch` (`--no-pull`, readouts only) | All 14 actions of the built-in plan delivered: taps, a long press, a swipe, a drag, a pinch, two to five simultaneous contacts, sequences; worst start error 0.0003 of the screen |
| A four-path `multi-drag` | iPadOS cancelled all four contacts after 0.095 s, as on the iPad simulators |
| `type 'Hola iPad 123'`, `set-value 'añadido ñ €'` in the probe's field | Both exact |
| The probe relaunched with `-ProbeAllowRotation YES`, `rotate landscape-left` | `tree`: 1133 × 744 points, `rot270`; `press --id probe.touch.reset` accepted; a tap at (0.25, 0.4) recorded at (0.250, 0.400) |
| `record` 5 s, `frames --count 1` (deleted at once) | 94 frames, no restart; the frame 2266 × 1488, not black |
| `rotate portrait`, the probe closed | |

The probe app, put there by an install interrupted before the human owner set the rule of asking first, was uninstalled afterwards at the human owner's request; the app list no longer has it.

## Biometrics on the phone: no type to control

**2026-11-24, 19:45**, the iPhone 13 mini (iOS 27.2.1), on the human owner's word, unlocked, with no Face ID enrolled.

| Step | Observed |
| --- | --- |
| `settings --biometrics state` | devicectl: "WARNING: Device does not support any biometrics" on stderr; `outcome: success`, `biometrics: []` |
| `settings --biometrics on`, once | "Device does not support any biometrics, nothing to do" on stderr, yet `outcome: success` and `enabled: true` in the JSON: a reader of the result alone would believe Face ID had been enabled. Fixed the same day: an empty `biometrics` list makes the result say `biometricsSupported: false`, `changed: false` and why (`biometricsNote`) |
| `settings --biometrics off`, `state`, with the fix | `changed: false` and `biometricsSupported: false` with the note; nothing on the phone changed |

So `devicectl device settings biometrics` controls no biometric type on this phone, although it has Face ID hardware: the enrolment it switches is a simulator's (and perhaps an internal device's), and a real prompt on a phone needs a face enrolled by a person. No prompt was raised and nothing was put back, since nothing had changed.

## StandBy on the phone, refused by the device

**2026-11-24, 19:25**, the iPhone 13 mini (iOS 27.2.1), on its cable and charging.

| Step | Observed |
| --- | --- |
| `button lock`, then `wake --no-dismiss` | `awake-locked`: the lock screen, display on |
| `settings --standby show --standby-seconds 10` | Refused by `devicectl`: "The capability 'StandBy' is not supported by this device" (CoreDevice error 1001, `CapabilityFeatureIdentifier = com.apple.coredevice.feature.standby`); the phone's `details` list no such capability |
| `button home` afterwards | The receipt's `lockNote`: a passcode is required. The phone has one set, so locking it left it locked until the human owner unlocked it by hand |

So `settings --standby` does not apply to this phone; a device whose capabilities include `com.apple.coredevice.feature.standby` is needed to see it work. Before locking a phone, read `readiness`'s `passcodeRequired` and the lock state: the tool does not enter passcodes.

## Phone session of 2026-11-24: handles, the cost of a tree, symbols and VoiceOver

**2026-11-24, morning**, the iPhone 13 mini (iOS 27.2.1) on its cable, display on and unlocked, the probe in front; every accessibility command ran on the tool's own tunnel (`serviceDirectory: own-tunnel`), on the human owner's word to go on with the owed phone checks.

| Step | Observed |
| --- | --- |
| Two `tree` reads | The same 14 handles in both |
| `press --handle <reset button>` | Accepted, `by: handle`; the probe's session changed from `2b29b2dddced17f5` to `8e7c92be603a45a8` |
| `launch --relaunch`, then `press --handle` with the old handle | Refused, `ambiguous-or-missing-target`, `inputSent: none` |
| `wait --handle <new> --until visible`, `wait --handle <old> --until gone` | `condition-met`, `visible` and `absent` |
| `set-value --handle <text field> "handle ok"` | Acknowledged; `probe.text.value` read `"text":"handle ok"` |
| Three `tree` reads timed, with stage timings added for the run and removed after | 2.6 to 3.8 s each: opening (identity query, tunnel, accessibility connection) 0.43 to 0.49 s, the subscription 0.30 to 0.52 s, the snapshot 0.09 to 0.35 s, the unsubscription under 0.01 s, and about 1 to 1.5 s for the rest of the work, the two display queries and the foreground checks; one `devicectl` query 0.2 to 0.25 s |
| `build-run … --configuration Release --build-timeout 900` | Built, installed and launched the probe; one progress line, "build-run: 10 s, 9 steps, now SwiftCompile ProbeApp-dependencies-1.json", which named a dependency file instead of the source (fixed the same day: a source file's name is preferred) |
| `console … -- -probeCrash trap`, then `last-crash --symbols <the build's .dSYM>` | The first read found nothing: the device wrote the report a few seconds later. The second found it (`SIGTRAP`), matched the dSYM's UUID to the `ProbeApp` image, resolved 2 frames, `symbolicated: true`. The report itself already named both frames (a closure and a thunk), since the Release build is not stripped, and `atos` gave no file or line for them (`<compiler-generated>:0`): on this crash `--symbols` added nothing a person could use. A stripped build (an archive) is where it would |
| `settings --voiceover on`, `tree`, `settings --voiceover off`, `tree` | Each answered success; the Home Screen's tree (the probe had crashed) read 166 nodes with VoiceOver on and 158 after. A first switch-on left VoiceOver's "Gestos de VoiceOver" explanation on the screen, dismissed with `press --label Aceptar`, and then its "VoiceOver quiere enviarte notificaciones" permission prompt, answered `press --label "No permitir"` on the human owner's choice; the Home Screen was clean afterwards |

So for durable sessions a kept accessibility session would spare a tree the connection and the subscription, about 0.5 to 0.7 s of 2.6 to 3.8 s, a fifth.

## A keyboard service created on the phone, and no software keyboard to hide

**2026-11-26**, iPhone 13 mini (iOS 27.2.1) over the network, macOS 27.2.1, Xcode 27.2 (27B52). The question, from the human owner: can a physical device be made to count a keyboard as attached, as a simulator can ([record](simulators.md#a-simulated-hardware-keyboard-hides-the-software-keyboard)), so that its software keyboard stays away? Run with the opt-in check `KeyboardServiceProbeTests` (the bridge's `ADCProbeKeyboardService`), which sends no key.

**The software keyboard was not there to begin with.** With the probe in front and its text field focused, by `press --id probe.text.field` and again by a `tap` on the field (the readout said `focused: true`, the caret showed, and iOS drew its AutoFill bubble above the field), the screenshot showed no keyboard. A `tap` at 0.15, 0.80, where a key would be, arrived in the app as a touch (the probe's `began` went from 1 to 2) and the field stayed empty, so no keyboard was on the screen, not merely missing from the picture. Settings › General › Keyboard had no Hardware Keyboard row at that moment. Why the keyboard stays away is not established; the phone had not been looked at before the first of that day's commands.

**What the device's Universal HID service lists.** Five services: the touchscreen (257), `CoreDevice keyboard` (512), `CoreDevice mainScreenButtons` (1026), `CoreDevice avpCustom` (1280) and `CoreDevice touchscreenGesture` (1281). Apple's own keyboard service has its usages blanked: `PrimaryUsagePage` 0 and `PrimaryUsage` 0, a `DeviceTypeHint` of `Keyboard`, and the real pair (Generic Desktop 1, Keyboard 6) kept aside under `_CoreDevice_originalUsages`.

**A keyboard service with its real usage is created on request.** `createService` with the touch-pad request's shape and the pair 1, 6 (`_ServiceID` 0x701, `Product` "Manzanero keyboard") answered `serviceID: 1793`, and the list then had a sixth service, `CD-Manzanero keyboard`. The connection was held for 75 s and did not fail.

| When | Settings › General › Keyboard | Probe field focused |
| --- | --- | --- |
| Before | No Hardware Keyboard row | No software keyboard |
| While the connection was held | A row with the identifier `Hardware Keyboard` (the phone is in Spanish: "Teclado físico") | No software keyboard |
| After the connection closed | The row was gone | No software keyboard |

So iOS counts that service as an attached hardware keyboard for as long as the connection that created it stays open, and takes it away with the connection. The row was not opened, and no key was sent through the new service. No report was written on the phone during the run (`reports list` afterwards).

What this leaves: a `hide-keyboard` for a device has nothing to hide on this phone as the tool finds it; and the hardware-keyboard layout checks that were closed for want of an attached keyboard have a way to be run, with a held keyboard service standing in for one.

Later: the probe's UIKit field has an empty input view on purpose ([probe](../internals/probe-app.md)), so it never shows a software keyboard on any device; the same evening the phone showed its software keyboard in the probe's SwiftUI field and in a web input ([record](#key-fill-slider-and-frames---stdout-on-the-phone)).

## Hardware keyboard layouts on the phone, with a keyboard service held

**2026-11-26**, the same iPhone 13 mini (iOS 27.2.1, in Spanish), macOS 27.2.1, Xcode 27.2 (27B52), on the human owner's word for the one setting changed. This is the check closed on 2026-11-25 for want of an attached keyboard ([decision](../decisions.md#closed-by-triage-2026-11-25)). `KeyboardServiceProbeTests` held its keyboard service for nine minutes, which keeps Settings' Hardware Keyboard row on screen ([above](#a-keyboard-service-created-on-the-phone-and-no-software-keyboard-to-hide)); every step was a `press` by identifier, a `tree` before and after.

**The page** (Settings › General › Keyboard › Hardware Keyboard): a keyboard type row (identifier `Tipo de teclado`, value ANSI), a modifier keys row, one row per keyboard language of the phone (`es_ES`, `en_GB`), each on its automatic layout, and three switches (`HWKeyboardAutocapitalization`, `HWKeyboardAutocorrection`, `HWKeyboardPeriodShortcut`). A language's page lists layouts whose identifiers are the layouts' own names (`Automatic`, `Spanish - ISO`, `Spanish`, `Latin American`, `ABC`, `ABC-AZERTY`, `ABC-QWERTZ`, `US Extended`, `Austrian`, `Belgian` and more, six pages); the chosen one has the selected trait.

| Spanish's layout | Command, in the probe's text field | Result |
| --- | --- | --- |
| `ABC` | `detect-layout --id probe.text.field` | `ambiguous` among the ten layouts that type the probe's keys as ABC does (`abc`, `us`, `us-extended`, `australian` and others); arrived ``[`o\'#q=z^;5`` |
| `ABC` | `type 'Hello; [x] q/-= @#' --layout us` | The field held exactly that text, 18 scalars |
| `Austrian` | `detect-layout` | `ambiguous` among `abc-qwertz`, `austrian` and `german`; arrived `ü<o#ä§q´y&ö5` |
| `Automatic` again | `detect-layout` | `detected`, `spanish-iso`, as before the change |

So the layout chosen there is the one the phone applies to the keys this tool sends, although the row is only offered while a keyboard counts as attached; `type --layout` and `detect-layout` agree with it for the three layouts tried. The setting was put back to `Automatic` and read back selected. Not tried: the keyboard type row (ANSI, and what its other values do to the thirteen layouts where the tables differ), the other language, and whether the chosen layout holds once the service is gone and the row with it (the last `detect-layout` ran while it was still held).

## `key`, `fill`, `slider` and `frames --stdout` on the phone

**2026-11-26, from about 19:25 local time, at `0649e08`**, on the human owner's word for the iPhone 13 mini: iOS 27.2.1 (24B156), on its cable, display on, unlocked, no passcode asked (`readiness`), the phone in Spanish. macOS 27.2.1 (26B131), Xcode 27.2 (27B52). The probe was regenerated and installed with `build-run` before the runs, and a `tree` of its SwiftUI form showed `probe.swiftui.slider`. Only the probe was used. Every accessibility command ran on the tool's own tunnel (`serviceDirectory: own-tunnel`, `ownTunnelLink: cable`). `detect-layout --id probe.text.field` answered `detected`, `spanish-iso`, so text was typed with `--layout spanish-iso`. Each step was read back from a fresh `tree` (the probe's `probe.text.value` readout, or the SwiftUI form's `probe.swiftui.bound`, `probe.swiftui.changes` and `probe.swiftui.level`), with a screenshot where the screen mattered.

**`key`**, in the probe's text field, focused and empty:

| Step | Receipt | Observed |
| --- | --- | --- |
| `type 'hola mundo' --layout spanish-iso` | `dispatched` | The field held `hola mundo` |
| `key a --modifier command` | `route: keyboard-schedule`, `sampleCount: 4`, usage 4 | The text unchanged; the screenshot showed all of it selected, with both selection handles |
| `type x` | `dispatched` | The field held `x`: the typed character replaced the whole selection |
| `key b --modifier shift` | `keyboard-schedule` | `xB` |
| `key left`, then `key delete-forward` | `single-press`; `keyboard-schedule`, usage 76 | `x`: the character after the caret was deleted |
| `key f5` | `keyboard-schedule`, usage 62 | Nothing: the field, its edit count and the screen were as before |

**`fill`**:

| Field | Command | Observed |
| --- | --- | --- |
| The probe's UIKit field (`probe.text.field`, holding `x`) | `fill --id probe.text.field 'Año café 🍏'` | `route: set-value`, `status: filled`; the readout `Año café 🍏`, 10 scalars, 15 UTF-8 bytes |
| The same | `fill --keys --layout spanish-iso … 'Hola, ¿qué tal? ñ 42'` | `route: keys` (press `accepted`, Command-A, `type`), `filled`; the readout exactly that text, so the earlier text was replaced and `é` came through its dead key |
| The same | `fill --keys --layout spanish-iso … 'manzana 🍏'` | Refused before any step, exit 64: spanish-iso cannot type U+1F34F, "No input sent"; the field's edit count unchanged |
| The probe's reset button | `fill --id probe.touch.reset 'nada'` | Refused, exit 1: "the target does not report a settable value … nothing was sent", `state=not-sent`; the touch summary's counters and session unchanged |
| The SwiftUI field (`-ProbeSwiftUI YES`, `probe.swiftui.field`) | `fill --id probe.swiftui.field 'Niño ünico €'` | `set-value`, `filled`; the bound value `Niño ünico €`, one change |
| The same | `fill --keys --layout spanish-iso … 'Camión @ 7'` | `keys`, `filled`; the bound value `Camión @ 7`, the change count from 1 to 12 |
| The probe's web input (`-ProbeWeb YES`, `--label "Web field" --index 2`) | `fill … 'web uno'` | `set-value` `acknowledged`, then `status: mismatch`, exit 1: the input kept its placeholder `Type here`, and the note named `fill --keys`; nothing retried |
| The same | `fill --keys --layout spanish-iso … 'web dos ñ'` | `keys`, `filled`, `valueMatches: true`; the page itself sent `web-field:web dos ñ` to the native label |
| The same, holding that text | `fill --keys … 'tres'` | `filled`; the input and the page's message `tres`, so Command-A selected the input's text in the page too |

**The software keyboard.** In the UIKit field it never appeared, as the probe intends (that field has an empty input view). After the `fill --keys` runs the phone's Spanish software keyboard was on the screen, under the SwiftUI field and under the web input, while the keys this tool sends went on arriving. So this phone does show its software keyboard under the tool; the earlier [finding](#a-keyboard-service-created-on-the-phone-and-no-software-keyboard-to-hide) of none was the probe's field, not the phone.

**`slider`** on the SwiftUI slider (`probe.swiftui.slider`), with the software keyboard up below it. The slider's frame was 327 points wide from x 24 on a 375-point interface, so the tool's track for the thumb's centre was 296 points (15.5 in from each end). "Planned" is the finger's travel over that track in percent, "moved" what the value did; the surplus is how much further the value went in the drag's own direction.

| Target, from | Drags: before → after (planned, surplus) | Status, accessibility value, the app's value |
| --- | --- | --- |
| 70, from 25 | 25 → 76 (+45, +6); 76 → 76 (0); 76 → 68 (−6, +2) | `reached` 68 |
| 0, from 68 | 68 → 0, past the end | `reached` 0; 0.0 |
| 100, from 0 | 0 → 100, past the end | `reached` 100; 100.0 |
| 30, from 100 | 100 → 22 (−70, +8); 22 → 22 (0); 22 → 32 (+8, +2) | `reached` 32; 32.0 |
| 50, from 32 | 32 → 51 (+18, +1) | `reached` 51; 51.4 |
| 90, from 51 | 51 → 96 (+39, +6); 96 → 92 (0, moved 4 toward the target) | `reached` 92; 92.1 |
| 10, from 92 | 92 → 2 (−82, +8); 2 → 6 (0, moved 4 toward it); 6 → 6 (0); 6 → 12 (+4, +2) | `reached` 12 in the fourth and last drag; 12.5 |
| 65, from 12 | 12 → 72 (+53, +7); 72 → 68 (0, moved 4 toward it); 68 → 66 (+1, away from the target; moved −2) | `reached` 66; 65.7 |

Against the [simulator](simulators.md#sliders-on-a-simulator) (long drags 9 to 10 points beyond their plan, short corrections 4 to 6): on the phone a long drag went 6 to 8 points beyond (1 for an 18-point drag) and a short one 2. Every target was reached within the default tolerance of 2, in one to four drags. But the correction model behaves differently here: it shortens a correction by the surplus of the drag before, and a long drag's surplus about equals the overshoot it left, so in all five runs that needed a correction after a long drag the next drag planned no travel at all: a contact down on the thumb, the 24-point lead-in away and back, and up. The six such drags (one more in the run to 10) moved the value 0 points three times and 4 points toward the target three times, and once the drag after one of them, shortened by those 4, aimed a point away from the target. A run therefore takes a drag more than it needs, and a target can run out of drags (10 used all four). Not fixed: capping the shortening (at half the remaining distance, say) would end the empty drags here, but it breaks the steady nine-point surplus the simulator showed and the unit tests model, so the fix is not clear from these runs; it is open in the [roadmap](../roadmap.md).

Later: the drag's lead-in was changed the same day, and every target then took one or two drags ([record](#slider-after-the-lead-in-in-small-steps-and-frames-by-name)).

**`frames --stdout`** is recorded in [media](media.md#frames---stdout-on-the-phone). It needs the hardware UDID, as every native media command does: with the phone's name it was refused before any connection ("Provide an explicit hardware UDID").

The phone was left with the probe in front on its default screen, relaunched without options. Screenshots were deleted after reading.

## `slider` after the lead-in in small steps, and `frames` by name

**2026-11-26**, the iPhone 13 mini (iOS 27.2.1) on its cable, macOS 27.2.1, Xcode 27.2 (27B52), in the probe (`-ProbeSwiftUI YES`), on the human owner's word to fix the two findings of the run [above](#key-fill-slider-and-frames---stdout-on-the-phone). What the drag was changed to, and why, is in the [simulator record](simulators.md#sliders-after-the-lead-in-in-small-steps).

| Target, from | Drags: before → after (finger's travel in percentage points) | Status |
| --- | --- | --- |
| 70, from 25 | 25 → 73 (+41.6); 73 → 70 (+1.4, behind the thumb) | `reached` 70 |
| 0, from 70 | 70 → 0, past the end | `reached` 0 |
| 100, from 0 | 0 → 100, past the end | `reached` 100 |
| 30, from 100 | 100 → 26 (−66.6); 26 → 31 (+1.4) | `reached` 31 |
| 50, from 31 | 31 → 49 (+15.6) | `reached` 49 |
| 90, from 49 | 49 → 92 (+37.6) | `reached` 92 |
| 10, from 92 | 92 → 5 (−78.6); 5 → 10 (+1.6) | `reached` 10 |
| 65, from 10 | 10 → 68 (+51.6); 68 → 66 (+1.4, behind the thumb) | `reached` 66 |
| 33, from 66 | 66 → 30 (−29.6); 30 → 33 (−1.4, behind the thumb) | `reached` 33 |
| 5, from 33 | 33 → 3 (−24.6) | `reached` 3 |
| 95, from 3 | 3 → 100 (+88.6); 100 → 95 (−1.6) | `reached` 95 |
| 52, from 95 | 95 → 49 (−39.6); 49 → 52 (−1.4, behind the thumb) | `reached` 52 |

Twelve targets, all reached within the default tolerance of 2, five in one drag and seven in two, where the run above took up to four and sent drags that planned no travel. A short correction added about 3.5 points on this phone (10 points of its 296) and a long drag about 6.

**`frames` by the device's name.** `frames <directory> --count 2 --device <name>` captured two pictures, `stopReason: count`, where the run above was refused for want of a hardware UDID: `record` and `frames` now read the UDID from the device's details, as the accessibility commands do.

## The probe's sheet screen on the phone, 2026-11-27

**2026-11-27, from about 01:15 local time, at `4e385e2`**, on the human owner's word of that day for the runs owed on the iPhone 13 mini: iOS 27.2.1 (24B156), on its cable, display on, unlocked, no passcode asked (`readiness`), portrait, in Spanish. macOS 27.2.1 (26B131), Xcode 27.2 (27B52). The probe was regenerated and installed with `build-run` first, and a `tree` of `-ProbeSheet YES` showed every identifier of the [sheet screen](../internals/probe-app.md#sheet-probe), `probe.sheet.listTaps` included. Only the probe was used. Every accessibility command ran on the tool's own tunnel (`serviceDirectory: own-tunnel`, `ownTunnelLink: cable`, no `ownTunnelUnavailable`). Each step was read from a fresh `tree`, most of them as `batch` steps around the action (`[["tree"],["press",…],["tree"]]`), because the tick also turns over by itself every 20 seconds; a screenshot was looked at before acting on each variant. The interface is 375 x 812 points. No location prompt appeared on the map variant.

**What accessibility reports.** The same as the simulator's on each variant ([simulator](simulators.md#a-swiftui-panel-over-a-map-2026-11-26)):

| Variant | Rows, tick, "Advance" | "Open details" | Covered button (`probe.sheet.covered`, frame 114,701 147x31) |
| --- | --- | --- | --- |
| System sheet, plain background (`-ProbeSheet YES`) | `visible: true` | Visible | `visible: false`; the screenshot showed it faintly under the panel's rows |
| Overlay over the map (`… -ProbeSheetOverlay YES -ProbeSheetMap YES`) | **`visible: false`** (rows at full width, 0,657 375x49) | Visible | **`visible: true`**; the screenshot showed the list drawn over the map and over the button |
| Overlay, plain background (`… -ProbeSheetOverlay YES`) | Visible | Visible | Not visible |

**Presses and taps.**

| Variant | Step | Observed |
| --- | --- | --- |
| System sheet | `press --id probe.sheet.advance` | `accepted`, `nativeAccepted: true`; `Tick 5` to `Tick 6` in one batch, `List taps` unchanged |
| System sheet | `press --id probe.sheet.button` | `accepted`; `Presses` 0 to 1 |
| System sheet | `press --id probe.sheet.advance --tap-if-hidden` | Refused, exit 1, nothing sent (`state=not-sent`, `stage=centre-hit`): visible, and its centre answers it, so a plain press takes it |
| System sheet | `press --id probe.sheet.covered` | Refused, nothing sent: not visible, the hit at its centre answered `label 'Row 2', identifier 'probe.sheet.row.2', frame 8,670 359x47` |
| System sheet | `press --id probe.sheet.covered --tap-if-hidden` | Exit 0, `route: tap-at-frame-centre`, `accessibility: {visible: false, hitAtCentre: another-element, hitElement: Row 2}`, point 187.7, 716.5. The tap went to the panel's list: `List taps` 0 to 1, `Covered button (0)` unchanged, as on the simulator |
| Overlay over the map | `press --id probe.sheet.advance` | Refused, nothing sent: not visible (snapshot and live attributes false), the hit at its centre answered `label 'Map', frame 0,0 375x812` |
| Overlay over the map | `press --id probe.sheet.advance --tap-if-hidden` | Exit 0, `tap-at-frame-centre`, `hitElement` the map, point 319.2, 626.5 (normalized 0.851, 0.772, interface 375 x 812 `rot0`). `Tick 1` to `Tick 2` and `List taps` 0 to 1 in one batch: the tap advanced the tick |
| Overlay over the map | `press --id probe.sheet.covered` | **`accepted`, and it activated the covered button** (`Covered button (0)` to `(1)`), as on the simulator, although the screen shows the list over it |
| Overlay over the map | `press --id probe.sheet.covered --tap-if-hidden` | Refused, nothing sent, as pressable (visible, its centre answers it). This refusal's subscription stop was `unconfirmed` (the accessibility socket reached EOF during the stop); the tunnel release was acknowledged, and the next command ran normally |
| Overlay over the map | `press --id probe.sheet.button` | `accepted`; `Presses` 0 to 1 |
| Overlay, plain background | `press --id probe.sheet.advance` | `accepted`; `Tick 0` to `Tick 1` |
| Overlay, plain background | `press --id probe.sheet.covered` | Refused: the hit at its centre answered `Row 2` (frame 0,706 375x49) |
| Overlay, plain background | `press --id probe.sheet.advance --tap-if-hidden` | Refused, nothing sent, as pressable; `List taps` stayed 0 |

**Waits** (default `--interval 0.5`):

| Variant | Command | Observed |
| --- | --- | --- |
| System sheet | `wait --label 'Tick <n+1>'` (default `visible`) | Met after 19.1 s, 15 polls |
| System sheet | `wait --label 'Tick <n+2>' --until present --timeout 40` | Met after 20.0 s, 16 polls |
| System sheet | `wait --label 'Tick 999' --timeout 3` | Exit 124, 3 polls; `timeoutDetail`: "0 elements matched the selector (0 paths in the tree); the condition was not met: no-match. No element matches the exact selector in the bounded snapshot." |
| System sheet | `wait --id probe.sheet.covered --timeout 3` | Exit 124; `timeoutDetail`: "1 element matched … not-visible. The element is present but not visible. Accessibility's hit test at its centre answers another element (label 'Row 2', identifier 'probe.sheet.row.2', frame 8,670 359x47), which accessibility places over this one. --until present waits for the element whatever accessibility says of its visibility." |
| System sheet | `wait --id probe.sheet.covered --until present --timeout 3` | Met on the first poll, 2.1 s |
| Overlay over the map | `wait --label 'Tick <n>' --timeout 3`, the tick on screen | Exit 124, `not-visible`; the hit at its centre answered a point of interest of the map (`identifier 'VKPointFeature'`, frame 7,603 30x30), not the map itself as for "Advance" |
| Overlay over the map | `wait --label 'Tick <n+1>' --until present --timeout 40` | Met after 14.1 s, 11 polls |
| Overlay over the map | `wait --label 'Tick 999' --until present --timeout 3` | Exit 124, `no-match` |

So the phone reads this screen as the simulator does, in every variant, and the tool behaves the same on it: the misread list is refused by `press` and reached by `press --tap-if-hidden` and `wait --until present`; the button under the overlay is wrongly read visible and a plain `press` activates it, which no flag catches. Not run: the system sheet over the map, a landscape interface, and another phone.

## A wait of several minutes, and drag and swipe without a duration, 2026-11-27

**2026-11-27**, the same phone, session and versions as [above](#the-probes-sheet-screen-on-the-phone-2026-11-27), the probe's sheet screen as a system sheet. `/usr/libexec/remotectl dumpstate`, which contacts no device, was read before and after each long wait: the phone's `coredevice` and `ncm` entries read `State: connected (connectable)` every time, and no entry had "No connect() results".

| Route | Command | Observed |
| --- | --- | --- |
| The tool's own tunnel (default) | `wait --label 'Tick 12' --until present --timeout 300`, started at `Tick 0` | Met after 246.8 s and 205 polls, exit 0; `serviceDirectory: own-tunnel`, `ownTunnelLink: cable`, no `ownTunnelUnavailable` or `retriedAfter`, `processChanges: 0`; subscription stop and tunnel release acknowledged |
| Apple's tunnel (`MANZANERO_OWN_TUNNEL=0`) | `wait --label 'Tick 19' --until present --timeout 300`, started at `Tick 12` | Met after 135.2 s and 177 polls, exit 0; `serviceDirectory: opened`, `processChanges: 0`; stop and release acknowledged. The Mac's connection was healthy afterwards |

A poll took about 1.2 s on the tool's own tunnel and about 0.76 s over Apple's, against the 0.5 s interval, so on the phone the poll itself sets the pace. Not run: a wait of the full ten minutes.

**`drag` and `swipe` without a duration**, on the probe's default touch screen, relaunched without options, read from `probe.touch.last-gesture`: `drag 0.3 0.45 0.7 0.45` arrived as one contact from (0.300, 0.450) to (0.700, 0.450) lasting 0.504 s with 27 moves; `swipe 0.7 0.55 0.3 0.55` as one contact from (0.700, 0.550) to (0.300, 0.550) lasting 0.504 s with 26 moves. Both took the default 0.5 s, as on the [simulator](simulators.md#drag-without-a-duration-2026-11-26).

## The hardware keyboard's type row, and a layout after the service is gone, 2026-11-27

**2026-11-27, from about 01:31 local time**, the same phone, session and versions as [above](#the-probes-sheet-screen-on-the-phone-2026-11-27). The human owner's go-ahead for the owed runs covered the setting changes, all to be put back. `KeyboardServiceProbeTests` (`MANZANERO_KEYBOARD_SERVICE_CREATE=1`) held its keyboard service twice, for 900 s and then 300 s, which keeps Settings' Hardware Keyboard page offered ([earlier record](#hardware-keyboard-layouts-on-the-phone-with-a-keyboard-service-held)). Each Settings step was a `press` by identifier with a `tree` after it. Each typing step ran in the probe's text field (`probe.text.field`) and was read back from `probe.text.value`. Only the Hardware Keyboard page and its two sub-pages (the keyboard type and Spanish's layouts) were changed.

**Values at the start**, read from the page: keyboard type `Tipo de teclado, ANSI`; `es_ES` "Automático — Español"; `en_GB` "Automático — Británico"; `HWKeyboardAutocapitalization`, `HWKeyboardAutocorrection` and `HWKeyboardPeriodShortcut` all `1`. The type row offers three values: `ANSI_TITLE` "ANSI (EE. UU.)", `ISO_TITLE` "ISO (internacional)" and `JIS_TITLE` "JIS (Japón)".

**Which layout to test.** The Mac's tables for Spanish – ISO, German, US and ABC are the same under the ANSI, ISO and JIS keyboard types for the two keys in question. `UCKeyTranslate` on Mac key codes 50 and 10, which the tool sends as HID 53 and 100, gives the same characters under types 40, 41 and 42. So those layouts cannot show the setting. Latin American, one of the thirteen that differ, can. Under ISO and JIS, HID 53 gives `<` (Shift `>`) and HID 100 gives `|` (Shift `°`). Under ANSI both keys give `|` (Shift `°`). The tool's tables are built with ISO, so `type '<>|°' --layout latin-american` sends HID 53, Shift+53, 100 and Shift+100.

| Keyboard type | Spanish's layout | Command | Result |
| --- | --- | --- | --- |
| ANSI | Latin American | `detect-layout --id probe.text.field` | `no-match`; arrived ``´\|o}{#q¿z&ñ5``. The second key, HID 53, gave `\|` |
| ANSI | Latin American | `type '<>\|°' --layout latin-american` | The field held `\|°\|°`: the ANSI table, as predicted |
| ISO | Latin American | `detect-layout` | `detected`, `latin-american`; arrived ``´<o}{#q¿z&ñ5`` |
| ISO | Latin American | `type '<>\|°' --layout latin-american` | Exactly `<>\|°` |
| JIS | Latin American | `detect-layout` | `detected`, `latin-american` |
| ISO | Automatic | `detect-layout`, twice | `detected`, `spanish-iso` |
| ANSI | Automatic | `detect-layout` | `detected`, `spanish-iso` |
| ANSI | Latin American again | `detect-layout` | `no-match`, the same arrival as the first run: ANSI was in force again |
| ANSI | `ABC`, the service held | `detect-layout` | `ambiguous` among the US-like layouts; arrived ``[`o\'#q=z^;5`` |
| ANSI | `ABC`, **after the hold ended** | `detect-layout` | The same: `ambiguous`, ``[`o\'#q=z^;5`` |
| ANSI | `ABC`, after the hold ended | `type 'Hello; [x] q/-= @#' --layout us` | Exactly that text, 18 scalars |

What this shows:

- **The keyboard type setting changes the characters the tool's keys give.** Under ANSI, Latin American typed the ANSI table, and under ISO and JIS the ISO table, the one the tool's tables use. A change took effect at once for the next command. The keys go through Apple's own `CoreDevice keyboard` service, not the service the check created, so the setting is not limited to that service. Whether it is one setting for every attached keyboard is inferred, not shown: only Apple's service carried keys.
- **This phone is set to ANSI.** It was ANSI on 2026-11-26 too. It types Spanish – ISO exactly only because Spanish – ISO is the same under every type. The [record of 2026-11-16](#keyboard-layouts-on-the-phone) took the key left of Z arriving as a sign of the ISO type, which does not follow.
- **A chosen layout holds after the service is gone.** With ABC chosen and the hold ended, the phone still applied ABC.
- **Settings' own rows lag.** After a new type was chosen, the Hardware Keyboard page kept showing the old value in its type row until the page was opened again. Pages already open when the hold ended stayed on the screen: the Spanish layout list, and later the Keyboard page with its Hardware Keyboard row. Their rows were not pressed after the hold ended.

**Put back.** Under the second hold, Spanish was set back to Automatic (selected, read from the list's checkmark), and the type had been set back to ANSI before the ABC run. A tree of the page, opened again from the Keyboard page, read type `ANSI`, `es_ES` "Automático — Español", `en_GB` "Automático — Británico", and the three switches `1`: the values at the start. After the hold ended, `detect-layout --id probe.text.field` answered `detected`, `spanish-iso`, `restore.confirmed: true`, as before the run. Settings was left on its General page, and the phone with the probe in front on its default screen, relaunched without options.

Not tried: JIS with Spanish on Automatic, the other twelve layouts that differ, the English language row, and a key through the created service.

## The keyboard type in `detect-layout` and `type` on the phone, 2026-11-27

**2026-11-27**, the iPhone 13 mini (iOS 27.2.1, on its cable; `readiness`: display on, no passcode asked), macOS 27.2.1 (26B131), Xcode 27.2 (27B52), the build that compares every layout under the ANSI, ISO and JIS keyboard types. The phone as found: keyboard type ANSI and Spanish on Automatic ([above](#the-hardware-keyboards-type-row-and-a-layout-after-the-service-is-gone-2026-11-27)); no setting was changed and Settings was not opened. Only the probe, in front on its default screen; each step read back from `probe.text.value`, with a screenshot before and after.

| Command | Result |
| --- | --- |
| `detect-layout --id probe.text.field` | `detected`, `spanish-iso`; arrived ``` `<oç´·q¡z&ñ5 ```, as before; `keyboardTypeStatus: not-needed`, `keyboardType: null`, `typeOptions: --layout spanish-iso`; 262 layouts and 387 tables compared; restore `cleared-to-original`, confirmed; own tunnel on the cable |
| `type --layout spanish-iso '¿Qué? <º> @€ ñ'` | `keyboardType: iso`, 42 samples; the field held exactly that text, 14 scalars |
| the same with `--keyboard-type ansi` | `keyboardType: ansi`, 42 samples, the same schedule; the field held exactly the same text |

So on a phone set to ANSI, Spanish – ISO is reported as a layout whose type does not matter, and naming ANSI types it as ISO does. The field was emptied afterwards and the probe left in front on its default screen. Not run (it needs a setting changed, which the human owner decides): Latin American on this phone under ANSI, where `detect-layout` should now answer `keyboardType: ansi` and `type --layout latin-american --keyboard-type ansi '|°'` type exactly that.

## The keyboard type worked out on the phone, with Spanish on Latin American

**2026-11-27**, the iPhone 13 mini (iOS 27.2.1, in Spanish) on its cable, macOS 27.2.1, Xcode 27.2 (27B52), on the human owner's word for the one setting changed. The run that `detect-layout`'s keyboard type and `type --keyboard-type` still owed on hardware ([simulator record](simulators.md)): the phone's keyboard type is ANSI, and the tool's tables were ISO's alone when Latin American answered `no-match` here [above](#hardware-keyboard-layouts-on-the-phone-with-a-keyboard-service-held).

`KeyboardServiceProbeTests` held its keyboard service, which keeps Settings' Hardware Keyboard page on screen. The page read, before anything was pressed: keyboard type ANSI, Spanish and British English each on its automatic layout, the three switches on. Spanish's layout was then set to `Latin American` by a `press` on its identifier, read back selected. In the probe's text field:

| Command | Result |
| --- | --- |
| `detect-layout --id probe.text.field` | `detected`, `latin-american`, `keyboardType: ansi`, `keyboardTypeStatus: determined`, and `typeOptions` of `--layout latin-american --keyboard-type ansi`; arrived ``´|o}{#q¿z&ñ5`` |
| `type '<>|°' --layout latin-american --keyboard-type ansi` | Refused, exit 64, nothing sent: under ANSI that layout has no key for `<` |
| `type '|° a|b°c' --layout latin-american --keyboard-type ansi` | The field held exactly that text |
| `type '<>|°' --layout latin-american` (the ISO table, the default) | The field held `|°|°`: the phone gives `|` and `°` for both keys |
| `type '|° a|b°c' --layout latin-american` | Exactly that text, since both keys give those two characters here |

So on an ANSI phone the layout is now named with its type, the ANSI table types what the phone types, and it refuses the two characters the phone has no key for, where the ISO table sent keys that arrived as other characters.

Spanish was put back to `Automatic`; the page then read as at the start (ANSI, both automatic layouts, the three switches on), and with the probe relaunched `detect-layout` answered `spanish-iso`, the type `not-needed`, its restore confirmed. The keyboard type row was not touched in this run. Settings was left on its General page.

A note for the next run: `set-value --id probe.text.field ''` did not empty the field here; Command-A and backspace did.

Later: that `set-value` was refused before anything was sent, since an empty text is not accepted ([record](#the-keyboard-type-under-iso-and-jis-a-us-like-layout-under-jis-and-the-layouts-spanish-offers-2026-11-27)).

## `press --tap-if-hidden` in landscape, a wait of ten minutes, and the first read after a page load in Safari, 2026-11-27

**2026-11-27, from about 08:30 local time, at `b124af6`**, on the human owner's word of that day for the runs owed on the iPhone 13 mini: iOS 27.2.1 (24B156), on its cable, display on, unlocked, no passcode asked (`readiness`), in Spanish. macOS 27.2.1 (26B131), Xcode 27.2 (27B52). Every accessibility command ran on the tool's own tunnel (`serviceDirectory: own-tunnel`, `ownTunnelLink: cable`, no `ownTunnelUnavailable`). `/usr/libexec/remotectl dumpstate`, which contacts no device, read the phone's `ncm` and `coredevice` entries `State: connected (connectable)` before and after each long wait and at the end of the web runs, and no entry had "No connect() results".

**`press --tap-if-hidden` in landscape.** The probe's sheet screen as an overlay over the map (`-ProbeSheet YES -ProbeSheetOverlay YES -ProbeSheetMap YES`), turned with `rotate`; the probe follows the device by default. The tick and `probe.sheet.listTaps` were read from a `tree` before and after each step, and the taps were sent in a `batch` that first waited for the tick to turn over (`wait --label 'Tick <n+1>' --until present`, then `tree`, the press, `tree`), so that the tap's advance could not be confused with the tick's own. A screenshot was looked at in each turn before acting: the list was drawn over the map, upright, as in portrait.

| Interface | Step | Observed |
| --- | --- | --- |
| `landscape-left` (`rot270`, 812 x 375) | `tree` | As in portrait: the tick, "Advance" and the rows `visible: false` (rows 0,220 812x49), "Open details" and the covered button visible; "Advance" at 666,174 80x31 |
| `landscape-left` | `press --id probe.sheet.advance` | Refused, nothing sent (`state=not-sent`, `stage=live-attributes`): not visible, the hit at its centre answered `label 'Map', frame 0,0 812x375` |
| `landscape-left` | `press --id probe.sheet.advance --tap-if-hidden`, twice | Exit 0, `route: tap-at-frame-centre`, `hitElement` the map; `point` 706.2, 189.5, `normalized` 0.870, 0.505, `interface` 812 x 375 `rot270`, the tap's `displayRotationDegrees: 270`. The point is the centre of the button's frame in the turned interface (and where the screenshot drew "Advance"). Right after a turnover: `Tick 4` to `Tick 5`, `List taps` 1 to 2 |
| `landscape-right` (`rot90`, 812 x 375) | `press --id probe.sheet.advance` | Refused as in landscape-left |
| `landscape-right` | `press --id probe.sheet.advance --tap-if-hidden` | Exit 0, the same `point` and `normalized`, `interface` `rot90`, `displayRotationDegrees: 90`. Right after a turnover: `Tick 7` to `Tick 8`, `List taps` 2 to 3 |
| `rotate portrait` | `tree` | `rot0`, 375 x 812 |

So in both landscapes a plain `press` refuses the misread button as in portrait, and the flag's point, given in the turned interface, is mapped to the display and lands on the button: the tick advanced and the list counted the tap each time.

**A `wait` of the full ten minutes**, on the sheet screen as above in portrait, default `--interval 0.5`:

| Command | Observed |
| --- | --- |
| `wait --label 'Tick 39' --until present --timeout 600`, started at `Tick 10` | Exit 124, `status: timed-out`, `elapsedSeconds` 600.8, 500 polls, `timeoutDetail` `no-match`; `processChanges: 0`, `displayRecheck: unchanged`, subscription stop and tunnel release acknowledged. A `tree` seven seconds after it ended read `Tick 39`: the tick turned over about every 21 s in that stretch, not every 20 s, so the target came just after the deadline |
| `wait --label 'Tick 65' --until present --timeout 600`, started at `Tick 39` | Met after 522.8 s and 435 polls, exit 0; `processChanges: 0`; stop and release acknowledged |

A poll took 1.20 s in both, as in the four-minute wait earlier that day ([above](#a-wait-of-several-minutes-and-drag-and-swipe-without-a-duration-2026-11-27)). Neither wait needed a retry (`retriedAfter` absent) and the connection was healthy before and after. The probe's tick is a `Task.sleep` of 20 s per turn, which ran about 20 to 21 s on the phone.

**The first read after a page load in Safari**, with Apple's site only. `open-url https://www.apple.com/` brought Safari forward with the page (it showed Apple's country-or-region banner, which was left alone). Then the page was loaded again and again by a `tap` on a link of the page itself, so that no tab was added: the home page's "Learn more" for iPhone (normalized 0.331, 0.590, from a screenshot) opened `/iphone/`, and on that page Apple's logo (0.065, 0.255) opened the home page, alternately. After each tap a `tree` ran at once (it started about 2.1 s after the tap's command began, the tap's own time) and another 2 s after the first ended. A screenshot was looked at every few loads; the taps went where meant every time.

| Loads | First `tree` | Second `tree` |
| --- | --- | --- |
| `open-url`, once | The page (`application.pid` the content process, the root a remote element with `externalProcessReference: true` naming Safari), 229 nodes, but only on its second attempt: the first failed with "semantic refusal or notification in request response (error 8)" and the tree ran again on a new connection (`retriedAfter`) | The page, 275 nodes |
| Home page, 11 loads by the logo | The page every time, 229 nodes, 2.8 to 3.5 s | The page, 275 nodes |
| `/iphone/`, 10 loads by "Learn more" | Refused every time, after its own retry: "snapshot exceeds 512 nodes or depth 32; no partial tree" | The same |
| Home page, 5 more loads in one `batch` each: `tap`, then `tree` or `wait --label 'Shop iPhone' --index 1` | The page (229 or 275 nodes); the wait met on its first poll, 2.4 s, process unchanged | |

So in 27 loads no read selected the browser. Every read that returned named the same content process, which Safari kept across these loads within one site. The `/iphone/` page's reads were refused whole for its size; that they were of the page and not of the browser is inferred from that size, not read. What made the browser be selected with Chrome on 2026-11-17 (a page reloaded by a form, [record](#web-content-on-the-phone)) did not happen here. A load into a new content process (another site, or a new tab) was not tried, by the run's limit to one site and no new tabs beyond the one `open-url` may have opened. Safari was left on Apple's home page and the probe brought back in front.

## The keyboard type under ISO and JIS, a US-like layout under JIS, and the layouts Spanish offers, 2026-11-27

**2026-11-27, from about 09:14 local time**, the same phone, session and versions as [above](#press---tap-if-hidden-in-landscape-a-wait-of-ten-minutes-and-the-first-read-after-a-page-load-in-safari-2026-11-27), on the human owner's word for the setting changes, all put back. `KeyboardServiceProbeTests` (`MANZANERO_KEYBOARD_SERVICE_CREATE=1`, `MANZANERO_KEYBOARD_SERVICE_HOLD=540`) held its keyboard service twice, the second queued behind the first, which kept Settings' Hardware Keyboard page offered ([earlier record](#the-hardware-keyboards-type-row-and-a-layout-after-the-service-is-gone-2026-11-27)). Each Settings step was a `press` by identifier with a `tree` after it (a selected row carries the selected trait); each typing step ran in the probe's text field and was read back from `probe.text.value`, which was emptied afterwards with Command-A and `key backspace`. Only the Hardware Keyboard page and its two sub-pages were changed.

**Values at the start**, read from the page before anything was pressed: keyboard type `Tipo de teclado, ANSI`; `es_ES` "Automático — Español"; `en_GB` "Automático — Británico"; the three switches `1`. The same as on the earlier runs that day.

**Latin American under ISO and JIS**, Spanish set to `Latin American`:

| Keyboard type | Command | Result |
| --- | --- | --- |
| ISO | `detect-layout --id probe.text.field` | `detected`, `latin-american`, `keyboardType: iso`, `keyboardTypes [iso, jis]`, `keyboardTypeStatus: determined`, `typeOptions` `--layout latin-american --keyboard-type iso`; arrived ``´<o}{#q¿z&ñ5``; restore confirmed |
| ISO | `type '<>\|°' --layout latin-american` (the default ISO table) | `keyboardType: iso`; the field held exactly `<>\|°` |
| JIS | `detect-layout` | The same answer: `latin-american`, `keyboardTypes [iso, jis]`, the same arrival |
| JIS | `type '<>\|°' --layout latin-american` | Exactly `<>\|°` |

**A US-like layout under JIS**, Spanish set to `ABC`, the type on JIS. `keyboard-layouts` groups `us` as `[ansi, iso]` and `[jis]`; the text `@"[]^:` takes keys that differ between the two tables (Shift+2 and the bracket keys among them):

| Command | Result |
| --- | --- |
| `detect-layout` | `ambiguous` among the ten US-like layouts (`abc`, `canadian`, `hausa`, `hawaiian`, `igbo`, `samoan`, `unicode-hex-input`, `us`, `us-extended`, `yoruba`), each with `keyboardType: jis`, `keyboardTypes [jis]`, `determined`; arrived ``@`o]:#q^z&;5`` |
| `type '@"[]^:' --layout us --keyboard-type jis` | `keyboardType: jis`, 14 samples; the field held exactly `@"[]^:` |
| `type '@"[]^:' --layout us` (the ISO table) | 20 samples; the field held `"*@[&+`: the ISO table's keys, read by the phone's JIS layout |

**JIS with Spanish on Automatic**: `detect-layout` answered `detected`, `spanish-iso`, `keyboardTypeStatus: not-needed`, as under ANSI and ISO.

**The other layouts whose ANSI and ISO tables differ.** Spanish's layout list was read whole by scrolling it (its identifiers are the Mac layouts' own names). Of the twelve besides Latin American it offers two:

| Layout | On the phone's list | ANSI | ISO |
| --- | --- | --- | --- |
| `turkish-standard` | `Turkish-Standard` ("Turco F") | `detected`, `turkish-standard`, `keyboardType: ansi`, `keyboardTypes [ansi]`; arrived `q+hxş^f-j&y5` | `detected`, `turkish-standard`, `keyboardType: iso`, `keyboardTypes [iso, jis]`; arrived `q<hxş^f-j&y5` |
| `canadian-french-pc` | `CanadianFrench-PC` ("Canadiense – PC") | `detected`, `canadian-french-pc`, `ansi`, `[ansi]`; arrived ``^#o<`/q=z?;5`` | `detected`, `canadian-french-pc`, `iso`, `[iso, jis]`; arrived ``^«o<`/q=z?;5`` |
| `lithuanian-lst1582` | Not offered (the list has `Lithuanian`, "Lituano – QWERTY", another layout) | | |
| `russian-win`, `arabic-pc`, `arabic-azerty`, `uzbek-cyrillic`, `persian-isiri2901`, `guarani`, `kaingang`, `nheengatu`, `wixarika` | Not offered | | |

So every layout tried was named with the type in force, from the second key alone, which is where the tables differ. Every restore of the probe's field was confirmed.

**Settings' type row lag** was seen once in five reads: after ANSI was chosen, the Hardware Keyboard page reached by its back button still read JIS; the other four reads, also by the back button, showed the type just chosen.

**Put back.** Spanish was set to `Automatic` and the type to `ANSI` (both read back selected) during the second hold; the Hardware Keyboard page, opened again from the Keyboard page, then read type `ANSI`, `es_ES` "Automático — Español", `en_GB` "Automático — Británico" and the three switches `1`: the values at the start. Settings was left on its General page. After the hold ended, with the probe relaunched without options, `detect-layout --id probe.text.field` answered `detected`, `spanish-iso`, the type `not-needed`, restore `cleared-to-original`, confirmed. The probe was left in front on its default screen, in portrait.

**`set-value` with an empty text.** `set-value --id probe.text.field ''` is refused before anything is sent: exit 64, "Native AX set-value text must be 1...65536 UTF-8 bytes without NUL" (also with `--dry-run`), as its help says of `<text>`. So on the earlier run the field kept its text because the command refused, not because the probe or the phone ignored a request. To empty a field, press it and send Command-A then `key backspace`.

## MCP `type_text` and `detect_keyboard_layout` with a layout, and the system sheet over the map, 2026-11-27

**2026-11-27, from about 14:00 local time, at `88306b3`**, on the human owner's word of that day for the runs owed on the iPhone 13 mini: iOS 27.2.1 (24B156), on its cable, display on, no passcode asked (`readiness`), portrait, in Spanish, keyboard type ANSI and Spanish on Automatic as found earlier that day; no setting was changed and only the probe was used. macOS 27.2.1 (26B131), Xcode 27.2 (27B52), `devicectl` 651.32. Every accessibility read ran on the tool's own tunnel (`serviceDirectory: own-tunnel`, `ownTunnelLink: cable`).

**Over MCP.** A small script spoke JSON-RPC to `manzanero mcp` over stdio (`initialize`, `notifications/initialized`, then `tools/call` one after the other in one session), with the probe relaunched without options and its text field (`probe.text.field`) empty. Each typing call was followed in the same session by `get_ui_tree`, and the field was read from `probe.text.field` and `probe.text.value`; it was emptied between runs with `key a --modifier command` and `key backspace`.

| Call | Structured result | Field afterwards |
| --- | --- | --- |
| `detect_keyboard_layout` `{by: identifier, text: probe.text.field}` | `isError: false`; `status: detected`, `layouts` one entry `spanish-iso` (`com.apple.keylayout.Spanish-ISO`, "Spanish"), `typeTextFields: {layout: spanish-iso}`, `typeOptions` and `layoutOption` `--layout spanish-iso`, `keyboardType: null`, `keyboardTypeStatus: not-needed`, `keyboardTypes [ansi, iso, jis]`; arrived ``` `<oç´·q¡z&ñ5 ```; `probe` 12 strokes, 262 layouts, 387 tables, 288 distinguishable groups; `restore` `cleared-to-original`, 13 backspaces, `confirmed: true`; `settingsChanged: false`; route own tunnel, cable | Empty, focused |
| `type_text` `{layout: spanish-iso, text: "¿Qué tal? ¡Sí, señor! <ñ> @€; a-b/c"}` | `isError: false`; `status: dispatched`, `keyboardType: iso`, `layout: spanish-iso`, `characterCount` 35, `sampleCount` 94, `deviceLayout.status: not-read` with its reason, `insertionVerified`, `releaseVerified` and `verified` false, `passcodeRequired: false` | Exactly that text, 35 scalars |
| The same with `keyboard_type: ansi` | The same fields with `keyboardType: ansi`, 94 samples | Exactly the same text |

So the MCP tools give the CLI's answers on the phone ([CLI run](#the-keyboard-type-in-detect-layout-and-type-on-the-phone-2026-11-27)): Spanish – ISO detected with the type not needed, its restore confirmed, and the text typed exactly under either type.

**The probe's sheet as a system sheet over the map** (`-ProbeSheet YES -ProbeSheetMap YES`, no overlay), the variant a simulator had read ([simulator](simulators.md#a-swiftui-panel-over-a-map-2026-11-26)) and the phone had not ([earlier record](#the-probes-sheet-screen-on-the-phone-2026-11-27)). A screenshot showed the panel at the bottom over the map, the covered button hidden under it. The tree:

| Element | `visible` |
| --- | --- |
| Rows 1 to 4 (8,623 359x47 and below), the tick, "Advance" (275,579 76x30), "Open details", the counters | `true` |
| The covered button (`probe.sheet.covered`, 114,701 147x31) | `false` |

| Step | Observed |
| --- | --- |
| `batch` `wait --label 'Tick 3' --until present`, `tree`, `press --id probe.sheet.advance`, `tree` | `accepted`, `nativeAccepted: true`; `Tick 3` to `Tick 4` right after a turnover, `List taps` unchanged. This press's subscription stop was `unconfirmed` (the accessibility socket reached EOF during the stop); the tunnel release was acknowledged and the next command ran normally |
| `batch` `tree`, `press --id probe.sheet.button`, `tree` | `accepted`; `Presses` 0 to 1 |
| `press --id probe.sheet.advance --tap-if-hidden` | Refused, exit 1, `precondition-changed`, `inputSent: none` (`state=not-sent`, `stage=centre-hit`): visible, and its centre answers it, so a plain press takes it |
| `press --id probe.sheet.covered` | Refused, nothing sent (`stage=live-attributes`): not visible, the hit at its centre answered `label 'Row 2', identifier 'probe.sheet.row.2', frame 8,670 359x47` |

So the system sheet reads the same over the map as over the plain background, on the phone as on the simulator: the panel's rows and controls are visible, the button under it is not, a plain press acts on the panel and refuses the covered button, and the flag refuses what a plain press takes. Only the overlay variant over the map misreads. The probe was relaunched without options afterwards, on its default screen in portrait, its field empty.

## The software keyboard and a held keyboard service, in the probe's SwiftUI field, 2026-11-27

**2026-11-27, from about 14:44 local time, at `9f21a3c`**, on the human owner's word of that day for this check: the iPhone 13 mini, iOS 27.2.1 (24B156), on its cable, display on, no passcode asked (`readiness`), portrait, in Spanish; macOS 27.2.1 (26B131), Xcode 27.2 (27B52). Only the probe, launched with `-ProbeSwiftUI YES`; no setting was changed and Settings was not opened. The question left by the [first record](#a-keyboard-service-created-on-the-phone-and-no-software-keyboard-to-hide): does holding the keyboard service take away a software keyboard that the phone does show? The hold was the opt-in check `KeyboardServiceProbeTests` (`MANZANERO_KEYBOARD_SERVICE_CREATE=1`, `MANZANERO_KEYBOARD_SERVICE_HOLD=240`) in the background, with the commands below run from the built binary meanwhile. Each look was a screenshot and a `tree --max-nodes 2048`.

| When | Screen | Tree |
| --- | --- | --- |
| Before, after `press --id probe.swiftui.field` | The caret in the field and the Spanish software keyboard over the lower half: three rows of letters, `123`, emoji, space, return, globe and microphone, and a predictions bar | 50 labelled nodes; the keys (`q` at 4.7,526 36.7x56.3, `visible: true`), "Next keyboard", "Dictate" and "Typing Predictions" |
| The service held, the field still focused (about 10 s after the hold began) | The keyboard gone; the caret still in the field; nothing in its place but a hairline at the very bottom edge | 47 labelled nodes: the same keys with `visible: false` and frames below the screen (`q` at y 863 of 812), "Next keyboard" and both "Dictate" gone, "Typing Predictions" at y 812, just below the screen |
| The probe relaunched with the same option and the field pressed again, the service still held | The caret in the field, no keyboard | As in the row above |
| The hold ended, the field still focused, nothing pressed | The keyboard back by itself, with its predictions for the field's text | 53 labelled nodes, `q` at y 526 and `visible: true` again |

While the service was held, text went in by every route the tool has, each read back from `probe.swiftui.bound`:

| Command | Result |
| --- | --- |
| `type 'Hola mundo' --layout spanish-iso` | `dispatched`; bound `"Hola mundo"` |
| `set-value --id probe.swiftui.field 'Valor fijado'` | `acknowledged`; bound `"Valor fijado"`, `Changes: 11` |
| `fill --id probe.swiftui.field 'Relleno uno'` | `filled`, route `set-value` |
| `fill --id probe.swiftui.field 'Por teclas' --keys --layout spanish-iso` | `filled`, route `keys`; bound `"Por teclas"`, `Changes: 22`, and the screenshot showed the text with no keyboard |

So a held keyboard service takes away the software keyboard the phone shows in a SwiftUI field: at once from a field that already has focus, which keeps its caret, and from a field focused afresh, and the keyboard's elements stay in the tree below the screen and not `visible`, as on a simulator ([record](simulators.md#a-simulated-hardware-keyboard-hides-the-software-keyboard)). When the connection closes, the keyboard comes back by itself on the focused field, without a new focus. The keys the tool types still go through Apple's own `CoreDevice keyboard` service and arrive.

**Nothing left behind.** The check's listing, read on its own afterwards (no `MANZANERO_KEYBOARD_SERVICE_CREATE`), named the device's five services and no `CD-Manzanero keyboard`; while held, the list had had it as a sixth (`_ServiceID` 1793), and the connection reported no failure through the 240 s. `reports list` afterwards had no report newer than an hour before the run.

Later: a list read on another connection does not show a keyboard service even while it is held ([below](#settings---hardware-keyboard-on-the-phone-2026-11-27)), so the listing above, read afterwards on a connection of its own, could not have shown one left behind. What it shows is the device's own five services.

## `settings --hardware-keyboard` on the phone, 2026-11-27

**2026-11-27, from about 15:01 local time**, the same phone, session and versions as [the check above](#the-software-keyboard-and-a-held-keyboard-service-in-the-probes-swiftui-field-2026-11-27), with the build of `settings --hardware-keyboard` for a device. Only the probe's SwiftUI form (`-ProbeSwiftUI YES`), its field focused by `press --id probe.swiftui.field`, the software keyboard on screen before each run (a screenshot, and `q` at y 526 `visible: true` in a tree). No setting was changed and Settings was not opened. Each look was a screenshot and a `tree --max-nodes 2048`.

**The foreground form to its deadline**, `settings --hardware-keyboard on --hardware-keyboard-seconds 60`, started in the background:

| When | Observed |
| --- | --- |
| About 2 s after the start | stderr "Hardware keyboard on for 60 s; SIGINT or SIGTERM switches it off sooner." The keyboard gone, the caret in the field; the keys in the tree at y 863, `visible: false` |
| Meanwhile, from a second process | `type 'Desde otro proceso' --layout spanish-iso`: `dispatched`, the field and `probe.swiftui.bound` held exactly that text, and no keyboard on the screenshot. The hold takes no input lease, so nothing refused it |
| The deadline | Exit 0, `status: released`, `releasedBy: deadline`, `connection: closed`, `serviceID` 1793, about 61 s held |
| Right after | The keyboard back by itself on the focused field, with predictions for its text; `q` `visible: true` |

**An interrupt**: the same with `--hardware-keyboard-seconds 300`, the keyboard gone in a look 4 s after the start, then `kill -INT` to the process. It printed the signal scope's line ("Interrupted by SIGINT; stopping hardware keyboard and attempting release…") and exited 130 within the same second, with no receipt on stdout, as other commands that own something do. A look 7 s later: the keyboard back by itself.

**A batch**: `[["settings","--hardware-keyboard","on"],["fill","--id","probe.swiftui.field","Lote uno"],["screenshot",…],["tree"],["settings","--hardware-keyboard","off"]]`. Exit 0, `completed`; `fill` by its `set-value` route answered `filled`; the screenshot step showed "Lote uno" in the field and no keyboard; the tree step had the keys `visible: false`; the `off` step answered `released`, `releasedBy: off-step`, after about 8.4 s held. A look afterwards: the keyboard back.

**A batch that fails in the middle**: `on`, `type ' dos'`, `wait --id probe.no.such.element --until present --timeout 3`, `off`. Exit 1, `failedStep: 3` (the wait's exit 124, `no-match`), the `off` step in `notRun`; the `hardwareKeyboard` entry said `releasedBy: failed-step 3`, `offStep: null`, about 6.3 s held. The field held "Lote uno dos". The look right after caught the keyboard rising at the bottom edge, and the tree had `q` `visible: true`.

**The final build, run again** after the receipts were changed (below): `--hardware-keyboard-seconds 15` exited 0 with `release: connection-closed`, `releaseVerified: false`, `listedOnItsConnection: true`; a batch `on`, `tree`, `fill … Final`, `off`, `wait --label q --until visible --timeout 10` completed, its tree with `q` `visible: false` and its wait met 1.5 s after the `off`.

**What the Mac can read of the service.** The opt-in check (`KeyboardServiceProbeTests` with `MANZANERO_KEYBOARD_SERVICE_CREATE=1`, a 5 s hold) opened the service, which the list of its own connection showed, and read the list on a second connection while it was held: five services, the device's own, and no `CD-Manzanero keyboard`; the same after the close. So a created service is listed only on the connection that created it, and the Mac cannot read the release back. The first build read the list on a new connection after each release and reported `confirmed-by-listing`, which therefore proved nothing; the receipts now say `release: connection-closed` and `releaseVerified: false`, and the keyboard coming back on the screen is the check. That build's runs above are recorded with what they showed on the screen, which is unaffected.

**Nothing left behind.** No `manzanero` process of these runs was left (a `mcp` server started on an earlier day was running and was left alone). `reports list` after the runs had the same reports as before them. The probe was relaunched without options and left in front on its default screen, in portrait.

## `views` stage 4: a debugger attach to the probe on the phone, 2026-11-27

**2026-11-27**, the iPhone 13 mini (iOS 27.2.1, 24B156; `readiness`: Developer Mode on, developer disk image services available, no passcode), Xcode 27.2 (27B52, `lldb-2103.0.34.407`), macOS 27.2.1, the probe as installed (a debug build), launched with `launch` and nothing else on the phone touched. The capture is the expression of the [simulator stages](simulators.md#views-stage-1-one-capture-that-returns-everything-2026-11-27), read back from the app's memory over the debugger's own link, so the app's container (`files`) is not needed.

**The route.** `lldb`'s `device select <CoreDevice identifier>` and `device process attach -p <pid>`, the identifiers from `lldb`'s own `device list`. Three things were learnt on the way, in this order:

| Step | Observed |
| --- | --- |
| `device select` with the hardware UDID, then `device process attach -p` and a script reading the target | `device select` printed nothing; the script found no attached process, `process detach` said "Process must be launched", and `lldb` quit. A minute later the probe was gone: not in `lldb`'s `device process list`, the Home Screen in front, and no crash report (`last-crash --process ProbeApp` found none) |
| The same with the CoreDevice identifier, then `process status` at once | `device process attach` returns before the attach is done. The attach completed on `lldb`'s private state thread while `process status` unwound a frame on the main thread, and the two deadlocked (a `sample` of `lldb` showed both waiting on the same mutex, in `Process::CompleteAttach` and in `Process::GetLanguageRuntime`). SIGINT did nothing; SIGKILL ended `lldb`, and the probe was then running and answering `tree` |
| `device process attach`, then a script that only polls the process state every 0.1 s until it is stopped | Attached after 12.6 to 14.0 s (platform `remote-ios`), in seven runs of seven |
| `lldb` left to quit right after `device process attach` (`--batch` with nothing after it), once on purpose | The probe was gone five seconds later. So the first row was this: quitting while a device attach is still in progress ends the app |

Asked with `HandleCommand`, `device select` answers status 5 (started) for both the CoreDevice identifier and the UDID, and fails ("The specified device was not found") only for an unknown one.

**Captures.**

| Run | Observed |
| --- | --- |
| Without pictures | Exit 0 in 25.4 s: attach 13.2 s, `@import UIKit` 2.2 s, the expression 8.1 s, reading 0.01 s. 10 views, the same classes as on the simulator; `probe.text.field` at 16, 580, 343 x 40 in the window, as `tree` read it |
| With pictures, three times | 22.3, 20.3 and 20.3 s: attach about 13 s, import 0.1 s, the expression 5.8 to 6.0 s (the walk and the rendering 0.13 s of it, in the app), reading 0.05 s; 8 pictures, 297 KB. The surface view's picture showed the readouts and the reset box without the field |
| After each | The probe running in the same session: `tree` answered and a `tap` was recorded (`began` 0 to 1) |

**In flight and interrupted.**

| Step | Observed |
| --- | --- |
| `tap 0.3 0.3` sent 2 s into the expression (the probe stopped) | `dispatched`; delivered after the detach: `gesture 2` at (0.300, 0.300), 0.083 s, the tap's own duration |
| SIGINT to `lldb` 16 s in (during the expression) | The capture finished, the detach followed, `lldb` exited 0 5.1 s after the signal; the probe ran on |
| SIGINT 5 s in (during the attach) | The script went on waiting, captured and detached; `lldb` exited 15.3 s after the signal; the probe ran on |
| SIGKILL 6 s in (during the attach) | The probe ran on, in the same process |

So the device route holds, at about 20 s a capture of which the app is presumably stopped for most (inferred: an attach stops the process first and `lldb` then loads its images; the stop itself was not timed on the phone), and with one rule beyond the simulator's: `lldb` must never end while a device attach is in progress, by quitting or by a failed command in `--batch`. The probe was left running in front on its default screen.

Later: the `views` command built on this route is on the branch `research/views`, not on `main` ([roadmap](../roadmap.md#not-built)).

## Trees past 512 nodes and past the decoder's value budget on the phone, 2026-11-27

**2026-11-27, evening**, the iPhone 13 mini (iOS 27.2.1, on its cable, display on, no passcode), Xcode 27.2 (27B52), macOS 27.2.1, every command on the tool's own tunnel (`serviceDirectory: own-tunnel`, `ownTunnelLink: cable`). The probe installed on the phone was a build from before its many-elements screen: `launch … -- -ProbeMany 600` failed once with CoreDevice error 10004 and then launched the default screen. The current probe was installed with `build-run` (the signing assets already on the Mac, no provisioning option) and launched with `launch --relaunch … -- -ProbeMany <n>`.

| Screen | Command | Result |
| --- | --- | --- |
| 600 labels | `tree` | 512 nodes, `truncated: true`, `nodesKept` 512, `totalNodes` 635, `depthLimited: false`, `valueLimited: false`; `childrenOmitted` 21, 50, 50 and 1; neither the deep button nor the last label listed. 319 KB |
| 600 labels | `tree --max-nodes 2048` | 635 nodes, `truncated: false`; the deep button and `probe.many.item.600` listed. 395 KB |
| 600 labels | `press --id probe.many.deep` | `accepted`; the next tree read the label "Presses: 1" |
| 600 labels | `wait --id probe.many.item.600 --until present` | Met, 4.4 s |
| 600 labels | `press --id probe.many.item.600` | Refused, nothing sent: not visible (below the screen), the guard every press has |
| 1,500 labels | `tree`, `tree --max-nodes 2048`, `press --id probe.many.deep` | 512 of 1,553; all 1,553 (968 KB); `accepted` |
| 2,500 labels | `tree --max-nodes 2048`, the first read after the launch | 1,730 nodes in 13 s, `truncated: true`, `nodesKept` 1730, `totalNodes` 2573, `valueLimited: true`. 1.08 MB. Before the decoder stopped early this snapshot was refused whole |
| 2,500 labels | `wait --id probe.many.item.1 --until present`, twice | Refused (the second in 10 s), `ambiguous-or-missing-target`, `inputSent: none`: "The application's accessibility tree has more values than one read decodes (100000) …" |
| 2,500 labels | `press --id probe.many.deep`, the second time | Refused the same way in 9 s, nothing sent |
| 2,500 labels | `tree` and `tree --max-nodes 2048`, four reads in all, and one `press` | "Accessibility socket deadline exceeded", on both of a tree's two attempts (about 13 s each in the later reads); nothing sent |
| 3,500 labels | A `wait`, two trees and a `press` | The same deadline, every one (the wait after 4.3 s, at the session's start) |

So the phone matches the simulator up to 1,553 nodes, and a tree past the value budget is listed in part and refused by lookups there too. At 2,500 labels the phone answered four commands of nine, and at 3,500 none: each read of such a screen takes the phone about ten seconds, and the failures were at a request's own deadline, at the session's start or before the snapshot, not in the decoder. Which request ran out was not isolated. After the 3,500-label run the probe was relaunched without options and a tree of its 15 nodes read in 3 s; `reports list` had no `axauditd` report newer than that afternoon's.

**Later the same night, which request runs out.** Two series, each command timed, the probe launched 15 to 20 s before the first.

| Screen | Commands | Result |
| --- | --- | --- |
| 2,500 labels | `press`, `wait`, `press`, `wait`, `tree` back to back, then two rounds of the three 20 s apart | All eleven answered: each `press` and `wait` refused by the value budget in 6 to 11 s (`stage=first-snapshot`, `stage=snapshot`), each `tree` returned in 11 to 14 s. No deadline, with or without the pauses |
| 600 labels | The same eleven | `press` `accepted` in 8 to 9 s, `wait` met in 6 to 7 s, `tree` in 4 to 6 s |
| 3,500 labels | `wait`, `tree`, `press`, then `tree --max-nodes 2048`, `wait`, `press` 30 s apart | The first `wait` failed after 4.9 s at `stage=select-process`, on its second attempt. Both trees failed with the socket deadline after 25 to 26 s, about 12 s an attempt. The two presses and the second `wait` were refused by the value budget in 7 to 9 s, their snapshot read |

So the snapshot is not what runs out: at 3,500 labels it arrived in 7 to 8 s, inside its 40 s allowance. What ran out is a request with the standard 4 s allowance beside it: the centre hit that selects the process, once, and for `tree` a request after the snapshot, which is inferred from its 12 s an attempt (a snapshot's 8 s and one 4 s allowance), because a tree's error names no stage; after its snapshot a tree asks for the application again and for the centre hit again. The deadlines at 2,500 labels earlier that evening did not come back in eleven commands. Nothing was changed in the tool for it.

## The stage that runs out on a screen of 3,500 elements, and a longer allowance tried, 2026-11-28

**2026-11-28, morning**, the iPhone 13 mini (iOS 27.2.1, on its cable, awake, no passcode), Xcode 27.2 (27B52), on the tool's own tunnel, the probe launched with `-ProbeMany 3500`. A failed `tree` names its stage since that day, so what [the night before](#trees-past-512-nodes-and-past-the-decoders-value-budget-on-the-phone-2026-11-27) had to be inferred from timing could be read.

| Build | Commands | Result |
| --- | --- | --- |
| As committed (4 s for a request, 40 s for a snapshot) | `tree` and `tree --max-nodes 2048`, six in all | All failed in 10 to 12 s, "Accessibility socket deadline exceeded": `AX tree stage=start` in eleven of their twelve attempts, `stage=application-recheck` in one |
| The same | `wait`, `press`, `tree`, `wait`, `tree` | The first `wait` refused by the value budget in 9 s (`stage=snapshot`, its snapshot read); the `press` failed at `stage=select-process`; the other three at `stage=start` on both attempts |
| A temporary build with 20 s for every request, never committed | Five trees, a `wait` and a `press` | All failed at `stage=start`: about 42 s for the two attempts of a tree or a wait, 22 s for the press |
| As committed, the probe relaunched without options | `tree` | 15 nodes in 3 s |

So the inference of the night before was wrong in its detail: what runs out is the start of the session (the two requests that open it, before any element is asked for), not a request after the snapshot. And it is not slowness that a longer allowance would cover: with 20 s the start still got no answer, while the same service answered in 3 s once the large screen was gone. With that screen in front the phone's accessibility service stops answering new sessions after the first reads; why is not known. No `axauditd` report was added by the run. The allowance was put back to 4 s and nothing in the tool was changed.

## `settings --hardware-keyboard` with a web input focused on the phone, 2026-11-27

The same phone, session and versions, the probe launched with `-ProbeWeb YES` (its own `WKWebView`, a local page). `press --label "Web field" --index 2` was `accepted` and focused the input: the screenshot showed the software keyboard with the web form's accessory bar (previous, next, done) above it, and the app's tree (`tree --pid <probe>`, 114 nodes) had the keys, "Q" `visible: true`.

One batch: `[["settings","--hardware-keyboard","on"],["screenshot",…],["tree","--pid","<probe>","--max-nodes","2048"],["type","hola web","--layout","spanish-iso"],["screenshot",…],["tree","--max-nodes","2048"],["settings","--hardware-keyboard","off"]]`. Exit 0, `completed`.

| Step | Observed |
| --- | --- |
| `on` | `status: on`, `listedOnItsConnection: true` |
| The looks while held | No software keyboard; the accessory bar alone, at the bottom edge; the field focused with its caret. The keys in the app's tree at y 863, `visible: false` |
| `type "hola web"` | `dispatched`; the field and the probe's readout held "Hola web" ("Last: web-field:Hola web"): iOS capitalised the first letter of the field's text |
| `off` | `released`, `releasedBy: off-step`, `release: connection-closed`, `releaseVerified: false`, about 8.8 s held |
| A look after the batch | The software keyboard back by itself on the focused field, with predictions for its text; "q" at y 526, `visible: true` |

So a web input behaves as the SwiftUI field did, with one difference on the screen: the web form's accessory bar stays while the keyboard is away. The probe was relaunched without options and left in front on its default screen.

## Safari on the phone: Apple's iPhone page, the browser's own controls, and loads into new content processes, 2026-11-27

**2026-11-27, from about 23:53 local time**, the same phone and versions, on the tool's own tunnel. Two of Apple's sites only, `www.apple.com` and `www.swift.org`, each page opened with `open-url`, which brought Safari forward. Apple's country-or-region banner was left alone and nothing was typed.

**Apple's iPhone page**, refused whole on the morning of this day, before the tree's bound existed:

| Command | Result |
| --- | --- |
| `tree`, at once after `open-url https://www.apple.com/iphone/` | The page (`application.pid` the content process, the root a remote element naming Safari), 512 nodes, `truncated: true`, `totalNodes` 779, `valueLimited: false`, 8 s. 396 KB |
| `tree --max-nodes 2048` | All 779 nodes, `truncated: false`, 6 s. 617 KB |

**The browser's own controls**, with the page holding the display centre. `tree --pid <Safari>` (the root's `processIdentifier`) listed Safari's 65 nodes, its controls with identifiers that do not depend on the language (`BackButton`, `ReloadButton`, `MoreMenuButton`, `TabOverviewButton`) and labels in the phone's language.

| Command | Result |
| --- | --- |
| `press --id ReloadButton --pid <Safari>` | `accepted`, `application.selection: explicit-pid-hosting-centre-hit-test`, `hostedPid` the content process. The page was the same afterwards, as a reload leaves it, so the effect was not seen; the tree read at once after it was the page, 512 of 779 |
| `press --id MoreMenuButton --pid <Safari>` | `accepted`, the same selection; the screenshot showed Safari's page menu open over the page. A `tap` beside it closed it |

**Loads into new content processes.** Six `open-url` loads alternating between the two sites, a `tree` at once after each and another after that one:

| Load | Content process | First `tree` | Second `tree` |
| --- | --- | --- | --- |
| `swift.org` | A new one | The page, 222 nodes, 3 s | The page, 222 |
| `apple.com` | A new one | The page, 222 nodes, 3 s | The page, 268 |
| `swift.org/documentation/` | A new one | The page, 134 nodes, 5 s, on its second attempt (`retriedAfter`) | The page, 133 |
| `apple.com/iphone/` | The one from the run above | The page, 512 of its nodes, 6 s | The same |
| `swift.org` | The first load's | The page, 222 nodes | The same |
| `apple.com` | The second load's | The page, 222 nodes | The page, 268 |

So each page not open yet got a content process of its own, and a page already open kept its process (Safari went back to its tab). In all twelve reads the page was selected, never the browser; one first read into a new process failed once and succeeded on the tool's own retry. A screenshot and the tree's labels confirmed the second site's page was the one in front. Safari was left with these four tabs open, and the probe was relaunched and left in front on its default screen.

## `tree --pid` reports the display, and `slider --pid` on the phone, 2026-11-28

iPhone 13 mini (iOS 27.2.1) on its cable, display on, no passcode (`readiness`: `displayPower: on`, `passcodeRequired: false`); macOS 27.2.1, Xcode 27.2. Nothing was sent to any other device. A tree read with `--pid` now reads the display once and reports it as `display`, with no foreground selection and no recheck ([simulator record](simulators.md#tree---pid-reports-the-display-and-slider---pid-on-an-iphone-simulator-2026-11-28), [guide](../guides/direct-accessibility.md#current-native-tree-route)); before, `slider --pid` was refused on every route for want of that field.

The probe was relaunched with `-ProbeSwiftUI YES`; its pid was read from a `wait --id probe.swiftui.slider` result (own tunnel, cable).

| Step | Observed |
| --- | --- |
| Screenshot before | The SwiftUI form probe, Level 25 |
| `tree --pid <probe>` | `selection: explicit-pid`; `display` with bounds 375 x 812, `displayId` 1, `rot0`, point scale 3; `serviceDirectory: own-tunnel`, `ownTunnelLink: cable`; the slider's value `25%` |
| `slider --id probe.swiftui.slider 70 --pid <probe>` | Exit 0, `reached`: two drags, ending at 73 and then 70, `observedPercent` 70 |
| `tree --pid <probe>` after, and a screenshot | The slider's value `70%`; the screenshot showed Level 70 and the thumb moved right |

A `--pid` tree on a dark display (now returned without `display`, with `displayUnavailable`) was not provoked on the phone; a unit test covers it. Afterwards the probe was relaunched without options.

## `tree --pid` on a dark display, 2026-11-28

iPhone 13 mini (iOS 27.2.1) on its cable, awake at the start, no passcode; macOS 27.2.1, Xcode 27.2. Nothing was sent to any other device.

**Observed by laia-LLM, about 13:50 to 14:00 local time**, with the build of the section above. With the probe in front and its pid in hand, `button lock` turned the display off (`readiness`: `displayPower: off`). Then `tree --pid <pid>` failed, exit 1: "Direct physical tree failed: Invalid accessibility response: request returned no data.. AX tree stage=snapshot. …", on both of its attempts, while `tree` without `--pid` refused at once: "… display is off or its awake state is unknown …", `AX tree stage=display`. `wake` brought the display back (`status: awake`). So going on past a dark display, the choice made earlier that day, protected nothing: a dark phone's app answers no snapshot at all.

**Changed after it**: a `--pid` tree whose display read says the display is off (its backlight reads `off`) is refused before any accessibility request, with the refusal, category (`display-off`) and `inputSent: none` of a tree without `--pid`, at `AX tree stage=display`. A display read that fails or cannot tell still lets the tree go on with `displayUnavailable`; an Apple TV's external display and a simulator are unchanged ([guide](../guides/direct-accessibility.md#current-native-tree-route)). The selector commands were read, not changed: `press`, `scroll` and `set-value` read the display before anything else with or without `--pid` and refuse at `stage=display` on a display that is off or unknown; `slider --pid` reads `--pid` trees and is refused with them; `wait --pid` reads no display and was left as it is (not run on a dark display).

**Check after the change, at about 14:00**, from the built binary:

| Step | Observed |
| --- | --- |
| `readiness` | `displayPower: on`, `passcodeRequired: false` |
| `launch com.lemambo.manzanero.probeapp --relaunch` | The probe launched; its pid read from the result's `processIdentifier` |
| `button lock` | `status: dispatched` |
| `readiness` | `displayPower: off` |
| `tree --pid <pid>` | Exit 1 at once: "Direct physical tree failed: Primary display is off or its awake state is unknown. Wake/unlock the selected device before foreground AX inspection; no point query sent.. AX tree stage=display. Subscription cleanup: not-subscribed; confirmed=false. Route: serviceDirectory=own-tunnel, ownTunnelLink=cable. Tunnel assertion release: acknowledged; confirmed=true." |
| `wake` | `status: awake`, `displayPowerBefore: off`, `displayPower: on` |
| `readiness`, then `tree` | `displayPower: on`; the tree's application was the probe, `selection: centre-hit-test`, the same pid |

## `launch --wait-front` on the phone, 2026-11-28

**2026-11-28, evening**, the iPhone 13 mini (iOS 27.2.1, on its cable, awake, no passcode), Xcode 27.2 (27B52), macOS 27.2.1, on the human owner's word. Before each run `button home` put the Home Screen in front; then one `batch` launched the probe and read a tree, as an agent sends the two.

| Batch | Five runs each |
| --- | --- |
| `[["launch","com.lemambo.manzanero.probeapp","--relaunch","--wait-front"],["tree"]]` | Exit 0 each time; `front.status: in-front` on the first look, 1.80 to 1.86 s after the launch; the tree that followed was the probe's every time |
| The same without `--wait-front` | Exit 0 each time, and the tree was the probe's every time too |

So on the phone the option works by the display-centre selection, and a tree sent straight after a plain launch did not read the Home Screen in five runs: Apple's `devicectl` returns later than a simulator's launch does, by which time the app is in front. The option still removes the dependence on that timing. The hosted-process rule and a device with no accessibility route were not run. The probe was left in front on its default screen.

## `launch --wait-front` with a hosted web page, on the phone and the iPad, 2026-11-28

**2026-11-28, late evening**, the iPhone 13 mini (iOS 27.2.1, on its cable, awake, no passcode) and the iPad mini (6th generation) (iPadOS 27.2.1, over the network, in landscape), Xcode 27.2 (27B52), macOS 27.2.1, on the human owner's word. On the phone `button home` put the Home Screen in front before each run; then one `batch` launched the probe and read a tree.

| Batch | Observed |
| --- | --- |
| Phone, five runs: `[["launch","com.lemambo.manzanero.probeapp","--relaunch","--wait-front","--","-ProbeWeb","YES"],["tree","--max-nodes","6"]]` | Exit 0 each time; `front.status: in-front` on the first look, 1.78 to 2.44 s after the launch, with `observedPid` the page's process and `hostedBy` the launched one (the next PID each time); the tree that followed was the page's ("Web probe", "Top button") |
| Phone, five runs, the same with `-ProbeWebEmbedded YES` | Exit 0 each time; `in-front` on the first look after 1.48 to 1.83 s, `observedPid` the launched process and no `hostedBy`: the app holds the display centre there, and the tree was the app's |
| iPad, once, `-ProbeWeb YES` | `in-front` on the first look after 3.24 s, `observedPid` the page's process, `hostedBy` the launched one; the tree was the page's |
| iPad, plain launches of the default screen and of the SwiftUI form | `in-front` on the first look each time (4.09 s after the first launch following the install) |

So the hosted-process rule holds on a device: a web page that fills the display centre counts as the launched app in front, and the receipt says which process hosts it. `front-unknown` on an Apple TV the tool is not paired with was not run.

## The iPad mini, second run: a held hardware keyboard, the lockdown reads and the probe in a window, 2026-11-28

**2026-11-28, late evening**, the iPad mini (6th generation) (iPadOS 27.2.1), over the network (`ownTunnelLink: network` on every accessibility command), held in landscape (`rot270`, 1133 × 744 points), Xcode 27.2 (27B52), macOS 27.2.1. The device has top privacy restrictions: the human owner approved the list of steps beforehand, everything ran inside the probe app, every capture was deleted after reading, no value the lockdown reads returned is recorded here, and the probe was uninstalled at the end (a `launch` afterwards was refused as not installed). `build-run` with the hardware UDID and no signing option built, installed and launched the probe.

**`settings --hardware-keyboard`**, in the probe's SwiftUI form (`-ProbeSwiftUI YES`). Each look is a `tree --max-nodes 2048`, read for the key elements (`UIAccessibilityElementKBKey`), and a screenshot of the probe where one is named.

| Step | Observed |
| --- | --- |
| `press --id probe.swiftui.field`, `wait --label q --until visible` | Met. The software keyboard up: 42 key elements, 39 visible, `q` at (4, 381); the screenshot showed the docked landscape keyboard under the form |
| `batch`: `settings --hardware-keyboard on`, `tree`, `fill --id probe.swiftui.field iPad`, `tree`, `screenshot`, `settings --hardware-keyboard off`, `wait --label q --until visible`, `tree` | Exit 0, `completed`. While held: no key element in the tree at all (20 nodes against 83), the screenshot with no keyboard, the field still focused, and the form 7.5 points lower than with the keyboard up. `fill` answered `filled`, `route: set-value`, `valueMatches: true`, and the form's `Bound: "iPad"`, `Changes: 1`. The `off` step: `release: connection-closed`, `releasedBy: off-step`, held 17.1 s. The wait was met and the last tree had the keyboard back, 39 keys visible at the same frames |
| `settings --hardware-keyboard on --hardware-keyboard-seconds 5` | `status: released`, `releasedBy: deadline`, `release: connection-closed`, `listedOnItsConnection: true`, `releaseVerified: false`, held 5.1 s; a `wait --label q --until visible` after it was met on its first poll |

So a held keyboard service keeps an iPad's software keyboard away as it does a phone's. Unlike the phone, whose key elements stay in the tree below the screen, the iPad's leave the tree while the service is held, as on the iPad simulator in portrait ([record](simulators.md#a-simulated-hardware-keyboard-on-an-ipad-simulator-2026-11-27)). The floating and split keyboards were not run on the device.

**`battery`, `storage` and `diagnostics battery`.** Each answered `status: read` (exit 0) with every field of its receipt present: `battery` its `level`, `charging`, `externalPower`, `fullyCharged`, `present`, `externalChargeCapable` and `gasGauge`; `storage` its eight byte counts; `diagnostics battery` its cycle count, three capacities, voltage, current and the design ratio with its basis. Nothing was listed in `notReturned`.

They answer only while the Mac's `remoted` holds a connection to the device, and over the network that connection does not last: about a minute after the last `devicectl`-backed command, `storage` was refused once with "The device refused the connection (0xe800000c)" and then all three, five times in a row, with "The Mac's remoted has no connected CoreDevice connection for the device; nothing was read." (`remotectl dumpstate` listed no CoreDevice entry for the iPad then). A `readiness` brought the connection back, and the three read at once after it. The refusal is the documented one ([battery](../guides/battery.md)); what it does not say is that a command through `devicectl`, such as `readiness`, brings the connection up.

**The probe in a window (Windowed Apps).** The iPad had Windowed Apps chosen as found; no setting was read or changed. While the probe was a window only its own tree was read (`tree --pid`), no screenshot was taken, and no touch was sent to a point not known to be the probe's.

| Step | Observed |
| --- | --- |
| The default screen, `drag` from the window's corner curve inwards, three start points | The probe stayed full screen and its readout recorded each drag: its default screen defers the system's edge gestures (`preferredScreenEdgesDeferringSystemGestures`) |
| The SwiftUI form, `drag 0.987 0.978 0.65 0.60 1.0`, then `tree --pid <probe>` | A window: the application's windows 395 × 486, the root 486 × 395, every frame in the window's own coordinates from (0, 0) (the field at (24, 70.5)), the display still 1133 × 744. The result has no `applicationWindows` entry and nothing else that says the application is in a window |
| `launch --wait-front` (the window kept its size across a relaunch) | `in-front`: the hit test at the display centre answered the probe |
| `tap 0.6275 0.2796`, a point inside the window whatever its place within the bounds two earlier centre taps had given (they focused the probe's text field), then `tree --pid` | The probe's readout: the touch at (0.86582, 0.25514) of its 395 × 486 view, which is (342, 124) in the window for (711, 208) on the screen. So the window was at **(369, 84)**: centred across, 84 points from the top, not centred down |
| `press --id probe.touch.reset --pid <probe>` | Refused, nothing sent: "target centre hit is another native element (label 'Opened URL', identifier 'probe.url', frame 16,460 343x36)". The reset button's centre is (197.5, 380) in the window, (566.5, 464) on the screen; the tool hit-tested (521, 554.5) |
| `drag 0.6690 0.7580 0.992 0.988 1.0`, from the window's corner, then `tree --pid` | Full screen again: the window 1133 × 744 (the root now 744 × 1133); a screenshot showed the probe's default screen whole |

So on a physical iPad a windowed application answers as on the simulator, with frames in its window's coordinates, and the physical route does not notice the window. What it does instead is wrong in one particular: in a landscape interface `letterboxOffset` takes any root smaller than the display for an iPhone Duo's letterboxed application and moves the hit to a centred window of the root's size. Here that was (323.5, 174.5) for a window at (369, 84), with the root's sides the other way round from the window's. The press guard caught it, because the point answered another element. `slider` and `press --tap-if-hidden`, which refuse an unplaced window on an iPad simulator, have nothing to refuse by on a device: a drag or a tap computed from such frames would land on another point of the screen. Neither was run. Reading the window's place from SpringBoard's card, as the simulator route does, means reading SpringBoard's tree, which this iPad's rule forbids and which was not tried.

## `build-run` ended from outside during its build, 2026-11-28

**2026-11-28, late evening**, the iPhone 13 mini (iOS 27.2.1, on its cable), Xcode 27.2 (27B52). `build-run … ProbeApp --configuration Release --device <UDID>` started in the background and sent SIGTERM 5 s later, while `xcodebuild` was compiling: the tool exited 143 at once, with no receipt and nothing on stderr. `xcodebuild` went on alone, was still compiling 6 s later and had ended by itself 18 s after the signal. Nothing was installed or launched, since those are the tool's own later steps, and the build directory stayed. Two runs sent SIGINT instead built, installed and launched as if nothing had been sent (exit 0): a background job of a non-interactive shell starts with SIGINT ignored, and `build-run`, which is not under the signal scope, does not take it back. So an interrupted `build-run` touches no device and leaves a build running to its end.

## `build-run` interrupted during its build, with the signal scope, 2026-11-29

**2026-11-29**, the iPhone 13 mini (iOS 27.2.1, on its cable), Xcode 27.2 (27B52), macOS 27.2.1, with the build that puts `build-run` under the signal scope ([earlier](#build-run-ended-from-outside-during-its-build-2026-11-28)). `build-run … ProbeApp --configuration Release --device <UDID>` started in the background and signalled 5 s later, while `xcodebuild` was compiling.

| Signal | Observed |
| --- | --- |
| SIGTERM | Exit 143; stderr "Interrupted by SIGTERM; stopping build and run and attempting release."; nothing on stdout. Two seconds later no `xcodebuild` and no compiler of the build was running |
| SIGINT | Exit 130, the same line for SIGINT, nothing on stdout, and no `xcodebuild` or compiler left. The command now takes the signal although the shell had started it with SIGINT ignored |

Nothing reached the phone in either run. An interrupt during the install or the launch was not run.

## The iPad mini, third run: the refusals on a windowed probe, a floating keyboard, four contacts and a window beside Settings, 2026-11-29

**2026-11-29, about 01:45 to 02:15 local time**, the iPad mini (6th generation) (iPadOS 27.2.1), held in landscape (`rot270`, 1133 × 744 points), Xcode 27.2 (27B52), macOS 27.2.1, with the build that refuses a windowed application on a physical iPad. Every accessibility command ran over Apple's tunnel this time (`serviceDirectory: reused-saved-port`; `ownTunnelUnavailable`: "Apple's MobileDevice framework does not list the device"). The device has top privacy restrictions: the human owner approved the steps beforehand, including Apple's Settings for two of them; captures were taken only with the probe full screen and deleted after reading; of Settings only the identifiers and values of the Multitasking & Gestures page's own switches were printed, and no other content of it is recorded; the probe was uninstalled at the end (a `launch` afterwards was refused as not installed). Settings was already running and is left on that page.

**The refusals on a windowed probe**, the SwiftUI form (`-ProbeSwiftUI YES`).

| Step | Observed |
| --- | --- |
| `tree --pid <probe>`, full screen | Root 744 × 1133, window 1133 × 744, no `applicationWindows` |
| `drag 0.987 0.978 0.65 0.60 1.0` from the corner, `tree --pid <probe>` | A window of 395 × 486 (root 486 × 395). The tree has `applicationWindows.<pid>`: `placed: false`, `reason: "a device's window places are not read"`, and its note; the frames are the window's own (the field at (24, 70.5)) |
| `press --id probe.swiftui.field --pid <probe>` | Exit 1, `state=not-sent`, `stage=target-hit`: "The application is in a window whose place on the screen was not read (a device's window places are not read); its frames are in the window's own coordinates, so a hit test at the centre of the element's frame asks about another point of the screen. Make the application full screen first." |
| `set-value --id probe.swiftui.field windowed --pid <probe>` | Exit 1, the same sentence, `state=not-sent` |
| `press --id probe.swiftui.field --tap-if-hidden --pid <probe>` | Exit 1, `stage=live-attributes`: "…so the centre of the element's frame is another point of the screen and a tap there would land elsewhere. Nothing was sent." |
| `slider --id probe.swiftui.slider 60` | Exit 1: "slider: The application is in a window whose place on the screen was not read (a device's window places are not read); its frames are in the window's own coordinates, so a drag computed from them would land on another point of the screen. Nothing was sent." |
| `tree --pid <probe>` after the four | `Bound: ""`, `Changes: 0`, `Level: 25`: nothing had changed |
| The corner dragged back out, then `press`, `set-value … full`, `slider … 60`, `tree` | Full screen (no `applicationWindows`); `accepted`, `acknowledged`, `reached` with `observedPercent: 60`; `Bound: "full"`, `Changes: 1`, `Level: 60` |

So each refusal comes before any hit test, tap or drag, and a full-screen application is acted on as before.

**The floating keyboard under a held hardware keyboard.** Docked first: 42 key elements, 39 visible, the host 1133 × 428 at y 316.

| Step | Observed |
| --- | --- |
| `pinch 0.5 0.76 0.5 0.15 0.6` over the keyboard | Floating: the host 320 × 278.5 at (406, 291.5), 32 of 38 keys visible, `q` 32 wide |
| `batch`: `settings --hardware-keyboard on`, `tree`, `type hola`, `fill --id probe.swiftui.field 'Año flot'`, `tree`, `screenshot`, `settings --hardware-keyboard off`, `wait --label q --until visible`, `tree`, `screenshot` | Completed. While held: no key element in the tree, the host 1133 × 66 at y 675.5 and not visible; the screenshot showed no keyboard, only a small bar at the bottom right with the language key and the microphone, and the field with its caret. `type` was `dispatched` and the form's change count rose by four for its four letters; `fill` answered `filled` and `Bound: "Año flot"`. After the `off` step the wait was met and the keyboard was back floating, a little lower (the host 320 × 270.5 at (406, 322.5)), which the second screenshot showed |
| `pinch 0.5 0.615 0.15 0.7 0.6` over the floating keyboard | Docked again, at the frames it had |
| The Hide keyboard key held (`hold 0.9354 0.9156`, a wait, a `tree`, a screenshot, `release`), twice | No menu: the key drew pressed in the screenshot and the tree gained nothing, where the iPad simulator's key offers Undock, Split and Floating. The release hid the keyboard. The split keyboard was therefore not reached on this iPad |

**Four contacts**, the probe's default screen, each after `press --id probe.touch.reset`, with Settings › Multitasking & Gestures › Four & Five Finger Gestures and Productivity Gestures both switched off for the test (both were on as found; `press` by their identifiers, `…multitaskingAndGestures.fourAndFiveFingers` and `….productivityGestures`, read back 0 and 0, and afterwards 1 and 1 again).

| `multi-drag` | What the probe received |
| --- | --- |
| Four paths upward over 0.6 s, over 3 s, downward, sideways | 4 began, 4 moves in all, 4 cancelled |
| Four that stay put | 4 began, 4 ended |
| Three upward; five upward | All began and ended, 78 and 110 moves |
| Four, of which one moves; of which two move | 4 began, 4 ended, none cancelled |
| Four upward by 4 points | 4 began, 4 ended |
| Four upward by 15 points; by 37 points | 4 cancelled |
| Four moving apart from one another | 4 began, 88 moves, 4 ended |

So the device does what the simulator did ([record](simulators.md#simulator-completeness-run-ipad-iphone-duo-and-apple-watch)), and the cancellation is narrower than "four moving contacts": it takes all four moving the same way by more than a few points (between 4 and 15). One or two of the four moving, or the four spreading, reach the app whole. That is the shape of a four-finger pan that both switches leave in place; which component owns it is still not known.

**A window beside another application.** Settings open behind, the probe's SwiftUI form in its 395 × 486 window.

| Step | Observed |
| --- | --- |
| Window where the corner drag leaves it: `tree`, `launch --wait-front` | The display centre answers the probe: the tree is the probe's, marked windowed, and the launch reads `in-front` |
| `drag 0.5 0.126 0.2207 0.126 1.0` on the window's top edge, moving it left; `launch <probe> --wait-front --wait-front-seconds 3` | Exit 124, `timed-out`: "the last look found 37", another process, although the probe had just been launched and was on the screen. A `tree` without `--pid` gave no result for the probe; `press --id probe.swiftui.field` found no match, and with `--pid <probe>` was refused at `select-process` ("requested PID differs from display-centre process…"); `tree --pid <probe>` still read the probe, marked windowed |
| The window dragged back by its top edge | `in-front` again |
| The corner dragged to the screen's corner | The window grew to 736.5 × 660 and stopped. A tap at the screen centre, read from the probe's readout (the default screen, relaunched in the same window), placed it at (370, 84): a window keeps its top-left corner while it is resized, so it could not reach the display's size from there. The day before the same drag had ended full screen |
| The top edge dragged to the top-left corner, then the corner dragged out again | Full screen: window 1133 × 744, no `applicationWindows`; a screenshot showed the probe's default screen whole |

So on a device a windowed application that does not cover the display centre is not what `tree`, `press` and `launch --wait-front` take as the foreground application: they follow the display-centre process. `--pid` reads its tree, and nothing acts on it.

**The lockdown reads' refusal.** `battery` was run 2, 3 and 8 minutes after the last command and answered each time (`status: read`); `remotectl dumpstate` still listed the iPad. The connection did not lapse as it had the night before, so the refusal's new sentence was not seen on a device.

## `build-run` interrupted after its build, and `last-crash`'s quiet listing, on the iPhone 13 mini (2026-11-29)

The iPhone 13 mini (iOS 27.2.1, on external power), Xcode 27's `devicectl` 651.32, the probe's workspace built by `build-run` from a fresh build directory each time. A script sent SIGTERM to the tool the moment a `devicectl device install app`, or then a `devicectl device process launch`, appeared in the Mac's process list.

| Step | Observed |
|---|---|
| SIGTERM while `devicectl device install app` ran | Exit 143, nothing on stdout. The install ran to its end (`devicectl` printed the new installation URL) and the launch was not sent: the probe, running before with its old install, was no longer running afterwards. No `devicectl` process was left a second later |
| SIGTERM while `devicectl device process launch --terminate-existing` ran | Exit 143, nothing on stdout. The launch ran to its end ("Launched application with com.lemambo.manzanero.probeapp bundle identifier.") and the probe was running afterwards. No `devicectl` process was left. The tool's stderr line reads "Interrupted by SIGTERM; stopping build and run and attempting release. UI effect and release remain unverified.", the input commands' wording, although `build-run` holds nothing to release |
| `battery`, `storage` and `diagnostics battery` 150 s after the last command | Each answered (`status: read`). The phone was on external power and its connection did not lapse, so the refusal that names a lapsed connection was again not seen; it needs a device reached over the network only |
| `last-crash --bundle com.lemambo.manzanero.probeapp` | Exit 0, `found: false`, `candidatesListed: 0`, and stderr empty (0 bytes), while `reports list .` gave 38 entries on the same phone: the listing was read and none of it was printed, which before the 2026-11-25 fix `devicectl` wrote to stderr as a table |

## The day's new commands on the iPhone 13 mini, 2026-11-30

**2026-11-30, afternoon**, the iPhone 13 mini (iOS 27.2.1, build 24B156, on its cable: `devicectl` reports the transport `wired`), Xcode 27.2 (27B52), macOS 27.2.1, manzanero 0.2.0 built from `main`. The probe was installed and launched by `build-run tmp/probe-app/generated/ProbeApp.xcworkspace ProbeApp` with the hardware UDID, and relaunched for each screen with `launch --relaunch --wait-front` (every one `in-front`). `readiness` before the run: display on, no passcode required. Every accessibility command ran on the tool's own tunnel (`serviceDirectory: own-tunnel`, `ownTunnelLink: cable`; no `ownTunnelUnavailable`). The interface is 375 × 812 points, portrait. Each state below was read from a fresh `tree` after the command; the text was made up for the run (a 10-character string in a file with a trailing newline, a 4-character one piped by `printf`, a 6-character one in a file).

**Secret text from a file or standard input**, the controls screen (`-ProbeControls YES`, [probe](../internals/probe-app.md#controls-probe)):

| Command | Receipt | Readout afterwards |
| --- | --- | --- |
| `fill --id probe.controls.secure --text-file <file>` | `filled`, `route: set-value`, `requestedCharacters: 10`, `readBack: masked`, `maskedLengthMatches: true`, `valueMatches: null`; the step's `readBackUTF8Bytes: 30` | `UIKit secure: 10 characters`; the software keyboard came up (`q` visible) |
| `fill --id probe.controls.plain --text-file <file>` | `filled`, `valueMatches: true` | `Plain: 10 characters` |
| `fill --id probe.controls.swiftuiSecure --text-file <file>`, keyboard up | Exit 1, nothing sent: not visible, its centre's hit test answers the key `t` | Unchanged |
| `batch`: `settings --hardware-keyboard on`, `tree --compact`, that `fill`, `settings --hardware-keyboard off` | `completed`; the fill `filled`, `maskedLengthMatches: true`; the off step `released`, `releasedBy: off-step`, `connection-closed` | `SwiftUI secure: 10 characters` |
| `press --id probe.controls.plain`, then `printf '<10 characters>\n' \| type --text-file -` | `dispatched`, `characterCount: 10` | `Plain: 20 characters`: appended, the trailing newline not typed |
| `press --id probe.controls.secure`, then `printf '<4 characters>' \| type --text-file -` | `dispatched`, `characterCount: 4` | `UIKit secure: 4 characters`: the secure field replaced its text, as on the simulator |
| `set-value --id probe.controls.secure --text-file <6-character file>` | `acknowledged`, `requestedUTF8Bytes: 6`, `readBack: masked`, `readBackUTF8Bytes: 18`, `maskedLengthMatches: true` | `UIKit secure: 6 characters`; its tree value six bullets |
| `batch`: `settings --hardware-keyboard on`, `set-value --id probe.controls.swiftuiSecure --text-file <6-character file>`, `off` | `completed`, the set-value `acknowledged`, `maskedLengthMatches: true` | `SwiftUI secure: 6 characters` |

None of the three strings was in a receipt or on stderr: a `grep` for each over the kept stdout and stderr of every command above found only the plain field's own value in the batch's `tree` step, and stderr was empty for every command but the refused fill, whose message names no text.

**Switches**, the same screen:

| Command | Observed |
| --- | --- |
| `press --id probe.controls.toggle`, twice | `accepted` each; `Toggle: on`, then `Toggle: off` |
| `press --id probe.controls.switch` | Exit 1, nothing sent, `stage=live-attributes`: the hit test at its centre answers the row (`probe.controls.switchRow`, label "Probe switch"); `Switch: off` |
| `press --id probe.controls.switchRow`, twice | `accepted` each; `Switch: on`, then `Switch: off` |
| `press --id probe.controls.switch --tap-if-hidden`, then the row once more | `route: tap-at-frame-centre`, `tapped`: `Switch: on`; the row's press: `Switch: off` |

As on the simulator: the row carries the switch's traits and value (`button`, `toggleButton`, `0`), and the switch's own element reads not visible.

**Gestures by element**, the default touch screen. `probe.touch.recent-gestures` is 16,292 343x92, centre (0.5, 0.41626); the probe's readout records points in its view's own normalized space.

| Command | Receipt | What the probe recorded |
| --- | --- | --- |
| `long-press --id probe.touch.recent-gestures 1.2` | `dispatched`, `holdSeconds: 1.2`, `element.route: gesture-at-frame-centre`, `normalized` (0.5, 0.41626) | One contact at [0.50044, 0.41626], 0 moves, 1.204 s |
| `double-tap --id probe.touch.recent-gestures` | `operation: gesture`, `dispatched` | Two gestures, one contact each at the same point, 0.060 s and 0.062 s |
| `multi-tap --id probe.touch.recent-gestures --contacts 3` | `dispatched` | Three contacts at once (`maxActive: 3`) at x 0.39289, 0.50044 and 0.60711, y 0.41626, 0.082 s |
| `swipe --id probe.touch.recent-gestures --toward up --travel 0.2` | `dispatched`, `travelClamped: false` | From [0.50044, 0.41626] to [0.50044, 0.21634], 21 moves, 0.510 s |
| `drag --label 'Probe recent gestures' --toward right --travel 0.4 1` | `dispatched`, `travelClamped: false` | From [0.50044, 0.41626] to [0.90044, 0.41626], 30 moves, 1.004 s |

**`hit`**, the same screen:

| Point | What `hit` answered |
| --- | --- |
| 0.5, 0.86946 (the reset button's centre) | `probe.touch.reset`, "Reset probe", `inApplicationTree: true`, `treeMatch: same-object`, `answeredByApplicationProcess: true` |
| 0.5, 0.13547 | `probe.touch.summary`, `same-object` |
| 0.5, 0.41626 | `probe.touch.recent-gestures`, `same-object` |
| 0.5, 0.6 (empty space under the readouts) | `probe.url`, "Opened URL", `same-object` |
| 0.5, 0.02 (the status bar) | Exit 1: "Direct physical hit failed: Invalid accessibility response: semantic refusal or notification in request response (error 8).. AX hit stage=hit. Nothing was sent." |

**`--trait`**, the SwiftUI form with the same-label pair (`-ProbeSwiftUI YES -ProbeSameLabel YES`): the text "Save" at 24,303 31x17 (`staticText`) and the button at 24,336 55x31 (`button`), read through the device's own snapshot route.

| Command | Result | `Saves` afterwards |
| --- | --- | --- |
| `press --label Save` | Exit 1, nothing sent: two matches listed with their traits | 0 |
| `press --label Save --trait link` | Exit 1, nothing sent: "no match … that carries every trait asked for (link)" | 0 |
| `press --label Save --trait button` | `accepted`, the receipt's selector with `traits: ["button"]` | 1 |
| `press --label Save --index 1` | `accepted`, with the new `targetNote` naming `staticText` ([the simulator's record](simulators.md#press---label-save---index-1-accepted-with-nothing-done-2026-11-30)) | 1 |
| `wait --label Save --trait staticText --timeout 2` | `condition-met`, `matchCount: 1` | 1 |
| `double-tap --label Save --trait button` | `dispatched` | 3 |
| `press --label Save --trait button --index 1` | `accepted` | 4 |

**`tree --compact`**, sizes of stdout for `tree` and `tree --compact` read one after the other; both parsed as JSON.

| Probe screen | Nodes | `tree` | `tree --compact` | Share |
| --- | --- | --- | --- | --- |
| SwiftUI form with the same-label pair | 15 | 11,065 | 3,345 (38 lines) | 30 % |
| Default touch screen | 15 | 12,213 | 4,222 | 35 % |
| Sixty-row list (`-ProbeList YES`) | 97 | 60,402 | 14,181 | 23 % |
| Many elements (`-ProbeMany 600`), default bound | 512, `truncated: true` | 345,070 | 101,644 | 29 % |
| The same, `--max-nodes 2048` | 635, `truncated: false` | 427,542 | 125,937 | 29 % |

**Open-ended recording**, `record <path>.mp4 --backend coredevice` with no seconds, started in the background from an agent's shell on the default touch screen and signalled with `kill`. Each movie was read with `avmediainfo` and decoded whole with an AVFoundation reader.

| Stopped by | Exit | Receipt | Movie |
| --- | --- | --- | --- |
| SIGINT after about 8 s | 0 | `recorded`, `openEnded: true`, `limitSeconds: 300`, `stopCause: interrupted`, `backend: coredevice-videotoolbox`, `sourceFrames: 119`, `cleanup.deviceStopConfirmed: true`; stderr "Recording started (native video first frame)." and "SIGINT received; stopping the recording and finishing its movie. …" | H.264 1136 × 2464, 6.245 s, 120 pictures decoded from 0 to 6.243 s |
| SIGTERM after about 7 s | 0 | the same with `sourceFrames: 92` and the SIGTERM line | 5.012 s, 92 pictures decoded from 0 to 4.912 s |
| Nothing, left to its limit (started 15:24:24, ended 15:29:26 by the Mac's clock), the probe's still touch screen in front | 0 | `stopCause: limit`, `durationSeconds: 300`, `sourceFrames: 232`, `restarts: 0` | 233 pictures decoded from 0 to 299.998 s: a still screen sends few pictures, and none was lost to a restart |

A `tap` from another process during the second recording was refused before any input: "Device is controlled by another manzanero process (pid …, record). … no input sent." The first receipt printed `durationSeconds` as `6.2450000000000001`: the movie's duration went into the receipt as a `Double`. It is now written as a decimal of whole milliseconds (`ReceiptSeconds`), which the second recording, made with the fixed build, printed as `5.012`.

**Writing the clipboard**, the SwiftUI form (`-ProbeSwiftUI YES`). The human owner accepted that this run replaces the phone's clipboard; it was not read before the first write.

| Command | Result |
| --- | --- |
| `clipboard --set "<16 characters, ñ and ✓ among them>"` | `status: written`, `text: {bytes: 19, characters: 16}`, a note that the text is not shown; the text was nowhere in the receipt |
| `clipboard` | the same text, `bytes: 19`, `contentType: public.utf8-plain-text` |
| `press --id probe.swiftui.field`, `key v --modifier command` | `accepted`, `dispatched`. A `tree` then showed iOS's paste prompt over the probe ("Probe wants to paste from dtpasteboardd", with allow and deny buttons, in the phone's language), and the form's labels were not in it |
| `press --label <the prompt's allow button>` | `accepted`; the field's `value` and `Bound:` read the written text, `Changes: 1` |
| `printf '<12 characters, € last>\n' \| clipboard --text-file -`, then `clipboard` | `written`, `bytes: 14, characters: 12`; read back without the line ending |
| `batch` of `clipboard --text-file <file>` and `clipboard` | `completed`, `written` with `bytes: 11`, and the file's text read back |

So on the phone, unlike the simulator, Command-V pastes what `clipboard --set` wrote, once the system's question to the app is answered (whether it comes again on a later paste was not tried). `paste` was not needed and was not run.

Not run on the phone: landscape for the gestures by element and `hit`, and `paste`. The connection was the cable throughout, so the lockdown reads' refusal for a lapsed network connection was not looked for. Left on the phone: the probe installed and in front on its default touch screen; the switch and the toggle off; no keyboard service held (each `on` step was released by its `off` step); the clipboard holding the last made-up text written to it.

## hit where no element answers, 2026-11-30

**2026-11-30, evening**, the iPhone 13 mini (iOS 27.2.1, on its cable), Xcode 27.2, macOS 27.2.1, manzanero built from `main`. `readiness` first: display on, no passcode required. Every command ran on the tool's own tunnel (`serviceDirectory: own-tunnel`, `ownTunnelLink: cable`). The probe in front, 375 × 812 points, portrait (`rot0`). Nothing was sent by `hit`.

Before the change, on the probe's default touch screen, with `main` as it was:

| Point | `hit` |
| --- | --- |
| 0.5, 0.02; 0.1, 0.02; 0.85, 0.02 (the status bar) | Exit 1: "Direct physical hit failed: Invalid accessibility response: semantic refusal or notification in request response (error 8).. AX hit stage=hit. Nothing was sent." The message says the command was run a second time on a new connection, which failed the same way |
| 0.5, 0.99 (the home indicator's strip) | The same |
| 0.03, 0.75 (the probe's touch area, beside the readouts) | The same |

With `hit` reading error 8 as no element and asking once more with the container client type (2) on the same session ([guide](../guides/direct-accessibility.md#what-a-tap-would-reach-hit)), the same four points:

| Point | `hit` |
| --- | --- |
| 0.5, 0.02; 0.1, 0.02 | Exit 0, `element: null`, `hitRefused.deviceError: 8`, `container`: the probe's process, frame 0,0 375x812, no label; `answeredByApplicationProcess: true`; one attempt |
| 0.5, 0.99 | The same |
| 0.03, 0.75 | The same |

So on the phone the status bar and the home indicator's strip name no system process to accessibility: the container there is the probe's own, where the simulator names SpringBoard's Dynamic Island and clock as elements ([simulator](simulators.md#hit-where-no-element-answers-2026-11-30)).

Then on the SwiftUI form (`launch --relaunch --wait-front … -- -ProbeSwiftUI YES`, `in-front`), after `press --id probe.swiftui.field` (`accepted`); a `tree` showed the software keyboard's keys visible in the probe's process, `q` at 4.67,526 36.7x56.3 and `space` at 96.7,694.7 184x56.3:

| Point | `hit` |
| --- | --- |
| 0.0613, 0.6825 (`q`'s centre) | `q`, `same-object`, the probe's process |
| 0.5031, 0.8902 (`space`'s centre) | `space`, `same-object` |
| 0.003, 0.6825 (left of `q`) | `q` |
| 0.5, 0.96 (under the keys) | `element: null`, error 8; `container` in the probe's process, frame 0,519 375x293: the keyboard's area |

## Gestures by element and hit in landscape on the iPhone 13 mini, 2026-11-30

**2026-11-30, evening**, the same phone, versions and build as [above](#hit-where-no-element-answers-2026-11-30), on its cable, every accessibility command on the tool's own tunnel (`own-tunnel`, `cable`). The probe relaunched on its default touch screen (`launch --relaunch --wait-front`, `in-front`), which turns with the device; the interface turned with `rotate landscape-left`, then `landscape-right`, then `portrait`; no other setting was changed. Before acting, a `tree` read the display as 812 × 375 points, `rot270`, and a screenshot showed the probe upright in landscape; the probe's summary read `size: [812, 375]`. Its readouts record points normalized to its own (landscape) view. `probe.touch.recent-gestures` was at 16,292 780x92, centre (406, 338), normalized (0.5, 0.90133); `probe.touch.summary` at 16,64 780x92, centre (0.5, 0.29333). Each effect below was read from a fresh `tree` after the command.

Landscape-left (`rot270`):

| Command | Receipt | What the probe recorded |
| --- | --- | --- |
| `long-press --id probe.touch.recent-gestures 1.2` | `dispatched`, `element.point` (406, 338), `normalized` (0.5, 0.90133), `interface` 812 x 375 `rot270` | One contact at [0.5, 0.90133], 0 moves, 1.205 s |
| `double-tap --id probe.touch.recent-gestures` | `operation: gesture`, `dispatched` | Two gestures, one contact each at [0.5, 0.90133], 0.062 s and 0.061 s |
| `multi-tap --id probe.touch.recent-gestures --contacts 3` | `dispatched`, contacts at x 0.45074, 0.5, 0.54926 | Three contacts at once (`maxActive: 3`) at those x, y 0.90133: 40 points apart |
| `swipe --id probe.touch.recent-gestures --toward up --travel 0.2` | `dispatched`, end (0.5, 0.70133), `travelClamped: false` | From [0.5, 0.90133] to [0.5, 0.70133], 27 moves, 0.504 s: up on the landscape screen |
| `drag --label 'Probe recent gestures' --toward right --travel 0.4 1` | `dispatched`, end (0.9, 0.90133) | From [0.5, 0.90133] to [0.89984, 0.90133], 30 moves, 1.005 s |
| `swipe --id probe.touch.summary --toward left --travel 1 0.3` | `dispatched`, end (0, 0.29333), `travelClamped: true` | From [0.5, 0.29333] to [0, 0.29333], 15 moves, 0.306 s |

`hit` in the same orientation:

| Point | What `hit` answered |
| --- | --- |
| 0.5, 0.29333 (summary's centre) | `probe.touch.summary`, `same-object`; `point` (406, 110.00) |
| 0.5, 0.90133 (recent's centre) | `probe.touch.recent-gestures`, `same-object` |
| 0.85714, 0.096 (the field's centre, 596,16 200x40) | `probe.text.field`, `same-object` |
| 0.5, 0.02 (top edge) | `element: null`, error 8, `container` the probe's, 0,0 812x375 |
| 0.5, 0.99 | `probe.touch.recent-gestures`: its frame reaches past the bottom edge in landscape (292 + 92 > 375) |

Landscape-right (`rot90`, read from a `tree`, and a screenshot showing the probe upright): `long-press --id probe.touch.recent-gestures 0.8` landed at [0.5, 0.90133], 0.802 s; `swipe … --toward up --travel 0.3` went from [0.5, 0.90133] to [0.5, 0.60089], which the probe's own on-screen readout drew as (0.500, 0.901)->(0.500, 0.601); `hit 0.5 0.90133` answered `probe.touch.recent-gestures`, `same-object`, `orientation: rot90`.

So on the phone, in both landscapes, every gesture by element landed at the element's centre with its shape and spacing as in portrait and as on the simulator, `--toward up` moved up the screen as seen, and `hit` at each element's centre answered that element. No fault found. After `rotate portrait`, a `tree` read 375 × 812, `rot0`.

Left on the phone: portrait, the probe installed and in front on its default touch screen.

## The lockdown reads over the network after the connection lapsed, 2026-11-30

The iPhone 13 mini (iOS 27.2.1) taken off its cable by the human owner, listed by `devices` with `transportType: localNetwork`; Xcode 27.2's `devicectl` 651.32, macOS 27.2.1. The question was whether `battery`, `storage` and `diagnostics battery` show the refusal written for a device the Mac holds no connection to (it names `readiness` as the remedy), seen on the iPad mini on 2026-11-28.

| Step | Observed |
| --- | --- |
| 150 s with no command to the phone, then `devices`, then the three reads | Each answered (`status: read`, exit 0) |
| 300 s more with no command, then `battery` alone | The phone was no longer in the list of ready devices at the top of `devices`' result (it was still listed, further down, on the local network) |
| `battery`, `storage`, `diagnostics battery` in that state, by UDID | Each answered (`status: read`); the phone stayed out of the ready list afterwards |

So on this phone the lockdown reads open their own connection through the Mac's `remoted` and do not depend on the one `devicectl` keeps, even when `devices` no longer lists it as ready. The refusal was not seen, and its sentence remains read on no device; the iPad mini's refusal of 2026-11-28 is the only one observed.

## The foreground selection on the iPhone 13 mini, 2026-12-01

The iPhone 13 mini (iOS 27.2.1, build 24B156, on its cable), Xcode 27.2 (27B52), macOS 27.2.1, manzanero 0.2.0 built from `main` with the one rule for phones and iPads ([foreground selection](../guides/direct-accessibility.md#foreground-selection-on-a-device)). The question was whether the cases the centre hit alone used to select still select the same process now that the frontmost application is asked for too. Every command was a plain one, without `--pid`. The probe only, with the human owner's word for its reinstall and for the prompt's answer.

| Step | Observed |
| --- | --- |
| The probe's default screen, `launch --relaunch --wait-front`, then `tree` | `in-front`; the tree was the probe's, `application.selection: frontmost` (the phone named the probe frontmost and the probe answered the centre) |
| The probe's web screen (`-ProbeWeb YES`), `launch --wait-front`, `tree`, `press --label "Top button"` | `in-front` with `hostedBy` the probe; the tree was the page's process, rooted at the probe's remote element, `selection: centre-hit-test`, as before the rule; the press went to the page's process with the same selection and was `accepted` (its effect on the page was not read) |
| The probe with `-ProbeSystemEdges YES`, `swipe 0.95 0.0 0.95 0.15 0.3`, `tree`, `button home` | Control Centre opened on its first page; the tree was SpringBoard's (281 nodes, Control Centre's modules by their identifiers), `selection: frontmost`: the phone named SpringBoard frontmost while Control Centre was open, so both answers agreed. `button home` closed it and `launch --wait-front` found the probe in front again |
| The probe uninstalled and installed again with `build-run`, its status read `notDetermined`; `press --id probe.permission.request`, `tree` | The prompt "Probe quiere enviarte notificaciones" with `Permitir` and `No permitir`; the tree was SpringBoard's (104 nodes), `selection: frontmost`: the phone named SpringBoard frontmost while the alert was up, as a simulator does |
| `press --label "No permitir"`, `tree` | The press went to SpringBoard (`selection: frontmost`), `accepted`; the probe's tree came back with the status `denied`, as before the run |

So on a phone the selection is unchanged in every case tried: the probe, a web page in its web view, Control Centre and an alert. The phone names SpringBoard as frontmost for Control Centre and for an alert, so those two did not depend on the centre-hit rule for full-screen apps; the web page did. Safari was not used, to keep to the probe.

## The foreground selection on the iPad mini, 2026-12-01

The iPad mini (6th generation), held in landscape (`rot270`, 1133 × 744 points), the tool's own tunnel over the network (`ownTunnelLink: network`), Xcode 27.2 (27B52), macOS 27.2.1, manzanero 0.2.0 built from `main`. The device has top privacy restrictions: the human owner approved the run beforehand (the probe only, no captures, windows made by laia-LLM's gestures, the probe's notification prompt declined); only the probe's trees and SpringBoard's root line and the prompt's buttons were printed. The probe was installed by `build-run` at the start and uninstalled at the end.

| Step | Observed |
| --- | --- |
| `readiness`; `build-run`; `launch --wait-front`; `tree` | Awake and unlocked; the probe `in-front` and selected `frontmost`, full screen |
| `press --id probe.permission.request`, `tree` | The prompt was up; the tree was SpringBoard's (pid 37, 116 nodes), `selection: frontmost`: the iPad, like the phone, named SpringBoard frontmost while the alert was up |
| `press --label "Don’t Allow"` | Refused at `stage=target-hit` with error 8, `state=not-sent`. The alert's buttons read 48 × 140 at (293.5, 422.5) and (293.5, 570.5): portrait-shaped frames on the landscape screen |
| `hit 0.2802 0.6620` (the frame's centre) and `hit 0.4347 0.5733` (that point turned a quarter into the landscape interface) | The first answered no element, with SpringBoard's container of 744 × 1133 around it; the second answered `Don’t Allow` itself. So SpringBoard gives this alert's frames in portrait coordinates on the iPad mini held in landscape, and `press` hit-tests another point. The probe's own frames are not affected |
| `tap 0.4347 0.5733`, `tree` | The prompt closed; the probe's status read `denied` |
| `-ProbeSwiftUI YES`, `drag 0.987 0.978 0.65 0.60 1.0`, `tree`, `launch --wait-front` | A window of 395 × 486 (root 486 × 395), marked unplaced; `frontmost`, `in-front` (the window still covered the centre) |
| `drag 0.5 0.126 0.2207 0.126 1.0` (the window moved left of the centre), `launch --wait-front --wait-front-seconds 3`, `tree`, `wait --id probe.swiftui.field --until present` | First build: `timed-out`, "the last look found 37"; the tree was SpringBoard's (`centre-hit-test`) and the wait looked in it. The tree's new `application` fields then showed why: `frontmostPid` was the probe and `frontmostFillsDisplay` true, because the probe's root was never read: at the one-level depth the device counted the root's children but sent none, which the tree's normalizer refuses as malformed, and an unread root counts as filling the display |
| The same after the fix (the root record read alone, `AccessibilitySession.rootRecord`) | `tree`: the probe, `selection: frontmost`, `frontmostFillsDisplay: false`; `launch --wait-front`: `in-front`; `wait`: condition met in the probe, `frontmost-per-poll`; `press --id probe.swiftui.field`: found, and refused for the unplaced window ("Make the application full screen first"), `state=not-sent` |
| `drag 0.2207 0.126 0.5 0.126 1.0`, `launch --wait-front`, `drag 0.65 0.60 0.987 0.978 1.0`, `tree --pid` | Back in front; the window grew to a root of 486 × 763 and stayed a window. The human owner made it full screen by hand; `tree` then read 744 × 1133 with no window mark, `frontmost` |

So on the iPad a window beside the centre is now the foreground application for `tree`, `wait`, the selector commands and `launch --wait-front`, which on 2026-11-29 all followed the process at the centre. A permission alert is still selected (SpringBoard is frontmost), but in landscape its buttons cannot be pressed by `press`, whose hit test takes the alert's portrait frames for interface points.

## The iPad mini session: the landscape alert, the new commands and a window, 2026-12-01

The iPad mini (6th generation), held in landscape (`rot270`, 1133 × 744 points), the tool's own tunnel over the network, Xcode 27.2 (27B52), macOS 27.2.1, manzanero 0.2.0 built from `main` during the run. Top privacy restrictions: the human owner approved the session beforehand (the probe only; the probe's notification prompt raised and declined; `clipboard --set` overwriting the iPad's clipboard; an open-ended recording with the probe full screen, deleted unseen; Control Centre opened over the probe and its frames read). Only the probe's own trees, the alert's and Control Centre's frame shapes and identifiers were printed. The probe was installed by `build-run` and uninstalled at the end.

**The landscape alert.**

| Step | Observed |
| --- | --- |
| The probe's notification prompt raised, `tree` saved, the "Don’t Allow" button's ancestors read | The button (48 × 140 at (293.5, 422.5)) sat under SpringBoard's `SBAlertItemWindow`, whose frame was 744 × 1133 at (0, 0), the panel's portrait size; SpringBoard's own root above it was 1133 × 744, the interface's. So the window, not SpringBoard, gives its subtree in native portrait points |
| `hit 0.4347 0.5733` (the frame's centre turned into the interface), then `tap` there | The hit answered "Don’t Allow"; the tap declined the prompt (`denied`) |
| After the fix (`TurnedWindows`: a window of the panel's portrait size under a quarter-turned interface has its subtree, and those elements' live frames, moved into interface points by the inverse of the hit test's mapping), the probe reinstalled and the prompt raised again, `tree` | The buttons read 140 × 48 at (422.5, 402.5) and (570.5, 402.5): landscape, "Don’t Allow" on the left |
| `press --label "Don’t Allow"` | `accepted` in SpringBoard (pid 37, `selection: frontmost`); the probe read `denied` |
| Control Centre over the probe (`-ProbeSystemEdges YES`): `swipe 0.97 0.0 0.97 0.15 0.3` twice, then `swipe 0.97 0.0 0.97 0.4 0.5` | Each swipe began in the probe and was cancelled there (the probe's counters: 2 began, 2 cancelled after the first two), but Control Centre was not open afterwards: `hit 0.85 0.25` answered the probe's own label each time. The first `tree` after a swipe was refused at `selection-recheck` ("process changed during observation"). Control Centre's frames were therefore not read; laia-LLM stopped after three swipes |

**The new commands, the probe full screen.**

| Step | Observed |
| --- | --- |
| `hit 0.5 0.5` | The probe's `probe.touch.recent-gestures`, in the application's tree, `selection: frontmost` |
| `press --id probe.touch.reset --trait button` | `accepted` |
| `double-tap --id probe.touch.last-gesture` | `dispatched` with an `element` object; the probe: 2 gestures, 2 ended, at (0.5, 0.301) |
| `long-press --id probe.touch.recent-gestures` (no seconds) | Refused, nothing sent, with "long-press takes coordinates or an element selector, not both", which misled: only the seconds were missing. Fixed the same day: the refusal now names the hold duration |
| `long-press --id probe.touch.recent-gestures 1` | `dispatched`; the probe: one contact of 0.99 s at the element's centre |
| The controls screen (`-ProbeControls YES`), `set-value --id probe.controls.secure --text-file <file>` with 13 bytes | `acknowledged`, `requestedUTF8Bytes: 13`, the text not in the receipt; the field showed 13 bullets and the probe counted 13 characters |
| `clipboard --set="manzanero ipad test"`, `clipboard` | `written`, 19 bytes; read back exactly. The iPad's clipboard keeps that text |
| A fresh tree (the probe full screen, no window mark), then `record <file>.mp4 --backend coredevice` without seconds, two `tree` reads meanwhile, SIGTERM | Exit 0, `status: recorded`, `stopCause: interrupted`, 7.988 s; the movie was deleted unseen. (A first try with a `.mov` name was a usage error, exit 64: the output must be `.mp4`) |

**The probe in a window** (the SwiftUI form; the corner drag `drag 0.987 0.978 0.65 0.60 1.0`).

| Step | Observed |
| --- | --- |
| `launch --relaunch --wait-front -- -ProbeSwiftUI YES`, then the corner drag | The launch printed no status and the next tree was SpringBoard's: the relaunch had not brought the probe up, so the drag landed on the Home Screen, which was not read. The human owner checked it afterwards: nothing had moved. A second `launch --wait-front` brought the probe in front, and the corner drag then made a window of 395 × 486 |
| `double-tap --id probe.swiftui.field` | Refused before any input: "the application is in a window whose place on the screen was not read … a gesture there would land elsewhere" |
| `hit 0.5 0.5` | No element there (error 8), the container the probe's; this answer reported no window. Fixed the same day: the no-element answer reads the application's root and reports `applicationWindow` with `placed: false` and the reason, as the element answer does; run again, it did |
| `drag 0.65 0.60 0.987 0.978 1.0` (the corner back) | The window widened (root 486 × 1133) and stayed a window; the human owner made it full screen by hand |

**The lockdown refusal.** `battery` sent after several minutes with no command to the iPad, without a `readiness`, answered (`status: read`): the connection had not lapsed, and the refusal's sentence was again not seen.

## The iPad mini and the iPhone Duo: windows placed by hit tests, 2026-12-01

Later the same day, with the window placement by hit tests ([applications in windows](../guides/direct-accessibility.md#applications-in-windows)), Xcode 27.2 (27B52), macOS 27.2.1, manzanero 0.2.0 built from `main` during the run; both devices on the tool's own tunnel over the network. Both are under privacy rules: the human owner approved each session beforehand, the probe only; the hit tests kept only which process answered; of other processes only the selection fields were printed. The probe was installed by `build-run` and uninstalled at the end on each device.

**The iPad mini** (6th generation), landscape (`rot270`, 1133 × 744), the SwiftUI form.

| Step | Observed |
| --- | --- |
| The corner drag (`drag 0.987 0.978 0.65 0.60 1.0`), `tree` | `applicationWindows`: `placed: true`, `placedBy: hit-tests`, (369, 84, 395, 486), where the probe's own touch readout had put the same window on 2026-11-28; the root and every frame on the screen |
| `set-value --id probe.swiftui.field "placed window"` | `acknowledged`; the form read the value, one change |
| `slider --id probe.swiftui.slider 60` | Refused, nothing sent: the place was not taken in this command ("a region of 1133.0 x 660.0"). The `set-value` had focused the field, and the docked keyboard (the probe's own process) answers across the screen below the window. Fixed by reading the region's top first and its sides high in it; then refused again at 323.1 points wide: a row 48 points under the top crossed the window's controls, which another process answers there. Fixed by reading the sides on the first of several rows whose width is a window's |
| `slider` again, the keyboard still up | `reached`, `observedPercent: 62`; the probe read 61.6 |
| The top bar dragged left from its measured place (`drag 0.5 0.133 0.2207 0.133 1.0`), `tree` | First refused: the first point of the probe was the keyboard's ("1133.0 x 428.0"). Fixed by passing over a region that matches nothing for the next point of the application; then placed at (53, 84), beside the centre; `launch --wait-front` `in-front` |
| `set-value --id probe.swiftui.field "beside centre"` | `acknowledged`; the form read it |
| The top bar dragged from its measured place to the top-left (`drag 0.2211 0.133 0.1743 0.03 1.0`) | The window moved to (0, 32), as measured |
| The corner drag from the measured corner (`drag 0.3469 0.6935 0.995 0.995 1.2`) | Not a resize: the point (393, 516) was on the docked keyboard, which laia-LLM had not dismissed, and SpringBoard came to the front; a `launch --wait-front` timed out. The human owner brought the probe back full screen by hand and found nothing else changed. A drag at a window's lower part needs the keyboard dismissed, or its frame read, first |
| `launch --relaunch -- -ProbeSystemEdges YES` | Printed no status, and SpringBoard was frontmost after it, as on the earlier session; a plain `launch` afterwards brought the probe up `in-front`. Not investigated |
| A flick for Control Centre (`swipe 0.95 0.003 0.95 0.35 0.15`), `hit 0.85 0.3` | The hit answered the probe: Control Centre was not open, as with the earlier swipes; whether its frames are turned on the device stays unknown (on the simulator they are not) |

**The iPhone Duo**, unfolded by the human owner. The first attempt was stopped by the human owner, who was using the phone: `build-run` had installed and launched the probe without a question just before; nothing else was sent.

| Step | Observed |
| --- | --- |
| The upright probe (`launch --relaunch -- -ProbeAllowRotation NO`), the phone turned by the human owner, `tree` | Letterboxed: `placed: true`, `placedBy: hit-tests`, (241, 0, 469, 669), measured where the letterbox offset used to assume it |
| `press --id probe.touch.reset`, `double-tap --id probe.touch.last-gesture` | `accepted`; `dispatched`; the probe: two gestures, the last from (0.4996, 0.3348) of its view, the element's centre |
| The probe in split view, arranged by the human owner, `tree` | First: refused with "frame budget exceeded" at `stage=snapshot`: the measurement's hit tests ran past the session's 256 frames inside one snapshot. Fixed by an allowance per measuring hit. Then refused at "467.0 x 666.9 at (1.1, 1.0)", a point in on each side of the 469 × 669 pane. Fixed by a tolerance of 3 points and centring the window on what was read: placed at (0, 0, 469, 669); `frontmostFillsDisplay: false`, `selection: frontmost` |
| The Duo locked with its display off meanwhile: a `press` refused at `stage=display`, nothing sent; the human owner unlocked it, the probe still in split view (relaunched, a new pid), `tree`, `press --id probe.touch.reset`, `double-tap --id probe.touch.last-gesture` | (0, 0, 469, 669); `accepted`; `dispatched`; the probe: two gestures, the last from (0.5004, 0.3348), the element's centre. Before the placement this press was refused with the bare error 8 |


## The iPad mini: a `--pid` tree placed, Stage Manager, two windows and a window off the edge, 2026-12-01

The iPad mini (6th generation), landscape (`rot270`, 1133 × 744), the tool's own tunnel over the network, Xcode 27.2 (27B52), macOS 27.2.1, manzanero 0.3.0 built from `main` with the `--pid` window placement. Top privacy restrictions: the human owner approved the session beforehand: the probe (SwiftUI form) and, outside it, one try at Control Centre, a second app's window over the probe (Settings) and Stage Manager switched on and back. Of other processes only selection fields, window fields and Settings' multitasking rows were read. On the human owner's request one screenshot was taken to see a window's edge; it was read and deleted.

| Step | Observed |
| --- | --- |
| `readiness`; `build-run`; `launch --relaunch --wait-front -- -ProbeSwiftUI YES` | Unlocked, display on; installed and launched; `in-front` with exit 0, and stderr only "Launched application…": the relaunch that twice printed no status earlier the same day gave one this time |
| The corner drag (`drag 0.987 0.978 0.65 0.60 1.0`), `tree` | Placed by hit tests at (357, 84, 420 × 486) |
| `tree --pid <probe>`, `wait --pid <probe> --id probe.swiftui.field` | Both placed the window as without `--pid` (`selection: explicit-pid`, `placed: true`, the field at (381, 154.5) on the screen); the wait `condition-met`. Before this build a `--pid` tree marked the window unplaced |
| `slider --pid <probe> --id probe.swiftui.slider 60` | `reached`, `observedPercent: 62`, from 25 |
| The top bar dragged to the top-left (`drag 0.5004 0.133 0.1853 0.03 1.0`), `tree` | **Not placed**: "read: 420.1 x 454.0 at (0.0, 32.1)". The window had gone up under the status bar: a screenshot showed it from the top of the screen to about 486, and `hit` found the field at (210, 119.5) and nothing at (210, 87.5). The status bar answers with another process, so the window's top 32 points do not count with it and the region is 32 points short of the window's height. A drag to y 0.03 that ended at (0, 32) on 2026-12-01's earlier run ended under the status bar this time |
| The corner drag from the window's corner (`drag 0.3601 0.6371 0.997 0.995 1.2`), the keyboard not up | Full screen (root 1133 × 744): a window brought back to full screen by the tool |
| A slow swipe down from the top-right corner (`swipe 0.97 0.0 0.97 0.5 0.6`), twice | Control Centre did not open: SpringBoard's tree had no Control Centre window and the probe stayed in front. A `hit` right after the second swipe failed with "foreground process changed during the hit test", nothing sent. SpringBoard's windows were 1133 × 744, except `UIRootSceneWindow` and `_UISystemGestureWindow` at 2266 × 1488 |
| The probe windowed again, Settings launched | Settings opened full screen over it; the hidden probe's `tree --pid` failed twice at `stage=snapshot` ("request returned no data") |
| Settings made a window over the middle of the probe (`drag 0.987 0.978 0.55 0.55 1.0`), `tree`, `tree --pid <probe>` | The device named the probe frontmost again, and both trees refused to place it with the strips that showed ("11.0 x 482.1 at (345.9, 85.9); 34.2 x 482.1 at (753.9, 85.9)"). Each tree took 93 to 97 s, against a few seconds with one window |
| `launch com.apple.Preferences --wait-front`, `scroll --search` without `--pid` | `timed-out`: the device still named the probe frontmost with Settings' window on top of it, so the selection stayed on the probe |
| `tree --pid <Settings>`; `scroll --pid <Settings> … --search 30` | The tree placed Settings at (379, 84, 375 × 486) in 27 s; the scroll was refused at `stage=select-process` ("requested PID differs from foreground process…"), nothing sent. With two windows only the application the device names frontmost can be acted on by selector |
| The probe terminated | Settings frontmost and placed |
| The iPad lost its services meanwhile (`readiness`: developer-image services unavailable, display unknown); the human owner woke it | `readiness` then fine; the Home Screen was in front and Settings had to be launched again |
| Settings › Multitasking & Gestures › `…stageManager` pressed by identifier | Read back `selected` |
| Under Stage Manager: the probe launched, `tree`, `set-value --id probe.swiftui.field "stage manager"`, `slider … 40`, `tree --pid <probe>` | Placed by hit tests at (344, 84, 446 × 486), in 23 s; `acknowledged`, the form read the value with one change; `reached` at 39; the `--pid` tree placed too |
| `…windowedApps` pressed | Read back `selected` |
| The probe's top bar dragged right (`drag 0.5004 0.1331 0.9417 0.1331 1.0`), the probe's keyboard up | The device named Settings frontmost (its window read "375.0 x 232.1", the rest covered by the probe's keyboard). `tree --pid <probe>` refused to place the probe: "1133.0 x 428.0 at (0.0, 316.0); 217.0 x 660.1 at (916.0, 83.9)", the keyboard and the window's visible strip with the keyboard under it: a window partly off the screen is refused, not guessed |
| The probe terminated; Settings' top bar dragged to the top-left, its corner to the screen's corner, then a short drag from 1112 to the edge | Settings full screen again (1133 × 744), as before the run |

The probe's uninstall was refused by a permission check in the agent's shell, and the human owner left the probe installed.

## The iPad mini: a window under the status bar, a covered window's measurement and `--pid` on any window, 2026-12-01

The same iPad mini later that evening, the same setup, manzanero built from `main` with the three builds of that evening and the fix found during the run. The human owner approved the run (the probe and Settings, as in the run before; the probe stays installed). The display was off at first; the human owner woke the iPad.

| Step | Observed |
| --- | --- |
| The probe relaunched (`-ProbeSwiftUI YES`) | `launch --wait-front` `timed-out`: Settings was full screen and frontmost, and the probe's window was still partly off the right edge from the run before. `tree --pid` refused it in 9 s ("217.0 x 486.1 at (916.0, 83.9)") |
| Its top bar dragged back, then to the top-left under the status bar | Placed at (297, 84) in 10 s, then at **(0, 0)** in 7 s: the region read from the status bar's bottom was short of the window, and its top was read from the probe's elements. The field read at y 92.5: under the status bar the app's content moves down by its safe area. `hit` at the field's centre answered the field; `set-value` acknowledged |
| `slider … 30`, twice | `not-moved` both times. With the keyboard up after the `set-value`, the region read was taller than the window from the status bar's bottom, and that rule kept the region's top: the window was placed at (0, 32), the slider read at y 198 to 229, and a `hit` at its centre answered nothing, while the slider answered at y 181.5. **A wrong place, found by a hit before a third try.** Fixed the same evening: a taller region whose top is within 40 points of the screen's top has its top read from the application's elements, or it is refused |
| After the fix: `tree`, `hit` at the slider's centre, `slider … 30` | Placed at (0, 0); the hit answered the slider (`same-object`); `reached`, `observedPercent: 30`, the probe read 29.6 |
| Settings launched (full screen) and made a window | The device called the probe frontmost again, and the probe's window was whole and placed in 6 s: Settings had gone behind it, at (379, 84), placed through `--pid` in 8 s |
| `press --id BackButton --pid <Settings>`, its button clear of the probe's window | `accepted`, `selection: explicit-pid-placed-window`, `foregroundPid` the probe's; Settings went back to its main list. Before that evening's build, `--pid` of an application that was not the foreground one was refused at `stage=select-process` |
| `launch` of Settings, then a tap on its top bar | Neither brought Settings' window over the probe's |
| Settings dragged by its top bar over the probe's middle; `tree --pid <probe>`, `tree --pid <Settings>` | Settings at (217, 160) in 7 s. The probe was first refused in **8 s** (95 s in the run before): the region "445.9 x 454.0 at (0.0, 32.1)" had the window's width, and its top could not be read because the samples went down the window's middle, where the probe's left-aligned labels do not reach above Settings. With a second column of samples near the left, it was placed at (0, 0) in 7 s, and a `hit --pid` at the field's centre answered the field |
| `set-value --pid <probe> --id probe.swiftui.field "pid on any window"`; `press --pid <probe> --id probe.swiftui.slider` | Acknowledged and read back (the device still called the probe frontmost, so `explicit-pid+frontmost`); the press was refused at `stage=target-hit`, its centre under Settings' window, nothing sent |
| The probe terminated; Settings dragged to the top-left and resized to the screen by three drags | Settings full screen (1133 × 744), as before the run |

## The iPhone Duo: a held hardware keyboard with the split keyboard, 2026-12-02

The iPhone Duo, unfolded, its interface on the inner display in landscape (951 × 669 points, `rot90`), over the tool's own tunnel on the network; Xcode 27.2 (27B52), macOS 27.2.1. The human owner's word for the run, inside the probe only, was given that day; the probe was installed by `build-run`, launched with `-ProbeSwiftUI YES` and uninstalled at the end. Each capture was deleted after reading, and nothing outside the probe was read or is written here.

**The split keyboard is the Duo's own form there.** With the probe's field focused, the keyboard came up split with nothing done to it: in the probe's tree its keys ran in two halves, `q` to `t` on the left (x 83 to 368) and `y` to `p` on the right (from x 589), with `v` and a space key in each half; the screenshot showed the same. So no menu was needed to reach it.

**Held in a batch.** `settings --hardware-keyboard on`, `tree --pid <probe>`, `screenshot`, `type 'duo split'`, `tree --pid <probe>`, `settings --hardware-keyboard off`, `tree --pid <probe>`, `screenshot`:

| Step | Observed |
| --- | --- |
| While held | No keyboard in the screenshot; the probe's tree kept 42 key elements, none visible, below the display (y 681 on a 669-point display) and still in their two halves (`t` at x 236, `y` at x 664): the keys stay in the tree below the screen, as on a phone, not leaving it as on the iPad mini |
| `type 'duo split'` while held | Went in: `Bound: "duo split"` in the tree and the screenshot |
| After `off` | The split keyboard came back by itself, keys visible at y 440 with `t` at x 311 and `y` at x 589 as before; the screenshot showed it split, with the text kept |

The hold's receipt: `release: connection-closed`, `releasedBy: off-step`, held 12.2 s, `releaseVerified: false`.

**Found on the way, not changed.** With the probe full screen on the inner display (the human owner's look), the device's frontmost application was another process that did not fill the display, so the [foreground selection](../guides/direct-accessibility.md#foreground-selection-on-a-device) chose it: `launch --wait-front` timed out, and `press --pid <probe>` was refused ("requested PID differs from foreground process …"), while `tree --pid <probe>` read the probe. The field was focused by a `tap` at its centre from the probe's own fresh tree instead. That process was not read. Not looked into in this run.

## The iPad mini: a window beside the centre after the on-display check, 2026-12-02

The iPad mini (6th generation), landscape (1133 × 744 points, `rot270`), Windowed Apps, over the tool's own tunnel on the network; Xcode 27.2 (27B52), macOS 27.2.1. The human owner's word for the run that day, inside the probe, with one screenshot for the window controls asked for by the human owner; each capture was deleted after reading. The probe was installed by `build-run`, launched with `-ProbeSwiftUI YES` and uninstalled at the end. The check: that a window beside the centre is still selected after the [foreground selection](../guides/direct-accessibility.md#foreground-selection-on-a-device) began to ask whether a hit reaches a frontmost application that does not fill the display ([the Duo's record](iphone-duo.md#the-foreground-selection-with-a-frontmost-process-off-the-inner-display-2026-12-02)).

| Step | Observed |
| --- | --- |
| `launch --relaunch --wait-front` | First printed no status (as on 2026-12-01); the second ended `in-front` |
| `tree` | The probe opened in a window at (0, 0), 446 × 486, the display's centre outside it: `selection: frontmost`, `frontmostFillsDisplay: false`, `frontmostOnDisplay: true`; the window placed by hit tests at (0, 0, 446, 486) |
| `launch --wait-front` | `in-front`, `selection: frontmost` |
| `press --id probe.swiftui.field` | `accepted`, `frontmost`; the docked keyboard came up (39 keys visible from y 381) |
| `tap 0.9354 0.9157` (the Hide keyboard key, read from the probe's tree) | The keyboard went: no key elements in the tree |
| The corner dragged to the screen's corner (`drag 0.3910 0.6492 0.998 0.998 1.0`) | The window grew to 1110.5 × 744, 22.5 points short of the right edge, its top under the status bar; its place was not read (a region of 1110.5 × 712 at (0, 32)); its corner then sat on the screen's bottom edge, so no second drag was sent |
| The window controls | A `hit` at (40, 15) answered the status bar's clock. On the screenshot the controls' pill was just under the status bar, at about (42, 53); a `hit` there answered `window-controls:com.lemambo.manzanero.probeapp`, a `tap` opened it, and a `hit` at about (104, 54) answered `Zoom-button` |
| `tap` on `Zoom-button` | Full screen: the probe's root 744 × 1133, and the screenshot showed it |

## Escape and the window controls on the iPhone 13 mini and the iPad mini, 2026-12-02

The device round of the research run on six simulators that day ([record](simulators.md#escape-and-the-window-controls-repeated-on-six-simulators-2026-12-02)), before a `back` or a `window` command is built. The human owner's word for each device that day; on the iPad mini the run kept to the probe under its privacy rule. Xcode 27.2 (27B52), macOS 27.2.1. The escape action (2) and the presses on the window controls were sent by a temporary hook in `hit` (an environment variable that made it send one action to the element that answered, after its read), removed before the commit; every other step was the tool's own `build-run`, `launch`, `tree --pid <probe>`, `press`, `drag` and `hit --pid <probe>`. On the iPad a hit's answer was used only when it was one of the probe's own window controls (`window-controls:<probe bundle id>`, `Close-button`, `Minimize-button`, `Zoom-button`) or the probe itself, and otherwise counted as another process without being read; nothing behind the probe was read, and no screenshot was taken.

**The iPhone 13 mini** (iOS 27.2.1, 24B156, over the tool's own tunnel on the cable), the probe's [back screen](../internals/probe-app.md#back-probe):

| Case | Rounds | Result |
| --- | --- | --- |
| Pushed screen, escape sent to its button | 4 UIKit, 3 SwiftUI | `true` and `popped` every time |
| Ordinary sheet | 4, 3 | `true` and `sheet-dismissed` every time |
| Alert, escape sent to OK | 4, 3 | `true` and `alert-cancel` every time: Cancel, never OK |
| Root | 3 | `false`, nothing changed |

**The iPad mini (6th generation)**, iOS 27.2.1 (24B156), landscape (1133 × 744 points, `rot270`), Windowed Apps, over the tool's own tunnel on the network. The launch of the installed probe was refused first because the iPad was locked (`FBSOpenApplicationErrorDomain` 7, "the device was not, or could not be, unlocked"); the human owner unlocked it and the run went on.

| What | Observed |
| --- | --- |
| Before the corner drag | `hit --pid <probe>` at the screen's centre: the probe was the foreground application, and no process answered the centre or the drag's start (error 8, no element: no keyboard up) |
| `drag` from 21 points inside the bottom-right corner to (0.70, 0.62) | The probe became a window, 538 × 486 at (298, 84), placed by hit tests |
| Window controls, 3 rounds of Zoom, Minimize and Close | 9 of 9: the pill answered 32 points below the window's top, 41.5 in from its left edge, in every round, and after its press each button answered at its simulator offset; Zoom left the probe in front with no window (root 744 × 1133, the panel's portrait size of the full screen), Minimize left another application in front and `launch` brought back the same process, Close ended it (`launch` gave a new process). The window came back from Minimize at (309, 84), 516 or 538 points wide |
| Escape on the back screen | UIKit and SwiftUI, 3 rounds of each case: 18 of 18 as on the phone (popped, dismissed, alert cancelled); `false` at the root twice |
| Afterwards | The probe's window made full screen by its Zoom button (root 744 × 1133 with no window) and the probe uninstalled (`outcome: success`) |

Each round over the network took tens of seconds, mostly the probe's trees. The window was not at the top-left in this run; the pill under the status bar was read on this iPad earlier that day ([record](#the-ipad-mini-a-window-beside-the-centre-after-the-on-display-check-2026-12-02)).

## `back` and `window` on the iPhone 13 mini and the iPad mini, 2026-12-03

The commands built that day, run with the human owner's word for each device; on the iPad mini the run kept to the probe under its privacy rule, read no screenshot, and printed nothing a hit test answered outside the probe and its own window controls. The probe's [back screen](../internals/probe-app.md#back-probe), launched with `launch --relaunch --wait-front`; each case opened with `press --id probe.back.<push|sheet|alert>` and was read back from `probe.back.state`.

**The iPhone 13 mini**, over the tool's own tunnel on the cable:

| Case | UIKit | SwiftUI |
| --- | --- | --- |
| `back` at the root | Failed, exit 1: "Nothing went back …" | The same |
| `back` on the pushed screen | `went-back`, `screenChanged: true`; state `popped` | The same |
| `back` on the sheet | `went-back`, `screenChanged: true`; state `sheet-dismissed` | The same |
| `back` with the alert in front | Refused, exit 1: "An alert is in front ("Probe alert") …", nothing sent; `press --label Cancel --trait button` then gave `alert-cancel` | The same |
| `window zoom` | Refused, exit 1: the application "is not in a window: it fills the screen", nothing sent | Not run |

**The iPad mini (6th generation)**, landscape (1133 × 744 points). The probe was installed by `build-run`, whose launch was refused because the iPad was locked; the human owner unlocked it.

| Step | Observed |
| --- | --- |
| Full screen, `window zoom` and `back` at the root | Refused as on the phone ("not in a window"; "Nothing went back") |
| `drag` from 21 points inside the bottom-right corner to (0.70, 0.62) | A window 537 × 486 at (298, 84), placed by hit tests |
| `back` in the window, UIKit | Root: failed. Pushed screen and sheet: `went-back`, `screenChanged: true`, target point (566.5, 327), the window's centre; states `popped`, `sheet-dismissed`. Alert: refused with its title, then Cancel pressed by label |
| `window minimize` | `accepted`, 2 hit tests: the pill answered at (339.5, 116), 32 points below the window's top, and `Minimize-button` at its place; `launch` then brought back the same process, in the same window |
| `window close` | `accepted`, 2 hit tests, the same pill; `launch` then started a new process, in a window of the same size and place |
| `window zoom` | `accepted`, 2 hit tests; a tree then showed the probe in front with no window (root 744 × 1133, the panel's portrait size of the full screen) |
| Afterwards | The probe uninstalled (`outcome: success`) |

The SwiftUI form was not run on the iPad.

## `back` on the iPhone Duo and the iPhone 17 Pro Max, 2026-12-03

With the human owner's word for both phones, inside the probe only, its [back screen](../internals/probe-app.md#back-probe); no screenshot, nothing outside the probe printed, and the probe uninstalled from both afterwards (`outcome: success`). Each phone was locked or had the probe beside another app at first; the human owner unlocked them.

**The iPhone 17 Pro Max**, full screen, over the tool's own tunnel:

| Case | UIKit | SwiftUI |
| --- | --- | --- |
| `back` at the root | Failed: "Nothing went back" | The same |
| Pushed screen | `went-back`, `screenChanged: true`, target from the container hit; state `popped` | The same |
| Sheet | `went-back`; state `sheet-dismissed` | The same |
| Alert | Refused with "Probe alert", nothing sent; `press --label Cancel --trait button` gave `alert-cancel` | The same |
| `window zoom` | | Refused: the application fills the screen |

**The iPhone Duo**, unfolded, inner display in landscape (951 × 669 points, `rot90`), over the tool's own tunnel on the network. The probe was in split view in the right pane, 469 × 669 at (482, 0), with another app on the left, as the human owner had left it.

- Without `--pid` every command chose the process at the display's centre, not the probe: the device named the left app frontmost, and its root reported the display's size (`frontmostFillsDisplay: true`), so the selection was the centre hit. `launch --wait-front` timed out for the same reason. Every step was refused before any input: `back` and `press` read that process's tree whole, and it was deeper than 32 levels.
- With `--pid <probe>`, the same tree refused every command at `stage=select-process`, because `chooseProcess` read it whole to see whether it hosted or showed the probe, before looking at the probe's placed window. That read was changed to take the tree in part (`DirectAccessibilityAction.chooseProcess`, `HostedProcessActionTests`).
- After the change, SwiftUI: `back --pid` at the root reached the probe's window centre and failed with "Nothing went back"; `press --id probe.back.push --pid` was accepted. On the pushed screen the probe's window was no longer placed, and `back` and `press` were refused with nothing sent: the hit tests read 392.8 × 666.9 at (482.9, 1.0) and 467.0 × 563.1 at (482.9, 105.0), neither a window of the pane's size. The UIKit root, which has a navigation bar too, measured the same two regions and was refused the same way. Something drawn with a navigation bar, about the pane's top 105 points and its right 76 points, answers the hit tests as another process; what answers was not printed, under the Duo's privacy rule. The probe's root frame was reported 669 × 469, the pane's size turned a quarter.

So on the Duo `back` ran at one root only; the rest waits for the window measurement in a split view pane with a navigation bar.


## Window tiles and back in SwiftUI on the iPad mini, 2026-12-04

The iPad mini (6th generation), iPadOS 27.2.1 (24B156), on its cable, Xcode 27.2 (27B52), macOS 27.2.1, manzanero 0.3.0 built from `main`. The human owner approved the run inside the probe, in landscape and then in portrait, and turned the iPad by hand between the two. The probe was installed by `build-run` and uninstalled afterwards (`outcome: success`). Every read went through `tree --pid <probe>`. At the human owner's request there was one screenshot, of the probe's window with the Home Screen beside it; it was read and then deleted, and nothing in it besides the probe is recorded here.

**`back` in SwiftUI** (`-ProbeBack swiftui`), full screen in landscape (1133 × 744, `rot270`), `--pid <probe>`:

| Case | Observed |
| --- | --- |
| Root | Failed: "Nothing went back …"; state `root` |
| Pushed screen | `went-back`, `screenChanged: true`; state `popped` |
| Sheet | `went-back`, `screenChanged: true`; state `sheet-dismissed` |
| Alert | Refused with "Probe alert", nothing sent; `press --label Cancel --trait button` gave `alert-cancel` |

These are the same results as the UIKit form on 2026-12-03.

**`window left|right|top|bottom`** on the SwiftUI form (`-ProbeSwiftUI YES`). The probe was made a window by a corner drag from 21 points inside the bottom-right corner to (0.70, 0.62). After each tile, `launch` (without `--relaunch`) brought the probe forward, and `tree --pid` read its place. Right after a tile, before the `launch`, the Home Screen fills the other half and the probe's window could not be placed.

| Orientation | Command | Hit tests | Item read back | The probe's window afterwards |
| --- | --- | --- | --- | --- |
| Landscape, from 516 × 486 at (309, 84) | `left` | 16 | Left | 561.5 × 645.5 at (0, 0) |
| | `right` | 16 | Right | 561.5 × 645.5 at (571.5, 0) |
| | `top` | 18 | Top | 1133 × 486 at (0, 0) |
| | `bottom` | 16 | Bottom | 1133 × 486 at (0, 318), which reaches 60 points below the screen |
| | `zoom` | | | Full screen |
| Portrait (744 × 1133, `rot180`), from 375 × 486 at (185, 293) | `left` | 16 | Left | Not placed: the probe's root was 375 × 1064, and the hits read 370.9 × 1052 at (0, 0), so the window runs past the left edge |
| | `right`, `top`, `bottom` after it | | | Refused before anything was sent: the window was not placed |
| Portrait, a new window, same size and place | `top` | 16 | Top | 744 × 561.5 at (0, 0) |
| | `bottom` | 15 | Bottom | 744 × 561.5 at (0, 571.5) |
| | `right` | 13 | Right | Not placed, as `left` was |

In portrait a side tile is half of 744 points less the gap, about 367 points, and iPadOS keeps a window at least 375 points wide, so the tile runs off the screen. The tool refuses to place such a window, by design.

**Making the unplaced window full screen without a place.** `window zoom` cannot reach an unplaced window. Both times, the probe was brought back by its own controls with `hit` and `tap`, and each tap was sent only after `hit` answered the identifier:

- After the left tile: `hit` at (0.049, 0.048) answered `window-controls:<probe's bundle id>`, and a tap there opened the controls. Hits across that row answered `Minimize-button` at x 0.08 and 0.10 and `Zoom-button` at x 0.12 and 0.14. A tap at 0.13 made the probe full screen.
- After the right tile: hits across the top row answered the pill from x 0.54 to 0.58. After a tap at 0.55, `Minimize-button` answered at x 0.60 and `Zoom-button` at x 0.64, and a tap at 0.64 made the probe full screen.

The first time, laia-LLM asked the human owner to do this by hand. The human owner pointed out that the route was already recorded and that it belongs in the tool's own text, for every user. Since then, the `tree` note and `window`'s refusal for an unplaced window describe it, and so do the guide, the skill and the MCP server's instructions.

## An edge gesture on the iPhone 17 Pro Max, 2026-12-07

iPhone 17 Pro Max, iOS 27.2.1, over the network on the tool's own tunnel (`serviceDirectory: own-tunnel`, `ownTunnelLink: network`), Xcode 27.2, manzanero built from `main` with the refusal of `gesture --from-edge` on a device lifted behind an environment switch for this run. The run was the human owner's to name and stayed inside the probe, installed by `build-run`, launched with `-ProbeSystemEdges YES` and uninstalled afterwards; laia-LLM read and captured nothing outside it, and what the phone showed after the gesture is the human owner's report.

The gesture, both times: one contact from (0.5, 0.999) straight up to (0.5, 0.5) in 240 ms over five frames, then lifted.

| Step | Observed |
| --- | --- |
| `readiness` | Display on, `passcodeRequired: false` |
| `tree` after the launch | The probe in front, 440 × 956, its readout with no touch |
| The gesture without `--from-edge` | Reached the probe whole: began 1, moved 4, ended 1, cancelled 0, from (0.5, 0.99895) to (0.5, 0.5) in 0.237 s; the probe stayed in front |
| The gesture with `--from-edge bottom` | `dispatched`; `tree --pid <probe>` right after it failed at `stage=snapshot` with no data, on both of its attempts |
| `launch` without `--relaunch`, then `tree` | The same process and session; the readout still held only the first gesture: no touch of the second one reached the probe, not a begin and not a cancel |
| The same, sent a second time with the human owner watching the phone | The probe went away and the phone showed the screen the app had been launched from (the human owner's words: "the screen where the app was launched from, but not home") |

So a device takes a touch from the bottom edge for the system when its reports carry contact 0's swipe flags (locked and up), as a simulator does: the Home gesture, which returns to where the app's icon is.

**Not run:** the slow, held form (the app switcher), left out because it shows other apps' cards; the other edges; `drag` and `swipe --from-edge`, whose route (the Indigo event's edge field) has no device function; another device.

## swipe --from-edge on the iPhone 17 Pro Max, 2026-12-07

The same phone, route and rules as the run above, later that day, with manzanero built from `main` plus `drag` and `swipe --from-edge` for a device (the Indigo digitizer event's `edge` field, `ADCPerformEdgeTouch`; the human owner's decision). The probe was installed by `build-run`, launched with `-ProbeSystemEdges YES` and uninstalled afterwards; nothing outside it was read or captured.

| Step | Observed |
| --- | --- |
| `readiness`, `tree` after the launch | Display on, `passcodeRequired: false`; the probe in front |
| `swipe 0.5 1 0.5 0.5 0.25` | Reached the probe whole: began 1, moved 8, ended 1, cancelled 0, from (0.5, 1) to (0.5, 0.5) in 0.254 s; the probe stayed in front |
| `swipe 0.5 1 0.5 0.5 0.25 --from-edge bottom` | `dispatched`, `fromEdge: bottom`, `digitizerEdge: 3`; `tree --pid <probe>` right after it failed at `stage=snapshot` with no data |
| `launch` without `--relaunch`, then `tree` | The same process and session; the readout still held only the first swipe: no touch of the second reached the probe |

So the `edge` field of a device's Indigo event does what the reports' swipe flags did in the run above: the system takes the touch and the app receives none of it. What the screen showed this time was not reported back.

**Not run:** `drag --from-edge` (the same call with a longer duration), the slow form for the app switcher, the other edges, an edge step refused inside a `hold` (a unit-tested refusal), a device with a touchscreen per display, another device.


## The iPad mini in portrait: side tiles placed, the rest of Zoom's menu, and a keyboard under a window, 2026-12-09

The iPad mini (6th generation), iPadOS 27.2.1 (24B156), over the network on the tool's own tunnel (`ownTunnelLink: network`), Xcode 27.2 (27B52), macOS 27.2.1, manzanero 0.3.0 built from `main`. The human owner approved the run inside the probe, in portrait (744 × 1133, `rot180`), and named Settings as the second app for `halves`, `thirds` and `quarters`, for laia-LLM to handle. The probe was installed by `build-run`, launched on its SwiftUI form (`-ProbeSwiftUI YES`) and uninstalled afterwards (`outcome: success`). No screenshot was taken. Every tree was the probe's (`tree --pid <probe>`); Settings was launched by bundle identifier, and nothing of it was read but which process answered one hit test at its top bar. One `details` read, for the system's version, was made without asking first, which the rule for this iPad does not allow; only the version was read from it.

The probe was made a window each time by a corner drag from 21 points inside the bottom-right corner to (0.70, 0.62): 375 × 486 at (185, 293), once 447 × 593 at (149, 240) and twice 380 × 486 at (182, 293).

**Side tiles, placed since 2026-12-04, on the device.**

| Command | Observed |
| --- | --- |
| `window left --pid` | `accepted`, 16 hit tests, item "Left"; after a `launch`, `tree --pid` placed the probe 375 × 1064 at (−4, 0), `placedBy: hit-tests` |
| `press --id probe.swiftui.field --pid` in that tile | `accepted`, `explicit-pid+frontmost`; the keyboard came up |
| `tree --pid` with the keyboard up under the left tile | `placed: false`: "hit tests found no region of the application with the size of one of its windows (read: 370.9 x 1133.0 at (0.0, 0.0); 744.0 x 340.0 at (0.0, 793.0))" |
| `window zoom --pid` on that unplaced window | `accepted`, 26 hit tests, `controlsFoundBy: element-origin`; the probe's root read 744 × 1133 afterwards |
| `window right --pid`, from a new window | `accepted`, 16 hit tests, item "Right"; the probe 375 × 1064 at (373, 0), 4 points past the right edge |
| `press --id probe.swiftui.slider --pid` in that tile | `accepted`; the tile read the same place afterwards |
| `window zoom --pid` from the right tile | `accepted`, 3 hit tests; root 744 × 1133 |

Two things found:

- **A side tile with the docked keyboard under it is not placed.** The tile is 1064 points tall and the keyboard's region, which answers with the application's process, reaches from y 793 to the screen's bottom, so the region reads as tall as the screen and 370.9 points wide: a region past a side edge and taller than its window at once. `window zoom` still reached it.
- **A `tree --pid` in the right tile took about 28 s** (timed once), and the one after the press longer; the requests were not counted. The reads in the left tile and in a free window were not timed and did not stand out.

**The rest of Zoom's menu.**

| Command | Observed |
| --- | --- |
| `window fill --pid` on a 380 × 486 window | `accepted`, 16 hit tests, "Fill"; root 744 × 1133 |
| `window slide-over --pid` on a 375 × 486 window at (185, 293) | `accepted`, 19 hit tests, "Enter Slide Over"; the probe 375 × 1008 at (349, 44) |
| `window slide-over --pid` again | `accepted`, 19 hit tests, "Exit Slide Over"; back at 375 × 486 at (185, 293) |
| The window dragged by its top bar to (525, 293), then `window left`, `thirds` and `slide-over` | Each refused with nothing sent: "its rows of items would span x 538.0 to 752.0 on a screen 744.0 points wide"; the window read the same place afterwards, and `window zoom --pid` was accepted in 2 hit tests |
| `window halves --pid` on the only window, then `launch com.apple.Preferences` | `accepted`, 16 hit tests, "Left and Right"; after the launch the probe read 375 × 1064 at (−4, 0). The launch by bundle identifier answered the system's choice of the other app, so the Home Screen was neither read nor touched |
| `window quarters --pid` with Settings beside it | `accepted`, 15 hit tests, "Quarters"; the probe 375 × 561.5 at (−4, 0) |
| `window thirds --pid` | `accepted`, 15 hit tests, "Arrange thirds"; the probe `placed: false` ("read: 251.2 x 1129.1 at (308.1, 2.0)); another window may cover part of it"), as the covered windows were on the simulator |
| `launch` of the probe, then `window zoom --pid` | The launch brought the probe in front, where it was placed; `accepted`, 3 hit tests; root 744 × 1133 |

**Settings after `thirds`** was left at (−67, 0) with its controls past the left edge, and `window zoom --pid <Settings>` was refused with nothing sent ("The controls of com.apple.Preferences's window at (-67.0, 0.0) are past the screen's side edge … at x -25.5"). A hit test at (0.269, 0.047) answered Settings' process; one drag from there to (0.43, 0.047) moved the window, and `window zoom --pid <Settings>` was then `accepted` in 57 hit tests, `placed: false`, `controlsFoundBy: element-origin`. Its effect was not read. This is the drag by the top bar that `window` itself does not make.

**A free window with its keyboard.** With the window at (185, 293) the keyboard (from y 793) is 14 points under it: `tree --pid` placed it 375 × 486 at (185, 293) with the keyboard up. Dragged down by its top bar, with the keyboard over its last 69 points, it read 375 × 486 at (185, 376), `placed: true`. A hit at (0.5, 0.9) answered the probe's process with an element 66 × 64.5 at y 984: a key, in screen points, as on the simulator.

**Not run:** landscape; `halves`, `thirds` and `quarters` with three apps; the places of Settings' windows.

## The iPhone 13 mini under Xcode 27.3 release candidate, 2026-12-09

The iPhone 13 mini on its cable, Xcode 27.3 (27C47, a release candidate, Swift 6.4.4), macOS 27.2.1, manzanero 0.3.0 built from `main` with that Xcode and no source change. The human owner named the phone for this check. The probe, already installed, was built again with Xcode 27.3 and installed by `build-run` (`outcome: success`), launched on its SwiftUI form (`-ProbeSwiftUI YES`), and left installed. `readiness` first: connected, display on, no passcode required.

| Command | Observed |
| --- | --- |
| `tree --compact` | 12 nodes, the form's five identifiers; `serviceDirectory: own-tunnel`, `ownTunnelLink: cable` |
| `fill --id probe.swiftui.field 'Hola 27.3'` | `filled`; the field's value and the bound readout read "Hola 27.3" in the next tree |
| `slider --id probe.swiftui.slider 70` | `reached`; the screenshot showed Level: 72 |
| `tap 0.5 0.9` | `dispatched`; it landed on the keyboard's space bar, and the screenshot showed the bound text with a space added |
| `screenshot` | 1125 × 2436, `blankImage: false`; the form, the keyboard and both readouts as above |
| `record --backend coredevice`, 3 s | `recorded`, 1136 × 2464, no restart |
| `frames --count 2` | `captured`, stopped by the count |
| `logs --seconds 4 --bundle <probe>` | Returned over the tool's own tunnel |
| `battery`, `storage`, `diagnostics battery` | `read`, each |
| `key escape` | `dispatched` |
| `hit 0.5 0.5` | The probe's process, no element at the point |
| `back` at the form's root | "Nothing went back", as a root screen answers |
| `doctor` | Every entry available |

**Not run:** an Apple TV, an Apple Watch, an iPad or the iPhone Duo under Xcode 27.3; sound in a recording; the tool's tunnel over the network.

## The iPad mini: tiles remembered, under a divider, and with the keyboard under them, 2026-12-10

One iPad mini (6th generation), iPadOS 27.2.1, over the network on the tool's own tunnel (`ownTunnelLink: network`); Xcode 27.3 (27C47), manzanero built from `main` with the changes of the day ([simulator record](simulators.md#a-side-tiles-place-remembered-and-a-tile-under-a-split-views-divider-placed-2026-12-10)). The human owner said to start and named Settings as the second app; inside the probe only (`-ProbeSwiftUI YES`, installed by `build-run`), and of Settings only its window's size and place were read, by `tree --pid --max-nodes 2`. No capture was taken. Hit tests and requests were counted by a temporary counter that printed numbers only, not kept. The iPad was in landscape at the start and was turned to portrait by the human owner halfway.

**In landscape (1133 x 744):**

| Step | Observed |
| --- | --- |
| `window halves --pid` with the probe full screen | Refused, "it fills the screen", nothing sent |
| `drag` from the bottom-right corner inward, then `tree --pid` twice | A window of 558 x 486 at (288, 84), placed; 25.1 s, then 7.0 s |
| Settings launched, the probe launched again, `window halves --pid` | Accepted, 16 hit tests, "Left and Right" |
| The probe's place, read three times | 561.5 x 744 at (0, 0), under the split view's divider: 23.2 s measured; then confirmed by 7 container and 3 element hits, in 21.4, 17.2 and 8.3 s. In the 8.3 s read the 13 accessibility requests took 3.6 s together, so the rest of those times is not the measurement's |
| Settings' place | 561.5 x 744 at (572, 0) on the second read; the first printed no window entry and was not looked into |
| `slider --id probe.swiftui.slider 70 --pid` in the half | `reached`; the readout `Level: 70` |
| `window thirds --pid` | Accepted, "Arrange thirds". The probe 375 x 744 at (-2, 0): 51 requests and 17.6 s, then 12 requests and 5.7 s. Settings in the middle 375 x 744 at (379, 0): 53 requests and 19.2 s, then 10 and 6.1 s. No divider answered beside either |

**In portrait (744 x 1133):**

| Step | Observed |
| --- | --- |
| `tree --pid` after the turn | The probe 375 x 1133 at (185, 0), placed |
| `window left --pid`, `tree --pid` twice | Accepted; 375 x 1133 at (-4, 0): 56 requests (30 container hits, 21 element hits, one divider question) and 19.1 s, then 12 requests (6 and 3) and 6.3 s |
| `press --id probe.swiftui.level --pid` in the left tile | `accepted`, 12.6 s, the place confirmed |
| `window right --pid`, `tree --pid` twice | Accepted; 375 x 1133 at (373, 0): 58 requests and 19.9 s, then 12 and 6.0 s; the same `press` accepted in 9.2 s |
| `press --id probe.swiftui.field --pid`, the keyboard up under the right tile (its keys visible in the tree from y 855), `tree --pid` twice | Placed at (373, 0): measured again once, 73 requests and 24.3 s, then 12 requests and 6.3 s |
| `slider … 40 --pid` with the keyboard up | `reached`, the readout `Level: 41`, 28.2 s |

So on the device a side tile's next command costs 12 requests where the measurement costs 56 to 73, a half under the divider and a middle third are placed, and a side tile with the keyboard under it is placed and acted in.

**At the end** Settings was made full screen with `window zoom --pid` (its root then read 744 x 1133, no window entry) and the probe was uninstalled.

**Not run:** `thirds` and `quarters` with three apps; Slide Over and the rest of Zoom's lower row in landscape, run on the simulator only.

## The iPad mini: Zoom's menu in landscape, and thirds and quarters with three apps, 2026-12-10

The same iPad mini (6th generation), iPadOS 27.2.1, over the network on the tool's own tunnel; Xcode 27.3 (27C47), manzanero built from `main`. The human owner said to start and named the App Store as the third app beside Settings; inside the probe only (`-ProbeSwiftUI YES`, installed by `build-run`), and of Settings and the App Store only the root's size and the window's place were read, by `tree --pid --max-nodes 1` or `2`. No capture was taken. The iPad was in landscape at the start, with the probe still the left half from the run before, and the human owner turned it to portrait halfway.

**Zoom's menu in landscape (1133 x 744), the probe and nothing else in a window:**

| Command | Observed |
| --- | --- |
| `window slide-over --pid` | Accepted, 18 hit tests, "Enter Slide Over": 375 x 680 at (738, 44), placed |
| `window slide-over --pid` again | Accepted, 19 hit tests, "Exit Slide Over": back at 561.5 x 744 at (0, 0) |
| `window quarters --pid` | Accepted, 16 hit tests, "Quarters": 561.5 x 486 at (0, 0) |
| `window fill --pid` | Accepted, 16 hit tests, "Fill": the root the display's size, no window entry |

**Two windows and a full-screen app.** Settings and the App Store were launched and the probe launched again. Settings was full screen under the others, which was only seen at the end: while it was behind, every `tree --pid` of it failed with "request returned no data" at `stage=snapshot`, and `window zoom --pid` on it later said it fills the screen.

| Step | Observed |
| --- | --- |
| Landscape, `window thirds --pid` | Accepted. The probe 375 x 744 at (-2, 0); the App Store 375 x 744 at (379, 0), placed |
| Landscape, `window quarters --pid` | Accepted. The probe 561.5 x 486 at (0, 0); the App Store 561.5 x 486 at (572, 318), placed, read in 60.5 s |
| Portrait, `window thirds --pid` | Accepted. The probe 375 x 1133 at (-67, 0), placed; the App Store not placed, "read: 251.2 x 1129.1 at (308.1, 2.0)", the probe over its left part |
| Portrait, `window quarters --pid` and `window zoom --pid` on the probe at (-67, 0) | Both refused with nothing sent: the controls are 41.5 points in from the window's left edge, at x -25.5 |
| `drag` along the probe's top, 36 points down, 120 points to the right | `dispatched`; the window did not move |
| `drag` from 12 points down, 140 points right and 48 down, over 1.2 s | The window came free: 380 x 486 at (57, 55), placed |
| `window quarters --pid` then | Accepted. The probe 375 x 561.5 at (-4, 0); the App Store 375 x 561.5 at (373, 571.5), placed |

**Three windows, in portrait.** Settings and the App Store were each made a window by a drag from the bottom-right corner while in front (Settings 434 x 566 at (155, 253), placed; the App Store's root 375 x 486 and not placed, "read: 374.9 x 524.0 at (185.1, 255.0)").

| Step | Observed |
| --- | --- |
| `window thirds --pid` | Accepted, "Arrange thirds". The probe 375 x 1133 at (-67, 0), placed in 22.7 s. The App Store not placed, "read: 251.2 x 1129.1 at (308.1, 2.0)", 37.3 s. Settings not placed, "read: 184.7 x 1133.0 at (559.3, 0.0)", the part of it left on the screen at the right edge, and that refusal took 91.9 s |
| The same drag from the probe's top edge, after a tree read its place | 380 x 486 at (57, 55) again |
| `window quarters --pid` | Accepted, "Quarters". The probe 375 x 561.5 at (-4, 0) and Settings 375 x 561.5 at (373, 0), both placed. The App Store, a 375 x 561.5 window, not placed: "read: 370.9 x 1133.0 at (373.1, 0.0)", a region as tall as the screen in the right column, where Settings is above it |

What the three-window run shows: each arrangement is made, and the window the command names is placed every time; a window partly under another is refused, as it should be; a cut window with too little showing for an element to say where it is can take a minute and a half to be refused; and a window under another application's in the same column read as one region with it. The last two are not faults of the arrangement and were not looked into.

**At the end** Settings and the App Store were each brought forward and made full screen with `window zoom --pid` (each root then 744 x 1133, no window entry), and the probe was uninstalled.

**Not run:** three windows in landscape.

## The iPad mini: thirds and quarters with three windows in landscape, 2026-12-10

The same iPad mini (6th generation), iPadOS 27.2.1, over the network on the tool's own tunnel; Xcode 27.3 (27C47), manzanero built from `main`. The human owner asked for every run still owed on the iPad; Settings and the App Store as before, inside the probe only (`-ProbeSwiftUI YES`), and of the two Apple apps only the root's size and the window's place were read (`tree --pid --max-nodes 1`). No capture was taken. The iPad was in landscape, 1133 x 744.

Settings and the App Store were each launched, read as full screen and in front, and made a window by a drag from the bottom-right corner (558 x 486 at (288, 84) and 579 x 486 at (277, 84), both placed); the probe was a window of 380 x 486 at (230, 0).

| Command | The probe | Settings | The App Store |
| --- | --- | --- | --- |
| `window thirds --pid`, accepted, 18 hit tests, "Arrange thirds" | 375 x 744 at (-2, 0), 17.3 s | 375 x 744 at (760, 0), 28.1 s | 375 x 744 at (379, 0), 18.9 s |
| `window quarters --pid`, accepted, 15 hit tests, "Quarters" | 561.5 x 486 at (0, 0), 19.7 s | 561.5 x 486 at (572, 0), 40.8 s | 561.5 x 486 at (572, 318), 60.0 s |

Every window was placed in both arrangements. `press --id probe.swiftui.level --pid` in the probe's quarter was `accepted`.

**At the end** Settings and the App Store were made full screen with `window zoom --pid` (each root 1133 x 744, no window entry) and the probe was uninstalled. Nothing is owed on this iPad for `window` after this run.

## `profile list` and `paste` on the iPhone 17 Pro Max with Xcode 27.3 (2026-12-14)

Inside the probe, under the phone's privacy rule, on the human owner's word, over Wi‑Fi on the tool's own tunnel. `readiness`: unlocked, display on. `profile list` exit 0, through `devicectl`: its four lists counted only (configuration 2, provisioning 66, both partial lists 0); no profile is named here. The probe installed and launched by `build-run`; `press --id probe.text.field`, then `paste "ñandú ✓ 42"`: dispatched, and iOS asked whether the probe may paste ("Allow Paste" / "Don't Allow Paste", in the system's tree). The prompt went away by itself before a separate `press --label "Allow Paste"`, which was refused before anything was sent (no match). One `batch` of `paste`, `wait --label "Allow Paste"` and `press --label "Allow Paste"`, on the human owner's word to allow it, then put the text in the field: the probe read `ñandú ✓ 42`, 10 scalars, 14 UTF-8 bytes, one edit. The probe was uninstalled after.

**The Allow Paste prompt timed, the same day.** The probe installed again for this and uninstalled after; field focused, `paste` sent, then `wait --label "Allow Paste" --until visible` (0.25 s polls) and `--until gone`, nothing pressed. Three pastes in a row: the prompt was there at the first poll, 3.4 to 3.6 s after each paste returned, and still there when the 60 s wait for it to go ended; a plain `press --label "Allow Paste"` then pressed it (so the earlier refused press had come after the prompt had gone, not too soon). A fourth: there at 6 s, gone 135 s later, the phone unlocked with its display on. A fifth raised no prompt within 15 s. The human owner explained the closes: the prompt has no timeout and stays until something else is copied. So the sentence above, that it "went away by itself", was wrong: something had been copied meanwhile.

## The iPad Pro (11-inch) on iPadOS 26.6: what runs on a device older than 27, 2026-12-14

Xcode 27.3 (27C47), macOS 27.2.1, manzanero built from `main`. The iPad Pro (11-inch, 1st generation) on iPadOS 26.6 (23G71), on its cable (`transportType: wired`, the tool's own tunnel `cable`), Developer Mode turned on by the human owner after the cable connection, and registered with the development team the same evening. Inside the probe only (installed by `build-run --configuration Release`, launched, uninstalled after); the recording was deleted after its facts were read.

`readiness` answered `prerequisitesPresent` with `displayPower: unknown` and "displaysUnavailable: the Apple query failed". Apple's own query says why: `devicectl device info displays` answered "This device does not support "Get Display Information" because it does not report display information" (CoreDeviceError 1001, feature `com.apple.coredevice.feature.getdisplayinfo`), as the Apple TV HD on tvOS 26 does. Every command that reads the display information stops there, before anything is sent.

| Command | Result |
| --- | --- |
| `build-run` | works, once the device was registered with the team (before that, the build stopped at the provisioning profile, nothing sent) |
| `tree --pid <probe>` | works: the probe's 19 nodes, frames and values |
| `wait --id … --pid <probe>` | works: `condition-met` |
| `files list <probe bundle> .` | works |
| `key escape` | sent (`dispatched`); its effect not read |
| `type a` | sent (`dispatched`, layout `not-read`); nothing reached the probe's field, which was not focused, and focusing it needs `press` |
| `record <file> 3` (devicectl, the default backend) | works: a 3.1 s H.264 movie, 1668 × 2388 |
| `logs --pid <probe> --seconds 5` | ran on the own tunnel and received nothing; the probe wrote no line meanwhile, so this says nothing yet about the relay |
| `launch --wait-front` | launched; `front-unknown` |
| `tree` without `--pid`, `press` (with and without `--pid`), `set-value --pid`, `hit`, `tap`, `frames`, `record --backend coredevice` | fail at the display information (error 1001), nothing sent |
| `screenshot` | refused by the device: "does not support "Capture Screenshot"" (CoreDeviceError 1001, `com.apple.coredevice.feature.capturescreenshot`) |

So on iPadOS 26 the accessibility reads by `--pid` and Apple's recorder run, and every action, every touch, the foreground selection and screenshots do not: the actions and touch for want of the display information (size, orientation and the awake state), which the device does not offer before 27, and the screenshot because the device refuses it. Not run: `battery`, `storage`, `apps`, `button` (a Home press would leave the probe), `console`.
