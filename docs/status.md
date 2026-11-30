# Status at a glance

One table of what works where, for a reader who wants the answer before the detail, with the limits that matter under it. [Verification](verification/readme.md) has the evidence: when the two disagree, verification is right and this page is stale. The [roadmap](roadmap.md) lists what has been achieved, by area, and what is pending, and which release carries a change is in the release notes on [GitHub](https://github.com/kikeenrique/manzanero/releases).

The tool runs on an Apple silicon Mac with macOS 26.6 or later and Xcode 27 or later.

## How to read it

| Word | Meaning |
| --- | --- |
| **works** | Built, and seen working on that kind of device |
| **partly** | Works with a limit that matters; the cell says which |
| **refused** | The tool refuses it there on purpose, with a reason |
| **fails** | Built, tried there, and wrong |
| **not built** | No command does it |
| **not run** | Built, never tried there |
| — | Does not apply |

"Device" is real hardware and "simulator" is Xcode's simulator. The hardware used so far is one iPhone 13 mini (iOS 27.2.1), and inside the probe one iPhone 17 Pro Max (iOS 27.2.1), one Apple TV 4K (tvOS 27.2), and, inside the project's probes only, one iPad mini (6th generation) and one Apple Watch Ultra (watchOS 27.2.1). One iPhone Duo (iOS 27.2.1) ran on the night of 2026-11-25, inside the probe only, folded and unfolded: its column below.

## Commands by platform

| Commands | iPhone, device | iPhone and iPad, simulator | Apple TV, device | Apple TV, simulator | Apple Watch, simulator | Apple Watch, device | iPhone Duo, simulator | iPhone Duo, device |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| **Find and check**: `devices`, `details`, `readiness`, `processes`, `doctor`, `boot`, `shutdown`, `create-simulator` (simulators), `reboot` (devices and simulators) | works | works | works | works | works | works (`details`, `readiness`) | works | works (`details`, `readiness`), folded and unfolded |
| **Battery and storage**: `battery`, `storage`, `diagnostics battery` | works: `battery`'s level and charging state (an iPhone on its cable, an iPad over the network), `storage`'s capacity and free space, `diagnostics battery`'s cycle count, capacities, voltage and current (no temperature returned); over the network they are refused once the Mac's connection to the device has lapsed, until a `readiness` brings it up | refused: a simulator has no battery, lockdown values or diagnostics relay | works: `battery` and `diagnostics battery` answer that the device has no battery, `storage` reads its capacity and free space | refused | refused | works over the network, read in a `batch` right after a launch of the probe (2026-11-30) | refused | not run |
| **Web pages**: `web pages`, `web read` | refused: the device route is not built | works on an iPhone simulator: Safari and the probe's web view listed and read (title, address, ready state, visible text); iPad not run | refused | not run | not run | refused | not run | refused |
| **Touch**: `tap`, `double-tap`, `long-press`, `swipe`, `pinch`, `multi-tap`, `multi-drag`, `gesture` | works, one to five contacts; `tap` in landscape too; a contact held across `batch` steps (`hold`, `release`) | works; on an iPad four moving contacts are cancelled by iPadOS, even with its gesture settings off | refused: no touch screen | refused: no touch screen | works (contacts beyond one not countable) | works (`tap`, in the probe) | works | works on both displays, one to five contacts, landscape too; a fold during a touch is said in its receipt |
| **Accessibility, what a tap would reach**: `hit` | works on the iPhone 13 mini, in portrait and landscape, over the probe; where no element is (the status bar, the home indicator's strip) it answers no element and names the enclosing container | works on an iPhone simulator, in portrait and landscape; iPad not run | refused: no pointer | refused: no pointer | not run | not run | not run | not run |
| **Gestures by element**: `long-press`, `double-tap`, `multi-tap`, `swipe`, `drag` with a selector instead of coordinates | works on the iPhone 13 mini, in portrait and landscape, against the probe's touch screen | works on an iPhone simulator, in portrait and landscape, with `press`'s guards; iPad not run | refused | refused | refused | refused | not run | not run |
| **Buttons and keys**: `button`, `key`, `wake` | works | works; `wake` refused | works (`key`, `button home`, `button lock`) | works | partly: `home`, `side` and the Ultra's `action` work, `lock` does nothing, `key` refused | works (`side` opens Control Centre, `action` runs its assigned action) | works; `wake` refused | works (`key`, `button lock`; `wake` turns the display on and stops at the lock screen, which needs the passcode) |
| **Text**: `type`, `detect-layout`, `paste`, `set-value`, `fill` | works, a SwiftUI field's `set-value` too, `fill` by either route, `fill --keys` in a web input; secret text from a file or standard input (`--text-file`) into UIKit and SwiftUI secure fields; the keyboard type (ANSI, ISO, JIS) named with `--keyboard-type` or found by `detect-layout` | works, a SwiftUI field's `set-value` too, `fill` by either route; the simulator applies ISO only; `paste` refused | works (`type`, `set-value`); `fill` not run | works; `fill` not run | partly: `type` taps the on-screen keyboard in any keyboard language (ASCII letters, digits, the numbers and symbols pages; no accents); `detect-layout` and `fill` refused; `set-value` does not reach the app | works: `type` by the on-screen keys; the keyboard's autocorrection applies; `fill` refused | works; `paste` refused; `fill` not run | works (`type`, `detect-layout`, `set-value`, `paste` after the app's one-time paste prompt); `fill` not run |
| **Apple TV remote**: `remote`, `scrub` | — | — | works: all eight buttons, held keys, swipes (0.4 s by default), `sleep` and `wake`, `scrub` in Apple's player; a held Home is refused; `remote gesture` (a path's direction and extent reach the app and move the focus) and `remote tap`; the point of the surface does not reach the app | works, with holds, swipes and `scrub`; `remote gesture` paths arrive with their shape and move the focus as swipes do, `remote tap` touches with no click; `sleep` and `wake` refused | — | — | — | — |
| **Watch crown**: `crown` | — | — | — | — | works | works, as on a simulator | — | — |
| **Fold**: `fold`, `unfold`, `hinge`, `displays` | — | — | — | — | — | — | works | — (folded by hand; every command follows the display the interface is on) |
| **Accessibility, read**: `tree`, `wait` | works, portrait and landscape; waits up to ten minutes, `--until present` too | works | works, see the routes below | works | works | works, over Apple's tunnel | partly: Home Screen tree is empty | works on both displays, portrait and landscape; a fold stops a `wait` |
| **Accessibility, act**: `press`, `scroll`, `set-value` | works, portrait and landscape; web pages in Chrome, Safari and an app's own web view, frames and `scroll` included (`set-value` does not change a web input); Control Centre by identifier; `press --tap-if-hidden` in portrait and both landscapes | works; a Safari page or an app's web view by `--pid <page>`; `press --tap-if-hidden`; an app in a window on an iPad | works, see the routes below | works | works | works (`press`, `scroll`) | works, a letterboxed app and Settings' two columns too | works |
| **Sliders**: `slider` | works: a SwiftUI slider, by dragging, in one or two drags | works (iPhone): a SwiftUI slider and a stepped Settings slider, by dragging | refused: no touch screen | refused: no touch screen | not run | not run | not run | not run |
| **Accessibility, search a long list**: `scroll --search` | works in four directions; downward in landscape too; rows that share no edge too. Upward takes four times the steps of downward through a table | works in four directions (iPhone, iPad), rows that share no edge too | works in four directions | works in four directions | works, up and down (Series 12 and Ultra) | works | works in four directions | works, up and down |
| **Pictures**: `screenshot`, `screen`, `ocr` | works | works | works | works | works | works (`screenshot`, upright) | works, with `--display` | works on both displays (`screenshot`, `screen`) |
| **Video**: `record`, `frames` | works with `--backend coredevice`, with sound by `--audio`, in step and to the end; open-ended too (until SIGINT or SIGTERM, at most 300 s); both recover across a pulled cable, `record` with its sound in step too since 2026-11-22; landscape pictures are turned upright, as screenshots are (since 2026-11-25); an interrupt stops the device's stream and keeps the movie so far; another viewer ends a recording (`stopCause: another-viewer`); 1000 frames in one run; `frames --stdout` into a reader, and a reader that closes ends the run and the stream; the default backend fails on this phone | `record` works, open-ended too (until SIGINT or SIGTERM, at most 300 s); an interrupt keeps the movie; `frames` is for devices | works since 2026-11-20, with sound by `--audio` (three quiet minutes on 2026-11-22; recovery with sound not run here); a still screen sends no picture after five seconds, which no longer restarts a recording | `record` works | `record` works | works since 2026-11-25 (the watch sends H.264); pictures upright since 2026-11-25, turned by the display's orientation as the screenshot is | works, with `--display` | works; folded upright at full size, the inner display upright since 2026-11-25, at about half resolution as the device sends it |
| **Apps**: `apps`, `launch`, `terminate`, `install`, `uninstall`, `open-url` | works | works | works | works | works (Ultra) | works (`install` by `build-run`, `launch`, `uninstall`) | works | works (`apps`, `launch`, `terminate`, `open-url`, an install by `build-run`) |
| **Files, reports and profiles**: `files`, `reports`, `profile` (devices) | works | — | works | — | — | works | — | works (`files`, `reports list`) |
| **Settings**: `rotate`, `settings`, `location`, `status-bar`, `clipboard` (read, and write with `--set` or `--text-file`) | works; `clipboard --set` and `--text-file` write text that `clipboard` reads back and Command-V pastes after the app's paste prompt; `status-bar` refused; `settings --hardware-keyboard` hides the software keyboard while held, in the foreground with `--hardware-keyboard-seconds` or between `batch` steps (iPhone and iPad) | works (iPhone, 2026-11-21); `clipboard --set` writes text that `clipboard` reads back and the keyboard's suggestion bar offers to paste (2026-11-30); `settings --hardware-keyboard` hides the software keyboard (iPhone, 2026-11-26; iPad, 2026-11-27, with the floating and split keyboards, in landscape and in a window too) | not run | not run | not run | refused: the watch lacks the appearance capability `settings` reads | not run | works (`settings` read) |
| **Build and run**: `build-run` | works | works | works | not run | not run | works | not run | works |
| **App output**: `console`, `last-crash`, `logs` | works | works | works (`logs` on the paired tunnel) | not run | works | partly: `console` and `last-crash` work; `logs` works with Apple's watchOS logging profile installed (three days at a time), and receives nothing without it | works | works (`console`, `logs`); `last-crash` not run beyond its listing |
| **A person's step**: `handoff` | works | works | works | works | works (`--until`) | works (`--until`) | works (`--until`) | works (`--until`) |
| **Several commands at once**: `batch` | works, `hold` and `release` too | works, touch steps too, `hold` and `release` too (iPhone, 2026-11-23) | works | works | works | works | works | works, `hold` and `release` too |
| **From an AI agent**: `mcp` | works | works | works | works | not run | works | works | works |

Not in the table: `doctor`, `keyboard-layouts`, `ocr` and `decode-ax-archive` contact no device; `clear-quarantine` changes only the Mac's mark; `media-status` reads a device's media support (run on the phone and the Apple TV); `pair` is an Apple TV's ([the routes](#the-routes)).

An iPad mini (6th generation) ran on 2026-11-24 inside the probe app only (its owner's privacy rule): `tree` and `press` in both orientations after a fix for its landscape-native panel, the whole touch plan, `type` and `set-value`, `rotate` and a recording; iPadOS cancels a four-path `multi-drag` there as on simulators. On 2026-11-28, again inside the probe: `settings --hardware-keyboard` held in a batch and to a deadline, `launch --wait-front`, and `battery`, `storage` and `diagnostics battery`, which answer over the network only while the Mac holds a connection to the iPad (a `readiness` first brings it up). On 2026-11-29: the refusals on a windowed app, the hardware keyboard with the keyboard floating, and the four-contact drags. The Apple Watch column is that night's run and the next one's, inside the watchOS probe, with `battery`, `storage` and `diagnostics battery` added on 2026-11-30; that watch offers keys, not handwriting, when a field is pressed.

## The routes

A route is the way a command reaches the device. Most commands have one. Accessibility on a device has three, which is where the recent work has been.

| What | Route | Used for | State |
| --- | --- | --- | --- |
| Apps, files, reports, details, screenshots | Apple's own tools, `devicectl` for devices and `simctl` for simulators | Every platform | Settled |
| Touch, buttons, keys, the remote | Apple's input services, called in process | Devices and simulators | Settled |
| Video | Apple's media stream, decoded in process | Devices | Works on the phone and, since 2026-11-20, on the Apple TV, and since 2026-11-25 on the Apple Watch (H.264) and the iPhone Duo; a recording with sound restarts after a lost stream since 2026-11-22, seen on the phone and the Apple TV |
| Logs | The device's log relay, on the tool's own tunnel or Apple's | `logs` on a device | Works on the phone since 2026-11-20, on both tunnels, on the Apple TV on its paired tunnel since 2026-11-21, and on the Apple Watch with Apple's logging profile installed (2026-11-25) |
| Accessibility, route 1: **the tool's own tunnel** | A tunnel the tool opens itself, through the Mac's `usbmuxd` | A device `manzanero devices` shows as `ownTunnel: cable`, `network` or `paired`: the iPhone and iPads; and an Apple TV after `manzanero pair`, which pairs the tool itself with it (PIN on the television) | The default since 2026-11-19. Works on the iPhone and, since 2026-11-20, on the Apple TV, with no side effect on the Mac; the Apple TV's pairing still held two days on (2026-11-22). Left: after a restart of the device |
| Accessibility, route 2: **Apple's tunnel** | The tunnel macOS keeps, plus a second connection of the tool's own to the device's list of services | The fallback on an iPhone or iPad; never for an Apple TV since 2026-11-21, by the human owner's decision (an Apple TV's accessibility needs `manzanero pair`) | Works. Side effect: the device resets the Mac's own connection to it, and now and then that connection does not come back until it is replaced |
| Accessibility, route 3: **the Inspector's way** | Through the Mac's `remoted`, as Apple's Accessibility Inspector does | `press` on the Apple TV, after the tool's own tunnel; nothing comes after it | Works with no side effect and without moving the focus. Rows inside lists, a full tree, `scroll` and `set-value` have no way there: on an Apple TV they need route 1 and are refused without it |
| Accessibility on a simulator | Apple's simulator framework | Every simulator | Settled |

A result says which accessibility route a command took: `serviceDirectory: own-tunnel` is route 1, `opened`, `reused-port` or `reused-saved-port` are route 2, and `route: inspector` is route 3. A press on an Apple TV that passed a route by says why: `ownTunnelUnavailable` for route 1 and `inspectorUnavailable` for route 3.

## What is open

The roadmap's [pending](roadmap.md#pending) part is the list. In short: three decisions of the human owner's (when to push and release, whether and when `mirror` is built, whether a physical iPad's window is to be placed and not only refused); a few small things not yet run or measured; two open questions about iPadOS (what cancels four contacts, and which app a device takes as in front when windows are open); the [runs owed](roadmap.md#hardware-runs-owed) on other devices when the human owner names one; one item waiting for something outside the repository (the next iOS runtime for the Duo simulator's Home Screen); and what is [not built](roadmap.md#not-built): `mirror`, `views`, parked on the branch `research/views`, and accented letters on an Apple Watch.

A release is one command, `mise run release <version>`, whenever the human owner chooses; its binaries are signed with the Developer ID and notarized on the human owner's Mac ([releasing](contributing/releasing.md#publish-a-release)).

## Limits that matter

What a command does not do, or does with a caveat, wherever it runs. The guides have the detail.

Finding and preparing:

- The physical inventory may include simulators. `readiness` reports the display and the passcode state; it does not verify UI Automation or that the interface is unlocked now.
- `wake` on a phone with a passcode stops at the lock screen (`awake-locked`) without pressing Home. Input is gated on the display being on, not on the lock: an awake lock screen takes input, and the receipt says so (`passcodeRequired`, `lockNote`).
- Any command can switch a sleeping Apple TV and its television on.

Input and text:

- A receipt says what was sent, not what the interface did. After an input with an unknown outcome the device is [quarantined](guides/native-input.md#quarantine-after-an-uncertain-release) on the Mac; nothing is released on the device, and the lease is host-side too.
- A phone's keyboard layout cannot be read (`deviceLayout: not-read`): name it, or use `detect-layout`. Its keyboard type (ANSI, ISO, JIS) cannot be read either: `type --keyboard-type` names it (default ISO), and `detect-layout` reports it where the layout's tables differ by type, 125 of 262 layouts, Latin American among them ([typing](guides/physical-typing.md#the-keyboard-type)). On a phone set to ANSI, ISO and JIS the type in force was reported, and each table typed exactly; a US-like layout under JIS needs `--keyboard-type jis`. A simulator always applies ISO. Text the named layout cannot produce is refused in favour of `set-value` ([typing](guides/physical-typing.md)).
- `set-value` is acknowledged by a web input and does not change it: press the field and `type`, or `fill --keys`. `fill` never falls back from one route to the other. A secure field reads back as bullets (`readBack: masked`). `paste` replaces the clipboard.
- An iPhone has no system recognizer for four or five contacts; iPadOS cancels four contacts that all move the same way by more than a few points, with its gesture switches off too, and lets through four of which only one or two move, four that spread apart, and three or five (simulator and iPad mini). Opening Control Centre cancels the app's contacts, a held one too.
- System gestures (Home, the app switcher, back) have no touch route: Home is `button home` ([presets](guides/gesture-sequences.md#presets)).
- On an Apple Watch keyboard events reach no app: a simulator refuses `key` and `detect-layout`, a device is sent a `key` to no effect, `type` taps the on-screen keys (no accents), and on a simulator `set-value` changes a field's text without the app's bound value.
- On an Apple TV touch is refused, a held Home is refused, and seeking in Apple's player is `scrub`.

Accessibility:

- Snapshot identifiers are local to one snapshot; a node's `handle` is the reusable one ([handles](guides/direct-accessibility.md#tree-output-and-consistency)).
- With a web page in front the tree is the page alone; the browser's own controls are reached by `--pid` ([web content](guides/direct-accessibility.md#web-content)). A tree of more than 512 nodes, such as a long web page, is returned in part and marked `truncated`, and whole with `tree --max-nodes` up to 2048; the selector commands read it whole up to 2048 nodes or refuse it. Past about 1,600 to 2,200 nodes the decoder's value budget ends: `tree` lists the part decoded until then (`valueLimited`) and the selector commands refuse it ([how large a tree can be](guides/direct-accessibility.md#how-large-a-tree-can-be)).
- An element with neither label nor identifier is selected by its current value (`--with-value`); one with no value either cannot be selected. Elements that share a label are told apart with `--index`, or by a trait one carries and the other does not with `--trait` (a button beside a text with its label; run on a simulator only).
- A label wait on a row whose label includes its value matches the hidden inner text: use the identifier.
- Visibility and the hit test are the app's own accessibility answers, and can both be wrong: a SwiftUI list in a custom panel over a map reads not visible, so `press` refuses it (after a look, `press --tap-if-hidden` taps its frame's centre, on a simulator and the iPhone 13 mini, in portrait and both landscapes; the tap lands on whatever is drawn there) and `wait --until present` waits for it; a button under that panel reads visible and `press` activates it ([when accessibility says not visible](guides/direct-accessibility.md#when-accessibility-says-not-visible)).
- `slider` drags; `set-value` on a system slider is acknowledged and changes nothing the app holds. A stepped slider may need a wider `--tolerance`.
- A permission prompt has no command of its own: `press --label '^Allow' --match regex` answers it ([recipe](guides/direct-accessibility.md#current-native-tree-route)), and nothing notices a prompt by itself.
- Control Centre's snapshots are slow on a phone (8 to 20 s), and `tree` of the app times out while Control Centre is in front.
- A phone or iPad whose display is off answers no tree: `tree` and `wait` are refused there with or without `--pid` (`display-off`); with `--pid` they go on only when the display read fails or cannot tell ([native tree route](guides/direct-accessibility.md#current-native-tree-route)).
- An Apple TV's accessibility commands need `manzanero pair`; without it only `press` works, by the Inspector's cursor (the routes above).
- The iPhone Duo simulator's Home Screen tree is empty; other simulators' Home Screen trees take 3 to 12 s. A tree a simulator answers only to depth 10, as a Home Screen's is at times, is listed by `tree` with `shallowSnapshot` and refused by every lookup ([simulator input](guides/simulator-input.md#how-it-works)).
- An app in a window on an iPad simulator is read and acted on with its frames on the screen; with two windows open a lookup reaches only the app the simulator calls frontmost. On a physical iPad a window's place is not read: `tree` marks the app as windowed and gives the window's own coordinates, and `press`, `set-value`, `scroll`'s check, `slider` and `press --tap-if-hidden` are refused, so make the app full screen first (seen on an iPad mini); a window that does not cover the display centre is not taken as the foreground app there, and `launch --wait-front` then times out ([applications in windows](guides/direct-accessibility.md#applications-in-windows)).
- On a phone, with a screen of some thousands of elements in front, the device's accessibility service can stop answering new sessions: commands fail at `stage=start` until the screen is replaced, and a longer allowance does not help.

Pictures, video and sound:

- OCR regions are not guaranteed to be hittable.
- A sleeping phone answers a screenshot with a black picture and no error (`displayPower`, `displayNote`); a black picture from an awake device says why when the tool can tell (`blankImage`, `playerOnScreen`).
- `record`'s default `devicectl` backend fails on the test phone (error 1001): use `--backend coredevice`. With the macOS firewall on, the executable needs an allow rule.
- A lost stream is restarted, up to three times, into one movie with its gaps listed; the devices negotiate no RTCP feedback, so there is no keyframe request ([recovery](internals/recording-recovery.md)).
- Protected audio is left out of a recording's sound, and an app may mute its own player while the screen is captured.
- The iPhone Duo's inner display is recorded at about half its resolution, as the device sends it.

Apps, files and output:

- `files` lists one level; `files pull` and `files push` copy a file or a whole directory, and `files pull <bundle-id> . <directory>` saves an app's whole container as the folder Device Hub's download gives (compared on the iPhone 13 mini). Nothing in a container can be deleted, so a container cannot be replaced, and saved reports cannot be deleted.
- Physical `logs` is a stream from now, at most 600 seconds; the device's stored log is not read. `console` mirrors info and above, so `logs` is the only way to debug-level lines from a device. An Apple Watch sends nothing until Apple's watchOS logging profile is installed ([app logs](guides/app-logs.md#an-apple-watch)).
- `storage`'s `availableBytes` is the device's `TotalDataAvailable`, the free space Settings › General › iPhone Storage shows (compared on the iPhone 13 mini); the smaller `AmountDataAvailable` is `amountDataAvailableBytes` ([storage](guides/storage.md#free-space)). `battery`'s answers for a device without a battery (`no-battery`) and for one that cannot tell (`not-available`) are unit-tested only ([battery](guides/battery.md#the-result)).
- `diagnostics battery` sends the diagnostics relay one fixed request and nothing a caller chooses, because the same service restarts and shuts down a device; the iPhone's entry carries no temperature, and Settings' Battery Health maximum capacity is not in the reply: the receipt's `fullChargeOfDesignPercent` (88.3 % on the iPhone 13 mini) is a different figure from Settings' (93 % that day) ([diagnostics](guides/diagnostics.md#limits)).
- `web read` reads only its fixed facts (title, address, ready state, visible text up to 16384 UTF-16 units) and evaluates no script of the caller's; `web pages` and `web read` work on simulators only ([web pages](guides/web-pages.md)).
- `build-run`'s device registration, CoreDevice UUID resolution and cancellation are unverified.
- `settings` does not expose `audio` or `reset`; `status-bar` is refused on a device; a watch refuses `settings`.
- No command dismisses a software keyboard; `settings --hardware-keyboard on` keeps it away instead. On a simulator it stays until switched off or a shutdown, and cannot be read back; on an iPhone or iPad it lasts only while a command or a batch holds it ([device settings](guides/device-settings.md#a-hardware-keyboard-on-a-device)), so from MCP it is a pair of `run_batch` steps.
- Simulator `wake` and `paste` are refused. On a simulator Command-V pastes what was copied inside it, not text written to the clipboard from the Mac ([simulator input](guides/simulator-input.md#unicode-text-set-value)).

Interface:

- MCP is stdio only: no HTTP, no durable sessions, no activity view. The host controls approvals.
- `pair` is not an MCP tool and not a batch step. `hid-info`, a live raw `ax-snapshot`, `pair wifi` and `--pairing-file` are no longer commands; `decode-ax-archive` still decodes a saved archive.

## How to read progress

Ask three separate questions: is there an executable route, has that route been checked on this hardware, and does it recover from interruption and failure? A feature can answer yes to the first two and still be unsuitable for unattended use. "Works" always means a scoped result on the devices named above, not a general reliability guarantee; accepting an identifier or passing a build does not establish support for a new family. No percentage is assigned, because counting commands would hide differences in scope and evidence.
