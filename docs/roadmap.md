# Roadmap

The goal is a Swift CLI with broad Apple-device inspection and control, plus an optional MCP server that shares the same operations. iPhone, iPad, Apple Watch, Apple TV and iPhone Duo are in scope; physical controls and the observe → act → inspect loop come first.

This page lists only what is still open. What works where is in [status](status.md), what was observed on a device is in [verification](verification/readme.md), and what the human owner decided, with the items closed on purpose, is in [decisions](decisions.md). An item leaves this page when its result is recorded in verification; nothing here is a record.

## Next, in the order suggested

The order is laia-LLM's suggestion, not one the human owner set. Which hardware comes next and when to release are the human owner's to name.

1. **The Apple TV, only if it happens again.** Error 25004 on `wake`; a `wake` that has to wait for the HID service (`hidWaits` above 0); services that take requests and answer none while the device is awake; a `remote wake` ignored seconds after a sleep; a connection gone stale. In each case collect `mise run diagnose:device-services` and the device's own logs before a restart.
2. **Waiting for something outside this repository.**
   - The `.xcappdata` export: it waits for a sample that Xcode's Devices window downloads from a phone (the human owner's step), whose `AppDataInfo.plist` keys the export then copies. No binary of Xcode 27.2, CoreDevice or `devicectl` names the format, and one written by guess could be refused by Xcode.
   - A press at a point of the first-generation Siri Remote's touch surface: it needs a touch held on the touch-pad service while select is pressed, two connections at once, and waits for a case that needs it ([remote touch surface](guides/apple-tv.md#remote-touch-surface)).
   - The iPhone Duo simulator's Home Screen tree, which comes back empty: recheck on the next iOS runtime.
   - A real `profile remove` through the tool, the next time Apple's watchOS logging profile is installed.
3. **Unclassified failures, as each is met.** A failure that still reports `unclassified` gets a category when it is seen ([errors](guides/errors.md#unclassified-sites)).

### From a session that drove a SwiftUI app on a simulator, 2026-11-26

An agent in another project used the installed beta against an iPhone simulator (iOS 27.2), on a SwiftUI app with a panel resting at a low detent over a map, and reported these. Its first three (a press refused, `visible: false`, a wait that timed out) were reproduced with the probe's sheet screen and are recorded ([record](verification/simulators.md#a-swiftui-panel-over-a-map-2026-11-26)); what is left of them is under [questions still open](#questions-still-open).

5. **`drag` needs a duration its overview does not mention**: the first call failed with "Missing expected argument '<seconds>'".
6. **`type` on a default simulator notes that the hardware layout is left to iOS** (`hw=Automatic`) although the text arrives as typed.

## Hardware runs owed

Results go in [verification](verification/readme.md), and an item is removed from here once it is recorded there.

On the iPhone 13 mini:

- A recording of several minutes with sound (the longest so far is 75 s).
- With the passcode set: `wake` and `readiness` after a restart, before the first unlock.
- The tool's own tunnel ([state](internals/transport.md#a-tunnel-of-the-tools-own)): more changes of link with `remoted`'s log read (one change in about twelve logged an interruption of `remoted`, recovered in two seconds, cause unknown), and an MCP session across a change of link.
- Web content: count how often the first read after a page load selects the browser instead of the page.
- The probe's sheet screen ([probe](internals/probe-app.md#sheet-probe)), as a system sheet and as an overlay over the map: whether the phone's accessibility misreads the list and the covered button as the simulator's does, the refusal's centre description, `wait`'s `timeoutDetail` and `--until present`.
- A `wait` of several minutes (the cap is 600 s since 2026-11-26), on the tool's own tunnel and over Apple's.
- With a keyboard service held (`KeyboardServiceProbeTests`), which makes Settings offer its Hardware Keyboard page ([record](verification/iphone.md#hardware-keyboard-layouts-on-the-phone-with-a-keyboard-service-held)): the keyboard type row (ANSI, ISO, JIS) against the thirteen layouts where the tables differ, and whether a chosen layout holds after the service is gone. Three layouts typed and were detected as chosen on 2026-11-26. Changing the setting needs the human owner's word each time.

On the Apple TV 4K (tell the human owner before the first command; the room stays quiet):

- The tool's own pairing over a session of hours (thirty minutes is the longest so far).
- Through the accessibility shim: the cursor put on an element with `deviceInspectorFocusOnElement:`, a press of a row inside a list, a screen other than the probe's, and why one walk of ten entered the lists ([record](verification/transport.md#the-inspectors-cursor-the-whole-hierarchy-and-a-press-through-the-shim)).

On other devices, each only when the human owner names it:

- Anything outside the probe app on the iPad mini, the iPhone 17 Pro Max and the iPhone Duo, which are under privacy rules (`AGENTS.md`).
- An iPad's multitasking and windowed apps.
- `logs` on a device other than the iPhone 13 mini, the Apple TV 4K and the Apple Watch.
- `build-run`'s device registration, its CoreDevice UUID resolution and its cancellation.
- `type` on an Apple Watch that offers handwriting instead of keys.

### Before and during a run

Run from the repository root with the device paired and unlocked, with `<UDID>` from `mise run cli devices`. Take a screenshot or a tree before choosing where to touch, and inspect the screen after every action; a receipt is not an effect. Do not replay an input automatically.

Stop and record the state if an input returns an error after a contact may be down, or the screen does not match what the step expects: take a screenshot and a tree before anything else. A system prompt is not a reason to stop by itself, since the tree shows it and its buttons can be pressed by label, but deciding a permission is the human owner's call.

If every query to a connected device times out, read the state of Apple's device services before restarting them (`mise run diagnose:device-services`), write what the logs show into verification, and ask before the restart.

## Questions still open

- What made Apple's device services stop answering for the phone on 2026-11-16? Nothing was read before the restart that fixed it.
- Why does a phone report a contact it released by itself (after a killed owner or a pulled cable) at `[0,0]`, and does an app take that release as a touch at the top-left corner?
- What makes the Mac's connection to the Apple TV go stale, and why does `remoted` not reconnect? It has not been reproduced since Apple's tunnel was taken out of an Apple TV's routes.
- Why did observation alone switch a sleeping Apple TV on, once?
- Which recognizer of iPadOS cancels four moving contacts, with the multitasking gesture settings off?
- A simulated hardware keyboard on an iPad simulator is untried.
- Where accessibility misreads what is drawn (a SwiftUI list in a custom panel over a map, [guide](guides/direct-accessibility.md#when-accessibility-says-not-visible)), `press` refuses what is in front and accepts a button under it, because the guards can only read accessibility's own answers. Whether the tool should offer more there (a press that taps the frame's centre when the caller says so, or a check against the picture) is the human owner's decision; nothing of the kind is built. The report's own screen, a system sheet over a map as described, read correctly in the probe: which other ingredient it had is unknown.

## Not built

- `mirror`: a page served on the loopback address, with a one-time token, where a person watches a device's screen and clicks, drags and types in it. The pieces exist (the stream behind `frames`, `tap`, `key`, and the live contact stream behind `hold` for a drag that follows the mouse); the page and the mapping from mouse to contacts do not. It would hold the device's lease, so an agent in another process is refused input meanwhile, and it takes the screen from a running recording.
- `battery`, or the same fields in `details`: level, charging state and storage. What `devicectl` reports has not been read.
- Web view inspection: Safari's tabs and an app's inspectable web views, by the Web Inspector's route. Today a page is read and acted on through accessibility only. Research first.
- `views`: the view hierarchy of the developer's own debug build, with classes, frames, constraints and a picture per layer, through a scripted debugger attach (`lldb`'s `device` commands on a device). The first step is an attach, one expression and a clean detach on a simulator.
- A hardware-keyboard setting for a physical device, built on the keyboard service the device creates on request ([record](verification/iphone.md#a-keyboard-service-created-on-the-phone-and-no-software-keyboard-to-hide)). The iPhone 13 mini does show its software keyboard under the tool, in the probe's SwiftUI field and in a web input ([record](verification/iphone.md#key-fill-slider-and-frames---stdout-on-the-phone)); whether a held service hides it there is untried.
- Noticing a permission, Face ID or purchase prompt without being told to watch for it. A caller asks: `handoff --until gone` on the prompt's button.
- Release on the device after an input whose outcome is unknown. Quarantine is host-side only and sends the device nothing.
- A complete assertion system.
- MCP over HTTP, and an activity view. The host controls approvals.
- Deleting a saved report, and replacing a whole app container.
- A click of the Apple TV remote's touch surface (item 2 of the next list).
- Accented letters in `type` on an Apple Watch: their long-press row is not in the keyboard's tree.
- `hide-keyboard` as an action: nothing the tool can send dismissed an iPhone's software keyboard in every field tried ([record](verification/simulators.md#dismissing-the-software-keyboard-on-a-simulator)). A simulator has a state instead, `settings --hardware-keyboard on`, which keeps the software keyboard away until it is switched off ([guide](guides/device-settings.md#a-simulated-hardware-keyboard)). The iPhone 13 mini shows its software keyboard in the probe's SwiftUI field and in a web input (the probe's UIKit field has none by design), and a keyboard service the device creates on request makes iOS count a hardware keyboard as attached while its connection is held ([record](verification/iphone.md#a-keyboard-service-created-on-the-phone-and-no-software-keyboard-to-hide)); no command is built on it.

## Not to be built, by decision

Each is recorded with its reason in [decisions](decisions.md).

- Durable accessibility sessions: only if speed becomes a real problem. Measured on the phone, a kept session would spare 0.5 to 0.7 s of a tree's 2.6 to 3.8 s.
- The 200 ms input drain measured with the Mac under load.
- Waiting for another viewer to leave during a recording: it ends with `stopCause: another-viewer`.
- Silence as a trigger for restarting a recording.
- A permission-alert helper: `press --label '^Allow' --match regex` answers an alert, and a dedicated command would have to guess the buttons' words in every language.
- System gestures (Home, the app switcher, the Centres, back) as presets: Home is `button home`.
- `settings` for `audio` (volume and output are the human owner's) and `reset` (it erases the device).
- `pair` as an MCP tool or a batch step, and a profile install.
- Simulator `wake` and `paste`.
- A stapled notarization ticket, which a bare executable cannot hold.
- Anything for the Apple TV HD paired with the same Mac.
- The items [closed by triage on 2026-11-25](decisions.md#closed-by-triage-2026-11-25): reopen one only if it happens again or new equipment arrives.

## Delivery

Betas are published as prereleases on [GitHub](https://github.com/kikeenrique/manzanero/releases) and install with `brew install kikeenrique/tap/manzanero`, whose formula lives in the tap's own repository. A release is one command, `mise run release <version>`, from the human owner's terminal ([releasing](contributing/releasing.md#publish-a-beta)); it runs the identifier check, the secrets scan and the archive check itself, needs no documentation change, and its notes on GitHub say what it carries.

## Architecture constraints

Device operations communicate with Apple frameworks/APIs from this project's code or Apple executables. Non-Apple device helpers remain blocked. Use maintained general-purpose libraries where useful, and preserve attribution for implementation references ([dependencies](internals/dependencies.md)).

Keep private interfaces behind backend boundaries. Avoid automatic replay of input or a fallback that changes the operation's semantics. Surface native acceptance, observed effect and cleanup as separate facts.

## Completion criteria

A build or dry run proves planning/compilation, not hardware behavior. Completion requires evidence for the claimed platform, device family, transport and operation, including material failure and interruption cases. A returned receipt alone cannot establish UI effect, exact contact delivery or release.
