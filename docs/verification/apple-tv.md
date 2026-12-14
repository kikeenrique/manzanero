# Verification: Apple TV

What was observed on the Apple TV 4K and on tvOS simulators. Its tunnel and pairing are under [transport](transport.md), its video and sound under [media](media.md). Part of the [verification record](readme.md).

## First look at a physical Apple TV

On 2026-11-18, one Apple TV 4K (3rd generation, `AppleTV14,1`), paired over the network and asleep at the start, with the build from `main`, macOS 27.2.1, Xcode 27.2 (27B52), `devicectl` 651.32. The tvOS version was not recorded. Only commands meant to observe were run; no input was sent.
**The session switched the Apple TV on, and the television connected to it.** The owner saw both come on. Which command did it is not known: `readiness`, `apps` and `media-status` ran first, then `screenshot`, which returned a black image, then a refused `tree`, then `screen ocr`, whose capture seconds later showed the Home Screen. So on an Apple TV these commands are not free of effect, and a television may follow the Apple TV over HDMI.

| Command | Result |
| --- | --- |
| `readiness` | Paired, developer mode enabled, services available. `displayPower: off`, before the Home Screen was captured and again after it |
| `apps`, `reports list`, `media-status` | Answered (`media-status`: not running, no session) |
| `screenshot` | 3840 × 2160. The first image was black; the receipt's note that the display was off was right for it |
| `screen ocr` | Captured the Home Screen and read the app names on it |
| `tree` | Refused twice as display off, the second time with the Home Screen showing; no point query sent |
| `remote`, `displays` | Refused before any contact: simulators only |
| `wake`, `button home`, `key up`, `tap` with `--dry-run` | Each printed a plan for a physical device; none was sent |

Found: the display state the tool reads says `off` on this Apple TV while it is drawing its Home Screen, so `tree` is refused, the screenshot note would be wrong for a second capture, and touch, which is gated on the same reading, is expected to be refused too. `wake`'s plan presses the side button, which an Apple TV does not have; it was not run.

Later the same day, with the owner's word and the Apple TV still on, showing a screen saver:

| Command | Result, each read from a screenshot afterwards |
| --- | --- |
| `key right` over the screen saver | `dispatched`; the screen saver stayed. Whether the key arrived is not known |
| `button home` | `dispatched`; the screen saver gave way to the Home Screen |
| `key right` | Focus moved one app to the right |
| `key left` | Focus moved back to the app it started on |
| `tree` | Still refused as display off |

Keys and buttons are not gated on the display reading, so they were sent while `readiness` still said `displayPower: off`. The receipts say `verified: false`; the effects above are from the screenshots.

Then the cause was read and changed: the Apple TV's one display is `type: external` (`TVOut`, 3840 × 2160, point scale 1) and reports `backlightState: off` while it draws. With the display check changed to accept an external display, and `remote` opened to a physical Apple TV ([guide](../guides/apple-tv.md#a-physical-apple-tv)), on the same device:

| Command | Result |
| --- | --- |
| `readiness`, `screenshot` | `displayPower: external`, status `observed`, no note about a black image |
| `tree` with the centre hit test | Refused by the device (error 8) |
| `tree` asking for the frontmost application | The screen saver's process (`PineBoard`), then the Home Screen (`HeadBoard`, 233 nodes) with frames in 1920 × 1080 points and the focused app marked |
| `screen` | Method `accessibility` |
| `remote right`, `remote left`, each followed by `wait --until focused` | Focus on the next app and back; both waits met |
| `press --label Settings` | Settings opened; its tree marked the focused row |
| `remote menu` as consumer usage 0x46, and `remote play-pause` as 0xCD | The transport failed after the press was attempted, each time; the device was quarantined, inspected by tree, and cleared |
| `key escape` | Settings went back to the Home Screen |
| `remote menu` as Escape | In Music, opened the sidebar |
| `remote down`, `remote select` | Opened Music's Sing page, the app under focus |
| `remote home`, `remote up` twice | Home Screen, and focus back on the app it started on, read from the tree |
| `tap` | Refused: no touch screen |
| `wake` | `external-display`, nothing pressed, exit 1 |

One of these was the operator's mistake, not the tool's: `remote select` was sent without a fresh read of the focus, which was on Sing and not on Settings as assumed, so an app the owner had not named was opened. It was left with `remote home`.

Later, with the external display let through for capture once: `frames --count 3` saved three images (first frame after 6.4 s) and `record --backend coredevice` a 5-second H.264 movie, each 3168 × 1792 and each a black rectangle on grey, while `screen ocr` read the Home Screen. Both commands refuse an Apple TV since. That rectangle was the screen, dark, in the top-left of a larger frame ([record of 2026-11-20](media.md#the-apple-tvs-video-stream-read-packet-by-packet)). The [tvOS probe](../internals/probe-app.md#tvos-probe) was written and run on a simulator the same day; it is not on the device.

In the afternoon the owner ran the tvOS probe onto the device from Xcode. Six seconds after that run's connection was released (14:05:25), `remotepairingd`'s heartbeat to the Apple TV began to fail at once (`failed after 0ms`) and every query timed out, for twenty minutes, while the network tunnel still carried packets and the Mac listed the device as connected. With the owner's word both services were restarted and the first query answered. Then, against the probe:

| Command | The probe's record afterwards |
| --- | --- |
| `remote play-pause` (Space) | `play-pause` |
| `remote select` with focus on the text field | Nothing recorded: tvOS opened its keyboard, and the arrows and Menu that followed went to it |
| `remote up` | `up`; focus on Button B |
| `remote select` | `select:b` |
| `remote left`, twice | `left` each time; focus on Button A |
| `remote right` | `right`; focus on Button B |
| `remote menu` (Escape) | `menu`, on the second try: the first call timed out before anything was sent |
| `set-value --id probe.tv.text.field 'héllo tv'` | `acknowledged`; the field and the app's bound text both read `héllo tv` |
| `remote home` | The Home Screen |

Later: `type ' abc'` with the probe's field focused and the keyboard closed made the app's text `héllo tv abc`. In Settings › Accessibility, opened by `press --label`, the tree held only the rows on screen (each as a visible cell plus inner texts marked not visible), so there was nothing off screen to scroll to; `scroll --label Motion` on a row already shown answered `postcondition-verified`, `nativeResult: false`, and the screenshot was unchanged. No setting was pressed.

Power, from 15:13: `button lock` with the screen saver in front brought the Home Screen; again, with the Home Screen in front, it opened Control Centre with Power Off in focus (read from a screenshot and seen by the human owner in Device Hub; the tree gave `PineBoard` and no nodes). At 16:17:16 `remote select` there put the device to sleep: from 16:17:22 `screenshot` failed with "Display reports zero-sized native size", while `readiness` (16:17:19) and the display query (16:17:38) answered as if awake and did not wake it.

The connection went stale twice more: at 15:14:06, as a `tree` started with Control Centre open, and at 16:17:39, as a `tree` started on the sleeping device. Each time `remoted` logged "Device connection interrupted" with no "Handshake complete" after it, then "Heartbeat failed: not connected" every 30 seconds. The same interruption, followed by a handshake, was logged for the iPhone 13 mini during two of five `tree` runs, one of them with a random peer identity in manzanero's directory handshake (a scratch change, not kept), and in the second before one of them only `devicectl` had been active.
On the tvOS 27.2 simulator the same afternoon, with a forty-row list added to the probe: the tree held rows 1 to 13; `scroll --id probe.tv.row.13` returned `nativeResult: true`, the row moved from y 1020 to 954 and row 14 joined the tree, but the status was `postcondition-failed` ("target centre hit is another native element"), five checks 250 ms apart included. The element that answered the hit test belonged to `PineBoard`, not to the probe. With the hit test left out on an Apple TV, rows 18, 19 and 20 each scrolled into view as `postcondition-verified`, and `press --id probe.tv.row.20` was recorded as `select:row-20`. `button lock` on the simulator did not open Control Centre, so the power sequence is a hardware matter.

`scroll --search`, built that evening, on the same simulator with the probe relaunched and its list at the top (rows 1 to 13 in the tree): `scroll --id probe.tv.row.35` alone failed with no match; with `--search 40` it took 22 steps in about 8 seconds and ended `postcondition-verified` with row 35 at y 954, and `press --id probe.tv.row.35` was recorded as `select:row-35`. `scroll --id probe.tv.row.99 --search 60` stopped after 30 steps with "the list stopped moving". Two faults were found and fixed on the way: with a 40-step limit the first version reached only row 17, because every few steps the lowest element was the list's own container, 3200 points tall, and scrolling to it put the list back at the top; and a search started straight after launch found no rows, because the list was not in the tree yet (`wait --id probe.tv.row.1` first).

More simulator runs that evening, against the probe. On the 1080p simulator, after the hit test was left out: `set-value --id probe.tv.text.field 'héllo sim'` was `acknowledged` with `valueMatches: true` and the app's bound text agreed, but it left tvOS's full-screen keyboard in front, so `wait` answered `not-visible` and `press` was refused until `remote menu` closed it; then `type ' abc'`, `wait --until value`, `wait --until focused` (correctly `not-focused` for an element without focus), `press --id probe.tv.button.c` (recorded `select:c`), `screen` (method `accessibility`) and a 3-second `record` all worked. A real stdio MCP session answered `press_remote` twice, once without `platform` and once with `platform: simulator`, and `scroll_to_element` with `search: 20` (7 steps, `postcondition-verified`); the probe recorded `select:b`. Calls written to the server just before its input closed got no answer: only `initialize` did.

A new simulator, `manzanero-research-tv-4k` (`Apple TV 4K (3rd generation)`, tvOS 27.2), reported its display as the device had: `TVOut`, external, 3840 × 2160 pixels, point scale 1, with a tree 1920 × 1080 points. `displays` listed 3840 × 2160 points there, now corrected to 1920 × 1080 at scale 2. On it `press`, `scroll --search 30` (17 steps to row 30), `press` on that row (recorded `select:row-30`) and `remote` worked. `handoff --until focused --id probe.tv.button.b` ended as `observed` 5 seconds in, when a second process sent `remote right`; with the condition already true it returned at once, and with a 4-second limit and no change it ended `timedOut` with exit 1.

A held remote button, on the 1080p simulator: with the hold raised to 1.5 s in a scratch build, `home` opened Control Centre (OCR read Power Off, Audio, Ethernet, Do Not Disturb, Sleep Timer), while `menu` and `play-pause` held as long showed Settings unchanged. Built as `remote --hold`: `remote home --hold 1.5` returned `holdMilliseconds: 1500` and opened Control Centre again; the tree then gave `PineBoard` with 24 nodes and no item; `remote menu` closed it. `--hold` on `select`, a hold of 9 seconds, and a hold with `--device` were each refused before anything was sent.

`--index` among real duplicates, on the same simulator, with two buttons labelled `Twin` added to the probe: `press --label Twin` was refused as ambiguous and listed both, with their identifiers and frames; `--index 2` and `--index 1` were recorded as `select:twin-2` and `select:twin-1`; `--index 3` was refused as beyond the two matches; `wait --label Twin --index 2` and `scroll --label Twin --index 2` both succeeded. Through a real MCP session, `press_element` by label answered `ambiguous-or-missing-target` without `index` and pressed the second with `index: 2`.

`batch`, built that evening, on the same simulator against the probe. `batch '[["remote","right"],["wait","--id","probe.tv.button.b","--until","focused","--timeout","3"],["remote","select"],["scroll","--id","probe.tv.row.20","--search","20"],["press","--id","probe.tv.row.20"]]'` completed all five steps in about six seconds, exit 0, and the probe's last record was `select:row-20`. A batch of `press` on Button A, a `wait` for an identifier that does not exist (1-second limit) and `press` on Button C exited 1 with `failedStep: 2`, the wait's `no-match`, and the third step in `notRun`; the probe's last record stayed `select:a`. Refused before anything ran: an unknown remote button in the second step, a step carrying `--simulator`, `keyboard-layouts` as a step, and a batch inside a batch. With `--dry-run` three steps returned their plans and `status: planned`. Through a real MCP session `run_batch` completed a press by label with `--index 2` followed by a value wait, and answered a batch whose first step named a missing element with `status: failed`, `failedStep: 1`.

Not shown: a scroll that moves a list on the physical device, which command wakes the device, whether the television also switches off with it, and the Mac's second Apple TV.

## The Apple TV 4K: what wakes it, and why its connection goes stale

On the night of 2026-11-18, the Apple TV 4K (3rd generation, tvOS 27.2) over the network, macOS 27.2.1, Xcode 27.2, the build from `main`. The human owner watched the television.

**What wakes it.** At the start `readiness` answered `prerequisitesPresent` with `displayPower: external`, and `screenshot` failed with "Display reports zero-sized native size" (error 25005): asleep. One `remote home`, alone, at 22:03:22 was `dispatched`; screenshots at 22:03:26, :32, :39 and :45 all succeeded and showed the Home Screen. The human owner saw the television come on with the Apple TV. So a Home press wakes the device, and the television follows it; `readiness` and a failed `screenshot` before it did not.

**The probe.** `xcodebuild build -scheme ProbeTV -destination 'generic/platform=tvOS'` signed with what was already on the Mac, with no `-allowProvisioningUpdates`; `install` and `launch` succeeded. `wait --until visible --id probe.tv.row.1` met its condition, and the tree held the probe's rows 1 to 13, columns 1 to 12 and the Hold element. `scroll --id probe.tv.row.13` answered `nativeResult: true`, `postcondition-verified`.

**Then the connection went stale**, as it had three times earlier that day. The next command, `scroll --id probe.tv.row.35 --search 80`, and every command after it for six minutes failed at its first display query ("Command timeout of 10.0 seconds exceeded"); `readiness` said `connected`, `paired`, and "displaysUnavailable: the Apple query failed"; `devicectl list devices` said `connected`. Meanwhile the television showed the Snoopy screen saver, so the Apple TV itself was running normally.

What the logs of `remoted`, `remotepairingd` and `CoreDeviceService` show for 22:06:30 to 22:09:00, read before anything was restarted:

| Time | Line |
| --- | --- |
| 22:06:45.807 | `remoted`: `device_get_service` for a `manzanero` process |
| 22:06:45.950 | `remoted`: `coredevice-1255> Device connection interrupted` |
| 22:06:46.012 | `remoted`: `Handshake complete.` (62 ms later) |
| 22:06:49.105 | `Device connection interrupted`, again just after a `manzanero` process asked for a service |
| 22:06:50.220 | `Handshake complete.` (1.115 s later) |
| 22:07:02.357 | `remotepairingd`: `tunnel-6: Canceling connection, errorMessage: 'No active usage assertions'`; a new tunnel and `coredevice-1256` follow at 22:07:05, `Handshake complete.` at 22:07:05.842 |
| 22:07:06.833 | `remotepairingd`: `Fulfilling assertion … for process … ("manzanero")` (the plain `scroll`) |
| 22:07:07.025 | `Device connection interrupted`, then `client connecting to remote remoted` |
| 22:07:08.140 | `Handshake complete.` (1.115 s later) |
| 22:07:11.809 | `Fulfilling assertion … ("manzanero")` (the `scroll --search`) |
| 22:07:11.993 | `Device connection interrupted`, then `client connecting to remote remoted` |
| after that | No `Handshake complete.` at all. `RSD Heartbeat … failed after 1ms` at 22:07:36, and after 0 ms every 30 s from then on. The tunnel's own counters kept rising (`tunnel-7 … packets in/out=1192/571`, then `1506/727`) |

So each command of the tool that opens its own connection to the device's service directory (the accessibility route: `tree`, `wait`, `press`, `scroll`, `set-value`) is followed within 0.2 s by `remoted` losing its connection to the device. `remoted` reconnects at once; three times its handshake finished, once at the first try and twice 1.115 s later, which reads as one retry a second after a failed first try. The fourth time, with the tool's connection held open for a search, no handshake ever finished and `remoted` did not try again. The tunnel was alive throughout. Read together with the phone's log relay run, where the tool's directory connection "was no longer active 5 s after its handshake", the device appears to keep one service-directory peer per tunnel: the tool's connection displaces `remoted`'s, and `remoted`'s reconnect displaces the tool's. That the device allows only one peer is an inference from these timings, not something the device said.

**It cleared by itself, with no restart.** The human owner said that Device Hub could still send keys to the Apple TV, that this was a fault of the tool and not of the services, and that nothing was to be restarted. In the stale state the tool's own `remote up`, `key down` and `button home` were each `dispatched` in 1 to 2 s: input does not use the service directory. The log then showed how the state ends: `Heartbeat failed: not connected` every 30 s until 22:16:06; at 22:16:28 `tunnel-7: Canceling connection, errorMessage: 'No active usage assertions'`, about two and a half minutes after the tool's last command; and at 22:19:03, on the next command, a new connection (`coredevice-1257`) with `Handshake complete.` and a heartbeat answered in 9 ms. From then `readiness`, `screenshot` (the probe on screen) and `apps` (35 applications) answered. So the stale connection lasts as long as its tunnel, the tunnel lasts while any process holds a usage assertion on it, and every failed retry of the tool takes one: retrying kept it stale, and leaving the device alone for a few minutes cleared it. Apple's `remotectl dumpstate` shows the state without touching the device: the stale connection reads `State: attached` with `No connect() results`, a healthy one `State: connected (connectable)`.

**Closing the tool's directory connection early did not prevent it.** With the directory closed as soon as the accessibility socket was connected, at 22:21 to 22:22: `scroll --id probe.tv.row.13` verified; `scroll --id probe.tv.row.35 --search 80` verified after 8 steps, the first search on the device; `press --id probe.tv.row.35` was `accepted`; then the next command timed out as before. The log had the detail the first pass lacked: each time, `remoted` logs `Receive failed with error "Connection reset by peer"` and `Connection Disconnected (… error [54: Connection reset by peer])` on its two connections to the device's directory port, 0.18 to 0.28 s after `Fulfilling assertion … ("manzanero")`. The device resets `remoted`'s connections when the tool's handshake arrives. Three reconnects finished (0.07 s, 1.08 s and 1.23 s later); the one at 22:21:59.549 did not, and `Heartbeat failed: not connected` followed at 22:22:04.

**A restart, and the rest of the runs.** This time the state did not clear: at 22:57, eighteen minutes after the last command, `remotectl dumpstate` still read `State: attached`. `remotepairingd` listed one standing assertion from `CoreDeviceService` on the tunnel; Device Hub and Xcode were open. At 23:05:23, on the human owner's word, `killall remotepairingd CoreDeviceService`; eight seconds later `readiness` answered and both connections read `connected (connectable)`.

An identity of the tool's own in the directory handshake (a fresh UUID in place of the Mac's), together with the early close, was then tried for eleven accessibility commands: the log showed two resets per command instead of one, twenty `Device connection interrupted` in forty seconds, and five of the tool's commands failed with "Accessibility socket send: Broken pipe (32)". Both changes were reverted. `docs/guides/apple-tv.md` already recorded that another identity had not helped on the phone.

With the committed route again, checking `remotectl dumpstate` before each command:

| Command | Result |
| --- | --- |
| `scroll --id probe.tv.row.35 --search 80` | `postcondition-verified`, 8 steps (and 0 steps when the row was already in the tree) |
| `scroll --id probe.tv.col.28 --search 80 --toward right` | verified, 16 steps |
| `scroll --id probe.tv.col.1 --search 80 --toward left` | verified, 18 steps |
| `scroll --id probe.tv.row.30 --search 80` | verified, 8 steps |
| `scroll --id probe.tv.row.1 --search 80 --toward up` | 23 steps, then `postcondition-failed`; the failure text was not captured |
| `press --label Twin --index 2`, then `--index 1` | `accepted`; the probe read `select:twin-2`, then `select:twin-1` |
| `press --id probe.tv.row.11`, the last row in the tree, at y 860 | `accepted`; `select:row-11` |
| `batch` of `remote up`, `remote right`, `wait --until visible`, `press --id probe.tv.button.c` | `completed`, four steps; `select:c` |
| `set-value --id probe.tv.text.field 'hola tv'` | `acknowledged`, 7 bytes read back; the screenshot showed tvOS's keyboard in front with "hola tv"; `remote menu` closed it |

The connection went stale a third time during these, about 25 accessibility commands after the restart, and was healthy again within about a minute without anything being done.

**Asking `remoted` instead.** `remotectl netcat <name> com.apple.accessibility.axAuditDaemon.remoteAXService`, with the tunnel up: `remoted` logged `device_get_service: Returning service "com.apple.accessibility.axAuditDaemon.remoteAXService"` and the tool printed "Unable to connect". The same lookup from a test process of this project, holding a tunnel assertion, through `remote_device_copy_device_with_name` and `remote_device_copy_service` of Apple's RemoteServiceDiscovery framework: the device was found, in state 2; the service came back nil; `remoted` logged `Client lacks privilege to find service with name com.apple.accessibility.axAuditDaemon.remoteAXService`. Neither attempt was followed by `Device connection interrupted`. The process `remoted` does hand that service to is `CoreDeviceService`, which asks for every service of the device. The scratch code for this was removed.

Not shown: `remote --hold` on the device; recording and `frames` (the opt-in media probe sends a tap, which is refused on an Apple TV, so it did not run); the named error for the stale state against a live stale connection (unit-tested only); why the search up failed its last check.

## Apple TV 4K with the tunnel as the default, and the search up

On the evening of 2026-11-19, the Apple TV 4K (3rd generation, tvOS 27.2) over the network, macOS 27.2.1, Xcode 27.2, with the human owner's word. `remotectl dumpstate` was read before each run and never showed a stale connection.

**The tunnel cannot reach it, and says so.** `tree` exited 0 with `ownTunnelUnavailable: "Apple's MobileDevice framework does not list the device; nothing was contacted."` and `serviceDirectory: opened`, then `reused-saved-port` in later commands and `reused-port` inside a `batch`: the route over Apple's tunnel, as before the default changed. That first `tree` cost one `Device connection interrupted` in `remoted`'s log, followed by "Handshake complete"; the later runs logged none.

**Asleep at the start.** The first `tree` showed only `PineBoard` (29 nodes, no labels), `launch` of the tvOS probe answered success without bringing it in front, and `screenshot` failed with "Display reports zero-sized native size". One `remote home` woke it: a screenshot then showed the Home Screen with the focus on another app. No select was sent there; the probe was started with `launch`.

**The search up.** In the probe, each run one `batch`:

| Run | Result |
| --- | --- |
| `scroll --id probe.tv.row.30 --search 40`, then `--id probe.tv.row.1 --search 40 --toward up` | Both `postcondition-verified`, in 8 and 21 steps |
| `--id probe.tv.row.40 --search 60`, then `--id probe.tv.row.1 --search 60 --toward up` | Down in 12 steps; up failed: "Accessibility session: frame budget exceeded. AX scroll-to-visible state=search-submitted, stage=search", `input-outcome-unknown` |
| The same after the change below, twice in one batch | Down in 12 steps and up in 28, both times `postcondition-verified` |

So the search up that failed on 2026-11-18 was a long search, not a search upward: one accessibility session serves the whole search, and the standard allowance of 256 frames ends it somewhere past twenty steps on this device. A search now gets an allowance that grows with its steps (`DirectAccessibilityAction.sessionLimits`: 32 frames, three seconds and 2 MB for each).

Not shown: `remote --hold` on the device, which the tool still refuses there; the error for the stale state, as no connection went stale; recording and `frames`; a search to the right or left of more than twenty steps. The probe was left in front.

## Held remote buttons on the Apple TV 4K

Later the same evening, the same device and versions, on the human owner's word; `remote --hold` had been refused on a device until then. The device had gone back to sleep: one `remote home` woke it and `launch` brought the tvOS probe in front. The focus was read from a tree before any select.

| Run | Result |
| --- | --- |
| One `batch`: `remote down` twice, `wait --until focused --id probe.tv.hold`, `remote select --hold 1.5`, a wait for `probe.tv.last` to read `select-long`, `remote select`, `remote select --hold 1.2`, `tree` | 8 of 8 steps; the probe's summary went from `select=20 select-long=0` to `select=20 select-long=2`: both holds recorded as long presses, the plain press on that element as nothing, as on the simulator |
| `remote home --hold 1.5`, first | Exit 1 before any contact, "Invalid direct button request.": the bridge allows a button 0.4 s at most |
| The same with that limit raised for Home | Exit 1 after about the hold: "Input stopped after cancellation or transport failure; release was attempted …". Two screenshots and a tree afterwards showed the probe unchanged, with no Control Centre and no Home Screen. The device was marked quarantined, as built; `clear-quarantine` after the look |
| One `batch`: `remote right`, `remote down --hold 1.5`, `tree`, `remote menu --hold 1`, `remote play-pause --hold 1`, `tree` | 6 of 6 steps. The first tree had the focus on `probe.tv.row.14`: the held arrow repeated. The second tree was the Home Screen's: the held Menu had left the probe, and its counts did not change. The held Play/Pause therefore went to the Home Screen, where a screenshot showed nothing changed |

So on a device the keys hold as on a simulator, and the button service does not hold Home. The limit in the bridge was put back and `remote home --hold` is refused on a device with that reason. The held Play/Pause was sent outside the probe by mistake: the step before it had left the app, and the batch was written without allowing for that.

**Apple's Device Hub, for comparison.** The human owner pressed Home in Device Hub (Xcode 27.2) on the same Apple TV while the Mac's log was captured for that process, once briefly and then nine more times, some of them held with the pointer. Control Centre did not open for the human owner either. Each press reads the same in the log: "Returning cached implementation (CoreDevice.IndigoHIDButton) for HID Button (com.apple.coredevice.feature.remote.hid.button)", then two messages of 224 bytes written to that one connection within a millisecond of each other, and nothing else. So Device Hub uses the same button service, on a connection it keeps open, and sends the press and the release together however long its button is held: it has no long press of Home on a device. The messages' content is not logged.

Not shown: what a held Play/Pause does inside an app; why the button service fails during a hold, and whether a shorter one, between 0.4 s and 1.5 s, would pass; whether a hold would pass on a connection kept open, as Device Hub keeps its own, and without the readiness request this tool sends first; Control Centre on a device.

## Device Hub's screen view of the Apple TV

Late on 2026-11-19 the human owner opened the Apple TV 4K's screen view in Apple's Device Hub (Xcode 27.2) for about twenty seconds while the Mac's log was captured for Device Hub, `CoreDeviceService` and `remoted`. This tool sent the device nothing. The human owner saw the correct picture, live.

| What Device Hub did, from the log | Compared with this tool |
| --- | --- |
| Asked for the media support information (`com.apple.coredevice.action.mediastreamgetsupportinfo`), several times; supported features "Primary video display mirrored output stream, System audio output stream, Display information" (140) | The same action and the same value |
| Started an **audio** output stream first (`MediaStreamStartParameters … type: audio`), then the **video** one, both with one `avcMediaStreamOptionClientSessionID` and each with a `sessionEventChannel` | The video alone, with no event channel |
| Video options `CoreDeviceVideoDisplayMode: "DisplayByID"`, `VideoStreamForDisplayID: 1`, transport TCP, access network LAN, the receiver on the Mac's end of Apple's tunnel | The same options |
| Received with Apple's AVConference (`AVCVideoStream`, client name `CoreDeviceScreenSharing`): 3168 × 1792, 60 frames a second, receive codec type 102, pixel format `420v`, not protected (`vcMediaStreamIsVideoProtected = 0`), bit rate 333 kb/s to 6 Mb/s | The same size; packets taken from the socket and decoded in process |
| Stream started 23:20:49 and stopped 23:21:08; status and stop through `MediaStreamStatus` and `MediaStreamStop` | The same actions |

So the request is the same and the stream is not marked protected. The differences are the audio stream started beside the video, the event channel, and who decodes.

Not shown: how much data Device Hub received. Starting the audio stream too was tried on 2026-11-20 and changed nothing ([record](media.md#the-apple-tvs-video-stream-read-packet-by-packet)).

## The press order on the Apple TV 4K, and a stale connection

On 2026-11-21 from 15:49, the Apple TV 4K (3rd generation, tvOS 27.2) with the tvOS probe in front, at the human owner's word; the room kept quiet. `readiness` and a screenshot read `displayPower: external`, and the probe's tree came over the tool's paired tunnel (`serviceDirectory: own-tunnel`, `ownTunnelLink: paired`).

- `press --id probe.tv.button.b` went by the paired tunnel (no `route` field, `serviceDirectory: own-tunnel`) and the probe read `select:b`, count 1.
- `MANZANERO_OWN_TUNNEL=0 press --id probe.tv.button.c` went by the Inspector's cursor (`route: inspector`, `ownTunnelUnavailable: "the tool's own tunnel is switched off (MANZANERO_OWN_TUNNEL=0)"`) and the probe read `select:c`, count 2. The press order of 2026-11-20 is so confirmed on the device for its first two routes.
- `MANZANERO_OWN_TUNNEL=0 press --id probe.tv.row.3`, a row the Inspector cannot press, was refused before anything was sent: the Mac's connection to the device had gone stale (`remotectl dumpstate`: `State: attached`, `No connect() results`). Nothing more was sent to the device.
- The logs (`mise run diagnose:device-services --minutes 25`, nothing restarted): `remotepairingd` answered the device's RSD heartbeat until 15:50:47 and logged "RSD Heartbeat … failed after 0ms" (or 2 ms) for it every 30 s from 15:51:16, 34 times by 16:07, the same line as the stale periods of 2026-11-18. The first failure falls just after the Inspector press, which was documented as leaving the Mac's connection alone; which step started it is not established. It had not cleared after 15 minutes with no command.
- At 16:27:41, on the human owner's word, `killall remotepairingd CoreDeviceService`; ten seconds later `remotectl dumpstate` no longer listed the device as stale. The human owner then decided that the route over Apple's tunnel is not to be used for an Apple TV. Since then an Apple TV's accessibility runs only on the tool's own tunnel (a press may still go by the Inspector's cursor): `MANZANERO_OWN_TUNNEL=0 tree` was refused with nothing sent ("An Apple TV's accessibility commands run only on the tool's own tunnel…"), the connection stayed healthy, and a plain `tree` came over the paired tunnel with 240 nodes.
- **`logs` on the Apple TV**, for the first time: `logs --seconds 12 --bundle com.lemambo.manzanero.probetv` ran on the paired tunnel (`serviceDirectory: own-tunnel`, `ownTunnelLink: paired`) on the probe's process and ended at its duration with 4 entries, all the system's own lines from that process (the probe logs nothing of its own on a button press); the connection stayed healthy.
- **The dead pairing removed.** Settings › Remotes and Devices › Remote App and Devices listed two hosts named `manzanero` with nothing to tell them apart, and each one's page offers only Forget This Device. One was forgotten (Forget This Device, then Remove) and a fresh command then opened the paired tunnel again, which verifies the pairing anew: so the one removed was the dead pairing of 2026-11-20, and one `manzanero` remains. `remote home` left Settings.
- **Does the Inspector's cursor leave the connection stale?** Checked at the human owner's request from 16:42, the connection healthy beforehand (no stale entry in `remotectl dumpstate`, no failed heartbeat in the last 3 minutes): three presses with `MANZANERO_OWN_TUNNEL=0` went by the cursor (`route: inspector`), the probe counted them (`select:a`, `b`, `c`, count 3), and after each, 90 to 120 s of watching `remotectl dumpstate` and `remotepairingd`'s heartbeat lines found nothing wrong, through 16:48. So the stale state at 15:51 was not reproduced by the cursor's route; what started it is still not known, and that route stays in the press order.

## Press by the Inspector's cursor on the Apple TV 4K

On 2026-11-20, the Apple TV 4K (tvOS 27.2) over the network with the tvOS probe in front, macOS 27.2.1, Xcode 27.2, after the human owner chose to have `press` built on this route. The focus was on Button B throughout, on a screenshot before and after.

| Command | Result |
| --- | --- |
| `press --id probe.tv.button.c` | `route: inspector`, `status: accepted`, `elementsWalked: 12`, `transport: apple-mobiledevice-shim`. The probe showed "Last: select:c" and its count went from 8 to 9 |
| `press --label "Button A"` | The same route, the target's caption "Button A, Button"; the count went to 10 |
| `press --id probe.tv.row.35`, a row of the list, visible on screen | The cursor did not reach it, so nothing was pressed there and the command went on by the route over Apple's tunnel: `status: accepted`, `serviceDirectory: opened`, and `inspectorUnavailable: "the Inspector's cursor reached 12 elements and none with that identifier"`. The probe showed "Last: select:row-35", count 11 |
| The device's crash reports and the Mac's connection afterwards | No `axauditd` report; `remoted` showed the device connected |

So a press of an element outside a list goes by the cursor with no connection of the tool's own to the device's service directory, and a row inside a list still costs the other route's reset, said in the result.

Not shown: `remoted`'s log during these presses (the absence of a reset on this route was read on 2026-11-20 for the same requests, not again here); a press on a screen other than the probe's; a walk that enters a list and scrolls it; two elements with one label, which the unit tests cover and the device did not see.

## The remote's swipes on the Apple TV 4K

On 2026-11-20, the Apple TV 4K (tvOS 27.2) over the network with the tvOS probe in front, macOS 27.2.1, Xcode 27.2, on the human owner's word. The device had gone to sleep; one `remote home` woke it, and a screenshot taken at once was black, a second one some seconds later showed the probe. The focus was read from a screenshot before each run.

The lead was the `universalhidservice` Apple's Device Hub used with this Apple TV. The device lists that service, the one multi-touch goes through on a phone, and it took the request a simulator's takes: `createService` with a touch-pad description (usage page 13, usage 5, service ID 0x700), then one finger's reports sent to that service.

| Step | Result |
| --- | --- |
| The opt-in check: `createService`, then the reports of one swipe to the right | Created and sent at the first try. The probe showed "Last: right", its count went from 4 to 5, and the focus went from Button B to Row 33, in the list on the right: several items, as on a simulator |
| `remote swipe-left`, `remote swipe-down`, `remote swipe-up`, one after another | `dispatched` each time. The probe's summary went to `up=1 down=1 left=1 right=2` and its count to 8; the focus ended on Button B |

So the four swipes work on a physical Apple TV by the route built for simulators, and `remote` no longer refuses them there.

Afterwards, some minutes after the last swipe, `button lock` was sent to open Control Centre and put the device back to sleep; the screenshot that followed was refused with a zero-sized display, so the Apple TV was already asleep or went to sleep on that press alone, and no select was sent. Which of the two is not known. On the Mac's side the simulator's swipes, whose request is now shared with the device's, were run again on a tvOS 27.2 simulator: `remote swipe-down` and `remote swipe-up`, both `dispatched`.

Not shown: a swipe on the Home Screen or in another app; a swipe of another length or speed; a click of the surface; what happens to the created service when the connection closes (a second and a third swipe created it again without complaint); whether a sleeping Apple TV wakes on a swipe.

## The Apple TV's small ones: a moving recording, chosen swipes, sleep and wake

Later on 2026-11-20, the Apple TV 4K (3rd generation, tvOS 27.2, in English) over the network, macOS 27.2.1, Xcode 27.2, on the human owner's word, with the tvOS probe in front except where said. The device was asleep (a screenshot failed with the zero-sized display); one `remote home` woke it. The Mac's connection read `connected` before and after every run of accessibility commands.

| Run | Result |
| --- | --- |
| `record tv.mp4 5 --backend coredevice`, after `record` learned to drop the rows below the screen as `frames` does | `recorded`, 71 source frames; an H.264 movie of 3168 × 1782 and 72 frames, whose picture at 3 seconds is the probe's screen as a screenshot shows it, to the bottom edge |
| One MCP session: `record_screen` for 60 seconds with `recording_backend: coredevice`, and 36 `press_remote` arrows about a second apart during it | `recorded`, 950 source frames, a movie of 60 seconds, 3168 × 1782 and 951 frames. A picture every five seconds shows the focus in a different place and the probe's count rising from 12 to 39, each picture whole. The arrows were answered while the recording ran |
| `record_screen` for 3 seconds from Claude Code, after the human owner reconnected the server | `recorded`, 47 source frames, 3168 × 1782. Before the reconnection the host's server, an older build, still refused recording on an Apple TV |
| Seven swipes of nine tenths of the surface in 2 seconds each, sent together through that older server | Dispatched in order; the probe's count rose by one |
| Two `batch` runs of swipes down and up in the probe's list, a `tree` after each for the row in focus | See the table below. `serviceDirectory: reused-port` for every tree but the first (`reused-saved-port`), and `ownTunnelUnavailable` saying the framework does not list the device |

Rows the focus moved, by the swipe's `--travel` and `--seconds`, one swipe each, in the order run:

| Travel | Seconds | Rows moved |
| --- | --- | --- |
| 0.5 | 0.2 | 1, then 1 |
| 0.9 | 0.1 | 0, then 0, then 2 |
| 0.2 | 0.2 | 1 |
| 0.9 | 1.0 | 4, then 4, then at least 2 (it left the list at its last row) |
| 0.9 | 0.04 | 0 |
| 0.9 | 2.0 | 3 |
| 0.9 | 0.5 | 4 |
| 0.9 | 0.2 | 5 (to the list's last row) |
| 0.5 | 1.0 | 2 (to the list's last row) |
| 0.5 | 0.5 | 2 |

So on the device a longer swipe moves the focus further, as on a simulator, and a quick one does not: at a tenth of a second or less a swipe of nine tenths moved nothing twice in three, where a simulator moved furthest for the quickest. Before these, twelve single swipes read by OCR alone showed the probe counting one move for most swipes however far the focus went, so the count does not measure a swipe.

**Sleep and wake.** `button lock` with the probe in front opened Control Centre with Power Off in focus, seen on a screenshot and read by OCR (`Power Off`, `Audio`, `Do Not Disturb`, `Sleep Timer`). Control Centre is in no tree, and `press --label "Power Off"` found it by neither route: the Inspector's cursor does not reach it.

| Run | Result |
| --- | --- |
| `remote select`, sent by hand about a minute after the screenshot that showed Power Off in focus | The probe recorded `select:a`: the select pressed its Button A. The device stayed awake |
| The first build of `remote sleep` with the probe in front: `button lock`, a screenshot, Power Off found by OCR on a white tile with dark text (`background` 1, `darkest` 0.11), then the select at once | `not-asleep`: the probe recorded a second `select:a`. With an app in front the select, a keyboard usage, goes to the app although Control Centre is on the screen |
| The same build with the Home Screen in front and the focus moved to the Probe TV icon first, as the human owner chose | `asleep`, `pressed: lock, select`; a screenshot then failed with the zero-sized display |
| `remote sleep` again, on the sleeping device | `already-asleep`, nothing pressed |
| `remote wake` | `awake`, `pressed: home`; the Home Screen with the focus still on the Probe TV icon |
| `remote wake` again | `already-awake`, nothing pressed |
| `launch` of the probe, then `remote home` | The Home Screen with the focus on the Probe TV icon. Earlier the same press had left the focus on the first icon, which had last had it |
| The final `remote sleep`, which presses Home first, with the probe in front | `asleep`, `pressed: home, lock, select`. The device was left asleep |

The probe registers no URL scheme, so `open-url` did not run; the human owner chose to open nothing else.

Not shown: `remote sleep` in another language (it looks for the words `Power Off` and stops before the select without them); a select that misses with the Home Screen in front, which would open the icon in focus; sleep from a screen saver; a `remote wake` of a device asleep for hours; a recording longer than a minute, or of video; why a quick swipe moves nothing on the device.

## An accessibility tag for Power Off, a URL for the probes and a recording with music

The same day and setup, on three questions from the human owner, who asked for the Music app and its sound for the last one. The Apple TV 4K was asleep; `remote wake` woke it.

**Where Control Centre is in accessibility.** With Control Centre open over the tvOS probe:

| Run | Result |
| --- | --- |
| `tree` | The frontmost application is PineBoard, 24 nodes. One has the identifier `PBControlCenterWindow`, marked not visible; nothing names Power Off |
| `tree --pid` with the PID of `TVSystemUIService`, from `processes` | 44 nodes: the status items, and Control Centre's tiles by identifier: `sleep` (label `Power Off`, a 218-point square, visible), `wifi`, `dnd`, `airplay`, `sleep-timer`, `game-controllers`, `ax`, `restrictions`, `search`. No node is marked as focused |
| The same tree with Control Centre closed | 9 nodes, no `sleep` |
| `press --id sleep --pid` with that PID | Refused before any input: "requested PID differs from display-centre process and does not host it" |
| `remote sleep`, changed to read that tree for `sleep` and the screenshot at the element's frame for the focus, with the Music app in front | `asleep`, `pressed: home, lock, select`, `powerOffTile` background 1.0 and darkest 0.11 |

So the sleep command no longer reads words off a picture and no longer depends on the device's language; the picture is kept for the one thing the tree does not say, which tile has the focus.

**A URL for the probes.** Both probes got a URL scheme and an element that shows the URL they were opened with.

| Run | Result |
| --- | --- |
| `build-run` of the iOS probe on the project's iPhone simulator (iOS 27.2), then `open-url manzanero-probe://hello?n=1` | The system asked "Open in “Probe”?"; the tree read the prompt and `press --label Open` answered it |
| A second `open-url manzanero-probe://again` there | No prompt; `probe.url` read `2 manzanero-probe://again` |
| `build-run` of the tvOS probe on the Apple TV 4K, signed with what the Mac had, then `open-url manzanero-probe-tv://hello?n=1` | `outcome: success`, no prompt; the screen read `URL: 1 manzanero-probe-tv://hello?n=1` |

`open-url` is Apple's own `devicectl device process openURL` (and `simctl openurl` on a simulator); the tool adds the dry-run plan, the MCP tool, the handoff pause and the error categories around it, nothing to the opening itself.

**A recording with music playing.** `launch com.apple.TVMusic`, then one `remote play-pause`, started a song with its lyrics on the screen. `record music.mp4 20 --backend coredevice`: `recorded`, 302 source frames, an H.264 movie of 20 seconds, 3168 × 1782 and 303 frames. A picture every 2.5 seconds shows the lyrics advancing over a moving background, each picture whole. The movie has one stream, the video: `audio: false`, and no sound. A second `play-pause` paused the song, confirmed by the elapsed time standing still in two readings.

Not shown: the URL probe on a phone; `remote sleep` on a device in another language; sound, which the tool does not record.

## Sleep by an accessibility press of Power Off

The same day and device, after the human owner said the command shall work. The guard that lets a selector action name only the frontmost process or its host was opened for one case: `remote sleep`, for the system UI process. `--pid` on the command line is as narrow as before.

| Run | Result |
| --- | --- |
| `remote wake`, `launch` of the tvOS probe, then `remote sleep` | `asleep`, `pressed: lock, power-off`: the power button, then Power Off activated by accessibility in `TVSystemUIService`. No Home press and no select |
| The same again, with the probe's counters read before (`Last: up`, `Count: 2`) | `asleep`, `pressed: lock, power-off` |
| `remote wake` a few seconds after that sleep | `not-awake`: Home was pressed once and four screenshots over about twelve seconds were all refused. The next `remote sleep` said `already-asleep` |
| `remote wake` about a minute later | `awake`, `pressed: home` |
| `launch` of the probe and its counters read again | `Last: up`, `Count: 2`: the probe received nothing from either sleep |
| A third `remote sleep` | `asleep`, `pressed: lock, power-off`; a screenshot then failed with the zero-sized display. The device was left asleep |

Not shown: sleep with the Home Screen or a screen saver in front; a device in another language; why a Home press seconds after a sleep does not wake the device.

## The commands that had not run on the Apple TV

On 2026-11-20, the Apple TV 4K (tvOS 27.2) over the network, macOS 27.2.1, Xcode 27.2, on the human owner's word. It was asleep; one `remote home` woke it. The connection never went stale.

| Command | Result |
| --- | --- |
| `details` | Exit 0, tvOS 27.2 |
| `processes` | Exit 0, 356 processes |
| `files list <probe> .` | `Documents`, `Library`, `SystemData`, `tmp`. A path of `/` is refused as a usage error, as on a phone |
| `files push`, then `files pull` | A small text file pushed to `Documents` and pulled back byte-identical |
| `reports list` | 7 entries |
| `console <probe> --seconds 4 --terminate` | Exit 0, 151 bytes of standard output |
| `last-crash --bundle <probe>` | Exit 0, `found: false` |
| `terminate <pid>` | Success, with the probe's PID from `processes` |
| `build-run … ProbeTV` | Refused at first: the command gave xcodebuild `platform=iOS`. With the destination given by identifier alone and the platform checks widened to the device families, it built, installed and launched the tvOS probe |
| `uninstall <probe>`, then `install <built app>` and `launch` | Each succeeded; `apps` did not list the probe in between |
| `handoff "…" 20 --until visible --id probe.tv.last` | `observed`, `verified: true` |
| A session through MCP: `wait_for_element` (focused, on Button A), `press_remote right`, a wait for the focus on Button B, `press_remote select`, a wait for the probe's last command to read `select:b` | Every step as asked. The focus was read before the select |

Later the same night, one `batch` in the probe: `scroll --id probe.tv.col.30 --search 80 --toward right` (`postcondition-verified` in 18 steps), `scroll --id probe.tv.col.1 --search 80 --toward left` (19 steps), and `remote play-pause --hold 1`, which the probe recorded as one `play-pause` and which did not leave the app. Those two searches cross the probe's whole strip of thirty columns, so a sideways search of more than twenty steps cannot be made with this probe.

Not run: `open-url`, which needs an address the human owner chooses; `build-run` on the iPhone since its destination changed. `reports get` ran later the same day: `reports get ota_patch.txt <file>` downloaded the 29,606-byte file, and `reports list Retired` listed 199 reports.

A caveat found with it: the device moves crash reports from the top directory into `Retired` within the hour, and `last-crash --process axauditd` reads the top directory only, so it answers `found: false` once they have moved. During the shim runs of that day it was asked after every new request and answered `found: false` each time; `reports list Retired` afterwards showed no `axauditd` report later than the two of 00:02 and 00:03 UTC, so the answer was true, but `last-crash` alone does not prove it an hour later.

## Apple TV simulator: Power Off, held keys, searches in four directions and swipes

On the evening of 2026-11-18, on one Apple TV simulator at 1080p (tvOS 27.2), macOS 27.2.1, Xcode 27.2, with the build from `main` plus the changes named here. No device was used.

**Power Off.** `remote home --hold 1.5` opened Control Centre with the focus on its icon in the top bar; `remote down` moved it to Power Off, read from a screenshot; `remote select` put the simulator to sleep. PineBoard logged `Sleep requested by com.apple.TVSystemUIService` and `'Sleep:UserSystemMenu'`. Afterwards `simctl` still listed it `Booted`, three screenshots were black, and the tree showed `PineBoard` with a `PBHotBlackWindow` node (29 nodes), which the awake Home Screen's tree does not have. `displays` said `active: false`, `backlightState: off`, as it does awake. Control Centre, left alone, had closed by itself within a minute on the first try.

**Nothing woke it.** Sent one at a time, each dispatched and each followed by a black screenshot or an unchanged tree: `tree`, `apps`, `remote up`, `select`, `menu`, `play-pause`, `home`, `button lock`, `button home`, `remote home --hold 1.5`, `key space`. For a Home press `backboardd` logged `Home page:0xC usage:0x40 downEvent:1`, then `destinations:<none>`. `launch` of the probe failed with "System is asleeping - foreground app launch forbidden". `shutdown` then `boot` brought the Home Screen back, both times it was tried.

**Held keys.** `remote --hold` now takes `select` and the arrows, sent as a key down and a key up the hold apart. The tvOS probe gained a focusable `Hold` element that records `select-long` after a one-second press. With the focus on it: a plain `remote select` and `--hold 0.5` recorded nothing; `--hold 1.5` and `--hold 1.2` recorded `select-long` each (summary `select-long=2`). `remote down --hold 2`, with the focus on row 1 of the list, left it on row 18, read from a screenshot: a held arrow repeats.

**Searches.** The probe gained a strip of thirty columns along the bottom. With it on screen the existing search downward failed ("the list stopped moving after 3 search step(s)"): the lowest element was a column of the strip, the strip itself (as wide as the display) was the rightmost element, hidden unnamed backdrops the size of the display were candidates, and the tree was read while the list was still moving. After the changes described in the [guide](../guides/direct-accessibility.md#searching-a-list-that-loads-its-rows---search): `scroll --id probe.tv.row.35 --search 80` verified in 10 steps; `--id probe.tv.row.1 --search 80 --toward up` in 28 and 27; `--id probe.tv.col.28 --search 80 --toward right` in 14 and 16; `--id probe.tv.col.1 --search 80 --toward left` in 18, twice; `--id probe.tv.row.99` stopped at row 40 as `target-unresolved`. After the searches up and down the strip still began at column 1.

**The remote's touch surface.** Later the same evening, with a scratch probe sending raw XPC to the simulator's `dtuhidd` (removed afterwards). On `com.apple.coredevice.feature.remote.universalhid`, `supportedDevices` answered `trackpad`, `digitizer`, `touchSensitiveButton`, `appleTVRemote`, `mouse`, `keyboard`; `connect` with usages as int64 was refused ("Expected to decode UInt16 but found a OS_xpc_int64") and the connection interrupted; with unsigned usages it answered `errorContainer` code 4866 and `connectedServices` on the other service still listed four products. The daemon's log held `UniversalHIDServiceDDIPayload.Request {removeService serviceID = mainPointer(0x300)}`. On `universalhidservice`: `addService` and an unknown key were refused as "Invalid number of keys found"; `removeService {}` and `createService {}` as "Key '_0' not found"; `removeService {_0: {}}` as "Expected to decode UInt64"; `createService {_0: {}}` answered CoreDevice error 15001, "A HID Service description requires a primary usage". `createService` with `_ServiceID` 1792, `PrimaryUsagePage` 13, `PrimaryUsage` 5, a product name and one usage pair answered `{"serviceID":1792}`; `connectedServices` then listed it, and `backboardd` logged `Services added: … eventSource: externalAccessory; primaryUsagePage: 0xD; primaryUsage: 0x5; name: CD-Manzanero touchpad`. Nine 58-byte reports to that ID, a contact moving down, were delivered to the probe ("destinations for Pointer event: (… ProbeTV …)", and `5 Digitizer 15 Pointer 5 GameController` in the attention log): focus went from Button A to the text field and the probe recorded `down` once.

Built as `remote swipe-up`, `swipe-down`, `swipe-left`, `swipe-right` and run from the CLI after a restart of the simulator, the focus read from the tree after each of eleven swipes, starting on Button A: down to the text field; up to Button B; down to the text field; up to Button B; right to row 3; down to row 7; down to row 11; up to row 7; left to the first Twin button; right to row 7; left to the first Twin button. The probe's summary afterwards: `up=3 down=4 left=2 right=2`. On the sleeping simulator a swipe and a button event on usage page 1, usage 0x83 changed nothing.

Not shown: any of this on a physical Apple TV, a search on an iPhone or iPad, a list whose rows do not share an edge, a held arrow's repeat rate, and a click of the touch surface.

### A swipe of a chosen length and duration

On 2026-11-20, `manzanero-research-tv` (Apple TV 4K (4th generation) at 1080p, tvOS 27.2), the tvOS probe in front, macOS 27.2.1, Xcode 27.2. `remote` gained `--travel` (the swipe's length as a share of the touch surface, 0.05 to 0.9, default 0.5) and `--seconds` (its duration, 0.04 to 2, default 0.2). With the focus in the probe's forty-row list, one `remote swipe-down` after another, the focus read from a tree after each:

| Travel | Seconds | Rows the focus moved |
| --- | --- | --- |
| 0.1 | 0.2 | 1 |
| 0.3 | 0.2 | 2 |
| 0.5 (the default) | 0.2 (the default) | 4 |
| 0.9 | 0.2 | 9 |
| 0.5 | 0.05 | 10 |
| 0.5 | 0.6 | 3 |
| 0.5 | 1.5 | 2 |
| 0.05 | 0.04 | 0, six rows from the list's end |

So both count: a longer swipe goes further, and the same length goes further fast than slow. From Button B, outside a list, travel 0.1 and 0.3 each moved one item down, 0.5 three, and 0.9 went to the strip at the bottom.

Not shown: the same on a physical Apple TV, which is not to be sent anything for now; other directions; a second run of each, so the numbers are one sample; the shortest swipe away from a list's end.

Later: the physical Apple TV ran swipes on 2026-11-20 and 2026-11-22, and the other directions ran on a simulator on 2026-11-23, below.

### Swipes upward and sideways on a simulator

On 2026-11-23, `manzanero-research-tv-4k` (Apple TV 4K (4th generation), tvOS 27.2), the tvOS probe in front, each swipe sent with `--report-focus` so its own receipt named where the focus went (the default duration is 0.4 s since 2026-11-22). Upward through the forty-row list, from row 16, one after another:

| Travel | Seconds | Focus after | Rows |
| --- | --- | --- | --- |
| 0.9 | 0.4 | row 10 | 6 |
| 0.3 | 0.4 | row 8 | 2 |
| 0.6 | 1 | row 5 | 3 |
| 0.9 | 2 | row 1 | 4, the list's top |

Sideways along the thirty-column strip, from column 10, one after another:

| Swipe | Travel | Seconds | Focus after | Columns |
| --- | --- | --- | --- | --- |
| right | 0.9 | 0.4 | column 14 | +4 |
| left | 0.3 | 0.4 | column 13 | −1 |
| right | 0.6 | 1 | column 16 | +3 |
| left | 0.9 | 2 | column 12 | −4 |
| left | 0.9 | 0.4 | column 7 | −5 |

So upward and sideways behave as downward did: a longer swipe goes further, and the same length goes further fast than slow. One sample each. On the way, `remote left` from row 1 kept the focus in the list, and a held `remote down --hold 3` ran from row 30 past the list's end into the strip.

## Apple TV remote

**2026-11-16**, `manzanero-research-tv`. Apps: Settings, and a throwaway SwiftUI probe built for the tvOS 27.2 simulator SDK with `swiftc` and installed with `simctl install` (three focusable buttons, readouts for focus, the selected button, `onMoveCommand` directions, `onExitCommand` and `onPlayPauseCommand` counts, read through the tree). Not committed; it lives in the worktree's `tmp/`.

| Command | Observed |
| --- | --- |
| `remote menu` on Settings > Video and Audio | Back to the Settings root (tree) |
| `remote select` | Opened the focused row (Video and Audio) |
| `remote down`, `select`; `menu`, `up`, `up`, `select` | Opened Screen Saver, then Profiles and Accounts: focus moved |
| `remote home` | The Home Screen (HeadBoard) |
| Probe: `play-pause` twice | `playPause 1`, then `2` |
| Probe: `right`, `right`, `left`, `select`, `down`, `up`, `menu` | Focus Alpha → Bravo → Charlie → Bravo; `selected Bravo`; moves `right,right,left,down,up`; `exit 1` |
| `tap 0.5 0.5` on the TV | Refused, `unsupported-operation`: Apple TV has no touch screen, pointing to `remote` |
| `remote down` on the Duo; `remote menu --device x` | Refused before input (`this simulator is an iPhone`), and before device contact |

## Apple TV focus

**2026-11-16**, `manzanero-research-tv`, the tvOS probe and Settings. With temporary diagnostics, the snapshot attributes and traits of the focused and an unfocused probe button were identical. AccessibilityPlatformTranslation's own mapping (`_attributeTypeForMacAttribute:`, read on the Mac) gave `AXFocused` 28 and `AXFocusedUIElement` 19; on the TV, 28 answered true for the focused button (Bravo) and false for Alpha, and 19 on the application answered Bravo's element.

| Command | Observed |
| --- | --- |
| `tree` on the probe, Bravo focused | One node `focused: true` (Bravo); `focus` `{nodeId: n7, label: Bravo, identifier: probe.bravo}` |
| `remote right`, then `wait --id probe.charlie --until focused` | `condition-met`, reason `focused` |
| `wait --id probe.alpha --until focused --timeout 1` | `timed-out`, reason `not-focused` |
| `tree` on Settings, then `remote down`, `tree` | `focus.label` Profiles and Accounts, then Video and Audio; `wait --label "Video and Audio" --until focused` met |
| `tree` on the Duo and on the watch | No `focus` key and no `focused` field |

**2026-11-23**, `remote --report-focus` on `manzanero-research-tv-4k` (tvOS 27.2), its Home Screen with Settings focused, read from a screenshot first. The first press, a few seconds after boot, was refused with "The simulator HID service did not become ready; no input sent", and the same press later went through.

| Command | Observed |
| --- | --- |
| `remote right --report-focus` | `focus` `{label: Probe TV, identifier: AppCell, frame: 388,824 250×150}`, `focusApplication.pid` PineBoard's, `status: dispatched` |
| `remote left --report-focus` | `focus.label` Settings |
| `remote swipe-right --report-focus` | `focus.label` Probe TV; a screenshot afterwards showed Probe TV focused |

## An Apple TV whose services stopped answering, awake

**2026-11-24, afternoon**, the Apple TV 4K (tvOS 27.2), some hours after the morning's session ended with a `remote sleep`; the human owner saw the television on, showing a picture, throughout.

| Step | Observed |
| --- | --- |
| `readiness` | `prerequisitesPresent`; the display, lock and passcode queries all failed (`displaysUnavailable`, `lockStateUnavailable`) |
| `wake` | 12 waits of 5 s for the HID service, refused each time before any input; `deviceNotReady`, nothing sent, 2 min 48 s |
| The device services' log and samples (`diagnose:device-services`) | `remotepairingd`'s RSD heartbeats for the device answered every 30 s, in 0.7 to 3.7 s (the phone's in 5 to 11 ms); service sockets were created; no failure line for the device |
| `wake` four minutes later | Its first screenshot timed out (52 s); nothing pressed |
| `remote home` | Refused: "Apple HID service did not become ready; no input sent" (25 s) |
| `remotectl dumpstate` | The device's connection `connected (connectable)`, not the stale state |
| `screenshot` | `devicectl`'s own 60-second timeout ("Assuming command got stuck and aborting") |
| The log over those calls | Each command's usage assertion granted and later invalidated by the device with an error the log keeps private; a `devicefs-browse` assertion of CoreDevice's DeviceFS extension held throughout |

So the device was awake and reachable, and its services took the connection and gave no answer: not sleep, and not the stale connection of 2026-11-18. `wake` waited and sent nothing, as designed; a screenshot that times out before a wake fails it with nothing pressed.

With the human owner's word laia-LLM restarted the device (`devicectl device reboot`, accepted in 91 s). Two minutes later `readiness` answered in 6.6 s with `asleep: false` and `displayPower: external`, and a `tree` ran on the tool's own pairing (`serviceDirectory: own-tunnel`, `ownTunnelLink: paired`): 179 nodes of the Home Screen. The pairing holds across a restart of the Apple TV.

Then the device was left idle on the Home Screen with nothing sent for 20 minutes: a screen saver had started (a still frame of an animated scene in the screenshot, `blankImage: false`). `remote sleep` from it pressed `lock` and Power Off and ended `asleep`, `verified: true`, in 13 s: from a screen saver the power button opened Control Centre as from the Home Screen.

After 12 minutes asleep, as long as the gap before the 25004 of the morning, `wake` pressed Home once and ended `awake`, `verified: true`, `hidWaits: 0`, in 6 s: the screenshot before it was refused as asleep (25005), so error 25004 did not come back and its branch is checked by unit tests only. A `remote sleep` then left the device asleep.

Then a long session on the tool's own pairing, through the MCP server connected to Claude Code (one process for the whole session): `wake_device` (`awake`, `hidWaits: 0`), `get_ui_tree` (227 nodes, `serviceDirectory: own-tunnel`, `ownTunnelLink: paired`), then over about ten minutes, with pauses of 1.5 to 2.5 minutes, `press_remote` `right`, `left`, `swipe-right` and `swipe-left` with `report_focus` (each receipt named the Home Screen icon the screenshot-free focus landed on; a swipe moved it four icons), `wait_for_element` `until: focused` on the icon the last press reported (`condition-met`, one poll) and a final `wait_for_element` with `index`, each on the paired tunnel. The first icon's handle was the same seven minutes apart (`ax:<pid>:<object>` unchanged). `remotectl dumpstate` afterwards: the device's connection `connected (connectable)`, not stale. `press_remote sleep` ended it `asleep`, `verified: true`.

## A thirty-minute session on the Apple TV's own pairing

**2026-11-24, about 17:45 to 18:15**, the Apple TV 4K (tvOS 27.2), through the MCP server connected to Claude Code (one process), nothing played: `wake_device`, then eight rounds four to five minutes apart of `press_remote` arrows and swipes with `report_focus` and `wait_for_element` `until: focused`, by label and by handle; then `press_remote sleep`.

| Observed | |
| --- | --- |
| Every call | On the tool's own pairing (`serviceDirectory: own-tunnel`, `ownTunnelLink: paired`); none failed |
| A handle | The TV icon's handle read at about 14 minutes (`ax:<pid>:<object>`) met a focus wait at about 26 minutes |
| The screen saver | It started within four to five idle minutes (the device's own setting) and twice took the front: the reported focus was then one full-screen element of another process, an arrow did not end it, Home did; the last round found it again, and `remote sleep` from it ended `asleep`, `verified: true` |
| Afterwards | `remotectl dumpstate`: the device's connection `connected (connectable)`, not stale |

So the tool's own pairing holds a half-hour session of presses, focus reports and waits with no fault, and a screen saver shows in a focus report as a full-screen element with no label.

## `remote sleep` on an Apple TV in Spanish

**2026-11-24, about 17:30**, the Apple TV 4K (tvOS 27.2), on the human owner's word: the device's language changed to Spanish and back, all by the tool over its own pairing.

| Step | Observed |
| --- | --- |
| Settings › General › Apple TV Languages | `devicectl device settings` has no language subcommand. Selecting Español in the list changed nothing; Edit, then the row's reorder handle (`Reorder Español, Spanish`), select, two `remote up`, select, and Done pressed by its label put Español first, and the interface was in Spanish ("Idiomas del Apple TV") |
| `remote home`, `remote sleep` | `lock`, `power-off`, `status: asleep`, `verified: true`, 16 s: Power Off is pressed by its identifier, which does not change with the language |
| Back to English | `wake`; in Spanish the same way (`Editar`, `Reordenar Español`, `OK` by label); the list again English, English (US), Español, the interface in English; `remote sleep` |

What the run taught about driving such a screen:

- The tree lists Settings' rows bottom to top; the screen has About at the top. Read the direction from a screenshot or from `--report-focus`, not from node order.
- Labels can hold a non-breaking space (`Apple\u00a0TV Languages`): compare them as the tool's `--match contains` does, not byte for byte in a script.
- `press --label` refused `Apple TV Languages` (no match in the bounded snapshot) where arrows with `--report-focus` and a select reached it.
- In edit mode a press can land the focus on a row's trash button: every select there was preceded by a focus report, and Done and OK were pressed by label, which moves no focus.
- A reorder sometimes moved a row one place for two arrows, or none: look after each drop.

## The tool's host removed on the Apple TV, and paired again

**2026-11-24, about 17:00**, the Apple TV 4K (tvOS 27.2), the human owner at the television.

| Step | Observed |
| --- | --- |
| `tree` before | On the tool's own pairing (`ownTunnelLink: paired`) |
| The human owner removed the host `manzanero` in Settings › Remotes and Devices › Remote App and Devices | |
| `tree` | Refused, exit 1, nothing sent: "An Apple TV's accessibility commands run only on the tool's own tunnel, and it was not available: The device no longer knows the tool's pairing; pair again with manzanero pair. No tunnel was opened." No route over Apple's tunnel was tried. The message first said `serviceDirectory=opened`, although no connection had been made, and doubled a full stop; both fixed the same day (`serviceDirectory=none`) |
| `wait --label Settings` | Refused the same way |
| `devices` | Still listed the Apple TV as `paired`: it reads this Mac's identity, not the device's list |
| `pair --pin-file`, the Remote App and Devices screen still open | The television showed a PIN; the human owner wrote it to the file; `status: paired`, with this Mac's existing identity: no `--forget` was needed |
| `tree` | On the new pairing (`ownTunnelLink: paired`, `serviceDirectory: own-tunnel`) |

## Scrub on a simulator and on the Apple TV 4K

**2026-11-24.** `scrub --to` against the tvOS probe's silent video (`-ProbeVideo YES`, Apple's player), on `manzanero-research-tv-4k` (tvOS 27.2) and on the Apple TV 4K (tvOS 27.2, the tool's own pairing).

| Where, goal | Observed |
| --- | --- |
| Simulator, first build, 5:00 | 12 swipes moved nothing but playback: the controls were showing after the launch while the video played. Fixed: two readings 1.5 s apart tell playing from paused |
| Simulator, then 5:00 from 0:36 paused | Reached 297 s in 17 s: 10 swipes, each full 0.6 s swipe about 30 s of preview |
| Simulator, one paused swipe at full travel | 0.6 s: +30 s; 0.2 s: +71 s; 0.1 s: +132 s. The speed became a second knob |
| Simulator, 9:00, 40 %, 2:00 (playing, controls hidden), 3:00 and 1:00 back to back | Reached 535, 243, 117, 176 and 65 s, in 8 to 17 s; one earlier run right after another failed once and was not reproduced in three tries |
| Apple TV, 7:30 from 0:09 | Reached 449 s in 65 s: play-pause, then swipes of 0.6, 0.3, 0.2 and 0.1 s; one 0.1 s swipe moved nothing |
| Apple TV, 1:00 from 7:36, first loop | Not reached: 71 s after 11 swipes; 0.1 s swipes moved the preview 27, 209 and 0 s, swinging around the target. Fixed: slower swipes near the end and after an overshoot |
| Apple TV, 50 % | Reached 296 s in 41 s |
| Apple TV after the fix: 1:00, 8:30, 2:15 | Reached 60, 509 and 137 s, in 46, 65 and 51 s |
| Apple TV, a third-party streaming app, a 1311-second episode under FairPlay, on the human owner's word: 15:00, 5:00, 90 % | Reached 900, 298 and 1183 s (target 1181), in 52, 63 and 57 s, each after pausing the playing video itself; the picture was black to every capture and the times came from the player's controls |

Before that run, ten minutes after a `remote sleep`, `wake` failed: its screenshot was refused with CoreDevice error 25004 ("The screen capture operation failed"), not the 25005 of a zero-sized display that marks sleep, so it pressed nothing, and `readiness` said `sleepStateUnknown`. One `remote home` woke the device, and the next screenshot was black once before the Home Screen came. The active profile could not be read from the app's tree (its avatar is labelled generically); when the profile screen's countdown ran out, the app most likely took the one used last.

## FairPlay video on the Apple TV 4K

**2026-11-24, morning**, in a third-party streaming app with FairPlay-protected video and a series, both chosen by the human owner; the episodes played with sound, which the human owner had asked for, and were paused after each capture.

| Step | Observed |
| --- | --- |
| `wake`, `launch` | Awake (`hidWaits: 0`); the app's profile screen, with a countdown |
| `press --label <profile>` | The app's home page followed |
| `press --label <first episode's tile>` | Refused before sending (`live-attributes`): the tile was below the screen. `scroll --label` on it: `postcondition-failed`, this app's rows move by focus only. Moving the focus with `remote up`/`down` and reading the tile's frame from a fresh tree after each press, then a screenshot showing the tile focused, then `remote select` |
| `remote --report-focus` in this app | The focused node had no label or identifier, only a frame: the receipt can only be as good as the app's accessibility |
| `remote select` on the episode page's E1 | The pilot had been watched almost to the end: the app showed its "next episode" screen and counted down into E2 |
| `screenshot` while E2 played | Entirely black, `blankImage: true`, `playerOnScreen: true` with the player note |
| `frames --count 2` while it played | Both black, `blankFrames: 2` |
| `press --label <the app's start button>`, then the same captures | Screenshot black with `playerOnScreen: true`; `frames` both black |
| `remote play-pause`, `tree` | `AXElapsedTime` `00:18`; `Media Controls` "Tiempo transcurrido: 18 segundos, Tiempo restante: 21 minutos, 33 segundos" (in the device's language: read the position from `AXElapsedTime`) |
| `screenshot` while paused | The player's controls (title, bar, 00:18, "Información") drawn over a black video area; `blankImage: false` |
| `frames` while paused, one and then three half a second apart | Each a single flat dark green (RGB 1, 94, 1), not the controls |
| `remote sleep` | `asleep` |

So FairPlay video, unlike a layer that prevents capture, is left out of the stream as well as of screenshots: black while playing, a flat green picture while paused. The screenshot leaves out the video alone and keeps the interface drawn over it. The black-picture notes were changed the same day to say so, and `frames` counts flat pictures of any colour as `uniform`.

## Apple TV session of 2026-11-24: wake, the focus, a protected picture and seeking

**2026-11-24, morning**, the Apple TV 4K (`AppleTV14,1`, tvOS 27.2), on the tool's own pairing (`ownTunnel: paired`), on the human owner's word to go on with the Apple TV checks; the room kept quiet (the probe's movies have no sound track, its player is muted, and no recording took sound).

| Step | Observed |
| --- | --- |
| `readiness` on the sleeping device | `asleep: true`, with the advice to wake it |
| `wake` | `operation: wake`, Home pressed once, `status: awake`, `verified: true`, `hidWaits: 0`, 13 s; then `readiness` `asleep: false`; a screenshot showed the Home Screen |
| `remote right --report-focus` on the Home Screen | `focus.label` `JustWatchTV`, `identifier` `AppCell`; the screenshot afterwards showed JustWatchTV focused |
| `build-run` of the tvOS probe | Built, installed and launched |
| `-ProbeVideoProtected YES`: the tree | `probe.tv.video.protected` `preventsCapture`, `probe.tv.video.time` advancing (0.0, then 5.0) |
| `screenshot` over it | Entirely black, the readouts outside the protected layer too; `blankImage: true`, the Apple TV `blankNote`, `playerOnScreen: false` (it is not Apple's player view, as expected) |
| `frames --count 3` and a 5-second `record --backend coredevice` over it | The picture whole in every frame and in the movie (00:22.8 and 00:27.2 with the readouts), `blankFrames: 0`: the device's video stream does not honour `preventsCapture`, where its screenshot does |
| `-ProbeVideo YES` (Apple's player), one `remote right` while playing | 13.5 s, then 29.5 s six seconds later: a 10-second skip |
| One `remote left` while playing | 42.0 s, then 38.0 s five seconds later: a 10-second skip back |
| `remote play-pause`, `remote swipe-right --travel 0.8 --seconds 0.6`, `remote select` | Paused at 45.9 s; the swipe moved `Media Controls` to 1:10 with the video still at 45.9; the select resumed at about 73 s |
| `remote right --hold 3` while playing, then `remote play-pause` | Scanning (rate 0, the bar at 2:16, the picture at 90.5 s); the play-pause resumed at 155.5 s |
| `remote sleep` | `lock`, `power-off`, `status: asleep`; `readiness` `asleep: true` |

So the screenshot's black is the device's screenshot alone: the stream `record` and `frames` read shows what a layer that prevents capture hides. FairPlay video is a separate mechanism and was not tried. Seeking on the device is as on the simulator.

## A protected layer on a simulator

**2026-11-24**, `manzanero-research-tv-4k` (Apple TV 4K (4th generation), tvOS 27.2), the tvOS probe launched with `-ProbeVideoProtected YES` ([protected video](../internals/probe-app.md#a-protected-video)): the probe's silent movie in an `AVSampleBufferDisplayLayer` with `preventsCapture` on, read back from the tree as `probe.tv.video.protected` = `preventsCapture`.

| Capture | Observed |
| --- | --- |
| `screenshot` | The protected picture whole (00:00.5 and its bar), with the readouts below it |
| `tree` | `probe.tv.video.time` 12.5, advancing |
| `record` of 3 s, its middle frame read with AVFoundation | The protected picture whole (03:34.8, the readout at 215.0 s) |

So a simulator does not honour `preventsCapture` in its screenshots or its recordings, and a black capture of protected content cannot be produced on one. A simulator plays no FairPlay video either.

## Seeking in Apple's player on a simulator

**2026-11-23**, `manzanero-research-tv-4k` (tvOS 27.2), the tvOS probe's [silent video](../internals/probe-app.md#a-silent-video) in `AVPlayerViewController`. The position was read from the probe's readout, the transport bar's `Media Controls` value and screenshots.

| Step | Observed |
| --- | --- |
| Playing, controls hidden: `tree` | 15 nodes, none labelled but the probe's readout; the player shows in the class names (native attribute 5003): `_AVPlayerViewControllerContainerView`, `_AVFocusContainerView`, `__AVPlayerLayerView` |
| `remote play-pause`, then `tree` | 43 nodes: the transport bar (`AVNowPlayingTransportBar`) with `Media Controls` (value "17 seconds elapsed, 9 minutes, 43 seconds remaining"), `Scrub Needle`, `Elapsed Time Scrubbing Marker`, `AXElapsedTime` `00:17`, `AXRemainingTime` `-09:43`, `Reverse Scanning Speed`, `Forward Scanning Speed`, `AVAudibleSettings` |
| Paused: `remote swipe-right --travel 0.8 --seconds 0.6` | The picture stayed at 00:17.2; the bar's marker moved to 00:42 with a preview thumbnail. `Media Controls` said 42 seconds; the video had not moved |
| `remote select` | Playback resumed at 43.0 s: the select committed the scrub |
| Playing: `remote right --hold 3` | Fast-forward scanning (the ⏩ icon): the picture held at 48.8 while the marker ran on, 1:16 then 1:49; rate 0 |
| `remote play-pause` | Scanning ended and playback resumed at 156.0 s |
| Paused: `set-value --id "Media Controls" 300` | Refused before sending: "target enabled/visible state is unavailable, changed or unsuitable", stage `live-attributes` |

Later the same evening, on the same simulator, the video playing, the position read from the probe's readout before and after each press:

| Step | Observed |
| --- | --- |
| `remote right` | 16.0 s, then 27.0 s about a second later: a skip of 10 s forward |
| `remote left` | 32.0 s, then 23.0 s about two seconds later: a skip of 10 s back |

So a swipe while paused moves only a preview, which a select commits; a held arrow scans until play-pause; and one arrow press while playing skips 10 s, as a press on the second-generation remote's clickpad ring does. An agent that swiped while paused and saw the playhead stay put (2026-11-23, on the Apple TV 4K) may have been seeing the preview before a commit; whether the device behaves the same has not been run.

## Apple TV remote touch surface (not built)

Superseded on 2026-11-18: swipes are built on another request of the same daemon ([record](#apple-tv-simulator-power-off-held-keys-searches-in-four-directions-and-swipes), [guide](../guides/apple-tv.md#remote-touch-surface)). What follows is the first pass, as it was.

**2026-11-16**, `manzanero-research-tv`, raw XPC from a scratch copy of the research probe; no product code. `universalhidservice` refused `connect`, `report` and `supportedDevices` as unknown requests. The `universalhid` feature (`LegacyUniversalHIDServer`) answered `supportedDevices` (`appleTVRemote`, `digitizer`, `mouse`, three more) and, from its decoding errors, takes `connect {_0: {vendorID (Int), productID (Int), product, usages [{page, code} (UInt16)]}}` and `report {_0: UInt64, _1: Data}`. A `connect` with usages 12/1 and with 13/5 each activated a virtual service logged as `unknown(0x0)`, but the reply failed with `NSCocoaErrorDomain` 4866 ("in-place encode must encode to a dictionary at the top level") and the service was cancelled when the connection closed. No swipe was delivered; details and what is missing are in [other families](../guides/apple-tv.md#remote-touch-surface).

## A click at a point of the remote's touch surface on a simulator (2026-11-28)

`remote select --at <x> <y>` as first built ([guide](../guides/apple-tv.md#remote-touch-surface)), on `manzanero-research-tv-4k` (Apple TV 4K (3rd generation), tvOS 27.2, 24K150), booted for the run and shut down after it, with Xcode 27.2 (27B52) on macOS 27.2.1. No physical Apple TV received anything. The [tvOS probe](../internals/probe-app.md#where-on-the-touch-surface) was in front throughout, with the focus on Button A, read from a fresh tree before and after each click.

The tvOS probe had no readout of where on the surface anything happened, so it was given three that day: GameController's micro gamepad with absolute direction-pad values (`probe.tv.surface`), UIKit's indirect touches and presses seen by a watching recognizer on the window (`probe.tv.surface.touch`, `probe.tv.surface.events`), and both as they stood at each select (`probe.tv.surface.select`).

| Click | Receipt | Focus before → after | `probe.tv.last` | UIKit touch | GameController |
| --- | --- | --- | --- | --- | --- |
| 0.5, 0.5 (centre) | dispatched; contact 750 ms, release confirmed by the barrier | Button A → Button A | `select:a` | began and ended at 960,540 | nothing |
| 0.5, 0.05 (top) | the same, 754 ms | Button A → Button A | `select:a` | began and ended at 960,540 | nothing |
| 0.5, 0.95 (bottom) | the same, 753 ms | Button A → Button A | `select:a` | began and ended at 960,540 | nothing |
| 0.05, 0.5 (left) | the same, 750 ms | Button A → Button A | `select:a` | began and ended at 960,540 | nothing |
| 0.95, 0.5 (right) | the same, 751 ms | Button A → Button A | `select:a` | began and ended at 960,540 | nothing |

Each click arrived in the order it was sent, from the probe's log: the indirect touch began, a select press began about 0.44 s later (the 150 ms settle and the key connection's setup), the press ended, the button's action recorded `select:a`, and the touch ended about 0.5 s after the press (the key connection's barrier and drain, then the stream's end). Every press was a `select`; no arrow press was synthesized from an edge, and the focus did not move. `backboardd`'s log showed the touch-pad service created for the call ("Found a new touchpad", usage page 0xD, usage 0x5, `eventSource: externalAccessory`) and its digitizer events delivered to the probe as keyboard focus, then pointer and game-controller events.

What the probe could not see: where on the surface the contact was. UIKit reports an indirect touch from the middle of the screen, whatever its place on the surface, and only its movement after that: a `remote swipe-right` in the same session began at 960,540 and ended at 1920,540, and moved the focus from Button A to Button C. GameController's one controller in the app (category `MFi`, with a micro gamepad) reported no direction-pad change for any click or for the swipe. So on this simulator a click at a point reaches an app as a select with a touch down, and the point itself does not reach any reading the probe has: an app that tells an edge click from a centre click through GameController would see none of these as located. Whether a device's tvOS feeds the micro gamepad from the same touch-pad service is not known; no device was run.

Unit tests cover the sequence's order and timings, cancellation at each point, a failure after the contact is down, an unconfirmed release (which quarantines) and the physical route, which shares the code and has not been run on a device.

## Paths and taps on the remote's touch surface on a simulator (2026-11-28)

`remote gesture <sequence>` and `remote tap` as first built ([guide](../guides/apple-tv.md#remote-touch-surface)), on `manzanero-research-tv-4k` (Apple TV 4K (3rd generation), tvOS 27.2, 24K150), booted for the run and shut down after it, with Xcode 27.2 (27B52). No physical Apple TV received anything. The [tvOS probe](../internals/probe-app.md#where-on-the-touch-surface) was in front throughout and unchanged; the focus was read from a fresh tree before the first command and from each command's `--report-focus` after it. The probe's readout keeps only a touch's start and last place, so each path's shape was read from the probe's own log (category `surface`, one line per UIKit touch event, read with `simctl spawn <UUID> log show --info`). Every command was dispatched and exited 0, and the probe counted no press for any of them: no select.

Points are on the surface, 0...1 from its top-left corner; times are the frames' own; the movement is in the window's points, from the first event to the last.

| Sent | Reports | UIKit: start → end, events | Focus before → after |
| --- | --- | --- | --- |
| `tap` (centre, 80 ms) | 5 | began and ended at 960,540, 28 ms apart; no move | Button A → Button A |
| `tap --at 0 0` (top-left corner) | 5 | began and ended at 960,540, 66 ms apart; no move | Button A → Button A |
| right, 0.2,0.5 → 0.8,0.5 in 400 ms | 22 | 960,540 → 2112,540 (+1152, 0), 19 moves, y unchanged | Button A → row 1 (into the list) |
| down, 0.5,0.2 → 0.5,0.8 in 400 ms | 22 | 1546,93 → 1546,1245 (0, +1152), 19 moves | row 1 → row 5 |
| diagonal, 0.2,0.2 → 0.8,0.8 in 400 ms | 22 | 1544,413 → 2696,1565 (+1152, +1152), 20 moves, each step +57 or +58 on both axes | row 5 → row 5 |
| L, 0.2,0.2 → 0.7,0.2 at 300 ms → 0.7,0.8 at 600 ms | 32 | 1544,413 → 2504,413 (+960, x only, 15 moves), then → 2504,1565 (+1152, y only, 15 moves) | row 5 → row 9 |
| square, 0.3,0.3 → 0.7,0.3 → 0.7,0.7 → 0.3,0.7 → 0.3,0.3, 250 ms a side | 54 | 1546,687 → right +768 → down +768 → left −768 → up −768, ended at 1546,687, its start; 52 moves | row 9 → row 9 |
| right, 0.2 → 0.8 in 1500 ms (slow) | 77 | 1546,527 → 2698,527 (+1152), 75 moves over 1.50 s | row 9 → row 9 (the list's right edge) |
| right, 0.2 → 0.8 in 100 ms (fast) | 7 | 1546,527 → 2698,527 (+1152), 5 moves over 0.10 s | row 9 → row 9 |
| `remote swipe-right` (for comparison) | 22 | 1546,527 → 2506,527 (+960), 20 moves | row 9 → row 9 |
| down, 0.5,0.3 → 0.5,0.7 in 1500 ms (slow) | 77 | 1546,527 → 1546,1295 (+768), over 1.48 s | row 9 → row 11 |
| down, 0.5,0.3 → 0.5,0.7 in 100 ms (fast) | 7 | 1546,687 → 1546,1455 (+768), over 0.11 s | row 11 → row 14 |
| `remote swipe-down` (for comparison) | 22 | 1548,687 → 1548,1647 (+960) | row 14 → row 17 |
| up, 0.5,0.8 → 0.5,0.2 in 400 ms | 22 | 1548,687 → 1548,−465 (−1152) | row 17 → row 13 |
| left, 0.8,0.5 → 0.2,0.5 in 400 ms | 22 | 1550,367 → 398,367 (−1152) | row 13 → the text field (out of the list) |

What it shows:

- **The shape arrives whole.** Direction, extent and the order of the turns were what was sent: the L moved along x alone and then along y alone, the diagonal moved both at once, and the square went right, down, left and up and ended exactly at its start. Slow and fast versions of one path covered the same distance; only the number of events differed (75 against 5).
- **Extent maps at 1920 points per surface, on both axes.** A share s of the surface moved the touch s × 1920 points, sideways and vertically alike (0.6 → 1152, 0.5 → 960, 0.4 → 768): the surface is read as a square, although the screen is 1920 by 1080.
- **Where a touch starts is not the surface's point.** With the focus on Button A (centred at about 468,113) every touch began at 960,540, the screen's middle, as the click run had seen; once the focus was in the list, each began at the focused row's centre (row 1's at 1546,93, row 5's at 1544,413). Neither depends on where on the surface the contact went down: the two taps at the centre and at a corner both read 960,540.
- **The focus follows the movement, as with a swipe.** A path into the list from the buttons entered it; a vertical path moved the focus by rows, more for a longer or quicker one (0.4 of the surface: 2 rows in 1.5 s, 3 rows in 0.1 s; 0.6 in 0.4 s: 4 rows; the 0.5 swipe-down: 3 rows); a sideways path at the list's right edge moved nothing, and one to the left left the list for the text field. A diagonal and the closed square left the focus where it was; the L moved it by its vertical leg. A tap moved nothing.

Unit tests cover the schedule (first frame down, every frame's point, the points between them, the lift), a tap's schedule, the one-contact refusal, gesture's own limits, the dry-run plans, the parser, the MCP mapping, cancellation in the middle of a path, an unknown outcome that quarantines, the refusals on other families, the physical route (built on the swipes' call, not run on a device) and the swipes' unchanged bytes.

## The remote's taps, paths and located clicks on the Apple TV 4K, 2026-11-28

**2026-11-28, about 15:40 local time**, the Apple TV 4K (3rd generation, tvOS 27.2.1, on the network), Xcode 27.2 (27B52), macOS 27.2.1, on the human owner's word for the run. Accessibility went over the tool's own paired tunnel (`serviceDirectory: own-tunnel`, `ownTunnelLink: paired`). No audio was played and no volume key sent.

**Waking.** A screenshot was refused with CoreDevice error 25004, not the 25005 of a sleeping Apple TV. `wake` answered `status: awake` with `hidWaits: 0`, and the next screenshot showed the Home Screen. Nothing was pressed there: the current tvOS probe was installed and launched with `build-run` (scheme `ProbeTV`), and every input below was sent with the probe in front, read from a tree after each one.

| Sent | What the probe read | 
| --- | --- |
| `remote tap` | `dispatched`; one touch, "ended from 960,540 at 960,540"; no press |
| `remote tap --at 0.1 0.1` | The same: the touch began and ended at 960,540 |
| `remote gesture`, 0.2 to 0.8 across at mid-height in 300 ms | "ended from 960,540 at 2112,540", 1,152 points along x; `probe.tv.last` read `right` |
| `remote gesture`, 0.2 to 0.8 down at mid-width | "ended from 960,540 at 960,1692", 1,152 points along y; `probe.tv.last` read `down` |
| `remote gesture`, an L: 0.5 of the surface right, then 0.6 down | "ended from 960,540 at 1920,1692", 960 and 1,152 points; `probe.tv.last` read `right` |
| `remote select --at 0.5 0.5`, then at 0.5 0.05, 0.5 0.95, 0.05 0.5 and 0.95 0.5 | Each `dispatched`; each added one touch that began and ended at 960,540 and one `select` press; no direction from any edge; `probe.tv.surface` and `probe.tv.surface.select` stayed `none` (GameController reported nothing) |

So the device behaves as the simulator did. A path's direction and extent reach the app, at the same scale (a share of the surface is that share of 1,920 points on both axes), and a path moves the focus as a swipe does. A tap is a touch with no press. The point of the surface does not reach the app: every touch begins at mid-screen whatever point is sent, for a tap and for a located click alike, so `--at` changed nothing the probe can read. A closed path, a slow against a fast one and a diagonal were run on the simulator only.

Afterwards the probe was ended with `terminate` and `remote sleep` answered `status: asleep`, `verified: true`; a screenshot was then refused with 25005. `remotectl dumpstate` showed no stale connection. The probe stays installed on the Apple TV.

## The point options removed from the remote (2026-11-28)

After the three runs above, on the human owner's decision of the same day, `--at` was taken out of `remote select` and `remote tap` (and `at_x` and `at_y` out of MCP `press_remote`): on a simulator and on the Apple TV 4K the point never reached the app, so the option changed nothing an app can read. With it went the located click's sequence and the two bridge functions that fed its held contact to the remote's touch-pad service. Nothing was run on a device or a simulator for the removal; a caller who passes `--at` now gets the parser's unknown-option error.

What remains: `remote tap` touches the surface's centre and lifts (`--hold` for a resting finger), `remote select` is the plain select it always was, and `remote gesture` and the four swipes, whose movement does reach the app, are unchanged. The tvOS probe keeps its surface readouts (`probe.tv.surface`, `.touch`, `.select`, `.events`), which are how a gesture's movement is read.

## `launch --wait-front` on the Apple TV 4K with and without the tool's pairing, 2026-11-30

The Apple TV 4K (tvOS 27.2.1), by the human owner's word, with the tvOS probe (`com.lemambo.manzanero.probetv`) installed; the room kept quiet, only the silent probe launched. To make the tool unpaired without unpairing (which needs the television's PIN to undo and adds a host to the device's list), the tool's pairing identity for the device, a file under `~/Library/Application Support/manzanero/pairings/`, was renamed for the run and renamed back after it; nothing was sent to the device about it.

| Step | Observed |
| --- | --- |
| `launch com.lemambo.manzanero.probetv --wait-front` unpaired, the Apple TV asleep | `devicectl` refused the launch (CoreDevice error 10002; PineBoard's `PBProcessManager` denied the request), so no look was made; the launch fails before `--wait-front` applies |
| `wake` | `status: awake` (one Home press) |
| The same launch unpaired, awake | exit 1, `status: front-unknown`, `inFront: false`, one poll in 0.473 s; the probe was launched ("Launched application with com.lemambo.manzanero.probetv bundle identifier."); `reason`: the foreground application could not be read, an Apple TV's accessibility runs only on the tool's own tunnel, which was not available ("Apple's MobileDevice framework does not list the device; nothing was contacted"), Apple's tunnel is not used for an Apple TV, and pairing (`manzanero pair`, with the television's PIN) gives the route |
| The pairing file restored, the same launch | exit 0, `status: in-front`, `inFront: true` in 2.232 s |

## What wakes a sleeping Apple TV: a details read and an install, 2026-12-10

The Apple TV 4K (3rd generation, tvOS 27.2.1, 24K157), paired, over the network, about 23:00 local time; macOS 27.2.1, Xcode 27.3 (`devicectl` 699.4), manzanero built from `main`. The human owner watched the television and answered after each step; nothing played sound. Asked by another project's session, whose `devicectl device install app` woke two Apple TVs at every install although it never launches.

| Step, the Apple TV asleep | Observed |
| --- | --- |
| `xcrun devicectl list devices` (the Mac's own list) | Lists it `available (paired)`. Nothing came on |
| `xcrun devicectl device info details --device <UDID>` alone | Answered in about 2 s, `tunnelState: connected`. **The Apple TV and the television came on** |
| `remote sleep` | `status: asleep`, `verified: true`; the screen went dark |
| About 30 s later, `install <ProbeTV.app>` alone, no launch | "App installed" in about 3 s. **The Apple TV and the television came on** |
| `remote sleep` | `status: asleep`, `verified: true`, the Apple TV left as it was found |

What it shows: the wake comes with the Mac's request to the device, not with the install, since a details read that installs nothing woke it the same way; an install alone is taken, and it wakes the Apple TV, so no install route through CoreDevice leaves it asleep. Whether the install would also be taken with the device kept asleep cannot be told, since the request wakes it first. The sleep before the install was about half a minute long; a longer one was not tried. Not looked into: which request inside `devicectl` wakes it, and whether the television stays off with HDMI-CEC off on the Apple TV.

Afterwards, some minutes after the last `remote sleep` answered asleep, the human owner found the Apple TV awake; when it woke is not known. Nothing was sent to it by this run after that sleep, and the Mac's `CoreDeviceService` log showed no client request from any process between 23:06:16 and about 23:08. Two causes remain open: the last sleep did not hold (its check is a screenshot request, and a request wakes the device, although the first sleep held), or something outside this Mac's device service woke it.

## The Apple TV HD on tvOS 26.6.1: what runs on a device older than 27, 2026-12-13

Xcode 27.3 (27C47), macOS 27.2.1, manzanero built from `main`. The Apple TV HD (AppleTV5,3, tvOS 26.6.1, 23L781), on the network, used again for this check by the human owner's word of 2026-12-13, which sets aside for it the decision of 2026-11-18. The human owner watched the television. No sound was played and no volume key was sent.

**CoreDevice's capability list** (`devicectl list devices`, read with the device connected) names `UniversalHIDService`, `Universal HID Service Pool`, `HID Button`, `HID Keyboard`, `HID Scroll`, `Start Media Stream`, `View Device Screen`, `Launch Application` and the file and process capabilities, and lacks `Capture Screenshot` and `Get Display Information`, which the tvOS 27.3 Apple TV the Mac also lists has.

| Command | Result |
| --- | --- |
| `readiness` | connected, paired, developer disk image services available; `displayPower: unknown`, the display query failed |
| `details`, `apps`, `launch com.apple.TVSettings` | work |
| `battery`, `storage` | work: `no-battery`; capacity and free space read |
| `screenshot` | refused by CoreDevice: the device does not support "Capture Screenshot" (error 1001) |
| `frames` | refused before any stream: the tool asks for the display information first, and the device does not support "Get Display Information" (error 1001) |
| `remote home` | works: the television went to the Home Screen (the first press, sent to a sleeping device, showed nothing the human owner saw; the second did) |
| `remote right`, `remote left` (HID keyboard service) | work: the focus moved one item and back |
| `remote swipe-right`, `remote swipe-left` (a touch-pad service created through `UniversalHIDService`) | work: the focus moved one item and back |
| `logs --process PineBoard --process backboardd --seconds 12` over Apple's tunnel, before the pairing | nothing received (0 bytes) |
| `pair` | works, with Settings > Remotes and Devices open on the television (on tvOS 26 that screen lists the paired devices itself) and the PIN read out by the human owner; while it was open CoreDevice listed two devices with the television's name for a moment, so `pair` by name was refused and was run by identifier |
| `tree` on the tool's own tunnel | refused at `AX tree stage=display`: the same display information request; the accessibility service was not reached |

So on tvOS 26.6.1 every input route of the remote and every `devicectl` read tried work, and three commands stop at a capability the device lacks: `screenshot` at CoreDevice's own, `frames` and `tree` at the tool's request for the display information, which an Apple TV's tree uses only to take the display as 1920 points wide.

**Later the same day, with an assumed display.** With the tool changed so that a physical Apple TV whose display read is refused with that capability error is taken as one external display of 1920 x 1080 points (`AssumedDisplay`; receipts say `displayInformation: assumed`):

| Command | Result |
| --- | --- |
| `tree` on the tool's own paired tunnel | works: the screen saver's PineBoard tree (30 nodes), then after `remote home` the Home Screen's HeadBoard grid (47 and 39 nodes) with the focused cell marked |
| `press --label Settings` | accepted; Settings opened |
| `tree` and `wait` on Settings > Remotes and Devices > Remote App and Devices, the screen that lists the paired devices | refused twice each at `AX tree stage=start` / `AX wait stage=start`: "Accessibility socket deadline exceeded", on a new connection the second time; `last-crash --process axauditd` found no crash; after `remote home` the tree answered again |
| `tree` on Settings > Remotes and Devices | works (97 nodes, focus marked) |
| `wait --label Bluetooth` there | condition met at the first poll |
| `frames` | still refused at the display read: the stream names a display by its identifier, which only the device's own display read gives |

While Settings showed the screen that lists the paired devices, CoreDevice listed two devices with the television's name again, and a command naming the device by name was refused; by identifier it ran.

**On 2026-12-14, after three more changes** (frames and record on the assumed display with identifier 1; sleep read from the tree when the screenshot is refused with that capability error; a device named by name resolved to the one paired device with that name). Nobody was watching the television.

| Command | Result |
| --- | --- |
| `readiness`, `tree` by the device's name (`--device <name>`) | resolved and ran |
| `frames --count 1`, the device asleep | refused by Apple's pairing daemon: it "did not select the exact hardware endpoint within the bounded browse"; no stream requested |
| `tree` before any input | PineBoard frontmost (30 nodes), windows `PBWorkspaceHostingWindow`, `PBControlCenterWindow`, `PBScreenSaverWindow`, `PBRootSceneWindow`; no `PBHotBlackWindow`; whether the television was on, on its screen saver or asleep was not seen |
| `remote home`, then `tree` | the Home Screen's HeadBoard tree (39 nodes) |
| `frames --count 1` | refused by CoreDevice: "Remote control requires tvOS 27.0 or later on this device" (`com.apple.dt.CoreDeviceError 9021`), 0 packets |
| `remote sleep` | `sleepStateFrom: tree`; the power button pressed once, then `control-centre-not-seen`: Power Off was not found, nothing more pressed |
| `tree` right after | PineBoard frontmost (35 nodes) with `PBControlCenterWindow` and no labelled element under it; `processes` lists no `TVSystemUIService` |
| `logs --process HeadBoard --process backboardd --seconds 10` and `logs --process backboardd --seconds 8`, on the tool's own paired tunnel, with two focus moves sent meanwhile | the relay's `PidList` answered (the process was found), and the stream received 0 bytes both times |

So below tvOS 27 CoreDevice refuses the video stream outright, Control Centre has no element an accessibility press can find, and the log relay accepts a stream and sends nothing.

**Later on 2026-12-14: Control Centre and a held Home on the Apple TV HD.** Nobody was watching the television; each step was read back with a tree.

| Step | Result |
| --- | --- |
| `button lock` from the Home Screen, a tree at once | PineBoard frontmost with the Home Screen's scene (`PBApplicationSceneView`) visible and `PBControlCenterWindow` not visible: the power button did not open Control Centre |
| Settings opened at its top level (`launch --relaunch`), a tree | twelve rows (Developer, System, Network, Apps, Accessibility, Remotes and Devices, AirPlay and Apple Home, Notifications, Screen Saver, Video and Audio, Profiles and Accounts, General); no row to sleep |
| `remote home --hold 1.5` in a scratch build with the bridge's 0.4 s limit and the refusal lifted (reverted after the run, never committed) | exit 1 during the hold, "Input stopped after cancellation or transport failure", as on the Apple TV 4K on 2026-11-20; a tree right after showed Settings, with no Control Centre; the device was quarantined and cleared after the look |

A `remote home` sent just before the hold, with Settings in front, left Settings in front as well.

**A held Home through a consumer-control service, the Apple TV HD, 2026-12-14.** With `remote home --hold` on a device sent through a service created on the Universal HID service (`ADCPerformConsumerButtonHold`, `_ServiceID` 0x702, consumer page; 17-byte reports, a down report, the hold, an empty report). Nobody was watching the television; each step was read back with a tree.

| Step | Result |
| --- | --- |
| `remote home --hold 0.08` (consumer Menu, 0x40), Settings in front | exit 0; the next tree showed the Home Screen (HeadBoard): a press from the created service reaches the system |
| `remote home --hold 1.5` (0x40), Home Screen in front | exit 0, no transport failure; a tree at once: PineBoard frontmost, `PBControlCenterWindow` not visible |
| `MANZANERO_REMOTE_HOME_USAGE=0x223 remote home --hold 1.5` (AC Home), Home Screen in front | exit 0; a tree at once: the Home Screen app frontmost, no Control Centre window |

So a 1.5 s hold now goes through whole on a device, where the button service failed during it, and still no Control Centre opened. Not shown: what the television showed, whether Control Centre opened and closed before the tree, whether PineBoard ignores a long press from a service that is not the remote (its sender and remote-type checks), and what a longer hold does.

**The same day, the human owner watching.** `remote home` (short), then `remote home --hold 1.5` (0x40): Control Centre appeared. Another hold and a tree followed, and the human owner reported that something had closed Control Centre; the next hold opened it again, so each hold toggles it. With Control Centre on the screen, read with no input: the frontmost application was the Home Screen's (HeadBoard, 54 nodes); `tree --pid` of PineBoard (35 nodes) read `PBControlCenterWindow` as not visible with no labelled element under it, the visible chain ending at `PBApplicationSceneView`; the system processes listed were the same with Control Centre open and closed. So the trees of 2026-12-14 before this one were read with Control Centre closed by the hold just before, or with its buttons out of the tree as here.

**The same held Home on the Apple TV 4K (tvOS 27.2), 2026-12-14.** `remote home`, then a tree: the Home Screen (HeadBoard, 223 nodes; the display read answered, so nothing was assumed). Then `remote home --hold 1.5` through the consumer-control service (0x40): exit 0. `tree --pid` of `TVSystemUIService` (44 nodes, its PID taken from the parsed process list) then listed Control Centre visible: the pill and status bar (`com.apple.TVSystemUIService.status.controlCenter`, `.clock`, `.homeKit`, `.currentUser`) and the buttons `sleep`, `wifi` (selected), `dnd`, `airplay`, `sleep-timer`, `game-controllers`, `ax`, `restrictions`, `search`. Nothing in it was pressed. So the held Home opens Control Centre on tvOS 27 as on 26, and on 27 its buttons are in the system UI process's tree, where `remote sleep` presses `sleep`.

**Power Off reached by the remote on the Apple TV HD, 2026-12-14, the human owner watching.** From the Home Screen (checked by a tree): `remote home --hold 1.5` (Control Centre opened), `remote down`, then a tree: PineBoard frontmost (35 nodes), `PBControlCenterWindow` not visible, nothing focused or labelled; then `remote select`. The television went off, seen by the human owner, and the next tree had PineBoard frontmost (43 nodes) with `PBHotBlackWindow` among its windows. So on tvOS 26.6.1 one `down` from Control Centre's opening focus reaches Power Off, and `PBHotBlackWindow` is the sign of sleep on a device as on a simulator.

**Control Centre's tree on tvOS 26.6.1.** `TVSystemUIService` does run on the Apple TV HD (the check of earlier that day read the process list wrongly). With Control Centre opened by the held Home, `tree --pid` of it (51 nodes) listed the pill (`com.apple.TVSSMenuBarViewController.pillView`), the status items with identifiers (`com.apple.status.controlCenterItem`, `com.apple.status.clockItem`, `com.apple.TVSystemUIService.currentUser.item`, `com.apple.TVSystemUIService.homekit.item`) and the grid's items by label only, with no identifier: Power Off (a static text), Wi-Fi with the network's name (selected), Do Not Disturb, Audio, Sleep Timer, Game Controllers, Accessibility, Restrictions, Search. On tvOS 27.2 the same grid has identifiers (`sleep`, `wifi`, …). So on tvOS 26 Power Off can be found only by its localised label or its place, not by the identifier `remote sleep` presses.

**`remote sleep` and `remote wake` on the Apple TV HD, 2026-12-14.** With Power Off chosen by place built in: from an awake screen (PineBoard frontmost, no `PBHotBlackWindow`), `remote sleep` exit 0, `status: asleep`, `pressed: [home-hold, power-off]`, `controlCentreOpenedBy: home-hold`, `powerOffChosenBy: place`, `sleepStateFrom: tree`, on the tool's own tunnel. Fifteen seconds later `remote wake` exit 0, `status: awake`, `pressed: [home]`, `sleepStateFrom: tree`; the next tree had the Home Screen (HeadBoard) in front with no `PBHotBlackWindow`.

**The Apple TV HD run again, 2026-12-14, after tvOS 26 became best-effort support.** Same results as on 2026-12-13 for what ran then: `readiness`, `battery` (`no-battery`), `storage`, `apps`, `launch` of Settings, `remote home`, `right`, `left`, `swipe-right`, `swipe-left`, `tree` (Settings, 180 nodes, own tunnel), `press --label Settings` from the Home Screen and `wait --label General` all exit 0; `screenshot` refused (CoreDevice 1001), `frames` and `record --backend coredevice` refused (9021), `logs --process PineBoard` for 5 s on the own tunnel 0 entries. `remote sleep` then `remote wake` 15 s later: `asleep` (`home-hold`, Power Off by place) and `awake`, both read from the tree. Found on the way, on every device: `record` with its default `devicectl` backend fails, because Xcode 27.3's `devicectl device capture` has the subcommand `screenrecording`, not `screen-record` ("Unknown option '--device'").

After the fix (`screenrecording`), `record tmp/<file>.mp4 2` on the Apple TV HD reached the device and was refused by it: "The screen capture operation failed" (CoreDevice 25004), where before `devicectl` refused the arguments.
