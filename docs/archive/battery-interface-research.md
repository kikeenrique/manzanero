# Battery and storage: which interface to use

Research of 2026-11-28, from sources only: no device and no simulator was contacted. It answers the roadmap's question of which interface could give `battery` (level, charging state, free storage) after [Apple's `devicectl` was found to report none of it](../verification/apps-and-logs.md#what-apples-devicectl-reports-of-battery-and-storage-2026-11-27) except a device's storage capacity. Nothing here is built, and what a device answers is not known until the first experiment below.

## Recommendation

**Lockdown values through Apple's MobileDevice framework, over the Mac's own `remoted`.** It is the open sequence `ADCOpenAccessibilityShim` already runs, with one new call:

1. `remote_device_copy_device_with_uuid`, `AMDeviceCreateWithRemoteDeviceWithError`, `AMDeviceConnect`, `AMDeviceStartSession`.
2. `AMDeviceCopyValue(device, domain, NULL)` for each domain.
3. Stop the session and disconnect.

It opens no service-directory connection of the tool's own, so the device does not reset the connection `remoted` holds, the property the Apple TV's press through the Inspector's route relies on ([transport](../internals/transport.md#the-cost-of-this-route)).

| Fact | Domain | Keys |
| --- | --- | --- |
| Battery level, charging state | `com.apple.mobile.battery` | `BatteryCurrentCapacity` (percent), `BatteryIsCharging`, `FullyCharged`, `ExternalConnected`, `GasGaugeCapability`; `HasBattery` and `ExternalChargeCapable` are expected, with no source for them here |
| Free storage | `com.apple.disk_usage` | `TotalDiskCapacity`, `TotalDataCapacity`, `TotalDataAvailable`, `AmountDataAvailable`, `TotalSystemCapacity`, `AmountRestoreAvailable` |

It would reuse the function loader and the open and close sequence of `Sources/AppleDeviceBridge/AppleAccessibilityShim.m`, `StaleDeviceConnection.remoteIdentifier(in:device:)` for the identifier `remoted` knows the device by, and the plumbing of the observation commands.

**A second route, only if the first is refused on a device:** the remote lockdown service `com.apple.mobile.lockdown.remote.trusted`, spoken directly over the tool's own tunnel. Its framing is the log relay's (`OSTraceRelay`'s stream and its `RSDCheckin` exchange), its requests `{"Request":"QueryType"}` and then `{"Label":…,"Request":"GetValue","Domain":…}`, with no session and no TLS. The bridge's `ADCCopyRSDShimServicePort` accepts only names ending in `.shim.remote` and would need a variant for this one, which the device advertises the same way (`UsesRemoteXPC` false, `EncryptSocketData` false).

**An optional extra:** an `IORegistry` request with `EntryClass: IOPMPowerSource` on `com.apple.mobile.diagnostics_relay.shim.remote` would add maximum capacity, cycle count and temperature. It is not needed for the three facts.

## Alternatives, and why each loses

| Route | Why not |
| --- | --- |
| `devicectl` | Ruled out on 2026-11-27: the capacity only |
| CoreDevice's battery fields (`DeviceBatteryInfo`, `batteryLevel`, `charging`) | They belong to the status-bar override, the tool's `status-bar`: they write what the status bar shows and read nothing |
| CoreDevice `com.apple.coredevice.deviceinfo` with its MobileGestalt query | The socket can be had, but the service speaks CoreDevice's own undocumented envelope, the same keys through the diagnostics relay answer `MobileGestaltDeprecated` since iOS 17.4, and it gives no storage |
| The diagnostics relay's IORegistry alone | Battery but no storage, and the same service accepts `Restart`, `Shutdown` and `Sleep`, so a mistaken request has a destructive neighbour |
| AFC `GetDeviceInfo` | The media partition only, no battery, none on a watch, and it costs a directory connection |
| Classic lockdown through `usbmuxd` | `usbmuxd` lists neither an Apple TV nor a watch; the remote-device form covers the four families with the same calls |
| Third-party device tools | Not admissible at run time; read as references only |

## By device family

| Family | MobileDevice over `remoted` | Remote lockdown, direct |
| --- | --- | --- |
| iPhone, iPad | Expected | The tool's own tunnel, with Apple's tunnel as fallback at the cost of a directory connection |
| Apple TV | Expected: the open sequence ran there on 2026-11-20. The battery domain should be empty; storage is expected | The paired tunnel of the tool's own only |
| Apple Watch | Expected, not seen: the watch's directory is not recorded | Apple's tunnel only, at the cost of a directory connection, as its log relay works today |

## What is established, and from where

- Finder's device agent on the Mac (`AMPDevicesAgent`, in the AMPDevices private framework) imports `AMDeviceCopyValue` and holds the battery domain with the five keys above, the disk-usage domain with `TotalDiskCapacity`, `TotalDataAvailable` and `AmountDataAvailable`, and a log line for a failed read of the disk-usage domain.
- The MobileDevice framework's own binary holds `com.apple.disk_usage` with its capacity keys, and the strings `com.apple.mobile.lockdown.remote.trusted`, `RSDCheckin` and `com.apple.MDRemoteServiceSupport`: it reaches a remote device's lockdown through its helper. CoreDevice imports `AMDeviceCopyValueWithError` and `AMDeviceCreateWithRemoteDeviceWithError`.
- The remote-device open works from this tool, with no reset of the device's connection ([record](../verification/transport.md#the-accessibility-shim-opened-by-this-tool)).
- The device's directory lists `com.apple.mobile.lockdown.remote.trusted` and `com.apple.mobile.diagnostics_relay.shim.remote` as plain sockets ([device services](../internals/device-services.md)).
- The shape of the direct lockdown requests and of the IORegistry request is read from the reference projects listed in [dependencies](../internals/dependencies.md): pymobiledevice3 (`remote/remote_service_discovery.py`, `lockdown.py`, `services/diagnostics.py`) and idevice (`services/lockdown.rs`, `diagnostics_relay.rs`).

## What only a device can say

- Whether `AMDeviceCopyValue` on a remote device handle returns both domains on iOS 27, tvOS 27 and watchOS 27.
- The exact keys and their types, and which of `TotalDataAvailable` and `AmountDataAvailable` matches Settings › General › Storage.
- What an Apple TV returns for the battery domain, whether a locked device answers, and whether the read wakes an Apple TV's television.
- Whether the watch has the services, and whether its sleeping link needs the probe launched first.
- That `remoted` logs no refusal and no interruption for the device.

## Size, and the first experiment

The first route is about a day: one bridge function (the open sequence, `AMDeviceCopyValue`, the values out as property-list bytes) with its entry in `doctor`'s table, a decoder from the two dictionaries to a typed receipt, a command or fields in `details` with a `--dry-run` plan and an MCP mapping, and a refusal on a simulator. The decoder, the plan, the parser and the table's coverage can be tested without a device. The second route is about another day.

The first experiment is an opt-in test, like the checks that run only when a `MANZANERO_*` variable names a device, that runs the first route's sequence on the iPhone 13 mini and prints both domains, read-only: the level against Settings › Battery with the cable in and out, the storage against Settings › General › Storage, and `remoted`'s lines for that device read with `/usr/bin/log`. If the read is refused there, the same test through the direct lockdown service on the tool's own tunnel decides between the routes. The Apple TV 4K and the watch come after, the Apple TV with the human owner told first.

## For the human owner to decide

- Whether `battery` is a command of its own or fields in `details`.
- Whether to build only the first route, or the tool's-own-tunnel route too.
- Whether the extra battery detail from the diagnostics relay is wanted.
