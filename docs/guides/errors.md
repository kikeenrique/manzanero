# Errors for unattended callers

Every failure carries a message for people and, alongside it, a small set of machine-readable facts: a category (`code`), whether anything may have reached the device (`inputSent`), whether repeating the call is appropriate (`retry`) and, when something must happen first, what (`action`). The facts are set where the failure is created in the code, never derived from the message text, so the wording can change without breaking a caller. The message itself is unchanged by this: the same text appears on stderr, in MCP text content and in the JSON below.

## Output formats

**CLI, default.** A failure prints its message on stderr followed by a newline and exits 1, or 64 when its `code` is `usage` (see [exit codes](#exit-codes)). A call the argument parser rejects (a missing operand, an unknown option, a value of the wrong type) prints the parser's message prefixed with `Error:`, followed by the command's usage line.

**CLI, JSON.** Pass `--error-format json` anywhere in the command (before `--`), or set `MANZANERO_ERROR_FORMAT=json` in the environment. The option wins over the variable; `text` selects the default explicitly, and any other value is a usage error printed as text. A failure then prints one JSON object on one line on stderr, with the same exit code. For a parser error, `message` is the parser's message without the usage line:

```sh
$ manzanero tap 2 0.5 --device <UDID> --error-format json
{"error":{"action":null,"code":"usage","inputSent":"none","message":"Physical input coordinates must be normalized numbers from 0 to 1.","retry":"no"}}
$ echo $?
64
```

Both mechanisms exist because they suit different callers: an agent harness sets the variable once for every invocation, including those made by scripts it does not control, while the option keeps a single invocation self-describing in logs. Diagnostics printed while a command runs (readiness warnings, cleanup notes, the signal message) stay text on stderr; the failure object is always the last line. `action` is `null` when there is none.

**MCP.** A failing tool returns the message as text content with `isError: true`, exactly as before, and adds the same object as `structuredContent`:

```json
{"content":[{"type":"text","text":"Device is controlled by another manzanero process (pid 4242, tap). Wait for it to finish or stop it; no input sent."}],
 "structuredContent":{"error":{"code":"device-busy","message":"Device is controlled by another manzanero process (pid 4242, tap). Wait for it to finish or stop it; no input sent.","inputSent":"none","retry":"after-action","action":"wait"}},
 "isError":true}
```

Tools declare no output schema, so the MCP specification places no constraint on `structuredContent`; successful results keep using `structuredContent.result`. Unknown tools and invalid parameters remain JSON-RPC errors without this object.

### Exit codes

| Exit | Meaning |
| --- | --- |
| 0 | Success, or an answer that reports its own status (see below); also `--help` and `--version` |
| 1 | Failure; the category is in the JSON, not in the exit code |
| 2 | `crashes --fail-on-crash` found a crash of a named process in the window (an answer, JSON on stdout; [app logs](app-logs.md#crashes)) |
| 64 | Usage error (`code: usage`, BSD `EX_USAGE`): the call itself is wrong, whether the argument parser or the operation's own validation said so |
| 124 | `wait` timed out (an answer, JSON on stdout) |
| 130 / 143 | Interrupted by SIGINT / SIGTERM; release was attempted and is unverified |

64 lets a script tell "called wrong" from "failed" without reading stderr. Exit codes for the other categories were considered and rejected: the JSON already carries the category, distinct codes would collide with the conventions above and with shells' own values, and a caller that branches on the reaction needs `inputSent` and `retry`, which an exit code cannot carry.

### Answers are not errors

Some commands report an unsuccessful outcome as a JSON answer on stdout with its own exit code, and are unaffected by the error format: `wake` (exit 1 for `unknown-display-state`, `not-awake` and `awake-locked`), the AX wait's timeout (exit 124), `readiness` (exit 1 unless CoreDevice prerequisites are present), `doctor` (exit 1 when an Xcode, CoreDevice or CoreSimulator tool is unavailable, or the selected Xcode is older than 27 or macOS older than 26.6) and `handoff` (exit 0 for `acknowledged`, a person's answer, and for `observed`, the device showing the condition `--until` named; exit 1 for `declined`, `cancelled`, `notCompleted` and `timedOut`). Read their documented fields instead. In MCP, `wait_for_element`'s timeout and `wake_device`'s statuses do not set `isError`; readiness and doctor do, with their JSON under `structuredContent.result`.

## Facts

**`inputSent`** says whether anything that can change device state (touch, key, button, an accessibility action, an app install or launch, a file push, a clipboard write) may have reached the device during this call.

| Value | Meaning |
| --- | --- |
| `none` | Nothing was sent: the failure came first, or the command only reads |
| `possible` | Something was sent or attempted; its effect is unknown |
| `unknown` | The failure site cannot tell (every unclassified failure, and an Apple tool that may or may not have acted) |

A read-only command (`tree`, `wait`, `screen`, `screenshot`, `details`, `apps`, `processes`, `files list`, `files pull`, `reports list`, `reports get`, `logs`, `last-crash`, `crashes`, `readiness`, `media-status`, `displays`, `hinge` without an angle, `devices`, `doctor`, `keyboard-layouts`, `ocr`, `decode-ax-archive`) and every `--dry-run` report `none` for any failure, because they send nothing whatever stage failed. Recording sends no input either. `console` launches an app: a failed `simctl`/`devicectl` launch reports `unknown`, and a failure after the launch `possible` ([app logs](app-logs.md)).

**`retry`**

| Value | Meaning |
| --- | --- |
| `safe` | Repeating the identical call cannot duplicate a device effect. It may fail again |
| `after-inspection` | An effect may have happened. Observe the device (`tree`, `screen`) before deciding; never replay blindly |
| `after-action` | Nothing was sent, and repeating is pointless until `action` has been done |
| `no` | The identical call can never succeed; change it |

`retry` defaults from the other facts: anything with `inputSent` other than `none` is `after-inspection`. One site overrides it: a failed clipboard write before `paste` sends any key is `possible` but `safe`, because a retry writes the same text again and pastes once.

**`action`** (with `after-action`)

| Value | What has to happen |
| --- | --- |
| `wake` | Wake the display (`wake --device <UDID>`) and unlock the device |
| `wait` | Wait for the other owner of the device, or for the person answering a handoff |
| `human` | A person must act: enable Developer Mode, connect or trust the device, sign in or fix signing, change the Mac |
| `allow-firewall` | Allow incoming connections for this executable in the macOS firewall (see [recording](recording.md)) |
| `clear-quarantine` | Inspect the device (`tree`, `screen`, `screenshot`), then run `clear-quarantine` for it (see [quarantine](native-input.md#quarantine-after-an-uncertain-release)) |

## Categories

| `code` | Meaning | Typical cause | What a caller should do | Input may have been sent? |
| --- | --- | --- | --- | --- |
| `usage` | The arguments are wrong (exit 64) | Bad coordinates, missing operand, unknown option or command, no or two targets, recording destination exists | Fix the call (`retry: no`) | No |
| `unsupported-operation` | The operation does not exist here | Simulator paste or wake, unknown device operation, retired backend or helper executable; on an Apple TV, touch and `remote home --hold` on a device | Use another operation (`retry: no`) | No |
| `device-not-ready` | Device prerequisites block the operation | Developer Mode disabled, device not connected or paired, no tunnel; a device that refused a `devicectl` request because it is locked or has not been unlocked recently (CoreDevice error 10003, RemotePairing error 1016; the message says to unlock it, and `handoff --until unlocked` waits for that); a simulator that is not booted (the message names the `boot` command, which a caller may run itself) | Stop and ask a person (`action: human`) | No |
| `display-off` | The primary display is off or its state is unknown | Screen locked and dark before touch, capture or AX centre selection | Run `wake`, then retry (`action: wake`). A simulator refuses `wake`, although its failure carries the same `action`: press `button home` (twice on a locked iOS 26 simulator: wake to the Lock Screen, then unlock), as its message says | No |
| `device-busy` | Another owner controls the device | Another manzanero process holds the device lease; a native recording is already running in this process | Wait, then retry (`action: wait`) | No |
| `handoff-pending` | A human handoff is pending for the device | A mutation while the person has not answered; a second handoff | Wait for the person (`action: wait`) | No |
| `device-quarantined` | An earlier input may have left a contact, key or button held | An input that ended as `input-outcome-unknown`, or a process that exited mid-input (crash, kill) | Inspect the device, then `clear-quarantine` (`action: clear-quarantine`) | No |
| `ambiguous-or-missing-target` | A selector, PID or identifier matched nothing, several things or the wrong thing | A profile identifier the device does not have (`profile remove`, CoreDevice error 22701); no match, duplicates, target offscreen or covered, a PID that is neither the display-centre process nor the process hosting it, alias resolved to another device | Observe again and correct the selector or target | No |
| `precondition-changed` | Something changed between two checks | Display rotated, foreground app or element identity changed before the action | Observe again, then retry (`retry: safe`) | No |
| `tool-failed` | An Apple executable or framework step returned an error | `devicectl`, `simctl` or `xcodebuild` non-zero exit, an invalid capture | Read the message; inspect if `inputSent` is not `none` | Depends: `unknown` for a tool that may act |
| `transport-failed` | A connection, Apple service or device reply failed or was malformed | Tunnel assertion, RSD discovery, AX session, HID service not ready, media stream | Retry later if `inputSent` is `none`; otherwise inspect | Usually no; see `inputSent` |
| `timeout` | A deadline passed | An Apple tool timed out, the RSD connection or first video frame took too long | Inspect if `inputSent` is not `none`, then retry | Depends |
| `cancelled` | The operation was cancelled | MCP request cancelled, session shut down | Decide again; inspect if `inputSent` is not `none` | Depends |
| `signing-failed` | Xcode could not sign or provision the app | No team, account, certificate or profile, device not registered (from the build log) | Ask a person (`action: human`); see [Build & Run](build-run.md) | No |
| `host-requirement` | The Mac lacks something | no terminal or form-capable MCP host for a handoff, firewall drops video, lease directory unwritable | Fix the host (`action: human` or `allow-firewall`) | No |
| `input-outcome-unknown` | Input was attempted and its effect or release is unknown | HID barrier unconfirmed after sending, input stopped mid-schedule, AX action submitted without a usable reply or refused, paste keys failed after the clipboard changed, a later step failed after `wake` pressed a button | Inspect the screen; never replay automatically. When the operation presses something (touch, button, keys), the device is then quarantined and later input is `device-quarantined` | Yes (`possible`) |
| `internal` | An internal invariant failed | A plan or encoding that should be impossible | Report it; retrying is unlikely to help | Usually no |
| `unclassified` | The failure site has not been classified | See below | Treat as `inputSent: unknown`, inspect before retrying | Unknown |

The set is deliberately small and closed; a new value would be a change to this document. Callers should treat an unrecognised value like `unclassified`.

## Where the facts come from

- **Input functions in the bridge.** `ADCPerformTouch`, `ADCPerformTwoContactTouch`, `ADCPressButton`, `ADCPressKeyboardKey`, `ADCPerformKeyboard` and `ADCPerformCancellableDigitizerReports` (and their simulator counterparts `ADCSimulatorPerformTouch`, `ADCSimulatorPerformKeyboard`, `ADCSimulatorPressKeyboardKey` and `ADCSimulatorPressButton`) return `ADCInputOutcomeUnknown` (2) when they fail after input was attempted (the two "do not replay automatically" paths) and another non-zero value when they stopped before sending any input. Swift maps the first to `input-outcome-unknown`/`possible` and the second to `transport-failed`/`none`. The messages are unchanged.
- **Accessibility actions** classify by the action's submission state, which their message already reports as `state=`: `not-sent` keeps the guard's category with `inputSent: none`; `submitted`, `refused` or `accepted` followed by a failure is `input-outcome-unknown`.
- **Read-only device queries** (identity details, displays, lock state) used by input commands run before any input, so their failures report `none`.
- **Wrapping.** When a failure adds context to an inner failure (for example "Recording failed: …" or "Direct physical wait failed: …"), it keeps the inner category.

## A query that times out on a stale connection

When a failure carries `devicectl`'s "Command timeout of … seconds exceeded", the tool reads Apple's `remotectl dumpstate` once, which contacts no device. If it lists a CoreDevice connection as `State: attached`, the failure keeps its category and facts and its message gains a note: the connection has gone stale, do not retry, and how it clears ([why](apple-tv.md#a-physical-apple-tv)). That note says "a device connection", because a timeout may come from a command that never knew the hardware identifier. Unit-tested; not yet seen against a live stale connection.

The accessibility commands (`tree`, `wait`, `press`, `scroll`, `set-value` on a physical device) look first: before they take a tunnel assertion they read the same dump, and if the connection of that device (matched by its `UniqueDeviceID`) is `attached`, they fail as `device-not-ready` with the same note, `inputSent: none`, having sent nothing. Their results carry `serviceDirectory`: `opened` when the command read the device's service directory, `reused-port` when it connected to the port an earlier command of the same process had read, `reused-saved-port` when the port came from the file an earlier process saved, `own-tunnel` when the command ran on a tunnel of the tool's own ([transport](../internals/transport.md#a-tunnel-of-the-tools-own)). When that tunnel was asked for and could not be used, the command runs on the other route and its result carries `ownTunnelUnavailable` with the reason; that is not a failure.

A failed physical accessibility command names its route in its message, because a failure has no result to carry those fields: `Route: serviceDirectory=own-tunnel, ownTunnelLink=cable.`, with the reason when the tool's own tunnel was asked for and not used. When that tunnel ends under a `tree` or a wait, as it does when the cable is pulled, the command is run once more on a new connection and its result carries `retriedAfter`; if the second attempt fails too, its message says so and quotes the first. A failed `tree`, `wait` or selector action also names the step it failed in (`AX tree stage=snapshot`, `AX wait stage=select-process, …`, `AX press state=not-sent, stage=first-snapshot; …`), on a simulator too, and a quoted first attempt keeps its stage ([the tree's stages](direct-accessibility.md#tree-output-and-consistency)). A command that sends input is never run again. Two session messages now name what they refused: `unsupported callback selector '<name>'` and `remote DTX error reply to '<request>'`.

## Unclassified sites

At the app-logs checkpoint, `Sources/Manzanero` constructed `CommandFailure` in 279 places (a helper such as `failure(_:)` counts once, however many guards call it; the 49 added with `logs`, `console` and `last-crash` were all classified), 273 of them classified, 11 by keeping a wrapped failure's category. Those totals were not recounted after later features. No site in `Sources/Manzanero` builds a failure with `CommandFailure(description:)` any more. The seven that did are classified as follows:

- `KeyedArchiveInspector`'s invalid archive is `transport-failed` (a malformed device or simulator reply), including bytes that are not a property list at all, which used to escape as a Foundation error. For the offline `decode-ax-archive` it is `usage`, as is a file that cannot be read.
- `NativeHEVCDecoder`: stream data that is not what was negotiated (an invalid or oversized access unit, a first picture that is not random access, changed parameter sets, a repeated timestamp, unexpected dimensions) is `transport-failed`; a VideoToolbox or Core Media step that returns an error, and invalid JPEG output, are `tool-failed`; use after close is `internal`. `NativeVideoFrame` and native movie finalization are `tool-failed`. All report `inputSent: none`: they occur only during recording and `frames`.

An Apple tool that exits non-zero is `tool-failed` with `inputSent: unknown`, because only the call site knows whether it acted, except for three answers recognised in its error text since 2026-11-25 (`ToolRunner.run`), where the device did nothing: a device that is locked or has not been unlocked recently (CoreDevice 10003, RemotePairing 1016) is `device-not-ready`; a profile identifier it does not have (CoreDevice 22701) is `ambiguous-or-missing-target`; and a device the Mac could not connect to (CoreDevice 4000, "could not be established" or "disconnected immediately after connecting") is `transport-failed`. All three with `inputSent: none`.

What remains `unclassified`:

- Errors that are not `CommandFailure` at all and that `CommandFailure.foreignCode` does not recognise. Since 2026-11-17 the recognised ones get a category from their type and domain alone, and print exactly as before:

  | Error | Category |
  | --- | --- |
  | A `DecodingError`; unreadable JSON, property list or keyed-archive data | `transport-failed` |
  | POSIX `ETIMEDOUT`; `NSURLErrorTimedOut` | `timeout` |
  | POSIX connection errors (refused, reset, aborted, broken pipe, not connected, host or network unreachable or down); other `NSURLErrorDomain` errors | `transport-failed` |
  | A file or directory on this Mac that is missing, unreadable, unwritable, full, read-only or already there (POSIX and Cocoa file errors) | `host-requirement` |
  | `AVFoundationErrorDomain` and `NSOSStatusErrorDomain` | `tool-failed` |
  | The accessibility socket's own failures (`AccessibilitySocketTransport.Failure`, since 2026-11-21): its deadline; a closed socket; a system call's error, as its POSIX number above | `timeout`; `transport-failed`; as above |

  The site of such an error is not known, so `inputSent` stays `unknown` and `retry` is `after-inspection`, except that the accessibility action and tree paths, which know their stage, report `none` before the action. Anything else (`EIO`, an unknown domain) is still `unclassified`.
- A wrapped failure keeps the inner category, so a wrapper around an unrecognised error stays unclassified.

## Rules for changing this

- **Errors that are not `CommandFailure`** get a category from their type and domain in `CommandFailure.foreignCode`; add a domain there, not at call sites (`docs/guides/errors.md#unclassified-sites`).
- `main.swift` calls `CLI.parse`, never the library's `main()`, and keeps the exit path: usage errors exit 64, other failures 1.
