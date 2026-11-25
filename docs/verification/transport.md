# Verification: tunnels, pairing and the accessibility routes

What was observed about the ways to a device's services: Apple's tunnel, the tool's own tunnel and pairing, and the Inspector's shim. Part of the [verification record](readme.md).

## Asking CoreDeviceService for the accessibility socket

Late on 2026-11-18, the Apple TV 4K (tvOS 27.2), macOS 27.2.1, Xcode 27.2, with a scratch test (removed afterwards) that sends `com.apple.coredevice.action.createservicesocket` to `com.apple.CoreDevice.CoreDeviceService`, the request the input path already uses, with a chosen `featureIdentifier` and `serviceName`. The connection was healthy throughout and `remoted` logged no `Device connection interrupted` during any of it.

The device's details list, among its capabilities, `com.apple.dt.servicesocket.create`, `com.apple.dt.serviceconnection.create`, `com.apple.coredevice.feature.servicexpcpeerconnection`, `com.apple.coredevice.feature.voiceover` and `com.apple.coredevice.feature.viewdevicescreen`.

| `serviceName` | `featureIdentifier` | Answer |
| --- | --- | --- |
| `com.apple.accessibility.axAuditDaemon.remoteAXService` | none; `com.apple.dt.servicesocket.create`; `com.apple.dt.serviceconnection.create`; `com.apple.coredevice.feature.voiceover` | Each: CoreDevice error 4000, "A connection to this device could not be established", underlying POSIX 83 |
| the same four, while the test held a tunnel assertion | | The same |
| `com.apple.accessibility.axAuditDaemon.remoteserver.shim.remote` (`UsesRemoteXPC: false`) | none; `com.apple.dt.servicesocket.create` | 4000 / 83 |
| `com.apple.os_trace_relay.shim.remote` | none | 4000 / 83 |
| `com.apple.coredevice.hid.indigo` | none | A file descriptor, with five feature identifiers |
| none | `com.apple.coredevice.feature.remote.hid.button` | A file descriptor |
| `com.apple.coredevice.openstdiosocket` | none | A file descriptor |
| `com.apple.coredevice.deviceinfo` | none | A file descriptor |

For each refusal `CoreDeviceService` logged `[createservicesocket] remote_service_connect_socket failed for '<service>' (errno=83)`, one to two milliseconds after `Invoking action (type=CreateServiceSocketActionImplementation …)`, and `remoted` had answered `device_get_service: Returning service` for the name. In `remotectl dumpstate` the services that opened carry a `Features` property (empty for `openstdiosocket`) and the ones that did not carry only `UsesRemoteXPC`, `EncryptSocketData` and a version. Every descriptor was closed at once; nothing was sent on any of them.

**Why, read from Apple's code and from the device.** `remote_service_connect_socket`, in the RemoteServiceDiscovery library (read in Hopper), sends `remoted` a connect request and returns error 83 for any reply whose `result` is not `OK`: the decision is `remoted`'s. For each refusal above `remoted` had logged `service_handler: Client lacks privilege to interact with service with name <service> (client="pid/…")`, the client being `CoreDeviceService`. The test behind that message, read in `/usr/libexec/remoted` (disassembled with `otool`), takes the entitlement name the service carries and allows the client when:

- the name is `None-AppleInternal`; or
- the name is `AppleInternal` and the Mac is an Apple-internal build (`os_variant_has_internal_content`); or
- the client holds `com.apple.private.network.intcoproc.restricted`; or
- the client holds the entitlement of that name.

`com.apple.private.RemoteServiceDiscovery.device-admin`, which `CoreDeviceService` and `remotectl` hold, passes the other test, the one for finding a service, and is not part of this one: that is why both were given the service and then could not connect. The name comes from the device: `remoted` reads `EntitlementOverride` and `Entitlement` from each entry of the device's service directory. In the directory the Apple TV sent this project's own handshake:

| Service | `Entitlement` |
| --- | --- |
| `com.apple.accessibility.axAuditDaemon.remoteAXService` | `AppleInternal` |
| `com.apple.accessibility.axAuditDaemon.remoteserver.shim.remote` | `com.apple.mobile.lockdown.remote.trusted` |
| `com.apple.os_trace_relay.shim.remote` | `com.apple.mobile.lockdown.remote.trusted` |
| `com.apple.coredevice.hid.indigo` | `com.apple.private.CoreDevice.hid`, which `CoreDeviceService` is signed with |

So on a customer Mac no process can reach `remoteAXService` through `remoted`, Apple's own included; the shims need an entitlement only Apple's lockdown clients hold. The device does not enforce any of it: it answers this project's direct connection to the same port. The scratch print that read the directory was removed.

Not shown: any other action of `CoreDeviceService`; the same on the phone; how Apple's Accessibility Inspector reaches a device (the `remoteserver` shim is the likely way).

## One directory connection per tunnel

Just before midnight on 2026-11-18, the Apple TV 4K (tvOS 27.2), macOS 27.2.1, Xcode 27.2, with the tvOS probe in front and the build that remembers the accessibility port per tunnel.

| Run | `serviceDirectory` in the step results | `Device connection interrupted` in `remoted`'s log for the run | Outcome |
| --- | --- | --- | --- |
| One `batch` of 8 accessibility steps (`wait`, `tree`, `press`, `wait --until value`, `scroll`, `press`, `tree`, `wait --until value`) | `opened` once, `reused-port` seven times | 1 | `completed`; the waits saw `select:b` and then `select:a` in the probe |
| One `batch` of 30 accessibility steps (five rounds of `tree`, two presses each followed by a wait for the probe's value, and a `scroll`), 97 seconds | `opened` once, `reused-port` 29 times | 1 | `completedSteps: 30`, `failedStep: null` |

`remotectl dumpstate` read `connected (connectable)` before and after both. Earlier the same night each accessibility command had been followed by one interruption, and the connection went stale about 25 commands after a restart.

**Across processes.** Shortly after midnight, with the port also saved in `~/Library/Application Support/manzanero/service-ports.json` (86 bytes, mode 600), each command below its own CLI process:

| Run | `serviceDirectory` | Interruptions | Outcome |
| --- | --- | --- | --- |
| Three `tree` commands two seconds apart | `opened`, then `reused-saved-port` twice | 1 | Each answered |
| Ten commands with the Home Screen in front, begun ten seconds after the run above | `opened` for the first (the tunnel had been replaced, so the saved entry did not match), `reused-saved-port` for the rest | 1 | The waits timed out and the presses found no match, correctly: the probe was not in front |
| Ten commands with the probe launched, begun on the same tunnel: `wait`, `press` on Button C, `wait --until value` for `select:c`, `scroll`, `press` on Button A, `tree`, a wait for `select:a`, `press --label Twin --index 2`, a wait for `select:twin-2`, `tree` | `reused-saved-port` for all ten | 0 | Every press `accepted`, the scroll verified, every wait met its value |

Not shown: an MCP session, which shares the process in the same way; a reused port after its tunnel was replaced inside one process; an entry refused for its age; the refusal of a command on a connection that is already stale, which is unit-tested only.

## A tunnel of the tool's own, tried again

In the first hours of 2026-11-19, macOS 27.2.1, Xcode 27.2. The retired bridge was exported from git history (`Backends/IDevice` as it stood before the commit that removed it), built unchanged with its pinned Rust toolchain, and run by hand as an experiment; it is not part of the tool and nothing of it was restored. Its route: ask Apple's `usbmuxd` for the device, start the device's CoreDevice proxy service with the trust the Mac already has, run a software tunnel over that, and read the service directory on that tunnel.

| Device | Command | Result | `Device connection interrupted` in `remoted`'s log |
| --- | --- | --- | --- |
| Apple TV 4K (network only) | `tree` | Refused before any contact: "Device not available through usbmuxd" | 0 |
| iPhone 13 mini (iOS 27.2.1), locked | `tree` | "CoreDevice proxy: unknown error `PasswordProtected` returned from device" | 0 |
| iPhone 13 mini, unlocked by the human owner (`handoff --until unlocked` answered `observed`) | `tree`, three times, six seconds apart | Each exited 0 with a tree of 78,943 bytes: the Home Screen's labels ("Wi-Fi", "Mapas", "Watch" among them) | 0 |
| The same phone, the current route, as a control | `tree` | 242 nodes, `serviceDirectory: opened` | 1 |

No pairing prompt appeared on the phone at any point. `remotectl dumpstate` listed every connection as `connected (connectable)` before and after.

So on a tunnel of its own the tool does not disturb `remoted`, and for a device the Mac reaches through `usbmuxd` it needs no pairing of its own. For a device it does not reach that way, the Apple TV here, the old bridge's only other route was its own Wi-Fi pairing with a PIN shown on the device, which was not run.

**The same tunnel service through Apple's own framework.** A scratch test (removed afterwards) loaded `/System/Library/PrivateFrameworks/MobileDevice.framework` and called it directly, with no third-party code:

| Step | Result |
| --- | --- |
| `AMDCreateDeviceList` | Five entries: the phone twice, with interface type 2 (network) and type 1 (cable), and three other network entries, not identified |
| `AMDeviceConnect` on the phone's network entry | `0xe8000065`; nothing further was tried on it |
| `AMDeviceConnect` on the cable entry | 0 |
| `AMDeviceIsPaired`, `AMDeviceValidatePairing`, `AMDeviceStartSession` | 1, 0, 0 |
| `AMDeviceSecureStartService` for `com.apple.internal.devicecompute.CoreDeviceProxy` | 0, with a service connection |
| The tunnel greeting sent on it (`CDTunnel`, a two-byte length, `{"type":"clientHandshakeRequest","mtu":1280}`) | 54 bytes sent; the reply began `CDTunnel` and carried `type: serverHandshakeResponse` with `clientParameters` (mtu 1280), `serverAddress`, `serverRSDPort` (55210) and `flags` |

The phone was unlocked, showed no prompt, and `remoted` logged no interruption. The connection was closed after the reply; no packet was exchanged on the tunnel.

**Without the cable.** The human owner then unplugged the phone; `devicectl` listed it as `connected`.

| Route | Result | Interruptions of `remoted` |
| --- | --- | --- |
| The retired bridge, `tree`, twice | Each exited 0 with a tree of 40,922 bytes | 0 |
| Apple's framework: `AMDCreateDeviceList` gave the phone one entry, interface type 2; `AMDeviceConnect` | `0xe8000065` | 0 |
| Apple's framework again, with the devices taken from `AMDeviceNotificationSubscribe` after three seconds of run loop (four attached, the phone among them, type 2) | `AMDeviceConnect`: `0xe8000065` again | 0 |

So over the network the retired bridge reaches the phone and Apple's framework, as called here, does not: it lists the device and fails to connect. Why was found that afternoon: the framework connects to a network device directly, which macOS's Local Network privacy refuses, while the bridge's library went through `usbmuxd` ([record](#the-tools-own-tunnel-without-the-cable)).

So over the cable Apple's framework finds the device, uses the Mac's existing trust and starts the tunnel service. What it does not do is carry the tunnel: after the greeting the service exchanges raw IPv6 packets, and turning those into connections is still to be supplied.

Not shown: an accessibility action, input or a long session on that route; anything sent through the tunnel opened with Apple's framework; which devices the three other network entries are; the Apple TV with its own pairing; how the route behaves while the phone locks again.

## The tool's own tunnel, built in

On the morning of 2026-11-19, the iPhone 13 mini (iOS 27.2.1) on its cable and unlocked, macOS 27.2.1, Xcode 27.2, with the tunnel as built into the tool: Apple's MobileDevice framework to open it, lwIP to carry it, a loopback relay, and the existing directory and accessibility code.

**Before the cable was in**, `mise run test:device-tunnel` failed as it should: "The device is not connected by cable; a tunnel of the tool's own needs the cable. Nothing was contacted."

**The opt-in check**, with the cable in:

| Run | Result | `Device connection interrupted` in `remoted`'s log |
| --- | --- | --- |
| Open the tunnel, relay to the device's directory port, read the directory with `RSDDirectoryConnection` | Passed in 0.33 s: MTU 1280, the accessibility service found | 0 |
| The same, then a second relay to the accessibility port and one tree of the app in front | Passed in 6.6 s: 244 nodes, 78,574 bytes | 0 |

**The accessibility commands**, with `MANZANERO_OWN_TUNNEL=1` and the probe app in front, each its own CLI process:

| Command | Result | Seconds |
| --- | --- | --- |
| `wait --until visible --id probe.text.field` | `condition-met`, `serviceDirectory: own-tunnel` | 2 |
| `tree` | 13 nodes, `own-tunnel` | 4 |
| `set-value --id probe.text.field tunel-propio` | `acknowledged`, `own-tunnel` | 4 |
| `press --id probe.touch.reset` | `accepted`, `own-tunnel` | 4 |
| `tree` | 16 nodes, `own-tunnel` | 4 |
| `wait --until visible --id probe.touch.summary` | `condition-met`, `own-tunnel` | 4 |

`remoted` logged no interruption during the seven commands, and every connection read `connected (connectable)` afterwards. A tree read through the tunnel and one read through the current route, one after the other, agreed: 16 nodes, the text field's value `tunel-propio`, and the probe's own record of it (`"text":"tunel-propio"`, `"edits":1`). A seventh command, a wait for the probe's value to equal the bare text, timed out on both counts correctly: that element's value is a JSON record, not the text.

**The fallback.** Later the same morning the phone was off its cable again. With the opt-in still set, `wait`, two `scroll` commands, `detect-layout --id probe.text.field` (`detected`) and `handoff … --until visible` (`observed`) all ran, on the route over Apple's tunnel (`serviceDirectory: reused-saved-port`). Nothing in their results said why the tunnel had not been used, so a reason was added: a `tree` then answered `ownTunnelUnavailable: "The device is not connected by cable; a tunnel of the tool's own needs the cable. Nothing was contacted."` beside `serviceDirectory: reused-saved-port`. `doctor` listed the new `device-tunnel` entry with nothing missing.

**With the cable back in**, the opt-in set and the probe app in front:

| Command | Result |
| --- | --- |
| `wait --until visible --id probe.text.field` | `condition-met`, `serviceDirectory: own-tunnel` |
| `scroll --id probe.touch.summary` | `nativeResult: false` (already in view), `postcondition-verified`, `own-tunnel` |
| `tree` | `own-tunnel` |
| `detect-layout --id probe.text.field`, twice | `detected` both times; its result does not carry `serviceDirectory`, so the route is known only from the code path it shares |
| `handoff "…" 20 --until visible --id probe.touch.summary`, twice | `observed` both times; the same remark |
| One `batch` of 30 accessibility steps (five rounds of `tree`, `set-value`, `wait`, `press`, `scroll`, `wait`), 89 seconds | `completedSteps: 30`, `failedStep: null`, `serviceDirectory: own-tunnel` in all thirty: one tunnel kept by the process for the whole batch |

`remoted` logged no interruption during any of it, and no connection was stale afterwards. About three seconds a step is what the same commands take on the other route; the time is in the `devicectl` queries each command makes, not in the tunnel.

Not shown: an MCP session; `detect-layout` and `handoff` reporting which route they used; a long run; a device that locks during a command; why a command takes about four seconds; another device.

## The tool's own tunnel without the cable

On the afternoon of 2026-11-19, the iPhone 13 mini (iOS 27.2.1) off its cable, on the same network, display on and no passcode required (`transportType: localNetwork` in `devicectl`), macOS 27.2.1, Xcode 27.2. Only trees and the service directory were read; no input was sent.

**Why Apple's framework failed there.** A scratch program, since removed, asked `usbmuxd` and the framework about the phone's network entry:

| Step | Result |
| --- | --- |
| `usbmuxd`'s own `Connect` to the entry's lockdown port (62078) | `Result 0`: `usbmuxd` relays to a network device |
| `AMDeviceConnect` on the framework's entry (interface type 2) | `0xe8000065` within a hundredth of a second |
| The process's log at that moment | `connect() failed: 65.` and "Could not connect to lockdown port (62078) … `kAMDMuxConnectError`" |
| The kernel's log at that moment | `tcp drop outgoing … process: swift-frontend … reason: NECP`, then `UserEventAgent`: "Got local network blocked notification … bundle_id: (null)" and "LocalNetwork: did not find bundle ID" |

So the framework connects to a network device directly, macOS's Local Network privacy drops that connection, and there is no application for a grant to be given to. In the framework's code (`otool`), `_connect_to_port` calls `USBMuxConnectByPort` for a device whose link was read as USB and `connect()` otherwise, and `AMDeviceCreateFromProperties` reads the link from the entry's `ConnectionType`.

**Through `usbmuxd` instead.** A device object made with `AMDeviceCreateFromProperties` from the network entry's `DeviceID` and serial number, with `ConnectionType` given as `USB`, connected (`AMDeviceConnect` 0), validated the pairing, started a session and the tunnel service, and received the service's greeting with its `serverRSDPort`. No prompt appeared on the phone.

**Built into the tool**, with `MANZANERO_OWN_TUNNEL=1`:

| Run | Result | `Device connection interrupted` in `remoted`'s log |
| --- | --- | --- |
| `tree`, six separate processes | Each exited 0 with `serviceDirectory: own-tunnel` and `ownTunnelLink: network`; about 10 s each | 0 |
| `mise run test:device-tunnel`: the directory, then one tree | Passed in 10.1 s | 0 |
| One `batch` of ten `tree` steps, 86 s | Every step exit 0, `own-tunnel` and `network` in all ten: one tunnel for the whole batch | 0 |
| `tree` without the opt-in, for comparison | 8.0 s | not counted |

Opening the tunnel took about 1.4 s of each command (eight relayed connections through `usbmuxd` for the session and the service); the rest is the tree itself, which took as long on the other route with that screen in front.

**The cable again, with the same build.** The human owner plugged the phone in (`transportType: wired`). `tree` and `mise run test:device-tunnel` (6.6 s) answered on the tunnel with `ownTunnelLink: cable`. Then, with the probe app launched and each command its own process: `wait --until visible --id probe.text.field` (`condition-met`), `set-value --id probe.text.field cable-otra-vez` (`acknowledged`), `press --id probe.touch.reset` (`accepted`), `scroll --id probe.touch.summary` (`postcondition-verified`), `detect-layout --id probe.text.field` (`detected`) and `tree`, every one that reports its route saying `own-tunnel` and `cable`. `remoted` logged no interruption.

**Actions without the cable.** The human owner unplugged the phone again (`transportType: localNetwork`), the probe app still in front, each command its own process:

| Command | Result |
| --- | --- |
| `wait --until visible --id probe.text.field`, the first command after the unplugging | Exit 1 after 0.88 s: "Accessibility socket closed or reached EOF. AX wait stage=start, polls=0". A failure carries no `serviceDirectory`, so which route it ran on is not known |
| `set-value --id probe.text.field sin-cable` | `acknowledged`, `own-tunnel`, `network` |
| `press --id probe.touch.reset` | `accepted`, `own-tunnel`, `network` |
| `scroll --id probe.touch.summary` | `postcondition-verified`, `own-tunnel`, `network` |
| `detect-layout --id probe.text.field` | `detected` |
| `handoff "…" 20 --until visible --id probe.touch.summary` | `observed` |
| `tree` | 9 labels, the field's value `sin-cable`, `own-tunnel`, `network` |
| The same `wait`, twelve more times | `condition-met`, `network`, all twelve |

`remoted` logged no interruption during the twenty commands. The one failure was not reproduced and its cause is not known; it was the first command after the link changed.

**A failure now names its route**, since that one could not be placed: the message of a failed accessibility command carries `Route: serviceDirectory=…`, with `ownTunnelLink` on the tunnel and the reason when the tunnel was asked for and not used. With that build and the phone still off its cable, four rounds of `wait`, `set-value`, `press`, `scroll` and `tree`, twenty separate processes, all exited 0 with `own-tunnel` and `network`, the last tree showing the last value set; `remoted` logged no interruption. No command failed, so the new sentence was not seen on a live failure.

**The default.** On the human owner's word the tunnel then became the default. With the phone still off its cable and no variable set, `tree` and `wait` answered `own-tunnel` and `network`; with `MANZANERO_OWN_TUNNEL=0`, `tree` answered `serviceDirectory: reused-saved-port` with no tunnel field.

**Changes of link.** With the default build, `wait --until visible --id probe.text.field` ran in a loop, each its own process, one every three to six seconds, while the human owner pulled the cable and put it back four times:

| Moment | Result |
| --- | --- |
| The cable plugged in, before the loop | The first four commands (`wait`, `tree`, `press`, `wait`) answered on the tunnel with `ownTunnelLink: cable` |
| Each of the four unpluggings | Exactly one command failed, the one in flight: "Accessibility socket deadline exceeded" after 6 to 8.5 s, with "No input was sent" and the new sentence `Route: serviceDirectory=own-tunnel, ownTunnelLink=cable.` |
| The command after each failure | `condition-met` on the tunnel with `ownTunnelLink: network` |
| Each of the four pluggings | No failure; the next command, some seconds later, answered with `ownTunnelLink: cable` |

So a tunnel on the cable ends when the cable is pulled, and the command that was using it fails once and is not retried; the next one opens a tunnel over the network. A tunnel over the network is not disturbed by the cable arriving. The failed `wait` of the earlier run fits this, as the command straight after an unplugging, though it failed sooner. `remoted` logged no interruption, only its own handshake with the phone at each plugging.

**One more attempt for `tree` and the waits.** Built after that run, on the human owner's word: such a command whose own tunnel ends under it runs once more on a new connection and reports the first failure in `retriedAfter`. A first loop of 60 rounds of `wait` and `tree` with that build ran entirely on the cable, 120 results of 120 on the tunnel with no failure and no interruption of `remoted`; the cable was not pulled during it, so no retry happened.

A second loop, stopped after 93 commands, ran while the human owner pulled the cable and put it back several times:

| What | Count |
| --- | --- |
| Commands that failed | 0 of 93 |
| Results on the cable, and over the network | 84 and 9 |
| Results with `retriedAfter` | 3: a `tree` at 17:10:21 and at 17:10:55, a `wait` at 17:11:22, each answering `ownTunnelLink: network` and quoting its first attempt, "Accessibility socket deadline exceeded … Route: serviceDirectory=own-tunnel, ownTunnelLink=cable" |
| `Device connection interrupted` in `remoted`'s log | 1, at 17:11:51 on its `coredevice` connection, with "Handshake complete" two seconds later and nothing stale afterwards |

So a `tree` or a `wait` in flight when the cable is pulled now answers, over the network, where it failed four times of four before. The one interruption came at a fourth change of link, during a `wait` that took thirteen seconds and answered on the cable without a retry; every command around it was on the tool's own tunnel, and the eight earlier changes of link of that afternoon logged none. Whether the change of link or the tool caused it is not known.

**An MCP session.** After the human owner reconnected the server in the host, so that it ran this build, with the phone on its cable and the probe app in front: `wait_for_element`, `set_element_value` (`sesion-mcp`, `valueMatches: true`), `press_element`, `scroll_to_element`, a `wait_for_element` for that value, and one `run_batch` of six steps (`wait`, `set-value`, `press`, `scroll`, `wait` for the new value, `tree` of 16 nodes). All eleven results said `serviceDirectory: own-tunnel` and `ownTunnelLink: cable`, the batch completed 6 of 6, and `remoted` logged no interruption. The server is one process, so these ran on the tunnel it keeps between calls.

**The route in `detect-layout` and `handoff`, and the archive.** Both commands now carry the route fields of the accessibility requests they make. On the phone on its cable, `detect-layout --id probe.text.field` answered `detected` with `route: {serviceDirectory: own-tunnel, ownTunnelLink: cable}`, and `handoff "…" 20 --until visible --id probe.touch.summary` answered `observed` with the same under `observation.route`. `mise run package` and `mise run test:package` passed with lwIP as a dependency: the archive holds `ThirdParty/lwip-LICENSE.txt`.

Not shown: an MCP session over the network or across a change of link; what caused that interruption; an Apple TV, or any device `usbmuxd` does not list, since the default changed; an action, not a `wait`, in flight when the cable is pulled; a tunnel kept by one process (a `batch`, an MCP session) across a change of link; an MCP session; a phone that leaves the network during a command; whether the phone's "connect over the network" setting must be on for `usbmuxd` to list it; the cable pulled while a tunnel is open; another device. The Apple TV is still out of reach: `usbmuxd` does not list it.

## Accessibility Inspector on the Apple TV

Late on 2026-11-19 the human owner opened Xcode 27.2's Accessibility Inspector while the Mac's log was captured for device connections in every process; this tool sent the Apple TV nothing. A first capture, of the Inspector's own process only, showed no device connection: the work is done by two helpers, `axAuditService` inside the Inspector and MobileDevice's `MDRemoteServiceSupport`. What the human owner saw and browsed in the Inspector was not reported.

| Time | From `remoted`'s log, for the Apple TV 4K (`AppleTV14,1`, tvOS 27.2) |
| --- | --- |
| 23:44:51 | `MDRemoteServiceSupport` browses the devices `remoted` knows and lists this one's 81 services, three times |
| 23:44:54 | "Fetching service `com.apple.accessibility.axAuditDaemon.remoteserver.shim.remote` … (client pid of `MDRemoteServiceSupport`)", then "Returning service", "Accepting service connection" and "Got CONNECT command" |
| The whole session, to 23:46:19 | No "Connection reset by peer" and no interruption of that device's connection. Two other connections, made at 23:45:03 and 23:45:50, were ended at 23:46:16 with "Peer connection canceled", when the Inspector quit |

So Apple's Inspector reaches the device's accessibility daemon through `remoted`, by the shim of its older service name, asked for by MobileDevice's helper, which holds the entitlement the shims name (`com.apple.mobile.lockdown.remote.trusted`). It opens no service directory connection of its own, and the device did not reset the Mac's. This tool asks for another service of the same daemon, `…axAuditDaemon.remoteAXService`, which `remoted` refuses it, and therefore reads the directory itself, which is what makes the device reset `remoted`.

Not shown: whether this process can get the same connection by calling the MobileDevice framework (`AMDeviceCreateWithRemoteDevice` and a service start are exported; nothing was tried); whether the service behind the shim speaks what this tool's accessibility code speaks (the log names `com.apple.accessibility.axAuditDaemon.protocolVersion` over DTX, which is the family this tool uses); what the Inspector showed.

## The accessibility shim, opened by this tool

In the first hour of 2026-11-20, the Apple TV 4K (tvOS 27.2) over the network with the tvOS probe in front, macOS 27.2.1, Xcode 27.2, on the human owner's word. Read-only: no element was acted on.

| Step | Result |
| --- | --- |
| `remote_device_copy_device_with_uuid` for the device's identifier in `remoted`, then `AMDeviceCreateWithRemoteDeviceWithError`, `AMDeviceConnect`, `AMDeviceStartSession` | All succeeded from this process |
| `AMDeviceSecureStartService` for `com.apple.accessibility.axAuditDaemon.remoteserver` | Success and a service connection. `remoted` logged "Returning service `…remoteserver.shim.remote`" for this process's MobileDevice helper, with no "lacks privilege" |
| The connection's first bytes | `79 5b 3d 1f`, a DTX header: the daemon speaks first, and its socket is a plain stream that the tool's accessibility transport takes as it is |
| The tool's tree code on that stream | Stopped at once. The daemon calls `hostApiVersion` where the tool expected `hostAPIVersion` (now both are accepted), and refuses the tool's own requests: "Unable to invoke -[XADAuditServer deviceAPIVersion]" and the same for `clientNeedsAccessibility:` |
| Read-only requests in that daemon's own words | `deviceApiVersion` answered 26; `deviceAccessibilitySettings` answered a dictionary; `deviceCapabilities` answered 43 request names |
| `remoted`'s log over the six runs | No interruption, no reset, and no stale connection afterwards |

So the route is open to this tool: no service directory connection of its own, no pairing of its own, and no reset of the Mac's connection. What answers on it is the audit server Apple's Accessibility Inspector talks to (`XADAuditServer`), not the service this tool's trees are read from, so nothing the tool has can be pointed at it unchanged. Its capabilities include `deviceRunningApplications`, `deviceFetchElementAtNormalizedDeviceCoordinate:`, `deviceFetchSpecialElement:`, `deviceElement:valueForAttribute:`, `deviceElement:valueForParameterizedAttribute:withObject:`, `deviceElement:performAction:withValue:`, `deviceElement:setValue:attribute:`, `deviceInspectorMoveWithOptions:` and `deviceCaptureScreenshot`: enough, by their names, to read elements and act on them, one request an element.

Kept from the experiment: `ADCOpenAccessibilityShim` in the bridge, `AccessibilityShim`, `doctor`'s `accessibility-shim` entry, and two opt-in checks (`MANZANERO_SHIM_SELECTORS=<UDID>` or `MANZANERO_SHIM_DEVICE=<UDID>` with `swift test --filter AccessibilityShim`). No command uses them.

Not shown: any element read through it; what an element looks like on the wire; how fast a tree built one request an element would be; an iPhone.

## An element read through the shim

On 2026-11-20, the Apple TV 4K (tvOS 27.2) with the tvOS probe in front, on the human owner's word. Requests in the audit server's own words, through `AccessibilityShim`.

| Request | Answer |
| --- | --- |
| `deviceCurrentState` | 0 |
| `deviceRunningApplications` | An empty array |
| `deviceInspectorSupportedEventTypes` | 2 |
| `deviceFetchSpecialElement:` with 0 | A dictionary: `ObjectType: AXAuditElement_v1`, and under `Value` a `PlatformElementValue_v1` of 20 bytes |
| `deviceFetchSpecialElement:` with 1 | The same shape with `AccessibilityIdentifier_v1: probe.tv.col.12`: an element of the probe, by its identifier |
| `deviceFetchElementAtNormalizedDeviceCoordinate:` with a point archived as an `NSValue` | An empty acknowledgement: not the form it wants |
| `deviceElement:valueForAttribute:` with that element as received and the attribute's name as a plain string (`_AXIOSMACLabel`, a constant read from Apple's AccessibilityAudit framework on the Mac) | **The connection closed, and the Apple TV's `axauditd` left a crash report: `EXC_CRASH`, `SIGABRT`.** It happened twice, because the check ran a second time before the cause was understood |

After each crash the daemon was running again within seconds: a `tree` on the other route read 112 nodes, and the shim answered its version and an element again. No connection went stale.

So elements can be fetched, and they carry the identifier the tool's selectors use. Reading an attribute needs the argument in a form that was guessed wrong, and a wrong guess aborts a system daemon on the device. The request has been taken out of the opt-in check. The attribute names the framework exports are `_AXIOSMACLabel`, `_AXIOSMACValue`, `_AXIOSMACTraits`, `_AXIOSMACHint`, `_AXClassName`, `_AXHumanReadableDescription`, `_AXAncestorChain`, `_AXSiblingElements` and `_AXHierarchyElementsAttribute`; how one is wrapped for the wire has to be read from that framework's code (its classes `AXAuditElement` and `AXAuditElementAttribute`) before another request is sent.

**The form, read from Apple's own encoder.** The AccessibilityAudit framework loads on the Mac, and its `AXAuditObjectTransportManager` was asked there, with nothing sent to a device, how it writes an attribute: a dictionary `ObjectType: AXAuditElementAttribute_v1` whose `Value` holds `AttributeNameValue_v1` and six flags, each wrapped as `{ObjectType: passthrough, Value: …}`. An element and a point are written the same way (`AXAuditElement_v1`, `AXAuditPoint_v1`). No disassembler was needed.

With the attribute in that form, on the same Apple TV, each new request run once and the daemon's last crash report read after it:

| Request | Answer |
| --- | --- |
| `deviceElement:valueForAttribute:` for `_AXClassName` on the probe's element | `SwiftUI.AccessibilityNode` |
| The same for `_AXHumanReadableDescription` | `Col 12 Button` |
| The same for `_AXHumanReadableRoleDescription` | `Button` |
| The same for `_AXIOSMACLabel`, `_AXIOSMACValue`, `_AXIOSMACTraits` | Empty: those names answer nothing on tvOS |
| The same for `_AXHierarchyElementsAttribute` on special element 0 | An `AXAuditNode_v1`: the element, two descriptions and `IsIgnoredValue_v1` |
| `deviceFetchElementAtNormalizedDeviceCoordinate:` with the typed point dictionary | An error, not a crash: "-[__NSDictionaryI CGPointValue]: unrecognized selector". It takes a plain point value |
| The same with a plain point value, at three points | Empty each time |
| Seven requests on one connection | Half a second |

No request in that form crashed the daemon: its last crash report stayed the one of 00:03:05 UTC. `deviceFetchSpecialElement:` with 1 answered the probe's element while the probe was in front and nothing while the Apple TV slept, where every attribute came back empty too; a sleeping device explains one run of empty answers.

So attributes are readable through the shim, quickly, in a form that is now known and not guessed. Not shown here, and run later the same day ([record](#the-inspectors-cursor-the-whole-hierarchy-and-a-press-through-the-shim)): the names that answer a label, a value and the children on tvOS, a way from one element to the whole screen, and an action. Still not shown: why no element is found at a point.

## A pairing of the tool's own, and the Apple TV on the tool's tunnel

Still 2026-11-20, the Apple TV 4K (tvOS 27.2) on the network, macOS 27.2.1, Xcode 27.2, on the human owner's word to try the pairing. Nothing but the pairing conversation and accessibility commands was sent.

| Run | Result |
| --- | --- |
| `dns-sd -B _remotepairing._tcp` | Six devices, each resolving to its host name on port 49152, the Apple TV 4K among them. `_remotepairing-manual-pairing._tcp` advertised by nobody |
| A plain TCP connection to the Apple TV's port 49152, at its network name and at its address in Apple's tunnel | Both connect |
| The handshake and a pair-verify with a new identity, to port 49152 over Apple's tunnel address | The handshake is answered; pair-verify is refused, as it should be for an unknown host |
| Pair-setup's first message on that same connection, twice, the second time with Settings › Remotes and Devices › Remote App and Devices open on the television | The device ends the connection both times; nothing appears on the television |
| `dns-sd` again with that screen open | `_remotepairing-manual-pairing._tcp`, one instance named as the device is, on another port, with the device's name and model in its TXT record. That port also answers on the address in Apple's tunnel |
| Pair-setup to that port | The television shows "Authenticate. Your authentication code is:" and six digits. With the code, the device's SRP proof matched, it took the host's record and returned its own identifier and a 32-byte key |
| Pair-verify with that identity on a new connection to the same port, then the request for a listener | Verify accepted, the device's signature valid against the key it gave; the listener refused: "Unsupported operation: Tunnel listener creator not set" |
| The same on port 49152 | Verify accepted, signature valid, a listener port given |
| `tree`, with the pairing stored | `serviceDirectory: own-tunnel`, `ownTunnelLink: paired`, 114 nodes: TLS with the pre-shared key through the Network framework, the greeting, the tool's network stack and the service directory read on the tool's own tunnel |
| In `batch`es on that tunnel: `tree`, `scroll --search 30` to row 20, `wait --until value`, `set-value`, `press --id probe.tv.row.20 --index 1` | All `own-tunnel` and `paired`; the probe showed `Text: paired` and `Last: select:row-20`. A press of a row inside a list no longer needs Apple's tunnel |
| The Mac's `remoted` log for the Apple TV's own entry, the whole day, and `remotectl dumpstate` | No "Device connection interrupted" and no new handshake for that device, during these runs or before them; `connected`. The log has such lines every half minute for other devices on the network, so it has to be read for the one device. The first reading of it was worthless: `log` is a builtin of the shell the commands ran in, the call failed with its error hidden, and "0 lines" was taken for an answer; this row is from `/usr/bin/log` |
| `pair`, then `pair --forget`, then `pair --pin-file` with the pairing screen closed, then `tree` | `already-paired`; `forgotten`; refused with the hint to open the pairing screen, nothing changed; the tree back on Apple's tunnel (`reused-saved-port`), saying the framework does not list the device |
| `pair --pin-file` with the pairing screen open, the code read from a screenshot and written to the file | `paired`; the next `tree` `own-tunnel` and `paired` |
| Two swipes on the Home Screen, `--travel 0.9 --seconds 0.5`, up then right | The name under the icon in focus changed each time: a swipe works outside the probe |
| `remote sleep` with the Home Screen in front | `asleep`, `pressed: lock, power-off` |

Three runs failed for reasons of their own, and say nothing against the route: a `scroll` to a row the list had not loaded (it needs `--search`), a batch run while the Apple TV showed its screen saver, and a `wait` written with a wrong option.

The device now lists the host `manzanero` twice, once for each pairing made; the first one's identity was deleted from the Mac by `--forget`.

Not shown: the comparison that would prove the gain on the same day, a directory read on Apple's tunnel with its interruption in the log beside one on the tool's tunnel without (the day's commands on Apple's tunnel all reused a saved port and read no directory); a phone paired this way; the tunnel after the Apple TV restarts or after days; two processes pairing at once; a long session on the paired tunnel; the device unpaired from its own settings while the Mac keeps the identity (pair-verify should then be refused and the command fall back to Apple's tunnel).

## The Inspector's cursor, the whole hierarchy and a press through the shim

On 2026-11-20, the Apple TV 4K (tvOS 27.2) over the network with the tvOS probe in front, macOS 27.2.1, Xcode 27.2, on the human owner's word. It was asleep; one `remote home` woke it. Every request was first read from Apple's own client, the Inspector's device manager (`XDMDeviceTransportBased` in `AccessibilityAuditDeviceManager.framework`, read with `otool`), and the tvOS simulator runtime's copy of `axauditd` gave the attribute names. After each new request the device's crash reports were listed: none for `axauditd` in the whole session. Nothing made the Mac's connection go stale.

How Apple's client writes each request: `deviceInspectorMoveWithOptions:` takes a dictionary `direction`, `includeContainers`, `allowNonAX` written by the framework's encoder (each value wrapped as `passthrough`); `deviceInspectorFocusOnElement:` and `deviceInspectorPreviewOnElement:` an encoded element; `deviceInspectorSetMonitoredEventType:`, `deviceInspectorShowVisuals:`, `deviceInspectorShowIgnoredElements:` and `deviceFetchSpecialElement:` a plain number; `deviceFetchElementAtNormalizedDeviceCoordinate:` a plain point value; `deviceElement:valueForAttribute:` the encoded element and attribute; `deviceElement:performAction:withValue:` the encoded element, the encoded attribute and a null; `deviceElement:setValue:attribute:` the encoded element, value and attribute. Directions, from the reference project: 3 previous, 4 next, 5 first, 6 last.

| Step | Result |
| --- | --- |
| One move (direction 4) with nothing sent before it | No answer in four seconds |
| The same after `deviceSetAppMonitoringEnabled:` true and `deviceInspectorSetMonitoredEventType:` 0 | The device sent `hostInspectorCurrentElementChanged:` with a focus object: the element (`probe.tv.button.a` by its identifier), the caption "Button A, Button", and four sections naming the attributes it has: `Label`, `Value`, `Header`, `TraitsHumanReadable`, `Identifier`; the action `AXAction-2010` (Activate); `ElementClassName`, `ElementMemoryAddress`, `ElementViewControllerClassName`; `_AXHierarchyElementsAttribute` |
| Each listed attribute asked for, given back as the device wrote it, on three elements in turn | `Label` "Button B", `Identifier` `probe.tv.button.b`, `TraitsHumanReadable` "Button", the class `SwiftUI.AccessibilityNode`; `Value` and `Header` empty. Three moves and 27 reads in 1.6 seconds |
| `_AXHierarchyElementsAttribute` on the element under the cursor | The whole hierarchy in one answer, about 14 KB in a tenth of a second: 20 nodes (22 another time), each with its element, a description ("Button B Button"), a role and, for 11 of them, the identifier. It stops at the two lists: the table and the scroll view are leaves, and no row or column is in it. The tool's own `tree` reads 112 nodes on this screen |
| The same four attributes on an element taken from that hierarchy, not under the cursor | Empty, all four: values are answered for the cursor's element only, as the reference project notes say |
| `deviceFetchSpecialElement:` 0 and 1 | 0 an element with no identifier; 1 `probe.tv.col.12` each time, whatever had the focus |
| The cursor moved until it met an element again, 83 moves | Once: every element, 82 of them, in 7.2 seconds, with all 40 rows and 30 columns of the two lists, and both lists were left scrolled to their ends. In every other run, nine of them, two after the probe was terminated and launched again (it came back with its lists still at their ends): 12 elements in about a second, the lists skipped. What made the one run enter the lists was looked for (the hierarchy request and the special elements were sent again before a walk) and not found |
| The focus on screen, on screenshots before and after every run | Unmoved, on Button B. The cursor is not the focus: it also stayed where it was between one connection and the next |
| The cursor moved to `probe.tv.button.a`, then `deviceElement:performAction:withValue:` with the Activate attribute as listed and a null | An acknowledgement. The probe showed "Last: select:a", its count went from 3 to 4, and the focus stayed on Button B |
| What the probe's text field lists | The same attributes as a button, none of them settable |

So, for the decision this was run for:

- **Works on this route, with no reset:** a press of an element found by the cursor, by identifier or label, without moving the focus; the labels, identifiers and traits of the elements the cursor reaches; the hierarchy's outline in one request.
- **Does not:** a tree like the tool's own. Values are read one element at a time and only under the cursor; the hierarchy has no label, value, frame or focus mark and stops at lists; no request seen gives a frame or says which element has the focus.
- **Not dependable:** the cursor's reach into lists, and when it does go in it scrolls them, so reading the screen changes it.
- **`set-value`:** the field offers nothing settable; no way seen.

Not shown: why one walk entered the lists; `deviceInspectorFocusOnElement:` to put the cursor on an element from the hierarchy without walking; ignored elements and the autodrill setting; a press of a row inside a list; any screen other than the probe's; an iPhone.
