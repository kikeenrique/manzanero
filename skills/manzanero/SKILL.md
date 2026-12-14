---
name: manzanero
description: See and drive Apple devices and simulators with the manzanero CLI, without installing anything on the device. Reads an app's screen as an accessibility tree or a screenshot, taps, swipes, types, presses elements by identifier or label, waits for conditions, launches and installs apps, records video, captures logs and crashes, and controls iPhone, iPad, Apple TV (Siri Remote), Apple Watch (Digital Crown) and iPhone Duo, on real hardware and in Xcode's simulators. Use this skill whenever an Apple device or simulator has to be looked at, tested, automated or debugged from a terminal or an agent, for example checking that an iOS, tvOS or watchOS app shows the right screen after a change, walking through a login or onboarding flow, reproducing a bug on a device, or reading what is on screen now, even when the user does not name manzanero.
---

# manzanero

`manzanero` is a macOS command-line tool that inspects and controls Apple devices and Xcode simulators through Apple's own interfaces. Nothing is installed on the device. Commands print their result as JSON on stdout and diagnostics on stderr (an Apple tool's own note, such as where a screenshot was saved, can appear there too).

The tool's own help is the reference and is always current: `manzanero --help` lists every command by area, and `manzanero <command> --help` gives its operands, options and limits. Read a command's help before the first use of it rather than guessing an option.

## Before anything else

```sh
manzanero --version          # is it installed?
manzanero doctor             # is this Mac ready? (Xcode 27, macOS 26.6, Apple silicon)
manzanero devices            # physical devices
manzanero devices --simulators --booted     # only the booted simulators
```

Every device command takes exactly one target: `--device <UDID>` for hardware or `--simulator <UUID>` for a booted simulator. Setting `MANZANERO_DEVICE` or `MANZANERO_SIMULATOR` once saves repeating it.

A simulator can also be named by its exact name, `--simulator "<its name>"`, when no other simulator has that name. The tool never guesses: a name that several simulators share (the same name under two runtimes is common) is refused with each match's runtime, state and UUID, so give the UUID then; a name no simulator has is refused too. The full simulator listing is long (every device with all its details): narrow it rather than reading it whole.

```sh
manzanero devices --simulators --name "<its name>"    # exactly that name, not a search
```

A simulator must already be booted. Do not boot, restart or erase one unless the task needs it, because that discards state the user may care about. For hardware, `manzanero readiness --device <UDID>` says whether it is paired, in Developer Mode and awake.

Act only on the device and the apps the user named. A device shows a person's own apps, messages and files: do not open other apps, read their screens or change settings without being asked.

## The loop: look, act, look again

A receipt says what was sent, not what the app did. So the working pattern is always:

1. **Look.** Read the screen before deciding what to do.
2. **Act.** One input.
3. **Look again.** Confirm the effect before the next step.

Never report what a screen shows without having read it in this turn, and never choose a coordinate from an earlier look: the screen may have changed.

### Looking

| Want | Command |
| --- | --- |
| The elements on screen, with identifiers, labels, values and frames | `manzanero tree --compact` (the full form without the flag) |
| A picture | `manzanero screenshot <path>.png` |
| Both, or text recognized when accessibility has nothing | `manzanero screen` (modes `auto`, `tree`, `ocr`) |

Prefer `tree`: it gives exact identifiers to act on and costs far less than a picture. Take a screenshot when the question is about how something looks, or when the tree is empty or misleading (a game, a canvas, a map).

A tree lists at most 512 nodes by default and says so with `truncated: true`; `--max-nodes` reads up to 2048. An element missing from a truncated tree may simply be in the part left out.

Reading a tree:

- It is the tree of ONE application: the one in front, unless `--pid` names another. `application.pid` and each node's `nativeAttributes` (the bundle identifier) say which. Check it is the app you meant before trusting the rest: a system alert, the keyboard or the Home Screen are other processes. On a simulator the Home Screen's tree is slow, 20 to 36 s, and a lookup by label there takes about 20 s (`liveVisibility` in the result says each element's visibility was read separately): open an app with `launch <bundle-id>` rather than by pressing its icon.
- Each node has `identifier`, `label`, `value`, `frame` (in points), `visible` and a `handle`. What an element is comes in `traitNames`: `button` and `link` can be pressed, `staticText` is text to read, `adjustable` is a slider, `header`, `selected`, `notEnabled` and the others mean what they say. Read it instead of decoding `traits`, Apple's numeric bit mask. It names only the bits Apple documents, so it can be empty; the class name in `nativeAttributes` helps then (a `UITextField`, say). A readout with a label and a value but no `button` is usually text to read, not something to press.
- A full tree is tens of kilobytes of JSON. Look with `tree --compact` first: the same nodes with only `id`, `parentId`, `identifier`, `label`, `value`, `traitNames`, `frame` (`[x, y, width, height]`), `visible`, `focused` and `handle`, about a third of the size, one node per line, so `grep` on an identifier or label prints the whole element. The tree's facts (`application`, `nodeCount`, `truncated`, `truncation`) are kept. Read the full `tree` when you need what it drops (`nativeAttributes`' class and bundle, `hint`, the raw `traits`). Selector commands always read the full tree themselves.

### Acting on an element (preferred)

Selector commands find the element themselves, check it is visible and really under its own centre, and refuse otherwise. That makes them far safer than a tap at a point.

```sh
manzanero press --id login.button
manzanero press --label "Continue"
manzanero press --label "Save" --trait button          # the button, not a text with the same label
manzanero fill --id email.field "ana@example.com"     # press, empty, enter, read back
manzanero set-value --id notes.field "any Unicode text"
manzanero fill --id password.field --text-file secret.txt   # text from a file (- for stdin), never echoed
manzanero scroll --id settings.privacy                 # bring into view; --search for long lists
manzanero slider --id volume.slider 70                 # compares the slider's own, possibly rounded, value
manzanero wait --label "Welcome" --timeout 15          # read-only; exits 124 on timeout
manzanero long-press --id photo.cell 1.2               # gestures by element, same checks as press
manzanero double-tap --label "Map"
manzanero swipe --id inbox.row.3 --toward left --travel 0.4   # from the element's centre; also drag
manzanero multi-tap --id map.view --contacts 2
```

`long-press`, `double-tap`, `multi-tap`, `swipe` and `drag` take a selector instead of coordinates, so there is no frame to convert by hand. A swipe by element starts at the element's centre and moves `--toward` up, down, left or right by `--travel`, a share of the screen (default 0.25). It does not grab anything off the centre, such as a slider's thumb; move a slider with `slider`.

`paste <text>` on a device puts the text on its clipboard and sends Command+V. iOS may ask **Allow Paste**: the prompt has no timeout, stays until answered or until something else is copied, and the text arrives only once it is allowed. Allowing is the user's decision; once made, paste and answer in one call: `manzanero batch '[["paste","<text>"],["wait","--label","Allow Paste","--timeout","10"],["press","--label","Allow Paste"]]' --device <UDID>`. The prompt does not always come, so a timed-out wait there only means nothing was asked: read the field.

For a password or other secret, give `type`, `set-value` and `fill` the text with `--text-file <path>` (or `-` to read standard input, for example piped from `security find-generic-password -w`) rather than as an argument, which the process list and the transcript show; over MCP use the `text_file` field. Text from a file is not echoed in refusals or read-backs.

Select by `--id` (accessibility identifier, the most stable), `--label`, `--with-value`, or `--handle` (a node's `handle` from a tree, which names that exact element). Matching is exact; `--match contains` or `--match regex` loosens it, `--trait <name>` keeps only elements whose `traitNames` carry that name (repeatable, all required; `--label Save --trait button` skips a text "Save" beside the button), and `--index <n>` picks among what is left.

After an action, `wait` for the thing that should appear instead of guessing a delay: `wait --until gone`, `--until value --value <text>`, `--until enabled` and others are in its help. `--until value` needs a visible match, and accessibility marks some on-screen readouts (a table row's, for one) not visible, so such a wait times out with `not-visible` although the value is already right: wait with `--until present` there, then read the value from a `tree --compact`.

An app in a window smaller than the screen (an iPad's window, a letterbox or split view pane on a foldable iPhone's inner display) is placed by the tool and acted on as usual: `tree` lists it under `applicationWindows` with `placed: true` and its frame, and its elements' frames are screen points. When the place cannot be measured (`placed: false` with the reason, for instance another window over it), its frames are the window's own: the selector commands, the gestures by element and `slider` are refused, and a `tap` at a frame from that tree would land elsewhere; make the app full screen then (`manzanero window zoom` presses the window's own green button; `minimize` and `close` are the other two; an app that hides the status bar shows no window controls and is refused). `manzanero window left` (or `right`, `top`, `bottom`) tiles an iPad window to that half; with no other window, the Home Screen then shows beside it to choose the app for the other half (tap its icon), which makes a split view. `manzanero window fill`, `halves`, `thirds` and `quarters` press the other row of the same menu (fill the screen; this window and another side by side; the windows on the screen in three columns or four quarters, which overlap on a narrow iPad), and `manzanero window slide-over` puts the window into Slide Over or takes it out again; each result gives the pressed item's label, and a tree afterwards shows where the windows went. A window so far past the screen's side edge that the menu would be cut is refused for these with nothing sent: `window zoom` it first. A window whose controls themselves are past the screen's left edge (the front window after `thirds` on a narrow iPad) is refused by every `window` button, zoom included: read its frame from a tree and `drag` it back from a point about 12 points below its top edge until its top-left corner is on the screen; a drag started lower moves nothing. A window that runs past the screen's side edge, as a left or right tile on a narrow iPad in portrait does, is placed like any other. A window the tool cannot place is refused by `window minimize`, `close` and the tiles, but `manzanero window zoom` looks for its controls along the top of the screen and makes it full screen; they answer only for the window in front, so `launch` the app first, and name it with `--pid` when another app is the foreground one (`window zoom` is the one command that takes the `--pid` of an unplaced window's app). If zoom finds none, do it by the controls without a place: in a screenshot, find the three dots at the window's top-left; `hit <x> <y>` there must answer `window-controls:<bundle id>`; `tap` there; `hit` a little to the right must answer `Zoom-button`; `tap` it. With two windows open, the device calls one app frontmost whichever window is on top: to act in the other, name its app with `--pid` (its window must be placed). On an iPad, four contacts moving the same way are taken by the system and never reach the app; use three or five.

To go back (a pushed screen, a sheet that can be dismissed), `manzanero back` sends the accessibility escape action to what is on top, with no coordinates and no button label in any language; it fails when there is nothing to go back to, and refuses with an alert in front, whose buttons are pressed by label. Its `screenChanged` says whether the tree changed. A screen still arriving does not take it: after a press that opens a screen, `wait` for an element of the new screen (or read the tree) before `back`. On an Apple TV use `remote menu`.

`manzanero hit 0.5 0.8` says, read-only, which element a tap at that point would be taken to reach (by the same hit test press uses) and whether it is in the app's tree. Where no accessibility element is, such as a phone's status bar, it answers `element: null` with `hitRefused` and the enclosing `container`: nothing there can be pressed by element.

When a selector is refused, read the message: it says why (not visible, another element answers at its centre, several matches, no match). Do not fall back to a tap at the element's frame without understanding the refusal, since the refusal often means the element is covered.

### Acting at a point

Coordinates are normalized, 0 to 1 from the top left of the current interface.

```sh
manzanero tap 0.5 0.3
manzanero swipe 0.5 0.8 0.5 0.2          # also: drag, long-press, double-tap, pinch
manzanero type "hello"                    # at the current focus
manzanero key return                      # named keys, --modifier command for chords
manzanero button home                     # hardware buttons
```

Use these when there is no element to select (system gestures, drawing, a point read from a fresh screenshot). `gesture` takes a timed JSON sequence for anything more elaborate.

A swipe up from the bottom edge reaches the app under it, not the system, unless the touch says it starts at the edge. `--from-edge` on `swipe`, `drag` or a one-contact `gesture` does that, on a simulator or a physical device (the start must lie on that edge). It leaves the app, so look again afterwards:

```sh
manzanero swipe 0.5 1 0.5 0.5 0.25 --from-edge bottom --simulator <UUID>   # Home
manzanero drag 0.5 1 0.5 0.6 2 --from-edge bottom --simulator <UUID>       # slow: the app switcher
manzanero swipe 0.5 1 0.5 0.5 0.25 --from-edge bottom --device <UDID>      # Home, on a device
```

### Several steps in one call

`batch` runs a JSON array of commands for one device in order, checks every step before any runs, and stops at the first failure. Use it when steps belong together, and to keep a look and the action it justifies in one call. On a physical device it is also the fast way: the batch reads the device's details, displays and lock state once for all its steps, so its result, not each step's, carries `passcodeRequired`, and `displayChanged` says whether the display turned or went off meanwhile:

```sh
manzanero batch --simulator <UUID> '[["press","--id","login.button"],["wait","--label","Welcome","--timeout","10"],["tree"]]'
manzanero batch --simulator <UUID> '[["launch","<bundle-id>","--relaunch","--wait-front"],["tree"]]'
```

## Apps, output and evidence

```sh
manzanero apps
manzanero launch <bundle-id> --wait-front --simulator <UUID> -- -SomeArgument YES   # app arguments go after --, the target before it; --relaunch ends a running copy first
manzanero terminate <bundle-id>
manzanero open-url <url>
manzanero build-run <project.xcworkspace> <scheme>    # build, install, launch
manzanero logs ...            # an app's unified log
manzanero console ...         # relaunch an app and return its stdout and stderr
manzanero last-crash ...      # the newest crash report, symbolicated
manzanero crashes --mac --bundle <bundle-id> --since 24h   # an app's crashes in a window, grouped; --simulator <UUID> instead of --mac; --fail-on-crash exits 2 on a crash
manzanero record <path>.mp4 <seconds>   # on hardware use --backend coredevice
manzanero clipboard --set <text>        # put text on the clipboard (or --text-file <path>); clipboard alone reads it
manzanero record <path>.mp4             # no seconds: until SIGINT/SIGTERM (kill -INT <pid>), at most 300 s; not in a batch
```

To act on a device while it records, send the recording and the input from one process: one MCP session, `record_screen` and then the input tools. On a device a `record` from one command refuses input from every other `manzanero` command until it ends.

A locked iPhone or iPad takes `build-run`'s install and refuses its launch, and a sleeping Apple TV refuses a launch too: unlock the device (or `wake` it) and send `launch <bundle-id>`; when the install succeeded, there is no need to build again.

Their operands differ between hardware and simulators; read `--help`.

On a simulator, `boot`, `shutdown`, `reboot`, `terminate`, `install`, `uninstall` and `open-url` answer with a receipt of what was sent to `simctl` (`verified: false`), not with what happened: read the effect afterwards from `devices --simulators --booted`, a tree or a screenshot.

A simulator app's crash report appears only once the Mac has symbolicated it, sometimes tens of seconds after the crash (longest for a freshly built app's first crash). A `last-crash` or `crashes` sent sooner answers `found: false`: wait half a minute and ask again before concluding there is no report.

Two things about `launch` that bite:

- **It returns before the app is in front.** A `tree` sent straight after can still read whatever was there before, the Home Screen included, and the receipt says so in a `note`. Add `--wait-front`: the launch then waits, read-only, until the app is the foreground application (10 s at most, `--wait-front-seconds` up to 60). Its receipt's `status` is `in-front` (exit 0), `timed-out` (exit 124) or `front-unknown` (exit 1, with the reason, where the foreground cannot be read); in a `batch` anything but `in-front` stops the steps after it. The app is launched in every case.
- **Launch arguments need `--relaunch`.** Without it an app that is already running is only brought to the front and may ignore the new arguments.

## Other device families

- **Apple TV** has no touch screen. Drive it with `manzanero remote <button>` (arrows, `select`, `menu`, `home`, `play-pause`), `remote swipe-up` and the other three, `remote gesture` for a path and `remote tap`. It is driven by focus: read the focus from a fresh `tree` before every `select`, because a select on an assumed focus presses whatever is focused. Any command can switch a sleeping Apple TV and its television on, so say so before the first one.
- **Apple Watch**: `crown` turns the Digital Crown; `type` taps the on-screen keys (press the field first; if the sheet shows handwriting, choose `Keyboard` with its `Change input method`). A real watch dims within seconds and its link drops between commands: launch the app and send the steps after it in one `batch`, and give `type --pid <the app's pid>` when the foreground cannot be read.
- **iPhone Duo** (foldable): every command follows the display the interface is on; `fold`, `unfold` and `hinge` are for its simulator. Unfolded, two apps share the screen in split view: long-press an app's icon on the Home Screen, choose Open in Split View (it takes the left pane), then tap the other app. A full-screen app goes into split view by the system's Home gesture: a one-contact `gesture --from-edge bottom` that moves up from the bottom edge, holds, moves to one side and holds before lifting. The simulator names one of the two frontmost, so address the other with `--pid`; check `applicationWindows` in its tree before acting, because an app whose pane the tree does not list there has frames in the pane's own coordinates. Its simulator's Home Screen tree lists the icons of one display only, so an icon on the other display cannot be found by label: open apps with `launch <bundle-id>`.

## When a command fails

Add `--error-format json` to get the failure as one JSON object with three facts that decide what to do next:

- `code`: the category (`usage`, `display-off`, `device-busy`, `ambiguous-or-missing-target`, `device-quarantined`, and others).
- `inputSent`: `none`, `possible` or `unknown`. Anything but `none` means the device may have changed: look before doing anything else.
- `retry`: `safe`, `after-inspection`, `after-action` (with an `action` such as `wake`) or `no`.

Exit status: 0 success, 1 failure, 64 usage error, 124 a `wait` (or `launch --wait-front`) that timed out, 130 or 143 interrupted.

Do not repeat an input automatically after a failure. The tool never does, because a second tap or keystroke on a screen that did change can do real harm. `display-off` means run `manzanero wake` first on a device. A simulator refuses `wake`: an iOS 26 simulator refuses touch as `display-off` while it is locked, and `manzanero button home` sent twice (the first wakes it to the Lock Screen, the second unlocks it) clears that; look at the screen before touching again. `device-quarantined` means an earlier input ended in an unknown state: inspect the device, then `manzanero clear-quarantine`.

## Trying something safely

`--dry-run` before any device command prints the plan as JSON and contacts nothing. Use it to check a command's shape, a batch's steps or a gesture's sequence before sending it.

## As an MCP server

`manzanero mcp` serves the same operations as tools over stdio (for example `get_ui_tree`, `press_element`, `wait_for_element`, `run_batch`, `screenshot`). If the session already has those tools and the user has not asked for the command line, prefer them: the rules above apply unchanged. The server gives every connected agent a short form of these rules in its own instructions.

To register it, give the host the executable's absolute path (`command -v manzanero`, which prints one only when the tool is on the shell's PATH) and the one argument `mcp`, as a stdio server. Many hosts take this JSON:

```json
{"mcpServers": {"manzanero": {"command": "/absolute/path/to/manzanero", "args": ["mcp"]}}}
```

In Claude Code: `if m="$(command -v manzanero)"; then claude mcp add --scope user manzanero -- "$m" mcp; else echo "manzanero is not on PATH" >&2; fi` (it refuses with a message when the tool is not on the PATH, rather than registering an empty command). Registering changes the user's host configuration, so do it only when asked. A host keeps running the binary it started: after manzanero is upgraded or rebuilt, the server must be reconnected or restarted in the host before its tools change (in Claude Code, `/mcp`).
