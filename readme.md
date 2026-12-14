# Manzanero

Manzanero lets you inspect and control Apple devices from your Mac, either through terminal commands or an AI agent. Use it to capture screens, read on-screen controls, tap, swipe, type, manage apps and record test sessions. Its command-line interface and optional MCP server share the same operations, using Apple developer tools and frameworks.

The project is young: version 0.x, and commands may still change between releases.

Physical iPhone control is the current priority, and reliable unattended testing is still unfinished. iPhone, iPad, Apple Watch, Apple TV and iPhone Duo are in scope, with support varying by device and operation.

Most live evidence comes from one iPhone 13 mini; one Apple TV 4K runs almost every command too, and an Apple TV HD on tvOS 26 runs input, accessibility and sleep and wake, best effort, without pictures, recording or logs. One iPad, one Apple Watch and one iPhone Duo have run inside the project's own probe apps (the watch and the Duo every command family that stays in the probe; the Duo folded and unfolded). An iOS 26 simulator runs what an iOS 27 simulator runs, touch included while it is unlocked; an iPad on iPadOS 26 runs only reads by `--pid`, files, builds and recording, because it offers no display information before 27. See [status at a glance](docs/status.md) for one table of what works where and its limits, before relying on another device or operation, and the [roadmap](docs/roadmap.md) for what has been achieved and what is still open.

<img src="docs/assets/manzanero-clay.png" alt="A cheerful orchard worker biting an apple beside a tree growing a phone, a foldable iPhone Duo, a tablet, a watch and an Apple TV with its remote." width="560">

*Manzanero* is Spanish for an apple tree or a person who grows or gathers apples—a fitting name for a tool that tends to your Apple devices.

## Install

```sh
brew install kikeenrique/tap/manzanero
manzanero doctor
```

Releases are published on [GitHub](https://github.com/kikeenrique/manzanero/releases), each with its notes, and the Homebrew tap follows the newest: `brew install kikeenrique/tap/manzanero`. Each is one Apple silicon archive that states the requirements below, with the [installing guide](docs/guides/installing.md) and the [skill](skills/manzanero/SKILL.md) inside; v0.2.0 is the first published as a release rather than a prerelease. From v0.1.0-beta.3 its binaries are signed with a Developer ID and notarized, so a hand-downloaded copy runs too. See [installation](docs/guides/installing.md), [release preparation](docs/contributing/releasing.md) and the [public-readiness review](docs/contributing/public-readiness.md).

## Build and start

You need an Apple silicon Mac with macOS 26.6 or later and Xcode 27 or later selected, plus [mise](https://mise.jdx.dev/) and xcsift to build. Every device operation goes through Xcode's tools and frameworks, and Xcode 27 has no Intel build, so there is no Intel version. The package declares Swift 6.2 language support, but its pinned dependency graph currently requires the Swift 6.4 toolchain that Xcode 27 ships. `manzanero doctor` checks the Xcode and macOS minimums.

```sh
mise run build
mise run cli -- --help
mise run cli devices
mise run cli devices --simulators
mise run cli devices --simulators --booted
mise run cli doctor
```

`devices --simulators` lists every available simulator with all its details; `--booted` keeps the booted ones and `--name <name>` those with exactly that name (not a search). A filter that matches nothing prints an empty list and exits 0; without a filter the output is simctl's JSON as it is. Physical devices are not filtered, so both options without `--simulators` are a usage error.

`mise run cli` runs the built executable; it does not build it. In the guides below, substitute `mise run cli` for bare `manzanero` when working from this checkout, or run `.build/debug/manzanero` directly. A source build does not install a global command. `manzanero <command> --help` describes one command; `mise run completions` writes shell completion scripts under `tmp/completions`.

Commands name the operation first and the target as an option: `--device <UDID>` for a physical device or `--simulator <UUID>` for a simulator (or its exact name, when no other simulator has it: [a simulator by name](docs/guides/simulator-input.md#a-simulator-by-name)). Set `MANZANERO_DEVICE` or `MANZANERO_SIMULATOR` to use one target for a whole session; an explicit option always wins. Replace angle-bracket placeholders with your values. For physical commands, choose the hardware UDID from the physical inventory, rather than a simulator UUID. Create output parent directories before capturing or copying files.

## Prepare a physical device

Pair and trust the Mac using Apple's normal setup. Enable Developer Mode and **Settings → Developer → Enable UI Automation** on the device. Keep it awake and unlocked for the verified UI flows; most were run in portrait, and the accessibility commands accept a phone in landscape since 2026-11-21. A phone with a passcode works; `wake` stops at the lock screen and never enters a passcode, and [`handoff --until unlocked`](docs/guides/handoff.md#watching-the-device---until) waits for a person to unlock it. Setting a passcode on an already paired phone dropped its pairing once, so pair again if `readiness` reports it unpaired.

```sh
mise run cli readiness --device <hardware-UDID>
```

The top-level readiness status covers CoreDevice prerequisites. Inspect its separate `ui` report for display power and passcode observations. Neither report verifies UI Automation permission or proves that the current UI is unlocked. [Readiness guidance](docs/guides/readiness.md) explains the fields and preparation steps.

## Observe, act, inspect again

```sh
mise run cli screenshot tmp/before.png --device <UDID>
mise run cli tree --device <UDID>
mise run cli tap 0.5 0.5 --device <UDID>
mise run cli screen auto --device <UDID>
```

Physical touch coordinates are normalized `0...1`, with the origin at the top left. Accessibility frames use logical points; screenshot dimensions use pixels. A dispatch receipt does not verify an action's effect. Inspect fresh state after every action, especially after an error or interruption.

| Need | Command or guide |
| --- | --- |
| What works where, in one table | [Status at a glance](docs/status.md) |
| Buttons, tap, swipe, drag, long press, keys and key combinations (`key a --modifier command`) | [Physical input](docs/guides/native-input.md), [keys](docs/guides/native-input.md#direct-named-keyboard-keys); `double-tap` is a [preset](docs/guides/gesture-sequences.md#presets) |
| Pinch or coordinated contacts | [Multitouch](docs/guides/multitouch.md), [timed sequences](docs/guides/gesture-sequences.md) |
| Text entry | [Typing in a named keyboard layout](docs/guides/physical-typing.md) ([layout research](docs/archive/keyboard-layouts.md), [finding the device's layout](docs/guides/physical-typing.md#finding-the-layout-detect-layout), [the keyboard type](docs/guides/physical-typing.md#the-keyboard-type)), [Unicode text by set-value](docs/guides/simulator-input.md#unicode-text-set-value), [Unicode paste](docs/guides/native-input.md#direct-unicode-paste), [filling a field and reading it back](docs/guides/direct-accessibility.md#filling-a-field-fill) (`fill`), [a password from a file or standard input](docs/guides/physical-typing.md#passwords-and-other-secret-text) (`--text-file`), never echoed |
| Screen, hierarchy, OCR; a compact tree, one node per line (`tree --compact`) | [Screen inspection](docs/guides/screen-understanding.md), [accessibility](docs/guides/direct-accessibility.md), [tree output](docs/guides/direct-accessibility.md#tree-output-and-consistency) |
| What a tap at a point would reach, read only (`hit`) | [`hit`](docs/guides/direct-accessibility.md#what-a-tap-would-reach-hit) |
| Long press, double tap, multi-tap, swipe or drag on an element instead of a point | [Gestures by element](docs/guides/direct-accessibility.md#gestures-by-element) |
| A slider set to a percentage and read back (`slider`) | [Setting a slider](docs/guides/direct-accessibility.md#setting-a-slider-slider) |
| Going back a screen or dismissing a sheet without coordinates or words (`back`), and an iPad window zoomed, minimized, closed, tiled to one half, arranged with the others (fill, halves, thirds, quarters) or put into Slide Over by its own controls (`window`) | [Going back](docs/guides/direct-accessibility.md#going-back-back), [a window's controls](docs/guides/direct-accessibility.md#a-windows-controls-window) |
| Accessibility press or scroll by identifier, label or current value (`--with-value`), exact or by part or pattern (`--match contains\|regex`), and choosing among elements that share one (`--trait`, `--index`); a tap at the frame's centre for an element accessibility misreads as hidden (`press --tap-if-hidden`) | [Selector actions](docs/guides/direct-accessibility.md#current-guarded-native-press), [when accessibility says not visible](docs/guides/direct-accessibility.md#when-accessibility-says-not-visible) |
| Rotation, appearance and text size, the hardware keyboard that keeps the software keyboard away (a simulator's, or a device's while held), a simulated location, status bar overrides, reading the clipboard and putting text on it (`clipboard --set`, `--text-file`) | [Device settings](docs/guides/device-settings.md) |
| Launching an app with arguments, environment, language or locale, and waiting until it is in front; terminating it by bundle identifier | `manzanero launch --help` ([`--wait-front`](docs/guides/direct-accessibility.md#waiting-for-a-launched-app-launch---wait-front)), `manzanero terminate --help` |
| Reading and pressing a web page | [Web content](docs/guides/direct-accessibility.md#web-content) |
| Acting in an app in a window, beside the display's centre or in split view (an iPad's window, a foldable iPhone's letterbox or pane), placed on a device by read-only hit tests, under Stage Manager too; with two windows, the other app named with `--pid`; a system alert pressed in landscape | [Applications in windows](docs/guides/direct-accessibility.md#applications-in-windows), [foreground selection](docs/guides/direct-accessibility.md#foreground-selection-on-a-device) |
| Video, with the device's sound if asked (`--audio`), for a set time or [until a signal](docs/guides/recording.md#open-ended-recording), or many screenshots in a row | [Recording](docs/guides/recording.md), [sound](docs/guides/recording.md#sound), [frames](docs/guides/recording.md#frames-repeated-screenshots-from-one-stream) (to files, or `--stdout` for a pipe), [recovery after a lost stream](docs/internals/recording-recovery.md) |
| Build, install and launch an iOS app | [Build & Run](docs/guides/build-run.md) |
| A step that needs a person (unlock, pairing, a permission prompt) | [Human handoff](docs/guides/handoff.md): `handoff --until` watches the device and ends by itself |
| Several commands in one call | [`batch`](docs/guides/mcp.md#several-steps-in-one-call-run_batch): up to 30 steps in order, stopped at the first failure; on a device or a simulator, [`hold` and `release`](docs/guides/gesture-sequences.md#holding-a-contact-across-steps) keep a contact down across steps |
| Input sent to a locked phone | [Lock state in receipts](docs/guides/native-input.md#receipts-and-partial-effects) |
| The same on a booted simulator, an iOS 26 one included | [Simulator input and accessibility](docs/guides/simulator-input.md), [an iOS 26 simulator](docs/guides/simulator-input.md#an-ios-26-simulator) |
| What a simulator's `boot`, `install`, `open-url` and the other `simctl` commands answer, since `simctl` prints nothing for them | [A simulator's simctl receipt](docs/guides/mcp.md#a-simulators-simctl-receipt) |
| Apple TV, Apple Watch and iPhone Duo simulators: displays, fold, remote (with paths and taps on its touch surface), Digital Crown, typing on a watch's on-screen keyboard | [Apple TV](docs/guides/apple-tv.md), [Apple Watch](docs/guides/apple-watch.md) and [iPhone Duo](docs/guides/iphone-duo.md) |
| A physical Apple Watch: Digital Crown, side and Action buttons, typing by the on-screen keys (`type --pid` when its foreground cannot be read), battery and storage, and recording its H.264 screen, checked inside the project's watchOS probe; it sleeps between commands, so launch the app and send the steps in one `batch` | [Other families](docs/guides/apple-watch.md#digital-crown-and-side-button-apple-watch), [watchOS probe](docs/internals/probe-app.md#watchos-probe) |
| A physical iPhone Duo: every command follows the display in use, folded or unfolded, with touch on each display's own touchscreen | [Other families](docs/guides/iphone-duo.md#a-physical-iphone-duo) |
| A new simulator of a named type and runtime | `manzanero create-simulator --help` |
| A device's battery level and charging state, read-only | [Battery](docs/guides/battery.md) (`battery`, MCP `read_battery`) |
| A device's battery cycle count, capacities, voltage and current, read-only | [Diagnostics](docs/guides/diagnostics.md) (`diagnostics battery`, MCP `read_battery_diagnostics`) |
| A device's storage capacity and free space, read-only | [Storage](docs/guides/storage.md) (`storage`, MCP `read_storage`) |
| A simulator's inspectable web pages, and one page's title, address, ready state and visible text, read-only through its Web Inspector | [Web pages](docs/guides/web-pages.md) (`web pages`, `web read`; MCP `list_web_pages`, `read_web_page`) |
| Restarting a device or a simulator | `manzanero reboot --help` (MCP `reboot_device`) |
| A device's installed profiles, such as Apple's watchOS logging profile | `manzanero profile list --help`, `manzanero profile remove --help` |
| A physical Apple TV: trees with focus, the Siri Remote and its swipes, a held Home (Control Centre), recording, `remote sleep` and `remote wake`; tvOS 26 best effort | [A physical Apple TV](docs/guides/apple-tv.md#a-physical-apple-tv), [sleep and wake](docs/guides/apple-tv.md#sleep-and-wake), [tvOS 26](docs/guides/apple-tv.md#a-tvos-26-apple-tv) |
| Seeking in Apple's player on an Apple TV: arrows, swipes and `scrub --to <time>` | [Seeking](docs/guides/apple-tv.md#seeking-in-apples-player) |
| How a command reaches a device, and the tool's own tunnel | [Transport](docs/internals/transport.md), [the services a device offers](docs/internals/device-services.md) |
| A row further down a long list | [`scroll --search`](docs/guides/direct-accessibility.md#searching-a-list-that-loads-its-rows---search) |
| Why the app misbehaved: its unified log, stdout/stderr, last crash | [App logs, console and crashes](docs/guides/app-logs.md) (`logs` for one process, a group or all, with filters, on simulators and devices, debug lines included on a device, and on an Apple Watch with [Apple's logging profile](docs/guides/app-logs.md#an-apple-watch); `console`; `last-crash`) |
| What a failure means and whether to retry | [Errors and exit codes](docs/guides/errors.md) |
| An Apple TV: pair the tool with it once (`manzanero pair`); its accessibility commands need that pairing, because Apple's tunnel is not used for an Apple TV | [A pairing of the tool's own](docs/internals/transport.md#a-pairing-of-the-tools-own) |
| Input refused as `device-quarantined` | [Quarantine and `clear-quarantine`](docs/guides/native-input.md#quarantine-after-an-uncertain-release) |

Physical input, accessibility and native video need no separate device helper. The CLI has no routes to AXe, idevice or ipb executables, and the process runners refuse them at runtime. Simulator app/lifecycle/capture commands use `simctl`; simulator trees, element actions, waits, touch with one to five contacts, gesture sequences, buttons, keys, typing and `set-value` run in process on a booted simulator ([simulator input](docs/guides/simulator-input.md)). Simulator `wake` and `paste` are refused.

## Apps, files and reports

These commands use the selected Xcode's `devicectl`:

```sh
mise run cli apps --device <device>
mise run cli processes --device <device>
mise run cli launch com.example.app --device <device>
mise run cli launch com.example.app --relaunch --env NAME=VALUE --device <device> -- -AppArgument YES
mise run cli terminate com.example.app --device <device>
mise run cli install 'tmp/My App.app' --device <device>
mise run cli files list com.example.app Documents --device <device>
mise run cli files pull com.example.app Documents/data.json tmp/data.json --device <device>
mise run cli reports list --device <device>
mise run cli reports get 'My App.ips' 'tmp/My App.ips' --device <device>
```

Container paths are relative; `.` means the selected domain's root. Listings are nonrecursive. Access depends on the app/device's authorization. `files pull` and `files push` copy a file or a whole directory: `files pull com.example.app . tmp/container --device <device>` saves the app's whole container as a folder, the one Xcode's Device Hub downloads. Copies can overwrite destinations, and nothing in a container can be deleted, so a container cannot be replaced. `terminate` takes a bundle identifier on every platform, and a PID on a device; on a device the bundle must have exactly one running process. App arguments follow `--`, after every option of `manzanero`'s own.

Add `--dry-run` to a device command to print its plan as JSON without contacting the device; `devices`, `doctor`, `keyboard-layouts`, `ocr` and `mcp` refuse it as a usage error, although their help lists the option. Most physical wrappers preserve `devicectl` JSON; some simulator commands return plain text. A failure prints its message on stderr and exits 1, or 64 when the call itself is wrong; with `--error-format json` (or `MANZANERO_ERROR_FORMAT=json`) it prints one JSON object instead, with a category, whether input may have reached the device, and whether a retry is safe. See [errors](docs/guides/errors.md).

## MCP

Configure your host to launch the executable by absolute path with argument `mcp`. The server shares the CLI's operations and backend limits.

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

Host configuration formats vary. Set a suitable working directory: relative files and temporary artifacts are created there. The host controls approvals; the server has no approval UI of its own. The server has 66 tools, and its instructions give every connected agent the skill's working rules in short; see [MCP tools and lifecycle](docs/guides/mcp.md).

## A skill for agents

[`skills/manzanero/`](skills/manzanero/SKILL.md) is a skill that teaches an AI agent to use the tool: how to find a target, the look, act, look again loop, selecting elements before tapping points, and how to read a failure. Each release archive carries its `SKILL.md` beside the binary, so it matches the version installed. Copy the folder into the agent's skills directory (for Claude Code, `~/.claude/skills/`). Its `evals/` folder holds the tasks it is checked with.

## Limits that matter

- A physical `batch` reads the device's details, displays and lock state once for all its steps, which took about half the time per step of separate commands on a device over Wi‑Fi; a step inside it does not see a display that turned or went off after the first step, and the batch's result says so in `displayChanged` ([batches](docs/guides/mcp.md#several-steps-in-one-call-run_batch)).
- Native input and AX actions are experimental. Successful transport acknowledgements are not UI assertions.
- Native video has scoped CLI/MCP verification, including one five-minute capture and one recording with AX inspection and Home control. With the macOS firewall on, the executable needs an allow rule or recordings get no video; `doctor` reports it ([recording](docs/guides/recording.md#the-macos-firewall-can-drop-the-video)). A recording without `--audio` restarts a lost stream up to three times and keeps one movie with its gaps listed, and one that cannot recover keeps what it captured as `status: partial`; it recovered across a pulled cable on the test phone. `frames` restarts the same way, and so does a recording with sound since 2026-11-22, checked on the test phone ([recovery](docs/internals/recording-recovery.md)).
- SIGINT/SIGTERM and MCP EOF attempt owned cleanup. Forced exits and failed transports do not have a release guarantee: after one during an input, further input to that device is refused until you have looked at it and run `clear-quarantine` ([quarantine](docs/guides/native-input.md#quarantine-after-an-uncertain-release)). A second `manzanero` process is refused input to a device another one is controlling.
- A recording carries the device's sound only with `--audio`, and an app may mute its own player while the screen is captured ([sound](docs/guides/recording.md#sound)). Since 2026-11-21 the sound stays in step with the picture and lasts the whole recording; checked on the test phone, and for three quiet minutes on the Apple TV.
- `manzanero pair` leaves a pairing identity for the device under `~/Library/Application Support/manzanero/pairings/`. It is a private key: whoever can read it can open a tunnel to that device.
- Beside it the tool keeps two small files of its own working state, neither a secret: `service-ports.json` (a device's accessibility port per tunnel) and `window-places.json` (where a window or pane was last measured, as numbers, confirmed again before each use). Both can be deleted at any time.
- A web page is read and pressed as a tree of its own, apart from the browser around it, and has been checked in Chrome, Safari and an app's own web view on the test phone ([web content](docs/guides/direct-accessibility.md#web-content)). `set-value` does not change a web input; press it and `type`.
- Live screen mirroring, broad Apple-family coverage and several simulator/diagnostic paths remain incomplete.
- Screenshots, app lists, logs, clipboard data and artifacts under `tmp/` can contain private information. Do not commit or share them without review.

## For contributors

Run `mise run test` for local checks, `mise run check:hardened` to run the build under the hardened runtime a release is signed with, and `mise tasks validate` for task definitions. Device tests are opt-in and may mutate the selected device; read their help first.

The [documentation index](docs/readme.md) lists every page. Start with [architecture and dependencies](docs/internals/dependencies.md), [development tasks](docs/contributing/development-tasks.md), the [roadmap](docs/roadmap.md) and [verification](docs/verification/readme.md). The roadmap lists what has been [achieved](docs/roadmap.md#achieved), by area, and what is pending, the [hardware runs still owed](docs/roadmap.md#hardware-runs-owed) included; [decisions](docs/decisions.md) lists what the human owner decided. Protocol and implementation references are collected in [accessibility notes](docs/internals/accessibility-protocol.md), [transport notes](docs/internals/transport.md) and the [AXe review](docs/archive/axe-physical-review.md). The [probe app](docs/internals/probe-app.md) is a fixture iOS app for measuring touch delivery, driven by the [touch measurement runner](docs/internals/probe-touch-runner.md), and for checking [app log capture](docs/guides/app-logs.md) and text entry against known values. Repository workflow rules are in [AGENTS.md](AGENTS.md), each area's rules at the end of its page, how each test device may be used in [test devices](docs/contributing/test-devices.md) and the stories behind the rules in [lessons](docs/contributing/lessons.md); how the docs are kept consistent is in [documentation maintenance](docs/contributing/documentation.md), and CI history in the [CI review](docs/archive/ci-review.md).

Research notes and proposals, kept as historical records with a status line at the top: [simulator input](docs/archive/simulator-input-research.md), [app logs](docs/archive/app-logs-research.md), [keyboard layouts](docs/archive/keyboard-layouts.md), [other simulator families](docs/archive/other-families-research.md), [folding the iPhone Duo](docs/archive/duo-fold-research.md) and the [argument parser proposal](docs/archive/cli-argument-parser-proposal.md).


## License

Manzanero is available under the [MIT license](license). Third-party components retain their respective licenses and notices in `ThirdParty/`.
