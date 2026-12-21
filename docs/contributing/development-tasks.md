# Development tasks

Executable Bash tasks live under `mise/tasks/`. `mise.toml` selects that directory and defines shared environment templates; task names use directory namespaces.

```sh
mise run build
mise run test
mise run cli -- --help
mise run cli key backspace --device fixture --dry-run
mise run completions
mise tasks
mise tasks validate
```

`cli` forwards literal arguments to the built executable and does not build it (put `--` before `--help`, which mise would otherwise take). `completions` builds and writes zsh, bash and fish completion scripts under `tmp/completions`. Swift build/test tasks use xcsift and pipefail, so a formatter's success cannot hide a failed compiler command.

## Task groups

| Task | Purpose |
| --- | --- |
| `build`, `test`, `cli`, `completions` | Main executable, local regression checks and shell completion scripts |
| `package`, `test:package` | [Release packaging](releasing.md) and the archive smoke test |
| `release <version>` | The whole release from the human owner's own terminal: `check:secrets` and `check:identifiers` since the previous tag, the version commit, the tag and one atomic push of `main` and the tag, CI's draft (or `release:ci` here), `release:notarize`; a rerun continues ([releasing](releasing.md#publish-a-release)) |
| `release:ci <version> [--no-release]` | What CI's release workflow runs, and what `release` runs here when no workflow run comes: validate, test, package, then the draft prerelease with the ad hoc archive; `--no-release` stops after packaging |
| `release:notarize <version> [--local] [--no-publish]` | On this Mac only: sign the draft's binaries with the Developer ID, notarize them, replace the draft's assets and publish it ([notarization](releasing.md#notarization)); `--local --no-publish` signs and notarizes a locally packaged archive and changes no release |
| `check:secrets [--all \| --since <rev>]` | Gitleaks 8.30.1 over the commits after `origin/main` (or `<rev>`; every commit with `--all`) and the tracked files ([public readiness](public-readiness.md#how-the-scan-is-run)) |
| `check:hardened [--binary <path>] [--signed] [--simulator <UUID>]` | Runs a build under the hardened runtime, as a release is signed: by default a copy of `.build/debug/manzanero` signed ad hoc with it; `--signed` checks a binary as it is (the release's). It must report the source's version, and `doctor` must load every private-interface capability; `--simulator` also opens Settings on that booted simulator and runs a `tree`, a `tap` and a two-second `record`. CI runs it on every commit and `release:notarize` on the signed binary ([the hardened runtime](releasing.md#the-hardened-runtime)) |
| `check:identifiers [--since <rev>]` | Fails if lines added since `origin/main` (or `<rev>`), or their commit messages, carry this Mac's device identifiers, names given to its devices, signing hashes and team IDs, the account name, home path or git identity; the terms are read from the Mac each time and never written |
| `test:mcp-*` | Real stdio integration; some read only, others mutate the selected device. `test:mcp-live <UUID>` runs against a booted simulator |
| `test:media-*`, `test:native-tunnel`, `test:rsd-*` | Opt-in native transport/media diagnostics |
| `test:os-trace-relay <UDID> <pid>` | Opt-in experiment: a bounded read of one process's log entries from a phone's `os_trace_relay`, then a reopen; read-only, result under `tmp/os-trace-relay/` ([research, Q6](../archive/app-logs-research.md#6-open-questions-and-settling-experiments)) |
| `test:device-tunnel <UDID>` | Opt-in experiment: open the tool's own tunnel to an unlocked device, on its cable or on the network, and read its service directory through it; read-only ([state](../internals/transport.md#a-tunnel-of-the-tools-own)) |
| No task: `MANZANERO_REMOTE_TOUCH_DEVICE=<UDID>` and `MANZANERO_REMOTE_TOUCH_SWIPE=swipe-right` with `swift test --filter RemoteTouchProbeTests` | The check `remote swipe-*` on a device came from: one swipe to a touch-pad service created on a physical Apple TV. Sends input; have the tvOS probe in front ([record](../verification/apple-tv.md#the-remotes-swipes-on-the-apple-tv-4k)) |
| No task: `MANZANERO_WINDOW_PLACE=hits` with a command on an iPad simulator | Places an app's window by the hit tests a device's session uses (`WindowPlace`) instead of SpringBoard's card, so the two can be compared on the same window; read only, nothing else changes ([applications in windows](../guides/direct-accessibility.md#applications-in-windows)) |
| No task: `MANZANERO_INSPECTOR_PRESS=0` | Turns off the Inspector's cursor for `press` on a physical Apple TV, which then goes by the tool's own paired tunnel only and is refused without it |
| No task: `MANZANERO_KEYBOARD_SERVICE_DEVICE=<UDID>` with `swift test --filter KeyboardServiceProbeTests` | Lists a device's Universal HID services on a connection of its own (`ADCListUniversalHIDServices`); with `MANZANERO_KEYBOARD_SERVICE_CREATE=1` it also opens the keyboard service `settings --hardware-keyboard` holds (`ADCOpenKeyboardService`) and keeps it for `MANZANERO_KEYBOARD_SERVICE_HOLD` seconds (default 20, at most 900); while it is held iOS counts a hardware keyboard as attached and offers Settings' Hardware Keyboard page. A list on another connection does not show a held service, so the listing cannot tell whether one is held elsewhere. Sends no key ([record](../verification/iphone.md#settings---hardware-keyboard-on-the-phone-2026-11-27)) |
| No task: `MANZANERO_LOCKDOWN_DEVICE=<UDID>` with `swift test --filter LockdownValuesProbeTests` | Reads a physical device's lockdown domains `com.apple.mobile.battery` and `com.apple.disk_usage` through Apple's MobileDevice framework over the Mac's own `remoted` (`ADCCopyLockdownValue`) and prints each key, its type and its value on stderr; a second test reads the device through the MCP tools `read_battery` and `read_storage`, in process. Read-only ([record](../verification/apps-and-logs.md#battery-and-storage-from-lockdown-values-on-the-phone-2026-11-28)) |
| No task: `MANZANERO_DIAGNOSTICS_DEVICE=<UDID>` with `swift test --filter DiagnosticsRelayProbeTests` | Opens a physical device's diagnostics relay through Apple's MobileDevice framework over the Mac's own `remoted` (`ADCOpenDiagnosticsRelay`), sends its one fixed request, the IORegistry read of `IOPMPowerSource` (`DiagnosticsRelay.powerSourceRequest`), and prints the reply's keys, types and values (on stdout, inside the test run's output, one nested level deep; the reply includes the battery's serial number, so do not paste it into the docs). Read-only ([record](../verification/apps-and-logs.md#the-diagnostics-relays-power-source-entry-on-the-phone-2026-11-28)) |
| No task: `MANZANERO_KEEP_STREAM=1` with `frames` | A diagnostic: `frames` also keeps the stream as it arrived beside the frames, `stream.h265` (Annex B) and `packets.txt` (one line for each RTP packet, with its header extension, payload type and first two payload bytes, and the first 48 payload bytes of the first 20 packets; that showed a watch's stream to be H.264), to be read and decoded again without the device. It is how the Apple TV's damaged video was traced ([record](../verification/media.md#the-apple-tvs-video-stream-read-packet-by-packet)) |
| No task: `MANZANERO_SHIM_DEVICE=<UDID>`, `MANZANERO_SHIM_SELECTORS=<UDID>` or `MANZANERO_SHIM_WALK=<UDID>` with `swift test --filter AccessibilityShim` | Opt-in experiments on the accessibility daemon reached through the Mac's `remoted`: the first shows that the tool's tree code is refused there; the second asks the audit server for an element, and for the attributes named in `MANZANERO_SHIM_ATTRIBUTES` (one new name at a time, then read `last-crash --process axauditd`); the third moves the Inspector's cursor (`MANZANERO_SHIM_STEPS`, with `MANZANERO_SHIM_SETUP=monitor,events`, without which the device answers nothing), reads what the device lists (`MANZANERO_SHIM_READ=1`, `MANZANERO_SHIM_TREE=1`) and writes what it saw to `tmp/shim-walk.txt`. The first two are read-only; a walk can scroll a list, and `MANZANERO_SHIM_PRESS=<identifier>` presses that element ([record](../verification/transport.md#the-inspectors-cursor-the-whole-hierarchy-and-a-press-through-the-shim)) |
| No task: `MANZANERO_WEBINSPECTOR_SIMULATOR=<UUID>`, optionally `MANZANERO_WEBINSPECTOR_BUNDLE=<bundle id>`, with `swift test --filter WebInspectorSimulatorProbeTests` | `web pages` and `web read` on a booted simulator through the MCP tools `list_web_pages` and `read_web_page`, in process: lists the applications with inspectable web content and their pages, and with a bundle reads that application's only page. Reads only; prints the results on stderr ([guide](../guides/web-pages.md), [research](../archive/web-inspection-research.md)) |
| `test:cli-interrupt`, `test:ocr` | CLI signal handling during a physical hold; Vision OCR on a local image (no device) |
| `probe-app:test`, `probe-app:generate` | [Probe app](../internals/probe-app.md) core and measurement-runner tests on macOS; Tuist workspace generation under `tmp/probe-app/generated`, with three schemes: `ProbeApp` (iOS), `ProbeTV` ([tvOS](../internals/probe-app.md#tvos-probe)) and `ProbeWatch` ([watchOS](../internals/probe-app.md#watchos-probe)) |
| `test:probe-touch <UDID>` | Opt-in [touch measurement](../internals/probe-touch-runner.md) against the foreground probe app; `--dry-run` contacts no device |
| `diagnose:device-services` | When every query to a connected device times out: saves a `sample` of `CoreDeviceService` and `remotepairingd`, one unified-log window for both (`--minutes`, default 15), a timed `devicectl list devices` and the OS and Xcode versions under `tmp/device-services/<timestamp>/`. Sends nothing to a device and restarts nothing; run it before anyone restarts those services |

Use the installed task's argument help rather than guessing flags:

```sh
mise run test:mcp-readiness --help
mise run test:mcp-recording-interaction --help
mise run test:mcp-shutdown --help
```

## Choose a live check deliberately

| Example | Device effect |
| --- | --- |
| `test:mcp-readiness <UDID>` | Display/passcode and prerequisite reads; no input |
| `test:mcp-physical <UDID> <pid>` | Native AX read for an explicit PID |
| `test:mcp-foreground <UDID>` | Foreground AX plus screen inspection |
| `test:mcp-press <UDID> <identifier|label> <text>` | One native press, screenshots |
| `test:mcp-scroll <UDID> <identifier>` | One scroll-to-visible action and observed postcondition |
| `test:mcp-type <UDID> <text> [layout]` | Types into the current focus in the named keyboard layout (default `us`) |
| `test:mcp-live <UUID>` | A booted simulator: tree, screenshot, recording and a synthetic handoff; presses, taps and waits when the probe app is frontmost |
| `test:mcp-gesture <UDID> <file>` | Sends the complete supplied touch sequence |
| `test:probe-touch <UDID> --dry-run` | Prints the measurement plan and commands; no device contact |
| `test:probe-touch <UDID>` | Resets the probe app through AX, sends the plan's touches and pulls its log; stops if the probe is not foreground |
| `test:mcp-recording <UDID>` | Two-second recording and subsequent screenshot |
| `test:mcp-recording-interaction <UDID>` | Launches Settings, records, reads AX and presses Home |
| `test:mcp-cancel-recording <UDID>` | Starts/cancels capture, then records again |
| `test:mcp-shutdown-recording <UDID> <mode>` | EOF/SIGINT/SIGTERM during recording, separate-process reuse |

Run these as `mise run <task> ...`. They use explicit targets and write their working files under `tmp/`, which is disposable. Passing receipt assertions is not a substitute for viewing the resulting UI where effect matters.

## Cancellation tests

`test:cli-interrupt` and `test:mcp-shutdown` send a signal or close an owned child during an explicit 8...10-second hold. The tests allow the runtime's cleanup grace before terminating a genuine stall. Expected normal exits are 0 for MCP EOF, 130 for SIGINT and 143 for SIGTERM.

`test:mcp-long-press ... --cancel` and `test:mcp-cancel-gesture` cancel a request after two seconds, then measure a follow-up readiness reply separately from screenshot latency. These test scoped interruption and service availability, not precise delivered hold duration or phone-side release.

## Task maintenance

`#MISE` headers declare descriptions, templates, dependencies and environment. `#USAGE` headers declare arguments. Scripts run from the repository root, including when invoked from a child directory.

`mise.toml` loads an optional, ignored `.env.local` from the repository root into every task. Use it for machine-local values such as `DEVELOPER_DIR` (to pin the Xcode the tasks use) and `DEVELOPMENT_TEAM` (for [probe app](../internals/probe-app.md) device signing). Never commit it.

Builds and caches use SwiftPM's standard places, never `tmp/` ([decisions](../decisions.md#owner-decisions-2026-12-21)): products (debug and release), resolved checkouts and the compiler's module cache in the package's `.build/` (the probe core's in `Fixtures/ProbeApp/ProbeCore/.build/`), and downloaded dependencies in the per-user `~/Library/Caches/org.swift.swiftpm`. No task passes `--cache-path` or `--scratch-path`. Keep temporary tools, downloaded references, the generated probe project and run output under visible `tmp/`. Never commit device artifacts or pairing records.

The main-push/pull-request CI runs task validation, the build, the hardened-runtime check (`check:hardened`) and the Swift tests. It cancels superseded runs. CI and beta packaging share the dependency cache; the release workflow keeps its own `.build` cache (debug and release products) and starts from CI's when it has none. See [release workflows](releasing.md#ci-and-caching) for the paths and invalidation rules.

After editing task definitions, check Bash syntax, task discovery/help and `mise tasks validate`. Run the affected task when its behavior changed. The layout follows [mise file tasks](https://mise.jdx.dev/tasks/file-tasks.html).

## Rules for changing this

- The `test` task takes no arguments. Run one suite or test directly, keeping the task's formatter: `swift test --filter ToolRunnerTests 2>&1 | xcsift -f toon --warnings` (`--filter ToolRunnerTests/nonzeroExitIncludesDiagnostic` for one test). Tests use Swift Testing (`@Test`, `#expect`), not XCTest. `build` and `test` fail on a compiler warning; `mise run cli` runs `.build/debug/manzanero` and does not build first.
- Builds and caches stay in SwiftPM's standard places (`.build`, `~/Library/Caches/org.swift.swiftpm`), never under `tmp/` (the human owner, 2026-12-21): no task passes `--cache-path`, `--scratch-path` or a `CLANG_MODULE_CACHE_PATH`, and a task that runs a built product asks `swift build --show-bin-path` for its folder. `tmp/` keeps only disposable scratch, the generated probe project and run output.
- Hosted runners have about three cores, so the test suite shares a three-thread cooperative pool. Do not spin-wait (`while … { await Task.yield() }`), bound waits with short wall-clock limits, or block a pool thread while another task must make progress; use `TestSignal`, `ManualTestClock` and `.dedicatedThread` from `Tests/ManzaneroTests/TestConcurrency.swift`. Reproduce starvation locally with `LIBDISPATCH_COOPERATIVE_POOL_STRICT=1 mise run test`.
- CI runs exactly `mise tasks validate`, `build`, `check:hardened` and `test`. Run those before committing. `check:hardened` runs the build under the hardened runtime a release is signed with and fails when `doctor` cannot load a private interface; `release:notarize` runs it on the signed binary before it publishes (`docs/contributing/releasing.md#the-hardened-runtime`).
- `test:mcp-*` (`test:mcp-live` takes a simulator), `test:media-*`, `test:rsd-*`, `test:native-tunnel`, `test:device-tunnel`, `test:os-trace-relay`, `test:cli-interrupt` and `test:probe-touch` need a real device or a named booted simulator and are opt-in; several send input or record. So do the test suites that run only when a `MANZANERO_*` variable names a device (`RemoteTouchProbeTests`, `AccessibilityShim*`, `KeyboardServiceProbeTests`). `WebInspectorSimulatorProbeTests` is opt-in too and takes a booted simulator ([web pages](../guides/web-pages.md#rules-for-changing-this)). Read `mise run <task> --help` first and never run one against a device the human owner has not named.
- `--dry-run` prints a device command's plan without contacting it; `devices`, `doctor`, `keyboard-layouts`, `ocr` and `mcp` refuse it with exit 64.
- **Only Xcode 27.3** (the human owner's decision of 2026-12-10): build, test, generate the probe project and run every device or simulator command with it. Do not select another installed Xcode with `DEVELOPER_DIR` or `xcode-select` to get past a version check; change the check instead. CI and the release workflow select 27.3 on GitHub's `xcode-27` image ([releasing](releasing.md#github-workflow)).
- Rebuild before a live run after any `swift test` on other source, because the test run rebuilds `.build/debug/manzanero` from the source as it is. `mise run cli` and the binary's path do not build.
- `DocumentationLinksTests` fails on a link or anchor that does not resolve, in `docs/`, the readme, `AGENTS.md` and the `docs/…` paths that sources and tasks name. When a heading is renamed or a page moves, fix what points at it.
- After editing task definitions, run `mise tasks validate`.
- One branch is kept on purpose: `research/views` (the human owner, 2026-11-27) holds the parked `views` command: one commit that forks from the parent of `main`'s commit "Park the views command on the branch research/views", and that `main` does not contain. It tracks nothing; do not delete it, merge it or rebase it without the human owner's word. A git viewer shows it as a one-commit side line. When something is said to be on a branch, check that the main line does not contain it (`git merge-base --is-ancestor <commit> main`).
- If a stray worktree or branch exists, remove it once its work is on `main`, and say what a git viewer will show until then.
