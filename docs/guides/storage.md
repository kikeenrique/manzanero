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
    "amountDataAvailableBytes": 91439849472, "availableBytes": 102042112000, "dataCapacityBytes": 111460638720,
    "notReturned": [], "reservedBytes": 209715200, "restoreAvailableBytes": 100038676480,
    "systemAvailableBytes": 0, "systemCapacityBytes": 8389111808, "totalBytes": 128000000000,
    "sourceKeys": { "availableBytes": "TotalDataAvailable", "amountDataAvailableBytes": "AmountDataAvailable", "…": "…" }
  }
}
```

| Field | Lockdown key | Meaning |
| --- | --- | --- |
| `storage.totalBytes` | `TotalDiskCapacity` | The capacity `details` also reports |
| `storage.availableBytes` | `TotalDataAvailable` | The free space Settings › General › iPhone Storage shows as available; see [free space](#free-space) |
| `storage.amountDataAvailableBytes` | `AmountDataAvailable` | A smaller free-space value, not the one Settings shows |
| `storage.dataCapacityBytes`, `storage.reservedBytes`, `storage.restoreAvailableBytes` | `TotalDataCapacity`, `AmountDataReserved`, `AmountRestoreAvailable` | |
| `storage.systemCapacityBytes`, `storage.systemAvailableBytes` | `TotalSystemCapacity`, `TotalSystemAvailable` | |

`sourceKeys` names the key every field came from. A value the device did not return is listed in `notReturned` and left out; nothing is guessed. A key of the wrong type (a real, a string or a boolean where a byte count is, or a negative count) refuses the answer with `transport-failed`. The domain's `NANDInfo` (binary) and `CalculateDiskUsage` (a status word) are not passed on.

A device that connects and starts a session but refuses the domain fails the command with `unsupported-operation`; a device `remoted` does not list as connected, or one that refuses the connection or the session, fails with `device-not-ready`. Nothing is read in either case and no input is sent.

## Free space

The device returns two free-space values, about 10.6 GB apart on the iPhone 13 mini. `availableBytes` is `TotalDataAvailable`, the larger, because that is the one Settings shows: on the iPhone 13 mini Settings › General › iPhone Storage showed "Available: 101.82 GB" (decimal gigabytes) while `storage` read `TotalDataAvailable` 101.98 GB and `AmountDataAvailable` 91.39 GB in the same minute ([record](../verification/apps-and-logs.md#which-free-space-value-settings-shows-and-the-batterys-maximum-capacity-2026-11-28)). `AmountDataAvailable` is reported beside it as `amountDataAvailableBytes`; what Apple leaves out of it is not documented, and the tool does not say.

## Limits

- An iPad answered it over the network, while the Mac held a connection to it: send a `readiness` first there ([battery](battery.md#limits)).
- An Apple TV 4K answered the domain ([record](../verification/apps-and-logs.md#battery-storage-and-diagnostics-battery-on-the-apple-tv-4k-2026-11-28)). An Apple Watch answered it too, read in a `batch` right after a launch of an app, which wakes its link ([record](../verification/apple-watch.md#battery-storage-and-the-keyboard-the-watch-offers-2026-11-30)). [Status](../status.md) says where it has run.
- Whether a locked device answers has not been tried.

## Rules for changing this

- `storage` shares `battery`'s lockdown read and its rules, written once in [battery](battery.md#rules-for-changing-this): the read over the Mac's own `remoted`, off the tool's tunnel; no key or request whose form was not read from the framework's code; one domain per command (`storage` reads `com.apple.disk_usage` and nothing else, and storage is not put back into `battery`); missing keys in `notReturned`, never guessed; an observation and a `batch` step; a simulator refused as a usage error; a `readiness` first before reading a refusal over the network as a fault.
- A refused domain fails `storage` (`unsupported-operation`), and a failed connection fails it.
- `availableBytes` is `TotalDataAvailable`, the free space Settings › General › iPhone Storage shows, and the smaller `AmountDataAvailable` is `amountDataAvailableBytes`, a name that does not suggest the figure a person sees.
