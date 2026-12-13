# Verification: apps, files, logs and crashes

What was observed for app operations, files, reports, `logs`, `console`, `last-crash`, profiles and `reboot`. Part of the [verification record](readme.md).

## App console and last crash on the phone

**2026-11-16**, iPhone 13 mini (iOS 27.2.1, wired), macOS 27.2.1, Xcode 27.2 (27B52), with the probe app's log probe.

| Check | Observed |
| --- | --- |
| `console <bundle> --seconds 10 --os-log -- -probeLogToken P1` | Exit 0. stdout carried the flushed and the unflushed line, stderr the stderr line plus the mirrored log lines; `exitStatus` reported terminating signal 2, the forwarded interrupt |
| The same without `--os-log` | stdout and stderr lines only; no mirrored log lines |
| `console … -- -probeCrash abort` | First attempt failed with `devicectl failed (exited(1))` and returned nothing, because `devicectl` exits non-zero when the app it launched aborts. After the change that treats this as the app's outcome, the result carried the output, `appEndedAbnormally: true` and terminating signal 6 |
| `last-crash --bundle <bundle> --since <time>` a few seconds after the abort | `found: true`, `EXC_CRASH`, `SIGABRT`, "Abort trap: 6", with frames from `libsystem_kernel` upward; the report was downloaded under `tmp/` |

This answers the research note's first two open questions for this phone: `devicectl`'s console does bridge stderr, the mirroring setting does copy the app's log lines on a device, and the termination result is reported. Debug-level lines, a large output, and other iOS versions were not checked.

**The phone stopped answering before this run.** Every `devicectl` query timed out while the phone was still listed as connected; replugging and unlocking did not help. Stopping `CoreDeviceService` and `remotepairingd` on the Mac, which macOS restarts on demand, restored it at once. The services' state was not captured before they were stopped and the system log held no entries for them, so the cause is unknown. It followed a period of very high load on the Mac and two console launches that failed to start.

## The log relay on the phone

**2026-11-18, about 01:00**, the iPhone 13 mini (iOS 27.2.1), macOS 27.2.1. Two experiments the owner approved before deciding whether physical `logs` is worth building (later that day he made it a pending task). Neither is a command: the second is the opt-in task `test:os-trace-relay`.

What the service advertises, read from `/usr/libexec/remotectl dumpstate` on the Mac without opening anything on the phone: `com.apple.os_trace_relay.shim.remote` has `UsesRemoteXPC => false` and `EncryptSocketData => false`, and nothing else; `syslog_relay` and `crashreportcopymobile` shims the same.

The stream, over the route accessibility uses (tunnel assertion, port discovery, RSD directory), then a plain TCP socket to the port the directory advertises for the shim:

| Step | Observed |
| --- | --- |
| Settings' PID, 50 records or 5 s | `RSDCheckin` and `StartService` answered, `StartActivity` returned `RequestSuccessful` after one leading byte (1). No records in 5 s: Settings was idle. The reopen on the same directory failed, because the directory connection was no longer active 5 s after its handshake |
| The probe app's PID, 50 records, a directory of its own for each stream, `press --id probe.log.emit` from a second process | 50 records in 0.3 s (19,379 bytes), all from that PID, none failing to parse: 49 debug and 1 notice, mostly UIKit's. A second stream on a new directory read 5 records |
| The same with a bound of 3000 records and 15 s, the log trigger pressed twice | 165 records (64,853 bytes), no parse failures; levels 148 debug, 5 info, 8 notice, 2 error, 2 fault. From the probe's own subsystem 12 records: per press 2 notice, 1 info, 1 debug, 1 error and 1 fault. The rest were UIKit (132), hangtracer, network and Siri subsystems in the same process. The second stream again read 5 records; the tunnel assertion was released each time |

So the relay works over Apple's native tunnel on this phone, a PID filter holds on the device, the reference's record layout decoded every record seen, and debug-level lines of an app arrive, which `console` never shows. Not shown: entries with long or unusual fields, a stream of every process (`Pid: -1`), minutes-long streams, what a relaunch does to a PID stream, and whether closing the socket ends the subscription on the phone (a new stream opening is the only evidence). One phone, one iOS version.

## App logs, console and crashes

First run of [`logs`, `console` and `last-crash`](../guides/app-logs.md), 2026-11-16: macOS 27.2.1 (26B131), Xcode 27.2 (27B52), devicectl 651.32, one iPhone Air simulator on iOS 27.2 (24B8117), booted for the run and shut down afterwards, with the probe app's [log probe](../internals/probe-app.md#log-probe) installed through `simulator <UUID> build-run`. Every command went through the real CLI. Captured output stayed under `tmp/`; only shapes and counts are recorded here. No physical device was contacted.

| Check | Result |
| --- | --- |
| `logs --seconds 10 --bundle <probe> --level debug`, with `press-id probe.log.emit` three seconds in | Exit 0, `stopReason: duration`, 6 entries kept, 1 filtered out (not a log event), `toolReportedCount` 7. Debug, info, default, error and fault tokens each arrived once with the probe's subsystem and category `probe`; the private-interpolated value arrived in clear text. Every entry came from `ProbeApp` |
| Same, earlier, when the emit did not land | 9 entries, all from `ProbeApp` (UIKit, RunningBoard and other frameworks logging inside the app's process) |
| `logs --last 120 --bundle <probe> --level debug` | `stopReason: complete`, 422 entries kept of 439 reported. The emitted set was there at info, default (twice, with the private line), error and fault; **no debug**, as the research predicted |
| `logs --start <5 min ago> --bundle … --subsystem … --category probe` | 8 entries, levels default, error and fault only (no `--level`). The first attempt failed with exit 64: `log show --start` parses with `%z` (`+0000`), not the `+00:00` the man page shows; fixed |
| Bounds on SpringBoard at debug: `--max-entries 3`, then `--max-bytes 1024` | `entryLimit` after 2.2 s and `byteLimit` after 1.2 s of a 30-second request, both `truncated: true`; 3 entries (1,013 bytes) kept in the byte case |
| Q7: `logs --seconds 10 --bundle <probe>` across two `simctl launch --terminate-running-process` relaunches | Entries from both new processes (2 PIDs, both tokens) |
| `console <probe> --seconds 5 --os-log -- -probeLogToken C1` | `stopReason: duration`, app still running. stdout had the flushed token only (21 bytes); stderr had the stderr token and the DT-mode lines for info, default, error, fault and the private line, in the form `[probe] probe.log …` |
| `console … --seconds 3 --terminate -- -probeLogToken C2` | `terminatedByTool: true`, `stillRunning: false`; still only the flushed stdout token, and no `os_log` lines on stderr without `--os-log` |
| `console … --seconds 6 -- -probeLogToken K1 -probeCrash abort` | `stopReason: exited` when the app aborted; stdout had both stdout tokens and the `about to crash` line (the crash path flushes stdout) |
| `last-crash --bundle <probe> --since <before launch>` | Called at once: `found: false` (the report was written about two seconds later). Again a few seconds later: `found: true`, `EXC_CRASH`/`SIGABRT`, `Abort trap: 6`, `deviceMatch: procPath`, top frames `__pthread_kill`, `pthread_kill`, `abort`, then the probe's closure in `LogProbeEmitter.launched`, symbolised in the Debug build |
| `-probeCrash trap`, then `last-crash --process ProbeApp --since …` | `EXC_BREAKPOINT`/`SIGTRAP`, `Trace/BPT trap: 5`, top frame `_assertionFailure` then the probe's closure; `crashMessages` empty (no application-specific information in the report) |
| Physical dry runs | `console` planned `devicectl device process launch --device <UDID> --console --terminate-existing --timeout 70 --json-output <tmp>/launch.json <bundle> <app args>` with `DEVICECTL_CHILD_OS_ACTIVITY_DT_MODE=enable`; `last-crash` planned the `systemCrashLogs` listing and `copy from`; physical `logs` failed as `unsupported-operation`, `inputSent: none` |

**Open questions settled** (research section 6):

- **Q3.** Unflushed `print` output was lost with `simctl launch --stdout=<file>` both while the app ran and after `simctl terminate`, and with `--console` (simctl's stdout redirected to a file) after SIGTERM to simctl. With `--console-pty` the unflushed line arrived at once. `console` keeps file mode and documents the loss.
- **Q7.** `processImagePath BEGINSWITH "<installed .app>/"` matched a user app's entries in the simulator (entries carry host paths) and kept matching across two relaunches. Extensions were not tested; the probe has none.
- **Q8.** With `OS_ACTIVITY_DT_MODE=enable` alone, info, default, error and fault lines were mirrored to stderr and debug was not. Adding `OS_ACTIVITY_MODE=debug` (set directly through `simctl launch`) mirrored debug too, once each.
- **Q9.** Yes for a user app: the simulator crash report's `procPath` is the host path under `CoreSimulator/Devices/<simulator UUID>/data/Containers/Bundle/Application/…`, so `last-crash` excludes other simulators' reports.

**Process hygiene.** After a normal end, after an entry or byte limit, after SIGINT (exit 130) and after SIGTERM (exit 143) to `manzanero logs`, no `simctl spawn` process and no in-simulator `log stream` process was left (during the capture both were visible, the latter as a child of the simulator's launchd). An unrelated host `log stream` belonging to other work was present before and after and was not touched.

**Above the default bound, 2026-11-22.** The probe's `-probeBulk <KiB>` ([log probe](../internals/probe-app.md#log-probe)) on the `manzanero-research-phone` simulator (iOS 27.2), Xcode 27.2, three runs with `--terminate`:

| Run | Result |
| --- | --- |
| `-probeBulk 128`, default `--max-bytes` | `stdoutBytes` 131,146, `stderrBytes` 131,868; each tail exactly 65,536 bytes, starting inside line 1026 and ending with `end lines=2048`; `truncated: true`, `stopReason: duration` |
| `-probeBulk 2048`, `--max-bytes 1048576` | About 2 MiB per stream; each tail exactly 1,048,576 bytes; `truncated: true`, `stopReason: duration` |
| `-probeBulk 4096`, 10 s | `stopReason: byteLimit` once the two files passed 8 MiB together (4,194,379 and 4,194,348 bytes), `truncated: true`, the app terminated by the tool; the stdout tail ended with `end lines=65536` |

**Probe trigger.** A `manzanero-probe://` URL opened with `open-url` showed "Open in “Probe”?" and needed a touch, so the trigger became the accessibility element `probe.log.emit`, which `press-id` activated (`status: accepted`).

Not established: anything on a physical device (physical `console` and `last-crash` have only unit tests and dry runs), `log show` over long windows, extensions, other runtimes or Xcode versions, and MCP calls against a live simulator (the tools' routing and schemas are unit-tested).

## Apps, files, reports and development

Physical Settings launch and app inventory succeeded. The launch option-order fix (`4c47998`) ensures devicectl options precede the bundle operand. One Safari URL preflight failed; broad physical URL/lifecycle claims are not made.

App-data command plans and an Apple-tool-owned temporary-domain synthetic copy round trip were checked. This is not actual app-container access/round-trip evidence. Physical saved-report listing passed. Download is implemented but hardware-unverified. Filtering and parsing now exist as [`last-crash`](#app-logs-console-and-crashes), verified on a simulator only; symbolication and deletion are missing. See [feature status](../status.md). Later: a report was downloaded on the phone ([wider command run](iphone.md#wider-command-run-on-the-phone-and-a-simulator)), physical `last-crash` found and downloaded a crash ([console and last crash](#app-console-and-last-crash-on-the-phone)), and the probe app's container was listed, pushed and pulled ([remaining phone checks](iphone.md#remaining-phone-checks-keys-files-waits-prompts-and-a-live-mcp-session)).

The [probe app](../internals/probe-app.md) fixture and its touch probe passed its core unit tests, a warning-free simulator build, a simulator launch, XCUITest recording checks and a simulator `build-run` (2026-11-15, iPhone 17e simulator, iOS 27.2). It has not been run on hardware, so it has produced no delivery evidence yet. Its [touch measurement runner](../internals/probe-touch-runner.md) passed offline tests against canned tree output, receipts and logs, and its dry run's commands were accepted by `manzanero --dry-run`; it has not been run against a device. Later: both ran on the phone ([touch delivery](iphone.md#touch-delivery-measured-with-the-probe-app)).

Simulator screenshot and finite H.264/HEVC movie checks passed. Build & Run passed simulator project/Debug and workspace/Release flows with product validation/install/launch; complete physical signing/deployment remains unverified. Later: physical signing, install and launch of the probe app passed ([touch delivery](iphone.md#touch-delivery-measured-with-the-probe-app), [remaining phone checks](iphone.md#remaining-phone-checks-keys-files-waits-prompts-and-a-live-mcp-session)).

Human handoff has synthetic terminal/form completion and per-device mutation-pause coverage. No actual biometric/passcode/purchase action, automatic prompt detection or native notification is claimed.

## Launch options and terminate by bundle

2026-11-21, `manzanero-research-phone` (iPhone simulator, iOS 27.2), Xcode 27.2. `launch com.lemambo.manzanero.probeapp --relaunch --env PROBE_X=1 --language es -- -ProbeList YES` started the probe on its list screen: the next `tree` held `probe.list.row.1` and the rows after it, which only that argument shows. `terminate com.lemambo.manzanero.probeapp` then ended it with exit 0. Whether the variable and the language reached the app was not read: the probe shows neither. Physical `terminate <bundle>`, which finds the app's one running process in `devicectl`'s app and process lists before it terminates, is unit-tested only; so is a physical launch with options, whose plan passes the environment as `--environment-variables` and the rest after the bundle, as `console` already did on the phone.

## `profile list` and `profile remove`

**2026-11-25, evening**, the iPhone 13 mini (iOS 27.2.1), through `devicectl device profile`.

| Step | Observed |
| --- | --- |
| `profile list` | Exit 0: 0 configuration and 11 provisioning profiles (only the counts were read) |
| `profile remove manzanero.no-such-profile --type configuration` | Refused by the device, nothing removed: CoreDevice error 22701, "was not found". Reported first as `tool-failed` with `inputSent: unknown`; since then as `ambiguous-or-missing-target`, `inputSent: none`, with a message pointing at `profile list` (`CommandFailure.missingProfile`) |

The same two `devicectl` requests, run by hand that afternoon, listed and removed the watchOS logging profile on the Apple Watch ([app logs](../guides/app-logs.md#an-apple-watch)); through the tool a real removal has not run yet.

## Reboot on a simulator and on an iPhone

**2026-11-25**, Xcode 27.2's `simctl`, an iPhone Air simulator (iOS 27.2) booted for the run and shut down after it.

| Step | Observed |
| --- | --- |
| `reboot --simulator <UUID>` | Exit 0 after 4 s, the simulator `Booted` again |
| The same, with SpringBoard's PID read from `launchctl list` in the simulator before and after | A new PID afterwards, so the simulator really restarted |

The same day on the iPhone 17 Pro Max (iOS 27.2.1), over the network, named by the human owner:

| Step | Observed |
| --- | --- |
| `reboot --device <UDID>` while the phone had not been unlocked for a while (`readiness`: `connection: disconnected`) | Refused at once, nothing done: `devicectl` answered CoreDevice error 10003, "the device was still locked", caused by RemotePairing error 1016, "The device has not been unlocked recently". The tool reported it as `tool-failed` with `inputSent: unknown`; since then such an answer is `device-not-ready`, `inputSent: none`, with a message that says to unlock the device (`CommandFailure.lockedDevice`) |
| `reboot --device <UDID>` again, after the phone had been unlocked | Exit 0 at once, `devicectl`'s outcome `success`; `readiness` read `connection: unavailable` for 50 s and `connected` at 60 s |

So `devicectl device reboot` returns when the device takes the request, and a phone that has not been unlocked recently refuses it, as it refuses every `devicectl` request.

## Crash symbols for a stripped build on the phone

**2026-11-24, 18:30**, the iPhone 13 mini (iOS 27.2.1), display on and unlocked.

| Step | Observed |
| --- | --- |
| `xcodebuild archive` of the iOS probe, Release, generic iOS | An `.xcarchive` with `ProbeApp.app` and `dSYMs/ProbeApp.app.dSYM`; the executable stripped (no local text symbols in `nm`), its UUID the dSYM's |
| `install` of the archived `.app`, then `console … -- -probeCrash trap` | The probe crashed with `fatalError` (`exited(1)`) |
| `last-crash --process ProbeApp` | `SIGTRAP`; the first frame `_assertionFailure` in libswiftCore, then two `ProbeApp` frames with an offset and no symbol |
| `--symbols <archive>/dSYMs` | First failed: the folder went to `dwarfdump` whole ("Is a directory"). Fixed the same day: a folder gives the DWARF files of each `.dSYM` in it, an `.xcarchive` those of its `dSYMs` |
| `--symbols <archive>/dSYMs`, then `--symbols <archive>` | Each: the UUID matched the `ProbeApp` image, 2 frames resolved, named `closure #1 in LogProbeEmitter.launched(arguments:)` and `thunk for @escaping @callee_guaranteed @Sendable () -> ()`, `<compiler-generated>:0` |

The archived Release probe stayed installed on the phone in place of the development build.

## What Apple's `devicectl` reports of battery and storage, 2026-11-27

**2026-11-27**, the iPhone 13 mini (iOS 27.2.1, 24B156, on its cable) and `manzanero-research-phone` (iOS 27.2 simulator), macOS 27.2.1, Xcode 27.2 (27B52), `devicectl` 651.32. Reads only, for the `battery` item of the roadmap: what a command could return without a private interface.

- `devicectl device info --help` lists `appIcon`, `appResize`, `appearance`, `apps`, `audio`, `authListing`, `ddiServices`, `details`, `displays`, `files`, `lockState`, `mountpoint`, `processes`, `standby` and `voiceover`; `devicectl device --help` and `devicectl help device simulate` and `settings` name nothing about a battery or storage. No subcommand is for either.
- `device info details` on the phone: `hardwareProperties.internalStorageCapacity` and `properties.hardware.internalStorageCapacity`, 128000000000 (the capacity, in bytes); nothing about free space, the battery level or charging. The manzanero `details` command already passes this JSON through, the capacity included.
- `lockState`, `ddiServices`, `displays`, `appearance`, `standby`, `voiceover`, `audio` and `authListing` on the phone, and `devicectl list devices`: no key that mentions a battery, charging or storage.
- `device info details` on the simulator: no battery key, and no storage capacity either (`reality: simulated`).

So `devicectl` reports the storage capacity of a device and nothing of its battery or free space. `battery` was not built: what it asks for would need another interface, which this task did not reach for.

## Battery and storage from lockdown values on the phone, 2026-11-28

**2026-11-28, 11:36 and 11:37**, the iPhone 13 mini (iPhone14,4, iOS 27.2.1, 24B156), on its cable, display on, no passcode (`readiness`); macOS 27.2.1 (26B131), Xcode 27.2 (27B52). The first route of the [research](../archive/battery-interface-research.md): `ADCCopyLockdownValue`, which runs the accessibility shim's open sequence (`remote_device_copy_device_with_uuid`, `AMDeviceCreateWithRemoteDeviceWithError`, `AMDeviceConnect`, `AMDeviceStartSession`), then `AMDeviceCopyValueWithError(device, domain, NULL, &status)`, then stops the session and disconnects. The call's form was read first from the MobileDevice framework's code (`xcrun otool -tV`): `AMDeviceCopyValue` is `AMDeviceCopyValueWithError` with a NULL status; the domain and key are CFStrings turned into C strings, a NULL key asks for the whole domain, and the status is a 32-bit code. Run by the opt-in `LockdownValuesProbeTests` (`MANZANERO_LOCKDOWN_DEVICE=<UDID>`), twice, a minute apart. Read-only.

Both domains answered, in about 0.3 s for the two, each run.

`com.apple.mobile.battery`:

| Key | Type | Value |
| --- | --- | --- |
| `BatteryCurrentCapacity` | integer | 100 |
| `BatteryIsCharging` | boolean | false |
| `ExternalChargeCapable` | boolean | true |
| `ExternalConnected` | boolean | true |
| `FullyCharged` | boolean | true |
| `GasGaugeCapability` | boolean | true |
| `HasBattery` | boolean | true |

`com.apple.disk_usage` (first run; the second differed only in the free-space values, by a few MB):

| Key | Type | Value |
| --- | --- | --- |
| `TotalDiskCapacity` | integer | 128000000000 |
| `TotalDataCapacity` | integer | 111398379520 |
| `TotalDataAvailable` | integer | 102118559744 |
| `AmountDataAvailable` | integer | 91537281024 |
| `AmountDataReserved` | integer | 209715200 |
| `AmountRestoreAvailable` | integer | 100136108032 |
| `TotalSystemCapacity` | integer | 8389111808 |
| `TotalSystemAvailable` | integer | 0 |
| `CalculateDiskUsage` | string | `OkilyDokily` |
| `NANDInfo` | data | 53296 bytes |

The comparison, without opening another app:

- The storage capacity: `TotalDiskCapacity` equals `details`' `internalStorageCapacity`, 128000000000.
- The cable: `ExternalConnected` true, as the phone was on its cable; at 100 % `FullyCharged` true and `BatteryIsCharging` false.
- The level could not be compared on the screen: the probe hides the status bar on every screen (its view controller and its `Info.plist`), so a screenshot with the probe in front, taken after the reads, shows no battery. Settings was not opened, so neither the level against Settings › Battery nor which of `TotalDataAvailable` (102.1 GB) and `AmountDataAvailable` (91.5 GB) Settings › General › Storage counts as available was compared. They differ by 10.6 GB.

`remoted`, read with `/usr/bin/log` over each run's minute: for the phone's connection (`coredevice-<n>` in `remotectl dumpstate`) only the heartbeats every 30 s, each answered; no "lacks privilege", no "Device connection interrupted", and the connection `connected` after both runs. The framework's helper `MDRemoteServiceSupport` was given `com.apple.mobile.lockdown.remote.trusted` by `remoted` (`device_get_service: Returning service …`), so the framework reaches the device's lockdown through `remoted`, and the tool opened no directory connection of its own. One error line in the window, "No local identity available", belongs to `remotectl dumpstate`, which the test runs first to find the device's identifier in `remoted`. `reports list .` on the phone listed the same reports before the first run and after the second, and `reports list Retired` nothing from that day after 01:00.

The `battery` command built on these reads, run the same morning on the same phone, still on its cable:

| Step | Observed |
| --- | --- |
| `battery --device <UDID>` at 11:45, from the built binary | Exit 0 in about a second, `status: read`, `route: mobiledevice-lockdown`; `battery`: `present` true, `level` 100, `charging` false, `fullyCharged` true, `externalPower` true, `notReturned` empty; `storage`: `totalBytes` 128000000000, `availableBytes` 91542147072, `totalDataAvailableBytes` 102119489536 and the five other capacity values, `notReturned` empty |
| The MCP tool `read_battery` at 11:45, in process (`MCPTools.call` through the command service, the opt-in `LockdownValuesProbeTests`), not over stdio | Not an error; the same receipt, `level` 100, `availableBytes` 91552321536 |
| `battery --simulator <UUID>` | Refused at once, exit 64, nothing contacted |
| `remoted`'s log for the phone from 11:45 to 11:47, `remotectl dumpstate` and `reports list .` afterwards | Heartbeats only, no refusal and no interruption; the connection `connected`; the same reports as before the first read |

The level could again not be compared on the screen, for the reason above.

## `battery` and `storage` as two commands on the phone, 2026-11-28

**2026-11-28, 13:07**, the iPhone 13 mini, on its cable, display on, no passcode (`readiness`); the same Mac, Xcode and phone software as the morning's runs above. By the human owner's word that day, `battery` reads the battery domain alone and `storage` the disk-usage domain alone ([decisions](../decisions.md)); the bridge call now tells a domain the device refused (it connected and started a session but returned no value) from a failed connection. One run of each, from the built binary, two read-only lockdown reads and nothing else sent to the phone:

| Step | Observed |
| --- | --- |
| `battery --device <UDID>` | Exit 0, `status: read`, `route: mobiledevice-lockdown`, no `storage` section; `battery`: `present` true, `level` 100, `charging` false, `fullyCharged` true, `externalPower` true, `externalChargeCapable` true, `gasGauge` true, `notReturned` empty |
| `storage --device <UDID>` | Exit 0, `status: read`, same route, no `battery` section; `storage`: `totalBytes` 128000000000, `availableBytes` 91409526784 (`AmountDataAvailable`), `totalDataAvailableBytes` 101985173504 (`TotalDataAvailable`), the five other capacity values, `notReturned` empty |
| `storage --simulator <UUID>` and `storage --dry-run` | Refused at once with exit 64, nothing contacted; the plan names the one domain `com.apple.disk_usage` |

Not run on a device: the `no-battery` answer (a device whose battery domain says `HasBattery` false; the Apple TV 4K is where it is to be checked) and the `not-available` answer (a refused or silent battery domain). Both are covered by unit tests only. Which free-space value Settings › General › Storage shows as available is still not compared.

## The diagnostics relay's power-source entry on the phone, 2026-11-28

**2026-11-28, 13:23:01**, the iPhone 13 mini (iPhone14,4, iOS 27.2.1, 24B156), on its cable, display on, no passcode, unlocked since boot (`readiness` just before); macOS 27.2.1 (26B131), Xcode 27.2 (27B52). By the human owner's decision of that day, more about the battery than its level and charging state goes into a diagnostics command ([decisions](../decisions.md)); this is the read-only check that came before building it. One request, sent once, by the opt-in `DiagnosticsRelayProbeTests` (`MANZANERO_DIAGNOSTICS_DEVICE=<UDID>`).

**The route.** Apple's MobileDevice framework over the Mac's own `remoted`, as `battery` reads lockdown: `ADCOpenDiagnosticsRelay` runs the accessibility shim's open sequence (`remote_device_copy_device_with_uuid`, `AMDeviceCreateWithRemoteDeviceWithError`, `AMDeviceConnect`, `AMDeviceStartSession`), then `AMDeviceSecureStartService(device, "com.apple.mobile.diagnostics_relay", NULL, &service)`, stops the session, disconnects, and hands over a duplicate of the service connection's socket after checking that it has no secure (TLS) context. Chosen over the log relay's route (the tool's own tunnel and a directory connection of its own) because it opens no service directory connection of the tool's own, so the device does not reset the connection `remoted` holds ([transport](../internals/transport.md#the-cost-of-this-route)); and the framework's helper does the shim's check-in itself, as it does for the accessibility shim.

**The request as sent**, the only one: `{"Request": "IORegistry", "EntryClass": "IOPMPowerSource"}` as an XML property list behind a 4-byte big-endian length; then the one reply was read and the connection closed, with no `Goodbye`. Where each part came from:

| Part | Source |
| --- | --- |
| The service name, and that a remote device serves it as `com.apple.mobile.diagnostics_relay.shim.remote` | pymobiledevice3 `services/diagnostics.py` (`SERVICE_NAME`, `RSD_SERVICE_NAME`) and idevice `services/diagnostics_relay.rs` (`service_name`, `rsd_service_name`); the shim name is in the phone's own directory ([device services](../internals/device-services.md)) |
| `Request: IORegistry`, and `EntryClass` as the only other key (`CurrentPlane` and `EntryName` are left out, as both references leave out what they are not given) | Both references' `ioregistry`; pymobiledevice3's `get_battery` sends `EntryClass: IOPMPowerSource` alone |
| The reply: `Status` (`Success`), and the entry under `Diagnostics` › `IORegistry` | Both references, which check `Status` and take `Diagnostics` › `IORegistry` |
| The framing: a property list behind a 4-byte big-endian length, each way | Both references' plist send and receive (the lockdown service framing, the same as the log relay's) |
| No closing message | idevice has a `Goodbye` request, which it reads `UnknownRequest` for; pymobiledevice3 sends none. Not sent: a request whose answer is not known is not sent to this service |

Apple's code on this Mac was searched first and holds no client of this service: no binary under Xcode, MobileDevice's on-disk framework or the dyld shared cache contains `diagnostics_relay`, and the phone's daemon is not in Xcode's symbol cache for iOS 27.2.1, which holds frameworks and libraries only. So the form rests on the two references, which agree.

**What the phone answered**: in about 0.2 s, `Status` `Success` and one dictionary under `Diagnostics` › `IORegistry`, the power-source entry, with about 60 keys. The ones a battery's health is read from:

| Key | Type | Value |
| --- | --- | --- |
| `CycleCount` | integer | 724 |
| `BatteryData` › `DesignCapacity` | integer | 2392 (mAh) |
| `BatteryData` › `FullChargeCapacity` | integer | 2112 (mAh) |
| `BatteryData` › `NominalChargeCapacity` | integer | 2080 |
| `AppleRawMaxCapacity`, `AppleRawCurrentCapacity` (in `BatteryData`) | integer | 2112, 2088 |
| `CurrentCapacity`, `MaxCapacity` | integer | 100, 100 (percent, not mAh, on this phone) |
| `Voltage`, `AppleRawBatteryVoltage` | integer | 4379, 4379 (mV) |
| `InstantAmperage`, `Amperage` | integer | 4, 0 (mA) |
| `IsCharging` | boolean | false |
| `FullyCharged` | boolean | true |
| `ExternalConnected`, `ExternalChargeCapable` | boolean | true, true |
| `BatteryInstalled` | boolean | true |
| `AtCriticalLevel` | boolean | false |
| `AvgTimeToEmpty` | integer | 3975 |
| `Temperature` | | not returned |

There is no `Temperature` on this entry, as pymobiledevice3 notes for newer iOS (it reads a second entry, `AppleSmartBatteryPack`, for it, which this tool does not send). The other keys are charger and adapter details (`AdapterDetails`, `ChargerData`), power telemetry, boot and shutdown data (all numbers), and three identifying ones, the battery's serial number among them (`Serial`, `BatteryData` › `SerialString`, and a 32-byte `ManufacturerData`), which are not written here.

**After the run**: `remoted`'s log from 13:22:25 to 13:23:40 (`/usr/bin/log show --predicate 'process == "remoted"'`) has for the phone's connection (`coredevice-<n>`) the heartbeats at 13:22:25 and 13:22:55, each answered, and no "lacks privilege", no "Device connection interrupted" and no new handshake. At 13:23:01.911 and .924 `remoted` gave the framework's helper (`MDRemoteServiceSupport`) `com.apple.mobile.lockdown.remote.trusted` and then `com.apple.mobile.diagnostics_relay.shim.remote` (`device_get_service: Returning service …`); the only error lines, "No local identity available", belong to `remotectl dumpstate`, as in the battery runs above. At 13:23:57 `readiness` still read the display on, no passcode and connected, `battery` answered (level 100, not charging), `remotectl dumpstate` showed the connection `connected` with the same boot session as before (no restart), and `reports list .` and `reports list Retired` showed no report newer than 12:28. The gate passed.

## `diagnostics battery` on the phone, 2026-11-28

**2026-11-28, 13:31:41**, the iPhone 13 mini, still on its cable, display on, no passcode (`readiness` just before); the same Mac, Xcode and phone software as the check above. The command built on that check ([guide](../guides/diagnostics.md)), run once from the built binary, then `battery` once; one request to the diagnostics relay and one lockdown read, nothing else sent to the phone:

| Step | Observed |
| --- | --- |
| `diagnostics battery --device <UDID>` | Exit 0 at once, `status: read`, `route: mobiledevice-diagnostics-relay`, `request` `{"EntryClass": "IOPMPowerSource", "Request": "IORegistry"}`; `battery`: `cycleCount` 724, `designCapacityMAh` 2392 (`BatteryData.DesignCapacity`), `maximumCapacityMAh` 2113 (`BatteryData.FullChargeCapacity`), `currentCapacityMAh` 2088 (`BatteryData.AppleRawCurrentCapacity`), `healthPercent` 88.3 (printed then as 88.299999999999997, which was fixed before the commit to print as a decimal), `voltageMV` 4378, `currentMA` 2, `charging` false, `fullyCharged` true, `externalPower` true, `present` true, `notReturned` `temperatureRaw` and `temperatureCelsius`; no identifying key |
| `battery --device <UDID>` | Exit 0, `status: read`, level 100, not charging, and `more`: "The battery's health (cycle count, capacities, temperature, voltage) is read with diagnostics battery." |
| `remoted`'s log from 13:31:25 to 13:33:00 | For the phone's connection the heartbeats at 13:31:25, 13:31:55, 13:32:25 and 13:32:55, each answered; no "lacks privilege", no "Device connection interrupted", no handshake. The framework's helper was given `com.apple.mobile.diagnostics_relay.shim.remote` once; the "No local identity available" lines belong to the two `remotectl dumpstate` runs, one per command |
| Afterwards, at 13:32:10 | `readiness`: connected, display on, no passcode; `remotectl dumpstate`: `connected`, the same boot session; `reports list .` and `reports list Retired`: nothing newer than 12:28 |

The maximum capacity read 2113 here and 2112 eight minutes earlier: the device's own figure, which moves. `healthPercent` was not compared with Settings › Battery › Battery Health, which was not opened.

## Which free-space value Settings shows, and the battery's maximum capacity, 2026-11-28

**2026-11-28, about 13:50 to 14:00 local time**, the iPhone 13 mini (iOS 27.2.1), on its cable, awake, no passcode; macOS 27.2.1, Xcode 27.2. laia-LLM read two Settings screens with `tree` and compared them with the tool's reads in the same minutes. The phone's language is Spanish; the figures are as shown, in decimal gigabytes.

| Read | Observed by laia-LLM |
| --- | --- |
| Settings › General › iPhone Storage, opened with `open-url 'prefs:root=General&path=STORAGE_MGMT'`, read from a `tree` | "In use: 26.18 GB of 128 GB" and "Available: 101.82 GB" |
| `storage` at that moment | `TotalDataAvailable` 101,977,337,856 bytes (101.98 GB), `AmountDataAvailable` 91,391,881,216 bytes (91.39 GB); `availableBytes` was then `AmountDataAvailable` |
| Settings › Battery › Battery Health, read from a `tree` | "Maximum capacity, 93 %" |
| `diagnostics battery` | `healthPercent` 88.3, `healthBasis` "FullChargeCapacity / DesignCapacity" (2113 / 2392) |
| The raw reply of the diagnostics relay, read with the opt-in `DiagnosticsRelayProbe` test | Its capacity keys: `DesignCapacity` 2392, `FullChargeCapacity` 2113, `AppleRawMaxCapacity` 2113, `AbsoluteCapacity` 2126, `NominalChargeCapacity` 2080, `RemainingCapacity` 2088, and `MaxCapacity` and `CurrentCapacity` both 100. None gives 93 % |

So Settings shows `TotalDataAvailable` as available, and `storage` reported the other value as `availableBytes`; and Settings' maximum capacity is Apple's own figure, not carried by this reply, so a field called `healthPercent` misled.

**Changed after it**: `storage`'s `availableBytes` is `TotalDataAvailable`, and `AmountDataAvailable` is `amountDataAvailableBytes`, with `sourceKeys` naming each ([guide](../guides/storage.md#free-space)). `diagnostics battery` has no field named for health: the ratio is `fullChargeOfDesignPercent` with `fullChargeOfDesignBasis`, and every `read` receipt carries a `note` that Settings' figure is Apple's own, not in this reply, and can differ; `battery`'s `more` and both help texts say what `diagnostics battery` reads, cycle count, capacities, voltage and current ([guide](../guides/diagnostics.md#limits)).

**Checks after the change, at about 14:00**, from the built binary, the phone still on its cable, display on and no passcode (`readiness` first). Settings was not opened again.

| Command | Observed |
| --- | --- |
| `storage --device <UDID>` | Exit 0, `status: read`; `availableBytes` 102042112000 (`TotalDataAvailable`), `amountDataAvailableBytes` 91439849472 (`AmountDataAvailable`), so `availableBytes` is the larger; `totalBytes` 128000000000, `notReturned` empty |
| `diagnostics battery --device <UDID>` | Exit 0, `status: read`; `fullChargeOfDesignPercent` 88.4 (`maximumCapacityMAh` 2114 over `designCapacityMAh` 2392), `fullChargeOfDesignBasis` as above, no field named for health, and `note`: "Settings' Battery Health maximum capacity is Apple's own figure: it is not in this reply and can differ from fullChargeOfDesignPercent, which is only FullChargeCapacity over DesignCapacity." |
| `battery --device <UDID>` | Exit 0, `status: read`, level 100, and `more`: "The battery's cycle count, capacities, voltage and current are read with diagnostics battery." |

## `battery`, `storage` and `diagnostics battery` on the Apple TV 4K, 2026-11-28

**2026-11-28, about 15:35 local time**, the Apple TV 4K (3rd generation, tvOS 27.2.1, on the network, asleep at the time), Xcode 27.2 (27B52), macOS 27.2.1, on the human owner's word. Each command was run once.

| Command | Result |
| --- | --- |
| `battery --device <UDID>` | Exit 0, `status: no-battery`, "This device has no battery.", from the device's own `HasBattery` (`sourceKeys.status`); no level or charging fields |
| `storage --device <UDID>` | Exit 0, `status: read`: `totalBytes` 128000000000, `availableBytes` 111062687744 (`TotalDataAvailable`), `amountDataAvailableBytes` 92053913600 |
| `diagnostics battery --device <UDID>` | Exit 0, `status: no-battery`, "This device has no battery.", from the power-source entry's own `BatteryInstalled` |
| `readiness` afterwards | `connection: connected`, `pairing: paired` |

So the route answers on an Apple TV as on the phone, and the answer for a device with no battery, until then unit-tested only, is what the device itself says, by both commands. Whether the reads switched the television on was not observed from the Mac; the Apple TV was still asleep to a screenshot afterwards (refused), and was woken on purpose for [the remote's run](apple-tv.md#the-remotes-taps-paths-and-located-clicks-on-the-apple-tv-4k-2026-11-28) that followed.

## A whole container pulled, and Device Hub's download of it, 2026-11-29

**2026-11-29**, the iPhone 13 mini (iOS 27.2.1, on its cable), Xcode 27.2 (27B52), macOS 27.2.1, the probe's own container (`com.lemambo.manzanero.probeapp`). The question was what an exported container looks like, for the export that waited for a sample.

The human owner downloaded the container with Xcode 27's Device Hub (the app's container download; Xcode's Devices and Simulators window is gone). It is a plain folder named by the bundle identifier, holding `Documents`, `Library`, `SystemData` and `tmp`: no `.xcappdata` bundle, no `AppData` folder inside one, no `AppDataInfo.plist`.

| Command | Observed |
| --- | --- |
| `files pull com.lemambo.manzanero.probeapp . <directory>`, five minutes after that download | Exit 0, `outcome: success`. The same four folders, 100 entries in each tree, and `diff -rq` between the two found no difference |
| `files push com.lemambo.manzanero.probeapp <a folder with a file and a subfolder> Documents/manzanero-push-test` | `outcome: success`; `files list` of the new directory showed the file and the subfolder |

So `files pull` and `files push` copy directories with everything under them, and a pull of `.` is the export Device Hub makes. The help and the MCP tool's description said "a file" and "not .xcappdata export" until this day. Nothing in a container can be deleted with the tool, so the pushed test folder stays in the probe's Documents until the probe is reinstalled.

## `crashes` on this Mac's reports and a tvOS simulator's, 2026-12-13

Xcode 27.3 (27C47), macOS 27.2.1, manzanero built from `main` with the command. Read only; no device was contacted, and no simulator was booted for it (three were already booted).

| Run | Result |
| --- | --- |
| `crashes --mac --process Finder --since 7d` | exit 0; about 870 `.ips` headers read in the window, 0 crashes, none unread, the 2,000-header cap not reached |
| `crashes --mac --bundle com.apple.Safari --since 30d`, with and without `--fail-on-crash` | exit 0; 0 crashes |
| An Apple macOS agent with crashes in the last 30 days, `--fail-on-crash` | exit 2; 3 crashes in one group, `location: mac`, 5 frames; neither the home folder nor a simulator UUID in the output |
| `--simulator` on a booted tvOS simulator, an Apple system service, 30 days | first 91 reports kept, from the iOS, tvOS and visionOS simulators alike, because a system process's `procPath` names no simulator; with the simulator's platform read from the simulator listing, 35 crashes (all tvOS, all `simulatorUnverified`) and 56 counted as `otherSimulator` |
| `crashes --device <UDID> --process X` | exit 64, refused with the pointer to `last-crash --device` and `reports` |

So a simulator's system process cannot be told from the same process on another simulator of the same platform: such reports are kept and marked `simulatorUnverified`.
