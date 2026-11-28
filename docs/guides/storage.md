# Storage

`storage` reads a physical device's storage capacity and free space, and changes nothing:

```sh
manzanero storage --device <UDID>
```

MCP has the same as `read_storage`, with `device` only. It is an observation: it takes no input lease, sends no input, does not touch quarantine, runs while a handoff is pending for the device, and is accepted as a `batch` step. A simulator is refused before anything is contacted (exit 64): it has no lockdown values. `--dry-run` prints the plan and contacts nothing.

It shares its route with [`battery`](battery.md#where-the-values-come-from) and reads one domain, `com.apple.disk_usage`: Apple's MobileDevice framework over the Mac's own `remoted`, one session, the whole domain read (`AMDeviceCopyValue`), the session stopped and the device disconnected, with no service directory connection of the tool's own. `devicectl` reports a device's capacity, which `details` already carries, and not its free space ([record](../verification/apps-and-logs.md#what-apples-devicectl-reports-of-battery-and-storage-2026-11-27)). The result's `route` is `mobiledevice-lockdown`.

## The result

```json
{
  "device": "<UDID>", "operation": "storage", "readOnly": true, "route": "mobiledevice-lockdown", "status": "read",
  "storage": {
    "availableBytes": 91409526784, "dataCapacityBytes": 111398379520, "notReturned": [], "reservedBytes": 209715200,
    "restoreAvailableBytes": 100008353792, "systemAvailableBytes": 0, "systemCapacityBytes": 8389111808,
    "totalBytes": 128000000000, "totalDataAvailableBytes": 101985173504,
    "sourceKeys": { "availableBytes": "AmountDataAvailable", "totalBytes": "TotalDiskCapacity", "…": "…" }
  }
}
```

| Field | Lockdown key | Meaning |
| --- | --- | --- |
| `storage.totalBytes` | `TotalDiskCapacity` | The capacity `details` also reports |
| `storage.availableBytes` | `AmountDataAvailable` | See [free space](#free-space) |
| `storage.totalDataAvailableBytes` | `TotalDataAvailable` | The larger free-space value |
| `storage.dataCapacityBytes`, `storage.reservedBytes`, `storage.restoreAvailableBytes` | `TotalDataCapacity`, `AmountDataReserved`, `AmountRestoreAvailable` | |
| `storage.systemCapacityBytes`, `storage.systemAvailableBytes` | `TotalSystemCapacity`, `TotalSystemAvailable` | |

`sourceKeys` names the key every field came from. A value the device did not return is listed in `notReturned` and left out; nothing is guessed. A key of the wrong type (a real, a string or a boolean where a byte count is, or a negative count) refuses the answer with `transport-failed`. The domain's `NANDInfo` (binary) and `CalculateDiskUsage` (a status word) are not passed on.

A device that connects and starts a session but refuses the domain fails the command with `unsupported-operation`; a device `remoted` does not list as connected, or one that refuses the connection or the session, fails with `device-not-ready`. Nothing is read in either case and no input is sent.

## Free space

The device returns two free-space values. On the iPhone 13 mini they were 91.5 GB (`AmountDataAvailable`) and 102.1 GB (`TotalDataAvailable`), 10.6 GB apart. `availableBytes` is `AmountDataAvailable`, the smaller and so the cautious reading, until a comparison with Settings says otherwise; `TotalDataAvailable` is reported beside it as `totalDataAvailableBytes`. Which of the two Settings › General › Storage counts as available has not been compared ([record](../verification/apps-and-logs.md#battery-and-storage-from-lockdown-values-on-the-phone-2026-11-28)).

## Limits

- An Apple TV is expected to answer the domain, and an Apple Watch to need its link woken first (launch the probe in the same `batch`); neither is refused in code. [Status](../status.md) says where it has run.
- Whether a locked device answers has not been tried.
