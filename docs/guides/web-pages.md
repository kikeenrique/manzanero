# Web pages

`web pages` lists a booted simulator's applications with inspectable web content and their pages; `web read` reads a fixed set of facts from one page. Both only read:

```sh
manzanero web pages --simulator <UUID>
manzanero web read <bundle id | pid> [page] --simulator <UUID>
```

MCP has the same as `list_web_pages` (`device`, the simulator's UUID) and `read_web_page` (`device`, `application`, optional `page`). Both are observations: they take no input lease, send no input, do not touch quarantine, run while a handoff is pending, and are accepted as `batch` steps. `--dry-run` prints the plan, with the exact expressions `web read` would send, and contacts nothing. A physical device is refused before anything is contacted (exit 64): its route is not built (see [open decisions](#open-decisions)).

The command is one group with two subcommands, as `files` and `reports` are: `web pages` and `web read`.

## The route

The simulator's own `webinspectord`, the daemon Safari's Develop menu talks to, listens on a unix-domain socket on the Mac that the simulator's environment names (`RWI_LISTEN_SOCKET`, read with `xcrun simctl getenv <UUID> RWI_LISTEN_SOCKET`). The tool connects to it from its own code (`WebInspectorClient`): property lists behind a four-byte length, the messages and their order as the [research](../archive/web-inspection-research.md) recorded them. No private framework is loaded and no executable is run but `xcrun simctl`. The result's `route` is `webinspectord-simulator`.

- `web pages` introduces itself (`_rpc_reportIdentifier:`, `_rpc_getConnectedApplications:`), asks each listed application for its listing once (`_rpc_forwardGetListing:`) and closes the connection. It opens no session to a page.
- `web read` does the same for the one application named, then opens one session to the page (`_rpc_forwardSocketSetup:`), sends each fixed read as `Runtime.evaluate` by value inside `Target.sendMessageToTarget` (a page's session talks only `Target` at its top level), and closes the session (`_rpc_forwardDidClose:`) on every path: a refusal, a protocol error, a timeout, an interrupt.

Every awaited answer has a deadline of 5 s. The socket is read on a thread of its own, so neither the command service nor a pool thread waits on it; an interrupt (SIGINT, SIGTERM) or a cancelled MCP call is seen within 100 ms and still closes the session.

## `web pages`

```json
{
  "applicationCount": 3, "device": "<UUID>", "operation": "web-pages", "pageCount": 2, "platform": "simulator",
  "readOnly": true, "route": "webinspectord-simulator",
  "applications": [
    { "bundleIdentifier": "com.apple.fitcored", "name": "fitcored", "pid": 101, "pages": [] },
    { "bundleIdentifier": "com.apple.mobilesafari", "name": "Safari", "pid": 102,
      "pages": [ { "page": 1, "readable": true, "title": "", "type": "web-page", "url": "about:blank" } ] },
    { "bundleIdentifier": "com.lemambo.manzanero.probeapp", "name": "Probe", "pid": 103,
      "pages": [ { "page": 1, "readable": true, "title": "", "type": "web-page", "url": "about:blank" } ] }
  ]
}
```

Pages are numbered per application, so a page is named by application and number together. `type` is the daemon's type in short (`web-page`, `web`, `javascript`, `service-worker`, `automation`, `itml`, or the daemon's own word for any other); `readable` says whether `web read` reads it (web pages only). Applications without pages are listed too: system daemons, and an application's web content process (a bundle identifier such as `process-com.apple.WebKit.WebContent`). An application whose web view is not inspectable is not listed at all: the probe is listed only with `-ProbeWeb YES`, whose `WKWebView` sets `isInspectable`. An application that sends no listing before the deadline is kept with `listingAnswered: false` and a note.

## `web read`

```json
{
  "application": { "bundleIdentifier": "com.apple.mobilesafari", "name": "Safari", "pid": 102 },
  "page": { "page": 1, "readable": true, "title": "Inspector check", "type": "web-page", "url": "data:text/html,…" },
  "title": "Inspector check", "url": "data:text/html,…", "readyState": "complete",
  "text": "Web read check\n\nHello from a data page.\n\nCheck button", "textLength": 53,
  "textLimit": 16384, "textTruncated": false,
  "reads": ["title", "url", "readyState", "textLength", "text"],
  "device": "<UUID>", "operation": "web-read", "platform": "simulator", "readOnly": true, "route": "webinspectord-simulator"
}
```

The reads are constants of the tool (`WebReadCommand.reads`), each a pure read of the page's document, sent in this order:

| Field | Expression |
| --- | --- |
| `title` | `document.title` |
| `url` | `location.href` |
| `readyState` | `document.readyState` |
| `textLength` | `document.body ? document.body.innerText.length : 0` |
| `text` | `(document.body ? document.body.innerText : '').slice(0, 16384)` without a half surrogate pair at the cut |

`text` is the page's visible text as the browser renders it, cut at 16384 UTF-16 units; when it was cut, `textTruncated` is true and a note gives both lengths. `page` is the page as it was listed before the session.

The application is named by bundle identifier or pid, as `web pages` printed them; the page by its number, which may be left out when the application lists exactly one page. Nothing is guessed: an application that is not listed, a bundle identifier that two processes share (name the pid), an application with several pages and no number, a number that is not listed and a page that is not a web page are each refused before any session, with the list of what there is (`ambiguous-or-missing-target`, or `unsupported-operation` for the page type).

## Failures

| Situation | Code |
| --- | --- |
| A physical device | `usage`, exit 64, nothing contacted |
| The simulator not booted | `device-not-ready`, nothing sent; it is never booted |
| No socket named, or none answering at the path | `device-not-ready` |
| The daemon silent past the deadline | `timeout` |
| The daemon closing the connection | `transport-failed` |
| The application gone (`_rpc_applicationDisconnected:`), or the page gone from its listing or its target destroyed during the read | `precondition-changed`, nothing more read |
| A protocol error from the page or the `Target` wrapper | `transport-failed`, with the page's code and message |
| An exception thrown by a read | `transport-failed`, with its description |

Every failure says `inputSent: none`.

## What it adds to accessibility, and what it does not replace

Accessibility reads a page as the browser exposes it ([web content](direct-accessibility.md#web-content)) and stays the route for acting on it: `press`, `set-value`, `fill`, `scroll`, with their guards. `web read` adds what accessibility does not give: the page's title and whole address (Safari's address bar shows only "data:" for a `data:` page), its ready state, and its text in one string, read from the document rather than from the accessibility tree. It finds no element, gives no frames and acts on nothing.

## Not built

- **Evaluating a caller's script.** No operand, option, environment variable or MCP field carries a script, a selector for the page's document or an expression to a page. `Runtime.evaluate` would run any script with the page's rights (click, navigate, submit forms, read cookies and storage) outside every guard the tool keeps; whether it is wanted at all is the human owner's decision.
- **Acting on a page**: no navigation, click, document change, cookie or storage read.
- **A physical device.** On a device the daemon is the service `com.apple.webinspector.shim.remote`, which needs Web Inspector turned on in Settings and lists the person's own tabs ([research](../archive/web-inspection-research.md#a-physical-device-from-the-sources-only-untried)).
- JavaScript contexts (`javascript` pages) and service workers are listed and not read.

## Open decisions

The human owner's, from the research's questions: whether a caller's script may be evaluated at all, and in what form; whether selectors should ever resolve against the document; which pages a device stage should list, since a device's Safari holds its owner's own tabs (every inspectable page, or only the probe and pages the caller names); and whether the device stage is wanted, and on which device first. This stage took the cautious side of each: simulators only, fixed reads, every page listed.

## Rules for changing this

- **`web pages` and `web read` read a simulator's web pages through its own `webinspectord`** (`WebCommands.swift`, `WebInspectorClient.swift`, `docs/guides/web-pages.md`): the socket `simctl getenv <UUID> RWI_LISTEN_SOCKET` names, spoken by the project's own code (property lists behind a four-byte length; no private framework, so no `doctor` entry), read on a thread of its own with a deadline on every wait, and a page's session closed with `_rpc_forwardDidClose:` on every path.
- `web read` evaluates only the constant reads in `WebReadCommand.reads`, each a pure read of the document, inside `Target.sendMessageToTarget`.
- **No caller-supplied script, document selector or expression reaches a page** (no operand, option, environment variable or MCP field, and no navigation, click, DOM change, cookie or storage read) without the human owner's decision: do not add a read to that list that is not a pure read, nor build a way to pass one in.
- A page is named by application and number and never guessed; an ambiguous or missing one is refused with the list.
- A physical device is refused as a usage error before anything is contacted: the device route (`com.apple.webinspector.shim.remote`, Web Inspector on in Settings, a person's own tabs) is a stage of its own and waits for the human owner.
- Both are observations (`CommandService.observationOperations`), and `web read` is under the signal scope so an interrupt closes its session.
- `WebInspectorSimulatorProbeTests` is opt-in and takes a booted simulator: it lists inspectable pages and sends one read-only evaluation through the simulator's Web Inspector socket, research for a command that does not exist (`docs/archive/web-inspection-research.md`).
