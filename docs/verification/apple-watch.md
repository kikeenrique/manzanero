# Verification: Apple Watch

What was observed on one physical Apple Watch, inside the watchOS probe, and on watchOS simulators. Part of the [verification record](readme.md).

## First run on a physical Apple Watch

**2026-11-24, night**, an Apple Watch (`Watch8,1`, watchOS 27.2.1), developer mode on, reached over the local network; on the human owner's word, everything inside the new [watchOS probe](../internals/probe-app.md#watchos-probe).

| Step | Observed |
| --- | --- |
| `details`, `readiness` | Paired, connected over `localNetwork`, developer mode on, display state `unknown` |
| `build-run … ProbeWatch` | Built, installed and launched with what the Mac already had for signing; no provisioning change was needed |
| `tree` | The probe's readouts and controls; the tool's own tunnel is not available for a watch ("Apple's MobileDevice framework does not list the device"), so it went over Apple's tunnel (`serviceDirectory: opened`); display 211 × 257 points |
| `press --id probe.watch.button.a` | Refused before sending at the hit test (error 8); the button was drawn small at the bottom edge by the watch's list |
| Then | The watch dropped from `remoted`'s list and showed `connecting`; later `available`, and after a reconnection the tree was refused for want of developer image services, then a scroll for want of an established `remoted` port for the watch's tunnel. Sending stopped there |
| `crown 200 --device` | Refused before contacting anything: `crown` is built for watch simulators only |

So the probe installs and its tree reads on a real watch, but the watch's network link does not stay up between commands, presumably while its screen sleeps or it is off its charger, and nothing that acts was completed. Next time: the watch on its charger with its screen on, and the steps close together. A physical watch's crown is not built.

Later the same night, on the human owner's "try again", with the watch reachable:

| Step | Observed |
| --- | --- |
| `readiness`, `launch --relaunch` of the probe | Connected, developer image services available |
| `scroll --id probe.watch.pad --search 4`, `press --id probe.watch.button.a` | `postcondition-verified`, `accepted` |
| `tap` on the pad | Refused before sending: "Device and display orientation disagree". The watch's panel is mounted sideways (`nativeOrientation: rot90`, `currentOrientation: rot270`, 514 × 422 pixels) and the result has no orientation sensor, which touch required for such a panel. Fixed the same night: with no sensor, an upright interface (the two turns adding to 0) is taken |
| `tap` aimed at (0.25, 0.3) of the pad, after the fix | The probe read `0.249,0.300` |
| `scroll --search` to row 25, `press`, `scroll --toward up` | Both scrolls `postcondition-verified`, the press `accepted`; the probe read `last: row:25`, `count: 3` (button A, the pad, row 25) |
| `press --id probe.watch.text.field`, `type 'Hi 42'` | The system keyboard (`QuickboardViewService`) opened; `type` was dispatched as keyboard events, which watchOS ignores, and nothing was typed. On a physical watch `type` does not yet tap the on-screen keys as it does on a simulator. The sheet was closed with `press --label Cancelar` (the watch is in Spanish) |

So on a real watch the tree, `press`, `tap` and `scroll --search` work inside the probe; `type` and `crown` are built for simulators only.

`type` and `crown` were then built for a physical watch the same night and run inside the probe:

| Step | Observed |
| --- | --- |
| `crown 200` with the probe in front | `probe.watch.crown` 0.000 → 1.000, as on a simulator: the same `IndigoScrollEvent` steps on the watch's own `hid.scroll` service, which its capability list names (`ADCRotateCrown`, `DirectPhysicalCrown`) |
| `crown 300 --events 3` | 1.000 → 2.500 |
| An earlier `crown 200` sent while the probe was not in front (the relaunch had not taken) | Went to whatever was in front; that screen was not read, to keep the watch face private. Check the app is in front before input |
| `press` the field, `type 'Hi 42'` | 7 key taps and Done in 41 s (`route: watch-on-screen-keyboard`); the field read `Yo 42` |
| The keyboard's tree against one screenshot (deleted) | Every key's frame matched where it was drawn; the keyboard is Spanish (Ñ, `ESPACIO`, suggestions `El` and `La`) and labels its letter keys in capitals. So the taps were right and the keyboard's autocorrection turned "Hi", not a Spanish word, into the nearest one, "Yo", at the space |
| The probe relaunched, `type 'Hola 42'` | 9 key taps and Done; the field read `Hola 42` |

So on a physical watch `type` taps the on-screen keys, read from a tree before each key, as on a simulator; the keyboard's autocorrection applies to what it is given, as it would to a person's taps.

The watchOS probe was uninstalled from the watch afterwards at the human owner's request; the app list no longer has it.

## The physical Apple Watch's remaining commands

**2026-11-25, just after midnight**, the same Apple Watch (`Watch8,1`, an Ultra, watchOS 27.2.1) over the local network, on the human owner's word, the watchOS probe installed by `build-run` for the run and uninstalled after it. The human owner allowed `button side`, `button action`, `reports`, `last-crash` and a read of `settings`; everything else ran inside the probe, and nothing of the watch face was read.

| Step | Observed |
| --- | --- |
| `crown` against the probe's `-ProbeCrownList YES` list | One row per event, as on a simulator: one 100-unit event moved the list 70.5 points (the title collapsing and one row), `crown 300 --events 3` exactly three rows of 59.5 points, one `crown -400` one row back |
| `screenshot` | 422 × 514 pixels, upright, the probe whole although the panel is mounted sideways |
| `frames --count 1`, `record … 5 --backend coredevice`, before a fix | Failed at the 12-second first-frame budget with hundreds of packets and no picture. The kept packets (`MANZANERO_KEEP_STREAM=1`) were H.264, not HEVC: payload type 123, FU-A fragments of an IDR slice and single slices, and a first packet of 138 bytes holding four bytes and then a QuickTime `avc1` sample description, whose `avcC` carries the SPS and PPS. The phone and the Apple TV send HEVC with its parameter sets in band |
| The same after the fix (`MediaH264Assembler`, H.264 in the decoder) | `frames`: one clean picture of the probe, 514 × 422, sideways as the panel is mounted (deleted after reading). `record`: `status: recorded`, 72 source pictures in 5 s, no restart |
| `button side` (new for a physical watch), twice | Control Centre came up over the probe (the system's `Carousel` process in front, its scroll view in the tree), and the second press closed it with the probe back in front |
| `button action` (new for a physical watch), twice | The Action button is set to the flashlight: the first press lit it (a full-screen `flashlight-white` element in the tree), the second put it out and the probe was back in front |
| `press` button A | Refused at the hit test before sending (error 8): the button sits at the display's bottom edge, its frame running past it. Button B beside it was pressed |
| `logs --bundle` the probe, at `default`, `info` and `debug`, while buttons were pressed | Ended at its duration with nothing received: `receivedRecords: 0`, `receivedBytes: 0`, over Apple's tunnel (the tool's own is not available for a watch). The probe logs each press at `info`. Why the watch's relay sends nothing was open that night; see [the next section](#an-apple-watchs-log-relay-sends-nothing-and-why) |
| `console` the probe, 5 s | The probe's own stderr line arrived; the launch ended at its bound (signal 2) |
| `last-crash --process ProbeWatch`, `reports list` | No probe report; the list read (three entries, none the probe's) |
| `settings` (read) | Refused by the device: it lacks CoreDevice's "Customize User Interface Style" capability (`com.apple.coredevice.feature.customizeuistyle`) |
| `files list` of the probe's container | Its directories read |
| `batch`: press B, `crown 200`, `scroll --search` to the pad, `tap 0.5 0.5`, a `wait` | The four actions took effect (count 2, crown 1.000, the tap at `0.500,0.400` of the pad); the `wait` timed out because it named a readout the scroll had moved off screen, a mistake in the step, and the batch stopped there as designed |
| `handoff --until value --id probe.watch.count --value 3`, with a press of B from another process playing the person | Ended by itself after 13 s, `status: observed` |
| MCP (the server of the current build over stdio): `press_element`, `rotate_crown` and `press_button side` with `platform: physical` | The press counted and the crown read 1.000 in the probe. An earlier session's crown and side presses were sent while the watch had locked and its display slept (`passcodeRequired: true` in their receipts); their effect is unknown. The MCP host's own server, started before the day's rebuild, refused the watch's display geometry, as the build before the fix for sideways panels did |

So on a physical watch every command family has now run inside the probe, except `logs`, which receives nothing, and `settings`, which the watch refuses. The watch's display sleeps and it locks once off the wrist: an input then goes to whatever is in front, so keep the steps close together and relaunch the probe before each group.

## An Apple Watch's log relay sends nothing, and why

**2026-11-25, midday**, the same Apple Watch (an Ultra, watchOS 27.2.1) on the human owner's wrist, over the local network and Apple's tunnel (the tool's own is not available for a watch), the watchOS probe installed by `build-run`. Each capture at `debug`, with presses of `probe.watch.button.b` from a second process meanwhile, the probe seen in front in a tree first.

| Step | Observed |
| --- | --- |
| `logs --seconds 20 --bundle` the probe (the watch is asked for one PID), two presses, both `postcondition-verified` | `deviceStream: pid <n>`, `receivedBytes: 0`, `receivedRecords: 0`, `stopReason: duration`, `processWatch: devicectl`, `serviceDirectory: opened` |
| `logs --seconds 20 --bundle` the probe `--process ProbeWatch` (a group: the watch is asked for every process and the Mac keeps the probe's), two presses | `deviceStream: every process`, `receivedBytes: 0`, `receivedRecords: 0` |
| The same group for 60 seconds, five presses, all five taking effect | `receivedBytes: 0`, `receivedRecords: 0`, `stopReason: duration` |
| Apple's Console on the Mac, the watch selected and streaming started by the human owner | Nothing shown. Meanwhile the Mac's `remoted` logged one request from Apple's MobileDevice helper (`MDRemoteServiceSupport`) for `com.apple.os_trace_relay.shim.remote`, the service `logs` opens, and no request from it for another log service; the line does not name the device |
| Console again, with the watch's iPhone on a cable to the Mac and the watch on its charger (the human owner, the same afternoon) | Still nothing shown |

So the relay accepts the check-in and the stream request (the tool reads nothing before `RequestSuccessful`) and then sends no byte, whichever processes are asked for and for a minute; neither the PID in the request nor a short window is the cause, and Apple's own client gets no more. Apple's sources give the reason, logging being off on watchOS without Apple's logging profile; they are quoted with their links in [app logs](../guides/app-logs.md#an-apple-watch). The cable and the charger that Apple's pages also name were not enough without it. With the profile installed nothing has been run. Since that day a watch's empty result says so (`streamNote`).

**Later that afternoon, with the profile.** The human owner installed Apple's watchOS logging profile through the iPhone, as Apple's instructions say, and restarted the watch. Console on the Mac still showed nothing. `logs` did not:

| Step | Observed |
| --- | --- |
| `logs --seconds 60 --bundle` the probe `--process ProbeWatch` (every process asked for, the probe's kept), the probe seen in front first, five presses of which three took effect (the display went off before the fourth) | `receivedBytes: 107079791`, `receivedRecords: 252330`, `parseFailures: 0`, `stopReason: duration`; 850 entries kept, all the probe's, the three presses among them (`watch 1 button:b` to `watch 3 button:b`, level `info`, category `watch`) |
| `logs --seconds 20 --bundle` the probe (one PID asked for), twice | `receivedBytes: 0` both times, but neither counts: the display was off, both presses beside each were refused, and the second time the probe was not seen in front. Whether a watch honours a one-PID request was left open |
| The one-PID capture again, 20 s, the probe seen in front and all three presses taking effect | `deviceStream: pid <n>`, `receivedBytes: 330271`, `receivedRecords: 735`, every one the probe's, the three presses among them (`watch 4 button:b` to `watch 6 button:b`), `filteredOut: 0` |

So the profile switches the relay's stream on, for one process and for every process, while Apple's Console on the same Mac stayed empty. A watch with the profile sends about 107 MB a minute for every process at debug, so the 256 MiB received bound ends such a capture after about two and a half minutes.

What the run met on the way, for the next one on a watch:

- The watch's link drops and its display sleeps between commands; a command then fails with CoreDevice error 4000, with "Primary display is off", or reports the probe as not installed although it is. Launching an app brings both back (the human owner's finding with Apple's Home app; the probe's `launch` does the same), so launch the probe and send the steps that follow in one `batch`.
- The watch returns to the clock two minutes after an app was launched (Settings › General › Return to Clock, read there in Settings by the human owner's word and left as it was), so a tree taken later than that shows another screen and a press finds nothing.
- Three longer captures failed that way before the 60-second one ran; an empty result on a watch is only a fact when the presses beside it took effect.

## Battery, storage and the keyboard the watch offers (2026-11-30)

**2026-11-30, evening**, the same Apple Watch (`Watch8,1`, watchOS 27.2.1, build 24S132) over the local network, on the human owner's word, inside the watchOS probe only; host macOS 27.2.1, Xcode 27.2 (27B52), manzanero 0.2.0 built from `main`. Every step ran in a `batch` that launched the probe first (`launch --wait-front`, `inFront: true` each time), as the watch's sleeping link needs.

| Step | Observed |
| --- | --- |
| `launch` of the probe, then `readiness` | The launch was refused as `not installed` while `readiness` read `connection: disconnected` and developer image services unavailable; whether the probe was still on the watch from an earlier run is not known |
| `build-run … ProbeWatch`, first try | `xcodebuild` timed out waiting for the destination: Xcode showed the watch as "Preparing", and nothing was installed |
| `readiness` polled every 30 s | `connected` with developer image services `available` about a minute later; a launch sent right after was refused because the Mac could not connect ("launching an app brings the link back"), so the link dropped again within seconds |
| `build-run … ProbeWatch`, second try | Built, installed and launched (`status: launched`) with what the Mac already had for signing |
| `battery` | `status: read`, `route: mobiledevice-lockdown`: `present: true` (`HasBattery`), `level: 63`, `charging: false`, `externalPower: false`, `fullyCharged: false`, `externalChargeCapable: true`, `gasGauge: true`, nothing in `notReturned`. The watch answered the domain; no refusal |
| `storage` | `status: read`, same route: `totalBytes` 64,000,000,000, `dataCapacityBytes` 54,880,002,048, `availableBytes` (`TotalDataAvailable`) 50,119,036,928, `amountDataAvailableBytes` 40,653,668,352, `reservedBytes` 209,715,200, `restoreAvailableBytes` 49,502,040,064, `systemCapacityBytes` 8,638,656,512, `systemAvailableBytes` 0; nothing in `notReturned` |
| `diagnostics battery` | `status: read`, `route: mobiledevice-diagnostics-relay`: `present: true` (`BatteryInstalled`), `cycleCount` 26, `designCapacityMAh` 631, `fullChargeCapacityMAh` 645 (`fullChargeOfDesignPercent` 102.2), `currentCapacityMAh` 389, `voltageMV` 3992, `currentMA` −72 (discharging, off its charger), `charging: false`, `externalPower: false`; the temperature not returned (`notReturned`: `temperatureRaw`, `temperatureCelsius`), as on the phone |
| `scroll --id probe.watch.text.field --search 6`, then a tree | `postcondition-verified`; the field visible at (2, 109), 207 × 55.5 points |
| `press --id probe.watch.text.field`, then a tree and a screenshot (deleted after reading) | `accepted`; the frontmost process became `QuickboardViewService` with a full QWERTY keyboard: 30 keys of class `UIAccessibilityElementKBKey` (A to Z in capitals, `shift`, `delete`, `numbers` with identifier `more`, `space`), Cancel and Done, Emoji Picker, a typing predictions bar and a "Change input method" button. The keyboard is English now (`SPACE`, Cancel, Done), where it was Spanish on 2026-11-24. No handwriting area was shown; the other input methods behind "Change input method" were not opened |
| `wait --label Cancel`, `press --label Cancel`, a tree | `condition-met`, `accepted`; the probe was back in front |

So `battery`, `storage` and `diagnostics battery` answer on a watch over the network, read in a batch right after a launch; no read was refused and none failed for a dropped link once the probe was in front. The watch's own figures: a 631 mAh design capacity, 26 cycles. This watch offers keys when a field is pressed, which `type` already taps ([above](#first-run-on-a-physical-apple-watch)); `type` on a watch that offers handwriting instead was not run, because this one does not. The probe stays installed; the watch returns to the clock by itself.

## Digital Crown and side button

**2026-11-16**, `manzanero-research-watch`. Apps: Watch Settings and a throwaway SwiftUI probe (built for the watchOS 27.2 simulator SDK with `swiftc`, installed with `simctl install`; a `digitalCrownRotation` binding at low sensitivity and a change counter, read through the tree). Raw events were first sent with a copy of the research probe, then through `crown`.

| Experiment | Observed |
| --- | --- |
| Single raw events `y` 10, 100, −100 ×2, 1000, 1, 3, 1.5, 0.5 | Value +0.05, +0.5, −1.0, +5.0, +0.005, +0.015, +0.005, 0: 0.005 per integer unit, fractions dropped |
| Five 20-unit events 16 / 100 / 300 ms apart | +4.835 / +2.636 / +0.500: fast events are accelerated |
| Two 100-unit events 200 and 300 ms apart | +1.0 each time |
| Phase 1, 2, 4 alone (10 units) | +0.05 each; began–changed–changed–ended (30 units) +0.20, twice |
| Momentum 1, 2 (10 units) | +0.05 each |
| Settings list, single events of 100 / 300 / 1000 (after 1.5 s pauses) | One row each (General y 242 → 218 → 158 → 98), back the same way with negative units; 20 and 50 units: nothing |
| Settings, two 100-unit events 250 / 500 / 800 / 1200 ms apart | General y 242 → −22, −22, 158, 158 |
| `crown 200`, `crown 1000 --events 5`, `crown -- -2400` on the probe | +1.000, +5.000, −12.000 |
| `crown 300 --events 3`, `crown 200 --events 2` on Settings (from the top) | General y 242 → 98 (three rows), 242 → 158 (two rows) |
| `button side` on the watch face, twice | Control Center opened (screenshot and tree), then closed |
| `crown 100` on the Apple TV, `button side` on the Duo | Refused before input, `unsupported-operation` |

## Action button and keyboard input on the watch

**2026-11-17**, `manzanero-research-watch` (Series 12, 46mm) and a new `manzanero-research-watch-ultra` (Apple Watch Ultra 4, 49mm), both watchOS 27.2 (24S118), headless; host macOS 27.2.1, Xcode 27.2. Raw events were sent with the research probe first, then through `manzanero`. The text probe was a throwaway SwiftUI app (a `TextField` and a readout of its bound string, built with `swiftc`).

| Experiment or command | Observed |
| --- | --- |
| Raw `IndigoButtonEvent` page 0xFF01, usage 512, down and up, on the Ultra's watch face | The Action button's setup appeared: `Choose Action`, `Choose what you'd like the Action button to do.`, `Cancel` (tree) |
| The same event on the Series 12 | Watch face unchanged (tree) |
| `button action` on the Ultra, from the watch face | `dispatched`, `usagePage` 65281, `usage` 512; the Action button's sheet appeared again (tree: `carousel.actionButtonMiniBuddy.button.cancel`) |
| `button action` on the Duo | Refused before input, `unsupported-operation` |
| Before the refusal: `type ab` with no field open; `press --id probe.text.field` (the text entry sheet opened, screenshot); `type 'Hola 12'`, `key backspace`, `key return` | Each `dispatched`; the sheet's field stayed empty and the sheet stayed open (screenshots) |
| `set-value --id probe.text.field 'Hola ñ'` with the sheet closed | `acknowledged`; the field showed and reported `Hola ñ`, the readout of the bound string stayed `value:` (tree and screenshot) |
| After the change: `key return`, `type ab` on the Series 12 | Refused, `unsupported-operation`, `inputSent: none` |

Not checked: a physical watch, what the Action button does once an action is chosen, and `set-value` in a UIKit or WatchKit field.

## `type` with the handwriting sheet open, 2026-11-30 (evening)

The Apple Watch (Watch8,1, watchOS 27.2.1) on the local network, run by laia-LLM from the main session with the human owner at the watch (who opened Apple's Home app twice to bring the watch's link back, as before); the probe installed. Xcode 27.2's `devicectl` 651.32.

| Step | Observed |
| --- | --- |
| `readiness` | `connected`, developer-image services available, `displayPower: unknown` |
| `batch` of `launch --wait-front` and `tree` | the probe was launched; `front-unknown`: the tree was refused at `stage=display` ("Primary display is off or its awake state is unknown") while the human owner saw the screen on |
| `tree --pid <probe>` (the PID parsed from `processes`) | the first read answered no snapshot (the watch had gone to another app); after a `launch`, the probe's tree (`probe.watch.button.a`, `…b`, `…count`, `…crown`, `…last`) |
| `scroll --id probe.watch.text.field --search 8 --pid <probe>`, then `press --id probe.watch.text.field --pid <probe>` | `postcondition-verified`, then `accepted` |
| `tree --pid <the AXRemoteElement's process>` | the text-input sheet, root labelled `QuickboardViewService`, with handwriting chosen: `Scribble view`, Delete (the only `keyboardKey`), SPACE, Cancel, Done, Emoji Picker, `Change input method` (its image `hand.draw.badge.ellipsis.fill`) and `Keyboard Language`; no keys of the keyboard's class. The watch offered handwriting without any change of input method |
| `type hi` (three tries) | not run through: a `devicectl` query timed out at `stage=display-recheck`; then `precondition-changed` (the device's address had changed, `inputSent: none`); then `device-not-ready` (link down); in a `batch` after a launch and a press, `transport-failed` at `stage=select-process` (device error 17); later `display-off` at `stage=display`. Every failure said `inputSent: none` |

**Change made from it.** With that sheet in front, `type` would have read it, found no keys and refused with "No watch keyboard is open: press the text field first", which names the wrong cause. It now refuses with its own reason when the sheet (`QuickboardViewService`) is open without keys: another input method such as handwriting is chosen, and its input-method button chooses the keyboard (`WatchKeyboard.showsInputSheetWithoutKeys`, unit test `aSheetShowingHandwritingIsRefusedWithItsOwnReason` with this sheet's shape). That refusal has not yet been seen on the watch, since every `type` failed earlier on the link or the display read.

**Limit seen.** On this watch the display's state read `unknown` throughout, even with the screen on, so every command that reads the foreground without `--pid` (`tree`, `launch --wait-front`, and `type`, which has no `--pid`) was refused at `stage=display`; commands given the probe's PID ran. The sheet was left open on the watch.

## `type --pid` on the Apple Watch, handwriting and then the keyboard, 2026-11-30 (late evening)

The same watch and session, after `type --pid` was built that evening: the human owner set the watch's Wake Duration to 70 seconds (Settings › Display & Brightness), because the display dimmed, and read `unknown`, within seconds of each wake, which refused every step that reads the display. Each run below was one `batch` sent right after the human owner woke the watch with an app open.

| Batch | Observed |
| --- | --- |
| `launch` the probe, `press --id probe.watch.text.field --pid <probe>`, `type hi --pid <probe>` | launch and press `accepted`; `type` read the probe by PID, found the text-input sheet its remote element names, and refused before any tap: "The watch's text-input sheet is open but shows no keys: another input method, such as handwriting, is chosen in it…", `inputSent: none` |
| (a run before the Wake Duration change) the same plus `press --label "Change input method" --pid <sheet>` | refused at the press of the field: `display-off`, the display already dimmed |
| `launch`, the field's press, `press --label "Change input method" --pid <sheet>`, `tree --compact --pid <sheet>` | all `accepted`; the sheet's tree offered `Keyboard` and `Scribble`, with Cancel and Done |
| `press --label Keyboard --pid <sheet>`, `type hi --pid <probe>`, `tree --compact --pid <probe>` | `accepted`; `type` `dispatched`, `route: watch-on-screen-keyboard`, `keyTaps: 4`, `doneTapped: true`, `pid` the probe's; the probe's field then read `hi` and its readout "Text: hi" |

The watch's text input was left on the keyboard. The Wake Duration setting stays as the human owner set it.
