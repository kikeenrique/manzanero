# Verification: iPhone Duo

What was observed on one physical iPhone Duo, inside the iOS probe, and on the iPhone Duo simulator. Part of the [verification record](readme.md).

## iPhone Duo displays

**2026-11-16**, `manzanero-research-duo` freshly booted, Home Screen and then Settings in front.

| Command | Observed |
| --- | --- |
| `displays` | Five displays: `LCD` id 1 primary, 1398 × 2034 px (466 × 678 pt), `activeOn`, active; `LCD-1` id 3, 2007 × 2853 px (669 × 951 pt), `rot90`, backlight `off`, not active (the research saw `activeOn` after its first boot); `TVOut`, `Wireless` and `Resizable` 0 × 0, not capturable. `defaultCaptureDisplay` 1 |
| `screenshot` (no option) | Exit 0; 1398 × 2034 PNG of the outer Home Screen (before: `Cannot choose between 2 displays`) |
| `screenshot --display LCD-1` | Exit 0; 2007 × 2853 PNG, black (the device is folded) |
| `screenshot --display LCD-9`, `--display TVOut` | Exit 1 before capture: unknown display, and no framebuffer, each listing `LCD (id 1, primary), LCD-1 (id 3)` |
| `screen` with Settings in front | `method: accessibility`, 122 nodes, display LCD in the receipt. A run directly after `launch`, with the Home Screen still in front, fell back to OCR because the Duo's Home Screen tree is empty (known from the research) |
| `screen ocr --display LCD-1` | `method: ocr`, 2007 × 2853 image, display `LCD-1`, `primary: false` |
| `screen tree --display 3` | Refused before capture: the tree describes the primary display only |
| `record 2` (no option), `record 2 --display primary-1` | 2.02 s H.264 at 1398 × 2034 (display LCD), and 2.02 s at 2006 × 2852 (display LCD-1) |

On `manzanero-research-tv` the first version refused `screenshot` (`no single capturable primary display`): its only display, `TVOut`, reports `nativeSize` 0 × 0 and backlight `off` while its current mode is 1920 × 1080. Capturability now follows the current mode's size; `displays` lists TVOut as capturable and primary, and `screenshot` ran with the unchanged `simctl` arguments (simctl: `Defaulting to display … TVOut`).

Not observed: an unfolded Duo (no fold control exists yet), so nothing showed on `LCD-1`, and trees and touch were not tried on it.

## The Duo simulator's inner display in other orientations

**2026-11-25, evening**, a second simulator of the Duo runtime made with `create-simulator` (deleted afterwards: the project's `manzanero-research-duo` already existed), unfolded, the iOS probe installed by `build-run`, shut down afterwards.

| Step | Observed |
| --- | --- |
| `rotate` to `landscape-right`, `portrait`, `landscape-left` and `portrait-upside-down`, the probe allowing every orientation | Each accepted by `devicectl` (`deviceOrientation` as asked, orientation lock off), and each time `displays` read `LCD-1` at `rot90` and the tree `rot90`, 951 × 669 points: the inner display did not turn. `press --id probe.touch.reset` accepted and `tap 0.25 0.4` sent in all four |
| The probe relaunched portrait only (`-ProbeAllowRotation NO`), the device in `portrait` and in `landscape-left` | `LCD-1` still `rot90`, 951 × 669 points: the app letterboxed, as recorded on 2026-11-21 |
| `tap 0.25 0.4` at `rot90`, the probe reset first | The probe's last gesture: one contact from and to (0.24991, 0.4001), 0.086 s |

The same evening the Home Screen was read again on `manzanero-research-duo` (the Duo runtime, iOS 27.2 24B91016s, the only one installed for it): folded, `tree` was refused (error 18); unfolded, the simulator returned no snapshot data at full depth or at depth 10 for 12 s; `screen` fell back to OCR both times. Unchanged since 2026-11-16; it waits for a later runtime.

So on the simulator the unfolded inner display is always `rot90`, whatever the device orientation and whatever the app allows; its other orientations exist only on the device, where the inner display read `rot0` and `rot90` on 2026-11-25 with trees, presses and taps in both ([record](#first-run-on-a-physical-iphone-duo)).

## The iPhone Duo's commands beyond the probe

**2026-11-25, afternoon**, the paired iPhone Duo (iOS 27.2.1), on the human owner's word for the six commands that reach beyond the probe, under its privacy rule: the iOS probe installed by `build-run` and in front, nothing of another app printed or kept, every output deleted after its counts were read, the probe uninstalled after the run.

| Step | Observed |
| --- | --- |
| `paste "Pegado ¿sí? 🍎"` into the probe's field (it replaces the clipboard) | Exit 0, and iOS asked "“Probe” would like to paste from “dtpasteboardd”": the pasteboard's text came from the device's developer pasteboard service, another process. `press --label "Allow Paste"` answered it, and the field read exactly `Pegado ¿sí? 🍎` |
| `settings` (read only) | Exit 0, the device's current settings read; nothing changed |
| `apps` | Exit 0, 275 apps listed, the probe among them; only the count was read |
| `reports list` | Exit 0, 18 entries in the top directory; only the count was read |
| `button lock` | `dispatched`; `readiness` then read `displayPower: off` and `passcodeRequired: true` |
| `wake` | Exit 1, `awake-locked`: the display came on (`displayPower: on`) and the lock screen stayed, because the Duo needs its passcode after a lock and `wake` never enters one; the human owner unlocks it |

So every command family has now run on the physical Duo. A paste into an app asks the person once for that app, since the text comes from another process; answer it by its label, as above.

## First run on a physical iPhone Duo

**2026-11-25, around 01:00**, the iPhone Duo paired with the Mac (`iPhone19,4`, iOS 27.2.1, build `24B91034`) over the local network, unfolded, with the human owner's word for each step. The device has the iPad mini's privacy restrictions, so everything ran inside the probe app (`build-run` installed it), every capture was deleted after reading, and nothing else on it is recorded here. `xcodebuild` logged that it could not parse the build string `24B91034`; the build, signing and install went through.

| Step | Observed |
| --- | --- |
| `devicectl device info displays` | Two integrated displays, as on the Duo simulator: the outer `LCD` (id 1, `primary: true`, 1398 × 2034 pixels, 466 × 678 points at 3×, `backlightState: off`) and the inner `LCD-1` (id 2, `primary: false`, `activeOn`, bounds 2007 × 2853, `nativeSize` 1878 × 2670, `nativeOrientation: rot0`, `currentOrientation: rot90`); the device `landscapeRight`. Each has its own `uniqueId`. Both panels are native portrait: no sideways panel, unlike the iPad and the watch |
| `readiness`, before a fix | `displayPower: off`: it read the primary display only. Fixed the same night: every physical display read takes the display the interface is on (`DeviceUIReadiness.interfaceDisplay`, the simulator's rule); `readiness` then said `on` |
| `tree`, twice, before a fix | The application selected by the centre hit test was a system process of the outer display, not the probe, both times (the probe was in front): physical hit tests always named display 0. Both trees were deleted unread. Fixed: hit tests carry the inner display's ID when the interface is there (`AccessibilityDisplay.hitDisplayId`) |
| `tree` after the fix | The probe, on the tool's own tunnel over the network (`ownTunnelLink: network`); display id 2, 669 × 951 points, `rot0`: by then the inner display read upright, the probe being portrait only, and it filled the display with no letterbox |
| `press --id probe.touch.reset` | Accepted |
| `tap 0.5 0.5`, before a fix | Dispatched, and the probe counted no touch: Indigo digitizer samples go to the primary display, as on the simulator |
| `screenshot`, before a fix | 1398 × 2034 and black (`blankImage: true`): `devicectl` captures the primary display unless given `--display-unique-id`. Fixed: a physical screenshot names the interface display when it is not the primary one; then 2007 × 2853, the probe whole and upright |
| `tap 0.5 0.5` after the fix | `route: universal-hid`, six reports to the inner display's own touchscreen (`CoreDevice touchscreen(<unique ID>)`, surface 258): the probe recorded one contact, began and ended at (0.50025, 0.50018), 0.12 s |

Later the same night, still unfolded and inside the probe:

| Step | Observed |
| --- | --- |
| The probe, portrait only, with the device held in landscape | The inner display turned to portrait for the probe (`rot0`), so the person holding the device saw it sideways; once the device was turned, the inner display read `rot90` (951 × 669 points) and the probe was letterboxed as on the simulator |
| `test:probe-touch --no-pull` (built-in plan) | 14 of 14 actions and 29 of 29 contacts delivered, one to five at once, taps, a long press, a swipe, a drag, a pinch, multi-drags and two gesture sequences; worst start error 0.0003, all through the inner display's touchscreen |
| `type 'Hola Duo 123'`, `set-value 'añadido ñ €'` in the probe's field | Both exact |
| `record … 5 --backend coredevice`, `frames --count 1`, before a fix | Both failed at the decoder: "coded dimensions 1408x2016 differ from negotiated 1408x2048". The kept stream (`MANZANERO_KEEP_STREAM=1`) decoded with ffmpeg at 1408 × 2016: the inner display, sideways, fitted into the middle of the frame with black bands above and below; 1408 × 2048 is the outer display's size, padded. Fixed: a coded size up to a sixteenth smaller than the negotiated one is accepted |
| The same after the fix | `record`: 5.0 s, 80 frames, 1408 × 2016, no restart. `frames`: one picture, not black or flat. Both show the inner display sideways at about half its resolution, as the device sends it (deleted after reading) |

Folded by hand, the probe in front on the outer display, with the fixes in:

| Step | Observed |
| --- | --- |
| `devicectl device info displays`, `readiness` | `LCD` `activeOn`, `LCD-1` off; `displayPower: on` |
| `tree` | The probe, display 1, 466 × 678 points, `rot0`, on the tool's own tunnel |
| `press --id probe.touch.reset`, `test:probe-touch --no-pull` | 14 of 14 actions and 29 of 29 contacts delivered, worst start error 0.0004, through the outer display's own touchscreen (the device has two, so touch names one) |
| `type 'Plegado 42'` | Exact |
| `screenshot`, `frames --count 1` | Both 1398 × 2034, upright, the probe whole, not black (deleted after reading); the stream negotiated 1408 × 2048 and the frame was cropped to the display |

Then unfolded again, in landscape, the probe relaunched with `-ProbeAllowRotation YES`:

| Step | Observed |
| --- | --- |
| `tree` | The probe full screen on the inner display, 951 × 669 points, `rot90` |
| `press --id probe.touch.reset`, `tap 0.25 0.4` | Accepted; the tap went to the inner display's touchscreen and the probe recorded it at (0.2499, 0.4001) |
| `screenshot` | 2853 × 2007, landscape, upright, the probe whole (deleted after reading) |
| `wait --id probe.touch.reset --until gone --timeout 60`, the device folded by hand 10 s in | After 9 polls (16 s) the wait stopped with "display geometry/orientation changed during the wait; the condition is not reported", no input sent, the session closed and the tunnel released. Its last poll, after the fold, had found the element absent in process 37: without the display check it would have reported `gone` |

The other families, folded, inside the probe:

| Step | Observed |
| --- | --- |
| `console` the probe, 5 s | Its stdout lines arrived; the launch ended at its bound with signal 2, which closes the probe: a command meant for the probe that follows needs a `launch` first |
| `logs --bundle` the probe, 15 s, `debug`, with two presses of `probe.log.emit` | 370 entries, all the probe's, its two emitted lines among them, on the tool's own tunnel (`ownTunnelLink: network`), `stopReason: duration`. Unlike the watch's relay, the Duo's sends |
| `last-crash --bundle` the probe | Printed the device's whole crash-report directory listing (54 entries) before its answer: it does not keep to the bundle while it lists. Nothing of it is recorded; on a device under a privacy rule it is not to be run |
| `files list` of the probe's container | Its four directories |
| `batch`: press, `tap 0.5 0.3`, `wait` | Three of three steps; the tap recorded at (0.500, 0.300) |
| `handoff --until visible --id probe.touch.reset` | Ended by itself, `status: observed`, 5 s |
| `test:mcp-press` (a real MCP session) on `probe.touch.reset` | Passed |

After the hold was built for a device with two touchscreens (its stream names the display's own touchscreen):

| Step | Observed |
| --- | --- |
| `batch` `hold 0.3 0.3`, `tap 0.7 0.7`, `release`, folded (outer display, surface 257) | Completed; the tap was merged into the hold's stream as contact 1 (six reports, nine in all). The probe's touch surface recorded the held contact, at (0.300, 0.300) for 0.80 s, and not the tap |
| The same unfolded (inner display, surface 258; the probe letterboxed) | The same: the held contact for 0.84 s (at 0.095 of the probe's 469-point window, the display's 0.3), and no tap |
| The same shape as one finished `gesture` (contact 1 at (0.7, 0.7) for 0.08 s, then for 0.3 s), unfolded | Contact 0 alone, both times |

None of this is a fault of the Duo or of the hold. (0.7, 0.7) is on the probe's text field, which spans the width at about 0.66 to 0.72 of the height in a 466 × 678 or 469 × 669 portrait layout, and the field takes the touch itself, so the touch surface never counts it. The touch plan keeps its points between y 0.3 and 0.65 for that reason, and the phone's hold run used (0.7, 0.6). The point was chosen without a look at the layout; the human owner's question whether each screen was used properly led to the check. Rerun at once on the touch surface, unfolded: `hold 0.3 0.5`, `tap 0.7 0.5`, `release` gave one gesture of two contacts, the held one 0.99 s at (0.095, 0.500) of the probe's window and the tap 0.08 s at (0.905, 0.500) during it, `maxActive: 2` |

A fold during input, in the probe, the human owner folding by hand about 3 s into a 10-second `long-press 0.3 0.5 10`:

| Step | Observed |
| --- | --- |
| Folded during the press, before a change | The receipt said `dispatched` (surface 258, the inner display's touchscreen) and nothing else, while the probe on the inner display recorded the contact `cancelled` after 1.02 s: iOS ended it at the fold, and the rest of the press went to a display that was off. Changed the same night: touch and gesture receipts read the display once more after the input and say `displayAfter` (`unchanged`, `changed`, `unknown`) |
| A tap, folded, after the change | `displayAfter: unchanged` |
| Unfolded during the press, after the change | `displayAfter: changed` with its note; the probe recorded the contact `cancelled` after 1.51 s. The device was not quarantined: the contact ended by the system's cancel, and the tool's release went to the touchscreen it was sent on |

The remaining commands that stay in the probe, unfolded:

| Step | Observed |
| --- | --- |
| `screen` | `method: accessibility`, the probe's elements |
| `key backspace` after `set-value abc` | The field read `ab` |
| `detect-layout --id probe.text.field` | Spanish – ISO (`com.apple.keylayout.Spanish-ISO`), the field restored by `set-value` |
| The probe with `-ProbeList YES`: `scroll --search 20 --id probe.list.row.55`, then `--search 30 --toward up --id probe.list.row.2` | Row 55 found downward; row 2 found upward in 20 steps, `postcondition-verified`. A search sent right after `launch` found nothing: the list was not yet on screen |
| `open-url manzanero-probe://duo-check` | `probe.url` read `1 manzanero-probe://duo-check`, with no prompt |
| `terminate` the probe by bundle, `launch` | Both succeeded. A relaunch without `-ProbeAllowRotation YES` brings the probe back portrait only, and the inner display turns to portrait for it; with the argument it turned back to landscape a few seconds after the launch |

Not run: `paste` (it replaces the device's clipboard, beyond the probe), `button lock` and `wake` (Claude Code's permission check refused the run), and `apps`, `reports`, `settings` and `last-crash` beyond the listing above (each reads beyond the probe; the permission check refused them too).

## Fold (iPhone Duo)

**2026-11-16**, `manzanero-research-duo-fold` (iPhone Duo, iOS 27.2, 24B91016s), booted headless with `simctl boot`; host macOS 27.2.1 (26B131), Xcode 27.2 (27B52), CoreDevice 651.32. Commands in [other families](../guides/iphone-duo.md#fold-iphone-duo).

| Command | Observed |
| --- | --- |
| `fold` (from 180) | Exit 0 in 4.9 s: `displayObserved: true` after 11 display reads, `activeDisplay` LCD. The first version's 5 s bound was close to that, so it became 10 s / 40 reads |
| `unfold` (from 0) | Exit 0 in 1.7 s: observed after 3 reads, `activeDisplay` LCD-1; `displays` then showed LCD `off`, LCD-1 `activeOn` |
| `hinge 90` (from 180) | Exit 0, `activeDisplay` null right after sending (both or neither awake at that instant); 2 s later LCD-1 still `activeOn`, LCD `off`, as in the research |
| `hinge 110` (from 0) | Exit 0; 3 s later LCD-1 `activeOn`, LCD `off`: one step to 110 unfolds, as in the research |
| `fold`, SIGINT after 1.2 s (in the wait) | Exit 130 with the input-interruption diagnostic; the process was gone at once. The event had been sent: `displays` then showed LCD `activeOn`, LCD-1 `off` |
| `fold`, `hinge 45` on `iPhone 17e` (iOS 27.2) | Exit 1, `unsupported-operation`, `inputSent: none`: "lists 1 integrated display(s) with a framebuffer" |
| `unfold --device` (placeholder identifier) | Refused while parsing, `unsupported-operation`; no device contacted |
| MCP `fold_device unfold`, `set_hinge_angle 90`, `fold_device fold`, sent together in one stdio session without waiting for answers | All `isError: false`, but the simulator ended at 90 degrees: the server ran the calls out of order, and the first version's wait (`Task.sleep`) let another call run during it. The wait now blocks the command service's thread, as timed input does |
| `hinge` (read) folded, unfolded, after `hinge 90`, after `hinge 120` | `angle` 0, 180, 94.62 (`mechanicalAngle` 90), 113.84 (`mechanicalAngle` 120); `isAngleValid` true, `velocity` 0; `activeDisplay` LCD, LCD-1, LCD-1, and null right after sending 120, LCD-1 1 s later. About 0.7 s per read; five reads in a row all answered |
| MCP `fold_device unfold`, `get_hinge_angle`, `set_hinge_angle 90`, `fold_device fold`, `get_hinge_angle`, pipelined in one session (`set_hinge_angle` answered first) | All `isError: false`; answered in the order 90 (displayObserved false), angle 91.54 (still moving), unfold (observed), angle 180, fold (observed): each call ran whole, but pipelined calls still ran in no fixed order. The server now runs a device's mutations in arrival order ([MCP calls sent without waiting](iphone.md#mcp-calls-sent-without-waiting)); repeated on the Duo on 2026-11-17 ([below](#the-duos-inner-display)) |
| `displays` and `hinge` (read) after `unfold`, `hinge 90` (from 180, then from 0), `fold`; `displays` on `iPhone 17e` | `hinge.angle` 180 `flat`; angle 85.38 `partially-open` (approached from 0; from 180 it had read 94.62); 0 `closed`. The 17e listing has no `hinge` key. MCP `list_displays` on the folded Duo: `isError: false`, angle 0, `closed` |

## The Duo's inner display

**2026-11-16**, `manzanero-research-duo-fold` unfolded with `unfold`, same versions as above. Apps: the [probe app](../internals/probe-app.md) (an existing simulator build, installed with `simctl install`, launched with `-ProbeAllowRotation YES`; its view reported 951 × 669) and Settings. Touches were read back from the probe's `probe.touch.*` readouts through `tree`. A scratch copy of the research probe (`tmp/duo-fold-build/`, untracked) sent the raw experiments; everything else ran through `manzanero`.

| Experiment or command | Observed |
| --- | --- |
| Raw Indigo tap on `hid.digitizer` at portrait-native (0.75, 0.75), payload `target` 0, 1, 2, 3, 4, 5 | Probe: `began 0` after each; nothing reached LCD-1 |
| `connectedServices` on `universalhidservice` | Three touchscreens, `CoreDevice touchscreen(<uniqueId>)` of LCD, LCD-1 and Resizable, plus keyboard, buttons, `touchscreenGesture` and `avpCustom` |
| Raw Universal HID tap on LCD-1's touchscreen at (0.75, 0.75); then three contacts | Probe: one contact at (0.250, 0.750), so interface (x, y) = touchscreen (y, 1 − x); then `max 3` |
| `tree` before the change | Worked (frontmost answered: the probe), but with the outer display's 466 × 678 geometry |
| `press --label "Reset probe"` with `displayId` 0, 1, 2 or 3, mapped or unmapped point | Error 8 for all but `displayId` 3 with the point mapped to LCD-1's native portrait points (563, 475.5): `accepted` |
| `displays`, `screenshot`, `screen`, `record 2` (no `--display`) | `interfaceDisplay` 3; a 2853 × 2007 PNG; `screen` by accessibility with display LCD-1; video 2852 × 2006 of LCD-1. `screen tree --display LCD` refused before capture |
| `tree` | `screen`: 669 × 951 native, interface 951 × 669, `rot90`, display LCD-1; frames match the screenshot (Reset at 385.5, 537) |
| `tap 0.25 0.75`, `long-press 0.6 0.4 1.5`, `swipe 0.2 0.5 0.8 0.5 0.4`, `drag 0.3 0.3 0.6 0.6 0.5` | `route: universal-hid`; probe: (0.2499, 0.7499); held 1.502 s at (0.6001, 0.4001); 0.2001 → 0.7999 in 0.401 s; (0.300, 0.300) → (0.600, 0.600) |
| `pinch 0.5 0.5 0.2 0.5 0.5`, `multi-drag 0.5` two paths, `multi-tap` with 3 and 5 points | Two contacts 0.400/0.600 → 0.250/0.750; both paths as sent; `max 3` and `max 5` at the requested points (error under 0.0005) |
| `press --label "Reset probe"`, `wait --id probe.touch.reset --until visible`, `set-value --id probe.text.field "Pliegue ñ"`, `tap` on the field, `type " abc"` | Probe session reset; `condition-met`; `acknowledged`; the text probe read `Pliegue ñ abc` |
| Settings: `tree`, `press --label General`, `press --id com.apple.settings.general`, `scroll --id com.apple.settings.standBy` | Right after `simctl launch`, the frontmost request still named the probe for a few seconds (Settings blank); then the two-column Settings tree. `--label General` refused as ambiguous (several matches); `--id` opened General's detail; scroll `postcondition-verified` |
| `button home`, then `tree` | Failed: no snapshot data at full depth or depth 10, as on the folded Duo |
| Folded again: `displays`, `tap 0.25 0.75`, `multi-tap` 3, `tree`, `press`, `screenshot` | `interfaceDisplay` 1; Indigo route (no `route` key), (0.2504, 0.7503); `max 3`; 466 × 678 `rot0` without a `display` object; `accepted`; 1398 px wide |
| `iPhone 17e` (iOS 27.2, single display): `displays`, `tap`, `multi-tap` 3, `press`, `tree`, `screenshot` | `interfaceDisplay` 1; Indigo route, (0.300, 0.600); `max 3`; `accepted`; 390 × 844; `simctl io … screenshot` without `--display`, as before |
| MCP, one call every 4 s: `list_displays`, `tap`, `get_ui_tree`, `screenshot` (no display) | All `isError: false`; `interfaceDisplay` 3, `route: universal-hid`, the probe recorded (0.3999, 0.5999), a 2853-px PNG |

**2026-11-17**, the same simulator, unfolded, three other simulators booted on the Mac; the probe launched with `-ProbeAllowRotation YES`.

| Experiment or command | Observed |
| --- | --- |
| `mise run test:probe-touch <UUID> --platform simulator --any-orientation`, the built-in plan once | 14 of 14 actions and 29 of 29 contacts `delivered`, all through the recent-gestures readout; start error median 0.0002, max 0.0003; hold error median +1.4 ms, max +3.0 ms; `maxActive` 1, 2, 3, 4 and 5 as scheduled. This includes the two `gesture` sequences and the three-path `multi-drag`, which had not run on `LCD-1`. Identity matched on all 15 readbacks |
| MCP `fold_device fold`, `get_hinge_angle`, `set_hinge_angle 90`, `get_hinge_angle`, `fold_device unfold`, `get_hinge_angle`, written at once in one stdio session, five sessions | Every call `isError: false` and answered in the order sent, in all five. The reads gave 0 (`closed`), 84.69 to 85.38 (`mechanicalAngle` 90, `partially-open`) and 180 (`flat`) each time, so each observation saw the state after the mutation before it. `fold` was observed after 16 to 18 display reads in four sessions; in one it was not observed in 35 reads (10 s) although the angle then read 0. `unfold` was observed after 2 to 7 reads |
| `button home`, then `tree`, with the snapshot retry depth changed to 8, 6, 4 and 2 in a scratch build | No snapshot data each time. The frontmost process is SpringBoard |
| The same with the foreground taken from a hit test at the centre, on the Settings icon and in the dock (client type 0 and 2) | SpringBoard again, no snapshot data. A hit on the Maps widget answered `WidgetRenderer_Default` and its tree (34 labels) |
| Settings in two columns, `press --label General` after the ambiguity message was extended | Refused, `ambiguous-or-missing-target`, `inputSent: none`, listing 5 elements: two hidden title texts at 572,38, the row `identifier 'com.apple.settings.general'` visible at 20,254 280x52, its hidden text, and a visible element without identifier at 360,177 80x26 |

Folding took longer here than the 11 reads recorded above, once longer than the 10 s bound; whether the landscape probe in front or the load on the Mac caused that was not separated.

**2026-11-17, 23:30**, the same simulator with two other simulators booted on the Mac (the owner's, left alone), and the probe launched without `-ProbeAllowRotation`, so it stays in portrait.

| Experiment or command | Observed |
| --- | --- |
| `unfold` then `fold`, five times | All ten reported `displayObserved: true` within the 10 s bound. Not the "nothing else booted" condition, but one simulator fewer than when a fold was missed |
| Unfolded, `screenshot` and `tree` | The portrait probe is letterboxed: a 469 × 669-point window centred on the 951 × 669 inner display, black on both sides. The tree's frames are relative to that window (root 0,0 469 × 669) |
| `press --id probe.touch.reset` there | Refused before anything was sent, at the target hit: "semantic refusal or notification in request response (error 8)". The hit test is asked at window-relative coordinates on the display. Launched with `-ProbeAllowRotation YES` the probe fills the display and the same press was accepted (above) |
| `multi-drag 0.6` with four paths at x 0.2, 0.4, 0.6, 0.8 and five at x 0.15, 0.3, 0.5, 0.7, 0.85 | The probe received only the contacts inside its window (2 of 4, 3 of 5), at window positions that match a linear mapping of the display's x from about 0.253 to 0.747 |
| The same with every path inside the window: four at x 0.32 to 0.68, five at x 0.30 to 0.70 | 4 of 4 and 5 of 5 contacts, `maxActive` 4 and 5, each starting at y 0.29995 and at the expected window x (0.135 to 0.865; 0.095 to 0.905) |

So four- and five-path `multi-drag` reach the inner display. New and open: for an app letterboxed on the inner display, selector actions fail at the hit test and normalized touch coordinates are the display's, not the app window's.

**2026-11-18**, `manzanero-research-duo-fold` just booted, with one other simulator running on the Mac (an iPhone 18 Pro that is not this project's): five rounds of `fold` then `unfold`. The first `fold`, seconds after boot, was not observed (`displayObserved: false` after all 40 reads); the other four were, after 12 to 16 reads, and all five unfolds after 1 to 10 reads.

## The foreground selection on the physical iPhone Duo's inner display, 2026-12-01

The physical iPhone Duo, unfolded by the human owner, on the local network, the tool's own tunnel; Xcode 27.2 (27B52), macOS 27.2.1, manzanero 0.2.0 built from `main` with the one foreground selection for phones and iPads ([guide](../guides/direct-accessibility.md#foreground-selection-on-a-device)); the phone's iOS version was not read on this run. Under the Duo's privacy rule the run kept to the probe, installed by `build-run` and uninstalled at the end; the off-centre case was arranged by the human owner's hand, and of the tree then only the `application` fields and the probe's own root were printed.

| Step | Observed |
| --- | --- |
| `readiness` | Display off, passcode required; the human owner unlocked and unfolded the phone |
| The probe's default screen (it turns with the device), `launch --wait-front`, `tree` | The inner display 951 × 669 (`rot90`, display 2); the probe filling it; `selection: frontmost`, `in-front` |
| `launch --relaunch -- -ProbeAllowRotation NO`, `tree`, `press --id probe.touch.reset` | The inner display turned to portrait (669 × 951, `rot0`) with the probe filling it, as recorded before; `frontmost`; the press `accepted` |
| The phone turned a quarter by the human owner, `tree`, `launch --wait-front` | The probe letterboxed: root 469 × 669 on the 951 × 669 display, at the centre; `frontmost`, `in-front` |
| `press --id probe.touch.reset`, `double-tap --id probe.touch.last-gesture` | `accepted`; `dispatched` with `letterboxOffset` dx 241; the probe read two gestures, the last from (0.4996, 0.3348) of its own view, the element's centre |
| The probe put beside the centre by the human owner, `tree` (the `application` fields only), `launch --wait-front` | `frontmostPid` the probe, `frontmostFillsDisplay: false`, `selection: frontmost`: another process answered the centre and the probe, which did not fill the display, was chosen; `in-front`. `tree --pid` read the probe's root 469 × 669 (reported 669 × 469 at the root) |
| `press --id probe.touch.reset` there | Refused at `stage=target-hit` with the device's error 8, `state=not-sent`: the letterbox offset assumes a probe centred on the display, so the hit test asked about another point. Safe, but the refusal does not say why |

So on the Duo's inner display the selection follows the frontmost probe wherever it is, as it does on the iPad. Acting on an element of an app off the centre is refused at the hit test, as it is in an iPad's window, because the device route does not read where the app is; the refusal there is the bare error 8, where an iPad's window gets a sentence.

## The foreground selection with a frontmost process off the inner display, 2026-12-02

The physical iPhone Duo, unfolded, its interface on the inner display in landscape (951 × 669 points, `rot90`), over the tool's own tunnel on the network; Xcode 27.2 (27B52), macOS 27.2.1. The human owner's word for the run that day, inside the probe, with the other frontmost process's root allowed to be read; nothing it showed is written here. The probe was installed by `build-run`, launched with `-ProbeSwiftUI YES` and uninstalled at the end. The fault was first seen in the [split-keyboard run](iphone.md#the-iphone-duo-a-held-hardware-keyboard-with-the-split-keyboard-2026-12-02) the same day.

**Reproduced.** With the probe full screen (the human owner's look), `launch --relaunch --wait-front` timed out with `observedPid` another process, and `tree` selected it: `selection: frontmost`, `frontmostFillsDisplay: false`. That process was a system process (no app of the human owner's) with a 466 × 678 root, which is not the inner display's size either way round, and its window search reported that no hit test across the screen answered it: the device named frontmost a process that was not on the interface display, and rule 4 of the [foreground selection](../guides/direct-accessibility.md#foreground-selection-on-a-device) chose it over the probe at the centre.

**The change.** Rule 4 now chooses a frontmost application that does not fill the display only when a container hit at one of the window search's grid points answers it (`WindowPlace.reaches`), and the centre process otherwise; the tree reports `frontmostOnDisplay`. A `--pid` refusal for an application whose window was not placed ends with that window's sentence.

| After the change | Observed |
| --- | --- |
| `tree` | `selection: centre-hit-test`, the probe; `frontmostPid` the other process, `frontmostFillsDisplay: false`, `frontmostOnDisplay: false` |
| `launch --wait-front` | `in-front`, `observedPid` the probe |
| `press --id probe.swiftui.field` | `accepted`, `centre-hit-test` |
| `set-value --pid <probe> --id probe.swiftui.field "duo fg"` | `acknowledged`, `explicit-pid+centre-hit-test`; the probe's tree read `Bound: "duo fg"` |

## swipe --from-edge on the iPhone Duo's inner display, 2026-12-07

The iPhone Duo paired with the Mac (`iPhone19,4`), over the local network, unfolded, on the human owner's word ("run on duo"), with manzanero built from `main` with `drag` and `swipe --from-edge` for a device. The probe was installed by `build-run`, launched with `-ProbeSystemEdges YES` and uninstalled afterwards; nothing outside it was read or captured, and what the screen showed after the edge swipe was not reported back.

The interface was on the inner display (display 2), 951 × 669, turned a quarter from the panel, with the probe full screen. A touch there goes to that display's own touchscreen as Universal HID reports, so the edge is carried by contact 0's swipe flags, not by the Indigo event's field.

| Step | Observed |
| --- | --- |
| `readiness`, `tree` after the launch | Display on, `passcodeRequired: false`; the probe in front (`centre-hit-test`), no touch in its readout |
| `swipe 0.5 1 0.5 0.5 0.25` | `route: universal-hid`; reached the probe whole: began 1, moved 13, ended 1, cancelled 0, from (0.4998, 1) to (0.4998, 0.5003) in 0.252 s; the probe stayed in front |
| `swipe 0.5 1 0.5 0.5 0.25 --from-edge bottom` | `dispatched`, `route: universal-hid`, `fromEdge: bottom`, `digitizerEdge: 4` (the interface's bottom is the panel's right edge at this turn), `reportFlagBits: [429, 444]`; `tree --pid <probe>` right after it failed at `stage=snapshot` with no data |
| `launch` without `--relaunch`, then `tree` | The same process and session; the readout still held only the first swipe: no touch of the second reached the probe |

So on the device, as on its simulator, a touch from the interface's bottom edge sent with the swipe flags of the native edge goes to the system and not to the app.

**Not run:** the Duo folded, `drag`, the held `gesture` up and aside for split view, the other edges.

## back full screen, a split view made by the edge gesture, and a pane too slow to work in, 2026-12-07 and 08

The same Duo, unfolded, inner display 951 × 669, over the tool's own tunnel on the network, on the human owner's word ("run all duo tests pending"), inside the probe's back screen (`-ProbeBack`), with the probe uninstalled afterwards and nothing outside it read or captured.

**`back`, full screen.** UIKit and SwiftUI gave the same answers, each step chosen by `centre-hit-test`:

| Case | Observed |
| --- | --- |
| `back` at the root | Failed: "Nothing went back" |
| `press --id probe.back.push`, then `back` | `accepted`; `went-back`, `screenChanged: true`; state `popped` |
| `press --id probe.back.sheet`, then `back` | `accepted`; `went-back`, `screenChanged: true`; state `sheet-dismissed` |
| `press --id probe.back.alert`, then `back` | Refused with "Probe alert", nothing sent; `press --label Cancel --trait button` gave `alert-cancel` |

**Split view from a full-screen app, by the edge gesture.** With the probe launched with `-ProbeSystemEdges YES` too, the held `gesture --from-edge bottom` of the [guide](../guides/iphone-duo.md#split-view-on-the-inner-display), drawn to the right (up to y 0.6 in 1.2 s, held 0.5 s, aside to x 0.92 in 1 s, held 1 s), was `dispatched` with `digitizerEdge: 4`, and `tree --pid <probe>` after it read the probe's root 469 × 669 at (482, 0), `placed: true`: the right pane. Until this run a split view on the device had been started only from the Home Screen. What the left pane showed was not read.

**In that pane the commands were too slow to finish a sequence.** `back --pid <probe>` at the root answered "Nothing went back", correctly, after 86 s. Three times the phone's display went off and the phone locked while a step was under way, by its own timer: the tool's reads are not activity to the phone, and nothing shows on the screen during them. A `batch` of `press --id probe.back.push --pid`, `back`, the sheet and `back` failed at its first step after 62 s with the device's error 8 at `stage=target-hit`, nothing sent. laia-LLM first took the dark display for an effect of `back`; the human owner said the tool was too slow, and the 86 s measured afterwards agreed.

**Not run:** `back` on a pushed screen and a sheet in a pane, a letterbox, the Duo folded, `drag --from-edge` and the other edges, and the read of an Apple app's root in a pane. They wait for the pane's commands to be made faster.

## Where a pane command's time went, and three cuts, 2026-12-08

The same Duo, unfolded, over Apple's tunnel on Wi‑Fi (`transport: apple-network-rsd`; every result said the tool's own tunnel was not used because Apple's MobileDevice framework did not list the device), inside the probe's back screen in the right split view pane, made each time by the held `gesture --from-edge bottom`. Times are from a build that printed each request's duration and was not kept.

**The remembered place.** The first `tree --pid` measured the pane (469 × 669 at (482, 0)) in 7 s; the second said `confirmed: true` in 3 s. A hit test cost about 65 ms here.

**`back` in the right pane, complete.** Pushed screen and sheet: `press --id … --pid` then `back --pid` gave `went-back`, `screenChanged: true`, each. Alert: `back --pid` was refused with "Probe alert" and nothing sent; `press --label Cancel --trait button --pid` then gave `alert-cancel`.

**One `press --pid`, 10.1 s, before the cuts:**

| Part | Time | Count |
| --- | --- | --- |
| `devicectl device info` (details twice, displays twice, lock state once) | 5.1 s | 5 |
| Snapshots, one of them the neighbour's tree, 2.0 s (the process at the display's centre, between the panes) | 2.6 s | 7 |
| Hit tests (17 of them measuring that neighbour as if it were a window, 9 confirming the pane) | 1.9 s | 29 |

After a relaunch the device named another application frontmost, one no hit on the inner display reached: the grid's 48 hits then ran before and after the action, and a press took 10.5 s with 108 hits. Earlier the same evening four batch steps had taken 83 s; that run was not timed by request and is not explained.

**After the cuts** (one details read per command; the placed window taken before the neighbour's tree is read; the frontmost check once per command and per batch; in a batch, details and displays once and the lock state at the end):

| Run | Time | `devicectl` calls | Hits |
| --- | --- | --- | --- |
| One `press --pid` | 9 s | 4 | 60 (48 of them the frontmost check, once) |
| A batch of seven steps (`back`, sheet, `back`, push, `back`, alert, Cancel), all completed | 28 s, 4 s a step | 5 for the batch | 132 |

The batch's result said `displayChanged: false` and `passcodeRequired: false`.

**Two faults met on the way.** With the first step's details kept for the batch, a third step was refused, nothing sent, with "Apple assertion address differs from fresh selected-device details": the tunnel had been replaced during the batch, and its address is in the details. Such a step now runs once more with details read then; in the seven-step batch that happened once (two details reads) and every step completed. And the probe was found dead twice after the phone had locked ("request returned no data", "Accessibility socket deadline exceeded" from `tree --pid`); a `launch --relaunch` and the gesture brought it back each time.

**`drag --from-edge bottom` under the pane.** `drag 0.75 1 0.75 0.45 0.3 --from-edge bottom` was `dispatched` with `digitizerEdge: 4`; the screen was not read afterwards, by this device's rule.

**Not run:** a letterbox, the other edges, the folded display, and the read of an Apple app's root in a pane.

## back and an edge swipe on the folded display, 2026-12-08

The same Duo, folded by the human owner, the probe's back screen (`-ProbeBack uikit -ProbeSystemEdges YES`) full screen on the outer display (466 × 678), chosen by `centre-hit-test`, over Apple's tunnel on Wi‑Fi. A step took about 2 s here (nine steps in 19 s).

| Case | Observed |
| --- | --- |
| `back` at the root | Failed: "Nothing went back" |
| `press --id probe.back.push`, a `tree`, then `back` | `went-back`, `screenChanged: true`; state `popped` |
| `press --id probe.back.sheet`, a `tree` (state `sheet`), then `back` | `went-back`, `screenChanged: true`; state `sheet-dismissed` |
| `press --id probe.back.alert`, a `tree` (state `alert`), then `back` | Refused with "Probe alert", nothing sent; `press --label Cancel --trait button` gave `alert-cancel` |

**A `back` sent right after the press that pushes a screen answered "Nothing went back".** In a batch of `press --id probe.back.push` and `back` with nothing between, about a second apart, the escape answered false; a `tree` and a `back` a few seconds later went back from the same pushed screen. The escape is not taken while the push is still animating. In the pane, where each step took 4 s or more, this did not show. A `wait --label Detail --timeout 3` put between them timed out (two elements carry that label on the pushed screen), so the runs above used a `tree` as the pause.

**`swipe 0.5 1 0.5 0.45 0.3 --from-edge bottom`** was `dispatched` with `digitizerEdge: 3`, the outer display's own bottom edge. The screen was not read afterwards, by this device's rule.


## back in a letterbox on the simulator, 2026-12-09

`manzanero-research-duo` (iPhone Duo simulator, iOS 27.3, 24C64), Xcode 27.3 (27C47), manzanero built from `main`; booted for this run and shut down after it. The probe installed by `build-run`, the simulator unfolded with `hinge 180`, the inner display 951 x 669 points.

The probe's back screens ignored `-ProbeAllowRotation NO` until this run, so the back probe filled the inner display where the touch surface was letterboxed; their two root controllers now keep the probe's rule for turning. Launched with `-ProbeAllowRotation NO -ProbeBack uikit` and then `swiftui`, the probe was a 469 x 669 window at (241, 0), placed.

| Step, in UIKit and in SwiftUI alike | Observed |
| --- | --- |
| `press --id probe.back.push`, then `back` two seconds later | `accepted`; `went-back`, `screenChanged` true; the readout `State: popped` |
| `press --id probe.back.sheet`, then `back` | `State: sheet`; `went-back`; `State: sheet-dismissed` |
| `press --id probe.back.alert`, then `back` | `State: alert`; refused, "An alert is in front", nothing sent; still `State: alert`; `press --label Cancel` accepted |

**Not run:** the device in a letterbox, which needs it turned by hand.

## The off-display grid skipped beside a placed window, timed and counted, 2026-12-14

The physical iPhone Duo, unfolded by the human owner, over Apple's tunnel on Wi‑Fi (`transport: apple-network-rsd`; the tool's own tunnel not used, Apple's MobileDevice framework not listing the device); Xcode 27.3 (27C47), macOS 27.2.1, manzanero built from `main` at the cut of the same day. The device's iOS version was not read in this run. Inside the probe only: installed by `build-run`, launched with `--wait-front` (`in-front`), put into the right split view pane by the held `gesture --from-edge bottom` drawn to x 0.92, read only by `--pid` trees (no screenshot: the left pane showed the Home Screen), and uninstalled after. The pane was placed by hit tests at (482, 0), 469 × 669, and confirmed by each later command. Full screen before the gesture, the tree named a frontmost application other than the probe, not on the display (`frontmostOnDisplay: false`), so the grid applied.

Each row is one `press --id probe.touch.reset --pid <probe>` in the pane, the place already remembered, timed by `/usr/bin/time`. Hit tests were counted by a counter printed on stderr from a build used for this run only and not kept; "without the cut" is the same build with the cut switched off, not an older commit. Every press was `accepted` with `selection: explicit-pid-placed-window` and `foregroundPid` the centre process, and the probe's reset value changed after each, read by a `--pid` tree.

| Build | Hit tests (plain + container) | Time |
| --- | --- | --- |
| With the cut | 1 + 11 = 12 | 6.5 s |
| With the cut | 1 + 11 = 12 | 5.5 s |
| Without the cut | 1 + 59 = 60 | 8.0 s |
| Without the cut | 1 + 59 = 60 | 7.9 s |

So the cut takes the 48 hits of the off-display grid out of a `press --pid` beside a placed window, about 2 s on Wi‑Fi here; without it the count is the 60 of 2026-12-08 ([record](#where-a-pane-commands-time-went-and-three-cuts-2026-12-08)). The rest of the time is mostly the `devicectl` calls, not timed by request in this run.

Between the runs the display went off by itself (Auto-Lock): the next press was refused at `stage=display` with nothing sent, and went through after the human owner unlocked the device.
