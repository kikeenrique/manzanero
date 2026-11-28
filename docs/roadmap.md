# Roadmap

The goal is a Swift CLI with broad Apple-device inspection and control, plus an optional MCP server that shares the same operations. iPhone, iPad, Apple Watch, Apple TV and iPhone Duo are in scope; physical controls and the observe → act → inspect loop come first.

This page has two parts: what has been [achieved](#achieved), one line per capability by area, and what is [pending](#pending). [Status](status.md) is the table of what works on which kind of device; [verification](verification/readme.md) holds what was observed, with dates and versions; [decisions](decisions.md) has what the human owner decided, the items closed on purpose included. When a pending item is finished and its result is in verification, it moves to Achieved as one line under its area.

## Achieved

"Device" is real hardware, "simulator" Xcode's simulator. Each line links to the guide that describes the capability, whose own links lead to the records.

### Finding and preparing a device

| Capability | Checked on |
| --- | --- |
| Device and simulator inventory, with which devices the tool's own tunnel reaches (`devices`, `details`, `processes`) ([transport](internals/transport.md#a-tunnel-of-the-tools-own)) | Every device family; simulators |
| Readiness without input: Developer Mode, pairing, display power, passcode, a sleeping Apple TV (`readiness`) ([guide](guides/readiness.md)) | iPhone, Apple TV, Apple Watch, iPhone Duo |
| Host checks: Xcode and macOS minimums, the firewall, every private interface (`doctor`) ([reading doctor](internals/dependencies.md#reading-doctor-output)) | The Mac, also under the hardened runtime |
| A guarded wake that never enters a passcode (`wake`; on an Apple TV `remote wake`) ([guide](guides/native-input.md#waking-a-dark-display)) | iPhone with and without a passcode, Apple TV |
| Simulator lifecycle and restarts (`boot`, `shutdown`, `create-simulator`, `reboot`) | Simulators; `reboot` on an iPhone too |
| A step for a person that ends by itself when the device shows it (`handoff --until`), or at a terminal or an MCP host's form ([guide](guides/handoff.md)) | iPhone, simulators; `--until` on every family |

### Touch, buttons and keys

| Capability | Checked on |
| --- | --- |
| One contact: `tap`, `long-press`, `swipe`, `drag` (0.5 s by default), `double-tap`; delivery measured with the probe, 150 of 150 actions ([guide](guides/native-input.md)) | iPhone, iPad, iPhone Duo (both displays), Apple Watch (`tap`); simulators |
| Two to five contacts: `multi-tap`, `multi-drag`, `pinch`, timed `gesture` sequences ([multitouch](guides/multitouch.md), [sequences](guides/gesture-sequences.md)) | iPhone, iPad, iPhone Duo; simulators |
| A contact held across `batch` steps (`hold`, `release`), the steps between joining its stream ([guide](guides/gesture-sequences.md#holding-a-contact-across-steps)) | Two iPhones; a simulator |
| Touch in any orientation of the interface, and on the display the interface is on ([touch](guides/native-input.md#touch-preparation-and-dispatch)) | iPhone and iPad in landscape, iPhone Duo folded and unfolded; simulators |
| Hardware buttons, the Apple Watch's side and Action buttons (`button`) ([guide](guides/native-input.md#direct-buttons)) | iPhone, Apple TV, Apple Watch; simulators |
| Named keys with modifiers, letters, digits, punctuation and F1 to F12 (`key`) ([guide](guides/native-input.md#direct-named-keyboard-keys)) | iPhone, Apple TV; simulators, where Command-A, Command-C and Command-V select, copy and paste |
| One owner per device across processes, and quarantine after an input whose release is unknown (`clear-quarantine`) ([guide](guides/native-input.md#quarantine-after-an-uncertain-release)) | iPhone, including a pulled cable and a lost network; a simulator |

### Text and keyboard layouts

| Capability | Checked on |
| --- | --- |
| Typing in a named keyboard layout built from the Mac's own layouts (`type`, `keyboard-layouts`; MCP `type_text`, `detect_keyboard_layout`) ([guide](guides/physical-typing.md#layouts)) | iPhone in several layouts chosen in Settings, over the CLI and MCP; simulators in five |
| The keyboard type, ANSI, ISO or JIS (`type --keyboard-type`) ([guide](guides/physical-typing.md#the-keyboard-type)) | iPhone set to each of the three; simulators (ISO only) |
| Finding the layout and its keyboard type by typing a probe into a field named exactly (`detect-layout`; MCP `detect_keyboard_layout`) ([guide](guides/physical-typing.md#finding-the-layout-detect-layout)) | iPhone, over the CLI and MCP; simulators |
| Any Unicode text into a named element (`set-value`), and by the clipboard (`paste`) ([set-value](guides/simulator-input.md#unicode-text-set-value), [paste](guides/native-input.md#direct-unicode-paste)) | `set-value` on iPhone, iPad, Apple TV and the Duo, and simulators; `paste` on iPhone and the Duo |
| Press, empty, enter and read back a field in one command (`fill`, by set-value or `--keys`) ([guide](guides/direct-accessibility.md#filling-a-field-fill)) | iPhone, including a web input; a simulator |
| Typing on an Apple Watch by its on-screen keys ([guide](guides/apple-watch.md#digital-crown-and-side-button-apple-watch)) | Apple Watch; simulators in three languages |
| The software keyboard kept away while text still goes in (`settings --hardware-keyboard`): a state on a simulator; on a device while a command (`--hardware-keyboard-seconds`) or a `batch` (`on` and `off` steps) holds a keyboard service of the tool's own ([simulator](guides/device-settings.md#a-simulated-hardware-keyboard), [device](guides/device-settings.md#a-hardware-keyboard-on-a-device)) | iPhone, to its deadline, interrupted, and in batches that ended and failed, in a SwiftUI field and a web input; iPhone and iPad simulators, held forms too, and on the iPad simulator with the floating and split keyboards, in landscape and in a window |

### Accessibility

| Capability | Checked on |
| --- | --- |
| Trees and guarded actions in process: `tree`, `press`, `scroll`, `set-value`, in any orientation ([guide](guides/direct-accessibility.md)) | Every device family; simulators |
| A tree larger than its bound returned in part and marked, `--max-nodes` up to 2048 (MCP `max_nodes`), selector commands reading the whole tree or refusing; the probe's `-ProbeMany` screen to test it ([guide](guides/direct-accessibility.md#how-large-a-tree-can-be)) | iPhone and a simulator, up to 1,553 nodes |
| A tree of more values than the decoder takes listed in part instead of refused whole, and refused by every lookup ([guide](guides/direct-accessibility.md#how-large-a-tree-can-be)) | iPhone, 1,730 of 2,573 nodes; a simulator, 1,728 of 1,961 |
| A simulator's tree read only to depth 10 refused by every lookup, after one more full-depth read ([guide](guides/simulator-input.md#how-it-works)) | A simulator's Home Screen, the refusal; the second read by unit tests only |
| Selectors by identifier, label, current value or handle, exact or loose (`--match`), with `--index` for ties ([guide](guides/direct-accessibility.md#current-guarded-native-press)) | iPhone, Apple TV; simulators |
| Bounded waits up to ten minutes, `--until present`, and a timeout that says why (`wait`) ([guide](guides/direct-accessibility.md#bounded-wait-for-a-selector-condition)) | iPhone, Apple TV; simulators |
| A search through a list that loads its rows, four directions (`scroll --search`) ([guide](guides/direct-accessibility.md#searching-a-list-that-loads-its-rows---search)) | iPhone, Apple TV, Apple Watch, iPhone Duo; simulators |
| Web pages in browsers and in an app's own web view, `--pid` for a page a remote element shows and for the browser's own controls ([guide](guides/direct-accessibility.md#web-content)) | iPhone, in Safari across two sites and four content processes; simulators |
| A tap at the frame's centre for content accessibility misreads as hidden, such as a list in a panel or a system sheet over a map (`press --tap-if-hidden`) ([guide](guides/direct-accessibility.md#tapping-the-frames-centre-press---tap-if-hidden)) | iPhone in portrait and both landscapes, both sheet forms; a simulator |
| A slider dragged to a percentage and read back (`slider`) ([guide](guides/direct-accessibility.md#setting-a-slider-slider)) | iPhone, iPhone simulator |
| System overlays read and pressed: permission prompts, Control Centre by identifier ([guide](guides/direct-accessibility.md#current-native-tree-route)) | iPhone, simulators |
| Lookups in an app in a window smaller than the screen, its frames reported on the screen from SpringBoard's card for it, and a refusal that says why when the place cannot be read ([guide](guides/direct-accessibility.md#applications-in-windows)) | iPad simulator, portrait and landscape, a window in four places and behind another; under Stage Manager too, alone and with a second window on the stage |

### Pictures, video and sound

| Capability | Checked on |
| --- | --- |
| Screenshots that say why a picture is black, `screen` by tree or OCR, `ocr` of a file ([guide](guides/screen-understanding.md)) | Every device family; simulators |
| Recording in process, pictures upright, restarted after a lost stream (`record --backend coredevice`) ([guide](guides/recording.md), [recovery](internals/recording-recovery.md)) | iPhone, iPad, Apple TV, Apple Watch (H.264), iPhone Duo; simulators by `simctl` |
| The device's sound in a recording, in step to the end (`record --audio`) ([guide](guides/recording.md#sound)) | iPhone (four minutes measured), Apple TV |
| Many pictures from one stream, to files or to a pipe (`frames`, `frames --stdout`) ([guide](guides/recording.md#frames-repeated-screenshots-from-one-stream)) | iPhone, iPad, Apple TV, Apple Watch, iPhone Duo; `--stdout` on the iPhone |

### Apps, files, logs and crashes

| Capability | Checked on |
| --- | --- |
| Apps: `apps`, `launch` with arguments, environment and language, `terminate`, `install`, `uninstall`, `open-url` | Every device family; simulators |
| Build, install and launch from an Xcode project (`build-run`) ([guide](guides/build-run.md)) | iPhone, Apple TV, Apple Watch, iPhone Duo; simulators |
| An app's container, saved reports and installed profiles (`files`, `reports`, `profile`) | iPhone, Apple TV, Apple Watch |
| Unified logs for one process, a group or all, debug lines included on a device (`logs`) ([guide](guides/app-logs.md#physical-devices)) | iPhone, Apple TV, Apple Watch with Apple's logging profile; simulators |
| An app's output and its newest crash, symbolicated (`console`, `last-crash`) ([guide](guides/app-logs.md)) | iPhone, Apple TV, Apple Watch; simulators |
| Orientation, appearance and text size, VoiceOver, biometric enrolment, location, status bar, clipboard (`rotate`, `settings`, `location`, `status-bar`, `clipboard`) ([guide](guides/device-settings.md)) | iPhone, simulators |

### Other families

| Capability | Checked on |
| --- | --- |
| The Siri Remote: eight buttons, held keys, swipes, the focus in a receipt (`remote`) ([guide](guides/apple-tv.md#siri-remote-apple-tv)) | Apple TV 4K, simulators |
| Sleep and wake as checked sequences (`remote sleep`, `remote wake`) ([guide](guides/apple-tv.md#sleep-and-wake)) | Apple TV 4K |
| Seeking in Apple's player (`scrub`) ([guide](guides/apple-tv.md#seeking-in-apples-player)) | Apple TV 4K, a simulator |
| The Digital Crown (`crown`) ([guide](guides/apple-watch.md#digital-crown-and-side-button-apple-watch)) | Apple Watch, simulators |
| Fold, unfold, the hinge angle and the displays (`fold`, `unfold`, `hinge`, `displays`) ([guide](guides/iphone-duo.md#fold-iphone-duo)) | iPhone Duo simulator |
| Every command following the display the interface is on ([guide](guides/iphone-duo.md#a-physical-iphone-duo)) | iPhone Duo, folded and unfolded; its simulator |
| A natively landscape panel ([accessibility](guides/direct-accessibility.md#current-native-tree-route)) | iPad mini |

### Transport and pairing

| Capability | Checked on |
| --- | --- |
| A tunnel of the tool's own, on the cable or the network, as the default for accessibility and logs ([transport](internals/transport.md#a-tunnel-of-the-tools-own)) | iPhone, iPad |
| A pairing of the tool's own with an Apple TV (`pair`), and its tunnel ([transport](internals/transport.md#a-pairing-of-the-tools-own)) | Apple TV 4K, held over two days |
| A press by Apple's Accessibility Inspector cursor, with no reset of the Mac's connection ([guide](guides/apple-tv.md#press-by-the-inspectors-cursor)) | Apple TV 4K |
| One directory connection per tunnel, a stale connection refused before it is made worse, one retry of a read whose tunnel ended ([transport](internals/transport.md#the-cost-of-this-route)) | iPhone, Apple TV |

### Agents, MCP and batch

| Capability | Checked on |
| --- | --- |
| An MCP server over stdio sharing the CLI's parser and operations, calls ordered per device, cancellation and shutdown that clean up ([guide](guides/mcp.md)) | iPhone, Apple TV, Apple Watch, iPhone Duo; simulators |
| Several commands in one call, checked before any runs (`batch`, MCP `run_batch`) ([guide](guides/mcp.md#several-steps-in-one-call-run_batch)) | Every device family; simulators |
| Failures as categories that say whether input was sent and whether a retry is safe (`--error-format json`), an accessibility failure naming the stage it stopped at, `tree` included ([guide](guides/errors.md)) | Unit tests; seen on the iPhone, a tree's stage by unit tests only |
| Every device command planned without touching the device (`--dry-run`) | Unit tests |

### Delivery

| Capability | Checked on |
| --- | --- |
| Betas as GitHub prereleases and a Homebrew tap, Apple silicon only ([beta testing](guides/beta-testing.md)) | Installs from the tap |
| One-command release with the identifier and secrets scans, Developer ID signing and notarization on the human owner's Mac ([releasing](contributing/releasing.md#publish-a-beta)) | Every beta since v0.1.0-beta.3 |
| The build checked under the hardened runtime on every commit and before publishing ([releasing](contributing/releasing.md#the-hardened-runtime)) | CI and the release |

## Pending

### Next, in the order suggested

The order is laia-LLM's suggestion, not one the human owner set. Which hardware comes next and when to release are the human owner's to name. Nothing is left that needs neither a decision of the human owner's, nor the human owner's hands, nor an event.

1. **Decisions that open work** (each is described under [not built](#not-built)):
   - Web view inspection, second stage: whether the tool may evaluate script in a page at all, and which pages a listing may show. With them, `web pages` and a read command are about two days on a simulator.
   - `battery`: a command of its own or fields in `details`, and the word for the read-only check on the iPhone 13 mini that confirms or refutes the interface chosen on paper.
   - Whether a request beside a large snapshot gets more than 4 s ([open question](#questions-still-open)).
2. **The runs owed on simulators** ([below](#hardware-runs-owed)), which need no device.
3. **The runs owed on the iPhone 13 mini**, each of which needs the human owner's hands: a cable pulled, a passcode set, another keyboard language.
4. **The Apple TV, only if it happens again.** Error 25004 on `wake`; a `wake` that has to wait for the HID service (`hidWaits` above 0); services that take requests and answer none while the device is awake; a `remote wake` ignored seconds after a sleep; a connection gone stale. In each case collect `mise run diagnose:device-services` and the device's own logs before a restart.
5. **Waiting for something outside this repository.**
   - The `.xcappdata` export: it waits for a sample that Xcode's Devices window downloads from a phone (the human owner's step), whose `AppDataInfo.plist` keys the export then copies. No binary of Xcode 27.2, CoreDevice or `devicectl` names the format, and one written by guess could be refused by Xcode.
   - A press at a point of the first-generation Siri Remote's touch surface (a click there is not built): it needs a touch held on the touch-pad service while select is pressed, two connections at once, and waits for a case that needs it ([remote touch surface](guides/apple-tv.md#remote-touch-surface)).
   - The iPhone Duo simulator's Home Screen tree, which comes back empty: recheck on the next iOS runtime.
   - A real `profile remove` through the tool, the next time Apple's watchOS logging profile is installed.
6. **Unclassified failures, as each is met.** A failure that still reports `unclassified` gets a category when it is seen ([errors](guides/errors.md#unclassified-sites)).

### Hardware runs owed

Results go in [verification](verification/readme.md); a run leaves this list once it is recorded there.

On simulators, with no device:

- A lookup refused after its second full-depth read of a tree the simulator answers only to depth 10: the refusal was seen before that second read existed, and has been unit-tested only since ([record](verification/simulators.md#lookups-refuse-a-shallow-snapshot-2026-11-27)).
- `press`, `scroll` and `set-value` refused by the decoder's value budget: on a simulator only a `wait` reached that refusal, the others got no snapshot at all ([record](verification/simulators.md#a-tree-of-more-values-than-the-decoder-takes-read-in-part-2026-11-27)).

On the iPhone 13 mini:

- A `tree` of a screen of 3,500 elements (the probe's `-ProbeMany 3500`), now that its error names the stage: which request runs out.

- With the passcode set: `wake` and `readiness` after a restart, before the first unlock.
- The tool's own tunnel ([state](internals/transport.md#a-tunnel-of-the-tools-own)): more changes of link with `remoted`'s log read (one change in about twelve logged an interruption of `remoted`, recovered in two seconds, cause unknown), and an MCP session across a change of link.
- With a keyboard service held: the nine layouts whose ANSI and ISO tables differ that Spanish's list does not offer (Russian – PC, the two Arabic, Lithuanian – ĄŽERTY, Uzbek Cyrillic, Persian, Guarani, Kaingang, Nheengatu, Wixárika) need another keyboard language on the phone, which is a setting of the human owner's ([record](verification/iphone.md#the-keyboard-type-under-iso-and-jis-a-us-like-layout-under-jis-and-the-layouts-spanish-offers-2026-11-27)).

On the Apple TV 4K (tell the human owner before the first command; the room stays quiet):

- The tool's own pairing over a session of hours (thirty minutes is the longest so far).
- Through the accessibility shim: the cursor put on an element with `deviceInspectorFocusOnElement:`, a press of a row inside a list, a screen other than the probe's, and why one walk of ten entered the lists ([record](verification/transport.md#the-inspectors-cursor-the-whole-hierarchy-and-a-press-through-the-shim)).

On other devices, each only when the human owner names it:

- Anything outside the probe app on the iPad mini, the iPhone 17 Pro Max and the iPhone Duo, which are under privacy rules (`AGENTS.md`).
- An iPad's multitasking and windowed apps.
- `settings --hardware-keyboard` on an iPad, inside the probe; only the iPhone 13 mini has run it.
- `logs` on a device other than the iPhone 13 mini, the Apple TV 4K and the Apple Watch.
- `build-run`'s device registration, its CoreDevice UUID resolution and its cancellation.
- `type` on an Apple Watch that offers handwriting instead of keys.

#### Before and during a run

Run from the repository root with the device paired and unlocked, with `<UDID>` from `mise run cli devices`. Take a screenshot or a tree before choosing where to touch, and inspect the screen after every action; a receipt is not an effect. Do not replay an input automatically.

Stop and record the state if an input returns an error after a contact may be down, or the screen does not match what the step expects: take a screenshot and a tree before anything else. A system prompt is not a reason to stop by itself, since the tree shows it and its buttons can be pressed by label, but deciding a permission is the human owner's call.

If every query to a connected device times out, read the state of Apple's device services before restarting them (`mise run diagnose:device-services`), write what the logs show into verification, and ask before the restart.

### Questions still open

- What made Apple's device services stop answering for the phone on 2026-11-16? Nothing was read before the restart that fixed it.
- Why does a phone report a contact it released by itself (after a killed owner or a pulled cable) at `[0,0]`, and does an app take that release as a touch at the top-left corner?
- What makes the Mac's connection to the Apple TV go stale, and why does `remoted` not reconnect? It has not been reproduced since Apple's tunnel was taken out of an Apple TV's routes.
- Why did observation alone switch a sleeping Apple TV on, once?
- Which recognizer of iPadOS cancels four moving contacts, with the multitasking gesture settings off?
- With two windows on an iPad simulator, the frontmost request does not follow the window in front (taps, window controls and launches leave it as it was, in Windowed Apps and under Stage Manager), and none of the reads the session makes says reliably which window is in front; what does, beyond the status bar's app name, which no tree read shows ([record](verification/simulators.md#windowed-apps-under-stage-manager-and-the-frontmost-answer-with-two-windows-ipad-simulator-2026-11-28))?
- Should a request beside a large snapshot get more than 4 s? On the phone, with a screen of 3,500 elements, the snapshot arrives in 8 s and the centre hit or the recheck after it runs out, so `tree` fails where a lookup is answered; a tree's error names its stage since 2026-11-28 (`AX tree stage=…`), so the next run says which request it is ([record](verification/iphone.md#trees-past-512-nodes-and-past-the-decoders-value-budget-on-the-phone-2026-11-27)).

### Not built

- `mirror` (a task, not the next one, by the human owner's decision of 2026-11-27): a page served on the loopback address, with a one-time token, where a person watches a device's screen and clicks, drags and types in it. The pieces exist (the stream behind `frames`, `tap`, `key`, and the live contact stream behind `hold` for a drag that follows the mouse); the page and the mapping from mouse to contacts do not. It would hold the device's lease, so an agent in another process is refused input meanwhile, and it takes the screen from a running recording.
- `battery`, or the same fields in `details`: level, charging state and storage. Apple's `devicectl` reports none of them except a device's storage capacity, which `details` already carries ([record](verification/apps-and-logs.md#what-apples-devicectl-reports-of-battery-and-storage-2026-11-27)). The interface is chosen on paper since 2026-11-28: lockdown's battery and disk-usage values through Apple's MobileDevice framework over the Mac's own `remoted`, which no device has answered yet ([research](archive/battery-interface-research.md)). Next is a read-only check on the iPhone 13 mini, and the human owner's choice between a command of its own and fields in `details`.
- Web view inspection: Safari's tabs and an app's inspectable web views, by the Web Inspector's route. Today a page is read and acted on through accessibility only. On a simulator the route works from the project's own code since 2026-11-28: the daemon's socket listed Safari's page and the probe's, and answered one read-only `Runtime.evaluate` inside `Target.sendMessageToTarget` ([research](archive/web-inspection-research.md)). Next are the human owner's decisions on evaluating script at all and on which pages it may touch, then a read-only check of the device's `com.apple.webinspector` shim.
- `views`, parked on the branch `research/views` by the human owner's decision of 2026-11-27: the view hierarchy of the developer's own debug build, with classes, frames, constraints and a picture per layer, through a scripted `lldb` attach. The research is recorded ([simulator](verification/simulators.md#views-stage-1-one-capture-that-returns-everything-2026-11-27), [phone](verification/iphone.md#views-stage-4-a-debugger-attach-to-the-probe-on-the-phone-2026-11-27)) and the command built from it is on that branch, not on `main`. It works, in about 4 s on a simulator and 20 to 25 s on a phone with the app stopped meanwhile, but a SwiftUI screen comes out as hosting views with no view for its text, buttons or shapes, it is for debug builds only, and on a device an attach cut short can end the app. To take it up again: a UIKit app that needs it, then the branch brought up to `main`.
- `hide-keyboard` as an action: nothing the tool can send dismissed an iPhone's software keyboard in every field tried ([record](verification/simulators.md#dismissing-the-software-keyboard-on-a-simulator)); `settings --hardware-keyboard` keeps it away instead, which is built.
- Noticing a permission, Face ID or purchase prompt without being told to watch for it. A caller asks: `handoff --until gone` on the prompt's button.
- Release on the device after an input whose outcome is unknown. Quarantine is host-side only and sends the device nothing; a held key or button has never been observed and cannot be produced from the CLI.
- Accented letters in `type` on an Apple Watch: their long-press row is not in the keyboard's tree.
- Deleting a saved report, and replacing a whole app container.
- A complete assertion system.
- MCP over HTTP, and an activity view. The host controls approvals.

### Not to be built, by decision

Each is recorded with its reason in [decisions](decisions.md).

- Durable accessibility sessions: only if speed becomes a real problem. Measured on the phone, a kept session would spare 0.5 to 0.7 s of a tree's 2.6 to 3.8 s.
- The 200 ms input drain measured with the Mac under load.
- Waiting for another viewer to leave during a recording: it ends with `stopCause: another-viewer`.
- Silence as a trigger for restarting a recording.
- `settings` for `reset` (it erases the device).
- `pair` as an MCP tool or a batch step, and a profile install.
- Simulator `wake` and `paste`.
- A stapled notarization ticket, which a bare executable cannot hold.
- Anything for the Apple TV HD paired with the same Mac.
- The items [closed by triage on 2026-11-25](decisions.md#closed-by-triage-2026-11-25): reopen one only if it happens again or new equipment arrives.

### To be looked at again later

By the human owner's word of 2026-11-27; until then each stays not built.

- A permission-alert helper: today `press --label '^Allow' --match regex` answers an alert, and a dedicated command would have to guess the buttons' words in every language.
- System gestures (Home, the app switcher, the Centres, back) as commands: Home is `button home`.
- Volume, Wi‑Fi and Bluetooth (`settings` for `audio` included: volume and output are the human owner's).

## Delivery

Betas are published as prereleases on [GitHub](https://github.com/kikeenrique/manzanero/releases) and install with `brew install kikeenrique/tap/manzanero`, whose formula lives in the tap's own repository. A release is one command, `mise run release <version>`, from the human owner's terminal ([releasing](contributing/releasing.md#publish-a-beta)); it runs the identifier check, the secrets scan and the archive check itself, needs no documentation change, and its notes on GitHub say what it carries.

## Architecture constraints

Device operations communicate with Apple frameworks/APIs from this project's code or Apple executables. Non-Apple device helpers remain blocked. Use maintained general-purpose libraries where useful, and preserve attribution for implementation references ([dependencies](internals/dependencies.md)).

Keep private interfaces behind backend boundaries. Avoid automatic replay of input or a fallback that changes the operation's semantics. Surface native acceptance, observed effect and cleanup as separate facts.

A build or dry run proves planning/compilation, not hardware behavior. An item moves to Achieved only with evidence for the claimed platform, device family, transport and operation, including material failure and interruption cases. A returned receipt alone cannot establish UI effect, exact contact delivery or release.
