# App logs, console and crashes

An agent that sees a wrong screen needs to know why. These commands read what the app under test wrote and how it ended, using only Apple's tools: `logs` (unified-log entries), `console` (stdout and stderr), `last-crash` (the newest crash report, parsed) and [`crashes`](#crashes) (every crash of named processes in a window, grouped, on the Mac or a simulator). The design and the experiments behind it are in [the research](../archive/app-logs-research.md); live results are in [verification](../verification/apps-and-logs.md#app-logs-console-and-crashes).

| Command | Simulator | Physical device |
| --- | --- | --- |
| `logs` | `simctl spawn <UUID> log stream\|show --style ndjson`. Verified on one simulator | The device's log relay, a stream from now ([below](#physical-devices)). Checked on one iPhone 13 mini on 2026-11-20, on both routes |
| `console` | `simctl launch --stdout=<file> --stderr=<file>`. Verified on one simulator | `devicectl device process launch --console`. Checked on one iPhone 13 mini |
| `last-crash` | Host `~/Library/Logs/DiagnosticReports`. Verified on one simulator | Existing `reports`/`report` route plus the same parser. Checked on one iPhone 13 mini |

## Commands

```sh
manzanero logs (--seconds N | --last N | --start <ISO-8601> [--end <ISO-8601>])
    (--pid N | --bundle <id>… --process <name>… | --all) [--subsystem S… [--category C…]] [--match <text>]
    [--level default|info|debug] [--max-entries N] [--max-bytes N] [--output <new.ndjson>]
    (--simulator <UUID> | --device <UDID>, with --seconds only)
manzanero console <bundle-id> --seconds N [--max-bytes N] [--os-log] [--terminate]
    (--device <UDID> | --simulator <UUID>) [-- app-args…]
manzanero last-crash (--bundle <id> | --process <name>) [--since <ISO-8601>] [--download <existing-dir>]
    (--device <UDID> | --simulator <UUID>)
```

Options may come in any order; the target and every option go before `--`, after which everything is passed to the app. Every command has a `--dry-run` plan that prints the planned argv, the derived predicate and the bounds without querying anything. A simulator is addressed by its UUID only.

MCP exposes them as `capture_logs` (`readOnly`; `platform` is `simulator` unless given as `physical`), `capture_console` (a mutation: it launches an app) and `latest_crash` (`readOnly`); see [MCP](mcp.md).

## `logs`

**Time.** Exactly one of:

- `--seconds 1…60` (`1…600` on a physical device): `log stream` from now. `log --timeout` ends it; the tool's hard deadline is five seconds later.
- `--last 1…3600`: `log show --last <n>s` over the simulator's persisted store.
- `--start <ISO-8601> [--end <ISO-8601>]`: `log show` over a window. The tool passes the instants in UTC.

**Processes.** Exactly one of, as Apple's `log stream`, `idevicesyslog` and `pymobiledevice3 syslog` offer:

- `--pid N`: one process, `processID == N`. A relaunch changes the PID.
- `--bundle <id>` and `--process <name>`, each repeatable (at most 16), together a group: alternatives joined with `OR`. A bundle is resolved with `simctl get_app_container <UUID> <id> app` to the installed `.app` directory, then matched with `processImagePath BEGINSWITH "<app>/"`, which covers the app and anything inside its bundle and survives relaunches (Q7); a bundle that is not installed is `target-unresolved`. A name is `process == "<name>"`.
- `--all`: every process. With no filter either, no predicate is passed at all.

**Narrowing.** `--subsystem` and `--category` (each repeatable; a category needs a subsystem), each set joined with `OR`; `--match <text>`, `eventMessage CONTAINS "<text>"`. Every group of conditions is joined with `AND`. `--level default|info|debug` (default `default`) is passed to `log stream --level` or as `--info`/`--debug` to `log show`.

**No raw predicate.** The tool builds the predicate itself. Bundle identifiers, subsystems and process names are limited to ASCII letters, digits and a few punctuation characters; categories to printable ASCII, and `--match` to printable characters, both without quotes or backslashes. Values are also escaped when quoted. Entries that do not match the processes, subsystems, categories and text are dropped on the host as well and counted in `filteredOut`, as are entries that are not log events (activities). `--all` with no filter returns every process's messages, which can carry private data of other apps.

**Bounds.**

| Bound | Default | Ceiling |
| --- | --- | --- |
| Entries kept (`--max-entries`) | 2,000 | 10,000 |
| Bytes of normalised entries kept (`--max-bytes`) | 1 MiB | 8 MiB |
| Raw bytes read from `log`, before filtering | 64 MiB | fixed |
| Process deadline | stream: `seconds + 5`; show: 60 s | fixed |

An entry that would cross the entry or byte limit is not kept, and the capture stops there: the child is sent SIGTERM (then SIGKILL after one second) and reaped. `truncated` is true only when a limit dropped something; exactly reaching the limit is not truncation.

**Result.**

```json
{"entries":[{"timestamp":"2026-01-01T11:00:00.123456Z","level":"error","pid":1234,"process":"Example",
  "subsystem":"com.example.app","category":"network","sender":"Example","message":"request failed: 401"}],
 "entryCount":1,"entryBytes":212,"receivedBytes":4096,"filteredOut":0,"toolReportedCount":1,
 "stopReason":"duration","truncated":false,"source":"simctl-log-stream","level":"default",
 "predicate":"processImagePath BEGINSWITH \"<app path>/\"","platform":"simulator","device":"<UUID>","operation":"logs"}
```

(invented example). `stopReason` is `duration` (a stream ran its time), `complete` (a `show` query finished), `entryLimit` or `byteLimit`. Timestamps are converted to ISO 8601 UTC with the source's fraction digits. `toolReportedCount` is the count in `log`'s final `{"count":N,"finished":1}` record, which includes events the host then filtered. With `--output <path>`, every kept entry is written to that new file as NDJSON (mode 0600; an existing file is refused) and only the newest 50 are returned inline (`inlineEntryCount`).

**Failures.** `log` exiting non-zero (64 for a bad predicate) is `tool-failed` with its stderr, minus the `getpwuid_r did not find a match` line the simulator's `log` always prints. A `log` that exits 0 without its final record is also `tool-failed`, never a short success. The hard deadline is `timeout`. Every `logs` failure reports `inputSent: none`.

**Debug entries are not persisted.** `log show` (`--last`, `--start`) returned info and above but no debug entries, even with `--level debug`. Capture debug output live with `--seconds`.

### Physical devices

On a device `logs` reads the device's log relay (`com.apple.os_trace_relay.shim.remote`, `OSTraceRelay` and `PhysicalLogCapture`), the route the experiment of 2026-11-18 proved ([record](../verification/apps-and-logs.md#the-log-relay-on-the-phone)). Built on 2026-11-20 and unit-tested against a fake relay on a socket pair. The same evening, on the iPhone 13 mini, it kept the probe's lines at every level by `--bundle` and by `--process`, on the tool's own tunnel and on Apple's, and stopped with exit 130 on SIGINT ([record](../verification/iphone.md#phone-session-of-2026-11-20-a-table-row-a-moving-stream-open-url-and-logs)). The result has `firstParseFailure` when a record does not parse; one in 180 did not in the first run. On the Apple TV 4K it ran on the paired tunnel on 2026-11-21. On the phone on 2026-11-22: MCP `capture_logs` with `platform: physical` (`processWatch: devicectl`), a filtered one-process stream that ran its full 590 s, an unfiltered one at debug that stopped at its 2000-entry bound in about five minutes, and a group stream at debug that stopped at the 256 MiB received bound in under seven minutes, a busy phone sending far more than an idle one ([morning](../verification/iphone.md#phone-session-of-2026-11-22-morning-the-owed-runs-that-need-no-person), [afternoon](../verification/iphone.md#phone-session-of-2026-11-22-afternoon-with-the-human-owner-at-the-phone)). On an Apple Watch (watchOS 27.2.1, 2026-11-25) a one-process stream of the watchOS probe over Apple's tunnel ended at its duration with nothing received (`receivedBytes: 0`) at `default`, `info` and `debug`, although the probe logged presses meanwhile ([record](../verification/apple-watch.md#the-physical-apple-watchs-remaining-commands)); the same day the every-process stream was empty too, as was Apple's Console, and Apple's own sources say why: [an Apple Watch](#an-apple-watch).

- **Time.** `--seconds` only, 1…600, a stream from now. `--last` and `--start` are usage errors: the device's stored log is not read.
- **One process, until it ends.** `--pid`, or a single `--bundle` or `--process` that matches one running process: `--bundle` is resolved with `devicectl device info apps` and `processes` to the running process whose executable is directly inside the app's `.app` (an extension's is deeper and does not count), `--process` to the running process with that executable name. The device is asked for that PID only, and the capture ends when the process does (`stopReason: processEnded`), which the relay does not do by itself: the tool looks for the PID every 2 s, in the relay's own process list on the tool's tunnel (`processWatch: relay`, one fresh socket per look, because the relay answers one `PidList` per socket and closes it on a second) or in `devicectl`'s on Apple's tunnel (`processWatch: devicectl`, since a directory there is only good for seconds). A look that fails is reported in `processWatch` and the capture runs to its other limits. Not installed or not running is `target-unresolved`, with nothing captured; to see an app start, capture a group or `--all` with a filter. A relaunch is not followed.
- **A group or every process.** Several `--bundle`/`--process` values, `--all`, or a name that several running processes share: the device is asked for every process (`Pid: -1`, `deviceStream: every process`), and the Mac keeps a record when its PID, its executable's name, or its path inside a selected app's `.app` matches (`/private/var` and `/var` are taken as the same). Nothing needs to be running: an app launched during the capture is kept from its first lines. An idle iPhone 13 mini sent about 560 records and 200 kB a second this way.
- **Levels and filters.** The device sends every level, debug included, which `console --os-log` never shows. Level, subsystems, categories and `--match` are filtered on the Mac. `--level default` keeps default, error and fault; `info` adds info; `debug` adds debug. Entries have the simulator's fields (`timestamp` with microseconds, `level`, `pid`, `process`, `subsystem`, `category`, `sender`, `message`). A record whose subsystem fields hold sizes but whose bytes end after the message (seen from `locationd`) has no subsystem.
- **Route.** The tool's own tunnel when it reaches the device (result `serviceDirectory: own-tunnel`, `ownTunnelLink`), which disturbs nothing; otherwise Apple's tunnel, with a tunnel assertion, port discovery and one directory connection, which makes the device reset the Mac's `remoted` once (`serviceDirectory: opened`, and why in `ownTunnelUnavailable`). A stale connection is refused before it starts.
- **Bounds and ending.** `--max-entries` and `--max-bytes` as on a simulator; reading stops after 256 MiB received whatever is kept (600 seconds of an idle phone's every process is about 120 MB), and a record longer than 1 MiB is refused before it is read. `stopReason` is `duration`, `processEnded`, `entryLimit`, `byteLimit` or `closed` (the device ended the stream), and the result also has `receivedRecords`, `filteredOut` and `parseFailures`. The stream is read on a thread of its own, so an MCP server answers other calls meanwhile; cancellation stops it within 100 ms and closes the socket.

### An Apple Watch

A watch's log relay accepts the stream and sends nothing: `receivedBytes: 0`, for one process and for every process, for 20 and for 60 seconds, while the app in front logged ([record](../verification/apple-watch.md#an-apple-watchs-log-relay-sends-nothing-and-why)). This is watchOS, not the request. The result then carries a `streamNote` that says so (`PhysicalLogCapture.silentWatchNote`), only for an Apple Watch and only when nothing at all was received.

| What | Source |
| --- | --- |
| "Yes, logging is off by default on watchOS, and turning it on requires a logging profile to be installed." | Apple staff (Frameworks Engineer), accepted answer in the Apple Developer Forums thread [OSLogStore on watchOS](https://developer.apple.com/forums/thread/711833), August 2022; read on 2026-11-25 |
| "For watchOS issues, install the logging profile to the paired iPhone and then connect the iPhone to your Mac." | Apple's Xcode documentation, [Acquiring crash reports and diagnostic logs](https://developer.apple.com/documentation/xcode/acquiring-crash-reports-and-diagnostic-logs); read on 2026-11-25 |
| "The initial pairing process and some other tools, such as Console and Accessibility Inspector, still require the watch's companion phone with a wired connection to a Mac." | Apple's Xcode updates page, the Xcode 15 entry (June 2023), in Apple's documentation; read on 2026-11-25 |
| Console shows the watch and no message from it; the latest reply, of October 2026, says "Same issue, watchOS 27." | Other developers, no Apple reply, in the Apple Developer Forums thread [No console log from WatchOS10 in Xcode or console app](https://developer.apple.com/forums/thread/738859); read on 2026-11-25 |
| Apple's Console on the Mac, streaming the same watch, showed nothing, and asked for the same service, `com.apple.os_trace_relay.shim.remote` | This project's run of 2026-11-25 ([record](../verification/apple-watch.md#an-apple-watchs-log-relay-sends-nothing-and-why)) |
| With the watch's iPhone on a cable to the Mac and the watch on its charger, and no profile, Console still showed nothing | The human owner, 2026-11-25 ([record](../verification/apple-watch.md#an-apple-watchs-log-relay-sends-nothing-and-why)) |
| The profile is the "Sysdiagnose" entry for watchOS on Apple's [Profiles and Logs](https://developer.apple.com/bug-reporting/profiles-and-logs/?platform=watchos) page | Apple; the page was found on 2026-11-25 |

No source describes the relay's exact behaviour (a `RequestSuccessful` and then silence), so that the missing profile is its cause is an inference from the first two rows, not a statement of Apple's. With the profile installed the tool's stream works ([below](#an-apple-watch)); Apple's Console still showed nothing that day.

Apple's instructions for that profile ("Sysdiagnose Logs: Apple Watch", copyright 2023, a PDF behind a developer sign-in that the human owner downloaded and laia-LLM read on 2026-11-25) say:

- **Enabling.** "The profile will expire after 3 days." Download the watchOS logging profile to the paired iPhone, tap it, choose "Apple Watch" when prompted, tap Install (the passcode if asked, and the consent form), then restart the device.
- **Disabling.** In the iPhone's Apple Watch app, General › Profiles › Delete Profile, then restart the watch; then on the iPhone, Settings › General › VPN & Device Management, the logging profile, Delete Profile.
- **From the Mac instead.** On 2026-11-25 the profile was listed and removed from the Mac with Apple's `devicectl` (`device profile list`, then `device profile remove LoggingProfile --type configuration`, the identifier the list showed, "WatchOS Logging Profile"), and the watch restarted with `device reboot`; the list was empty afterwards. The tool does the same since that evening: `manzanero profile list`, `manzanero profile remove LoggingProfile --type configuration` and `manzanero reboot` (MCP `list_profiles`, `remove_profile`, `reboot_device`). If an iOS logging profile was installed on the iPhone too, Apple's last two steps remove it there.
- **What it is for.** A sysdiagnose: hold the side button and the Digital Crown for two seconds, put the watch on its charger with the iPhone in range, and wait up to 15 minutes for the file to reach the iPhone. The document says nothing about a live stream, Console or a cable to the Mac.

That the profile also switches on the live stream is not in these instructions; it was seen on this project's watch on 2026-11-25 ([record](../verification/apple-watch.md#an-apple-watchs-log-relay-sends-nothing-and-why)): with the profile installed and the watch restarted, a 60-second capture of every process received 107 MB, 252,330 records, the probe's presses among them, while Apple's Console on the same Mac still showed nothing. A one-PID request (a single `--bundle` or `--process`) works there too: 20 seconds gave 735 records, all the app's, about 330 KB, with nothing filtered out on the Mac. Prefer it on a watch: every process at about 107 MB a minute meets the 256 MiB received bound after some two and a half minutes. The profile expires after three days.

What works on a watch without the profile is `console`, which reads the app's own standard output and error and not the log system.

## `console`

`console <bundle-id> --seconds N` launches the app (relaunching it if it runs, so the streams attach to the new process) and returns the last `--max-bytes` (default 64 KiB, at most 1 MiB) of each stream as `stdoutTail` and `stderrTail`, with `stdoutBytes`, `stderrBytes`, `truncated` and `stopReason` (`exited`, `duration` or `byteLimit`, the last when the two streams pass 8 MiB together). Arguments after `--` go to the app verbatim.

`--os-log` sets `OS_ACTIVITY_DT_MODE=enable` for the app (`SIMCTL_CHILD_`/`DEVICECTL_CHILD_`), which mirrors the app's own unified-log lines to its stderr as `<date> <Process>[<pid>:<tid>] [<category>] <message>`. Info and above were mirrored; debug was not, unless `OS_ACTIVITY_MODE=debug` was also set (Q8), which the command does not do. The lines carry no level or subsystem; use `logs` for those.

**Simulator.** `simctl launch --terminate-running-process --stdout=<file> --stderr=<file>` returns at once with the PID. The tool polls whether the PID is alive every 100 ms until the app exits or the duration passes, then reads the tails from the files under `tmp/console-<uuid>/` and returns their paths. The app **keeps running** (and writing to those files) unless `--terminate` is given, which runs `simctl terminate` (`terminatedByTool`, `stillRunning`). `exitStatus` is always `null`: simctl does not report how the app ended, so use `last-crash` to tell a crash from a normal exit.

Output the app does not flush is lost in this mode: an unflushed `print` did not reach the file while the app ran or after it was terminated (Q3). It did arrive with `simctl launch --console-pty`, which the command does not use because that mode blocks and ends the app with the capture.

**Physical.** On an iPhone 13 mini (iOS 27.2.1) the probe's flushed and unflushed stdout lines and its stderr line came back, and with `--os-log` so did its mirrored log lines at info and above. When the app aborts, `devicectl` exits non-zero; the result then carries the captured output with `appEndedAbnormally: true`, `devicectlExit`, and the signal in `exitStatus`, rather than failing. A launch that never happens is still an error. `devicectl device process launch --device <UDID> --console --terminate-existing --timeout <seconds + 60> --json-output tmp/console-<uuid>/launch.json <bundle-id> [app-args]`. devicectl stays attached; at the duration the tool sends it SIGINT, which devicectl forwards, so **the app always ends at the duration** (`--terminate` changes nothing). The hard deadline is `seconds + 20`. The duration counts from devicectl's start, so connection and launch time are included. `pid` and `exitStatus` (devicectl's `terminationResult`, for example `{"terminatingSignal":2,"wasCoreDumpCreated":false}`) come from the JSON file when present. Above the default bound, with the probe's `-probeBulk`, the phone's tails were exactly 64 KiB and the 8 MiB stop was `byteLimit`, as on a simulator; lines arrive ending in `\r\n` (devicectl's terminal), and one launch of several failed in `devicectl` before the app's PID was known (2026-11-22, [record](../verification/iphone.md#phone-session-of-2026-11-22-morning-the-owed-runs-that-need-no-person)).

An earlier run with Settings, which prints nothing of its own, carried only devicectl's three status lines on stdout and nothing on stderr. So the physical result carries `liveVerification` (where the route was checked) and `appOutputObserved`, which says whether anything other than devicectl's own status lines (`Launched application with…`, `Waiting for the application to terminate…`, `App terminated due to…`) arrived. When nothing did, it adds `captured: false` and a note that this does not mean the app printed nothing. A devicectl failure is `tool-failed` with `inputSent: unknown`.

`console` launches an app, so it is not read-only: it is paused by a pending handoff, and failures after the launch can report `possible` or `unknown`. It takes no device lease, like `launch`.

## `last-crash`

Returns the newest crash report (bug type 309) for the app, or `{"found":false,…}` with exit 0.

**Simulator.** The simulator writes crash reports on the Mac, in `~/Library/Logs/DiagnosticReports` (top level; `Retired/` is not read). The tool reads only each candidate's one-line JSON header and keeps reports with platform 7 (iOS simulator), bug type 309, the bundle identifier (`--bundle`) or process name (`--process`, also used to pre-filter file names `<process>-…`), and a header timestamp not before `--since`. A user app's `procPath` contains the simulator's device directory (Q9), so reports from other simulators are excluded; `deviceMatch` is `procPath` when it named this simulator and `unverified` when the path was redacted (system apps). The directory is never listed to the caller. The Mac's crash reporter writes the report only after symbolicating it: about two seconds after the crash usually, but 9 to 26 seconds for the first crash of a freshly built app, and a second crash's report waits for the first's ([record](../verification/simulators.md#the-ios-265-crash-reports-written-late-not-missing-2026-12-14)). A call made sooner returns `found: false`; wait and call again.

**Physical.** Lists `systemCrashLogs` without recursion (the `reports` route), keeps `.ips` names modified at or after `--since` (and starting with `<process>-` for `--process`; listing entries whose `bug_type` attribute is not 309 are skipped), then downloads the newest candidates one at a time into `tmp/crash-<uuid>/` (the `report` route), at most five, until a header matches the bundle or process. Non-matching downloads are deleted at once. The listing and the downloads run with `--quiet`: without it `devicectl` also wrote the whole listing as a table on stderr, which the tool passes on, and on 2026-11-25 a `last-crash --bundle` on an iPhone Duo under a privacy rule printed every report's name ([record](../verification/iphone-duo.md#first-run-on-a-physical-iphone-duo)). The candidates downloaded to read their headers may be other apps' reports; on a device under a privacy rule, do not run it. On the iPhone 13 mini it found and downloaded the probe's deliberate abort a few seconds after the crash ([verification](../verification/apps-and-logs.md#app-console-and-last-crash-on-the-phone)).

**Summary.** `exceptionType`, `signal`, `exceptionCodes`, `terminationReason` (the termination indicator, for example `Abort trap: 6`) and `termination`, `crashMessages` (application-specific messages, at most five of 1 KB), `faultingThread` (index, queue, frame count and the top 12 frames as image name, offset and the symbol when the report has one), `lastExceptionBacktrace` when present, `process`, `pid`, `bundleId`, `timestamp`, `captureTime`, `osVersion`, `path` and `symbolicated: false`. System frames and a simulator Debug build's app frames already carry symbols; a stripped app's frames are offsets. `--download <dir>` copies the report into an existing directory and refuses to replace a file.

**Symbols.** `--symbols <path>` (MCP `symbols`; since 2026-11-23) resolves the app's own frames on the Mac. The path is a `.dSYM` (its DWARF files), an `.app` (its executable, its `*.debug.dylib` and its frameworks' executables), an `.xcarchive` or a folder of `.dSYM` bundles such as an archive's `dSYMs` (the DWARF files of each; since 2026-11-24, when such a folder was handed to `dwarfdump` whole and failed), or a Mach-O file. `xcrun dwarfdump --uuid` reads their UUIDs, and only a report image with the same UUID and architecture is resolved, with one `xcrun atos -o <file> -arch <arch> -l <base> <addresses>` for the frames shown, so another build's symbols never name a frame. Each resolved frame gets `atos` (the line as atos wrote it), `sourceLocation` (`File.swift:42`, left out for atos's `<compiler-generated>:0`) and `symbol` when the report had none; `symbolicated` is then true, and `symbols` says how many frames were resolved, which images matched, the UUIDs given, and a `note` when none matched. Run on 2026-11-23 against the probe's deliberate `trap` on an iPhone simulator: the matching Debug build resolved two frames (a closure and a thunk, both `<compiler-generated>:0`, so no file or line), and another build of the same app resolved none and said so. On 2026-11-24 it ran on the iPhone 13 mini against an archived, stripped build of the probe: the report named neither of the app's two frames, and `--symbols` with the archive, or with its `dSYMs` folder, matched the UUID and named both (`closure #1 in LogProbeEmitter.launched(arguments:)` and its thunk, `<compiler-generated>:0`) ([record](../verification/apps-and-logs.md#crash-symbols-for-a-stripped-build-on-the-phone)).

## `crashes`

```sh
manzanero crashes (--mac | --simulator <UUID|name>) (--bundle <id> | --process <name>)...
    [--since <duration|ISO-8601>] [--limit <n>] [--symbols <dSYM|app|binary>] [--fail-on-crash]
```

Where `last-crash` returns one report, `crashes` answers "has this app crashed lately, and how": every crash report (bug type 309) of the named processes in a window, grouped by process and signature. It came from the human owner's other tool, armador, which now calls it with its app's bundle identifiers. It reads files on the Mac only and contacts no device.

**Targets.** `--mac` reads the Mac's own processes: reports whose metadata `platform` is not a simulator's and whose `procPath` is not in a simulator's folders. `--mac` belongs to this command alone; every other command refuses it as a usage error (exit 64). `--simulator` reads one simulator's processes, booted or not, on every simulator platform (`platform` 7 iOS, 8 tvOS, 9 watchOS, 12 visionOS, or a `CoreSimulator/Devices/` or `.simruntime/` path), and leaves out a report whose `procPath` names another simulator, as `last-crash` does. A system process's report names no simulator in its path (it is redacted), so the simulator's platform is read from the simulators list (`simctl list devices`, which contacts no simulator; the receipt's `target.platform`) and a report of another simulator platform is left out as another simulator's (`otherSimulator`); a report of the same platform whose path names no simulator is kept and counted in the group's `simulatorUnverified`, since another simulator of that platform may have written it. A simulator that is no longer listed has no platform filter. `--device` is refused with a usage error: a physical device's window would download every report on it, so use `last-crash --device` or `reports`. An explicit `--mac`, `--simulator` or `--device` wins over `MANZANERO_DEVICE` and `MANZANERO_SIMULATOR`, which supply the target only when no option names one.

**Selection.** At least one `--bundle` or `--process`, each repeatable and in any mix (an app and its extensions). A report matches when its metadata's `bundleID` is one of the bundles, or its `app_name` or `name` one of the processes, exactly. No other process is ever reported.

**Source and bounds.** `~/Library/Logs/DiagnosticReports` and its `Retired` folder. `.crash` text reports are counted as not read (`notReadCrashText`), and so are `.ips` files that cannot be read or parsed (`notReadUnreadable`), without failing. A file modified before the window is not opened; the others are read newest first, at most 2000, each only up to its first line (the metadata), and only a report of a named process with a timestamp in the window is parsed whole. `headerReadLimitReached` and a `note` say when older files were left unread.

**Window.** `--since` takes a duration back from now (`30s`, `90m`, `24h`, `7d`; at most 3650 days) or an ISO-8601 date (`2026-12-01T00:00:00Z`, or `2026-12-01` for midnight UTC), not in the future; the default is `24h`. Any other value is a usage error. The receipt's `window` gives `since`, `start` and `end`.

**Receipt.** One JSON object on stdout: `operation`, `target` (`kind` `mac`, or `simulator` with `device`), `match`, `window`, `directories`, `crashFound`, `limit`, `totals` (`crashes`, `groups`, `notRead`, `notReadCrashText`, `notReadUnreadable`, `headersRead`, `headerReadLimit`, `headerReadLimitReached`, `outsideWindow`, `otherPlatform`, `otherSimulator`) and `groups`, the most crashes first. A group is one process and one signature, the exception type, the signal and the top frame of the crashed thread (its first frame with a symbol, else its first frame), such as `EXC_CRASH (SIGABRT) at Example.crash()`; it has `process`, `bundleId`, `signature`, `exceptionType`, `signal`, `topFrame`, `count`, `first`, `last`, `location` (`mac` or `simulator`), `platform` and `platformCode`, `osVersions`, and `newest`: the newest report's `file` name (never its path), `timestamp`, `osVersion`, `terminationReason`, `frameCount` and its top `--limit` frames (default 5, 0...50) in `last-crash`'s form. A report carries no simulator runtime version: its `os_version` is the Mac's, also for a simulator's process. `--symbols` resolves frames as for `last-crash`, before the signature is formed, with one `dwarfdump` for the whole run; the receipt's `symbols` says how many frames were resolved and which images matched.

**Privacy.** In every path and frame of the receipt the home folder is shown as `~`, a simulator's UUID in a `Devices/` path as `<device>`, and any other UUID (an app's install folder) as `<id>`.

**Exit status.** 0, with or without crashes. With `--fail-on-crash`, 2 when at least one crash of a named process is in the window; the receipt is still printed on stdout. MCP exposes the command as `list_crashes` (`readOnly`; `target` `mac` or `simulator` with `device`, `bundle_ids`, `processes`, `since`, `limit`, `symbols`, `fail_on_crash`), where exit status 2 is an answer, not an error. It is not a `batch` step, since it acts on no device.

## Signals and cleanup

`logs` and `console` run under the CLI signal scope: SIGINT or SIGTERM cancels the capture, stops and reaps the child (`simctl spawn`, and through it the simulator's `log`; or devicectl) or closes the device's log relay, and exits 130 or 143 without a result. MCP cancellation does the same. A simulator console that is cancelled leaves the app running. On the simulator, no `simctl spawn` or in-simulator `log stream` process was left after a normal end, a limit, SIGINT or SIGTERM.

## Privacy

- Captures are the app's own output and can contain user data. In the simulator, `privacy: .private` values were **not** redacted. Keep captures and `--output` files under `tmp/`, which is not tracked, and do not paste them into documents.
- `logs` keeps only the processes asked for, by predicate and again on the host. `--all` asks for every process: give it a filter unless every app's messages are wanted. On a device, a group or `--all` brings every process's records into the Mac's memory before the filter drops them; they are never written out.
- `last-crash` reads headers only until it finds a match, and returns only that report; for a device, other apps' candidate reports are deleted after their header is read.
- Console files and downloaded reports stay under `tmp/` until deleted.

## Not implemented

- On a physical device: the device's stored log (`CreateArchive`). Following one process across a relaunch is left out by decision: a one-process capture ends with its process.
- Symbolication without being asked: `last-crash` resolves frames only with `--symbols`.
- Crash reports in `Retired/` for `last-crash` (`crashes` reads them), and hang or other non-crash report types.
- A window of a physical device's crash reports: `crashes --device` is refused.
- Extensions: `--bundle` matching covers anything inside the `.app`, but no extension was tested.

## Rules for changing this

- **Physical `logs` reads the device's log relay** (`OSTraceRelay`, `PhysicalLogCapture`, `docs/guides/app-logs.md#physical-devices`): a lockdown shim service (`RSDDirectoryConnection.shimServicePort`, the bridge's `ADCCopyRSDShimServicePort`) on the tool's own tunnel first, through a relay, and over Apple's tunnel otherwise. It streams one PID, or every process (`Pid: -1`) for a group or `--all`, at every level, and filters on the Mac; the stream is read on a thread of its own so the command service stays free.
- A one-process capture ends with its process, which the relay does not signal: the tool looks every 2 s, in the relay's `PidList` on the tool's tunnel and in `devicectl`'s process list on Apple's. The relay answers one `PidList` per socket and closes the socket on a second, so each look takes a fresh socket.
- A directory connection over Apple's tunnel is only good for a few seconds, so open one per stream.
- Take a PID from a parsed result, never from neighbouring lines of text (lesson: `docs/contributing/lessons.md#logs`).
- A `found: false` from `last-crash` or `crashes` within about half a minute of a crash is not a missing report: the Mac's `ReportCrashService` writes a simulator app's report only after symbolicating it (`docs/guides/app-logs.md#last-crash`). Before recording that a platform writes no report, read that service's log (`/usr/bin/log show`) and compare with a platform already known (lesson: `docs/contributing/lessons.md#logs`).
- `console` closes the app when it ends; `launch` it again before a command meant for it.
- `last-crash` lists and downloads with `--quiet`, and its receipt names only the matching report and counts the others (`CrashReport.swift`). It still downloads other apps' reports to the Mac to read their headers, so it is not run on a device under a privacy rule ([test devices](../contributing/test-devices.md)).
- A physical Apple Watch's `logs` receives nothing until Apple's watchOS logging profile is installed, which is the human owner's step on the iPhone; it lasts three days, and `devicectl device profile remove LoggingProfile` and `reboot` take it off from the Mac (`docs/guides/app-logs.md#an-apple-watch`).
