# Diagnostics

`diagnostics` reads what a physical device's diagnostics relay reports. It is a group with one subcommand today, `diagnostics battery` (the battery's cycle count, capacities, temperature when returned, voltage and current), so that other diagnostics can be added later under the same name. Both are read-only and change nothing on the device.

```sh
manzanero diagnostics battery --device <UDID>
```

MCP has the same as `read_battery_diagnostics`, with `device` only. It is an observation: it takes no input lease, sends no input, does not touch quarantine, runs while a handoff is pending for the device, and is accepted as a `batch` step (`["diagnostics", "battery"]`). A simulator is refused before anything is contacted (exit 64). `--dry-run` prints the plan, the request included, and contacts nothing.

[`battery`](battery.md) stays the command for the level and the charging state, from the device's lockdown values; its result points here in its `more` field.

## The route, and the one request

The command opens the device's diagnostics relay, `com.apple.mobile.diagnostics_relay` (in the device's service directory as `com.apple.mobile.diagnostics_relay.shim.remote`), through Apple's MobileDevice framework over the Mac's own `remoted`, the same open sequence as `battery`'s lockdown read and the accessibility shim (`ADCOpenDiagnosticsRelay`): the framework asks `remoted`, `remoted` serves the service to the framework's helper, and the tool opens no service directory connection of its own, so the device does not reset the connection `remoted` holds ([transport](../internals/transport.md#the-cost-of-this-route)). The result's `route` is `mobiledevice-diagnostics-relay`.

On that connection the tool sends one request and reads one reply, then closes it:

```json
{ "Request": "IORegistry", "EntryClass": "IOPMPowerSource" }
```

as an XML property list behind a 4-byte big-endian length. The reply is `Status` (`Success`) with the power-source entry under `Diagnostics` › `IORegistry`. Where each part of the request and of the reply was read is in the [record](../verification/apps-and-logs.md#the-diagnostics-relays-power-source-entry-on-the-phone-2026-11-28).

**Why it is fixed.** The same service also accepts `Restart`, `Shutdown` and `Sleep`. So the request is a constant in the source (`DiagnosticsRelay.powerSourceRequest`), the bridge function that opens the service takes no service name and no request, and the client's one method that writes takes no argument. No operand, option, environment variable or MCP field carries a request name, an entry class, an entry name or a plane to the service. Unit tests hold the bytes sent and fail if another request name appears where the service is spoken to (`DiagnosticsRelayTests`). Reading another entry, or adding another request, is a change to that constant and its tests, and the human owner's decision.

## The result

`status` is one of three values, and the command exits 0 with each.

### `read`: the battery's cycle count, capacities, voltage and current

```json
{
  "battery": {
    "charging": false, "currentCapacityMAh": 2087, "currentMA": 4, "cycleCount": 724,
    "designCapacityMAh": 2392, "externalPower": true, "fullyCharged": true,
    "fullChargeOfDesignBasis": "fullChargeCapacityMAh / designCapacityMAh (FullChargeCapacity / DesignCapacity), as a percentage to one decimal",
    "fullChargeOfDesignPercent": 88.4, "fullChargeCapacityMAh": 2114, "notReturned": ["temperatureRaw", "temperatureCelsius"],
    "present": true, "sourceKeys": { "cycleCount": "CycleCount", "designCapacityMAh": "BatteryData.DesignCapacity", "…": "…" },
    "voltageMV": 4378
  },
  "device": "<UDID>",
  "note": "Settings' Battery Health maximum capacity is Apple's own figure: it is not in this reply and can differ from fullChargeOfDesignPercent, which is only FullChargeCapacity over DesignCapacity.",
  "operation": "diagnostics-battery", "readOnly": true,
  "request": { "EntryClass": "IOPMPowerSource", "Request": "IORegistry" },
  "route": "mobiledevice-diagnostics-relay", "status": "read"
}
```

| Field | Entry key | Meaning |
| --- | --- | --- |
| `battery.cycleCount` | `CycleCount` | Charge cycles |
| `battery.designCapacityMAh` | `DesignCapacity` | The capacity the battery was designed for, mAh |
| `battery.fullChargeCapacityMAh` | `FullChargeCapacity` | What it holds when full now, mAh |
| `battery.currentCapacityMAh` | `AppleRawCurrentCapacity` | What it holds now, mAh |
| `battery.fullChargeOfDesignPercent` | (computed) | `fullChargeCapacityMAh` over `designCapacityMAh`, to one decimal, only when both were returned; `fullChargeOfDesignBasis` says so. It is not the maximum capacity Settings › Battery › Battery Health shows ([limits](#limits)) |
| `note` | | Every `read` receipt: Settings' maximum-capacity figure is Apple's own, is not in this reply, and can differ from the ratio |
| `battery.temperatureCelsius`, `battery.temperatureRaw` | `Temperature` | The raw value is hundredths of a degree Celsius, so `temperatureCelsius` is it divided by 100; `temperatureConversion` says so |
| `battery.voltageMV` | `Voltage` | Millivolts |
| `battery.currentMA` | `InstantAmperage` | Milliamperes; negative while discharging |
| `battery.charging`, `battery.fullyCharged`, `battery.externalPower` | `IsCharging`, `FullyCharged`, `ExternalConnected` | As this service says them, which can differ in timing from `battery`'s lockdown values |
| `battery.present` | `BatteryInstalled` | |

Each key is looked up on the entry first and then in its `BatteryData`, where some iOS versions keep the capacities; `sourceKeys` names where each fact came from (`BatteryData.DesignCapacity`). A fact the device did not return is listed in `notReturned` and left out; nothing is guessed. A fact of the wrong type (a number where a boolean is expected, a real or a string where an integer is, a negative capacity, count or voltage) refuses the answer with `transport-failed`. The entry holds about 60 other keys (charger and adapter details, power telemetry, boot data, and identifying values such as the battery's serial number): none of them is reported.

### `no-battery`

`"note": "This device has no battery."`, with `"sourceKeys": {"status": "BatteryInstalled"}` and no battery section: only the entry's own `BatteryInstalled` false decides this.

### `not-available`

`"note": "The battery's diagnostics are not available from this device."` with a `reason`: the relay answered a `Status` other than `Success`, the reply had no `Status`, or it had no power-source entry. None of them is read as "no battery". A failed connection is not this: the command fails, with nothing sent.

## Limits

- The reply does not carry the maximum capacity Settings shows. On the iPhone 13 mini Settings › Battery › Battery Health showed "Maximum capacity, 93 %" while this command reported 88.3 % (`FullChargeCapacity` 2113 over `DesignCapacity` 2392), and no capacity key of the raw reply gives 93 %: `AppleRawMaxCapacity` 2113, `AbsoluteCapacity` 2126, `NominalChargeCapacity` 2080, `RemainingCapacity` 2088, and `MaxCapacity` and `CurrentCapacity` both 100 ([record](../verification/apps-and-logs.md#which-free-space-value-settings-shows-and-the-batterys-maximum-capacity-2026-11-28)). So the ratio is named for what it is, `fullChargeOfDesignPercent`, the receipt has no field named for health, and its `note` says that Settings' figure can differ.
- No temperature on the iPhone tried: iOS 27 keeps none on the `IOPMPowerSource` entry. Another entry (`AppleSmartBatteryPack`) carries it, according to a reference project; reading it would be a second fixed request, which is not built.
- It ran on an iPhone on its cable at 100 %, on an iPad over the network (while the Mac held a connection to it: send a `readiness` first there, [battery](battery.md#limits)), and on an Apple TV 4K, which answered `no-battery` from its own `BatteryInstalled` ([record](../verification/apps-and-logs.md#battery-storage-and-diagnostics-battery-on-the-apple-tv-4k-2026-11-28)); and on an Apple Watch over the network, discharging (`currentMA` −72) and with no temperature returned, read in a `batch` right after a launch of an app ([record](../verification/apple-watch.md#battery-storage-and-the-keyboard-the-watch-offers-2026-11-30)). The `not-available` answer has not been read. [Status](../status.md) says where it has run.
- Whether a locked device answers has not been tried.

## Rules for changing this

- **`diagnostics battery` sends the device's diagnostics relay one fixed read and nothing a caller chooses** (`BatteryDiagnosticsCommand`, `DiagnosticsRelay`, the bridge's `ADCOpenDiagnosticsRelay` in `AppleAccessibilityShim.m`, `docs/guides/diagnostics.md`; the human owner's decision of 2026-11-28: `battery` reports the level and charging state only and points here in its `more` field, and `details` stays Apple's).
- **The same service (`com.apple.mobile.diagnostics_relay`) also accepts `Restart`, `Shutdown` and `Sleep`.** So: the only request ever written to it is the constant `DiagnosticsRelay.powerSourceRequest` (`{"Request": "IORegistry", "EntryClass": "IOPMPowerSource"}`), the bridge function opens the service by a name fixed inside it and takes no service, request, entry or plane, and `readPowerSource()` takes no argument and closes the connection on every path; no operand, option, environment variable or MCP field may carry a request name, an entry class, an entry name or a plane to it.
- `DiagnosticsRelayTests` holds the bytes sent and fails if another request name appears in the client or the bridge; do not loosen that test, and do not add a second request (another entry, `Goodbye`, `MobileGestalt`) without the human owner's word and without first reading its form from the reference projects (`docs/internals/dependencies.md`): never send this service a guessed request.
- It is reached through the MobileDevice framework over the Mac's own `remoted`, the accessibility shim's open sequence (the framework's helper is served the `.shim.remote` service and does its check-in), so it opens no directory connection of its own; keep it off the tool's tunnel.
- The receipt reports only the named battery facts, each with its entry key in `sourceKeys`, missing ones in `notReturned`, a wrong type refusing the answer, and never an identifying key (the entry carries the battery's serial number); `fullChargeOfDesignPercent` only from two returned values.
- No receipt field is named for health: Settings' Battery Health maximum capacity is Apple's own figure and is not in the reply, so a read receipt's `note` says so; do not bring back a `healthPercent`.
- `no-battery` only on the entry's own `BatteryInstalled` false.
- An observation and a `batch` step; a simulator is refused as a usage error.
- Like `battery`, it needs the Mac's connection to the device, which lapses over the network: send a `readiness` first before reading a refusal as a fault ([battery](battery.md#rules-for-changing-this)).
