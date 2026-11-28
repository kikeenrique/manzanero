import Foundation

/// `web pages` and `web read`: a booted simulator's inspectable web pages,
/// listed and read through the simulator's own `webinspectord`, the route
/// Safari's Develop menu uses (`WebInspectorClient`, docs/guides/web-pages.md).
///
/// Both only read. `web read` evaluates a fixed set of expressions, constants
/// of this file chosen by the tool; no operand, option, environment variable
/// or MCP field carries a caller's script, selector or expression to a page.
/// Evaluating a caller's script is not built: that is the human owner's
/// decision. A physical device is refused before anything is contacted.
enum WebInspectionRoute {
    static let route = "webinspectord-simulator"
    static let socketVariable = "RWI_LISTEN_SOCKET"

    /// The refusal of a physical device, before anything is contacted.
    static func requireSimulator(_ target: Target, command: String) throws -> String {
        guard target.platform == .simulator else {
            throw CommandFailure.usage("\(command) takes a booted simulator (--simulator <UUID>): the route to a physical device's Web Inspector is not built. Nothing was contacted.")
        }
        return try SimulatorDevice.requireUUID(target.identifier, operation: command)
    }

    /// How the commands reach the simulator; tests replace all of it.
    struct Environment: Sendable {
        var lookup: @Sendable (String) throws -> SimulatorDeviceInfo
        /// The simulator's `RWI_LISTEN_SOCKET`, read with `simctl getenv`.
        var socketPath: @Sendable (String) throws -> String = WebInspectionRoute.liveSocketPath
        var connect: @Sendable (String) throws -> WebInspectorSocket = { try WebInspectorSocket.connect(path: $0) }
        var configuration = WebInspectorClient.Configuration()
        var makeIdentifier: @Sendable () -> String = { UUID().uuidString }
    }

    static func liveSocketPath(_ uuid: String) throws -> String {
        String(decoding: try ToolRunner().run(["simctl", "getenv", uuid, socketVariable], timeout: 10), as: UTF8.self)
    }

    /// The booted simulator's socket path. An unbooted simulator is refused
    /// first, and is never booted.
    static func socketPath(_ device: String, command: String, environment: Environment) throws -> String {
        _ = try SimulatorDevice.requireBooted(device, operation: command, lookup: environment.lookup)
        let path: String
        do { path = try environment.socketPath(device).trimmingCharacters(in: .whitespacesAndNewlines) } catch {
            throw CommandFailure(.deviceNotReady, "The simulator's environment names no Web Inspector socket (\(socketVariable)): \(CommandFailure.classify(error).description) Nothing was sent.", inputSent: .none)
        }
        guard !path.isEmpty else {
            throw CommandFailure(.deviceNotReady, "The simulator's environment names no Web Inspector socket (\(socketVariable) is empty); nothing was sent.", inputSent: .none)
        }
        return path
    }

    /// The plan's description of the socket, with no path of this Mac in it.
    static func planSocket(_ device: String) -> [String: Any] {
        ["executable": "/usr/bin/xcrun", "arguments": ["simctl", "getenv", device, socketVariable],
         "then": "connect to that unix-domain socket, where the simulator's webinspectord listens"]
    }

    static func output(_ value: [String: Any]) throws -> CommandOutput {
        CommandOutput(data: try JSONSerialization.data(withJSONObject: value, options: [.prettyPrinted, .sortedKeys]))
    }
}

/// `web pages --simulator <UUID>`: the applications with inspectable web
/// content and their pages. Opens no session to a page.
struct WebPagesCommand: Sendable, Equatable {
    static let operation = "web-pages"
    static let command = "web pages"
    let device: String

    init(_ target: Target) throws {
        device = try WebInspectionRoute.requireSimulator(target, command: Self.command)
    }

    func plan() -> [String: Any] {
        ["operation": Self.operation, "platform": "simulator", "device": device, "route": WebInspectionRoute.route, "readOnly": true,
         "socket": WebInspectionRoute.planSocket(device),
         "messages": ["_rpc_reportIdentifier:", "_rpc_getConnectedApplications:", "_rpc_forwardGetListing: (once per application)"],
         "execution": "Check that the simulator is booted, read its Web Inspector socket from its environment, connect, introduce the client, read the application list and each application's listing of pages, and close the connection. No page session is opened, nothing is evaluated and no input is sent. Nothing is contacted by this dry run."]
    }

    /// The listing as read, for the result.
    struct Listing: Sendable {
        let applications: [WebApplication]
        let pages: [String: [WebPage]]
    }

    func execute(_ environment: WebInspectionRoute.Environment) async throws -> CommandOutput {
        let path = try WebInspectionRoute.socketPath(device, command: Self.command, environment: environment)
        let listing = try await WebInspection.onThread { cancelled in
            let socket = try environment.connect(path)
            defer { socket.close() }
            var client = WebInspectorClient(socket: socket, configuration: environment.configuration,
                                            makeIdentifier: environment.makeIdentifier, cancelled: cancelled)
            let applications = try client.listApplications()
            let pages = try client.listPages(of: applications.keys.sorted())
            return Listing(applications: Array(client.applications.values), pages: pages)
        }
        return try WebInspectionRoute.output(result(listing))
    }

    func result(_ listing: Listing) -> [String: Any] {
        let applications = listing.applications.sorted {
            ($0.bundleIdentifier ?? "", $0.pid ?? 0) < ($1.bundleIdentifier ?? "", $1.pid ?? 0)
        }
        var pageCount = 0
        let entries: [[String: Any]] = applications.map { application in
            var entry = application.json
            if let pages = listing.pages[application.identifier] {
                entry["pages"] = pages.map(\.json)
                pageCount += pages.count
            } else {
                entry["pages"] = [Any]()
                entry["listingAnswered"] = false
            }
            return entry
        }
        var receipt: [String: Any] = ["operation": Self.operation, "platform": "simulator", "device": device, "route": WebInspectionRoute.route,
                                      "readOnly": true, "applications": entries, "applicationCount": entries.count, "pageCount": pageCount]
        if entries.contains(where: { $0["listingAnswered"] != nil }) {
            receipt["note"] = "An application marked listingAnswered false did not send its listing in time; its pages are not known."
        }
        return receipt
    }
}

/// How `web read` names the application: by bundle identifier or by pid,
/// as `web pages` printed them.
enum WebApplicationSelector: Sendable, Equatable {
    case bundle(String)
    case pid(Int32)

    static let bundlePattern = "^[A-Za-z0-9][A-Za-z0-9._-]{0,254}$"

    init(_ operand: String) throws {
        if !operand.isEmpty, operand.allSatisfy(\.isASCII), operand.allSatisfy(\.isNumber) {
            guard let pid = Int32(operand), pid > 0 else { throw CommandFailure.usage("web read: the pid must be a positive number; got \(operand).") }
            self = .pid(pid)
        } else {
            guard operand.range(of: Self.bundlePattern, options: .regularExpression) != nil else {
                throw CommandFailure.usage("web read: name the application by its bundle identifier or its pid, as web pages prints them; got \(operand.prefix(80)).")
            }
            self = .bundle(operand)
        }
    }

    var operand: String {
        switch self {
        case .bundle(let bundle): bundle
        case .pid(let pid): String(pid)
        }
    }

    var json: [String: Any] {
        switch self {
        case .bundle(let bundle): ["bundleIdentifier": bundle]
        case .pid(let pid): ["pid": Int(pid)]
        }
    }

    /// Exactly one listed application, or a refusal that lists them.
    func resolve(in applications: [WebApplication]) throws -> WebApplication {
        let matches = applications.filter {
            switch self {
            case .bundle(let bundle): $0.bundleIdentifier == bundle
            case .pid(let pid): $0.pid == pid
            }
        }.sorted { ($0.pid ?? 0) < ($1.pid ?? 0) }
        if matches.count == 1 { return matches[0] }
        let listed = applications.sorted { ($0.bundleIdentifier ?? "") < ($1.bundleIdentifier ?? "") }.map(\.summary)
        if matches.isEmpty {
            let named = { switch self { case .bundle(let bundle): "bundle identifier \(bundle)"; case .pid(let pid): "pid \(pid)" } }()
            throw CommandFailure(.targetUnresolved, "No application with inspectable web content has \(named); listed: \(listed.isEmpty ? "none" : listed.joined(separator: ", ")). Nothing was read.", inputSent: .none)
        }
        throw CommandFailure(.targetUnresolved, "Several applications with inspectable web content have bundle identifier \(operand): \(matches.map(\.summary).joined(separator: ", ")). Name one by its pid; nothing was read.", inputSent: .none)
    }
}

/// `web read <app> [page] --simulator <UUID>`: one page's title, address,
/// ready state and visible text, through one inspector session.
struct WebReadCommand: Sendable, Equatable {
    static let operation = "web-read"
    static let command = "web read"
    /// The most characters of the page's text returned; the result says when
    /// the text was cut.
    static let textLimit = 16384

    /// The fixed reads, in the order sent: each a constant and a pure read
    /// of the page's document. Nothing a caller supplies is added to them.
    static let reads: [WebInspectorClient.Read] = [
        .init(name: "title", expression: "document.title"),
        .init(name: "url", expression: "location.href"),
        .init(name: "readyState", expression: "document.readyState"),
        .init(name: "textLength", expression: "document.body ? document.body.innerText.length : 0"),
        // At most textLimit UTF-16 units, without a half surrogate pair at the cut.
        .init(name: "text", expression: "(document.body ? document.body.innerText : '').slice(0, \(textLimit)).replace(/[\\uD800-\\uDBFF]$/, '')"),
    ]

    let device: String
    let application: WebApplicationSelector
    let page: Int?

    init(_ target: Target, application: String, page: String?) throws {
        device = try WebInspectionRoute.requireSimulator(target, command: Self.command)
        self.application = try WebApplicationSelector(application)
        if let page {
            guard let number = Int(page), number >= 0, String(number) == page else {
                throw CommandFailure.usage("web read: the page is the number web pages prints for it; got \(page.prefix(40)).")
            }
            self.page = number
        } else {
            self.page = nil
        }
    }

    func plan() -> [String: Any] {
        ["operation": Self.operation, "platform": "simulator", "device": device, "route": WebInspectionRoute.route, "readOnly": true,
         "application": application.json, "page": page.map { $0 as Any } ?? "the application's only page",
         "socket": WebInspectionRoute.planSocket(device),
         "reads": Self.reads.map { ["name": $0.name, "expression": $0.expression] }, "textLimit": Self.textLimit,
         "messages": ["_rpc_reportIdentifier:", "_rpc_getConnectedApplications:", "_rpc_forwardGetListing: (the named application)",
                      "_rpc_forwardSocketSetup:", "_rpc_forwardSocketData: Target.sendMessageToTarget around Runtime.evaluate, once per read",
                      "_rpc_forwardDidClose:"],
         "execution": "Check that the simulator is booted, read its Web Inspector socket from its environment, connect, find the one application named and the one page named (or its only page; several or none are refused with the list), open one session to the page, evaluate each fixed read by value, and close the session and the connection on every path. No caller's script is evaluated and no input is sent. Nothing is contacted by this dry run."]
    }

    /// What the reads returned, checked for type.
    struct Reading: Sendable, Equatable {
        let title: String
        let url: String
        let readyState: String
        let textLength: Int
        let text: String

        init(_ values: [String: Any]) throws {
            func string(_ name: String) throws -> String {
                guard let value = values[name] as? String else {
                    throw CommandFailure(.transportFailed, "The page's answer to the \(name) read is not text.", inputSent: .none)
                }
                return value
            }
            title = try string("title")
            url = try string("url")
            readyState = try string("readyState")
            text = try string("text")
            // A JSON boolean decodes as an NSNumber too; `is Bool` also
            // matches the number 0, so the type is told by Core Foundation.
            guard let length = values["textLength"] as? NSNumber, CFGetTypeID(length) != CFBooleanGetTypeID() else {
                throw CommandFailure(.transportFailed, "The page's answer to the textLength read is not a number.", inputSent: .none)
            }
            textLength = length.intValue
        }
    }

    struct Outcome: Sendable {
        let application: WebApplication
        let page: WebPage
        let reading: Reading
    }

    /// The page named, or the application's only page; any other case is
    /// refused with the application's pages listed.
    func choosePage(_ pages: [WebPage], of application: WebApplication) throws -> WebPage {
        let listed = pages.isEmpty ? "it lists no pages" : "its pages: " + pages.map(\.summary).joined(separator: ", ")
        let chosen: WebPage
        if let page {
            guard let match = pages.first(where: { $0.id == page }) else {
                throw CommandFailure(.targetUnresolved, "Page \(page) is not listed for \(application.summary); \(listed). Nothing was read.", inputSent: .none)
            }
            chosen = match
        } else {
            guard pages.count == 1 else {
                throw CommandFailure(.targetUnresolved, pages.isEmpty
                    ? "\(application.summary) lists no pages; nothing was read."
                    : "\(application.summary) has \(pages.count) pages; name one: \(pages.map(\.summary).joined(separator: ", ")). Nothing was read.",
                    inputSent: .none)
            }
            chosen = pages[0]
        }
        guard chosen.readable else {
            throw CommandFailure.unsupported("Page \(chosen.id) of \(application.summary) is of type \(chosen.type); web read reads web pages only. Nothing was read.")
        }
        return chosen
    }

    func execute(_ environment: WebInspectionRoute.Environment) async throws -> CommandOutput {
        let path = try WebInspectionRoute.socketPath(device, command: Self.command, environment: environment)
        let command = self
        let outcome = try await WebInspection.onThread { cancelled in
            let socket = try environment.connect(path)
            defer { socket.close() }
            var client = WebInspectorClient(socket: socket, configuration: environment.configuration,
                                            makeIdentifier: environment.makeIdentifier, cancelled: cancelled)
            let application = try command.application.resolve(in: Array(try client.listApplications().values))
            let pages = try client.listPages(of: [application.identifier])
            guard let listed = pages[application.identifier] else {
                throw CommandFailure(.preconditionChanged, "The application \(application.summary) went away before its pages were listed; nothing was read.", inputSent: .none)
            }
            let page = try command.choosePage(listed, of: application)
            let values = try client.read(application: application, page: page, reads: Self.reads)
            return Outcome(application: application, page: page, reading: try Reading(values))
        }
        return try WebInspectionRoute.output(result(outcome))
    }

    func result(_ outcome: Outcome) -> [String: Any] {
        let reading = outcome.reading
        let truncated = reading.textLength > reading.text.utf16.count
        var receipt: [String: Any] = [
            "operation": Self.operation, "platform": "simulator", "device": device, "route": WebInspectionRoute.route, "readOnly": true,
            "application": outcome.application.json, "page": outcome.page.json,
            "title": reading.title, "url": reading.url, "readyState": reading.readyState,
            "text": reading.text, "textLength": reading.textLength, "textLimit": Self.textLimit, "textTruncated": truncated,
            "reads": Self.reads.map(\.name),
        ]
        if truncated {
            receipt["note"] = "The page's visible text was cut to its first \(reading.text.utf16.count) of \(reading.textLength) UTF-16 units (textLimit \(Self.textLimit))."
        }
        return receipt
    }
}
