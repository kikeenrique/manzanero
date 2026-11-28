# Web view inspection: the Web Inspector's route

Research of 2026-11-28, first stage, on a simulator only (`manzanero-research-phone`, iPhone 17, iOS 27.2, Xcode 27.2). It answers whether this project's own code can reach a simulator's `webinspectord`, list the applications with inspectable web content and their pages, and get one answer from the WebKit inspector protocol. It can: both were obtained, for Safari and for the probe's own `WKWebView`. Nothing here is built. What was run and seen is in [the record](../verification/simulators.md#the-web-inspectors-route-on-a-simulator-2026-11-28); the experiment is the opt-in test `WebInspectorSimulatorProbeTests` ([development tasks](../contributing/development-tasks.md)).

Today the tool reads a web page as an accessibility tree ([web content](../guides/direct-accessibility.md#web-content)). The Web Inspector's route is the one Safari's Develop menu uses, and it sees the page's own document: its title, its address, and anything a script can read.

## Sources

The message names and fields to try first were read from [pymobiledevice3](https://github.com/doronz88/pymobiledevice3) at the revision pinned in [dependencies](../internals/dependencies.md), read-only, nothing run or copied:

- `pymobiledevice3/services/webinspector.py`: the selectors and their keys (`_rpc_reportIdentifier:`, `_rpc_getConnectedApplications:`, `_rpc_forwardGetListing:`, `_rpc_forwardSocketSetup:` with `WIRSenderKey` and `WIRMessageDataTypeChunkSupportedKey`, `_rpc_forwardSocketData:` with `WIRSocketDataKey` as bytes, `_rpc_forwardDidClose:`), the answers (`_rpc_reportCurrentState:`, `_rpc_reportConnectedApplicationList:`, `_rpc_reportConnectedDriverList:`, `_rpc_applicationSentListing:`, `_rpc_applicationSentData:`, `_rpc_applicationConnected:`, `_rpc_applicationUpdated:`, `_rpc_applicationDisconnected:`), the page types (`WIRTypeWebPage`, `WIRTypeWeb`, `WIRTypeJavaScript`, `WIRTypeAutomation`, `WIRTypeServiceWorker` and others), `WIRConnectionIdentifierKey` added to every message, and everything said below about a physical device.
- `pymobiledevice3/services/web_protocol/inspector_session.py`: a page's session announces `Target.targetCreated`, and commands go inside `Target.sendMessageToTarget` and come back in `Target.dispatchMessageFromTarget`.
- `pymobiledevice3/services/web_protocol/session_protocol.py`: the JSON message shape (`id`, `method`, `params`).

The simulator's socket (`RWI_LISTEN_SOCKET`) and the framing were not in those files; both were read from the simulator and confirmed by the daemon answering.

## The route on a simulator

1. `xcrun simctl getenv <UUID> RWI_LISTEN_SOCKET` names a unix-domain socket on the Mac, of the shape `/private/var/tmp/com.apple.launchd.<random>/com.apple.webinspectord_sim.socket`, readable and writable by everyone. The simulator's `webinspectord` listens on it.
2. `connect` is accepted at once: no handshake, no TLS, no entitlement, no setting to turn on.
3. Each message, both ways, is a binary property list behind its length as four big-endian bytes: a dictionary with `__selector` (a string) and `__argument` (a dictionary).
4. The client chooses a connection identifier (a UUID) and puts it as `WIRConnectionIdentifierKey` in every message.

The conversation as sent and answered, in order:

| # | Client sends | Daemon answers |
| --- | --- | --- |
| 1 | `_rpc_reportIdentifier:` {`WIRConnectionIdentifierKey`} | `_rpc_reportCurrentState:` {`WIRAutomationAvailabilityKey`: `WIRAutomationAvailabilityAvailable`}, `_rpc_reportConnectedApplicationList:`, `_rpc_reportConnectedDriverList:` {`WIRDriverDictionaryKey`: {}} |
| 2 | `_rpc_getConnectedApplications:` {} | `_rpc_reportConnectedApplicationList:` {`WIRApplicationDictionaryKey`: {`PID:<pid>`: {`WIRApplicationIdentifierKey`, `WIRApplicationBundleIdentifierKey`, `WIRApplicationNameKey`, `WIRIsApplicationActiveKey`, `WIRIsApplicationProxyKey`, `WIRIsApplicationReadyKey`, `WIRAutomationAvailabilityKey`, `WIRApplicationIconKey` (PNG)}}} |
| 3 | `_rpc_forwardGetListing:` {`WIRApplicationIdentifierKey`: `PID:<pid>`}, once per application | `_rpc_applicationSentListing:` {`WIRApplicationIdentifierKey`, `WIRListingKey`: {`<n>`: {`WIRPageIdentifierKey`: n, `WIRTypeKey`, `WIRTitleKey`, `WIRURLKey`, `WIRHostApplicationIdentifierKey`, `WIROverrideNameKey`}}} |
| 4 | `_rpc_forwardSocketSetup:` {`WIRApplicationIdentifierKey`, `WIRPageIdentifierKey`, `WIRSenderKey`: a session UUID, `WIRMessageDataTypeChunkSupportedKey`: 0} | `_rpc_applicationSentData:` {`WIRApplicationIdentifierKey`, `WIRDestinationKey`: the session, `WIRMessageDataTypeKey`: `WIRMessageDataTypeFull`, `WIRMessageDataKey`: data, JSON `{"method":"Target.targetCreated","params":{"targetInfo":{"targetId":"page-7","type":"page"}}}`} |
| 5 | `_rpc_forwardSocketData:` {`WIRApplicationIdentifierKey`, `WIRPageIdentifierKey`, `WIRSenderKey`, `WIRSocketDataKey`: data, JSON `{"id":1,"method":"Target.sendMessageToTarget","params":{"targetId":"page-7","message":"{\"id\":1,\"method\":\"Runtime.evaluate\",\"params\":{\"expression\":…,\"returnByValue\":true}}"}}`} | `_rpc_applicationSentData:` with `{"result":{},"id":1}` (the wrapper's acknowledgement), then with `{"method":"Target.dispatchMessageFromTarget","params":{"targetId":"page-7","message":"{\"result\":{\"result\":{\"type\":\"string\",\"value\":…},\"wasThrown\":false},\"id\":1}"}}` |
| 6 | `_rpc_forwardDidClose:` {`WIRApplicationIdentifierKey`, `WIRPageIdentifierKey`, `WIRSenderKey`} | Nothing |

The application list came twice, after step 1 and after step 2, so step 2 may be redundant; the listings came twice too, because the test asked once per list. Pages are numbered per application, so a page is named by application and number together.

## What was listed

- **The probe with `-ProbeWeb YES`.** Its `WKWebView` already sets `isInspectable` (`Fixtures/ProbeApp/App/ProbeWebViewController.swift`), so the probe was not changed. Listed as `com.lemambo.manzanero.probeapp` with one `WIRTypeWebPage`: empty title and `about:blank`, because the page is loaded from a string with no base URL. Its web content process was listed beside it as an application named `process-com.apple.WebKit.WebContent`, with no pages. Without `-ProbeWeb` the probe was not listed at all.
- **Safari.** One tab, one page. On an unloaded tab: `about:blank`. With a `data:` page typed into the address bar: title "Inspector check" and the whole `data:` address, which the address bar shortened to "data:".
- **A system daemon** (`com.apple.fitcored`) was listed with no pages throughout.

## The protocol answer

`Runtime.evaluate` of `[document.title, location.href, document.querySelector('button')?.textContent ?? ''].join(' | ')` with `returnByValue`, wrapped in `Target.sendMessageToTarget`:

- the probe: `" | about:blank | Top button"`;
- Safari's `data:` page: `"Inspector check | data:text/html,… | Check button"`.

## What failed

- **The evaluation without the `Target` wrapper.** Sent straight to the page's session, it was refused with `{"error":{"code":-32601,"message":"'Runtime' domain was not found"}}`. A page's session talks only `Target` at its top level; the page's own domains are behind `Target.sendMessageToTarget` and the `targetId` of `Target.targetCreated`. pymobiledevice3 sends JSContext targets (`WIRTypeJavaScript`) unwrapped, which was not tried here.
- **Opening a `data:` page from the Mac.** `simctl openurl`, and so `open-url`, refuse `data:` (LSApplicationWorkspaceErrorDomain error 115), as on 2026-11-21; the page was typed into Safari's address bar.
- Nothing failed on the daemon's side. Its log in the simulator (`xcrun simctl spawn <UUID> log show --predicate 'process == "webinspectord"'`) said only, per connection, `Simulator: Received Client Connection`, `Received Pending Client Connection: <_RWIRelayClientTCPConnection: …>` and `Finalized Client Connection`.

No gate between sessions was seen: two sessions to the same page about six seconds apart were both answered.

## A physical device, from the sources only (untried)

Everything in this section comes from `pymobiledevice3/services/webinspector.py`; nothing was sent to a device.

- The daemon is the lockdown service `com.apple.webinspector`, and over the newer service directory the shim `com.apple.webinspector.shim.remote`. pymobiledevice3 reads and writes the same `__selector`/`__argument` property lists on it, through its service connection's length-prefixed property-list framing, over the service's TLS.
- Web Inspector must be on in the device's Settings (Safari › Advanced › Web Inspector). When it is off the daemon refuses the session by closing the connection, and posts the notification `com.apple.webinspectord.disabled`, which pymobiledevice3 watches through the notification proxy service to tell that case apart.
- The daemon also refuses a new session for about ten seconds after the previous one started, and while the device is still booting, in the same way; pymobiledevice3 retries for 20 s before calling Web Inspector disabled.
- The source does not say which apps a device lists. On the simulator an app's `WKWebView` was listed when it set `isInspectable`, and the probe was not listed without its web view; whether a device lists anything more or less is for the device stage.

For this tool, the natural route on a device is the one `ADCOpenAccessibilityShim` already uses for the accessibility shim: Apple's MobileDevice framework, the Mac's existing trust, and the shim service started over the Mac's `remoted`, which hands the tool a connection without a service-directory connection of its own. Whether `remoted` gives that shim to a client without a special entitlement is the first question of the device stage.

## A proposal

Two read-mostly commands, one shared route:

- **`web pages`** (`--simulator <UUID>` first, `--device <UDID>` in a later stage): the applications with inspectable web content and their pages, each with application (bundle identifier, name, pid), page number, type, title and URL. Reads only; no session is opened. On a simulator it is the steps 1 to 3 above.
- **`web eval <expression> --app <bundle id> [--page <n>]`**: one session, one `Runtime.evaluate` with `returnByValue`, the session closed (`_rpc_forwardDidClose:`), the value or the exception returned as JSON. A narrower first form would be `web read --app … [--page …]`, which evaluates only fixed read-only expressions (title, URL, the document's text, an element's value by CSS selector).

Size on a simulator: a small Swift module for the socket and framing (about 150 lines, the test's `InspectorLink` grown up), a client for the messages (about 200), the two command types with dry-run plans, MCP tools and tests against a scripted socket: about two days. The device route is a separate stage of unknown size, decided by whether the shim opens through `remoted`.

How it fits the tool's rules: on a simulator the socket belongs to Apple's own daemon and is spoken to by the project's own code, with no executable run but `xcrun simctl getenv` (already allowed by `DeviceExecutablePolicy`); it needs no private framework, so nothing enters `doctor`'s private-interface table on that platform. On a device it would go through Apple's MobileDevice framework from the bridge, like the accessibility shim. No third-party code is involved.

## Questions for the human owner

1. **Is evaluating script in a page wanted at all?** `Runtime.evaluate` runs any script the caller writes, with the page's rights: it can click, navigate, submit forms, read cookies and storage. The tool's guards (selectors, hit tests, leases, quarantine) do not apply to it. The choices: no evaluation (listing only); fixed read-only reads (`web read`); or free evaluation behind an explicit flag, with a statement in its help that it can change the page.
2. **Where does it sit beside accessibility?** Accessibility stays the route for acting on a page; the inspector would be for reading what accessibility cannot (the address, the document's text, a field's real value). Should selectors ever resolve against the DOM, or never?
3. **Which pages may it touch?** A device's Safari shows the person's own tabs. Should `web pages` list only the probe and pages the caller names, or every inspectable page, given the privacy rules on the iPad, the iPhone 17 Pro Max and the iPhone Duo?
4. **Is the device stage wanted, and on which device first?** It needs Web Inspector turned on in Settings, which is the human owner's step on the device.
5. **Should the opt-in test stay** as the record of the route, or go once a command exists?
