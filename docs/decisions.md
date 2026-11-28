# Decisions of the human owner

What the human owner decided, by date, with what came of it. A decision here stands until a later one changes it; [the roadmap](roadmap.md) lists what was achieved and the work still open, and the standing rules that follow from these decisions are in the repository instructions (`AGENTS.md`).

## Owner decisions, 2026-11-16

| Topic | Decision | State |
| --- | --- | --- |
| Typing and keyboard layouts | `type` must work with any keyboard layout, not only the US one, on physical devices and simulators | Built: the caller names the layout (`--layout`, `MANZANERO_KEYBOARD_LAYOUT`, MCP `layout`), tables come from the Mac's own layouts ([research](archive/keyboard-layouts.md)), and a simulator's explicit layout setting is checked first. Verified on a simulator in five layouts ([verification](verification/simulators.md#keyboard-layouts-on-the-simulator)) and, for Spanish – ISO, on the iPhone 13 mini, which uses that layout on its own ([verification](verification/iphone.md#keyboard-layouts-on-the-phone)). Since 2026-11-26 other layouts and the keyboard type ran on that phone too, chosen in Settings while a keyboard service was held ([typing](guides/physical-typing.md#the-keyboard-type)) |
| Keyboard layout detection | Yes: type a short probe into a field that can be read back and work out the layout from what arrives | Built: `detect-layout` (MCP `detect_keyboard_layout`), with a probe computed from the Mac's layouts, a restored field and no setting changed ([guide](guides/physical-typing.md#finding-the-layout-detect-layout)). Found Spanish – ISO on the iPhone 13 mini and matched the setting on a simulator under four settings ([verification](verification/simulators.md#layout-detection)). US-like layouts that differ only under Option stay `ambiguous`. Since 2026-11-27 it reports the keyboard type too. Open: other phones, fields other than the probe's, MCP against a phone |
| `set-value` on physical devices | Enable it; it is wanted on phones as well as simulators | Done: enabled and run on the iPhone 13 mini ([verification](verification/iphone.md#unicode-entry-by-set-value-on-the-phone)), then in Settings and through MCP ([session](verification/iphone.md#phone-session-of-2026-11-17)), and later in a SwiftUI field. A web input acknowledges it and does not change: a limit, `fill --keys` there |
| `handoff` live test | Do it only when the owner says so | Run on 2026-11-17 at the owner's word, through the day: at a terminal, from an MCP host, and watching the device; finished that night (below) |
| Apple TV, Apple Watch, iPhone Duo | Quick research on their simulators first (all three have one installed) | Research done ([other families research](archive/other-families-research.md)); the work it proposed is built, see the next rows. Simulators only |
| Decoded-JPEG video mode in the bridge | Keep it and test it; do not remove it. Expose it as `frames`, N frames saved to a folder, for fast repeated screenshots | Tested: Apple's `AVCStreamOutput` access check refuses `manzanero` before any stream starts ([recording](guides/recording.md#the-bridges-decoded-jpeg-mode-is-refused)); passing it would need a changed default, a renamed process or a patched framework. `frames` (MCP `capture_frames`) is built on the RTP stream that recording decodes instead, and verified on the iPhone 13 mini in portrait ([verification](verification/media.md#frames-on-the-phone)). On 2026-11-17 the owner decided to remove the unused JPEG mode, and it is gone from the bridge |
| Other families: what to build | All of it: selectable Duo display, tvOS `remote`, watch `crown`, press with duplicate labels, tvOS focus and touch surface, and Duo fold | Built and run on simulators ([Apple TV](guides/apple-tv.md), [Apple Watch](guides/apple-watch.md) and [iPhone Duo](guides/iphone-duo.md)), including, since 2026-11-18, swipes on the Apple TV remote's touch surface, which the first pass found blocked ([details](guides/apple-tv.md#remote-touch-surface)). Press with duplicate labels: fixed for the TV and the Duo's row/text pairs by the hit-test client type; a label shown in both columns of a two-column layout is still ambiguous. The MCP call that sometimes got no answer right after initialization is fixed ([MCP](guides/mcp.md#calls-sent-without-waiting)). The watch's left side button is built as `button action`; keyboard input does not reach watchOS and is refused |
| Duo fold | "Folding is missing in simctl. Look how other tools do it." | Built: a vendor-defined HID event sets the hinge angle and a CoreDevice stream reads it ([fold research](archive/duo-fold-research.md)). `fold`, `unfold`, `hinge <degrees>`, reading the angle (`hinge`) and a derived posture are verified on one simulator ([guide](guides/iphone-duo.md#fold-iphone-duo)). Touch, trees, actions, waits and default captures follow the display the interface is on, verified on the inner display ([inner display](guides/iphone-duo.md#the-inner-display-unfolded)). Pipelined fold calls over MCP kept their order in five sessions, and `gesture` ran on the inner display. A physical Duo is folded by hand; it ran on 2026-11-25, every command following the display in use ([guide](guides/iphone-duo.md#a-physical-iphone-duo)) |

## Owner decisions, 2026-11-17

| Topic | Decision | State |
| --- | --- | --- |
| Release after failure | Yes to quarantine on the Mac first; the device-side release waits for the phone | Built and run on one simulator and on the phone ([guide](guides/native-input.md#quarantine-after-an-uncertain-release)). The phone ended a killed process's contact by itself. Open: a held key or button, and a lost connection |
| Decoded-JPEG video mode in the bridge | Remove it | Removed, with its `doctor` entry and the `test:media-frames` task. One recording and one `frames` run passed on the phone after the change |
| Selector index for labels without identifiers | Not now; then, the same afternoon, go ahead, once web pages showed such labels | Built as `--index` (MCP `index`) and used on the phone |
| Input sent to a locked phone | Say so in the receipt; do not refuse it | Built: `passcodeRequired` and `lockNote` in every physical input receipt ([guide](guides/native-input.md#receipts-and-partial-effects)) |
| A source for a real permission prompt | Add one to the probe app | Built: the permission probe ([guide](internals/probe-app.md#permission-probe)) |
| The MCP handoff form | The checkbox, then a required choice, were both rejected as confusing; the wording had to agree with the device's own prompt | No fields, three lines, the host's Accept and Decline as the answer ([guide](guides/handoff.md#mcp-flow)) |
| A handoff without a form | Yes: watch the device for the step and end by itself, with a timeout | Built as `handoff --until` and run on the phone for a prompt, an unlock, a pairing and the passcode gate ([guide](guides/handoff.md#watching-the-device---until)) |
| The test phone's default browser | Safari | Changed from Chrome through Settings on 2026-11-17 |
| `press` on an element partly off the display | Yes | Built: the centre must be on the display and hit the element itself ([guide](guides/direct-accessibility.md#current-guarded-native-press)). Run on the phone on 2026-11-22 with the probe's zooming web field |
| A selector for elements with neither label nor identifier | Yes, by value | Built as `--with-value` (MCP `by: value`) for `press`, `scroll`, `set-value`, `wait` and `handoff --until`, and run on a simulator ([record](verification/iphone.md#selector-by-value-detect-layout-index-masked-read-back-and-the-display-note)), then on the Settings search field on the phone on 2026-11-22 |
| One tree for a browser and its page | No graft; let `--pid` name the browser | Built: a selector action accepts the PID of the process hosting the display-centre one ([guide](guides/direct-accessibility.md#web-content)). Unit-tested; pages in browsers on the phone are read and pressed without it |
| An offer that asks for RTCP feedback | One time-boxed experiment; drop keyframe requests if it stays `disabled` | Run: the phone still negotiated `disabled` and the recording was normal ([record](verification/media.md#an-offer-that-asks-for-rtcp-feedback)). Keyframe requests are dropped; recovery is to be a stream restart |
| Finishing handoff | "Now and for all" | Done that night on the phone and a simulator ([timeout and simulator](verification/handoff.md#handoff-watch-a-timeout-on-the-phone-and-runs-on-a-simulator), [with the owner](verification/handoff.md#the-last-handoff-runs-on-the-phone)). A second host and a real biometric prompt were [closed by triage](#closed-by-triage-2026-11-25) |

## Owner decisions, 2026-11-18

| Topic | Decision | State |
| --- | --- | --- |
| Debug-level logs from a phone (`os_trace_relay`) | Look before deciding: read what the service advertises, then one bounded stream | Both done: a plain shim, not RemoteXPC and not encrypted, and a stream that delivered the probe app's debug lines over the native tunnel ([record](verification/apps-and-logs.md#the-log-relay-on-the-phone)) |
| `logs` for physical devices | Mark it as a pending task | Built on 2026-11-20 on the log relay ([guide](guides/app-logs.md#physical-devices)) |
| The test phone's UDID in a test file | Replace it and rewrite history, then scan | Done before any tag existed: 11 commits have new IDs, and the scan found nothing ([audit](contributing/public-readiness.md)). The owner force-pushed |
| First beta | Publish | v0.1.0-beta.1, a prerelease, published by the owner's tag; formula in the tap; installed with Homebrew on the development Mac ([record](verification/distribution.md#first-beta-published)) |
| `tmp/` in the ignore file | Remove it: `tmp/` is never ignored, in any project | Done; the release task's clean-tree check leaves `tmp/` out |
| A physical Apple TV | Use the Apple TV 4K, and get it working | Trees, focus and the remote work there ([guide](guides/apple-tv.md#a-physical-apple-tv)); [what is left](roadmap.md#hardware-runs-owed) |
| The tvOS probe on the device | The human owner installs it from Xcode; no provisioning change by the tool | Installed once, in its first version |
| Restarting Apple's device services when the Apple TV stops answering | Restart them, each time on the human owner's word | Done twice; the cause is still unknown |
| The Apple TV HD | Discarded for this tool: it runs tvOS 26.6 and is not compatible with 27 | Not to be used or planned for; the Apple TV 4K is the one physical Apple TV |
| Simulators first | Settle what a simulator can settle before going back to the device | A fault in `scroll` on tvOS found and fixed, and `scroll --search`, `remote --hold` and `batch` built and run there |
| Commands the tool lacks | List them in this roadmap as tasks, without comparisons | [Commands to add](roadmap.md#not-built) |
| Working files under `tmp/` | They are disposable; never cite them as a record | The documents no longer point at them, and the instructions say so |
| Intel | Do not distribute for Intel: the tool needs Xcode 27 or later, which is Apple silicon only and needs macOS 26.6 or later | Built for the next beta: deployment target 26.6, one arm64 archive, a formula with the architecture and Xcode 27, a `doctor` requirement ([record](verification/distribution.md#apple-silicon-only-xcode-27-and-macos-266)). The tap's beta.1 formula was corrected the same day and passed `brew style`, `brew audit` and a reinstall ([record](verification/distribution.md#the-taps-formula-apple-silicon-only)). Every beta since carries it |

## Owner decisions, 2026-11-19 and 2026-11-20

| Topic | Decision | State |
| --- | --- | --- |
| The stale connection | Fix it; first build the two mitigations and a port file across processes | Built: the directory is read once per tunnel and a stale connection is refused ([transport](internals/transport.md#the-cost-of-this-route)) |
| A tunnel of the tool's own | Go with Apple's MobileDevice framework and lwIP, cable first; it is expected to work with or without the cable | Built, and it works both ways on the iPhone 13 mini ([transport](internals/transport.md#a-tunnel-of-the-tools-own)) |
| How lwIP is packaged | A fork with a Swift-package branch, depended on by address; no submodule and no source in this repository | Done: `kikeenrique/lwip`, pinned by tag ([dependencies](internals/dependencies.md)) |
| The tunnel as the default | Yes, now: "that's our purpose" | Done; `MANZANERO_OWN_TUNNEL=0` turns it off |
| A command whose tunnel ends under it | Retry once for `wait` and `tree`; never for a command that sends input | Built and seen on the phone, three times of three |
| The MCP server | Keep it in process; no subprocess per call | Unchanged: its order of calls, handoff pause, cleanup and kept tunnel depend on one process |
| `remote --hold` on a device | Try it | Keys hold; a held Home is refused, as it failed and Apple's Device Hub does not do it either |
| Which devices the tunnel reaches | Show it in `manzanero devices` | Done: `ownTunnel` per device and a list after the JSON; since 2026-11-21 it also reads `paired` for a device the tool paired with itself |
| Recording on the Apple TV | Add a task to start the audio stream too | Tried on 2026-11-20: it changes nothing. The cause was the resolution adaptation this tool's offer carried; without it recording and `frames` work ([record](verification/media.md#the-apple-tvs-video-fixed-an-offer-without-resolution-adaptation)) |
| The Inspector's way to accessibility | Run the experiment | Run: the connection opens, an element's attributes are read, the cursor walks and a press works; a tree does not ([record](verification/transport.md#the-inspectors-cursor-the-whole-hierarchy-and-a-press-through-the-shim)). The human owner chose `press` on it; built on 2026-11-20 ([record](verification/apple-tv.md#press-by-the-inspectors-cursor-on-the-apple-tv-4k)) |
| The Apple TV's room | It stays quiet: no audio started or played, no volume key; a video check is made on the tvOS probe's still screen | In `AGENTS.md`; kept in every run since |
| A list screen in the iOS probe and a phone simulator of the project's own | Go ahead | Built: `-ProbeList YES`, `manzanero-research-phone` ([probe](internals/probe-app.md#list-probe)) |
| How to fix the Apple TV's video | Read Apple's receiver first, on the Mac | Read; the fix was in this tool's offer, and recording works ([record](verification/media.md#the-apple-tvs-video-fixed-an-offer-without-resolution-adaptation)) |
| The Apple TV | "I want to have Apple TV finished": go on everything pending there | Done: every command ran, recording, `frames` and the swipes work, the device sleeps and wakes by command, and since the pairing below its accessibility commands run on the tool's own tunnel ([what is left](roadmap.md#hardware-runs-owed)) |
| A status table | One table of commands by platform, device or simulator, and state | [Status at a glance](status.md) |
| History before the push | Join the commits of one task; no merge of the six tunnel commits at first, then join them at 16:52 | Done; a single line on `main` |
| What is pending on the Apple TV | "Go on with topic 5", then "I want to finish all Apple TV pending things" | The small ones, sleep and wake, the pairing and sound, all done on 2026-11-20 |
| How `remote sleep` finds Power Off | By an accessibility tag, not by words read off a picture | Done: the identifier `sleep` in the system UI process's tree |
| `remote sleep` | "This command shall work", after being told a selector action may not name the system UI process | The guard is opened for that one process and that one command (`overlayProcess`); sleep is an accessibility press, with no select. `--pid` is unchanged |
| `open-url` | Add support for it to the probe apps | Both probes register a scheme and show the URL; run on the Apple TV and on a simulator |
| Accessibility on the Apple TV without the reset | "OK, try it": a pairing of the tool's own | Built as `manzanero pair` and a paired tunnel; every accessibility command ran on it |
| Sound in a recording | Yes, and not only for the Apple TV | Built as `record --audio`; run on the iPhone 13 mini and the Apple TV 4K |
| The device for the first sound runs | The iPhone 13 mini | Used, with the human owner at the phone for the Device Hub comparison |
| The device's audio stream and the quiet room | Allowed for implementation and whenever the command asks for it | `AGENTS.md` changed: the stream is allowed; playing audio in the Apple TV's room and volume keys still need a word each time |
| Unmuting after a recording starts | Asked whether the tool can | No: the mute seen was the TV app's own player reacting to the capture, which other apps do not do; recorded as a limit |
| The phone session and `logs` | "Go ahead with 2 and 3", then "go ahead with" the iPhone 13 mini | Done the same evening ([record](verification/iphone.md#phone-session-of-2026-11-20-a-table-row-a-moving-stream-open-url-and-logs)); the iPhone's video offer is left unchanged, since its stream was whole |
| A relaunch during `logs` (E) | "When the app finishes the log too": a one-process capture ends with its process; no reopening | Built: `stopReason: processEnded` |
| Which processes `logs` takes (L) | One, a group or all, with filters, as other log tools do; up to 600 seconds on a device | Built and run on the phone and a simulator |
| The pairing code, which follows idevice's | Keep the Swift reimplementation, with idevice's notice shipped; no dependency on the library | Unchanged ([dependencies](internals/dependencies.md)) |
| The order of a press on an Apple TV | The tool's own tunnel first, then the Inspector's cursor, then Apple's tunnel | Built (`InspectorRoute.pressInOrder`); the first two ran on the Apple TV 4K on 2026-11-21, and the third was removed that day ([decision](#owner-decisions-2026-11-21)) |

## Owner decisions, 2026-11-21

| Topic | Decision | State |
| --- | --- | --- |
| The pending tasks | In order, without hardware runs or sound work, with a completeness run on the iPad, Apple Watch and iPhone Duo simulators; laia-LLM's recommended options where a choice was open | Done |
| Runs on the iPhone 13 mini and the Apple TV 4K (3rd generation) | Go ahead; the Apple TV once it is free | iPhone done ([record](verification/iphone.md#phone-session-of-2026-11-21-the-days-new-commands-landscape-and-a-recording)); the Apple TV ran on the following days |
| Changing the phone's settings to check `settings` | Allowed | Read, changed and put back exactly |
| The dead `manzanero` host on the Apple TV | laia-LLM removes it | Removed; the live pairing still verified afterwards |
| The night's work | "Go ahead with other tasks not requiring physical devices", then the iPhone with no help, then the cable, Device Hub, Safari and sound checks with the human owner at the phone ("all but the release") | Done |
| Safari on the phone | Use it, with a `data:` test page | Ran; recorded with the phone session |
| Stopping the Apple TV's recording from outside, then its leftover stream | "Stop the Apple TV recording now", then option 1: end the leftover stream with a one-frame `frames` run | Stopped; the leftover stream replaced and ended; `record` handles interrupts since |
| The probe's beeps on the phone | Allowed with the human owner at the phone; stopped at the human owner's word, then allowed again for the sound fixes | The probe closed after each run |
| Silence as a sign of a lost recording stream | "Measure the Apple TV now before deciding", then option b: not on any device | Unchanged: silence holds the picture; the liveness check catches a session that has ended. The measurement found a still Apple TV screen silent after five seconds, and a restart it caused through its repeated packet, fixed ([record](verification/media.md#the-apple-tvs-still-screen-and-a-restart-it-did-not-need)) |
| `--pid` for a page inside a simulator's browser | "OK to add new rules for simulator", after "don't assume Safari works as Chrome" | Built: on a simulator `--pid` may name a process the foreground application shows in a remote element; `press --label Send --pid <page>` pressed a Safari page's button ([record](verification/simulators.md#safari-on-a-simulator-by-selector)). Taps and `type` had worked on that page all along |
| Text entry on a watch | B1: `type` taps the on-screen keyboard's keys; B2 (accents, symbols, more keyboards) later. Then, the same evening: accents are not to be built, "too complex", since their long-press row is not in the tree | B1 built; an external-keyboard route was looked for and not found ([other families](guides/apple-watch.md#digital-crown-and-side-button-apple-watch)) |
| Sound in simulator recordings | Out of scope while Apple's tools give none: simulator recordings stay silent; no capture of the Mac's own audio | Unchanged: `simctl recordVideo` records no sound |
| Recording recovery after a pulled cable failed to recover | A: wait for the device and stop the tool's own lost stream by its identifier; B: keep what was captured as a partial movie | Both built; B and then a full recovery seen on the iPhone 13 mini ([design](internals/recording-recovery.md#changed-after-that-check-waiting-for-the-device-and-keeping-what-was-captured)) |
| Apple's tunnel for an Apple TV | "This route that blocks the Apple TV must be disabled or the code removed; it is not viable", after it left the connection stale again; and restart the two services | Removed from an Apple TV's routes: its accessibility runs only on the tool's own tunnel and a press may still go by the Inspector's cursor; `remotepairingd` and `CoreDeviceService` restarted, which cleared the state ([record](verification/apple-tv.md#the-press-order-on-the-apple-tv-4k-and-a-stale-connection)) |

## Owner decisions, 2026-11-22

| Topic | Decision | State |
| --- | --- | --- |
| An interrupted recording's movie | "ok": keep it as partial, as `frames` keeps its frames | Built: kept at the destination, exit 130/143, its path on stderr |
| Another viewer taking a recording's screen | "No, end it with reason" | Built: the recording ends as `partial` with `stopCause: another-viewer`, no retry and no wait |
| Web content, the rest, and the phone checks owed | "Go ahead with 5, 6" | Done |
| Using Settings on the phone, and pulling the cable | "ok" | The search field, a secure field (the sheet cancelled) and the cable pull ran |
| Losing the network during input | The tool to switch the phone's Wi‑Fi off itself | Done by one `gesture` in Settings; Wi‑Fi switched back on over the cable afterwards |
| The iPhone tasks: landscape-right, a zoomed web field, the network loss, sound recovery | "go", then "ok" for sound recovery and the beeps "at the volume as it is now" | All four done; the probe closed at the human owner's request |

## Owner decisions, 2026-11-23 and 2026-11-24

| Topic | Decision | State |
| --- | --- | --- |
| Signing and notarization | Developer ID signing and notarization on the human owner's Mac only; CI builds and leaves a draft | Built into `mise run release` ([delivery](roadmap.md#delivery)) |
| An agent's report on the Apple TV | Add its items, after asking whether a black capture can tell that a player is on screen; then "go ahead with 34" and "keep going" | Items 34 to 37 built on 2026-11-23 and run on the Apple TV 4K on 2026-11-24 |
| What to work on next | `hold` on a simulator and a click of the Apple TV remote's touch surface, then durable sessions and element handles | `hold` and handles built; a click of the Apple TV remote's touch surface looked at and left for a case that needs it |
| Durable sessions | First "keep device connections"; on 2026-11-24, after the measurement, "not now" | Not built: only if speed becomes a real problem |
| Protected video without DRM | The simulator plays no DRM video, so another approach | The tvOS probe's layer that prevents capture; the device, not a simulator, shows its effect |
| VoiceOver's notification prompt on the phone | "No permitir" | Answered so on 2026-11-24 |
| FairPlay video | A third-party streaming app and a series, chosen by the human owner, with its sound | Run on 2026-11-24 ([record](verification/apple-tv.md#fairplay-video-on-the-apple-tv-4k)) |
| `wake` on error 25004 | "Ok", on laia-LLM's recommendation: press Home once, as on a sleeping device | Built and unit-tested; the error has not been seen since, and is looked at again only if it comes back ([roadmap](roadmap.md#next-in-the-order-suggested)) |
| A command to seek | "Yes, try it", then in the same streaming app | `scrub` built and run on a simulator, the Apple TV 4K and that app |
| App names in the records | "Make it app generic": no third-party app, account, profile or title in docs, tests or commits | Docs and history rewritten; a rule in `AGENTS.md` |
| Biometrics on the phone | "Go ahead", after the plan | Ran: no biometric type for `devicectl` on the phone; the result now says nothing changed |
| A restart of the hung Apple TV | Restart it | Done; it cleared the hang |
| Playback in the Apple TV's room | Apple's Music app, then the tvOS probe's tone, with the human owner listening | Protected audio is left out of the stream; the tone records whole |
| The Apple TV in another language | "Change the device to another language, now" | Spanish, then back; `remote sleep` works there |
| The iPad mini (6th generation) | Top privacy restrictions: ask before everything; then every probe-only task approved, and the probe uninstalled afterwards | Ran inside the probe only; a rule in `AGENTS.md` |
| The Apple Watch | A watchOS probe of the project's own; run inside it; ask before provisioning updates (none were needed); build `type` and `crown` for a real watch; uninstall the probe | All done |

## Owner decisions, 2026-11-25

Decided on the afternoon of 2026-11-25: the Duo's commands beyond the probe were run on the human owner's word. Later that evening the human owner extended the simulator's `--pid` rule (a process the foreground app's remote element shows) to phones and iPads, not an Apple TV, and confirmed the triage of the lower-priority items ([closed by triage](#closed-by-triage-2026-11-25)). Later that day: the input drain is not to be measured with the Mac under load. The human owner installed Apple's watchOS logging profile on the Apple Watch for one `logs` run, and laia-LLM removed it from the Mac afterwards (`devicectl device profile remove`) and restarted the watch; `reboot` was built for every device and simulator at the human owner's request.

Decided on 2026-11-25: the paired iPhone Duo has the iPad mini's privacy restrictions: the probe app only, captures deleted after reading, nothing it showed in the docs; later that night, work inside the probe needs no question, and anything beyond it still does.

### Closed by triage, 2026-11-25

The human owner confirmed on 2026-11-25 that these lower-priority items are closed. Each stays in its record; reopen one only if it happens again or new equipment arrives.

| Item | Why it is closed |
| --- | --- |
| One Settings tap with no effect (2026-11-16) | It came before the 200 ms input drain; since then 150 of 150 and 70 of 70 planned touches arrived on two phones |
| Intermittent recording startup failures | One was traced to the macOS firewall, which `doctor` reports; none has recurred. Reopen if one does |
| An unconfirmed subscription stop, three in about thirty selector commands | No harm was ever seen; it would matter only for durable sessions, which are shelved |
| A passcode change that dropped the pairing once | A one-off caused by a person's action; nothing the tool can do about it |
| A tree-diff mode in the touch runner | Meant to catch missed taps, and none have been missed since the drain |
| Following a device turned during a capture | Rare; a capture keeps the turn it started with, as [recording](guides/recording.md) says |
| `set-value` on a web input | A limit of web inputs: `press` and then `type` work there |
| Keyboard layouts on a phone, ANSI or ISO tables, `detect-layout` on another layout | Blocked until a physical keyboard is attached to the phone; the Mac-side tables are tested on simulators. Reopened on 2026-11-26, when a keyboard service held on the phone made Settings offer its Hardware Keyboard page, and run ([typing](guides/physical-typing.md#the-keyboard-type)) |
| Simulator `wake` and `paste` | `wake` has no meaning on a simulator, and `set-value` enters any Unicode text there |
| A second MCP host, a real biometric or purchase prompt on a device, and whether a host removes a withdrawn form | Need other equipment; the simulator raises and answers a real Face ID prompt |
| `pair` from an MCP host | `pair --pin-file` already serves an agent; `pair` is not an MCP tool by design |
| A `remote wake` ignored right after a sleep | Seen once; the Apple TV's "only if it happens again" item covers it |
| The stale-connection error never seen on a device | Built and unit-tested; nothing to do until a stale state recurs |
| The centre-hit fallback on the Duo simulator's inner display | A path for a simulator that reports no frontmost application; never provoked, and unit-tested |
| A letterboxed app whose window is not centred on the Duo's inner display | Never seen: iOS centres a portrait-only app's window there |

## Owner decisions, 2026-11-26 and 2026-11-27

| Question | Decision | What came of it |
| --- | --- | --- |
| The documentation's shape (2026-11-26) | Delete the lists of what was done; use subfolders | `docs/` has `guides/`, `internals/`, `contributing/`, `verification/` and `archive/`, one status page and a roadmap of open work only ([rule](contributing/documentation.md)); the roadmap carries achieved work again since 2026-11-27 (below) |
| Hiding a device's keyboard by standing in for an external keyboard (2026-11-26) | Try it on a simulator, then on the iPhone 13 mini | `settings --hardware-keyboard` for simulators; on the phone a keyboard service created on request makes iOS count a keyboard as attached ([record](verification/iphone.md#a-keyboard-service-created-on-the-phone-and-no-software-keyboard-to-hide)) |
| Changing the phone's hardware-keyboard layout for a check (2026-11-26) | Allowed for that run | Three layouts typed and were detected as chosen, and the setting was put back ([record](verification/iphone.md#hardware-keyboard-layouts-on-the-phone-with-a-keyboard-service-held)); each later change needs the human owner's word again |
| A press where accessibility reports a drawn element hidden (2026-11-27) | Build it, as an explicit flag only | Built as `press --tap-if-hidden` and run on a simulator and the iPhone 13 mini, portrait and both landscapes ([guide](guides/direct-accessibility.md#tapping-the-frames-centre-press---tap-if-hidden)); a plain `press` keeps its guards |
| A reply to the session that reported the six problems (2026-11-27) | None | Not sent |
| `mirror`, a page to watch and drive a device (2026-11-27) | A task, not the next one | Listed under the roadmap's [not built](roadmap.md#not-built) |
| The first experiment toward `views` (2026-11-27) | Run it | Run on a simulator: three attaches of three printed the probe's hierarchy and detached cleanly ([record](verification/simulators.md#a-scripted-debugger-attach-to-the-probe-toward-views)); the next steps are in the [roadmap](roadmap.md#not-built) |
| The `views` command, once built (2026-11-27) | Park it on a research branch | The command is on the branch `research/views` and not on `main`; its research records stay on `main`, and the [roadmap](roadmap.md#not-built) says what would bring it back. It took two and a half hours to build and gives little on a SwiftUI screen |
| System gesture commands, a permission-alert command, and volume, Wi‑Fi and Bluetooth (2026-11-27) | Later | They stay not built until looked at again |
| Pushing and releasing (2026-11-27) | Not yet | The commits since 2026-11-25 stay local |
| The keyboard type for typing (2026-11-27) | "A with B": `detect-layout` works out the keyboard type, and `type` takes it as an option | `detect-layout` compares every layout under ANSI, ISO and JIS and reports the type with the layout, or says it does not matter; `type`, `fill --keys` and MCP take `--keyboard-type` / `keyboard_type`, ISO by default and unchanged without it ([typing](guides/physical-typing.md#the-keyboard-type)). A simulator always applies ISO. On the phone Latin American was then named with ANSI, ISO and JIS as set, and a US-like layout typed exactly under JIS ([record](verification/iphone.md#the-keyboard-type-under-iso-and-jis-a-us-like-layout-under-jis-and-the-layouts-spanish-offers-2026-11-27)) |
| The runs owed on the iPhone 13 mini (2026-11-27) | Run all of them, setting changes put back, the probe's tone at the volume as it was, and one Apple page in Safari | Run that day: the sheet screen, `press --tap-if-hidden` in both landscapes, waits of four and ten minutes, `drag` and `swipe` without a duration, four minutes of recording with sound, the first reads after page loads on Apple's site, and the keyboard type under ANSI, ISO and JIS ([iPhone record](verification/iphone.md#the-probes-sheet-screen-on-the-phone-2026-11-27)). What is still owed there is in the [roadmap](roadmap.md#hardware-runs-owed) |
| Simulators (2026-11-27) | Do not reboot or shut down a simulator unless the task needs it | A standing rule in `AGENTS.md` |
| The roadmap (2026-11-27) | Show achieved tasks and pending again | The roadmap has an Achieved section, one line per capability by area, beside what is pending; it is not a dated log, and verification still holds the records and git the history ([roadmap](roadmap.md)) |
| A hardware-keyboard setting for a device (2026-11-27) | Build it: first check that a held keyboard service takes the phone's software keyboard away, then build on it | It does ([record](verification/iphone.md#the-software-keyboard-and-a-held-keyboard-service-in-the-probes-swiftui-field-2026-11-27)); built as `settings --hardware-keyboard` held in the foreground (`--hardware-keyboard-seconds`) or between `batch` steps, run on the iPhone 13 mini ([guide](guides/device-settings.md#a-hardware-keyboard-on-a-device)) |
| What a report holds (2026-11-27) | What was done and found, and what needs the human owner's decision; not the pending list each time, which the roadmap holds | A standing rule in `AGENTS.md` |
| Six help texts that no longer said what the tool does (2026-11-27) | Correct them | Corrected: `hold`, `batch` and `run_batch` (a held contact on a simulator too), `--pid` (a remote element's process on a phone or iPad), `frames` (pictures turned upright), `doctor`'s `accessibility-shim` entry, `key` on a physical watch, and `detect-layout`, which now refuses `--match` instead of dropping it |
| Topics 2, 3.2 and 3.3 of laia-LLM's pending list (2026-11-27) | Do them | Done that day: the tree's bound (below), MCP typing and the system sheet over the map on the iPhone 13 mini ([record](verification/iphone.md#mcp-type_text-and-detect_keyboard_layout-with-a-layout-and-the-system-sheet-over-the-map-2026-11-27)), a simulated hardware keyboard on an iPad simulator ([record](verification/simulators.md#a-simulated-hardware-keyboard-on-an-ipad-simulator-2026-11-27)), and what `devicectl` reports of battery and storage ([record](verification/apps-and-logs.md#what-apples-devicectl-reports-of-battery-and-storage-2026-11-27)) |
| `battery` (2026-11-27) | Not built, for want of data | `devicectl` reports a device's storage capacity, which `details` already carries, and no battery level, charging state or free space; another interface would have to be chosen first ([roadmap](roadmap.md#not-built)) |
| How a tree larger than its bound is returned (2026-11-27) | Left to laia-LLM, who chose a partial tree, marked, that selectors never use | Built as `tree --max-nodes` (512 by default, at most 2048; MCP `max_nodes`): a larger tree comes back in part with `truncated` and `truncation`, and every command that looks an element up reads the whole tree up to 2048 nodes or refuses ([guide](guides/direct-accessibility.md#how-large-a-tree-can-be)) |
| The two limits of the tree, and the runs owed on the iPhone 13 mini (2026-11-27, evening) | "Go ahead task by task" | Done: lookups refuse a simulator's snapshot read only to depth 10, the decoder stops before its value budget and `tree` lists that part (`truncation.valueLimited`), and on the phone trees past 512 nodes and past the budget, and `settings --hardware-keyboard` in a web input ([simulators](verification/simulators.md#a-tree-of-more-values-than-the-decoder-takes-read-in-part-2026-11-27), [phone](verification/iphone.md#trees-past-512-nodes-and-past-the-decoders-value-budget-on-the-phone-2026-11-27)) |
| The Safari runs on the phone and three small faults (2026-11-27, night) | Go ahead, with no site named; laia-LLM kept to two of Apple's own, `www.apple.com` and `www.swift.org` | Run: Apple's iPhone page in part and whole, a press on Safari's own controls, first reads into new content processes ([record](verification/iphone.md#safari-on-the-phone-apples-iphone-page-the-browsers-own-controls-and-loads-into-new-content-processes-2026-11-27)); `batch`'s help corrected, a test's grace timer removed, and which request runs out on a very large screen recorded |
| Every task that needs no physical device, implementations by a delegated agent (2026-11-28) | Go ahead | Done: a failed `tree` names its stage, Command chords on a simulator answered, the iPad simulator's keyboards run, lookups in a windowed app on the iPad simulator fixed, and two researches from sources and a simulator, for `battery` ([research](archive/battery-interface-research.md)) and for web view inspection ([research](archive/web-inspection-research.md)). laia-LLM left out `mirror` (its picture comes from a device's stream), the 4 s allowance (only a phone can confirm a change) and what has no design yet |
| The length of the pending list (2026-11-28) | Go ahead with laia-LLM's triage and with everything that can be done now | Triaged that day (below); `slider --pid`, the `battery` check and command, and a second stage of web view inspection on a simulator started, with laia-LLM's two cautious choices where nothing was decided: `battery` as a command of its own, and web view inspection without free script evaluation and refused on a device |
| `slider --pid` (2026-11-28) | Go ahead: a tree read with `--pid` may read the display | Done: a `--pid` tree reads the display once and reports it as `display`, with no selection or recheck; a failed read leaves the tree without it and says why in `displayUnavailable`, laia-LLM's choice so that a `--pid` tree that worked before does not start to fail on a dark display ([guide](guides/direct-accessibility.md#current-native-tree-route)) |
| `battery`'s receipt (2026-11-28) | A command called `battery` that reports free space makes no sense: `battery` is the battery alone and storage is a command of its own; a device without a battery says so plainly, not with a battery section that says `present: false` | Done: `battery` reads `com.apple.mobile.battery` only, with `status: no-battery` and "This device has no battery." when the device says `HasBattery` false, and `status: not-available` when the answer cannot tell; `storage` (MCP `read_storage`) reads `com.apple.disk_usage` only; the partial receipt is gone. Both read on the iPhone 13 mini ([record](verification/apps-and-logs.md#battery-and-storage-as-two-commands-on-the-phone-2026-11-28), [battery](guides/battery.md), [storage](guides/storage.md)) |
| Web view inspection (2026-11-28) | Asked what it is worth, since people building websites have other tools: keep `web pages` and `web read` as they are | They stay, for simulators only and with the tool's fixed reads. Nothing more is built on it: no evaluation of a caller's script, no acting on a page and no device stage, until someone asks. The opt-in Web Inspector test is kept. laia-LLM had put the commands in the plan on a general go-ahead and had overstated their worth: what they add to accessibility is a page's full URL, its ready state and its text in one read ([guide](guides/web-pages.md)) |
| `details` (2026-11-28) | Tied to Apple's command, no extras | `details` stays what `devicectl` answers; battery and storage facts are read with `battery` and `storage` only |
| More about the battery than its level and charging state (2026-11-28) | A diagnostics command, added now, and `battery` points to it | Built that day, after a read-only check on the iPhone 13 mini answered: `diagnostics battery` (MCP `read_battery_diagnostics`), the battery's cycle count, design, maximum and current capacity, voltage and current from the power-source entry the diagnostics relay returns for its one fixed request, with a pointer in `battery`'s receipt (`more`) and help ([guide](guides/diagnostics.md), [record](verification/apps-and-logs.md#the-diagnostics-relays-power-source-entry-on-the-phone-2026-11-28)). The phone's entry has no temperature; reading the entry that carries it would be a second fixed request, not built |
| Which of two windows is in front on an iPad simulator (2026-11-28) | Option A of four: leave it, and name the application with `--pid` | Nothing built: the simulator's frontmost answer does not follow the window in front and nothing the session reads says which is; a tree and lookups with `--pid` are placed in their window ([simulator input](guides/simulator-input.md#observed-limits)). Using the order of SpringBoard's cards, reading the status bar's name off a picture, and refusing without `--pid` were the options not taken |

### Closed by triage, 2026-11-28

On the human owner's go-ahead of 2026-11-28, after the pending list stood at 39 lines of which 10 were tasks. Each stays in its record; reopen a question if it happens again, a capability when someone asks for it.

| Item | Why it is closed |
| --- | --- |
| What made Apple's device services stop answering for the phone on 2026-11-16 | Nothing was read before the restart that fixed it, and it has not happened to the phone again; the rule to read the logs first stands in `AGENTS.md` |
| A contact a phone released by itself, reported at `[0,0]` | Seen only after a killed owner or a pulled cable; no app was seen to take it as a touch |
| The Mac's connection to the Apple TV going stale, and `remoted` not reconnecting | Not reproduced since Apple's tunnel was taken out of an Apple TV's routes on 2026-11-21 |
| Observation alone switching a sleeping Apple TV on | Once, on 2026-11-18; the rule to tell the human owner before the first command stands |
| Noticing a permission, Face ID or purchase prompt unasked | A caller asks with `handoff --until gone` on the prompt's button |
| A release on the device after an input whose outcome is unknown | A held key or button has never been observed; quarantine on the Mac covers the case |
| Deleting a saved report, and replacing a whole app container | Nobody has asked for either |
| A complete assertion system | No design and no request; `wait` and the receipts' checks cover what runs today |
| MCP over HTTP, and an activity view | No request; the host controls approvals over stdio |

## Waiting for the human owner

Which hardware comes next and when to release are the human owner's to name, as always. One decision opens work ([roadmap](roadmap.md#next-in-the-order-suggested)):

- `battery` and `storage`, built on 2026-11-28 as commands of their own (`battery` first, laia-LLM's cautious choice, after the read-only check on the iPhone 13 mini answered, [record](verification/apps-and-logs.md#battery-and-storage-from-lockdown-values-on-the-phone-2026-11-28); then split in two by the human owner's word the same day): a look at Settings › General › Storage on the phone, to confirm that `storage`'s `availableBytes` should stay `AmountDataAvailable` rather than `TotalDataAvailable`; and the second route only if a device refuses the first.