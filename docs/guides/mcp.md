# MCP server

`manzanero mcp` exposes the CLI's operations over local stdio using the official Swift MCP SDK. It shares validation, backends and verification limits with the CLI. There is no HTTP listener.

The tool schemas are written by hand for models; they are not generated from the CLI. Each tool turns its arguments into a CLI command line (for example `tap --device=<UDID> -- 0.5 0.45`) and runs it through the CLI's own parser, so a tool and its command cannot drift apart. A command line the parser rejects is a tool error with `code: usage`; the target never comes from `MANZANERO_DEVICE` or `MANZANERO_SIMULATOR`.

## Configure a host

Use the executable's absolute path and `args: ["mcp"]`. A common configuration shape is:

```json
{
  "mcpServers": {
    "manzanero": {
      "command": "/absolute/path/to/manzanero",
      "args": ["mcp"]
    }
  }
}
```

Host formats vary; this is not an installation into a particular application. In Claude Code the same registration is `if m="$(command -v manzanero)"; then claude mcp add --scope user manzanero -- "$m" mcp; else echo "manzanero is not on PATH" >&2; fi`, which refuses with a message when the shell finds no `manzanero` instead of registering an empty command; `manzanero mcp --help` and the skill give both forms. A host keeps running the binary it started: after an upgrade or a rebuild, reconnect or restart the server in the host (`/mcp` in Claude Code). Set a suitable working directory and PATH for Apple developer tools and xcsift when needed. Relative files and private `tmp/` artifacts use the server's working directory.

Stdout contains newline-delimited JSON-RPC only. Diagnostics go to stderr. The host controls tool approvals; the server has no approval UI or policy of its own.

## The server's instructions

The `initialize` answer carries instructions that a host gives the model (`MCPServerInstructions`): the working rules of the [skill](../../skills/manzanero/SKILL.md) in short, because an agent that has the tools uses them directly and never reads the skill. They say to name a target in every call; to look (`get_ui_tree` with `compact: true`, or `get_screen`), act once and look again, never reporting a screen not read in this turn or reusing an earlier coordinate; to prefer the element tools, narrowed by `traits` or `index`, over coordinates, with `hit_test` to see what a tap would reach and `go_back` and `window_control` for going back and an iPad window's controls; to read a refusal instead of tapping the frame; never to repeat an input after a failure whose `inputSent` is not `none` (`display-off` means `wake_device`, `device-quarantined` inspecting and then `clear_quarantine`); that a simulator's Home Screen tree is slow, so an app is opened with `app_action` launch, and that a foldable simulator's Home Screen lists one display's icons; how a physical Apple Watch sleeps and how to keep it awake for a run; to pass `text_file` for a secret; how to answer iOS's Allow Paste prompt after `paste_text`, once the user has decided, in one `run_batch`; and to act only on the devices and apps the user named and change no setting unasked. When the skill's rules change, the instructions change with them; a unit test fails when they name a tool the server does not offer.

## Tool catalog

`tools/list` is the exact schema reference: 66 tools, enumerated operations and no unknown parameters. A listed tool does not imply that every platform combination is available.

| Tools | Current purpose |
| --- | --- |
| `list_devices`, `doctor`, `inspect_device` | Inventory/tool checks (simulators narrowed by `booted` and an exact `name`, which a physical inventory refuses; each physical device in the inventory carries `ownTunnel`: whether [the tool's own tunnel](../internals/transport.md#a-tunnel-of-the-tools-own) reaches it now), the host requirement (Xcode 27 or later, macOS 26.6 or later) and host-only private-interface availability per capability ([doctor output](../internals/dependencies.md#reading-doctor-output)); apps and physical details/processes/media status. |
| `device_readiness` | CoreDevice prerequisites plus separate display/passcode observations; see [readiness](readiness.md). |
| `read_battery` | A physical device's [battery](battery.md), read-only, from its battery lockdown domain: `device` only; `status` is `read`, `no-battery` (the device says it has none) or `not-available` (the answer cannot tell); a `read` result points at `read_battery_diagnostics` in `more`; refused for a simulator. |
| `read_battery_diagnostics` | A physical device's battery facts ([diagnostics](diagnostics.md)): cycle count, capacities, voltage and current, and the temperature when the entry returns it (no device tried has), read-only (not Settings' maximum capacity, which is Apple's own figure), from the one fixed request its diagnostics relay is sent; `device` only, and no field that reaches the service; refused for a simulator. |
| `read_storage` | A physical device's [storage](storage.md), read-only, from its disk-usage lockdown domain: `device` only; refused for a simulator. |
| `list_web_pages`, `read_web_page` | A booted simulator's [web pages](web-pages.md) through its Web Inspector, read-only: the applications with inspectable web content and their pages (`device`, the simulator's UUID or exact name), and one page's title, URL, ready state and visible text by the tool's fixed reads (`device`, `application` by bundle identifier or pid, optional `page`). No field carries a script; simulators only. |
| `get_ui_tree` | Native AX hierarchy with optional PID, physical or [simulator](simulator-input.md), and optional `max_nodes` (default 512, at most 2048): a larger tree comes back in part, marked `truncated` with a `truncation` object (whose `valueLimited` says the decoder's budget, not `max_nodes`, ended the list) and `childrenOmitted` on the nodes that lost children, while the selector tools read it whole up to 2048 nodes or refuse it ([how large a tree can be](direct-accessibility.md#how-large-a-tree-can-be)). On a physical device its result, and that of the other accessibility tools, says how the device was reached: `serviceDirectory` (`own-tunnel` for [the tool's own tunnel](../internals/transport.md#a-tunnel-of-the-tools-own)), `ownTunnelLink` (`cable` or `network`, or `paired` for an Apple TV the tool was paired with by `manzanero pair`, which is a command and not a tool), `ownTunnelUnavailable` when the tunnel could not be used, and `retriedAfter` when a read was run once more after its tunnel ended. The server keeps one tunnel between calls. `compact: true` returns the [compact view](direct-accessibility.md#tree-output-and-consistency): each node's useful fields, one node per line, the tree's facts and bound kept. |
| `hit_test` | Read only: what a tap at normalized `x`, `y` would reach by the press's own hit test, and whether that element is in the foreground application's tree (or `pid`'s); refused on an Apple TV ([`hit`](direct-accessibility.md#what-a-tap-would-reach-hit)). Defaults to `platform: "physical"` |
| `go_back` | Goes back by the accessibility escape action on what is on top at the screen's (or window's) centre; refused when an alert is in front, an error when nothing takes it ([`back`](direct-accessibility.md#going-back-back)). Defaults to `platform: "physical"` |
| `window_control` | Zoom, minimize, close or tile (left, right, top, bottom) an iPad application's window by its own controls, pressed by accessibility, or press the rest of Zoom's menu (fill, halves, thirds, quarters, slide-over); a menu the screen's edge would cut is refused with nothing sent ([`window`](direct-accessibility.md#a-windows-controls-window)). Defaults to `platform: "physical"` |
| `get_screen`, `screenshot`, `ocr_image` | [PNG capture and analysis](screen-understanding.md), saved-image OCR. Auto mode prefers the tree on both platforms. Optional `display` chooses a simulator display ([iPhone Duo](iphone-duo.md#displays-iphone-duo)); `get_screen`'s `compact: true` gives its hierarchy in `get_ui_tree`'s compact view. A physical `screenshot` result carries `displayPower` and, when the display is off, a `displayNote`: the image is then black. |
| `list_displays` | A simulator's displays: screen ID, name, size, backlight, active and primary state, the display the interface is on, and on a foldable simulator the hinge angle with a derived posture ([other families](iphone-duo.md#displays-iphone-duo)); read-only |
| `press_element`, `scroll_to_element` | [Fresh exact AX selectors](direct-accessibility.md), guarded native press/scroll, physical or simulator. These two, `set_element_value`, `wait_for_element`, `fill_element` and `set_slider` take `by: identifier`, `label`, `value` (the element's exact current value, for one with neither) or `handle` (a node's `handle` from an earlier `get_ui_tree`, [handles](direct-accessibility.md#tree-output-and-consistency)), an optional `match` (`exact`, the default, `contains` or `regex`; [selectors that are not exact](direct-accessibility.md#current-guarded-native-press)) an optional `traits` array of public trait names every match must carry ([`--trait`](direct-accessibility.md#current-guarded-native-press)), and an optional `index` to choose among several matches by position, counted after `traits`; `detect_keyboard_layout` takes `index` too. `scroll_to_element` takes `search` to look forward for a row [the tree does not hold yet](direct-accessibility.md#searching-a-list-that-loads-its-rows---search), and `toward` (`down`, `up`, `left`, `right`) for the way it moves. `press_element` takes `tap_if_hidden: true` to tap the centre of the frame of an element accessibility reports hidden or covered while it is drawn in front ([`--tap-if-hidden`](direct-accessibility.md#tapping-the-frames-centre-press---tap-if-hidden)): a real tap, not a press, refused where a press would take the element and on an Apple TV or Apple Watch |
| `set_element_value` | [Unicode entry by AX set-value](simulator-input.md#unicode-text-set-value): replaces one settable element's whole value, with the press guards, on a physical device (the default) or a simulator; `value`, or `text_file` for [secret text](physical-typing.md#passwords-and-other-secret-text) |
| `fill_element` | [One text field filled and read back](direct-accessibility.md#filling-a-field-fill): set-value by default, or `keys: true` to press, select all with Command-A and type in `layout`; returns `route`, the steps' results, `readBack` and `status` (`filled`, `mismatch`, `unconfirmed`); `value`, or `text_file` for [secret text](physical-typing.md#passwords-and-other-secret-text), which is then never echoed |
| `set_slider` | [A slider dragged to a percentage](direct-accessibility.md#setting-a-slider-slider) and read back: `percent`, `tolerance`; returns the start and observed values, each drag and `status` (`reached`, `already-there`, `not-reached`, `not-moved`) |
| `wait_for_element` | [Read-only bounded wait](direct-accessibility.md#bounded-wait-for-a-selector-condition) until an exact selector is visible, gone, enabled, disabled, has an exact value, ([Apple TV](apple-tv.md#focus-in-the-tree-and-in-waits)) has focus, or is present whatever its visibility, within one AX session; a timeout's `timeoutDetail` says how many elements matched and why none met the condition. A timeout over MCP was checked on the iPhone 13 mini and the met case on simulators; the CLI wait is verified on that phone. |
| `decode_accessibility_archive` | Offline data-only archive inspection |
| `record_screen` | [Finite MP4 recording](recording.md) to a new host path, `seconds` always given (the CLI's [open-ended](recording.md#open-ended-recording) form ends by a signal, which a tool call cannot send); optional `display` on a simulator; `audio: true` with `recording_backend: coredevice` for the device's [sound](recording.md#sound) |
| `capture_frames` | [Live screen frames as JPEG files](recording.md#frames-repeated-screenshots-from-one-stream) from one native stream on a physical device: `count`, `seconds`, `interval_ms`, `overwrite`; returns the index and the last frame inline (the `image_*` options apply). Cancellation keeps the frames written so far. The CLI's [`frames --stdout`](recording.md#to-standard-output---stdout) has no tool: the server's standard output is the protocol |
| `tap`, `double_tap`, `drag`, `long_press` | Direct single-contact input, physical or simulator; `double_tap` is a [preset sequence](gesture-sequences.md#presets). `double_tap`, `drag` (`toward`, `travel`) and `long_press` also take `press_element`'s `by`, `text`, `match`, `traits`, `index` and `pid` instead of coordinates ([gestures by element](direct-accessibility.md#gestures-by-element)). On a simulator `drag`'s `from_edge` marks a drag with coordinates as starting at that screen edge, on a simulator or a physical device, so the system takes it ([edge gestures](simulator-input.md#edge-gestures)) |
| `multi_tap`, `multi_drag`, `pinch`, `perform_gesture` | [Coordinated contacts](multitouch.md) and [timed sequences](gesture-sequences.md); optional `platform` (default physical); a booted simulator receives all of them. `multi_tap` also takes a selector and `contacts` instead of `coordinates`; `perform_gesture`'s `from_edge` marks a one-contact sequence, on a simulator or a physical device, as starting at a screen edge ([edge gestures](simulator-input.md#edge-gestures)) |
| `type_text`, `paste_text`, `press_key`, `press_button` | [Typing in a named keyboard layout](physical-typing.md#layouts) (`layout`, default `us`, and [`keyboard_type`](physical-typing.md#the-keyboard-type), `ansi`, `iso` or `jis`, default `iso`; `text`, or `text_file`, a file on the server's Mac, for [secret text](physical-typing.md#passwords-and-other-secret-text); `pid` on a physical [Apple Watch](apple-watch.md#digital-crown-and-side-button-apple-watch) whose foreground cannot be read), [named keys with optional `modifiers`](native-input.md#direct-named-keyboard-keys) and hardware buttons (physical or simulator, the same four buttons), and physical clipboard-replacing paste |
| `list_keyboard_layouts` | The layout names `type_text` accepts: the Mac's own layouts, each with `keyboardTypes`, the keyboard types grouped by the table they give; read-only, no device contact |
| `detect_keyboard_layout` | [Which layout a device applies](physical-typing.md#finding-the-layout-detect-layout), and its keyboard type where that matters: types a probe into one named settable field, compares it with every Mac layout under each keyboard type, reports `detected`, `ambiguous` or `no-match`, `keyboardTypeStatus` (`determined`, `not-needed`, `undetermined`, or `per-layout` among several layouts) and `typeTextFields`, the `layout` and `keyboard_type` to give `type_text`, and restores the field; physical (default) or simulator. Sends input |
| `run_batch` | [Several commands for one device in one call](#several-steps-in-one-call-run_batch), in order, stopping at the first failure |
| `scrub_video` | [Apple's player moved to a time](apple-tv.md#seeking-in-apples-player) on an Apple TV, simulator by default or physical: reads the player's times, pauses, swipes the preview there and commits with select; `to` is seconds, `mm:ss`, `h:mm:ss` or a share (`40%`). Sends input |
| `press_remote` | [Siri Remote](apple-tv.md#siri-remote-apple-tv) buttons on an Apple TV: D-pad, select, menu, home and play-pause, on a simulator (the default `platform`) or [a physical Apple TV](apple-tv.md#a-physical-apple-tv); `hold_seconds` for a long press on a simulator, and `swipe-up`, `swipe-down`, `swipe-left`, `swipe-right` on [the touch surface](apple-tv.md#remote-touch-surface), on a simulator or a physical Apple TV, with `travel` and `swipe_seconds` for a swipe's length and duration; `gesture` with `sequence` (`perform_gesture`'s JSON, one contact) for one finger along a path on the touch surface, and `tap` (with `hold_seconds`) for a touch at its centre with no click (no field takes a point: [a point does not reach an app](apple-tv.md#remote-touch-surface)), both kept in this tool rather than a new one because they address the same remote with the same device fields and options; `sleep` and `wake` on a physical Apple TV, each a [checked sequence](apple-tv.md#sleep-and-wake) and not one press; `report_focus` adds the [focused element](apple-tv.md#focus-in-the-tree-and-in-waits) after the press; other families are refused |
| `rotate_crown` | [Digital Crown](apple-watch.md#digital-crown-and-side-button-apple-watch) on an Apple Watch, a simulator by default or a real watch with `platform: physical`: integer units, optional event count; `press_button` also takes `side` and `action` there, on a simulator and, since 2026-11-25, on a real watch |
| `fold_device`, `set_hinge_angle`, `get_hinge_angle` | [Fold](iphone-duo.md#fold-iphone-duo) an iPhone Duo simulator: fold or unfold and wait (bounded) for the matching display, set any hinge angle 0...180 without a display promise, or read the angle once (read-only); other simulators and physical devices are refused |
| `wake_device` | [Guarded wake](native-input.md#waking-a-dark-display) of a dark display: one side-button press only when the display reads off twice |
| `clear_quarantine` | Lift the [quarantine](native-input.md#quarantine-after-an-uncertain-release) that follows an input whose release is unknown, after inspecting the device; input tools fail with `device-quarantined` until then. Sends the device nothing |
| `list_profiles`, `remove_profile` | A physical device's installed profiles through `devicectl device profile`: the list is read-only; a removal takes the identifier the list shows, as for Apple's watchOS [logging profile](app-logs.md#an-apple-watch) |
| `reboot_device` | Restart a device (`devicectl device reboot`) or a simulator (`simctl reboot`); a device's answer comes when it accepts the reboot, not when it is back; a simulator's is a [receipt of what was sent](#a-simulators-simctl-receipt) |
| `app_action`, `app_data`, `simulator_state` | App lifecycle/URLs (launch takes `app_arguments`, `environment`, `language`, `locale` and `relaunch`; physical terminate takes a bundle identifier too), physical container files (a file or a whole directory, the whole container with `.`), simulator boot/shutdown; on a simulator, what `simctl` prints nothing for answers with a [receipt of what was sent](#a-simulators-simctl-receipt) |
| `device_settings`, `read_settings`, `read_clipboard`, `write_clipboard` | [Orientation, appearance and text size, VoiceOver, StandBy and biometric enrolment, a simulator's hardware keyboard (`hardware_keyboard`; a device's only as a pair of [`run_batch` steps](#several-steps-in-one-call-run_batch)), a simulated location, status bar overrides](device-settings.md), reading the current settings and the clipboard (both read-only), and putting text on the clipboard (`write_clipboard`: `text` or `text_file`; the result gives its size, never the text), through devicectl on a device or a simulator |
| `list_reports`, `download_report` | Saved physical report listing/download |
| `list_crashes` | [Crashes in a window](app-logs.md#crashes): the Mac's crash reports of named processes (`bundle_ids`, `processes`) in a window, grouped by signature, for `target` `mac` or a `simulator` (read-only; `fail_on_crash` gives exit status 2, not an error, when one is found) |
| `capture_logs`, `capture_console`, `latest_crash` | [App output and crashes](app-logs.md): a bounded unified-log capture of one process, a group (`bundle_ids`, `processes`) or all (`all`), narrowed by `subsystems`, `categories` and `match` (read-only; a simulator by default, a device with `platform: physical`), launch with stdout/stderr tails (launches an app, so not read-only; the CLI form is verified on a simulator and the iPhone 13 mini, and `capture_logs` on that phone too, the other two tools by unit tests only), and the newest crash report parsed (read-only) |
| `build_run` | [Xcode build/install/launch](build-run.md). The optional physical-only boolean `allow_provisioning_updates` lets Xcode change certificates, app IDs and profiles in the user's developer account; ask the user before setting it. It never registers a device with a team. |
| `request_handoff` | [A step for a person](handoff.md): with `until`, watches the device and ends by itself (`by: identifier`, `label` or `value`, `text`, optional `traits`, `index` and `value` for an element condition); otherwise a form with the host's Accept and Decline |

Device operations use Apple executables or in-process Apple interfaces. AXe/idevice/ipb executables are blocked at runtime, and neither the catalogue nor the shared CLI command service has any route to them: simulator selector taps, live raw callback archives, finite OS traces, `hid-info`, `pairing_file` and the input `backend` choice are gone. Physical input and trees always use the in-process CoreDevice route; simulator input and trees use the in-process [CoreSimulator route](simulator-input.md) and need a booted simulator addressed by UUID (`list_devices` with `platform: simulator` lists them; `booted: true` keeps the booted ones, `name` those with exactly that name), or by its exact name in `device` when exactly one available simulator has it ([a simulator by name](simulator-input.md#a-simulator-by-name): a name several share, or none has, is refused with nothing sent; results add `simulatorName`). Simulator operations that are not implemented (paste, wake) are not reachable from the tools above, and the CLI refuses them as `unsupported-operation`.

## Choose platform and coordinates explicitly

`get_ui_tree`, `type_text`, `press_element`, `scroll_to_element`, `wait_for_element`, `set_element_value`, `detect_keyboard_layout`, `press_key`, `long_press`, `multi_tap`, `multi_drag`, `pinch` and `perform_gesture` default to `platform: "physical"`, so calls written before simulator support route as before. Other device tools require an explicit `platform` where they accept one.

Touch coordinates are normalized `0...1` in the current interface on both platforms; a simulator's orientation is read and mapped like a phone's. AX frames use logical points; screenshots use pixels. OCR text regions are not guaranteed tap targets.

A physical tree without `pid` selects/rechecks the awake primary display-centre process (native portrait, in any orientation since 2026-11-21), or a frontmost application that does not fill the display ([foreground selection](direct-accessibility.md#foreground-selection-on-a-device)); a simulator tree the frontmost application, or the process under the screen centre when the simulator reports none. An explicit positive PID can inspect a background app; on a physical device whose display is known to be off it is refused as a tree without `pid` is (`display-off`), because a dark device's app answers no tree, and a display read that fails or cannot tell leaves `display` out (`displayUnavailable`). Node IDs belong only to one non-atomic snapshot; a node's `handle` names the same live element across calls (`by: handle`). Press/scroll selectors resolve fresh identities and apply additional guards.

Unicode text goes through `set_element_value` on both platforms: it names its target element and replaces its whole value, without the keyboard or the clipboard. Physical `paste_text` is the alternative at the current focus; it replaces the clipboard. `type_text` types at the current focus in the keyboard layout given in `layout` (default `us`; names from `list_keyboard_layouts`), does not change the clipboard, refuses the whole text at the first character that layout cannot produce, and never switches to either silently. `keyboard_type` (default `iso`) builds the table for the device's keyboard type, which matters only in the layouts whose tables differ by type; the receipt's `keyboardType` names the type used. Give the layout the device actually uses: a phone's cannot be read (receipt `deviceLayout.status: not-read`); a simulator's setting is read first, a different explicit layout is refused and `hw=Automatic`, the default, is reported as `automatic` (not a fault; `detect_keyboard_layout` finds what it resolves to). The server's `MANZANERO_KEYBOARD_LAYOUT` is not used, as targets are not. None of them approves prompts or verifies insertion.

## Results and errors

Tool content includes the CLI output as text. JSON is also returned under `structuredContent.result`; plain simulator output remains text.

### A simulator's simctl receipt

On a simulator, `boot`, `shutdown`, `reboot`, `terminate`, `install`, `uninstall` and `open-url` (MCP `simulator_state`, `reboot_device`, `app_action`) are passed to `simctl`, which prints nothing for them. When it prints nothing and exits 0, the CLI prints, and the tool returns, a receipt of what was sent instead of nothing:

```json
{
  "arguments" : ["simctl", "reboot", "<UUID>"],
  "device" : "<UUID>",
  "executable" : "/usr/bin/xcrun",
  "exitCode" : 0,
  "note" : "simctl exited with status 0 and printed nothing. This says what was sent, not what happened: read the simulator's state or screen to see the effect.",
  "operation" : "reboot",
  "platform" : "simulator",
  "stdout" : "",
  "verified" : false
}
```

`device` is the simulator's UUID; a simulator addressed by name adds `simulatorName`, the name given. The receipt reads nothing on the simulator: whether it booted, the app ended or the page opened is read afterwards, from `devices --simulators`, a tree or a screenshot. Output `simctl` does print is returned as it is (`launch`'s `bundle: pid` line, with its note), and a physical device's commands return `devicectl`'s JSON as before. `--dry-run` still prints the plan.

### Inline image options

`screenshot` and `get_screen` always save a full-resolution PNG, which is the evidence, and return its path. The image they return inline is a separate, reduced copy by default, because it is paid for in response size and in the model's context. Each call can change that:

| Parameter | Meaning | Default |
| --- | --- | --- |
| `image_include` | `false` leaves the inline image out | `true` |
| `image_max_edge` | Longest edge of the inline image in pixels, 64...8192. `8192` asks for the saved resolution | 1568 |
| `image_format` | `auto`: lossless PNG when it fits the byte cap, otherwise JPEG. `png`: always lossless. `jpeg`: always lossy | `auto` |
| `image_quality` | JPEG quality, 0.1...1. Not allowed with `image_format: png` | 0.8 |
| `image_max_bytes` | Cap on the encoded inline image, 16384...16777216 bytes | 1048576 (1 MiB) |

Reduction loses as little as it can, in this order: cap the longest edge; keep PNG if it fits the byte cap; with `auto`, switch to JPEG at the same size; only then halve the size until it fits. A screen that is already within the edge and the cap is sent as the saved file itself. Only a file that cannot be read or reduced far enough is left out, with a notice. An out-of-range option is rejected before anything is captured.

The result says what was sent in two places. A text block describes any difference from the saved file. `structuredContent.inlineImage` carries the same facts as data: `included`, `format`, `width`, `height`, `bytes` and `scale`, or `included: false` with a `reason`. Multiply a pixel position read from the inline image by `scale` to get the position in the saved file. Normalized coordinates, which the input tools take, are unaffected by any of this.

The 1568-pixel default is sized for a vision model to read interface text; larger images are commonly resized by the model before it looks at them. An agent working only from the accessibility tree can pass `image_include: false`; one that needs every pixel can pass `image_max_edge: 8192` with `image_format: png` and a larger `image_max_bytes`. The image travels as base64, about a third larger than the cap, and a host may enforce a limit of its own.

Other downloads are not embedded, parsed or symbolicated automatically.

- Unknown tools and invalid schema parameters produce JSON-RPC invalid-parameter errors.
- Backend/domain failures produce `isError: true` and diagnostics as text, plus `structuredContent.error` with the failure's `code`, `message`, `inputSent`, `retry` and `action`, the same object the CLI prints with `--error-format json`. See [errors](errors.md) for the categories and what each asks of a caller.
- A `wait_for_element` timeout is an answer: `status: timed-out` with the last observation and `isError: false` (the CLI exits 124). Session or transport failure sets `isError: true`.
- Unsuccessful readiness/doctor results preserve structured data and set `isError: true`. For doctor that means an unavailable Xcode, CoreDevice or CoreSimulator tool, or an unmet requirement (an Xcode older than 27, a macOS below 26.6); a requirement that could not be checked (`unknown`) and a missing private interface are reported in their own entries without `isError`.
- Readiness's top-level status describes CoreDevice prerequisites; inspect `ui` separately.
- Dispatch receipts retain unverified effect/release fields. Scroll callers must inspect `postconditionVerified`, even when the call exits successfully.

Follow actions with fresh observations or app-specific assertions. A completed call can have partial side effects or uncertain cleanup.

## Several steps in one call: `run_batch`

Each tool call is a round trip for the model that drives the host. `run_batch` (CLI `batch`) runs up to 30 commands for one device in the order given:

```sh
manzanero batch '[["press","--id","login"],["type","hello"],["wait","--label","Welcome","--timeout","5"]]' --device <UDID>
```

```json
{"name": "run_batch", "arguments": {"platform": "simulator", "device": "<UUID>",
  "steps": [["remote", "right"], ["wait", "--id", "probe.tv.button.b", "--until", "focused"], ["remote", "select"]]}}
```

A step is the words of one CLI command, as `manzanero --help` lists them, without `--device` or `--simulator`: the batch supplies its own target to every step. They are CLI words, not MCP tool names.

- **Every step is parsed before any runs**, by the same parser as a single command. A mistake in step 3 fails the call as a usage error and sends nothing.
- **Each step runs as it would alone**: the same guards, device lease, handoff pause and quarantine check, one after the other. Nothing is added between steps, so put a `wait` where the interface needs time.
- **It stops at the first step that fails or exits non-zero**, such as a `wait` that times out. The result then has `status: failed`, `failedStep`, one entry in `steps` for each step that ran (its `output`, or its `error` with the usual `code`, `inputSent` and `retry`), and the steps that did not run in `notRun`. The CLI exits 1; the MCP call answers with that result and `isError: false`, because the receipt is the answer.
- **Nothing is undone and nothing is repeated.** After a failed batch the earlier steps have taken effect: look at the device before continuing.
- **On a physical device a batch asks Apple's tool once for what each command asks alone** (since 2026-12-08, the human owner's decision): the device's details and its displays are read by the first step that needs them and serve every step, and the lock state is read once, after the last step. The batch's result carries `passcodeRequired` (and a `lockNote`) for all its inputs, and `displayChanged`: whether the displays read once more when the batch ended differ from the ones its steps used. A step's own result has no `passcodeRequired`. So a step inside a batch does not see a display that turned or went off after the first step; its hit tests and the device's own refusals stop it then, and `displayChanged: true` says to look at the screen before trusting the steps after the change. The same holds for the check whether the application the device names frontmost is on the display at all, which is kept while the steps are input and accessibility steps. One step can run twice: the details hold the address of the device's tunnel, and when the tunnel was replaced during the batch a step is refused before anything is sent and runs once more with details read then.
- `handoff` and another `batch` cannot be steps, and a step must act on the batch's device, so `devices`, `doctor`, `keyboard-layouts` and `ocr` are refused there. With `--dry-run` every step returns its plan and the status is `planned`.
- On a physical device or a simulator `["hold","x","y"]` keeps one contact down while the following steps run and `["release"]` lifts it; touch steps in between join the held contact's stream instead of running alone. There is no MCP tool of their own. See [holding a contact across steps](gesture-sequences.md#holding-a-contact-across-steps).
- `["settings","--hardware-keyboard","on"]` keeps the software keyboard away while the following steps run and `["settings","--hardware-keyboard","off"]` brings it back; the end of the batch, a failed step and a cancellation also switch it off, and the receipt's `hardwareKeyboard` says how each one ended. On a physical iPhone or iPad this is the only way to have it from MCP: there it lasts only while something holds it, so `device_settings` refuses `hardware_keyboard` on a device. See [a hardware keyboard on a device](device-settings.md#a-hardware-keyboard-on-a-device).

First run on one tvOS 27.2 simulator against the [tvOS probe](../internals/probe-app.md#tvos-probe): five steps (a remote press, a focus wait, a select, a searching scroll and a press) completed in about six seconds; a batch whose second step waited for an element that does not exist stopped there, and its third step, a press, did not happen. Through a real MCP session one batch completed and one failed at its first step. It has run on devices since, a pulled cable stopping one at the failed step ([record](../verification/iphone.md#phone-session-of-2026-11-21-the-days-new-commands-landscape-and-a-recording)); where, is in [status](../status.md).

## Calls sent without waiting

A client may send requests without waiting for answers, from `initialize` on. Answers can arrive in any order; match them by id.

**Startup.** Messages that arrive after an `initialize` request, except `ping`, are held until that request has been answered, then handled in arrival order. A client that writes `initialize`, `notifications/initialized` and a `tools/call` at once gets an answer to each. (The MCP specification asks clients not to send other requests before the `initialize` response; this server does not rely on it.)

**Order of tool calls.** Each `tools/call` is placed in arrival order as it is read. What it waits for depends on what it does and which device it addresses:

| Call | Waits for | Holds its device |
| --- | --- | --- |
| A mutation: anything not read-only, such as input, `press_element`, `fold_device`, `app_action`, `build_run`, `simulator_state` | Every earlier mutation of the same device to end | Until it ends, so later calls to that device wait |
| An observation: a read-only call such as `get_ui_tree`, `hit_test`, `get_screen`, `screenshot`, `wait_for_element`, `list_displays`, `get_hinge_angle`, `device_readiness`, `read_battery`, `read_battery_diagnostics`, `read_storage`, `list_web_pages`, `read_web_page` | Every earlier mutation of the same device to end | No |
| A capture: `record_screen`, `capture_frames`, `capture_console` | Every earlier mutation of the same device to end | Only until it begins, so input can follow it while it records. Later calls do not wait for its first frame: input sent right behind a capture can come before recording has started |
| `request_handoff` | Every earlier mutation of the same device to end | Until the person's response is pending; later mutations then run and are refused by the [handoff pause](#handoff-and-approvals), as before. With `until` there is no pending form, so later mutations of the device wait for the call to end instead of being refused |
| A call with no device (`doctor`, `list_devices`, `list_keyboard_layouts`, `ocr_image`, `decode_accessibility_archive`), a dry run, or one whose arguments are invalid | Nothing | No |

So mutations of one device run one at a time in the order they were sent, and a later one never overtakes an earlier one; an observation sent after a mutation sees the state after it, and never runs inside it (`fold_device`'s wait included). An observation already running when a mutation arrives does not hold the mutation up: a `wait_for_element` sent before the tap that satisfies it keeps polling while the tap runs. Calls to different devices are not ordered against each other. A device is named by its identifier as given; UDIDs and UUIDs are compared without regard to case, but an alias and the identifier it stands for are two devices here. A simulator's name is not such an alias: it is resolved to its UUID before the call is ordered, so a name and its UUID are one device. The per-device lease is unchanged: it is shared within the server process, which is what lets a capture and input run together, and keeps other processes out.

`notifications/cancelled` for a call still waiting for its device removes it: it never runs and gets no answer. Cancelling a running call cancels its task; the next call for the device starts after the cancelled one's cleanup has finished. Waiting is part of the owned operation below, so shutdown ends waiting calls too.

Why the server does this itself: the pinned SDK starts every request in a task of its own, so without it requests run in no fixed order, and a request that reached the SDK's initialization check before `initialize` finished was rejected with no answer at all (the SDK discards that error). `MCPSessionTransport` holds messages behind `initialize`, registers each `tools/call` with `MCPCallOrdering` as it is read, and passes the call's place to its handler in `params._meta` under `manzanero/ticket` (a value a client sends there is removed).

## Shutdown and operation ownership

Each tool call is registered as an owned task before device work starts. Request cancellation cancels that task and waits for its result/cleanup. Shutdown closes admissions, cancels owned operations (including calls still waiting for their device), stops the SDK transport and pending elicitation waits, then drains tasks.

| Event | Normal result |
| --- | --- |
| stdin EOF | Cancel/drain; exit 0 |
| SIGINT / SIGTERM | Cancel/drain; exit 130 / 143 |
| Cleanup grace expiry or repeated signal | Forced exit; cleanup is uncertain. If an input was running, the next input to that device is refused as `device-quarantined` until `clear_quarantine` |

The runtime grace is 30 seconds. Interrupted input does not publish an ordinary success receipt. Embedded sessions stop/drain without exiting their host process and cannot restart after shutdown.

Within one session, the ordering above serializes each device's mutations. It does not reach other processes: independent CLI/server processes are coordinated only by the per-device lease that input and native capture take, which fails at once rather than waiting. Blocking Apple calls can delay cancellation; force exit, crashes and disconnects do not guarantee release or roll back text/clipboard/app changes.

## Handoff and approvals

`request_handoff` with `until` watches the device and ends by itself when it shows the condition, with no form ([handoff](handoff.md#watching-the-device---until)); prefer it. Without `until` it uses a host form when form elicitation is advertised. The form has no fields: the host's own Accept acknowledges the person's response, not device success, and Decline or Cancel do not. Pending handoff pauses that device's mutations within the same server process while leaving observations available.

Do not send passcodes, keys or pairing-file contents through tool arguments. No MCP tool initiates pairing. A device is paired with the Mac through Xcode/CoreDevice; the tool's own pairing with an Apple TV is the CLI's `manzanero pair`, run by a person at a terminal ([transport](../internals/transport.md#a-pairing-of-the-tools-own)).

Read-only/destructive annotations are host hints, not permission enforcement. See [handoff](handoff.md) for identity and completion rules.

## Protocol and validation

The SDK is pinned to 1.0.0. Supported protocol versions are `2025-11-25`, `2025-06-18`, `2025-03-26` and `2024-11-05`, the revisions opened with `initialize`. The SDK can also serve the stateless `2026-07-28` revision, but the server is configured not to (`AppleMCPServer.configuration`): that revision has no `initialize` to hold calls behind and no server-to-client request for the handoff form, and a request for it is answered with error -32022. A message from the host longer than 16 MiB ends the session: the SDK's stdio transport closes its input on it (its default limit, which applies to what it reads, not to what the server sends). The implementation follows the pinned [stdio](https://modelcontextprotocol.io/specification/2025-11-25/basic/transports) and [tool](https://modelcontextprotocol.io/specification/2025-11-25/server/tools) specifications.

HTTP/authentication, resources/prompts, automatic prompt detection, general progress and durable sessions remain absent.

Opt-in `test:mcp-*` tasks exercise real stdio. Read their help before running: some read state only; others press, type, scroll or record. [Development tasks](../contributing/development-tasks.md) lists useful entry points, and [verification](../verification/readme.md) separates scoped live results from local protocol tests.

## Rules for changing this

### One parser for the CLI and MCP

- **One parser for both front ends.** The grammar is `manzanero <operation> [operands] (--device <UDID> | --simulator <UUID>)`, defined with Swift Argument Parser in `CLI.swift` (root, shared option groups, target resolution with `MANZANERO_DEVICE`/`MANZANERO_SIMULATOR`) and `CLICommands.swift` (one `ParsableCommand` per operation, with its help). `main.swift` calls `CLI.parse`, never the library's `main()`, and keeps the exit path: usage errors exit 64, other failures 1.
- `MCPServer.swift`/`MCPTools.swift` (stdio MCP) build a new-grammar argument array per tool and run it through the same parser with `CommandService.run`. An MCP tool is a hand-written schema plus that mapping, so a new operation is a command type plus its execution in `CommandService`, then exposed by both adapters. Generated help is the command reference; give each command an abstract and, where a caveat matters, a discussion.
- **`CommandService.execute` dispatches on a typed `CommandRequest`** (`CommandRequest.swift`). Each command type builds its request in `request(_ target:)`, which is where operands are validated by the operation's own type: `CoreDeviceInput.validated` (in-process physical input and AX), `SimulatorInput` (in-process simulator input and AX), `HandoffCommand`, `ScreenCommand`, `RecordingCommand`, `BuildRunCommand`, `AppDiagnosticsCommand`, and `DeviceOperation`/`DeviceCommand.plan` for the `devicectl`/`simctl` wrappers. The request also says whether a command is read-only (`isReadOnly`), which device the handoff pause sees (`addressed`) and whether it runs under the signal scope (`signalContext`). No code recognises argument arrays below the parser.
- **`coredevice` is the only physical backend for input and AX.** They have no backend option and always run in process. Recording is the one exception: `record --backend devicectl` (the default, which the iPhone 13 mini refused with error 1001) or `coredevice`; `frames` uses the same in-process stream as `coredevice` recording.
- An MCP call is parsed twice, once to put it in its device's order and once to run it: the run resolves a simulator's name against the listing the first parse read (`MCPCallLane.classify`, carried by the ordering's `Slot`), so the Mac's simulators are listed once per call and the lane and the run cannot name different simulators.
- In MCP, `MCPSessionTransport` holds requests behind `initialize` and `MCPCallOrdering` runs each device's mutations in arrival order (`docs/guides/mcp.md#calls-sent-without-waiting`). `MCPToolOperations` closes admissions, cancels and drains on EOF with a 30-second forced-exit deadline.
- `pair` is not an MCP tool; the device form of `settings --hardware-keyboard` is reached only through `run_batch`.

### Batches

- **`batch` holds parsed requests, not text.** `BatchCommand` parses every step with `CLI.invocation` when the request is built, so a bad step fails before any runs, and `CommandService` then calls `execute` once per step: a step gets no path of its own. A new operation needs nothing to be usable in a batch. `handoff`, another batch and commands that address no device are refused as steps.
- **A physical batch reads the device once, not once per step** (`BatchReads`, a task-local set by `CommandService.runBatch`; the human owner's "do 1, 2 and 3" of 2026-12-08; `docs/guides/mcp.md#several-steps-in-one-call-run_batch`). In a batch the details and the displays are read by the first step that needs them, the lock state once at the end, and the result has `displayChanged` and `passcodeRequired`; steps inside carry no `passcodeRequired`. Outside a batch a command reads everything itself and its one details read serves all its identity reads.
- The details hold the tunnel's address, so details kept across steps are refused by `NativeTunnelAssertion` when the tunnel was replaced (the batch then runs that step once more with fresh details, the only repeat a batch makes, and only on that refusal, where nothing was sent); `chooseProcess` takes a placed window from the application's own snapshot before reading the selected process's tree; and `foregroundProcess` asks whether the frontmost application is on the display (`WindowPlace.reaches`) once per session, and a batch keeps only the answer "not reached", forgetting it at a step that is not input or accessibility.
- Do not add a per-step `devicectl` read back into a batch, and do not keep anything across steps that a step could have changed. Time a slow device command by request before changing anything (lesson: `docs/contributing/lessons.md#batches-on-a-device`).

### The server's instructions and the skill

- The MCP server's instructions (`MCPServerInstructions` in `MCPServer.swift`) carry the skill's working rules in short, because an agent with the MCP tools uses them directly and never reads the skill: change them with the skill, and `MCPServerInstructionsTests` fails on a tool they name that the server does not offer.
- `skills/manzanero/SKILL.md` is a skill for any agent that installs the tool, not for this repository's own work, and `mise run package` copies it into the release archive (the human owner's decision of 2026-11-29), where `test:package` compares it with the repository's, so what it says is published with every release: it names no device of this Mac, no privacy rule of a particular device and nothing from `docs/verification/`.
- Every command line in the skill must parse (run each with `--dry-run` after changing it), and when a command's form or a rule of use changes, the skill changes with it. Its `evals/` hold two tasks run against the probe on a simulator, each by a fresh agent with the skill and by one with the tool's help alone.
- When a recovery step is learnt, put it where the tool's users read it: refusal text, the skill, these instructions and the guide.
- An MCP host keeps running the server binary it started. After a rebuild, have the human owner reconnect the server before testing a change through the host.
