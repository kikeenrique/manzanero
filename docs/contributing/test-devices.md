# Test devices

How each of the human owner's devices, and each of the project's simulators, may be used in a run. The general rules (act only on what the human owner named, look before saying what a device shows, no device runs in subagents) are in [AGENTS.md](../../AGENTS.md#devices-and-safety); the stories behind these rules are in [lessons](lessons.md#privacy-and-device-runs). Ask right before acting on a device that may be in the human owner's hand, even inside the probe.

## What the privacy rules cover

The privacy rules below are about runs on those devices, not about what the tool may be designed to do (the human owner, 2026-11-29): they say what an agent may read or capture on the human owner's own iPad mini, iPhone 17 Pro Max and iPhone Duo during a test. They do not rule out a feature that reads a system process on a device (SpringBoard's tree for a window's place, for instance); such a feature is judged on its own merits, and only its test run on one of those devices needs the human owner's word. Do not give a device's privacy rule as a reason against a design.

On a device under a privacy rule (the iPad mini, the iPhone 17 Pro Max, the iPhone Duo, the iPad Pro (11-inch)):

- Never print what answers a measuring hit of a window's place.
- Do not run `last-crash`: it downloads other apps' reports to the Mac to read their headers.
- An edge gesture leaves the app for the Home Screen or the app switcher, which must not be read or captured: have the human owner watch the screen.

## The iPad mini

- **The iPad mini (6th generation) paired with the Mac has top privacy restrictions** (the human owner, 2026-11-24): ask before every action on it, a read included (a screenshot, a tree, an app list, `details`), say what it will show or change, and keep to the probe app's own screens. Never capture or read its Home Screen, other apps, files or logs; delete any capture after reading it, and write nothing it showed into the docs.
- Its panel is natively landscape (`nativeOrientation: rot270`); do not assume a native-portrait panel. In landscape SpringBoard's `SBAlertItemWindow` comes in the panel's portrait points (744 × 1133 on a 1133 × 744 interface).
- In portrait a left or right tile runs past the screen's edge, because iPadOS keeps windows at least 375 points wide.
- **Its keyboard key may offer no menu**: holding the Hide keyboard key opens nothing and letting go hides the keyboard, where the iPad simulator's offers Undock, Split and Floating. The floating keyboard is reached by a pinch over the keyboard and docked again by a spread.
- To make a window there, use the probe's SwiftUI form (`-ProbeSwiftUI YES`): the probe's default screen defers the system's edge gestures, so its window corner cannot be dragged there (`-ProbeSystemEdges YES` gives the edges back, untried for this). Drag the corner back out before any capture.

## The iPhone 17 Pro Max

- **The iPhone 17 Pro Max paired with the Mac has the same top privacy restrictions as the iPad mini** (the human owner, 2026-11-25): ask before anything else, a read included, and keep to the probe's own screens; delete any capture after reading it, write nothing it showed into the docs, and uninstall the probe after the run.
- Check the lock with `readiness`, which lists nothing, before using a read to provoke an error: the device may have been unlocked meanwhile, and the read then lists what it was meant to be refused (lesson: `docs/contributing/lessons.md#privacy-and-device-runs`).

## The iPhone Duo

- **The iPhone Duo paired with the Mac has the same top privacy restrictions as the iPad mini** (the human owner, 2026-11-25): keep to the probe app's own screens.
- Inside the probe no question is needed (the human owner, later on 2026-11-25): its install, launch and uninstall, and reads and input while a fresh tree shows the probe in front. Ask before anything else, a read included (an app list, `reports`, `settings`, a capture with the probe not in front), and say what it will show or change.
- Keep to the probe, with the probe in front before any capture, folded or unfolded (a fold by hand can wake it to the lock screen).
- Never capture or read its Home Screen, notifications, other apps, files or logs; `files`, `reports`, `logs`, `console` and `last-crash` only for the probe's own bundle or PID, and `last-crash` not at all (see above). Delete any capture after reading it, write nothing it showed into the docs (its name and identifiers included), and uninstall the probe after the run.
- `console` closes the app when it ends; `launch` it again before a command meant for it.
- Unfolded, its interface is on the inner display while the outer one stays primary and off; check a tree's process before reading it. The tool's handling of that is in [iPhone Duo](../guides/iphone-duo.md#rules-for-changing-this).

## The iPad Pro (11-inch)

- **The iPad Pro (11-inch, 1st generation) paired with the Mac runs iPadOS 26.6 and is the test device for iOS and iPadOS 26** (the human owner, 2026-12-14), with the same privacy rules as the iPad mini: keep to the probe app's own screens, ask before anything else (a read included), delete any capture after reading it, write nothing it showed into the docs, and uninstall the probe after the run. It was registered with the development team on 2026-12-14 so `build-run` can install the probe; Developer Mode is on.

## The Apple TVs

- **The Apple TV 4K** (tvOS 27) is the main Apple TV target and may be used, with the room kept quiet (the human owner, 2026-11-20).
- **The Apple TV HD** paired with the same Mac runs tvOS 26.6.1, which cannot take 27; tvOS 26 is supported on it best effort (the human owner, 2026-12-14, replacing the decision of 2026-11-18 that discarded it). Take tvOS 26 work only where it is cheap ([Apple TV](../guides/apple-tv.md#rules-for-changing-this)). The 4K's rules hold there too.
- Tell the human owner before the first command to an Apple TV, and say that the television may come on. Observing an Apple TV is not free of effect: reads such as `readiness`, `apps`, a screenshot, a plain `devicectl device info details` and an `install` with no launch can wake a sleeping one, and the television connected to it may come on (`docs/verification/apple-tv.md#what-wakes-a-sleeping-apple-tv-a-details-read-and-an-install-2026-12-10`).
- **The room the Apple TV is in stays quiet** (the human owner, 2026-11-20). Never play audio there and never send a volume key. The device's system audio stream toward the Mac is allowed (the human owner, later on 2026-11-20): for implementing sound in recordings, and whenever a command asks for it (`record --audio`); it captures what the device plays and plays nothing. Starting playback there (an app, a song) still needs the human owner's word each time, and so does the tvOS probe's tone (`ProbeTVTone`).
- For a video check, put the tvOS probe in front first: its screen is still and silent, where an idle Apple TV goes to a moving screen saver.
- Read the focus from a fresh tree before every `select` or `press`.
- An Apple TV asleep for hours answers slowly: a first command can be refused before any input ("HID service did not become ready") and a screenshot can time out while its heartbeats are answered late. Read the heartbeat times (`mise run diagnose:device-services`) before treating that as a fault.

## An Apple Watch

- **A physical Apple Watch's link drops and its display sleeps between commands**: a command then fails with CoreDevice error 4000, "Primary display is off", or an app reported as not installed. Launching an app brings both back (the probe's `launch` does), so launch the probe and send the steps after it in one `batch`, and count an empty result only when the inputs beside it took effect.
- The watch returns to the clock two minutes after a launch (Settings › General › Return to Clock).
- Its `logs` receives nothing until Apple's watchOS logging profile is installed, which is the human owner's step on the iPhone; it lasts three days, and `devicectl device profile remove LoggingProfile` and `reboot` take it off from the Mac (`docs/guides/app-logs.md#an-apple-watch`).

## Phones and iPads in general

- Ask the human owner before the iOS probe beeps (`-ProbeTone YES`), and check the phone's volume first.
- Read a player's state before toggling it: a blind `play-pause` can start playback instead of pausing it.
- The lockdown reads (`battery`, `storage`, `diagnostics battery`) can be refused over the network about a minute after the last `devicectl`-backed command: send a `readiness` first.
- Control Centre's page follows the opening swipe's length, and `tree` times out while Control Centre is in front: close it before reading the app.

## Windows on a device

- Before a capture, read the window's size from `tree --pid` and take the picture only when it is the display's.
- Before a drag meant for the probe's window, read a fresh tree that shows the probe in front.
- A window keeps its top-left corner while it is resized, so a corner dragged to the screen's corner fills the screen only from a window at the top-left (drag its top edge there first).
- A window at the top-left keeps its controls' pill just under the status bar (about (42, 53) on the iPad mini in landscape; a hit higher up answers the status bar): confirm `window-controls:<bundle id>` and then `Zoom-button` with `hit` before each tap; the green button makes the window full screen where a corner drag would start on the screen's bottom edge.
- With the window placed, its top bar and corner can be computed; dismiss the keyboard (or read its frame) before a drag at a window's lower part, because a drag there can land on the docked keyboard.
- A window the tool cannot place is brought back without the human owner by the route in [direct accessibility](../guides/direct-accessibility.md#a-window-the-tool-cannot-place); ask the human owner only when that route fails.

## The project's simulators

- `manzanero-research-ipad-mini6` has the paired iPad mini's own 744 x 1133 points, so a side tile runs 4 points past the edge there as on the device: develop a window fault on it, against SpringBoard's card, before asking for the device.
- `manzanero-research-phone` is the project's own iPhone simulator for the web probe and the simplest Home Screen to time (iPhone 17, iOS 27.3, recreated on 2026-12-14, the human owner's decision).
- `manzanero-research-phone-26` is the project's iPhone simulator on an iOS older than 27 (iPhone 17, iOS 26.5, 23F77), created on 2026-12-14 for [the iOS 26 run](../verification/simulators.md#ios-265-on-a-simulator-what-runs-on-an-ios-older-than-27-2026-12-14) by the human owner's decision; kept shut down between runs. Touch is refused there (its display information gives no awake state), so drive it by elements.
- An iPhone Duo simulator's split view (long-press an icon, **Open in Split View**, then the other app) reproduces the device's panes.
- Do not reboot or shut down a simulator, nor boot or erase one, unless the task needs it (the human owner, 2026-11-27). A reboot also resets state such as `settings --hardware-keyboard`, which should be left off after a run. Say in the record when one was restarted and why.
