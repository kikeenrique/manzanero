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
| A simulator by its exact name in `--simulator`, `MANZANERO_SIMULATOR` and MCP, resolved once and never guessed: a name several share, or none has, refused with the matches listed ([guide](guides/simulator-input.md#a-simulator-by-name)) | A simulator, a shared name included; one listing per MCP call by unit tests |
| The simulator list narrowed to booted ones and an exact name (`devices --simulators --booted --name`; MCP `list_devices` `booted`, `name`) ([guide](guides/simulator-input.md#a-simulator-by-name)) | A simulator |
| A step for a person that ends by itself when the device shows it (`handoff --until`), or at a terminal or an MCP host's form ([guide](guides/handoff.md)) | iPhone, simulators; `--until` on every family |

### Touch, buttons and keys

| Capability | Checked on |
| --- | --- |
| One contact: `tap`, `long-press`, `swipe`, `drag` (0.5 s by default), `double-tap`; delivery measured with the probe, 150 of 150 actions ([guide](guides/native-input.md)) | iPhone, iPad, iPhone Duo (both displays), Apple Watch (`tap`); simulators |
| Two to five contacts: `multi-tap`, `multi-drag`, `pinch`, timed `gesture` sequences ([multitouch](guides/multitouch.md), [sequences](guides/gesture-sequences.md)) | iPhone, iPad, iPhone Duo; simulators |
| A contact held across `batch` steps (`hold`, `release`), the steps between joining its stream ([guide](guides/gesture-sequences.md#holding-a-contact-across-steps)) | Two iPhones; a simulator |
| `long-press`, `double-tap`, `multi-tap`, `swipe` and `drag` by element, with `press`'s selector and guards and the gesture sent at the frame's centre (a swipe toward a direction by a share of the screen), CLI, MCP and batch ([guide](guides/direct-accessibility.md#gestures-by-element)) | An iPhone simulator, against the probe's touch screen and its panel over a map, in portrait and both landscapes; the iPhone 13 mini, in portrait and both landscapes, against the probe's touch screen; the iPad mini in landscape, and refused on a windowed probe |
| A drag from a screen edge that the system takes (`drag`/`swipe`/`gesture --from-edge`): Home, the app switcher, and on an iPhone Duo a full-screen app into split view, by touch on a simulator ([guide](guides/simulator-input.md#edge-gestures)) | The iPhone Duo simulator folded and unfolded; an iPad simulator in landscape; a `swipe` and a one-contact `gesture` up from the bottom edge on an iPhone 17 Pro Max, a `swipe` on the iPhone Duo's inner display, and the held `gesture` that put the probe into the right split view pane there |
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
| Secret text kept off the command line: `type`, `set-value` and `fill` read it from a file or standard input (`--text-file`; MCP `text_file`), and a secure field is read back by its length ([guide](guides/physical-typing.md#passwords-and-other-secret-text)) | An iPhone simulator and the iPhone 13 mini, into UIKit and SwiftUI secure fields and a plain field, with no trace in receipts or stderr; the iPad mini, a UIKit secure field |
| Typing on an Apple Watch by its on-screen keys ([guide](guides/apple-watch.md#digital-crown-and-side-button-apple-watch)); the sheet's handwriting refused with its own reason, and `type --pid` when the foreground cannot be read | Apple Watch; simulators in three languages |
| The software keyboard kept away while text still goes in (`settings --hardware-keyboard`): a state on a simulator; on a device while a command (`--hardware-keyboard-seconds`) or a `batch` (`on` and `off` steps) holds a keyboard service of the tool's own ([simulator](guides/device-settings.md#a-simulated-hardware-keyboard), [device](guides/device-settings.md#a-hardware-keyboard-on-a-device)) | iPhone, to its deadline, interrupted, and in batches that ended and failed, in a SwiftUI field and a web input; iPad, to its deadline and in a batch with `fill`, with the keyboard docked and floating; the iPhone Duo's inner display with its split keyboard; iPhone and iPad simulators, held forms too, and on the iPad simulator with the floating and split keyboards, in landscape and in a window |

### Accessibility

| Capability | Checked on |
| --- | --- |
| Trees and guarded actions in process: `tree`, `press`, `scroll`, `set-value`, in any orientation ([guide](guides/direct-accessibility.md)) | Every device family; simulators |
| A tree larger than its bound returned in part and marked, `--max-nodes` up to 2048 (MCP `max_nodes`), selector commands reading the whole tree or refusing; the probe's `-ProbeMany` screen to test it ([guide](guides/direct-accessibility.md#how-large-a-tree-can-be)) | iPhone and a simulator, up to 1,553 nodes |
| A tree of more values than the decoder takes listed in part instead of refused whole, and refused by every lookup ([guide](guides/direct-accessibility.md#how-large-a-tree-can-be)) | iPhone, 1,730 of 2,573 nodes; a simulator, 1,728 of 1,961, with `press`, `scroll`, `set-value` and `wait` refused |
| A simulator's tree read only to depth 10 refused by every lookup, after one more full-depth read ([guide](guides/simulator-input.md#how-it-works)) | A simulator's Home Screen, right after a change of page: refused four times of eight, answered whole twice |
| A switch flipped by `press`: a SwiftUI `Toggle` by its own identifier, a UIKit table row's `UISwitch` by the row's ([guide](guides/direct-accessibility.md#pressing-a-switch)) | An iPhone simulator and the iPhone 13 mini |
| The probe's screens for these checks: switches and secure fields with readouts (`-ProbeControls YES`), and a button beside a text with the same label on its form (`-ProbeSameLabel YES`) ([controls](internals/probe-app.md#controls-probe), [form](internals/probe-app.md#swiftui-form-probe)) | An iPhone simulator and the iPhone 13 mini |
| The probe's back screen: a navigation stack with a pushed screen, an ordinary sheet and an alert, in UIKit or SwiftUI, with a readout of what went back (`-ProbeBack uikit\|swiftui`) ([back](internals/probe-app.md#back-probe)) | Three iPhone and three iPad simulators, the iPhone 13 mini and the iPad mini |
| A note on a press receipt whose target is marked as text and as no control (`targetNote`), the press itself unchanged ([guide](guides/direct-accessibility.md#current-guarded-native-press)) | An iPhone simulator and the iPhone 13 mini, `press --label Save --index 1` on the text |
| Selectors by identifier, label, current value or handle, exact or loose (`--match`), with `--index` for ties ([guide](guides/direct-accessibility.md#current-guarded-native-press)) | iPhone, Apple TV; simulators |
| What an element is, by name: a node's `traitNames`, the publicly documented trait bits set in its `traits` ([guide](guides/direct-accessibility.md#tree-output-and-consistency)) | A simulator |
| A compact view of a tree, the useful node fields one node per line with the tree's facts and bound kept (`tree --compact`, `screen --compact`; MCP `compact`), the default output unchanged ([guide](guides/direct-accessibility.md#tree-output-and-consistency)) | An iPhone simulator, five probe screens, and the iPhone 13 mini, four; about a quarter to a third of the full size |
| A selector narrowed by public trait names before ties and `--index` (`--trait`, repeatable; MCP `traits`), on every selector command, the gestures by element and `handoff --until` ([guide](guides/direct-accessibility.md#current-guarded-native-press)) | An iPhone simulator and the iPhone 13 mini, a button and a text with the same label on the probe's form; the iPad mini |
| Bounded waits up to ten minutes, `--until present`, and a timeout that says why (`wait`), a value wait's not-visible timeout saying whether the value already matches ([guide](guides/direct-accessibility.md#bounded-wait-for-a-selector-condition)) | iPhone, Apple TV; simulators; the value sentence by unit tests, after a run on an iPhone simulator reported by another session |
| A search through a list that loads its rows, four directions (`scroll --search`) ([guide](guides/direct-accessibility.md#searching-a-list-that-loads-its-rows---search)) | iPhone, Apple TV, Apple Watch, iPhone Duo; simulators |
| Web pages in browsers and in an app's own web view, `--pid` for a page a remote element shows and for the browser's own controls ([guide](guides/direct-accessibility.md#web-content)) | iPhone, in Safari across two sites and four content processes; simulators |
| A simulator's inspectable web pages listed, and one page's title, address, ready state and visible text read by the tool's fixed reads through the Web Inspector's route, with no caller's script (`web pages`, `web read`; MCP `list_web_pages`, `read_web_page`) ([guide](guides/web-pages.md)) | an iPhone simulator, Safari and the probe's web view |
| A tap at the frame's centre for content accessibility misreads as hidden, such as a list in a panel or a system sheet over a map (`press --tap-if-hidden`) ([guide](guides/direct-accessibility.md#tapping-the-frames-centre-press---tap-if-hidden)) | iPhone in portrait and both landscapes, both sheet forms; a simulator |
| What a tap at a point would reach, read-only by the press's own hit test, and whether that element is in the application's tree (`hit`; MCP `hit_test`) ([guide](guides/direct-accessibility.md#what-a-tap-would-reach-hit)) | An iPhone simulator, over the probe's panel and system sheet over a map, a covered button and a misread map included, and in both landscapes; the iPhone 13 mini in portrait and both landscapes, over the probe's touch screen; the iPad mini in landscape, full screen, and a system alert's button at its turned point |
| A point where no accessibility element is (the device's error 8) answered by `hit` as no element, with the enclosing container and its process, instead of a failure ([guide](guides/direct-accessibility.md#what-a-tap-would-reach-hit)) | iPhone 13 mini and an iPhone simulator: the status bar, the home indicator's strip, empty space of the probe and the strip under the keyboard's keys; the iPad mini, inside a windowed probe, with the window reported |
| A slider dragged to a percentage and read back (`slider`), with `--pid` too, whose tree now reports the display and is refused on a dark display ([guide](guides/direct-accessibility.md#setting-a-slider-slider)) | iPhone, iPhone simulator; the iPad mini, in a window with the keyboard up; the dark-display refusal of a `--pid` tree on the iPhone |
| System overlays read and pressed: permission prompts, Control Centre by identifier ([guide](guides/direct-accessibility.md#current-native-tree-route)) | iPhone, simulators; a permission prompt on the iPad mini in landscape |
| A window whose frames are in the panel's portrait points under a turned interface moved into interface points, with its elements' live frames, so a system alert's buttons are pressed by label in landscape ([guide](guides/direct-accessibility.md#foreground-selection-on-a-device)) | The iPad mini and an iPad simulator, in landscape |
| One foreground selection for phones and iPads: the display-centre process, or a frontmost app that does not fill the display when a hit on the display reaches it ([guide](guides/direct-accessibility.md#foreground-selection-on-a-device)) | iPhone 13 mini, unchanged for the probe, its web page, Control Centre and an alert; iPad mini, a window beside the centre selected and `launch --wait-front` in front, an alert selected; the iPhone Duo's inner display, the probe full screen, letterboxed and beside the centre, and selected full screen while the device named a system process off that display frontmost; the iPad mini's window beside the centre selected again after that change |
| Lookups in an app in a window smaller than the screen, its frames reported on the screen from SpringBoard's card for it, and a refusal that says why when the place cannot be read; `tree` and `wait` with `--pid` placed the same way, and `slider` and `press --tap-if-hidden` refusing an unplaced window before any input ([guide](guides/direct-accessibility.md#applications-in-windows)) | iPad simulator, portrait and landscape, a window in four places and behind another; under Stage Manager too, alone and with a second window on the stage |
| A device's window placed by hit tests that keep only the answering process, its frames moved onto the screen, so `press`, `set-value`, `slider`, gestures by element and `hit` act in an iPad's window and in a letterbox or split view pane on the iPhone Duo; a window that cannot be placed marked in `tree` and refused with its sentence before any hit test or input, on any device ([guide](guides/direct-accessibility.md#applications-in-windows)) | An iPad simulator against SpringBoard's card (portrait, moved, landscape); the iPad mini, a window at the centre with the keyboard up and beside it; the iPhone Duo, a letterbox and a split view pane; the refusals on the iPad mini when no window was placed (2026-11-29), `scroll`'s check by unit tests |
| A device's window placed for `tree --pid`, `wait --pid` and `slider --pid` too, under Stage Manager as in Windowed Apps; a window under another app's window or partly off the screen refused with its sentence, never guessed; a window brought back to full screen by the tool's own drags ([guide](guides/direct-accessibility.md#applications-in-windows)) | The iPad mini, with the probe and Settings |
| A window under the status bar placed from the application's own elements, with the keyboard up too; a covered window measured in seconds instead of 95 s; `--pid` acting in a placed window the device does not call frontmost, with the hit at the target still refusing a covered element ([guide](guides/direct-accessibility.md#web-content)) | The iPad mini, with the probe and Settings; `--pid` in a placed window also on an iPad simulator, Settings' window in front of the probe's |
| A split view pane on the iPhone Duo's inner display placed under the status bar's corner, and its simulator's panes placed by hits, with no switch since 2026-12-05; how to make a split view there ([guide](guides/iphone-duo.md#split-view-on-the-inner-display)) | The iPhone Duo simulator, `back` in the right pane in UIKit and SwiftUI; the iPhone Duo, the probe in the right pane read, pressed in and gone back in |
| A window's measured place remembered by device and process and confirmed by the hits that decided its edges, 6 to 9 instead of a whole measurement, and measured again when one answers otherwise ([guide](guides/direct-accessibility.md#applications-in-windows)) | The iPhone Duo simulator, 9 hits against 79; the iPhone Duo, a pane measured in 7 s and confirmed in 3 s; a moved, covered or keyboard-covered window by unit tests |
| Going back without coordinates or words, by the accessibility escape action on what is on top at the application's centre, refused when an alert is in front and an error when nothing takes it (`back`; MCP `go_back`) ([guide](guides/direct-accessibility.md#going-back-back)) | An iPhone and an iPad simulator, the probe's pushed screen, sheet and alert in UIKit and SwiftUI, in a window too; the iPhone 13 mini and the iPhone 17 Pro Max, and the iPad mini in a window and in SwiftUI; the iPhone Duo full screen (UIKit and SwiftUI), in the right split view pane and folded; the iPhone Duo simulator in a letterbox; an Apple Watch simulator's Settings, past its host process at the centre |
| An iPad window zoomed, minimized or closed by its own controls, found by hit tests and pressed by accessibility, nothing else of SpringBoard's pressed (`window`; MCP `window_control`) ([guide](guides/direct-accessibility.md#a-windows-controls-window)) | An iPad simulator, each control and the refusals (full screen, no controls), in a window under the status bar too; the iPad mini, each control in a window |
| A window the tool cannot place made full screen by its own controls through `hit` and `tap`, a route that the tree's note, `window`'s refusal, the skill and the MCP server's instructions all describe ([guide](guides/direct-accessibility.md#a-window-the-tool-cannot-place)) | The iPad mini in portrait, after a left and a right tile |
| A window past the screen's side edge (a side tile on a narrow iPad in portrait, a window dragged partly off the screen) placed from its visible side and one of the application's own elements, a simulator's hit measurement reading those elements too, and `window zoom` finding the controls of a window that is not placed along the top of the screen, with `--pid` when its application is not the foreground one ([guide](guides/direct-accessibility.md#applications-in-windows)) | An iPad simulator against SpringBoard's card: both side tiles, a window past each side edge, a covered window refused, and a Files window with a second window made full screen, also by `--pid` with Settings the foreground application; the iPad mini in portrait, both side tiles placed and pressed in, and an unplaced tile zoomed; with the keyboard under the tile, two iPad simulators against the card ([record](verification/simulators.md#a-side-tile-with-the-keyboard-under-it-placed-and-what-a-tile-costs-2026-12-09)); a side tile's place remembered and a tile under a split view's divider placed, an iPad simulator against the card ([record](verification/simulators.md#a-side-tiles-place-remembered-and-a-tile-under-a-split-views-divider-placed-2026-12-10)) |
| The rest of Zoom's menu by place (`window fill`, `halves`, `thirds`, `quarters`, `slide-over`), a menu item refused before anything is sent when the screen's edge would cut the menu, and `window zoom` looking for an unplaced window's controls from the application's own elements before the top band ([guide](guides/direct-accessibility.md#tiling-a-window-to-one-half)) | An iPad simulator with Settings, Files and Safari: each item, Slide Over entered and left, and the refusal at x 544 of 756; the search from elements on the front one of two Files windows in the middle of the screen; the iPad mini in portrait with the probe and Settings, each item, Slide Over entered and left, and the refusal at x 525 of 744; an iPad simulator in landscape, the lower row and Slide Over entered and left ([record](verification/simulators.md#zooms-menu-in-landscape-and-a-tile-beside-another-app-2026-12-09)) |
| A simulator's window measured by hit tests where SpringBoard's card gives no place, and an iPhone simulator's pane with no switch ([guide](guides/simulator-input.md#how-it-works)) | An iPad simulator after `thirds`, where SpringBoard's tree was not reached; the iPhone Duo simulator, the probe's pane read and pressed in with `--pid` |
| A simulator's pane told from the application's windows when its root reports the display's size ([guide](guides/iphone-duo.md#split-view-on-the-inner-display)) | The iPhone Duo simulator, Settings in the left pane and Safari in the right one, a press in Safari's |
| An iPad window tiled to a half (`window left`, `right`, `top`, `bottom`) by the accessibility show-menu action on Zoom and the Move & Resize item chosen by place, so a split view needs no touch ([guide](guides/direct-accessibility.md#tiling-a-window-to-one-half)) | An iPad simulator, all four, with Settings and Files; the iPad mini, all four in landscape and in portrait, where a side tile is wider than the half and runs 4 points off the screen ([guide](guides/direct-accessibility.md#a-window-the-tool-cannot-place)) |

### Pictures, video and sound

| Capability | Checked on |
| --- | --- |
| Screenshots that say why a picture is black, `screen` by tree or OCR, `ocr` of a file ([guide](guides/screen-understanding.md)) | Every device family; simulators |
| Recording in process, pictures upright, restarted after a lost stream (`record --backend coredevice`) ([guide](guides/recording.md), [recovery](internals/recording-recovery.md)) | iPhone, iPad, Apple TV, Apple Watch (H.264), iPhone Duo; simulators by `simctl` |
| An open-ended recording, ended by SIGINT or SIGTERM or a 300-second limit, its movie kept (`record` without seconds) ([guide](guides/recording.md#open-ended-recording)) | Simulators; the iPhone 13 mini and the iPad mini with `--backend coredevice` |
| The device's sound in a recording, in step to the end (`record --audio`) ([guide](guides/recording.md#sound)) | iPhone (four minutes measured), Apple TV |
| Many pictures from one stream, to files or to a pipe (`frames`, `frames --stdout`) ([guide](guides/recording.md#frames-repeated-screenshots-from-one-stream)) | iPhone, iPad, Apple TV, Apple Watch, iPhone Duo; `--stdout` on the iPhone |

### Apps, files, logs and crashes

| Capability | Checked on |
| --- | --- |
| Apps: `apps`, `launch` with arguments, environment and language, `terminate`, `install`, `uninstall`, `open-url` | Every device family; simulators |
| A launch that waits, read-only, until the app is in front (`launch --wait-front`; MCP `app_action` `wait_front`), and a note on a launch without it ([guide](guides/direct-accessibility.md#waiting-for-a-launched-app-launch---wait-front)) | iPhone, from its Home Screen, and with a web page the app hosts at the display centre; iPad, also with the app in a window beside the centre; the iPhone Duo's inner display, letterboxed and in split view; a simulator; the Apple TV 4K, paired (`in-front`) and with the tool's pairing set aside (`front-unknown`) |
| Build, install and launch from an Xcode project (`build-run`) ([guide](guides/build-run.md)) | iPhone, iPad, Apple TV, Apple Watch, iPhone Duo; simulators; interrupted during its build (which stops `xcodebuild` too), its install and its launch (each of which finishes, and nothing after it is sent), for an iPhone; the interrupt's own stderr line by unit tests |
| An app's container, saved reports and installed profiles (`files`, `reports`, `profile`); a whole container saved as a folder (`files pull <bundle-id> . <directory>`) and a folder pushed into one | iPhone, Apple TV, Apple Watch; the whole container on the iPhone, the same as Device Hub's download of it |
| Unified logs for one process, a group or all, debug lines included on a device (`logs`) ([guide](guides/app-logs.md#physical-devices)) | iPhone, Apple TV, Apple Watch with Apple's logging profile; simulators |
| An app's output and its newest crash, symbolicated (`console`, `last-crash`) ([guide](guides/app-logs.md)) | iPhone, Apple TV, Apple Watch; simulators |
| A device's battery level and charging state, read-only, from its battery lockdown domain over the Mac's own `remoted` (`battery`; MCP `read_battery`) ([guide](guides/battery.md)) | iPhone, on its cable, and over the network after `devices` no longer listed it as ready; iPad, over the network; Apple TV 4K, which answers that it has no battery; Apple Watch, over the network after a launch of the probe |
| A device's storage capacity and free space, read-only, from its disk-usage lockdown domain over the same route (`storage`; MCP `read_storage`) ([guide](guides/storage.md)) | iPhone, its free space compared with Settings; iPad; Apple TV 4K; Apple Watch |
| A device's battery cycle count, capacities, voltage and current, read-only, from the one fixed request its diagnostics relay is sent over the same route (`diagnostics battery`; MCP `read_battery_diagnostics`) ([guide](guides/diagnostics.md)) | iPhone, its capacity ratio found to differ from Settings' maximum capacity; iPad; Apple TV 4K, no battery; Apple Watch |
| Orientation, appearance and text size, VoiceOver, biometric enrolment, location, status bar, clipboard (`rotate`, `settings`, `location`, `status-bar`, `clipboard`) ([guide](guides/device-settings.md)) | iPhone, simulators |
| Text put on the clipboard, never echoed (`clipboard --set`, `--text-file`) ([guide](guides/device-settings.md)) | Simulators; the iPhone 13 mini, pasted into the probe by Command-V; the iPad mini, read back |

### Other families

| Capability | Checked on |
| --- | --- |
| The Siri Remote: eight buttons, held keys, swipes, the focus in a receipt (`remote`) ([guide](guides/apple-tv.md#siri-remote-apple-tv)) | Apple TV 4K, simulators |
| Sleep and wake as checked sequences (`remote sleep`, `remote wake`) ([guide](guides/apple-tv.md#sleep-and-wake)) | Apple TV 4K |
| One finger along a caller's path on the remote's touch surface, and a tap with no click (`remote gesture`, `remote tap`) ([guide](guides/apple-tv.md#remote-touch-surface)) | Apple TV 4K (a right path, a down path, an L, two taps) and a simulator |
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
| The server's instructions to every connected agent: the skill's working rules in short, the Apple Watch's sleep among them (`MCPServerInstructions`) ([guide](guides/mcp.md#the-servers-instructions)) | Unit tests: every tool they name is offered |
| The new commands' MCP forms: `hit_test`, `write_clipboard`, `compact`, `traits`, `text_file` and the gestures by element ([guide](guides/mcp.md#tool-catalog)) | An iPhone simulator through a live host, refusals included |
| `back` and `window` as MCP tools (`go_back`, `window_control`) and as `batch` steps ([guide](guides/mcp.md#tool-catalog)) | An iPhone and an iPad simulator through a live host, the alert refusal inside a batch included |
| Several commands in one call, checked before any runs (`batch`, MCP `run_batch`) ([guide](guides/mcp.md#several-steps-in-one-call-run_batch)) | Every device family; simulators |
| A physical batch asking Apple's tool once for the device's details and displays and once for its lock state, with `displayChanged` and `passcodeRequired` on its result; a lone command with one details read, a placed window taken before the neighbour's tree, and the frontmost check asked once ([guide](guides/mcp.md#several-steps-in-one-call-run_batch)) | The iPhone Duo over Wi‑Fi, in a split view pane: seven steps in 28 s where a step had taken 8 to 10 s |
| Failures as categories that say whether input was sent and whether a retry is safe (`--error-format json`), an accessibility failure naming the stage it stopped at, `tree` included ([guide](guides/errors.md)) | Unit tests; seen on the iPhone, a tree's stage too (`start` with a very large screen in front, `display` with the display off) |
| A display that is off answered with an error and its reason by every command that needs it, `tree --pid` and `wait --pid` included ([guide](guides/direct-accessibility.md#current-native-tree-route)) | iPhone for `tree`, with and without `--pid`; `wait --pid` by unit tests |
| A skill that teaches an agent to use the tool, with the two tasks it is checked with, carried in the release archive beside the binary ([`skills/manzanero/`](../skills/manzanero/SKILL.md)) | Fresh agents with and without it, on a simulator: the same answers in about half the commands; the archive's check compares the file |
| Every device command planned without touching the device (`--dry-run`) | Unit tests |
| A receipt's times in seconds printed as decimals of milliseconds (`1.781`, `0.3`), also after a receipt is annotated or put in a batch's result | Unit tests; a `launch --wait-front` and a `wait` on the iPhone |

### Delivery

| Capability | Checked on |
| --- | --- |
| Releases on GitHub and a Homebrew tap, Apple silicon only ([installing](guides/installing.md)) | Installs from the tap |
| A plain version tag published as a release and a suffixed one as a prerelease, with the installing guide and the skill in the archive ([releasing](contributing/releasing.md#publish-a-release)) | Each plain tag from v0.2.0 on, published as a release |
| One-command release with the identifier and secrets scans, Developer ID signing and notarization on the human owner's Mac ([releasing](contributing/releasing.md#publish-a-release)) | Every release since v0.1.0-beta.3 |
| The build checked under the hardened runtime on every commit and before publishing ([releasing](contributing/releasing.md#the-hardened-runtime)) | CI and the release |
| The tool built, tested and checked under the hardened runtime with Xcode 27.3, with no source change | The Mac with the release candidate (27C47), iPhone and iPhone Duo simulators on iOS 27.3 ([record](verification/simulators.md#xcode-273-release-candidate-the-ci-tasks-and-ios-273-simulators-2026-12-09)), Apple TV, Apple Watch and iPad simulators on the 27.3 runtimes ([record](verification/simulators.md#the-apple-tv-apple-watch-and-ipad-simulators-on-the-273-runtimes-2026-12-09)), and the iPhone 13 mini with the probe built by it ([record](verification/iphone.md#the-iphone-13-mini-under-xcode-273-release-candidate-2026-12-09)) |

## Pending

### Next, in the order suggested

The order is laia-LLM's suggestion, not one the human owner set. Which hardware comes next and when to release are the human owner's to name.

1. **Decisions of the human owner's:**
   - `mirror`: whether and when; it is the largest build left ([not built](#not-built)).
2. **Waiting on setup:**
   - The skill's description has not been tuned with sample requests, so how reliably an agent picks the skill up is unmeasured. The requests are written and reviewed by the human owner (`skills/manzanero/evals/trigger-queries.json`: ten the skill should catch, ten near-misses); the tuning run was made on 2026-11-30 with the skill-creator's optimizer and measured nothing: every request, in every round and for every rewrite, loaded the skill 0 times in 3, on this Mac with the MCP server configured (the sessions went straight to its tools) and again with no MCP server (they went to Bash). The description was left as it was. A useful run needs a clean machine or account: no global skills (about 100 compete here, one of which names manzanero), no global instructions, no manzanero MCP server, and the optimizer's parallel workers each seeing only their own copy.
3. **Small, no device needed, each the human owner's to choose:**
   - A lone command in a split view pane on the iPhone Duo still takes about 9 s over Wi‑Fi (a batch step 4 s, since 2026-12-08: [record](verification/iphone-duo.md#where-a-pane-commands-time-went-and-three-cuts-2026-12-08)). What is left: the 48 hit tests that ask whether the application the device names frontmost is on the display (about 3 s when it is not), and four `devicectl` calls of about a second each. Unmeasured: the same on the cable, on the tool's own tunnel.
   - `back` sent about a second after the press that pushes a screen answers "Nothing went back" (the iPhone Duo folded, 2026-12-08, [record](verification/iphone-duo.md#back-and-an-edge-swipe-on-the-folded-display-2026-12-08)): the guide says to put a `wait` or a read between them. Whether `back` should ask once more after a pause is the human owner's to choose, since a command repeats nothing today.
4. **Waiting for something outside this repository.**
   - The iPhone Duo simulator's Home Screen tree, which comes back empty: recheck on the next iOS runtime. Tried again on 2026-11-28 on the same runtime, with the same result ([record](verification/simulators.md#the-iphone-duo-simulators-home-screen-tree-tried-again-2026-11-28)), and on 2026-12-09 on iOS 27.3, where the simulator returned no snapshot for it ([record](verification/simulators.md#xcode-273-release-candidate-the-ci-tasks-and-ios-273-simulators-2026-12-09)).
   - CI and the release workflow select Xcode 27.2 on the runner, whose image lists nothing newer; move them to 27.3 when the image has it.

### Hardware runs owed

Results go in [verification](verification/readme.md); a run leaves this list once it is recorded there. The runs once owed on the iPhone 13 mini and on the Apple TV 4K were closed by the human owner on 2026-11-28 ([decisions](decisions.md#closed-by-triage-2026-11-28)).

On other devices, each only when the human owner names it:

- `back` on the iPhone Duo in a letterbox (run on its simulator on 2026-12-09, [record](verification/iphone-duo.md#back-in-a-letterbox-on-the-simulator-2026-12-09)), and on the Apple Watch, inside the probe; full screen, in the right split view pane and folded it ran on 2026-12-07 and 08 ([record](verification/iphone-duo.md#where-a-pane-commands-time-went-and-three-cuts-2026-12-08)).
- The rest of Zoom's menu on the iPad mini in landscape (run on an iPad simulator of its size on 2026-12-09, where `slide-over` was fixed, [record](verification/simulators.md#zooms-menu-in-landscape-and-a-tile-beside-another-app-2026-12-09)), and `thirds` and `quarters` with three apps on the screen, inside the probe with apps the human owner names; in portrait with the probe and Settings each item ran on 2026-12-09 ([record](verification/iphone.md#the-ipad-mini-in-portrait-side-tiles-placed-the-rest-of-zooms-menu-and-a-keyboard-under-a-window-2026-12-09)).
- On the iPad mini, inside the probe with an app the human owner names: a side tile's place remembered (a second `tree --pid` in seconds, not 28), and a tile beside another app placed, both built on 2026-12-10 on a simulator ([record](verification/simulators.md#a-side-tiles-place-remembered-and-a-tile-under-a-split-views-divider-placed-2026-12-10)).
- A side tile with the docked keyboard under it on the iPad mini, placed since 2026-12-09 on simulators only: a `tree --pid`, a press and a `slider` in the tile with the keyboard up, inside the probe ([record](verification/simulators.md#a-side-tile-with-the-keyboard-under-it-placed-and-what-a-tile-costs-2026-12-09)).
- Whether a device's application in a split view pane reports a root of the display's size with pane-sized windows under it, as Settings and Safari do on the iPhone Duo simulator. The probe's root is the pane's size, so this is a read of an Apple app's tree in a pane and needs the human owner's word on a device under a privacy rule; the device session tells a window from its root alone until then ([guide](guides/iphone-duo.md#split-view-on-the-inner-display)).
- `--from-edge` on a device beyond the quick `gesture` and `swipe` up from the bottom edge run on the iPhone 17 Pro Max: `drag`, the slow, held form (the app switcher), the other edges; and on the iPhone Duo, where a `swipe` from the bottom edge and the held `gesture` that makes a split view ran unfolded, and a `drag` up under a pane and a `swipe` on the folded display were sent without the screen being read after them, so what the system did with those two is still to be seen ([folded](verification/iphone-duo.md#back-and-an-edge-swipe-on-the-folded-display-2026-12-08), [iPhone](verification/iphone.md#swipe---from-edge-on-the-iphone-17-pro-max-2026-12-07), [Duo](verification/iphone-duo.md#swipe---from-edge-on-the-iphone-duos-inner-display-2026-12-07)).
- Anything outside the probe app on the iPad mini, the iPhone 17 Pro Max and the iPhone Duo, which are under privacy rules (`AGENTS.md`), when the human owner names it.

#### Before and during a run

Run from the repository root with the device paired and unlocked, with `<UDID>` from `mise run cli devices`. Ask right before the first command to a device that may be in the human owner's hand, even inside the probe. Take a screenshot or a tree before choosing where to touch, and inspect the screen after every action; a receipt is not an effect. Do not replay an input automatically. Before a drag meant for a window, read a fresh tree that shows the probe in front, and dismiss the software keyboard or read its frame: on 2026-12-01 a drag after a failed relaunch landed on the iPad's Home Screen, and a corner drag landed on the docked keyboard.

Stop and record the state if an input returns an error after a contact may be down, or the screen does not match what the step expects: take a screenshot and a tree before anything else. A system prompt is not a reason to stop by itself, since the tree shows it and its buttons can be pressed by label, but deciding a permission is the human owner's call.

If every query to a connected device times out, read the state of Apple's device services before restarting them (`mise run diagnose:device-services`), write what the logs show into verification, and ask before the restart.

### Not built

- `mirror` (a task, not the next one, by the human owner's decision of 2026-11-27): a page served on the loopback address, with a one-time token, where a person watches a device's screen and clicks, drags and types in it. The pieces exist (the stream behind `frames`, `tap`, `key`, and the live contact stream behind `hold` for a drag that follows the mouse); the page and the mapping from mouse to contacts do not. It would hold the device's lease, so an agent in another process is refused input meanwhile, and it takes the screen from a running recording.
- `views`, parked on the branch `research/views` by the human owner's decision of 2026-11-27: the view hierarchy of the developer's own debug build, with classes, frames, constraints and a picture per layer, through a scripted `lldb` attach. The research is recorded ([simulator](verification/simulators.md#views-stage-1-one-capture-that-returns-everything-2026-11-27), [phone](verification/iphone.md#views-stage-4-a-debugger-attach-to-the-probe-on-the-phone-2026-11-27)) and the command built from it is on that branch, not on `main`. It works, in about 4 s on a simulator and 20 to 25 s on a phone with the app stopped meanwhile, but a SwiftUI screen comes out as hosting views with no view for its text, buttons or shapes, it is for debug builds only, and on a device an attach cut short can end the app. To take it up again: a UIKit app that needs it, then the branch brought up to `main`.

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
- Battery and storage facts in `details`, which stays Apple's own answer with no extras (the human owner, 2026-11-28).
- `window` dragging back, by its top bar, a window whose controls are past the screen's left edge (the front window after `thirds` on a narrow iPad): it would be the command's first touch, and `window zoom` brings such a window back (the human owner, 2026-12-10; [decisions](decisions.md#owner-decisions-2026-12-10)).
- Working out which of two windows is in front on an iPad simulator: with two windows open, name the application with `--pid` (the human owner, 2026-11-28; [simulator input](guides/simulator-input.md#observed-limits)).
- Web view inspection beyond `web pages` and `web read` on a simulator, which stay as they are (the human owner, 2026-11-28): no evaluation of a caller's script, no acting on a page, and no device stage, until someone asks ([guide](guides/web-pages.md#not-built), [research](archive/web-inspection-research.md)).
- A click or a tap at a point of the Siri Remote's touch surface, because the point does not reach an app on tvOS, only a touch's movement does (`remote select --at` and `remote tap --at` were built and removed on 2026-11-28; [guide](guides/apple-tv.md#remote-touch-surface), [record](verification/apple-tv.md#the-point-options-removed-from-the-remote-2026-11-28)).
- Commands for volume, Wi‑Fi and Bluetooth: Apple offers no command for them on a device, and pressing them in the interface is something a caller composes from `press`, `swipe` and `batch` (the human owner, 2026-11-28).
- The runs once owed on the iPhone 13 mini (the first unlock after a restart with a passcode; nine more keyboard layouts) and on the Apple TV 4K (the pairing over hours; the accessibility shim's four points), closed by the human owner on 2026-11-28. `battery`, `storage` and `diagnostics battery` on the Apple TV were closed with them and run later that day after all, on the human owner's word.
- More runs of the tool's own tunnel across a pulled cable, a real `profile remove`, the question of why a phone's accessibility service stops answering with a 3,500-element screen in front, and the battery's temperature in `diagnostics battery` (the human owner, 2026-11-28, [decisions](decisions.md#closed-by-triage-2026-11-28)).
- The second route for `battery` and `storage`, the remote lockdown service spoken over the tool's own tunnel, closed by the human owner on 2026-11-29: the first route has answered on every device tried ([decisions](decisions.md#closed-2026-11-29), [research](archive/battery-interface-research.md)).
- An `.xcappdata` bundle as the form of a container export: Xcode 27's Device Hub downloads a plain folder, which `files pull <bundle-id> . <directory>` already gives ([decisions](decisions.md#closed-2026-11-29)).
- The two "only if it happens again" items, closed by the human owner on 2026-11-29 ([decisions](decisions.md#closed-2026-11-29)): the Apple TV's occasional faults (error 25004 on `wake`, a `wake` that waits for the HID service, services that answer nothing, a `remote wake` ignored after a sleep, a stale connection) and giving each `unclassified` failure a category. Neither is a task; the rules for when one happens stay in `AGENTS.md` and the [errors guide](guides/errors.md#unclassified-sites).
- The items [closed on 2026-12-02](decisions.md#owner-decisions-2026-12-02): `hide-keyboard` as an action (nothing the tool can send dismissed an iPhone's software keyboard in every field tried, [record](verification/simulators.md#dismissing-the-software-keyboard-on-a-simulator); `settings --hardware-keyboard` keeps it away instead); accented letters in `type` on an Apple Watch (their long-press row is not in the keyboard's tree); which component of iPadOS cancels four contacts that all move the same way (what it takes is measured and documented, [native input](guides/native-input.md)); the two items left to chance, the lockdown reads' refusal for a device the Mac holds no connection to and `PhysicalLogCaptureTests`' single failure; `logs` on more devices (the same relay and tunnel already ran on an iPhone, an Apple TV and an Apple Watch); and device registration in `build-run`, removed as an option, since registering a device with a team is the developer's step ([Build & Run](guides/build-run.md#signing-and-provisioning-physical-only)).
- The items [closed by triage on 2026-11-28](decisions.md#closed-by-triage-2026-11-28): four questions that have not come back, and five capabilities nobody has asked for (noticing a prompt unasked, a release on the device after an unknown input, deleting a report and replacing a container, an assertion system, MCP over HTTP with an activity view). Reopen a question if it happens again, a capability when someone asks for it.

### To be looked at again later

By the human owner's word of 2026-11-27; until then each stays not built.

- A permission-alert helper: today `press --label '^Allow' --match regex` answers an alert. Its buttons carry no identifier, only their words (a simulator, 2026-12-02, [record](verification/simulators.md#window-controls-the-escape-action-and-a-permission-alerts-buttons-research-2026-12-02)), so a dedicated command would have to rely on words or button order.
- System gestures (the app switcher, the Centres) as named commands: Home is `button home`; on a simulator `drag`, `swipe` and `gesture --from-edge` already reach Home, the app switcher and split view ([guide](guides/simulator-input.md#edge-gestures)).

## Delivery

Releases are published on [GitHub](https://github.com/kikeenrique/manzanero/releases) and install with `brew install kikeenrique/tap/manzanero`, whose formula lives in the tap's own repository. A release is one command, `mise run release <version>`, from the human owner's terminal ([releasing](contributing/releasing.md#publish-a-release)); it runs the identifier check, the secrets scan and the archive check itself, needs no documentation change, and its notes on GitHub say what it carries.

## Architecture constraints

Device operations communicate with Apple frameworks/APIs from this project's code or Apple executables. Non-Apple device helpers remain blocked. Use maintained general-purpose libraries where useful, and preserve attribution for implementation references ([dependencies](internals/dependencies.md)).

Keep private interfaces behind backend boundaries. Avoid automatic replay of input or a fallback that changes the operation's semantics. Surface native acceptance, observed effect and cleanup as separate facts.

A build or dry run proves planning/compilation, not hardware behavior. An item moves to Achieved only with evidence for the claimed platform, device family, transport and operation, including material failure and interruption cases. A returned receipt alone cannot establish UI effect, exact contact delivery or release.
