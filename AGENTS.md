# Repository instructions

Prefix shell commands with `rtk`. Use `rtk proxy` when unfiltered output is needed.

This file holds the general instructions for working in this repository. The specific rules of each area (guards to keep, requests not to send, checks that must stay) are at the end of that area's page, under **Rules for changing this**: read them before changing the area. How each test device may be used is in [test devices](docs/contributing/test-devices.md). The stories behind the rules are in [lessons](docs/contributing/lessons.md). Where each kind of fact goes is in [documentation](docs/contributing/documentation.md).

## Project

- `manzanero` is a Swift command-line tool that inspects and drives Apple devices and simulators (iPhone, iPad, Apple TV, Apple Watch, iPhone Duo), with an optional MCP server that shares the same operations.
- It needs an Apple silicon Mac, macOS 26.6 or later and Xcode 27. Use **only Xcode 27.3** for building, testing and every device or simulator command; never select another Xcode to get past a version check, change the check instead; CI and the release workflow select it too. The toolchain is Swift 6.4 or later, with strict concurrency checking. No Intel slice, universal build or check for an older macOS.
- Open-source third-party libraries are allowed, with their licenses and attribution kept. No proprietary device-control binary is a runtime dependency.
- Keep implemented features apart from verified device behaviour: a passing build or dry run proves nothing about a device.

## Commands

Tasks are Bash scripts under `mise/tasks/`, directory namespaces becoming `group:task` (see [development tasks](docs/contributing/development-tasks.md)).

```sh
mise run build                      # swift build through xcsift; a compiler warning fails it
mise run test                       # all Swift tests through xcsift; a compiler warning fails it
mise run cli -- --help              # run .build/debug/manzanero; does NOT build first
mise run cli tap 0.5 0.5 --device <UDID> --dry-run   # print the planned invocation, touch nothing
mise tasks validate                 # after editing task definitions
mise run check:hardened             # the build under the hardened runtime; doctor must load every private interface
```

- Run one suite or test through xcsift: `swift test --filter ToolRunnerTests 2>&1 | xcsift -f toon --warnings`. Builds and caches stay in SwiftPM's standard places (`.build`, and the per-user cache in `~/Library/Caches/org.swift.swiftpm`), never under `tmp/`.
- CI runs exactly `mise tasks validate`, `build`, `check:hardened` and `test`. Run those before committing.
- Opt-in device tests (`test:mcp-*`, `test:media-*`, `test:rsd-*` and the others listed in development tasks, and suites enabled by a `MANZANERO_*` variable) need a real device or a booted simulator, and several send input or record. Read `mise run <task> --help` first, and run one only against a device the human owner has named.
- `--dry-run` prints a device command's plan without contacting the device.
- Rebuild before a live run after a `swift test` on other source: `mise run cli` does not build.
- `mise run release <tag>` and `release:notarize` run only when the human owner explicitly asks. Never `git push`: the human owner pushes, from the human owner's own terminal ([releasing](docs/contributing/releasing.md)).

## Architecture in brief

- One SwiftPM package with three targets: the `Manzanero` executable, the Objective-C `AppleDeviceBridge` target linked into it, and `ManzaneroTests`. lwIP comes from the human owner's fork as a package product, pinned by tag; no lwIP source lives here ([dependencies](docs/internals/dependencies.md)).
- **One parser for both front ends**: the CLI grammar (`manzanero <operation> [operands] --device <UDID> | --simulator <UUID>`) is defined once with Swift Argument Parser, and each MCP tool builds an argument array and runs it through the same parser. A new operation is a command type and its execution, then exposed by both. Generated help is the command reference ([MCP](docs/guides/mcp.md#rules-for-changing-this)).
- **Typed requests**: each command builds a typed request, where its operands are validated, and the command service dispatches on it; nothing below the parser reads argument arrays. `batch` holds parsed requests.
- **Physical devices and simulators share code**, not forks: the same input schedules, accessibility reads and selector logic run over a device or a simulator transport ([simulators](docs/guides/simulator-input.md#rules-for-changing-this)).
- **Private Apple interfaces only behind the bridge header** (`Sources/AppleDeviceBridge/include/AppleDeviceBridge.h`), and every dynamically resolved one is listed in `doctor`'s table, which the hardened-runtime check loads.
- **Process execution only through the tool runners**, whose executable policy refuses anything outside Apple's system binaries; it is not widened to make a helper work.
- **Every operation has a dry-run plan**; most unit tests assert on plans, parsers and encoders, not on live devices.
- **Tests** use Swift Testing (`@Test`, `#expect`), with meaningful tests for protocol encoding, parsing and process behaviour. The suite shares a three-thread cooperative pool: never spin-wait or block a pool thread; use the helpers in `Tests/ManzaneroTests/TestConcurrency.swift`.
- Detail is in [internals](docs/readme.md#internals-how-it-works): [dependencies](docs/internals/dependencies.md), [transport](docs/internals/transport.md), [the probe app](docs/internals/probe-app.md).

## Design principles

Each principle is general; the specific rules that apply it live on the area pages linked.

- **Never guess.** A simulator's name, a window's place, a request's form to a private service, a device's state: each is read, measured or refused, never inferred from a picture, a default or a near match ([simulators](docs/guides/simulator-input.md#rules-for-changing-this), [direct accessibility](docs/guides/direct-accessibility.md#rules-for-changing-this)).
- **Refuse with a sentence before anything is sent.** A command that cannot act safely says why and sends nothing; a refusal names the problem and, where one is known, the way out.
- **Never repeat or replay an input automatically.** An input whose outcome is unknown quarantines the device until it is inspected and cleared; a failed press is never retried by another route ([physical input](docs/guides/native-input.md#rules-for-changing-this), [transport](docs/internals/transport.md#rules-for-changing-this)).
- **Everything owned on a device is released on cancellation.** A command that holds input, a stream or a connection stays under the signal scope, and an interrupt releases it ([physical input](docs/guides/native-input.md#rules-for-changing-this), [recording](docs/guides/recording.md#rules-for-changing-this)).
- **A look and the action it justifies belong in one command, on fresh state**, never in two turns of an agent; a coordinate comes from a look at that screen ([Apple TV](docs/guides/apple-tv.md#rules-for-changing-this)).
- **Selectors are exact, and a selector never resolves against part of a tree.** Ties are named by index; a cut or bounded tree is refused for a lookup ([direct accessibility](docs/guides/direct-accessibility.md#rules-for-changing-this)).
- **Guards are not loosened to make one case pass.** When the app's own answers are wrong, the guard stays and the refusal says what it saw; an explicit flag, never an implied fallback, is the way past.
- **Private services get only fixed requests, read from code.** No caller-supplied request, script, selector or service name reaches a private service or a page; a new request's form is read from Apple's code or a reference project before it is sent once ([diagnostics](docs/guides/diagnostics.md#rules-for-changing-this), [web pages](docs/guides/web-pages.md#rules-for-changing-this), [battery](docs/guides/battery.md#rules-for-changing-this)).
- **Built-in text describes behaviour and limits**, never on which devices it ran: help, MCP descriptions and receipts go stale inside a published binary ([documentation](docs/contributing/documentation.md#rules-for-changing-this)).
- **A receipt says what was sent, not what happened.** The screen is the check; report an effect only after reading it.
- **Recovery steps go where the tool's users read them**: refusal text, the skill, the MCP instructions and the guide, not only this repository.
- **Measure before tuning.** When a device command is slow or an effect varies, time it by request or measure the gesture's shape before changing what is built on it.

## Devices and safety

- Act only on the devices and apps the human owner named. Ask before opening a third-party website, another of the human owner's apps, or changing a setting.
- Look before saying what a device shows: a screenshot or a tree before telling the human owner what is on the screen, and again after an action. Read a failure for what it says before reporting it as an effect.
- Do not delegate a run on a physical device to a subagent: a device often needs a person, and a subagent cannot ask. Subagents may build, test and run simulators.
- Tell the human owner before the first command to an Apple TV (the television may come on), and keep the Apple TV's room quiet: no audio played, no volume key.
- Do not reboot, shut down, boot or erase a simulator unless the task needs it, and say so in the record when one was.
- Each device's own rules (privacy rules, what may be read or captured, how to keep a link up) are in [test devices](docs/contributing/test-devices.md).

## Dependencies

- Device operations talk to Apple frameworks from this project's code or use Apple-provided executables; never a non-Apple device-control executable.
- Third-party device projects are implementation references. Prefer Apple frameworks and maintained general-purpose libraries over custom infrastructure.
- Ask the human owner before adding a third-party dependency not already authorized; keep licenses and attribution ([dependencies](docs/internals/dependencies.md)).
- Invoke external tools with argument arrays, never shell interpolation of user input. Stdout carries the documented machine-readable output; diagnostics go to stderr.

## Workflow

- Commit each completed task separately with a descriptive message, after verifying it. If a git write fails, report it and do not claim a commit exists.
- Stage files by name, never with `git add -A`, `git add .` or `git commit -a`, and read `git status` after `git add` (paths match by exact case; the readme is `readme.md`).
- `tmp/` holds downloads, scratch tools, the generated probe project and investigation output; builds and caches use SwiftPM's standard places, not `tmp/`. Not `.tmp/`, not `/tmp`. It stays untracked and visible: never commit it and never add it to an ignore file. Nothing in it is a record: never write that evidence is or was there; write what was observed into `docs/`.
- Never commit credentials, local device data (a device identifier included: use `<UDID>` or the fixture UDID) or downloaded commercial app binaries. Never name a third-party app a run was made in.
- Where each kind of fact goes is in [documentation](docs/contributing/documentation.md): guides, internals, verification, status, roadmap, decisions, area rules, test devices, lessons. Keep the root `readme.md` as the entry point. `DocumentationLinksTests` fails on a link or anchor that does not resolve.
- A new general instruction goes here; a rule for one area goes to that page's "Rules for changing this"; its story goes to lessons. Not into an agent's private memory.
- Keep `main` a single line: no merge commits. Do not rewrite history (rebase, cherry-pick onto a new line, moving a branch) without asking the human owner first. The branch `research/views` is kept on purpose: do not delete, merge or rebase it ([development tasks](docs/contributing/development-tasks.md#rules-for-changing-this)).
- Agents that change the repository work one at a time, directly on `main` in the main checkout: no worktree, no side branch, no two writers at once. A read-only agent that writes only under `tmp/` may run beside one writer. Remove a stray worktree or branch once its work is on `main`.
- Say before a task starts when its tools are outside the allowlist (`~/.claude/settings.json`) and will prompt throughout, and how large a task is before delegating it.
- A report says what was done, what was found and what needs the human owner's decision; it does not repeat the pending list unless asked.

## Investigating Apple's services

- When a private Apple daemon refuses something, read its log, then its code, then the current notes of the reference projects listed in [dependencies](docs/internals/dependencies.md), before trying variations.
- When a private service answers nothing, vary the request one field at a time before waiting for a new OS.
- Read what the docs already say before repeating an experiment.
- Check installed tool help or an authoritative source before relying on an Apple tool's flags or a private protocol's details, and record OS and tool versions with every device check.
- Read the Mac's log with `/usr/bin/log`, never plain `log`, which is a zsh builtin.
- A stuck device connection, timeouts on every query and the accessibility routes have their own procedure in [transport](docs/internals/transport.md#rules-for-changing-this): read the logs and record them before asking to restart a service.
