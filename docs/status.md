# Status at a glance

One table of what works where, for a reader who wants the answer before the detail. It is a summary of [feature status](feature-status.md), which has the limits, and of [verification](verification.md), which has the evidence; when they disagree, they are right and this page is stale. Last brought up to date on the afternoon of 2026-11-25. Which release carries a change is in the release notes on [GitHub](https://github.com/kikeenrique/manzanero/releases).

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
| **Touch**: `tap`, `double-tap`, `long-press`, `swipe`, `pinch`, `multi-tap`, `multi-drag`, `gesture` | works, one to five contacts; `tap` in landscape too; a contact held across `batch` steps (`hold`, `release`) | works; on an iPad four moving contacts are cancelled by iPadOS, even with its gesture settings off | refused: no touch screen | refused: no touch screen | works (contacts beyond one not countable) | works (`tap`, in the probe) | works | works on both displays, one to five contacts, landscape too; a fold during a touch is said in its receipt |
| **Buttons and keys**: `button`, `key`, `wake` | works | works; `wake` refused | works (`key`, `button home`, `button lock`) | works | partly: `home`, `side` and the Ultra's `action` work, `lock` does nothing, `key` refused | works (`side` opens Control Centre, `action` runs its assigned action) | works; `wake` refused | works (`key`, `button lock`; `wake` turns the display on and stops at the lock screen, which needs the passcode) |
| **Text**: `type`, `detect-layout`, `paste`, `set-value` | works, a SwiftUI field's `set-value` too | works, a SwiftUI field's `set-value` too; `paste` refused | works (`type`, `set-value`) | works | partly: `type` taps the on-screen keyboard in any keyboard language (ASCII letters, digits, the numbers and symbols pages; no accents); `detect-layout` refused; `set-value` does not reach the app | works: `type` by the on-screen keys; the keyboard's autocorrection applies | works; `paste` refused | works (`type`, `detect-layout`, `set-value`, `paste` after the app's one-time paste prompt) |
| **Apple TV remote**: `remote`, `scrub` | — | — | works: all eight buttons, held keys, swipes (0.4 s by default), `sleep` and `wake`, `scrub` in Apple's player; a held Home is refused | works, with holds, swipes and `scrub`; `sleep` and `wake` refused | — | — | — | — |
| **Watch crown**: `crown` | — | — | — | — | works | works, as on a simulator | — | — |
| **Fold**: `fold`, `unfold`, `hinge`, `displays` | — | — | — | — | — | — | works | — (folded by hand; every command follows the display the interface is on) |
| **Accessibility, read**: `tree`, `wait` | works, portrait and landscape | works | works, see the routes below | works | works | works, over Apple's tunnel | partly: Home Screen tree is empty | works on both displays, portrait and landscape; a fold stops a `wait` |
| **Accessibility, act**: `press`, `scroll`, `set-value` | works, portrait and landscape; web pages in Chrome, Safari and an app's own web view, frames and `scroll` included (`set-value` does not change a web input); Control Centre by identifier | works; a Safari page or an app's web view by `--pid <page>` | works, see the routes below | works | works | works (`press`, `scroll`) | works, a letterboxed app and Settings' two columns too | works |
| **Accessibility, search a long list**: `scroll --search` | works in four directions; downward in landscape too; rows that share no edge too. Upward takes four times the steps of downward through a table | works in four directions (iPhone, iPad), rows that share no edge too | works in four directions | works in four directions | works, up and down (Series 12 and Ultra) | works | works in four directions | works, up and down |
| **Pictures**: `screenshot`, `screen`, `ocr` | works | works | works | works | works | works (`screenshot`, upright) | works, with `--display` | works on both displays (`screenshot`, `screen`) |
| **Video**: `record`, `frames` | works with `--backend coredevice`, with sound by `--audio`, in step and to the end; both recover across a pulled cable, `record` with its sound in step too since 2026-11-22; landscape pictures are turned upright, as screenshots are (since 2026-11-25); an interrupt stops the device's stream and keeps the movie so far; another viewer ends a recording (`stopCause: another-viewer`); 1000 frames in one run; the default backend fails on this phone | `record` works; `frames` is for devices | works since 2026-11-20, with sound by `--audio` (three quiet minutes on 2026-11-22; recovery with sound not run here); a still screen sends no picture after five seconds, which no longer restarts a recording | `record` works | `record` works | works since 2026-11-25 (the watch sends H.264); pictures upright since 2026-11-25, turned by the display's orientation as the screenshot is | works, with `--display` | works; folded upright at full size, the inner display upright since 2026-11-25, at about half resolution as the device sends it |
| **Apps**: `apps`, `launch`, `terminate`, `install`, `uninstall`, `open-url` | works | works | works | works | works (Ultra) | works (`install` by `build-run`, `launch`, `uninstall`) | works | works (`apps`, `launch`, `terminate`, `open-url`, an install by `build-run`) |
| **Files, reports and profiles**: `files`, `reports`, `profile` (devices) | works | — | works | — | — | works | — | works (`files`, `reports list`) |
| **Settings**: `rotate`, `settings`, `location`, `status-bar`, `clipboard` | works; `status-bar` refused (a device does not support it) | works (iPhone, 2026-11-21) | not run | not run | not run | refused: the watch lacks the appearance capability `settings` reads | not run | works (`settings` read) |
| **Build and run**: `build-run` | works | works | works | not run | not run | works | not run | works |
| **App output**: `console`, `last-crash`, `logs` | works | works | works (`logs` on the paired tunnel) | not run | works | partly: `console` and `last-crash` work; `logs` works with Apple's watchOS logging profile installed (three days at a time), and receives nothing without it | works | works (`console`, `logs`); `last-crash` not run beyond its listing |
| **A person's step**: `handoff` | works | works | works | works | works (`--until`) | works (`--until`) | works (`--until`) | works (`--until`) |
| **Several commands at once**: `batch` | works, `hold` and `release` too | works, touch steps too, `hold` and `release` too (iPhone, 2026-11-23) | works | works | works | works | works | works, `hold` and `release` too |
| **From an AI agent**: `mcp` | works | works | works | works | not run | works | works | works |

An iPad mini (6th generation) ran on 2026-11-24 inside the probe app only (its owner's privacy rule): `tree` and `press` in both orientations after a fix for its landscape-native panel, the whole touch plan, `type` and `set-value`, `rotate` and a recording; iPadOS cancels a four-path `multi-drag` there as on simulators. The Apple Watch column is that night's run and the next one's, inside the watchOS probe.

## The routes

A route is the way a command reaches the device. Most commands have one. Accessibility on a device has three, which is where the recent work has been.

| What | Route | Used for | State |
| --- | --- | --- | --- |
| Apps, files, reports, details, screenshots | Apple's own tools, `devicectl` for devices and `simctl` for simulators | Every platform | Settled |
| Touch, buttons, keys, the remote | Apple's input services, called in process | Devices and simulators | Settled |
| Video | Apple's media stream, decoded in process | Devices | Works on the phone and, since 2026-11-20, on the Apple TV; a recording with sound restarts after a lost stream since 2026-11-22, seen on the phone |
| Logs | The device's log relay, on the tool's own tunnel or Apple's | `logs` on a device | Works on the phone since 2026-11-20, on both tunnels, and on the Apple TV on its paired tunnel since 2026-11-21 |
| Accessibility, route 1: **the tool's own tunnel** | A tunnel the tool opens itself, through the Mac's `usbmuxd` | A device `manzanero devices` shows as `ownTunnel: cable`, `network` or `paired`: the iPhone and iPads; and an Apple TV after `manzanero pair`, which pairs the tool itself with it (PIN on the television) | The default since 2026-11-19. Works on the iPhone and, since 2026-11-20, on the Apple TV, with no side effect on the Mac; the Apple TV's pairing still held two days on (2026-11-22). Left: after a restart of the device |
| Accessibility, route 2: **Apple's tunnel** | The tunnel macOS keeps, plus a second connection of the tool's own to the device's list of services | The fallback on an iPhone or iPad; never for an Apple TV since 2026-11-21, by the human owner's decision (an Apple TV's accessibility needs `manzanero pair`) | Works. Side effect: the device resets the Mac's own connection to it, and now and then that connection does not come back until it is replaced |
| Accessibility, route 3: **the Inspector's way** | Through the Mac's `remoted`, as Apple's Accessibility Inspector does | `press` on the Apple TV, after the tool's own tunnel; nothing comes after it | Works with no side effect and without moving the focus. Rows inside lists, a full tree, `scroll` and `set-value` have no way there: on an Apple TV they need route 1 and are refused without it |
| Accessibility on a simulator | Apple's simulator framework | Every simulator | Settled |

A result says which accessibility route a command took: `serviceDirectory: own-tunnel` is route 1, `opened`, `reused-port` or `reused-saved-port` are route 2, and `route: inspector` is route 3. A press on an Apple TV that passed a route by says why: `ownTunnelUnavailable` for route 1 and `inspectorUnavailable` for route 3.

## What is open, in order

The same order as the roadmap's [next list](roadmap.md#next-in-the-order-suggested).

1. **Apple TV, only if it happens again**: error 25004 on `wake`; a `wake` that waits for the HID service; services that stop answering while awake (collect logs first).
2. **Waiting on something outside**: the `.xcappdata` export, for a sample from Xcode's Devices window; a press at a point of the first-generation remote's touch surface, for a case that needs it; the Duo simulator's Home Screen tree, on the next iOS runtime; a real `profile remove`, the next time Apple's watchOS logging profile is installed. Unclassified failures get a category as each is met. Durable sessions and the input drain under load are put off by the human owner's decision.

A release is one command, `mise run release <version>`, whenever the human owner chooses; its binaries are signed with the Developer ID and notarized on the human owner's Mac ([releasing](releasing.md#publish-a-beta)).

## Done on the night of 2026-11-25

- **Every build checked under the hardened runtime**: `check:hardened` runs a build with the hardened runtime a release is signed with and fails when `doctor` cannot load a private interface; CI runs it on every commit and `release:notarize` on the signed binary before it publishes, with a test that keeps `doctor`'s table complete ([releasing](releasing.md#the-hardened-runtime)).
- **No evidence in the binary's own texts**: help, MCP descriptions and results say what a command does and its limits, not where it was seen working, and a test keeps it so; the tester guide shipped in each archive was brought up to date.
- **The Duo simulator**: its unfolded inner display is always `rot90`; its Home Screen tree is still empty on its runtime; two of its open items closed.

## Done on 2026-11-25

- **An app's embedded web view**: a small web view inside native content, the probe's `-ProbeWebEmbedded YES`, is read and acted on by `--pid <page>` on a simulator and, since the human owner extended that rule to phones and iPads, on the iPhone 13 mini ([record](verification.md#a-web-view-embedded-in-native-content)).

- **`profile list` and `profile remove`** (MCP `list_profiles`, `remove_profile`) over `devicectl device profile`; listed on the iPhone 13 mini, and a missing identifier refused with nothing removed ([record](verification.md#profile-list-and-profile-remove)).

- **Upright landscape pictures**: `frames` and `record` turn each picture into the interface's orientation, as `screenshot` already did, seen in both landscapes on the iPhone 13 mini ([record](verification.md#upright-pictures-in-landscape)). The iOS probe turns with the device by default; `-ProbeAllowRotation NO` keeps it portrait.

- **The iPhone Duo's commands beyond the probe**, on the human owner's word: `paste` (after the app's paste prompt), `settings` read, `apps`, `reports list`, `button lock`, and `wake`, which stops at the lock screen when the passcode is needed ([record](verification.md#the-iphone-duos-commands-beyond-the-probe)). Every command family has now run on the physical Duo.

- **A second iPhone**: the iPhone 17 Pro Max, inside the probe under the iPad's privacy rule: the touch plan 70 of 70 with the 200 ms drain, typing, `set-value`, a screenshot, a `batch` with a held contact, and a recording once the decoder accepted this phone's coded size ([record](verification.md#a-second-iphone-the-iphone-17-pro-max-inside-the-probe)).

- **`reboot`** for devices and simulators (MCP `reboot_device`): `devicectl` and `simctl`'s own reboot; run on an iPhone simulator and on the iPhone 17 Pro Max, back in 60 s. A device that refuses a request because it is locked now says so, with nothing done.

- **Why a watch's `logs` is empty**: the watch sends nothing for one process or for all, for a minute, and nothing to Apple's Console either; Apple's staff and documentation say logging is off on watchOS without Apple's logging profile ([sources](app-logs.md#an-apple-watch)), and the result now says so. With the profile installed, a minute of every process arrived, the probe's presses among them.

- **The first physical iPhone Duo**, folded and unfolded, inside the probe: its displays match the simulator's (unfolded, the outer one stays primary and off and the interface is on the inner one). Readiness, trees, presses, touch and holds (each display's own touchscreen), typing, screenshots and recording follow the display in use, after fixes to each; every other command family that stays in the probe works. A touch receipt now says when the display changed during the input, and `last-crash` no longer prints the device's whole report listing.

- **The physical Apple Watch's remaining commands**, inside the probe: `crown` scrolls a list one row per event; `button side` and `button action` built for a real watch and run there; `screenshot`; `record` and `frames` after H.264 was added (the watch's video is H.264 with its parameters in a sample description, not HEVC); `console`, `last-crash`, `reports`, `files`, `batch`, `handoff --until` and MCP. `logs` receives nothing from the watch (the reason was found later that day, above), and the watch refuses `settings`.

## Done on 2026-11-24

- **The phone's last checks**: StandBy and biometrics do not apply to the iPhone 13 mini; `--symbols` on a stripped build after a fix for an archive's `dSYMs` folder.
- **Watch `type` and `crown`**: built for a real watch and run there inside the watchOS probe; both probes were uninstalled from the iPad and the watch afterwards.
- **First physical Apple Watch**: a watchOS probe of the project's own; inside it tree, press, tap (after a fix), scroll, `type` and `crown` (both built that night for a physical watch) work on the watch.
- **First physical iPad** (an iPad mini (6th generation), inside the probe only): accessibility after a fix for its landscape-native panel, the touch plan whole, typing, both orientations, a recording; iPadOS cancels a four-path drag on hardware too.
- **Apple TV sound**: a recording with sound recovered across a pulled Ethernet cable, the gap written as silence; the tvOS probe has a tone (`-ProbeTone YES`); recorded with `--audio`, the beeps came through whole, while Apple's Music app, playing aloud, gave a silent track: protected audio is left out of the device's sound stream.
- **Apple TV, afternoon**: `remote sleep` worked with the device in Spanish; with the tool's host removed on the device, accessibility commands are refused with the reason and `pair` restores it; the pairing held across a restart of the device and through MCP sessions of ten and thirty minutes; `remote sleep` worked from a screen saver; `wake` woke it after 12 minutes asleep (no 25004 this time). Before that the awake device's services had stopped answering until the restart.
- **A protected picture without DRM**: the tvOS probe's `-ProbeVideoProtected YES` shows its silent movie in a layer that prevents capture; a simulator ignores that in screenshots and recordings, so the Apple TV is where a black capture is checked.
- **Face ID on a simulator**: `settings --biometrics on|off|state`, and on a simulator `match|nomatch` for the prompt on screen; the iOS probe raises a real Face ID prompt, which was answered, failed, and its alert cancelled by identifier.
- **Black frames**: `frames` marks and counts entirely black frames in its receipt.
- **On the iPhone**: element handles, a tree's cost measured (a kept session would save a fifth; not to be built for now), `--symbols` on a Release build's crash, VoiceOver on and off.
- **Seeking by command**: `scrub --to <time|percent>` (MCP `scrub_video`) pauses Apple's player, swipes its preview to the time and commits; it reached its goals on a simulator, on the Apple TV and in a third-party streaming app's player over FairPlay video.
- **On the Apple TV**: `wake` and `readiness`'s `asleep`, `--report-focus`, seeking as on the simulator; over a layer that prevents capture the screenshot was black but `frames` and `record` showed it whole; under FairPlay video (a third-party streaming app) both were black while it played, and `frames` gave a flat green while it was paused.

## Done on 2026-11-23

- **Releases from one task**: `mise run release <version>` scans for secrets and this Mac's identifiers, sets the version, pushes `main` and the tag together, waits for CI's draft (or builds it on the Mac with `release:ci`), then signs it with the Developer ID, notarizes and publishes it; a rerun continues where it stopped.
- **Signed and notarized**: the first such beta went out that day; the signed binary needs no entitlement on a simulator or the phone.
- **The tap's code moved out**: the formula belongs to the tap's own repository.
- **A second Mac**: the human owner installed the tool on another Mac, and it works there.
- **Apple TV wake** (run on the device on 2026-11-24): `wake` does what `remote wake` does, which now waits for a slow HID service before its one press, and `readiness` says whether the Apple TV is asleep.
- **The focus after a remote press**: `remote --report-focus` adds the focused element to the receipt; run on an Apple TV simulator.
- **A black screenshot says so**: a device screenshot's receipt has `blankImage`, and on an Apple TV a note that the screen is black or protected video is on screen, with `playerOnScreen` from one tree.
- **Seeking, measured**: the tvOS probe plays a silent video in Apple's player; on a simulator a swipe while paused moves a preview that `select` commits, and a held arrow scans until `play-pause`.

## Done later on 2026-11-22

- **Apple TV, no person needed**: the pairing still held two days on; three quiet minutes recorded with sound, nothing lost; the remote's swipes last 0.4 s by default, since shorter ones seldom moved the focus.
- **A contact held across steps**: `batch` steps `hold` and `release` keep one finger down on a device while the steps between run; on the iPhone, Control Centre's flashlight was switched on and off by identifier during a hold. Accessibility reads may now take longer (40 s a snapshot, 120 s a session), since Control Centre answers slowly.
- **The phone checks with the human owner**: another viewer ends a recording with its reason; sound after a restart was seven seconds early, fixed and measured in step; a full ten-minute log stream; a Wi‑Fi cut over the probe, whose release point cannot be seen because Control Centre cancels the app's touches.
- **The phone checks with no person**: `console` above its default bound, a SwiftUI field, an interrupted recording's movie, 1000 frames with a second process refused, MCP `index` and `capture_logs`, rows that share no edge, a page with frames, edge gestures, three-finger undo and redo, long log streams.
- **Simulators**: touch steps in a `batch`; the Duo's fold waits up to 20 s after a boot; presses in Settings on the Duo's inner display again, with `--index`; searches of rows that share no edge (three fixes); `set-value` in a SwiftUI field; watch typing in any keyboard language.

## Done on 2026-11-22

- **Recording, the two choices**: an interrupted recording keeps its movie as partial (exit 130/143, the path on stderr); another viewer taking the screen ends a recording with `stopCause: another-viewer`, with no wait.
- **Web pages**: an app's own web view inset from the screen's corner, and `scroll` on a page, work on the phone and a simulator (the iOS probe's new web screen), after two fixes; a field zoomed past the display's edge is pressed on the phone.
- **Sound in recording recovery**: a recording with `--audio` restarts after a lost stream, its sound stream started again; seen once on the phone across a pulled cable.
- **The phone checks owed**: keys, several contacts, `frames` and recording in both landscapes; `--with-value` on the Settings search field; a secure field's masked receipt; a cable pulled and a Wi‑Fi path lost during input, both ending in quarantine (the phone released a held contact at the screen's corner, `[0,0]`).

## Done on the night of 2026-11-21

- **The iPhone cable checks**: an action in flight fails once and is not repeated; a `batch` stops at the step in flight; `frames` and `record` recover across a pulled cable.
- **Recording**: `frames` recovers as `record` does; an interrupt stops the device's stream; a still Apple TV screen no longer restarts a recording; Device Hub taking the screen ends a recording as `partial` and is left alone.
- **Sound**: in step with the picture and to the end of the recording (two faults fixed: a 1.7% drift and a stream that ended after 30 s); the iOS probe flashes with its beeps to measure it.
- **Web pages**: Safari on the phone works by label; on a simulator a Safari page is acted on with `--pid <page>`.
- **Smaller**: `devices` shows paired devices (`ownTunnel: paired`); the watch types its symbols page; searches run in four directions on the phone; iPadOS's four-contact cancel is a limit of iPadOS; the accessibility socket's failures have error categories.

## Done later on 2026-11-21

- **New commands**: `launch` options and `terminate` by bundle, `--match contains|regex` for selectors, `rotate`, `settings`, `location`, `status-bar`, `clipboard`, `double-tap`, `create-simulator`. All ran on simulators, and on the iPhone all that apply to a phone (`status-bar` is refused there).
- **A phone in landscape**: accessibility, a tap and a screenshot work on the iPhone.
- **Recording recovery**: a recording on the iPhone survived a pulled cable as one movie with the gap listed; one that cannot recover keeps what it captured.
- **Watch typing**: `type` taps the watch's on-screen keyboard (simulator).
- **A completeness run** on iPad, iPhone Duo and Apple Watch simulators filled most of their columns above, with three fixes (Duo letterboxed press, watch list search, `detect-layout` refused on a watch).
- **On the iPhone too**: `batch` and an MCP session over the network, and a `wait` that survived a pulled cable.
- **Apple TV**: the `press` order (the tool's paired tunnel, then the Inspector's cursor) and `logs` ran on the device; the dead pairing was removed; Apple's tunnel is no longer used for an Apple TV, after it left the connection stale once more.

## Done on 2026-11-21

- **v0.1.0-beta.2** published and in the Homebrew tap: one Apple silicon archive with everything below and since 2026-11-18.
- **`press` on an Apple TV** goes by the tool's own tunnel first, then the Inspector's cursor (both run on the device on 2026-11-21); Apple's tunnel is no longer used for an Apple TV.
- **`logs` on a device**: entries at every level, debug included, from the device's log relay, of one process (until it ends), a group or every process, with filters; checked on the iPhone on both routes.
- **On the iPhone**: a plain table row pressed; a moving screen streamed whole, so the phone does not need the Apple TV's video fix; `open-url` against the probe.

## Done on 2026-11-20

- **Apple TV, video**: `record` and `frames` work. The tool was offering the Apple TV a feature its decoder cannot follow; without it the picture is right.
- **Apple TV, the remote's swipes**: all four work on the device, and a swipe's length and duration can be chosen there too.
- **Apple TV, sleep and wake**: `remote sleep` and `remote wake`, each one command that looks before it presses; sleep presses Power Off by accessibility, in any language and with any app in front.
- **Apple TV, accessibility with no side effect**: `manzanero pair` pairs the tool itself with the Apple TV, and `tree`, `wait`, `scroll`, `set-value` and every press then go over a tunnel of the tool's own.
- **`open-url` on the Apple TV**, against a URL scheme both probes now have.
- **Sound in a recording**: `record --backend coredevice --audio`, on the iPhone and the Apple TV.
- **Apple TV, a minute of a moving screen** recorded whole, and the movie no longer has black rows at the bottom.
- **Apple TV, `press` without the side effect**: by Apple's Inspector cursor, with the focus left where it was.
- **Plain table rows** can be pressed, found with a new list screen in the iOS probe on a new phone simulator.
- **Two tests that failed under load** are fixed.
