# Documentation

Start with [status](status.md): what works on which device, and the limits that matter. The root [readme](../readme.md) has installation and a first run.

| Page | What it is |
| --- | --- |
| [status.md](status.md) | Commands by platform, the routes to a device, the limits |
| [roadmap.md](roadmap.md) | What has been achieved, by area, and what is pending: next work, hardware runs owed, open questions, what is not built, not to be built, or to be looked at again later |
| [decisions.md](decisions.md) | The human owner's decisions, by date |

## Guides: using the tool

| Guide | Covers |
| --- | --- |
| [Installing](guides/installing.md) | Installing a release and what to try first; copied into every release archive |
| [Readiness](guides/readiness.md) | Preparing a device, `readiness` and `doctor` |
| [Physical input](guides/native-input.md) | Touch, buttons, keys, receipts, ownership and quarantine |
| [Multitouch](guides/multitouch.md), [gesture sequences](guides/gesture-sequences.md) | Several contacts, timed sequences, presets, a contact held across `batch` steps |
| [Typing](guides/physical-typing.md) | `type` in a named keyboard layout, `detect-layout`, `set-value`, `paste`, secret text from a file or standard input (`--text-file`) |
| [Screen inspection](guides/screen-understanding.md) | `screenshot`, `screen`, `ocr`, black pictures |
| [Accessibility](guides/direct-accessibility.md) | `tree` (and `--compact`), `press`, `scroll`, `set-value`, `wait`, `fill`, `slider`, selectors (`--trait` among them), [gestures by element](guides/direct-accessibility.md#gestures-by-element), [`hit`](guides/direct-accessibility.md#what-a-tap-would-reach-hit), `launch --wait-front`, web content |
| [Device settings](guides/device-settings.md) | `rotate`, `settings`, `location`, `status-bar`, `clipboard` (read, and write with `--set` or `--text-file`) |
| [Recording](guides/recording.md) | `record` (for a set time or until a signal), `frames`, sound |
| [Build & Run](guides/build-run.md) | `build-run` |
| [App logs](guides/app-logs.md) | `logs`, `console`, `last-crash`, `crashes` |
| [Battery](guides/battery.md) | `battery`: level and charging state from a device's battery lockdown domain, or that it has no battery |
| [Diagnostics](guides/diagnostics.md) | `diagnostics battery`: a device's battery health (cycle count, capacities, voltage) from the one fixed read its diagnostics relay is sent |
| [Storage](guides/storage.md) | `storage`: capacity and free space from a device's disk-usage lockdown domain |
| [Web pages](guides/web-pages.md) | `web pages` and `web read`: a simulator's inspectable web pages and fixed reads of one, through its Web Inspector |
| [Human handoff](guides/handoff.md) | `handoff` and its three ways to end |
| [MCP](guides/mcp.md) | The MCP server, its instructions to agents, its tools and `batch`; [a simulator's `simctl` receipt](guides/mcp.md#a-simulators-simctl-receipt) |
| [The skill](../skills/manzanero/SKILL.md) | A skill that teaches an agent to use the tool; not a guide for people, kept beside the code in `skills/manzanero/` and carried in each release archive |
| [Errors](guides/errors.md) | Failure categories and exit codes |
| [Simulators](guides/simulator-input.md) | Input and accessibility on a booted simulator, [an iOS 26 one](guides/simulator-input.md#an-ios-26-simulator) included |
| [Apple TV](guides/apple-tv.md), [Apple Watch](guides/apple-watch.md), [iPhone Duo](guides/iphone-duo.md) | What each family adds, on simulators and on hardware |

## Internals: how it works

| Page | Covers |
| --- | --- |
| [Dependencies](internals/dependencies.md) | Architecture, private interfaces, third-party code and attribution; reading `doctor` |
| [Transport](internals/transport.md) | Apple's tunnel, the tool's own tunnel and pairing, the accessibility routes |
| [Device services](internals/device-services.md) | The services a device offers and which ones the tool uses |
| [Accessibility protocol](internals/accessibility-protocol.md) | The accessibility service's messages |
| [Recording recovery](internals/recording-recovery.md) | How `record` and `frames` restart a lost stream |
| [Probe app](internals/probe-app.md), [touch runner](internals/probe-touch-runner.md) | The project's own test apps and the touch measurement |

## Contributing

| Page | Covers |
| --- | --- |
| [Development tasks](contributing/development-tasks.md) | The mise tasks, CI, opt-in device checks |
| [Releasing](contributing/releasing.md) | `mise run release`, signing, notarization, the hardened runtime |
| [Publication checklist](contributing/public-readiness.md) | License, privacy and the pre-release scans |
| [Documentation maintenance](contributing/documentation.md) | Where a fact belongs, and what to check in a change |
| [Test devices](contributing/test-devices.md) | How each of the human owner's devices and the project's simulators may be used in a run: privacy rules, the Apple TVs' room, the watch's link |
| [Lessons](contributing/lessons.md) | The incidents, measurements and history behind the instructions in [AGENTS.md](../AGENTS.md) and the "Rules for changing this" of each page |

[AGENTS.md](../AGENTS.md) holds the general instructions for working in the repository. The specific rules for changing one area are at the end of that area's page, under "Rules for changing this".

## Verification: what was observed

The [verification record](verification/readme.md) is one file per area: [iPhone and iPad](verification/iphone.md), [Apple TV](verification/apple-tv.md), [Apple Watch](verification/apple-watch.md), [iPhone Duo](verification/iphone-duo.md), [simulators](verification/simulators.md), [transport](verification/transport.md), [media](verification/media.md), [handoff](verification/handoff.md), [apps and logs](verification/apps-and-logs.md) and [distribution](verification/distribution.md).

## Archive

Finished research, proposals and reviews, frozen as written: they describe the day they were written, and their commands and page names may be out of date.

- Research: [simulator input](archive/simulator-input-research.md), [other simulator families](archive/other-families-research.md), [folding the iPhone Duo simulator](archive/duo-fold-research.md), [app logs](archive/app-logs-research.md), [keyboard layouts](archive/keyboard-layouts.md), [an interface for battery and storage](archive/battery-interface-research.md), [web view inspection by the Web Inspector's route](archive/web-inspection-research.md)
- The [argument parser proposal](archive/cli-argument-parser-proposal.md), implemented on 2026-11-16
- Reviews: [AXe's physical backend](archive/axe-physical-review.md), [CI and the release workflow](archive/ci-review.md)
