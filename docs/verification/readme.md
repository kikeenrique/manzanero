# Verification record

What has actually been observed on a device or a simulator, and the material failures that shaped the implementation. [Status](../status.md) summarises it, the [roadmap](../roadmap.md) lists what has been achieved, by area, and what is still open, and [development tasks](../contributing/development-tasks.md) explains the repeatable checks.

| File | What it records |
| --- | --- |
| [iPhone and iPad hardware](iphone.md) | Readiness, input, accessibility, web content and the dated phone sessions; the second iPhone and the iPad mini |
| [Apple TV](apple-tv.md) | The Apple TV 4K and tvOS simulators: the remote, focus, sleep and wake, seeking, protected pictures |
| [Apple Watch](apple-watch.md) | One physical watch inside the watchOS probe, and watchOS simulators |
| [iPhone Duo](iphone-duo.md) | One physical Duo inside the iOS probe, and the Duo simulator: displays and the fold, split view panes, `back`, edge gestures, and where a pane command's time goes |
| [iPhone and iPad simulators](simulators.md) | Simulator input and accessibility, the runs across several simulator families, iPad windows and tiles against SpringBoard's card, and the toolchain and runtimes the simulators are on |
| [Tunnels, pairing and the accessibility routes](transport.md) | Apple's tunnel, the tool's own tunnel and pairing, the Inspector's shim |
| [Recording, frames and sound](media.md) | The video and sound streams, `record`, `frames`, recovery |
| [Human handoff](handoff.md) | `handoff` runs with the human owner at the device |
| [Apps, files, logs and crashes](apps-and-logs.md) | App operations, files, reports, `logs`, `console`, `last-crash`, profiles, `reboot`, `battery`, `storage` |
| [Builds, releases and distribution](distribution.md) | Local validation, the hardened-runtime check, release rehearsals and the published betas |

**A build, fixture or dispatch receipt is not a hardware assertion.** Each result applies to its stated backend, device and environment. Results of retired helpers are labeled separately.

**Entries are not rewritten.** A few undated summary paragraphs were written before later dated sections; where they differ, the dated section is the later record, and a "Later:" note points to it. Within a file the entries keep the order they were written under, which is not always the order of their dates.

**Commands recorded before 2026-11-16 use the earlier grammar**, with the platform and device first (`physical <UDID> tap 0.5 0.5`, `simulator <UUID> press-id <id>`). From that date the CLI names the operation first and the target as an option (`tap 0.5 0.5 --device <UDID>`, `press --id <id> --simulator <UUID>`); see the [argument parser proposal](../archive/cli-argument-parser-proposal.md). The records are kept as they were run.

## Environment and evidence handling

The latest physical checks used the designated iPhone 13 mini, iOS 27.2.1 (24B156), macOS 27.2.1 (26B131), Xcode 27.2 (27B52), Swift 6.4.2 and CoreDevice 651.32. Media work observed AVConference 2260.15.1. Some earlier input records used iOS 27.2 (24B119); results from one checkpoint do not establish all OS versions.

The phone had Developer Mode and Enable UI Automation enabled for the successful UI checks. It had no passcode until the evening of 2026-11-17, when the owner set one for testing; records before that describe a phone without one. Its default browser was Chrome until the same evening and is Safari since. Later checks found its display off. User preparation is not continuous proof that the device remains awake/unlocked.

Raw screenshots, movies, app/process inventories, addresses, device IDs, archives and stderr are working files and are not kept or published; this page is the record. The Git commits named below retain the detailed implementation checkpoints; temporary artifact UUID lists and intermediate test counts are omitted here.

Checkpoint hashes below refer to the rewritten public history. The publication cleanup changed paths and documentation, not the recorded device observations.

## Retired implementations

These results are preserved as history, not current runtime availability:

| Former route | Historical evidence | Current implication |
| --- | --- | --- |
| AXe simulator adapter | SpringBoard tree → Settings label tap → Settings tree succeeded | Executable blocked; direct simulator input/AX replacement pending. Later: replaced ([simulator input](simulators.md#simulator-input-and-accessibility)) |
| idevice HID | Early phone unavailable through usbmuxd; later read-only HID discovery passed; Home/tap receipts lacked visible effect | Cause unresolved; not proof of current native input |
| idevice independent pairing | Protocol/build/validation existed | Live initial pairing/reconnection/input unverified; executable route blocked |
| idevice AX | Raw callback/offline decoding, Settings trees and selector navigation passed | Separate from unsuccessful idevice HID; replaced by native AX route |
| ipb native input/video helpers | Scoped input effects and short movies; video cleanup/sharing uncertainty | Helpers blocked; old tests do not validate current direct code |
| Finite OS trace bridge | Parser/duration/entry/byte-limit code tested | Live trace and remote cleanup unverified; route blocked |

The current policy is project-owned Apple API/framework calls or Apple executables. See [dependencies/provenance](../internals/dependencies.md); no commercial binary is a runtime dependency.

## What these records do not establish

No result here completes all Apple-family coverage or reliable unattended testing. Important gaps include cross-process ownership, uncertain-release quarantine, crash/cable-loss recovery, broad app/overlay/orientation behavior, simulator input migration and dedicated iPad/Watch/TV/Duo validation. Later: the device lease and the simulator route now exist and have scoped live checks; quarantine after an uncertain release exists on the Mac and has run on one simulator and, for a killed touch, on the phone; iPad, Watch, TV and Duo have simulator results only. Native recording ran three times and `frames` once on the phone after the bridge's decoded-JPEG mode was removed on 2026-11-17. Web pages are read in Chrome only, a phone in landscape is not read at all, and human handoff has run with one person, one phone and one MCP host. The first beta is published and has been installed on one Mac, the one it was developed on. The [roadmap](../roadmap.md#next-in-the-order-suggested) lists what remains.

Later still (2026-11-27): an iPad, an Apple Watch, an Apple TV and an iPhone Duo have all run on hardware, the phone in landscape, and web pages in Safari and in an app's own web view; the roadmap's [Achieved](../roadmap.md#achieved) section and [status](../status.md) say what, and the records are in the files above.

When repeating a check, record the current versions/target/backend, separate transport acceptance from visible effect and cleanup, and retain failures rather than automatically retrying an input action.
