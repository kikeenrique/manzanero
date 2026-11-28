# Battery and storage

`battery` reads a physical device's battery level, its charging state and its storage, and changes nothing:

```sh
manzanero battery --device <UDID>
```

MCP has the same as `read_battery`, with `device` only. It is an observation: it takes no input lease, sends no input, does not touch quarantine, runs while a handoff is pending for the device, and is accepted as a `batch` step. A simulator is refused before anything is contacted (exit 64): it has no battery and no lockdown values. `--dry-run` prints the plan and contacts nothing.

## Where the values come from

Apple's `devicectl` reports a device's storage capacity and nothing of its battery or free space ([record](../verification/apps-and-logs.md#what-apples-devicectl-reports-of-battery-and-storage-2026-11-27)). `battery` reads two of the device's lockdown domains instead, `com.apple.mobile.battery` and `com.apple.disk_usage`, through Apple's MobileDevice framework over the Mac's own `remoted` ([research](../archive/battery-interface-research.md)): for each domain the framework opens the device `remoted` knows, starts a session, reads the whole domain (`AMDeviceCopyValue`), stops the session and disconnects. `remoted` serves the framework's helper the device's `com.apple.mobile.lockdown.remote.trusted` service. The tool opens no service directory connection of its own, so the device does not reset the connection `remoted` holds ([transport](../internals/transport.md#the-cost-of-this-route)). The result's `route` is `mobiledevice-lockdown`.

The device is found in `remotectl dumpstate` by its hardware UDID; a name or a CoreDevice UUID is first resolved to it from `devicectl`'s details. A device that `remoted` does not list as connected is refused with nothing read.

## The result

```json
{
  "battery": {
    "charging": false, "externalChargeCapable": true, "externalPower": true, "fullyCharged": true,
    "gasGauge": true, "level": 100, "notReturned": [], "present": true,
    "sourceKeys": { "charging": "BatteryIsCharging", "level": "BatteryCurrentCapacity", "present": "HasBattery", "…": "…" }
  },
  "device": "<UDID>", "operation": "battery", "readOnly": true, "route": "mobiledevice-lockdown", "status": "read",
  "storage": {
    "availableBytes": 91542147072, "dataCapacityBytes": 111398379520, "notReturned": [], "reservedBytes": 209715200,
    "restoreAvailableBytes": 100140974080, "systemAvailableBytes": 0, "systemCapacityBytes": 8389111808,
    "totalBytes": 128000000000, "totalDataAvailableBytes": 102119489536,
    "sourceKeys": { "availableBytes": "AmountDataAvailable", "totalBytes": "TotalDiskCapacity", "…": "…" }
  }
}
```

| Field | Lockdown key | Meaning |
| --- | --- | --- |
| `battery.present` | `HasBattery` | false on a device that says it has no battery |
| `battery.level` | `BatteryCurrentCapacity` | Percent, 0 to 100 |
| `battery.charging` | `BatteryIsCharging` | Charging now; false at 100 % on the cable |
| `battery.fullyCharged` | `FullyCharged` | |
| `battery.externalPower` | `ExternalConnected` | On a cable or a charger |
| `battery.externalChargeCapable`, `battery.gasGauge` | `ExternalChargeCapable`, `GasGaugeCapability` | As the device reports them |
| `storage.totalBytes` | `TotalDiskCapacity` | The capacity `details` also reports |
| `storage.availableBytes` | `AmountDataAvailable` | See [free space](#free-space) |
| `storage.totalDataAvailableBytes` | `TotalDataAvailable` | The larger free-space value |
| `storage.dataCapacityBytes`, `storage.reservedBytes`, `storage.restoreAvailableBytes` | `TotalDataCapacity`, `AmountDataReserved`, `AmountRestoreAvailable` | |
| `storage.systemCapacityBytes`, `storage.systemAvailableBytes` | `TotalSystemCapacity`, `TotalSystemAvailable` | |

Each section's `sourceKeys` names the key every field came from. A fact the device did not return is listed in the section's `notReturned` and left out; nothing is guessed. A key of the wrong type (a number where a boolean is expected, a real or a string where a byte count is, a level outside 0 to 100) refuses the answer with `transport-failed`. The disk-usage domain's `NANDInfo` (binary) and `CalculateDiskUsage` (a status word) are not passed on.

When the device refuses one domain, that section holds `unavailable` with the reason and lists every field in `notReturned`, and `status` is `partial`. When it refuses both, the command fails.

## Free space

The device returns two free-space values. On the iPhone 13 mini they were 91.5 GB (`AmountDataAvailable`) and 102.1 GB (`TotalDataAvailable`), 10.6 GB apart. `availableBytes` is `AmountDataAvailable`, the smaller and so the cautious reading, until a comparison with Settings says otherwise; `TotalDataAvailable` is reported beside it as `totalDataAvailableBytes`. Which of the two Settings › General › Storage counts as available has not been compared ([record](../verification/apps-and-logs.md#battery-and-storage-from-lockdown-values-on-the-phone-2026-11-28)).

## Limits

- On an iPhone it ran on the cable at 100 %; a level below 100 and the phone off its cable have not been read.
- An Apple TV is expected to answer the storage domain and to have no battery, and an Apple Watch is expected to need its link woken first (launch the probe in the same `batch`); neither is refused in code. [Status](../status.md) says where it has run.
- Whether a locked device answers has not been tried.
- The diagnostics relay's battery detail (maximum capacity, cycle count, temperature) is not read.
