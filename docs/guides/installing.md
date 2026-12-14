# Installing

`manzanero` is a macOS CLI with optional MCP over stdio. The verified physical-control paths do not install an app, profile or helper on the phone.

The release archive contains the executable, any required Swift compatibility libraries under `lib/`, this guide and third-party notices. It does not contain Apple device frameworks, device helpers, signing credentials or device data. Since v0.1.0-beta.2 the executable is Apple silicon (arm64) only; v0.1.0-beta.1 itself was a universal binary, whose Intel half cannot work.

## Installation

Releases are published on [GitHub](https://github.com/kikeenrique/manzanero/releases) (v0.1.0-beta.1 to v0.1.0-beta.4 as prereleases, and from v0.2.0 as releases; a tag with a suffix, such as `-rc.1`, is still a prerelease), and the tap's formula, kept in its own repository, follows the newest one. For source builds, follow the [readme](../../readme.md#build-and-start) and substitute `mise run cli` for the bare executable below.

```sh
brew install kikeenrique/tap/manzanero
manzanero --version
manzanero doctor
```

Updates use `brew update && brew upgrade manzanero`. The formula records the version explicitly, so Homebrew follows prereleases as well as releases.

For a manual release archive, download matching assets and `SHA256SUMS` from the same release. v0.1.0-beta.1's checksum file lists two archive names (the same file twice), so download both for `shasum -a 256 -c SHA256SUMS`; later releases have one archive, `manzanero-aarch64-apple-darwin.tar.gz`. Extract it, keep `lib/` beside the executable and add that directory to PATH.

Since v0.1.0-beta.3 the executable is signed with a Developer ID and notarized by Apple, and Gatekeeper's assessment of each release reports it as notarized (`spctl` finds the notarization online: a single executable cannot hold a stapled ticket). Install through the tap; an archive downloaded by hand in a browser has not been tried. Earlier releases were signed ad hoc. Every release is checked under the hardened runtime it is signed with before it is published ([releasing](../contributing/releasing.md#the-hardened-runtime)).

## Prepare the Mac and device

- An Apple silicon Mac with macOS 26.6 or later. There is no Intel version: the tool works through Xcode 27, which does not run on Intel.
- Xcode 27 or later, the full application, selected as the active developer directory, license accepted and developer components installed. From v0.1.0-beta.2, `manzanero doctor` reports an older Xcode as an unmet requirement; v0.1.0-beta.1 has no such check.
- A paired, trusted device with Developer Mode enabled, or a booted simulator addressed by its UUID or its exact name (`--simulator <UUID>`).
- For the verified UI flows: awake/unlocked device and **Settings → Developer → Enable UI Automation** enabled.
- For native recording with the macOS firewall on: incoming connections allowed for the installed `manzanero` executable, by a rule or by the firewall's setting that allows signed software. `manzanero doctor` reports the state and the path; see [recording](recording.md#the-macos-firewall-can-drop-the-video).

```sh
manzanero devices
manzanero readiness --device <hardware-UDID>
manzanero screenshot tmp/screen.png --device <hardware-UDID>
manzanero tree --device <hardware-UDID>
manzanero button home --device <hardware-UDID>
```

Ensure the output parent directory exists. Readiness reports CoreDevice prerequisites and separate display/passcode observations; it does not verify UI Automation or prove current UI unlock.

Which commands have run on which kinds of device is in the [status page](../status.md), kept current with each run; the binary itself makes no such claims. Accepting another device ID does not verify that hardware.

## Testing safely and usefully

Inspect fresh state after actions. Physical touch coordinates are normalized `0...1`; AX frames use logical points. A receipt acknowledges dispatch, not application behavior. A failed command may have partially changed the device.

Paste replaces the clipboard. The tool does not automatically retry input, approve prompts or switch to a non-Apple helper. A second `manzanero` process that tries to send input to a device another one is controlling is refused (`device-busy`); Xcode and other tools are not coordinated.

SIGINT/SIGTERM and MCP EOF attempt owned cleanup. Crashes, forced exits and disconnects do not guarantee release or rollback. After one of them during an input, further input to that device fails with `device-quarantined`: look at the device, then run `manzanero clear-quarantine --device <UDID>` ([quarantine](native-input.md#quarantine-after-an-uncertain-release)).

## MCP setup

Launch the installed executable with argument `mcp` from your host configuration. Use an absolute executable path and a suitable working directory. Stdout is the protocol channel; diagnostics go to stderr. The host controls approvals. `manzanero mcp --help` shows the registration, for Claude Code too; after an upgrade, reconnect or restart the server in the host. See [MCP](mcp.md).

## A skill for agents

The repository has a skill, [`skills/manzanero/`](https://github.com/kikeenrique/manzanero/tree/main/skills/manzanero), that teaches an AI agent to use the tool from a shell or over MCP: finding a target, looking before and after every action, selecting elements before tapping points, and reading a failure. The release archive carries it beside the binary, as `skills/manzanero/SKILL.md`, so it describes the version installed; a Homebrew install keeps the archive's layout under the formula's `libexec` (`$(brew --prefix manzanero)/libexec/skills/manzanero`). Copy that folder into the agent's skills directory.

## Reporting a problem

Include the release version, host macOS/Xcode versions, device model/OS, redacted command, expected result and stderr. Review captures, app inventories, paths and `tmp/` contents before sharing. Never upload pairing records, credentials or commercial application binaries.

Lasting limits worth knowing before reading a failure:

- `record`'s default `devicectl` backend can be refused by a device (capability error 1001); `--backend coredevice` records in process, and `--audio` adds the device's sound ([recording](recording.md)).
- After an input whose release is unknown the Mac only [quarantines](native-input.md#quarantine-after-an-uncertain-release) the device; nothing on the device is released by the tool.
- A tree of more than 512 nodes is returned in part and marked `truncated`; `tree --max-nodes` reads up to 2048, and the commands that look an element up read the whole tree or refuse it. A screen of some thousands of elements can end the list before `--max-nodes` does (`truncation.valueLimited`) ([how large a tree can be](direct-accessibility.md#how-large-a-tree-can-be)).
- On an iPhone or iPad `settings --hardware-keyboard` lasts only while it is held: with `--hardware-keyboard-seconds`, or between `on` and `off` steps of a `batch` ([device settings](device-settings.md#a-hardware-keyboard-on-a-device)).
- An Apple TV's accessibility commands need the tool's own pairing (`manzanero pair`, [transport](../internals/transport.md#a-pairing-of-the-tools-own)).
- An Apple TV on tvOS 26 is supported best effort: it takes no screenshot, recording or `frames` before tvOS 27 ([Apple TV](apple-tv.md#a-tvos-26-apple-tv)).
- An iPad on iPadOS 26 offers no display information before 27, so every action, touch and screenshot stops before anything is sent; `tree` and `wait` with `--pid`, `files`, `build-run` and `record` run ([status](../status.md#limits-that-matter)).
- An iOS 26 simulator refuses touch while it is locked, with nothing sent: press `button home` twice (the first wakes it to the Lock Screen, the second unlocks it) and try again ([iOS 26 simulator](simulator-input.md#an-ios-26-simulator)).
- A simulator's crash report is written on the Mac only after it is symbolicated, sometimes tens of seconds after the crash: a `last-crash` or `crashes` made sooner answers `found: false`; wait and call again ([app logs](app-logs.md#last-crash)).
- An Apple Watch's `logs` receives nothing unless Apple's watchOS logging profile is installed, for three days at a time ([app logs](app-logs.md#an-apple-watch)).
- `fold`, `unfold` and `hinge` are for an iPhone Duo simulator; a physical Duo is folded by hand, and every command follows the display in use.
- A simulator refuses `wake` and `paste`.
- A physical Apple Watch dims within seconds and its link drops between commands: open an app on it, set a long Wake Duration, and send the launch and the steps after it in one `batch` ([Apple Watch](apple-watch.md#digital-crown-and-side-button-apple-watch)).
- A password given as an argument shows in the process list and in an agent's transcript: give `type`, `set-value` and `fill` the text with `--text-file <path>` or `--text-file -` instead ([typing](physical-typing.md#passwords-and-other-secret-text)).
- On a physical iPad, and on the iPhone Duo's inner display, an app in a window, a letterbox or a split view pane is placed by read-only hit tests and acted on; when its place cannot be measured (another window over it, for instance), the commands that act at an element's frame refuse it and say so: make it full screen then. With two windows open, the device calls one app frontmost whichever window is on top; name the other app with `--pid` to act in its window ([applications in windows](direct-accessibility.md#applications-in-windows)).
- `web pages` and `web read` take a booted simulator only, and `web read` reads fixed facts of a page (title, address, ready state, visible text); no script of the caller's is evaluated ([web pages](web-pages.md)).

What is open now, and what has run where, is in the [status page](../status.md); the evidence is in [verification](../verification/readme.md).
