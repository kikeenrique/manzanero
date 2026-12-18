# Lessons

The general instructions for working in this repository are in [AGENTS.md](../../AGENTS.md); the specific rules of each area are at the end of the area's page, under "Rules for changing this", and the handling of each device is in [test devices](test-devices.md). This page keeps what those rules were learnt from: the incidents, the measurements, the mistakes, and how and when a rule came to be. Its sections follow the areas. What was observed on a device in a run is recorded in [verification](../verification/readme.md); a lesson here says what a run taught about working on the project, and points at the record where one exists. The human owner's decisions themselves are in [decisions](../decisions.md).

A new lesson goes under its section, with its date and what happened, and the rule it supports goes, as the rule itself, onto its area's page under "Rules for changing this" (or into AGENTS.md when it is a general instruction). A rule never lives only here.

## Commands

- **Only Xcode 27.3.** The human owner said on 2026-12-10: "we must only use xcode 27.3".
- `WebInspectorSimulatorProbeTests` has been an opt-in suite since 2026-11-28.
- **Pushing from an agent's shell.** An agent session's shell has no access to the SSH key, so a push from it fails after the local tag has been created; that is why a release and every `git push` are run by the human owner from his own terminal.
- **A release in the wrong folder.** On 2026-12-15 `mise run release v0.1.2`, meant for another project, was run in this repository after v0.5.0. Nothing stopped it: it committed the version, tagged, pushed `main` and the tag, and published v0.1.2 as the Latest release before anyone noticed. Nothing reached the Homebrew tap and the release had no downloads; the human owner removed the release, the tag and the commit by hand. Since 2026-12-18 the task names the version and the repository first and refuses a version that is not higher than the newest release tag ([releasing](releasing.md#rules-for-changing-this)).

## Architecture

### Parsing, batches and holds

- A simulator's name has been resolved once, in the parser (`SimulatorTarget`), since 2026-11-28; from the same day an MCP call's run resolves the name against the listing its first parse read.
- `hold` and `release` were built on 2026-11-22 and run on the iPhone 13 mini the same day: a merged tap, the end of a batch, an interrupt, a failed step, and Control Centre's flashlight and Wi‑Fi pressed by identifier during a hold ([verification](../verification/iphone.md#hold-and-act-on-the-phone-and-the-apple-tv-without-a-person)). A simulator held the same way from 2026-11-23.

### Privacy and device runs

- **The iPad mini's panel.** Its panel is natively landscape (`nativeOrientation: rot270`); on 2026-11-24 accessibility refused it because the code assumed a native-portrait panel.
- **The second-iPhone run.** The privacy rule for the iPhone 17 Pro Max was given on 2026-11-25 for the second-iPhone run: the probe installed by `build-run`, the touch runner, and `tree`, `press`, `type`, `set-value`, a screenshot, a recording and a `batch` with `hold` inside the probe. Earlier that day an `apps` run meant to show a locked phone's refusal listed its apps, because the phone had been unlocked meanwhile. Hence: check the lock with `readiness`, which lists nothing, before using a read to provoke an error.
- **The iPhone Duo's interface display.** Unfolded, the Duo's outer display stays primary and off while the interface is on the inner one. From 2026-11-25 every physical display read takes the interface display, hit tests name it, a screenshot names it to `devicectl`, and touch goes to its own touchscreen; a check of a tree's process before reading it caught the first two faults.
- **`last-crash` on the Duo.** On 2026-11-25 `last-crash --bundle <probe>` printed the Duo's whole crash-report listing. The tool was fixed the same day (`--quiet` on the listing and on each download, `CrashReport.swift`; its receipt names only the matching report and counts the others), and on the iPhone 13 mini on 2026-11-29 its stderr stayed empty with 38 reports on the phone ([verification](../verification/iphone.md)). The rule against running it on a device under a privacy rule stands, because it still downloads other apps' reports to the Mac to read their headers.
- **A device in the human owner's hand.** On 2026-12-01 `build-run` launched the probe on the Duo while it was in use, and the human owner had to say stop. Hence: ask right before acting on a device that may be in the human owner's hand, even inside the probe.

### Apple TV

- **tvOS 26.** The Apple TV HD runs tvOS 26.6.1 and cannot take 27. The human owner discarded it for this tool on 2026-11-18 and brought it back, best effort, on 2026-12-14.
- **A select on an assumed focus.** On 2026-11-18 a `remote select` sent on an assumed focus opened another app. Hence: read the focus from a fresh tree before every `select` or `press`.
- **A look and its press in two turns.** On 2026-11-20 a `remote select` meant for Control Centre's Power Off was sent a minute after the picture it was decided on, and pressed a button of the app in front. Hence: a look and the press it justifies belong in one command, as in `remote sleep`.
- **Control Centre by words.** On 2026-11-20 the first `remote sleep` read English words off a picture until the human owner asked for a tag; the tags were then found in `TVSystemUIService`'s tree. On tvOS 26 those items have labels only, so Power Off is chosen by place there.
- **No select in `remote sleep`.** With an app in front a select, being a keyboard usage, went to the app although Control Centre was on the screen; seen twice on 2026-11-20. The human owner allowed `overlayProcess` for this command only on 2026-11-20. A `remote wake` within seconds of a sleep was ignored once.
- **`wake`, the focus and seeking.** `wake` as `remote wake`, `remote --report-focus` and `scrub --to` were built on 2026-11-23 from an agent's report and run on the Apple TV 4K on 2026-11-24. A capture refused with 25004 was seen once, ten minutes after a sleep; the human owner decided on 2026-11-24 that `wake` alone presses Home once for it.

### Remote touch surface

- The swipes' touch-pad service worked on a device at the first try on 2026-11-20. Its request, `createService`, was found in a `dtuhidd` error line about `removeService`, two days after the route had been written off. Hence: when a private service looks blocked, read the daemon's own log for the requests it names.
- `remote gesture` and `remote tap` came on 2026-11-28 from the human owner's word "Siri remote shall have gestures too". On a tvOS simulator and on the Apple TV 4K each path's shape arrived as sent, at 1920 points per surface on both axes.
- `remote select --at` and `remote tap --at` were built and removed on 2026-11-28, because tvOS starts every touch from the remote at the middle of the screen whatever point is sent; git history has them ([verification](../verification/apple-tv.md#the-point-options-removed-from-the-remote-2026-11-28)).

### Apple Watch

- The watch's link drops and its display sleeps between commands, seen on 2026-11-25. The human owner found that launching an app brings both back, with Apple's Home app; the probe's `launch` does the same.
- The physical watch's crown and typing came on 2026-11-24, its side button and action on 2026-11-25, and the watchOS probe on 2026-11-24.

### Keyboards

- **The probe's UIKit field.** On 2026-11-26 the iPhone 13 mini was first taken to show no software keyboard under the tool. It does, in the probe's SwiftUI field and in a web input; the probe's UIKit field (`probe.text.field`) has an empty input view and never shows one. Hence: check a field's own setup before reading a missing keyboard as the device's.
- A simulator's hardware keyboard state came on 2026-11-26, and the held connection on an iPhone or iPad on 2026-11-27.
- **Hiding the keyboard.** No dependable way to dismiss an iPhone's software keyboard was found on 2026-11-26, so there is no `hide-keyboard` ([verification](../verification/simulators.md#dismissing-the-software-keyboard-on-a-simulator)).

### Recording and sound

- **A stream left running.** On 2026-11-21 `record --backend coredevice` was not in `CommandRequest.signalContext`, and a recording stopped from outside left the Apple TV streaming.
- **What hides what**, measured on 2026-11-24: a layer with `preventsCapture` is black in the device's screenshots and whole in its stream; FairPlay video is black in both while playing, and paused the screenshot keeps the controls while the stream is flat green.
- **Silence that was not a fault.** Two things cost hours on 2026-11-20 and were not faults of the stream: Apple's TV app mutes its own player when the screen is captured (under Device Hub too), and the probe's first tone started without an error and was silent, a sound source nobody had heard. The tvOS probe plays tones since 2026-11-24. On that day Apple's Music app, heard playing aloud, gave an Apple TV recording of digital silence, and a blind `play-pause` started the music instead of pausing it.
- **Sound against picture.** Comparing the probe's flashes with its beeps found, on 2026-11-21, a 1.7% drift from floating-point times and a sound stream that ended after 30 s for want of RTCP receiver reports. The phone's volume was at its lowest during that run.
- **Restarts.** Counting a still Apple TV screen's repeated packet as traffic restarted healthy sessions. The human owner decided on 2026-11-22 that an interrupt keeps the movie captured so far and that another viewer ends a recording. `frames --stdout` came on 2026-11-26.

### Accessibility and selectors

- The `--handle` selector came on 2026-11-23; `detect-layout` has refused `--match` since 2026-11-27.
- **`--pid` on a phone or iPad.** The foreground application's tree, read for evidence that it hosts or shows a requested process, is read in part since 2026-12-03, because a neighbour too deep to read whole refused every `--pid` on the iPhone Duo.
- **A list over a map.** On 2026-11-26 a SwiftUI `List` in a custom panel over a MapKit map (the probe's `-ProbeSheet YES -ProbeSheetOverlay YES -ProbeSheetMap YES`) read not visible with its centre hits answered by the map, while a button under the panel read visible and answered itself; a system sheet, or no map, read correctly. Loosening the guards would have pressed the covered button.
- **A dark phone's tree.** On the iPhone 13 mini on 2026-11-28 an app on a phone whose display was off answered no snapshot; a tree is refused at `AX tree stage=display` since.

### Back and window controls

- **A `back` too early.** On the iPhone Duo folded, on 2026-12-08, a `back` sent about a second after the press that pushed a screen answered "Nothing went back"; a few seconds later the same `back` went back. The human owner decided on 2026-12-10 that `back` does not ask again.
- **The menu in landscape.** With the interface in landscape the wide menu item answered 38 x 224 on an iPad simulator on 2026-12-09 and was not found, and the menu was left open; items are told by their long and short sides since. A cut row once left the menu open with nothing chosen, which is why the cut-menu refusal comes before any press.
- **A wrong reason given.** On 2026-12-10 laia-LLM recommended dragging a window whose controls are past the left edge back by its top bar, with a wrong reason ("`window zoom` already brings it back"): zoom presses the same controls and is refused too, as the iPad mini showed that afternoon, and the guide already said so. The human owner decided against the drag. A drag from 12 points below the window's top edge moved it; 36 points down did not. Hence: check a recommendation's reason against the guide and a run before giving it.
- `back` and `window` came on 2026-12-03, the tiles of the lower row and Slide Over on 2026-12-05 (the human owner's "do all tiles").

### Edge gestures

- Edge touches came on simulators on 2026-12-04. On 2026-12-07 one run on the iPhone 17 Pro Max showed a quick move up from the bottom edge with the swipe flags leaving the probe for the system, and the same move without them reaching the probe whole ([verification](../verification/iphone.md#an-edge-gesture-on-the-iphone-17-pro-max-2026-12-07)); the human owner opened `gesture --from-edge` on a device that day, `drag` and `swipe --from-edge` followed, and a `swipe` from the bottom edge was taken by the system on the same phone ([verification](../verification/iphone.md#swipe---from-edge-on-the-iphone-17-pro-max-2026-12-07)).
- **"No route".** Before that, laia-LLM told the human owner a device had "no route" for an edge touch, from a search that found only the simulator's function: the event was the same one, and only a function was missing. Hence: read the sending code before saying a route does not exist.
- Edge gestures were run on the Duo simulator folded and unfolded (app switcher, Home, and a held `gesture` up and aside that puts a full-screen app into split view) and on an iPad simulator in landscape.

### Simulator snapshots and visibility

- **Attribute 2025.** On the iPhone Duo simulator's folded Home Screen a snapshot with the visibility attribute came back empty after 3 s even at depth 3, and whole in 0.09 s without it. It was found by timing the request one attribute at a time, after three rechecks "on the next runtime" had only repeated the failure; the retry without the attribute came on 2026-12-10.
- **The abandoned snapshot.** On the Duo simulator folded, an answer that comes back empty at once is the application still building the snapshot it abandoned: 3.0 s empty, then whole in 0.2 s, three times of three; 12 s of silence after the abandoned snapshot answered at once, 8 s did not. Every folded read had been refused for that, and the 2026-12-11 record's guess at the cause was right only once it was timed request by request; `staleBudgetAnswers` came that day.
- **Ancestors' visibility.** Twelve visible elements sat under hidden ancestors, which is why each element's visibility is its own live attribute.
- The visibility memory is kept across processes since 2026-12-12 (the human owner's decision), and from the same day commands that consult only their matches' visibility read about 19 s instead of 34 to 57 on the Duo simulator folded.

### An iOS 26 simulator's awake state

- **Measure the guard already trusted the same way.** On 2026-12-14 SpringBoard's lock state was measured against a screenshot as a stand-in for an iOS 26.5 simulator's missing awake state, and failed: it turned locked about 1 s after `button lock` returned, after the screen had begun to dim. Measured the same way on iOS 27.3, the display's own `backlightState`, which every iOS 27 touch already trusts, lagged the dimming as much, and the lock state turned 0.08 to 0.16 s before it ([verification](../verification/simulators.md#dtdeviceinfods-display-update-stream-and-the-lock-state-against-the-dimming-2026-12-14)). The human owner accepted the lock state that evening. Hence: judge a replacement against the source already relied on, measured the same way, not against an ideal that source does not meet either.

### Trees and their bounds

- The tree bound, the decoder's breadth-first cut and the depth-10 parts came on 2026-11-27; `traitNames` and the stage names of a failed `tree` on 2026-11-28.

### Lockdown and diagnostics reads

- `battery`, `storage`, `diagnostics battery` and `web pages`/`web read` came on 2026-11-28. `storage`'s `availableBytes` was compared with Settings › General › iPhone Storage on the iPhone 13 mini on 2026-11-28.
- **Health.** On the iPhone 13 mini on 2026-11-28 Settings showed a maximum capacity of 93 % against 88.3 % from the diagnostics reply, which is why no receipt field is named for health.
- **Lapsed connection.** On 2026-11-28 `battery`, `storage` and `diagnostics battery` were refused on the iPad about a minute after the last `devicectl`-backed command, and answered after a `readiness`. The refusal says so since 2026-11-29.

### Logs

- Physical `logs` was built on 2026-11-20 and checked on the iPhone 13 mini the same evening, on both routes. That day a `grep` of neighbouring lines gave the wrong process, and it was sent `terminate`. Hence: take a PID from a parsed result.
- **Not found is not "not written".** On 2026-12-14 `last-crash` and `crashes`, sent a few seconds after the probe crashed on an iOS 26.5 simulator, answered `found: false`, and the roadmap recorded that no report is written there, not compared with iOS 27. Read that evening, the Mac's own log showed `ReportCrashService` symbolicating the first crash of the fresh build for 25.6 s before saving it, the second crash waiting behind it, and iOS 27.3 doing the same in 9 s ([verification](../verification/simulators.md#the-ios-265-crash-reports-written-late-not-missing-2026-12-14)). Hence: an answer of nothing right after an event may mean not yet written; read the writer's log, and compare with the platform already known, before calling it a platform difference.

### Tunnel and pairing

- The tool's own tunnel became the default on 2026-11-19, by the human owner's word, the same day the human owner authorized lwIP for it and chose the fork over sources in this repository and over a submodule. On 2026-11-19 a whole run fell back to Apple's tunnel silently because the cable was out. Hence: read `ownTunnelUnavailable` before concluding a run used the tunnel.
- **Pairing, the slow way.** The pairing of the tool's own came on 2026-11-20. Three things were learnt the slow way: pair-setup is only accepted by the manual-pairing service, which exists only while the television shows Settings › Remotes and Devices › Remote App and Devices; that service refuses a listener, which the other one gives; and both answer on the device's address in Apple's tunnel.

### Receipts

- Receipt seconds became decimals on 2026-11-28. The first fix passed its unit test and still printed `0.29999999999999999` from a device. Hence: check a number's printed form on a real receipt.

### Windows on a device

- **Before placing.** Until 2026-12-01 a physical iPad's windowed app was refused, not placed (`ApplicationWindow.unnoticed`, from 2026-11-29 by the human owner's word that actions there fail with an error saying the problem); the refusals ran on the iPad mini on 2026-11-29. Before `windowedApps`, in a landscape interface, a window at (369, 84) on the iPad mini was taken for an iPhone Duo's letterboxed app centred at (323.5, 174.5) (2026-11-28, [verification](../verification/iphone.md)). A `--pid` tree or wait marked a window unplaced until 2026-12-01.
- **The run of 2026-12-01 evening.** With two windows the device's frontmost application did not follow the window on top, so selector commands without `--pid` reached only the one it named (`--pid` on a placed window came the same evening, by the human owner's word "--pid on any window"); and a window dragged to the top-left ended under the status bar, which the hit tests counted as another process's.
- **Foreground selection.** A device's foreground application used to be the process at the display centre, so a window moved off the centre was not what `tree`, a selector command or `launch --wait-front` addressed (the launch timed out with the app on the screen). The selection changed on 2026-12-01 and was run that day on the iPhone 13 mini, the iPad mini and the iPhone Duo's inner display. From 2026-12-02 the frontmost application is chosen only when a hit test reaches it, because the Duo named a system process off its inner display frontmost while the probe filled it. On the Duo an app beside the centre (split view) was refused with the bare error 8 because `letterboxOffset` assumed a centred app; once its place was measured, `letterboxOffset` was skipped and the press accepted. `TurnedWindows` came on 2026-12-01.
- **Resizing.** A window keeps its top-left corner while it is resized: on 2026-11-28 a corner drag had ended full screen, and on 2026-11-29 the same drag stopped at 736.5 × 660.
- **A drag after a silent launch.** On 2026-12-01 a `launch --relaunch` printed no status, and the corner drag sent after it landed on the iPad's Home Screen.
- **The pill under the status bar** was read at about (42, 53) on the iPad mini in landscape on 2026-12-02. With the window placed, the top bar's drag worked on the iPad mini, and the corner drag after it landed on the docked keyboard and brought SpringBoard to the front.
- **Two windows one over the other.** On an iPad simulator two Files windows one over the other read as one tall region and were placed at the back window's top, wrong for every element of the front one; `anotherTop` came on 2026-12-05. Its two exceptions came from a run with the keyboard over the window's lower part on 2026-12-06.
- **Side tiles and the keyboard.** On the iPad mini on 2026-12-09 a window with its keyboard over its lower part was placed, and a side tile with the keyboard up under it was not, a region past a side edge and taller than its window at once ([verification](../verification/iphone.md#the-ipad-mini-in-portrait-side-tiles-placed-the-rest-of-zooms-menu-and-a-keyboard-under-a-window-2026-12-09)); it was fixed the same day on two iPad simulators ([verification](../verification/simulators.md#a-side-tile-with-the-keyboard-under-it-placed-and-what-a-tile-costs-2026-12-09)), and placed on the iPad mini on 2026-12-10 ([verification](../verification/iphone.md#the-ipad-mini-tiles-remembered-under-a-divider-and-with-the-keyboard-under-them-2026-12-10)).
- **The Duo's status bar** is a block over the top-right corner of the inner display, and it cut a right pane's rows 48 and 96 points down alike.
- **The divider.** Reading SpringBoard's split view divider while measuring came on 2026-12-10 (the human owner's decision); placing a side by two elements each showing one edge on 2026-12-11. Settings' title showed that an element's hit area can be wider than its frame.
- **An iPad simulator's windows.** Placing them by SpringBoard's card came on 2026-11-28, with the display read for a `--pid` tree or wait (`readsDisplay`); measuring by hit tests a window the card gives no place for came on 2026-12-05.
- **Simulators and the hits route.** `MANZANERO_WINDOW_PLACE=hits` turned the measurement on for any simulator on 2026-12-03; an iPhone simulator measures without it since 2026-12-05. Until 2026-12-04 the simulator's hits route read no elements, so a window whose top is hidden was not placed there (an iPad window at the top-left read 385 × 443.9 at (0, 75), 2026-12-03). An application whose root reports the display's size with pane-sized windows under it (Settings and Safari in a Duo simulator's split view) was read as full screen until 2026-12-05.
- **Split view on the Duo.** On 2026-12-03 bottom-edge, top-edge and Globe-key tries to put a full-screen Duo app into split view all failed; a held `gesture --from-edge bottom` did it on a simulator from 2026-12-04, and on the iPhone Duo on 2026-12-07, when the same held gesture drawn to the right put the probe into the right pane (before that a device's split view was started from the Home Screen).
- **Past the side edge.** Placing a window past the screen's side edge and `window zoom` on an unplaced window came on 2026-12-04 (the human owner's decision "a and b together"), built and first run on an iPad simulator and run on the iPad mini on 2026-12-09. Settings under Files' window was refused by the `readSide` check, as it should be. On 2026-12-05 zoom learnt to look where the application's elements put the window's corner, run on an iPad simulator the same day on the front one of two stacked Files windows, and `window zoom --pid` came by the human owner's word.
- **Develop on a simulator first.** On 2026-12-04 the roadmap said a window fault needed the iPad mini, and the human owner asked why. `manzanero-research-ipad-mini6`, created on 2026-12-09 with the iPad mini's own size, gave the device's own refusal.
- **Asking for a hand.** On 2026-12-04 laia-LLM asked the human owner for a hand with a window the tool could not place, for the second time; the human owner said the route was already known and must be in the tool's own text for every user and agent. `ApplicationWindow.recoveryText` came that day.
- **Remembering a place.** Every command opened a session of its own and measured a window again: 79 hit tests for a split view pane on the Duo simulator, and on the iPhone Duo one `back --pid` in a pane took 86 s, long enough for the phone to lock under it three times while laia-LLM took the dark screen for an effect of `back`. The memory came on 2026-12-08. A side tile was still measured from nothing by every command, about 100 hits and 28 s on the iPad mini, until anchors came on 2026-12-10.

### Batches on a device

- A press in a pane on the iPhone Duo took 10 s over Wi‑Fi, half of it five `devicectl` calls of a second each, measured with a per-request timing trace that was not kept. The first guess, the window measurement, was a fifth of the cost. Batch reads came on 2026-12-08 (the human owner's "do 1, 2 and 3"). While building it, `chooseProcess` was found reading the selected process's tree beside a pane, which was SpringBoard's (2 s, and a second of hits measuring it as a window), and `foregroundProcess`'s question costs 48 hits when the frontmost application is not on the display.

### iPad input

- **Four contacts.** iPadOS's cancelling of four contacts moving the same way was seen on a simulator on 2026-11-21 and on the iPad mini on 2026-11-29.
- **The keyboard key and the probe's window.** On the iPad mini on 2026-11-29 holding the Hide keyboard key opened nothing. On that run two taps at the screen centre were sent on the strength of the centre hit test answering the probe; they landed in the probe, in its text field, and the window's place was then measured from the probe's own touch readout (a tap at a screen point, read back as a point of its view).

### Build and run

- `build-run` always launches (the human owner, 2026-12-10: "not ever, build-run must run").
- `build-run` came under the signal scope on 2026-11-29. Before that, SIGTERM ended the tool at once and left `xcodebuild` building to its end. On 2026-11-28 a background job of a non-interactive shell, which starts with SIGINT ignored, looked for two runs like an interrupt that had no effect.

### Composite commands

- **The slider's lead-in.** When the lead-in was one jump of 24 points the slider's hold fell at 8 or at 24 points from one drag to the next, which two rounds of correction arithmetic on 2026-11-26 could not tame; 2-point steps fixed it. System sliders acknowledged set-value without changing the app's value ([verification](../verification/simulators.md#sliders-on-a-simulator)).

### The probe app, the skill and built-in text

- `-ProbeControls` came on 2026-11-30 and `-ProbeBack` on 2026-12-02. `manzanero-research-phone` was no longer in the Mac's simulator list on 2026-12-12.
- **The MCP instructions.** A trigger test on 2026-11-30 saw no session load the skill, with or without the server, which is why the MCP server's instructions carry the skill's rules (since that day). The skill exists since 2026-11-28, and since 2026-11-29 (the human owner: "ship it") it is copied into the release archive.
- **Evidence in the binary.** On 2026-11-25 an agent reported the iPhone Duo and iPads as untried from beta.4's built-in text, a day after both had run. `NoEvidenceInBuiltInTextTests` came from that.

## Workflow

- **One place per kind of fact.** On 2026-11-26 four status pages that had to agree by hand, three changelogs and a 419 KB verification file were cut down to the present layout, at the human owner's request, and on 2026-11-27 the human owner asked for the roadmap to show achieved work again, as its Achieved section.
- **`tmp/` hidden.** The first commit ignored `tmp/` and it stayed hidden until 2026-11-18.
- **"Evidence is under tmp".** The human owner said on 2026-11-18 that `tmp/` is no record, after a day of sentences such as "Evidence is under `tmp/…`".
- **A real UDID pushed.** On 2026-11-17 the test phone's UDID was pasted into a test's expected text and pushed; removing it took a history rewrite before the first release.
- **A third-party app named.** On 2026-11-24 a FairPlay run was recorded with the app's name, profile and series in five commits, and the human owner had to ask twice for it to be taken out.
- **`README.md`.** On 2026-11-18 `git add README.md` staged nothing and a commit went out without its readme change; the file is `readme.md`.

## Delegated agents and git history

- **Why agents work one at a time on `main`.** On 2026-11-16 parallel agent worktrees, a merge commit and a later history rewrite left the day's commits showing twice in the human owner's git viewer, as if the work were at risk.
- **Device runs in subagents.** On 2026-11-30 an iPad mini run stopped at a locked screen and an Apple Watch run spent twelve minutes on a sleeping link, both in subagents.
- **`research/views`.** Until 2026-11-29 the branch was not a side line: the command had been committed on `main` and reverted there, so the branch was only a label on `main`'s own line, while AGENTS.md already called it a side line. On the human owner's word ("rewrite history") `main` was rewritten that day to leave the commit and its revert out, with the 62 local commits after them replayed unchanged in content and dates; nothing pushed was touched.
- **Prompts and size.** On 2026-11-27 the `views` research ran `lldb`, signals and scripts for two and a half hours, each prompting the human owner, who had not been warned. A first experiment that took minutes was followed by building the whole command, the largest of that session, on a plain go-ahead.

## Stuck Apple device services

- **Retries keep it stale.** On 2026-11-18 a run of retries after a wait that had already ended without clearing kept a stale connection for another half hour.
- **Paired Apple TVs.** Since 2026-11-20 an Apple TV the tool is paired with runs its accessibility commands on the tool's own tunnel.
- **The entitlement.** That `remoted` connects a client only with the entitlement the device's directory names, `AppleInternal` for the accessibility service, was read from `remoted`'s code and from the directory on 2026-11-18.
- **The Inspector's shim.** On 2026-11-19 Apple's Accessibility Inspector was seen in `remoted`'s log reaching the Apple TV 4K through the shim, with no reset of the device's connection; at first the tool opened it for opt-in checks only, with no command. On 2026-11-20 `deviceElement:valueForAttribute:` with the attribute's name as a plain string made the Apple TV's `axauditd` abort, twice; `AXAuditObjectTransportManager` then gave the attribute's form, with which requests succeed. What the route can do was measured the same day, and `press` on a physical Apple TV was built on it that day, in the order the human owner gave.
- **Never over Apple's tunnel.** On 2026-11-21 the route over Apple's tunnel left the Mac's connection stale again, and the human owner decided that an Apple TV's accessibility commands never use it.
- **The reference projects.** On 2026-11-18 one of them had already recorded, in one sentence, that `createservicesocket` is refused for the accessibility service, and it was rediscovered over an hour before anyone looked.
- **`log` in zsh.** On 2026-11-20 a "no interruption" was reported from a plain `log` call that had failed with its stderr discarded.
- **Guessed requests.** Four rounds of guessed requests to a refusing daemon decided nothing; `log show` then gave the sentence ("Client lacks privilege to interact with service"), `xcrun otool -tV` on the daemon the test behind it, and Hopper the library's side.
- **An experiment already recorded.** The same night an identity of the tool's own in the directory handshake was tried as a fix, when `docs/guides/apple-tv.md` already recorded that it had not helped on the phone.
- **Timeouts and restarts.** On 2026-11-16 a restart of the device services fixed a hang but nothing had been read, so the cause is unknown. On 2026-11-18 one device (an Apple TV) timed out alone after a run from Xcode ended, while the phone answered: the log showed `remotepairingd`'s `RSD Heartbeat … failed after 0ms` for that device every 30 seconds, and a restart of both services, with the owner's word, fixed it. It happened three times that day.

## Implementation and validation

- **The Apple TV's video.** Recording and `frames` work on an Apple TV since 2026-11-20, with an offer without resolution adaptation. Two days went to wrong causes first (a blank stream, a missing audio stream).
- **A blank stream that was not.** On 2026-11-18 the Apple TV's stream was recorded as blank from one run on a dark, still screen; two days later it turned out to be the screen, right for its first frames, in the corner of a larger frame, and a task had been planned on the wrong cause.
- **A stale binary.** On 2026-12-09 a fix was stashed to see its new tests fail, the test run rebuilt `.build/debug/manzanero` from the unfixed source, and the next simulator run read as an intermittent fault for half an hour.
- **A blind drag on a simulator.** On 2026-12-09 a corner drag sent with the keyboard up took the keyboard's own key and undocked it, and the runs after it measured a screen nobody had looked at.
- **A prompt reported unseen.** On 2026-11-17 a prompt was reported as "should now be on the phone" without a look, and the human owner had to ask for the check.
- **Control Centre from an old picture.** On 2026-11-22 a `gesture` built from an earlier screenshot tapped Control Centre twice where Wi‑Fi had been: the first tap opened Music, and the second failure was reported as the Wi‑Fi cut although Wi‑Fi was still on, until the human owner said so.
- **Waking an Apple TV.** On 2026-11-18 a pass of `readiness`, `apps`, `media-status`, `screenshot` and `screen ocr` on a sleeping Apple TV switched it on, and the television connected to it; which command did it is unknown. On 2026-12-10 a plain `devicectl device info details` woke it, and so did an `install` with no launch: the Mac's request wakes it, and nothing installs without that ([verification](../verification/apple-tv.md#what-wakes-a-sleeping-apple-tv-a-details-read-and-an-install-2026-12-10)).
- **The quiet room.** On 2026-11-20 a run started the Apple TV's system audio stream toward the Mac, and the human owner said the room stays quiet; later that day the stream itself was allowed, and the Apple TV 4K could be used again.
- **A slow, sleeping Apple TV.** After hours asleep, a first `remote home` was refused before any input ("HID service did not become ready") and a screenshot timed out, while the Mac's log showed its heartbeats answered after up to 34 seconds; a second `remote home` some minutes later woke it.
- **Sites opened unasked.** On 2026-11-17 a browser and two public sites were used without asking.
