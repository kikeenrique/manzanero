import Foundation
import Testing

/// Opt-in research check of a booted simulator's `webinspectord`: list the
/// applications with inspectable web content and their pages, then open one
/// inspector session to one page and evaluate `document.title` there. Reads
/// only. Enabled by MANZANERO_WEBINSPECTOR_SIMULATOR, the simulator's UUID;
/// MANZANERO_WEBINSPECTOR_BUNDLE names the application whose first web page
/// the session opens (none: listing only); MANZANERO_WEBINSPECTOR_UNWRAPPED
/// sends the evaluation without `Target.sendMessageToTarget`, which a page
/// refuses ("'Runtime' domain was not found"). Research for
/// docs/archive/web-inspection-research.md; no command uses this route yet.
struct WebInspectorSimulatorProbeTests {
    @Test(.enabled(if: ProcessInfo.processInfo.environment["MANZANERO_WEBINSPECTOR_SIMULATOR"] != nil),
          .timeLimit(.minutes(1)))
    func listsPagesAndEvaluatesTheTitle() throws {
        let environment = ProcessInfo.processInfo.environment
        let simulator = try #require(environment["MANZANERO_WEBINSPECTOR_SIMULATOR"])
        let path = try Self.socketPath(simulator: simulator)
        let link = try InspectorLink(path: path)
        defer { link.close() }
        let connection = UUID().uuidString
        var log: [String] = []
        func note(_ line: String) {
            log.append(line)
            FileHandle.standardError.write(Data("webinspector: \(line)\n".utf8))
        }
        func send(_ selector: String, _ argument: [String: Any] = [:]) throws {
            var argument = argument
            argument["WIRConnectionIdentifierKey"] = connection
            note("-> \(selector) \(Self.describe(argument))")
            try link.send(["__selector": selector, "__argument": argument])
        }

        try send("_rpc_reportIdentifier:")
        try send("_rpc_getConnectedApplications:")

        var applications: [String: [String: Any]] = [:]
        var listings: [String: [String: Any]] = [:]
        var deadline = Date().addingTimeInterval(4)
        while Date() < deadline, let message = try link.receive(until: deadline) {
            let selector = message["__selector"] as? String ?? "?"
            let argument = message["__argument"] as? [String: Any] ?? [:]
            note("<- \(selector) \(Self.describe(argument))")
            switch selector {
            case "_rpc_reportConnectedApplicationList:":
                for (key, value) in argument["WIRApplicationDictionaryKey"] as? [String: [String: Any]] ?? [:] {
                    applications[key] = value
                    try send("_rpc_forwardGetListing:", ["WIRApplicationIdentifierKey": key])
                }
            case "_rpc_applicationConnected:", "_rpc_applicationUpdated:":
                if let key = argument["WIRApplicationIdentifierKey"] as? String { applications[key] = argument }
            case "_rpc_applicationSentListing:":
                if let key = argument["WIRApplicationIdentifierKey"] as? String {
                    listings[key] = argument["WIRListingKey"] as? [String: Any] ?? [:]
                }
            default: break
            }
        }
        for (key, application) in applications.sorted(by: { $0.key < $1.key }) {
            note("application \(key) \(application["WIRApplicationBundleIdentifierKey"] ?? "?")")
            for (pageKey, page) in (listings[key] ?? [:]).sorted(by: { $0.key < $1.key }) {
                note("  page \(pageKey) \(Self.describe(page))")
            }
        }
        #expect(!applications.isEmpty)

        guard let bundle = environment["MANZANERO_WEBINSPECTOR_BUNDLE"] else { return try Self.write(log) }
        let application = try #require(applications.first {
            $0.value["WIRApplicationBundleIdentifierKey"] as? String == bundle && !(listings[$0.key] ?? [:]).isEmpty
        })
        let page = try #require((listings[application.key] ?? [:]).values.compactMap { $0 as? [String: Any] }.first {
            ["WIRTypeWebPage", "WIRTypeWeb"].contains($0["WIRTypeKey"] as? String ?? "")
        })
        let pageId = try #require(page["WIRPageIdentifierKey"])
        let session = UUID().uuidString
        try send("_rpc_forwardSocketSetup:", [
            "WIRApplicationIdentifierKey": application.key, "WIRPageIdentifierKey": pageId,
            "WIRSenderKey": session, "WIRMessageDataTypeChunkSupportedKey": 0,
        ])
        func sendJSON(_ object: [String: Any]) throws {
            let data = try JSONSerialization.data(withJSONObject: object)
            try send("_rpc_forwardSocketData:", [
                "WIRApplicationIdentifierKey": application.key, "WIRPageIdentifierKey": pageId,
                "WIRSenderKey": session, "WIRSocketDataKey": data,
            ])
        }
        let evaluate: [String: Any] = ["id": 1, "method": "Runtime.evaluate",
                                       "params": ["expression": Self.expression, "returnByValue": true]]
        var target: String?
        var sentDirect = false
        var answer: String?
        deadline = Date().addingTimeInterval(6)
        while Date() < deadline, answer == nil {
            guard let message = try link.receive(until: min(deadline, Date().addingTimeInterval(1.5))) else {
                // No target announced: try the unwrapped form once.
                if target == nil, !sentDirect { sentDirect = true; try sendJSON(evaluate) }
                continue
            }
            let selector = message["__selector"] as? String ?? "?"
            let argument = message["__argument"] as? [String: Any] ?? [:]
            note("<- \(selector) \(Self.describe(argument))")
            guard selector == "_rpc_applicationSentData:" else { continue }
            let raw = argument["WIRMessageDataKey"] as? Data ?? Data((argument["WIRMessageDataKey"] as? String ?? "").utf8)
            let json = (try? JSONSerialization.jsonObject(with: raw)) as? [String: Any] ?? [:]
            if json["method"] as? String == "Target.targetCreated", environment["MANZANERO_WEBINSPECTOR_UNWRAPPED"] != nil, !sentDirect {
                sentDirect = true
                try sendJSON(evaluate)
            } else if json["method"] as? String == "Target.targetCreated", target == nil,
               let info = (json["params"] as? [String: Any])?["targetInfo"] as? [String: Any],
               let id = info["targetId"] as? String {
                target = id
                let inner = String(decoding: try JSONSerialization.data(withJSONObject: evaluate), as: UTF8.self)
                try sendJSON(["id": 1, "method": "Target.sendMessageToTarget", "params": ["targetId": id, "message": inner]])
            } else if json["method"] as? String == "Target.dispatchMessageFromTarget",
                      let inner = (json["params"] as? [String: Any])?["message"] as? String, inner.contains("\"id\":1") {
                answer = inner
            } else if json["id"] as? Int == 1, target == nil || json["error"] != nil {
                answer = String(decoding: raw, as: UTF8.self)
            }
        }
        note("answer \(answer ?? "none")")
        try send("_rpc_forwardDidClose:", [
            "WIRApplicationIdentifierKey": application.key, "WIRPageIdentifierKey": pageId, "WIRSenderKey": session,
        ])
        try Self.write(log)
        #expect(answer != nil)
    }

    /// Reads only: the page's title, its address and its first button's text.
    static let expression = "[document.title, location.href, document.querySelector('button')?.textContent ?? ''].join(' | ')"

    static func socketPath(simulator: String) throws -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/xcrun")
        process.arguments = ["simctl", "getenv", simulator, "RWI_LISTEN_SOCKET"]
        let pipe = Pipe()
        process.standardOutput = pipe
        try process.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func write(_ log: [String]) throws {
        try FileManager.default.createDirectory(atPath: "tmp", withIntermediateDirectories: true)
        try log.joined(separator: "\n").write(toFile: "tmp/webinspector-probe.log", atomically: true, encoding: .utf8)
    }

    /// A short rendering of a property-list value: data longer than 96 bytes
    /// (icons) by its size, short data as UTF-8 when it is text.
    static func describe(_ value: Any) -> String {
        switch value {
        case let data as Data:
            if data.count <= 512, let text = String(data: data, encoding: .utf8) { return "data(\(text))" }
            return "<\(data.count) bytes>"
        case let dictionary as [String: Any]:
            return "{" + dictionary.sorted { $0.key < $1.key }.map { "\($0.key)=\(describe($0.value))" }.joined(separator: ", ") + "}"
        case let array as [Any]:
            return "[" + array.map(describe).joined(separator: ", ") + "]"
        default:
            return "\(value)"
        }
    }
}

/// A unix-domain stream socket carrying binary property lists, each prefixed
/// by its length as four big-endian bytes.
private final class InspectorLink {
    private let fd: Int32
    private var buffer = Data()

    init(path: String) throws {
        fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { throw POSIXError(.init(rawValue: errno) ?? .EIO) }
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(path.utf8)
        guard bytes.count < MemoryLayout.size(ofValue: address.sun_path) else { throw POSIXError(.ENAMETOOLONG) }
        withUnsafeMutableBytes(of: &address.sun_path) { raw in
            raw.copyBytes(from: bytes)
            raw[bytes.count] = 0
        }
        address.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
        let result = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
        guard result == 0 else {
            let code = errno
            Darwin.close(fd)
            throw POSIXError(.init(rawValue: code) ?? .EIO)
        }
    }

    func close() { Darwin.close(fd) }

    func send(_ message: [String: Any]) throws {
        let body = try PropertyListSerialization.data(fromPropertyList: message, format: .binary, options: 0)
        var length = UInt32(body.count).bigEndian
        var frame = Data(bytes: &length, count: 4)
        frame.append(body)
        try frame.withUnsafeBytes { raw in
            var offset = 0
            while offset < raw.count {
                let sent = Darwin.send(fd, raw.baseAddress! + offset, raw.count - offset, 0)
                guard sent > 0 else { throw POSIXError(.init(rawValue: errno) ?? .EIO) }
                offset += sent
            }
        }
    }

    /// The next message, or nil when none is complete by the deadline.
    func receive(until deadline: Date) throws -> [String: Any]? {
        while true {
            if buffer.count >= 4 {
                let length = buffer.prefix(4).reduce(0) { $0 << 8 | Int($1) }
                if buffer.count >= 4 + length {
                    let body = buffer.subdata(in: buffer.startIndex + 4 ..< buffer.startIndex + 4 + length)
                    buffer = Data(buffer.dropFirst(4 + length))
                    return try PropertyListSerialization.propertyList(from: body, format: nil) as? [String: Any] ?? [:]
                }
            }
            let remaining = deadline.timeIntervalSinceNow
            guard remaining > 0 else { return nil }
            var descriptor = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
            let ready = poll(&descriptor, 1, Int32(min(remaining, 1) * 1000))
            if ready <= 0 { continue }
            var chunk = [UInt8](repeating: 0, count: 65536)
            let count = recv(fd, &chunk, chunk.count, 0)
            guard count > 0 else { throw POSIXError(.ECONNRESET) }
            buffer.append(contentsOf: chunk[0 ..< count])
        }
    }
}
