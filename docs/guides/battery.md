# Battery

`battery` reads a physical device's battery level and charging state, and changes nothing:

```sh
manzanero battery --device <UDID>
```

MCP has the same as `read_battery`, with `device` only. It is an observation: it takes no input lease, sends no input, does not touch quarantine, runs while a handoff is pending for the device, and is accepted as a `batch` step. A simulator is refused before anything is contacted (exit 64): it has no battery and no lockdown values. `--dry-run` prints the plan and contacts nothing.

`battery` reports the battery alone. A device's storage capacity and free space are [`storage`](storage.md)'s, over the same route. The battery's cycle count, design, maximum and current capacity, temperature, voltage and current are [`diagnostics battery`](diagnostics.md)'s, read from the device's diagnostics relay; a `read` result says so in its `more` field. Neither command reports the maximum capacity Settings › Battery › Battery Health shows, which is Apple's own figure ([limits](diagnostics.md#limits)).

## Where the values come from

Apple's `devicectl` reports nothing of a device's battery ([record](../verification/apps-and-logs.md#what-apples-devicectl-reports-of-battery-and-storage-2026-11-27)). `battery` reads one of the device's lockdown domains instead, `com.apple.mobile.battery`, through Apple's MobileDevice framework over the Mac's own `remoted` ([research](../archive/battery-interface-research.md)): the framework opens the device `remoted` knows, starts a session, reads the whole domain (`AMDeviceCopyValue`), stops the session and disconnects. `remoted` serves the framework's helper the device's `com.apple.mobile.lockdown.remote.trusted` service. The tool opens no service directory connection of its own, so the device does not reset the connection `remoted` holds ([transport](../internals/transport.md#the-cost-of-this-route)). The result's `route` is `mobiledevice-lockdown`.

The device is found in `remotectl dumpstate` by its hardware UDID; a name or a CoreDevice UUID is first resolved to it from `devicectl`'s details. A device that `remoted` does not list as connected is refused with nothing read (`device-not-ready`), and so is a device that refuses the connection or the session.

## The result

`status` is one of three values, and the command exits 0 with each.

### `read`: a battery

```json
{
  "battery": {
    "charging": false, "externalChargeCapable": true, "externalPower": true, "fullyCharged": true,
    "gasGauge": true, "level": 100, "notReturned": [], "present": true,
    "sourceKeys": { "charging": "BatteryIsCharging", "level": "BatteryCurrentCapacity", "present": "HasBattery", "…": "…" }
  },
  "device": "<UDID>",
  "more": "The battery's cycle count, capacities, voltage and current are read with diagnostics battery.",
  "operation": "battery", "readOnly": true, "route": "mobiledevice-lockdown", "status": "read"
}
```

| Field | Lockdown key | Meaning |
| --- | --- | --- |
| `battery.present` | `HasBattery` | true; listed in `notReturned` when the device did not say |
| `battery.level` | `BatteryCurrentCapacity` | Percent, 0 to 100 |
| `battery.charging` | `BatteryIsCharging` | Charging now; false at 100 % on the cable |
| `battery.fullyCharged` | `FullyCharged` | |
| `battery.externalPower` | `ExternalConnected` | On a cable or a charger |
| `battery.externalChargeCapable`, `battery.gasGauge` | `ExternalChargeCapable`, `GasGaugeCapability` | As the device reports them |

`more` points at [`diagnostics battery`](diagnostics.md) and is present whenever a battery was read. `sourceKeys` names the key every field came from. A fact the device did not return is listed in `notReturned` and left out; nothing is guessed. A key of the wrong type (a number where a boolean is expected, a real or a string where the level is, a level outside 0 to 100) refuses the answer with `transport-failed`.

### `no-battery`: the device says it has none

```json
{
  "device": "<UDID>", "note": "This device has no battery.", "operation": "battery", "readOnly": true,
  "route": "mobiledevice-lockdown", "sourceKeys": { "status": "HasBattery" }, "status": "no-battery"
}
```

Only the device's own word decides this: the battery domain's `HasBattery` is false. The receipt then has no battery section and no level or charging field, whatever else the domain holds.

### `not-available`: the answer cannot tell

```json
{
  "device": "<UDID>", "note": "The battery state is not available from this device.", "operation": "battery",
  "readOnly": true, "reason": "The device returned no value for com.apple.mobile.battery (0x…).",
  "route": "mobiledevice-lockdown", "status": "not-available"
}
```

Two answers say nothing either way, and neither is read as "no battery":

- the device connected and started a session but refused the domain (returned no value for it); `reason` carries the device's code;
- the domain answered with neither `HasBattery` nor `BatteryCurrentCapacity` (an empty dictionary among them).

A failed connection or session is not this: the command fails, as above.

## Limits

- On an iPhone it ran on the cable at 100 %, on an iPad over the network, and on an Apple Watch over the network at 63 %, discharging ([record](../verification/apple-watch.md#battery-storage-and-the-keyboard-the-watch-offers-2026-11-30)).
- Over the network the Mac's `remoted` does not keep its connection to the device: on an iPad the command was refused (`device-not-ready`, "no connected CoreDevice connection", and once "The device refused the connection (0xe800000c)") about a minute after the last command through `devicectl`, and answered again straight after a `readiness` ([record](../verification/iphone.md#the-ipad-mini-second-run-a-held-hardware-keyboard-the-lockdown-reads-and-the-probe-in-a-window-2026-11-28)). Send a `readiness` first, in the same `batch` where possible; since 2026-11-29 the refusal says so itself. The same holds for [`storage`](storage.md) and [`diagnostics battery`](diagnostics.md).
- The `no-battery` answer was seen on an Apple TV 4K, from its own `HasBattery` ([record](../verification/apps-and-logs.md#battery-storage-and-diagnostics-battery-on-the-apple-tv-4k-2026-11-28)); the `not-available` answer is unit-tested and has not been seen on a device. An Apple Watch needs its link woken first: launch an app in the same `batch`, right before the read. [Status](../status.md) says where it has run.
- Whether a locked device answers has not been tried.
- The cycle count and capacities are not `battery`'s: [`diagnostics battery`](diagnostics.md) reads them. Settings' maximum-capacity figure is in neither command's answer.

## Rules for changing this

These hold for `battery` and `storage` alike.

- **`battery` and `storage` read lockdown values over the Mac's own `remoted`** (`BatteryCommand`, `StorageCommand`, the shared `LockdownValues` and `LockdownFields`, the bridge's `ADCCopyLockdownValue` in `AppleAccessibilityShim.m`, `docs/guides/battery.md`, `docs/guides/storage.md`): the accessibility shim's open sequence and loader, then `AMDeviceCopyValueWithError(device, domain, NULL, &status)`, the session stopped and the device disconnected on every path; it opens no directory connection of its own, so keep it off the tool's tunnel and off a directory read.
- That call's form was read from the framework's code: do not add a key or another lockdown request without reading its form the same way.
- By the human owner's word of 2026-11-28 each command reads one domain and reports nothing else: `battery` `com.apple.mobile.battery`, `storage` `com.apple.disk_usage`; do not put storage back into `battery`.
- `battery` says `status: no-battery` ("This device has no battery.", no level or charging fields) only on the device's own `HasBattery` false, and `status: not-available` for an answer that cannot tell (the bridge's return 2, `LockdownValues.DomainRefused`: the device connected and refused the domain; or neither `HasBattery` nor a level); never read an empty or refused answer as "no battery". A refused domain fails `storage` (`unsupported-operation`), and a failed connection fails both.
- Both are observations (in `CommandService.observationOperations`): no lease, no input, no quarantine, no handoff pause, `batch` steps.
- `LockdownFields` lists a missing key in `notReturned` and never guesses it, and refuses a key of the wrong type; `storage`'s `availableBytes` is `TotalDataAvailable`, the free space Settings › General › iPhone Storage shows, and the smaller `AmountDataAvailable` is `amountDataAvailableBytes`, a name that does not suggest the figure a person sees.
- A simulator is refused as a usage error; an Apple TV and an Apple Watch are not refused in code.
- **The lockdown reads need the Mac's connection to the device, which lapses over the network**: `battery`, `storage` and `diagnostics battery` can be refused about a minute after the last `devicectl`-backed command and answer after a `readiness`. Send a `readiness` first before reading a refusal there as a fault; the refusal says so (`LockdownValues.remoteIdentifier`).
- `battery` reports the level and charging state only, and points at `diagnostics battery` in its `more` field ([diagnostics](diagnostics.md#rules-for-changing-this)).
