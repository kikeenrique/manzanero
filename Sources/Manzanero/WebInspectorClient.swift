import Darwin
import Foundation

/// The WebKit remote inspector's wire on a simulator: the simulator's own
/// `webinspectord` listens on a unix-domain socket on the Mac
/// (`RWI_LISTEN_SOCKET` in the simulator's environment), and every message,
/// both ways, is a binary property list behind its length as four big-endian
/// bytes: a dictionary with `__selector` and `__argument`
/// (docs/archive/web-inspection-research.md, docs/guides/web-pages.md).
enum WebInspectorFraming {
    /// A message's length comes from the wire; nothing longer is accepted.
    static let maximumMessageBytes = 8 * 1024 * 1024

    static func encode(selector: String, argument: [String: Any]) throws -> Data {
        let body = try PropertyListSerialization.data(fromPropertyList: ["__selector": selector, "__argument": argument],
                                                      format: .binary, options: 0)
        guard body.count <= maximumMessageBytes else {
            throw CommandFailure(.internal, "A Web Inspector message of \(body.count) bytes is longer than the \(maximumMessageBytes) the tool sends.", inputSent: .none)
        }
        var length = UInt32(body.count).bigEndian
        return Data(bytes: &length, count: 4) + body
    }

    /// One received message: its selector and its argument.
    struct Message: @unchecked Sendable {
        let selector: String
        let argument: [String: Any]
    }

    /// Bytes as they arrive, messages as they complete.
    struct Decoder {
        private var buffer = Data()

        /// Bytes received but not yet part of a whole message.
        var pending: Int { buffer.count }

        mutating func append(_ data: Data) { buffer.append(data) }

        /// The next whole message, or nil when it has not all arrived.
        mutating func next() throws -> Message? {
            guard buffer.count >= 4 else { return nil }
            let length = buffer.prefix(4).reduce(0) { $0 << 8 | Int($1) }
            guard (1...WebInspectorFraming.maximumMessageBytes).contains(length) else {
                throw CommandFailure(.transportFailed, "webinspectord sent a message length of \(length) bytes, outside 1...\(WebInspectorFraming.maximumMessageBytes); the connection was dropped.", inputSent: .none)
            }
            guard buffer.count >= 4 + length else { return nil }
            let start = buffer.startIndex
            let body = buffer.subdata(in: start + 4 ..< start + 4 + length)
            buffer = Data(buffer[(start + 4 + length)...])
            let value: Any
            do { value = try PropertyListSerialization.propertyList(from: body, format: nil) } catch {
                throw CommandFailure(.transportFailed, "webinspectord sent a message that is not a property list.", inputSent: .none)
            }
            guard let dictionary = value as? [String: Any], let selector = dictionary["__selector"] as? String else {
                throw CommandFailure(.transportFailed, "webinspectord sent a message without a selector.", inputSent: .none)
            }
            return Message(selector: selector, argument: dictionary["__argument"] as? [String: Any] ?? [:])
        }
    }
}

/// A connected stream socket with deadline-bounded, cancellable reads. Reads
/// poll in slices of at most 100 ms, so a cancellation is seen within that.
final class WebInspectorSocket: @unchecked Sendable {
    let descriptor: Int32
    private var closed = false
    private let lock = NSLock()

    /// Takes ownership of an already connected descriptor (a socket pair in tests).
    init(descriptor: Int32) {
        self.descriptor = descriptor
        var one: Int32 = 1
        // A daemon that has gone away must fail the write, not end the process.
        setsockopt(descriptor, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout<Int32>.size))
    }

    /// Connects to the daemon's unix-domain socket. A missing or refusing
    /// socket means the daemon is not there to answer.
    static func connect(path: String) throws -> WebInspectorSocket {
        var address = sockaddr_un()
        let bytes = Array(path.utf8)
        guard path.hasPrefix("/"), bytes.count < MemoryLayout.size(ofValue: address.sun_path) else {
            throw CommandFailure(.deviceNotReady, "The simulator's Web Inspector socket path is not usable (\(bytes.count) bytes, not absolute or too long); nothing was sent.", inputSent: .none)
        }
        let descriptor = socket(AF_UNIX, SOCK_STREAM, 0)
        guard descriptor >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        address.sun_family = sa_family_t(AF_UNIX)
        address.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
        withUnsafeMutableBytes(of: &address.sun_path) { raw in
            raw.copyBytes(from: bytes)
            raw[bytes.count] = 0
        }
        let result = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { Darwin.connect(descriptor, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
        guard result == 0 else {
            let code = errno
            Darwin.close(descriptor)
            if [ENOENT, ECONNREFUSED, ENOTSOCK].contains(code) {
                throw CommandFailure(.deviceNotReady, "The simulator's webinspectord does not answer on its socket (\(String(cString: strerror(code)))); nothing was sent. Is the simulator still booted?", inputSent: .none)
            }
            throw POSIXError(POSIXErrorCode(rawValue: code) ?? .EIO)
        }
        return WebInspectorSocket(descriptor: descriptor)
    }

    deinit { close() }

    func close() {
        lock.lock()
        defer { lock.unlock() }
        guard !closed else { return }
        closed = true
        Darwin.close(descriptor)
    }

    func write(_ data: Data) throws {
        var sent = 0
        try data.withUnsafeBytes { bytes in
            while sent < data.count {
                let wrote = Darwin.write(descriptor, bytes.baseAddress! + sent, data.count - sent)
                if wrote < 0, errno == EINTR { continue }
                guard wrote > 0 else {
                    let code = errno
                    if [EPIPE, ECONNRESET, ENOTCONN].contains(code) { throw WebInspectorClient.Closed() }
                    throw POSIXError(POSIXErrorCode(rawValue: code) ?? .EIO)
                }
                sent += wrote
            }
        }
    }

    /// Some bytes, as soon as any arrive: `nil` when the deadline passes
    /// first. Throws `Closed` when the peer closed the socket and
    /// `CancellationError` when `cancelled` says so.
    func read(until deadline: ContinuousClock.Instant, cancelled: () -> Bool) throws -> Data? {
        var buffer = [UInt8](repeating: 0, count: 65536)
        while true {
            if cancelled() { throw CancellationError() }
            let left = deadline - ContinuousClock.now
            guard left > .zero else { return nil }
            var event = pollfd(fd: descriptor, events: Int16(POLLIN), revents: 0)
            let milliseconds = Int32(min(100, max(1, left.components.seconds * 1000 + left.components.attoseconds / 1_000_000_000_000_000)))
            let ready = poll(&event, 1, milliseconds)
            if ready == 0 || (ready < 0 && errno == EINTR) { continue }
            guard ready > 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
            let got = Darwin.read(descriptor, &buffer, buffer.count)
            if got < 0, errno == EINTR || errno == EAGAIN { continue }
            if got < 0, errno == ECONNRESET { throw WebInspectorClient.Closed() }
            guard got >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
            guard got > 0 else { throw WebInspectorClient.Closed() }
            return Data(buffer[0..<got])
        }
    }
}

/// An application with inspectable web content, as `webinspectord` lists it.
struct WebApplication: Sendable, Equatable {
    /// The daemon's own name for it, `PID:<pid>`.
    let identifier: String
    let bundleIdentifier: String?
    let name: String?
    let pid: Int32?
    /// The daemon says it stands for another process (a web content process).
    let proxy: Bool

    var json: [String: Any] {
        ["bundleIdentifier": bundleIdentifier.map { $0 as Any } ?? NSNull(), "name": name.map { $0 as Any } ?? NSNull(),
         "pid": pid.map { Int($0) as Any } ?? NSNull()]
    }

    /// For a person: `Safari (com.apple.mobilesafari, pid 90308)`.
    var summary: String {
        "\(name ?? "unnamed") (\(bundleIdentifier ?? "no bundle identifier"), pid \(pid.map(String.init) ?? "unknown"))"
    }
}

/// One page of an application, as its listing names it.
struct WebPage: Sendable, Equatable {
    /// Numbered per application, so a page is named by application and number.
    let id: Int
    /// The daemon's type (`WIRTypeWebPage` and others).
    let wireType: String
    let title: String?
    let url: String?

    static let types: [String: String] = [
        "WIRTypeWebPage": "web-page", "WIRTypeWeb": "web", "WIRTypeJavaScript": "javascript",
        "WIRTypeServiceWorker": "service-worker", "WIRTypeAutomation": "automation", "WIRTypeITML": "itml",
    ]
    /// The types `web read` reads: a page's document behind the `Target` domain.
    static let readableTypes: Set<String> = ["WIRTypeWebPage", "WIRTypeWeb"]

    var type: String { Self.types[wireType] ?? wireType }
    var readable: Bool { Self.readableTypes.contains(wireType) }

    var json: [String: Any] {
        ["page": id, "type": type, "readable": readable, "title": title.map { $0 as Any } ?? NSNull(),
         "url": url.map { $0 as Any } ?? NSNull()]
    }

    /// For a person: `1 (web-page, "Title", about:blank)`.
    var summary: String { "\(id) (\(type), \"\(title ?? "")\", \(url ?? "no URL"))" }
}

/// The decoders for the daemon's dictionaries. A field that is missing is
/// nil, never guessed; an entry without its identifier is left out.
enum WebInspectorListing {
    static func applications(_ argument: [String: Any]) -> [String: WebApplication] {
        guard let dictionary = argument["WIRApplicationDictionaryKey"] as? [String: Any] else { return [:] }
        var applications: [String: WebApplication] = [:]
        for (key, value) in dictionary {
            guard let entry = value as? [String: Any], let application = application(entry, key: key) else { continue }
            applications[application.identifier] = application
        }
        return applications
    }

    static func application(_ entry: [String: Any], key: String? = nil) -> WebApplication? {
        guard let identifier = entry["WIRApplicationIdentifierKey"] as? String ?? key, !identifier.isEmpty else { return nil }
        let pid: Int32? = identifier.hasPrefix("PID:") ? Int32(identifier.dropFirst(4)) : nil
        return WebApplication(identifier: identifier, bundleIdentifier: entry["WIRApplicationBundleIdentifierKey"] as? String,
                              name: entry["WIRApplicationNameKey"] as? String, pid: pid,
                              proxy: (entry["WIRIsApplicationProxyKey"] as? NSNumber)?.boolValue ?? false)
    }

    /// The pages of one `_rpc_applicationSentListing:`, in page order.
    static func pages(_ argument: [String: Any]) -> [WebPage] {
        guard let listing = argument["WIRListingKey"] as? [String: Any] else { return [] }
        return listing.values.compactMap { value -> WebPage? in
            guard let entry = value as? [String: Any], let number = entry["WIRPageIdentifierKey"] as? NSNumber else { return nil }
            return WebPage(id: number.intValue, wireType: entry["WIRTypeKey"] as? String ?? "unknown",
                           title: entry["WIRTitleKey"] as? String, url: entry["WIRURLKey"] as? String)
        }.sorted { $0.id < $1.id }
    }
}

/// One conversation with `webinspectord`, synchronous, on the thread that
/// calls it (`WebInspection.onThread` gives it one of its own). Every wait has
/// a deadline and honours `cancelled`; a page's session, once set up, is
/// closed with `_rpc_forwardDidClose:` on every path out of `read`.
struct WebInspectorClient {
    struct Configuration: Sendable {
        /// How long one awaited answer may take: the application list, a
        /// listing, the page's target, each read.
        var answerTimeout: Duration = .seconds(5)
    }

    /// The daemon closed the socket.
    struct Closed: Error, CustomStringConvertible {
        var description: String { "webinspectord closed the connection." }
    }

    let socket: WebInspectorSocket
    let configuration: Configuration
    /// The client's identifier, in every message (`WIRConnectionIdentifierKey`).
    let connection: String
    /// A page session's identifier (`WIRSenderKey`).
    let session: String
    let cancelled: @Sendable () -> Bool

    private var decoder = WebInspectorFraming.Decoder()
    private(set) var applications: [String: WebApplication] = [:]
    private(set) var listings: [String: [WebPage]] = [:]
    private var applicationListReceived = false
    private var gone: Set<String> = []
    /// JSON messages sent to this client's page session, in arrival order.
    private var sessionMessages: [[String: Any]] = []

    init(socket: WebInspectorSocket, configuration: Configuration = Configuration(),
         makeIdentifier: () -> String = { UUID().uuidString }, cancelled: @escaping @Sendable () -> Bool = { false }) {
        self.socket = socket
        self.configuration = configuration
        connection = makeIdentifier()
        session = makeIdentifier()
        self.cancelled = cancelled
    }

    // MARK: Messages

    mutating func send(_ selector: String, _ argument: [String: Any] = [:]) throws {
        var argument = argument
        argument["WIRConnectionIdentifierKey"] = connection
        do { try socket.write(WebInspectorFraming.encode(selector: selector, argument: argument)) } catch is Closed {
            throw CommandFailure(.transportFailed, "webinspectord closed the connection before \(selector) could be sent.", inputSent: .none)
        }
    }

    /// Reads and applies messages until `satisfied` is true, for at most the
    /// answer timeout. `what` names the awaited answer in a timeout.
    private mutating func pump(_ what: String, until satisfied: (Self) throws -> Bool) throws {
        let deadline = ContinuousClock.now + configuration.answerTimeout
        while true {
            while let message = try decoder.next() { apply(message) }
            if try satisfied(self) { return }
            let data: Data?
            do { data = try socket.read(until: deadline, cancelled: cancelled) } catch is Closed {
                throw CommandFailure(.transportFailed, "webinspectord closed the connection while the tool waited for \(what).", inputSent: .none)
            } catch is CancellationError {
                throw CommandFailure(.cancelled, "Cancelled while waiting for \(what).", inputSent: .none)
            }
            guard let data else {
                throw CommandFailure(.timeout, "webinspectord sent no \(what) within \(configuration.answerTimeout).", inputSent: .none)
            }
            decoder.append(data)
        }
    }

    private mutating func apply(_ message: WebInspectorFraming.Message) {
        let argument = message.argument
        switch message.selector {
        case "_rpc_reportConnectedApplicationList:":
            applications = WebInspectorListing.applications(argument)
            applicationListReceived = true
        case "_rpc_applicationConnected:", "_rpc_applicationUpdated:":
            if let application = WebInspectorListing.application(argument) {
                applications[application.identifier] = application
                gone.remove(application.identifier)
            }
        case "_rpc_applicationDisconnected:":
            if let identifier = argument["WIRApplicationIdentifierKey"] as? String {
                applications[identifier] = nil
                gone.insert(identifier)
            }
        case "_rpc_applicationSentListing:":
            if let identifier = argument["WIRApplicationIdentifierKey"] as? String {
                listings[identifier] = WebInspectorListing.pages(argument)
            }
        case "_rpc_applicationSentData:":
            guard argument["WIRDestinationKey"] as? String == session else { return }
            let raw = argument["WIRMessageDataKey"] as? Data ?? (argument["WIRMessageDataKey"] as? String).map { Data($0.utf8) } ?? Data()
            if let json = (try? JSONSerialization.jsonObject(with: raw)) as? [String: Any] { sessionMessages.append(json) }
        default:
            break
        }
    }

    // MARK: Listing

    /// The applications with inspectable web content: the client introduces
    /// itself and asks for the list, as Safari's Develop menu does.
    mutating func listApplications() throws -> [String: WebApplication] {
        try send("_rpc_reportIdentifier:")
        try send("_rpc_getConnectedApplications:")
        try pump("application list") { $0.applicationListReceived }
        return applications
    }

    /// Each application's pages, asked once per application. An application
    /// that has not answered when the answer timeout passes is left out of
    /// the result rather than failing the others.
    mutating func listPages(of identifiers: [String]) throws -> [String: [WebPage]] {
        for identifier in identifiers {
            listings[identifier] = nil
            try send("_rpc_forwardGetListing:", ["WIRApplicationIdentifierKey": identifier])
        }
        do {
            try pump("page listing") { client in identifiers.allSatisfy { client.listings[$0] != nil || client.gone.contains($0) } }
        } catch let failure as CommandFailure where failure.code == .timeout && identifiers.count > 1 {
            // The others answered; the result says which did not.
        }
        return listings.filter { identifiers.contains($0.key) }
    }

    // MARK: Reading a page

    /// One fixed read: its name and its expression, a constant of the source.
    struct Read: Sendable, Equatable {
        let name: String
        let expression: String
    }

    /// Opens one session to the page, evaluates each read in order with
    /// `Runtime.evaluate` inside `Target.sendMessageToTarget`, and closes the
    /// session on every path. Returns each read's value, by name.
    mutating func read(application: WebApplication, page: WebPage, reads: [Read]) throws -> [String: Any] {
        let route: [String: Any] = ["WIRApplicationIdentifierKey": application.identifier, "WIRPageIdentifierKey": page.id,
                                    "WIRSenderKey": session]
        sessionMessages = []
        try send("_rpc_forwardSocketSetup:", route.merging(["WIRMessageDataTypeChunkSupportedKey": 0]) { $1 })
        defer { try? send("_rpc_forwardDidClose:", route) }

        try pump("page target (Target.targetCreated)") { client in
            try client.checkPresent(application, page, target: nil)
            return client.createdTarget() != nil
        }
        guard let target = createdTarget() else { throw CommandFailure(.internal, "The page's target vanished.", inputSent: .none) }

        var values: [String: Any] = [:]
        for (index, read) in reads.enumerated() {
            let id = index + 1
            let inner = ["id": id, "method": "Runtime.evaluate",
                         "params": ["expression": read.expression, "returnByValue": true]] as [String: Any]
            let message = String(decoding: try JSONSerialization.data(withJSONObject: inner, options: [.sortedKeys]), as: UTF8.self)
            let outer = ["id": id, "method": "Target.sendMessageToTarget",
                         "params": ["targetId": target, "message": message]] as [String: Any]
            try send("_rpc_forwardSocketData:",
                     route.merging(["WIRSocketDataKey": try JSONSerialization.data(withJSONObject: outer, options: [.sortedKeys])]) { $1 })
            try pump("answer to the \(read.name) read") { client in
                try client.checkPresent(application, page, target: target)
                if let error = client.wrapperError(id: id) { throw Self.protocolError(error, read: read.name) }
                return client.innerReply(id: id, target: target) != nil
            }
            values[read.name] = try Self.value(of: innerReply(id: id, target: target) ?? [:], read: read.name)
        }
        return values
    }

    /// The first page target the session announced (provisional targets,
    /// which a navigation creates before it commits, are skipped).
    private func createdTarget() -> String? {
        for message in sessionMessages where message["method"] as? String == "Target.targetCreated" {
            let info = (message["params"] as? [String: Any])?["targetInfo"] as? [String: Any] ?? [:]
            if info["isProvisional"] as? Bool == true { continue }
            if let id = info["targetId"] as? String { return id }
        }
        return nil
    }

    /// An error answer to the wrapper itself (`Target.sendMessageToTarget`).
    private func wrapperError(id: Int) -> [String: Any]? {
        sessionMessages.first { ($0["id"] as? NSNumber)?.intValue == id && $0["error"] != nil }?["error"] as? [String: Any]
    }

    /// The page's own answer, unwrapped from `Target.dispatchMessageFromTarget`.
    private func innerReply(id: Int, target: String) -> [String: Any]? {
        for message in sessionMessages where message["method"] as? String == "Target.dispatchMessageFromTarget" {
            guard let params = message["params"] as? [String: Any], params["targetId"] as? String == target,
                  let text = params["message"] as? String,
                  let inner = (try? JSONSerialization.jsonObject(with: Data(text.utf8))) as? [String: Any],
                  (inner["id"] as? NSNumber)?.intValue == id else { continue }
            return inner
        }
        return nil
    }

    /// Refuses to go on when the application, the page or its target is gone.
    private func checkPresent(_ application: WebApplication, _ page: WebPage, target: String?) throws {
        if gone.contains(application.identifier) {
            throw CommandFailure(.preconditionChanged, "The application \(application.summary) went away during the read; nothing more was read.", inputSent: .none)
        }
        if let pages = listings[application.identifier], !pages.contains(where: { $0.id == page.id }) {
            throw CommandFailure(.preconditionChanged, "Page \(page.id) of \(application.summary) closed during the read; nothing more was read.", inputSent: .none)
        }
        if let target, sessionMessages.contains(where: {
            $0["method"] as? String == "Target.targetDestroyed" && (($0["params"] as? [String: Any])?["targetId"] as? String) == target
        }) {
            throw CommandFailure(.preconditionChanged, "Page \(page.id) of \(application.summary) closed or navigated away during the read (its target \(target) was destroyed); nothing more was read.", inputSent: .none)
        }
    }

    /// A protocol error: the page's code and message, as it sent them.
    static func protocolError(_ error: [String: Any], read: String) -> CommandFailure {
        let code = (error["code"] as? NSNumber).map { "\($0)" } ?? "no code"
        let message = error["message"] as? String ?? "no message"
        return CommandFailure(.transportFailed, "The page answered the \(read) read with a protocol error \(code): \(message).", inputSent: .none)
    }

    /// The value of one `Runtime.evaluate` answer, by value. A thrown
    /// exception or a protocol error refuses the read.
    static func value(of reply: [String: Any], read: String) throws -> Any {
        if let error = reply["error"] as? [String: Any] { throw protocolError(error, read: read) }
        guard let result = reply["result"] as? [String: Any], let remote = result["result"] as? [String: Any] else {
            throw CommandFailure(.transportFailed, "The page's answer to the \(read) read has no result.", inputSent: .none)
        }
        if result["wasThrown"] as? Bool == true {
            let description = remote["description"] as? String ?? "\(remote["value"] ?? "no description")"
            throw CommandFailure(.transportFailed, "The page threw while answering the \(read) read: \(description).", inputSent: .none)
        }
        return remote["value"] ?? NSNull()
    }
}

/// Running a client on a thread of its own, so that neither the command
/// service's queue nor a cooperative-pool thread blocks on the socket; a
/// cancellation of the calling task is seen within 100 ms.
enum WebInspection {
    static func onThread<T: Sendable>(_ body: @escaping @Sendable (_ cancelled: @escaping @Sendable () -> Bool) throws -> T) async throws -> T {
        let cancelled = CancelFlag()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<T, any Error>) in
                Thread.detachNewThread {
                    do { continuation.resume(returning: try body { cancelled.isSet }) } catch { continuation.resume(throwing: error) }
                }
            }
        } onCancel: {
            cancelled.set()
        }
    }
}
