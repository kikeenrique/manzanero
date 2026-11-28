import Darwin
import Foundation
import MCP
import Synchronization
import Testing
@testable import Manzanero

/// A scripted `webinspectord` on the other end of a socket pair: it records
/// every message the client sends and answers with what the script returns.
/// It runs on a thread of its own and ends when the client closes its end.
final class FakeInspector: @unchecked Sendable {
    typealias Reply = (selector: String, argument: [String: Any])
    typealias Script = (WebInspectorFraming.Message, FakeInspector) -> [Reply]

    /// The client's end, which the command under test is given.
    let client: WebInspectorSocket
    private let daemon: WebInspectorSocket
    private let script: Script
    private let log = Mutex<[WebInspectorFraming.Message]>([])
    /// Signalled when the client has closed its end and the fake has stopped.
    let ended = TestSignal()

    init(script: @escaping Script) {
        var pair: [Int32] = [0, 0]
        precondition(socketpair(AF_UNIX, SOCK_STREAM, 0, &pair) == 0)
        client = WebInspectorSocket(descriptor: pair[0])
        daemon = WebInspectorSocket(descriptor: pair[1])
        self.script = script
        Thread.detachNewThread { self.run() }
    }

    var received: [WebInspectorFraming.Message] { log.withLock { $0 } }
    var selectors: [String] { received.map(\.selector) }

    func send(_ selector: String, _ argument: [String: Any]) {
        try? daemon.write(WebInspectorFraming.encode(selector: selector, argument: argument))
    }

    /// Closes the daemon's end, as a daemon that went away.
    func hangUp() { daemon.close() }

    private func run() {
        defer { daemon.close(); ended.signal() }
        var decoder = WebInspectorFraming.Decoder()
        while true {
            do {
                guard let data = try daemon.read(until: .now + .seconds(60), cancelled: { false }) else { return }
                decoder.append(data)
                while let message = try decoder.next() {
                    log.withLock { $0.append(message) }
                    for reply in script(message, self) { send(reply.selector, reply.argument) }
                }
            } catch { return }
        }
    }

    // MARK: A standard daemon

    static let probe = "PID:4242"
    static let safari = "PID:90308"
    static var applications: [String: Any] { [
        probe: ["WIRApplicationIdentifierKey": probe, "WIRApplicationBundleIdentifierKey": "com.lemambo.manzanero.probeapp",
                "WIRApplicationNameKey": "Probe", "WIRIsApplicationProxyKey": false, "WIRApplicationIconKey": Data(count: 64)],
        safari: ["WIRApplicationIdentifierKey": safari, "WIRApplicationBundleIdentifierKey": "com.apple.mobilesafari",
                 "WIRApplicationNameKey": "Safari", "WIRIsApplicationProxyKey": false],
    ] }
    static func page(_ id: Int, type: String = "WIRTypeWebPage", title: String = "", url: String = "about:blank") -> [String: Any] {
        ["WIRPageIdentifierKey": id, "WIRTypeKey": type, "WIRTitleKey": title, "WIRURLKey": url, "WIROverrideNameKey": ""]
    }
    static var listings: [String: [String: Any]] { [probe: ["1": page(1)], safari: ["1": page(1, title: "Inspector check", url: "data:text/html,x")]] }

    static func data(_ json: [String: Any]) -> Data { try! JSONSerialization.data(withJSONObject: json, options: [.sortedKeys]) }

    /// A page session's message to the client.
    static func sessionData(_ message: WebInspectorFraming.Message, _ json: [String: Any]) -> Reply {
        ("_rpc_applicationSentData:", ["WIRApplicationIdentifierKey": message.argument["WIRApplicationIdentifierKey"] ?? "",
                                       "WIRDestinationKey": message.argument["WIRSenderKey"] ?? "",
                                       "WIRMessageDataTypeKey": "WIRMessageDataTypeFull", "WIRMessageDataKey": data(json)])
    }

    /// The wrapper's id, the inner message's id and expression of a
    /// `_rpc_forwardSocketData:`.
    static func evaluation(_ message: WebInspectorFraming.Message) -> (outer: Int, inner: Int, target: String, expression: String, byValue: Bool)? {
        guard let raw = message.argument["WIRSocketDataKey"] as? Data,
              let outer = try? JSONSerialization.jsonObject(with: raw) as? [String: Any],
              outer["method"] as? String == "Target.sendMessageToTarget",
              let params = outer["params"] as? [String: Any], let text = params["message"] as? String,
              let inner = try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any],
              inner["method"] as? String == "Runtime.evaluate",
              let innerParams = inner["params"] as? [String: Any] else { return nil }
        return ((outer["id"] as? NSNumber)?.intValue ?? -1, (inner["id"] as? NSNumber)?.intValue ?? -1, params["targetId"] as? String ?? "",
                innerParams["expression"] as? String ?? "", innerParams["returnByValue"] as? Bool ?? false)
    }

    /// The acknowledgement and the page's answer to one evaluation.
    static func answer(_ message: WebInspectorFraming.Message, value: Any) -> [Reply] {
        guard let evaluation = evaluation(message) else { return [] }
        let type = value is String ? "string" : "number"
        let inner = String(decoding: data(["id": evaluation.inner, "result": ["result": ["type": type, "value": value], "wasThrown": false]]), as: UTF8.self)
        return [sessionData(message, ["result": [String: Any](), "id": evaluation.outer]),
                sessionData(message, ["method": "Target.dispatchMessageFromTarget", "params": ["targetId": evaluation.target, "message": inner]])]
    }

    static var values: [String: Any] { [
        "title": "Inspector check", "url": "data:text/html,x", "readyState": "complete", "textLength": 12, "text": "Check button",
    ] }

    /// The value of each fixed read, by its expression.
    static func value(for expression: String) -> Any {
        let name = WebReadCommand.reads.first { $0.expression == expression }?.name ?? ""
        return values[name] ?? NSNull()
    }

    /// Answers as the simulator's daemon did on 2026-11-28; `evaluate`
    /// replaces the answer to an evaluation when it returns non-nil.
    static func standard(listings: [String: [String: Any]] = listings,
                         evaluate: @escaping (WebInspectorFraming.Message, FakeInspector) -> [Reply]? = { _, _ in nil },
                         setup: @escaping (WebInspectorFraming.Message) -> [Reply]? = { _ in nil }) -> Script {
        { message, fake in
            switch message.selector {
            case "_rpc_reportIdentifier:":
                return [("_rpc_reportCurrentState:", ["WIRAutomationAvailabilityKey": "WIRAutomationAvailabilityAvailable"]),
                        ("_rpc_reportConnectedApplicationList:", ["WIRApplicationDictionaryKey": applications]),
                        ("_rpc_reportConnectedDriverList:", ["WIRDriverDictionaryKey": [String: Any]()])]
            case "_rpc_getConnectedApplications:":
                return [("_rpc_reportConnectedApplicationList:", ["WIRApplicationDictionaryKey": applications])]
            case "_rpc_forwardGetListing:":
                let id = message.argument["WIRApplicationIdentifierKey"] as? String ?? ""
                return [("_rpc_applicationSentListing:", ["WIRApplicationIdentifierKey": id, "WIRListingKey": listings[id] ?? [:]])]
            case "_rpc_forwardSocketSetup:":
                if let replies = setup(message) { return replies }
                return [sessionData(message, ["method": "Target.targetCreated", "params": ["targetInfo": ["targetId": "page-7", "type": "page"]]])]
            case "_rpc_forwardSocketData:":
                if let replies = evaluate(message, fake) { return replies }
                return answer(message, value: value(for: evaluation(message)?.expression ?? ""))
            default:
                return []
            }
        }
    }
}

struct WebInspectorTests {
    static let simulator = "11111111-2222-3333-4444-555555555555"
    static let target = Target(platform: .simulator, identifier: simulator)

    static func environment(_ fake: FakeInspector, timeout: Duration = .seconds(5), state: String = "Booted",
                            path: String = "/private/var/tmp/socket") -> WebInspectionRoute.Environment {
        let counter = Mutex(0)
        return WebInspectionRoute.Environment(
            lookup: { SimulatorDeviceInfo(uuid: $0, state: state, widthPoints: 402, heightPoints: 874, scale: 3) },
            socketPath: { _ in path }, connect: { _ in fake.client },
            configuration: WebInspectorClient.Configuration(answerTimeout: timeout),
            makeIdentifier: { counter.withLock { $0 += 1; return $0 == 1 ? "connection-1" : "session-\($0)" } })
    }

    static func object(_ output: CommandOutput) throws -> [String: Any] {
        try #require(try JSONSerialization.jsonObject(with: output.data) as? [String: Any])
    }

    // MARK: Framing

    @Test func aMessageIsAPropertyListBehindItsBigEndianLength() throws {
        let frame = try WebInspectorFraming.encode(selector: "_rpc_reportIdentifier:", argument: ["WIRConnectionIdentifierKey": "c"])
        let length = frame.prefix(4).reduce(0) { $0 << 8 | Int($1) }
        #expect(length == frame.count - 4)
        let body = try #require(try PropertyListSerialization.propertyList(from: frame.dropFirst(4), format: nil) as? [String: Any])
        #expect(body["__selector"] as? String == "_rpc_reportIdentifier:")
        #expect((body["__argument"] as? [String: Any])?["WIRConnectionIdentifierKey"] as? String == "c")
        var decoder = WebInspectorFraming.Decoder()
        decoder.append(frame + frame)
        #expect(try decoder.next()?.selector == "_rpc_reportIdentifier:")
        #expect(try decoder.next()?.argument["WIRConnectionIdentifierKey"] as? String == "c")
        #expect(try decoder.next() == nil && decoder.pending == 0)
    }

    @Test func aShortReadWaitsForTheRestOfTheMessage() throws {
        let frame = try WebInspectorFraming.encode(selector: "_rpc_forwardDidClose:", argument: [:])
        var decoder = WebInspectorFraming.Decoder()
        for (index, byte) in frame.enumerated() {
            #expect(try decoder.next() == nil)
            decoder.append(Data([byte]))
            if index < frame.count - 1 { #expect(try decoder.next() == nil) }
        }
        #expect(try decoder.next()?.selector == "_rpc_forwardDidClose:")
    }

    @Test(arguments: [0, WebInspectorFraming.maximumMessageBytes + 1, Int(UInt32.max)])
    func aLengthOutOfBoundsIsRefused(_ length: Int) throws {
        var decoder = WebInspectorFraming.Decoder()
        var big = UInt32(length).bigEndian
        decoder.append(Data(bytes: &big, count: 4) + Data(count: 8))
        let failure = try #require(throws: CommandFailure.self) { try decoder.next() }
        #expect(failure.code == .transportFailed && failure.inputSent == .none && failure.description.contains("\(length)"))
    }

    @Test func aBodyThatIsNotAMessageIsRefused() throws {
        for body in [Data("not a plist".utf8), try PropertyListSerialization.data(fromPropertyList: ["x": 1], format: .binary, options: 0)] {
            var decoder = WebInspectorFraming.Decoder()
            var length = UInt32(body.count).bigEndian
            decoder.append(Data(bytes: &length, count: 4) + body)
            #expect(throws: CommandFailure.self) { try decoder.next() }
        }
    }

    // MARK: Listing decoders

    @Test func applicationsAndPagesAreDecodedWithMissingFieldsLeftEmpty() throws {
        let applications = WebInspectorListing.applications(["WIRApplicationDictionaryKey": [
            "PID:7": ["WIRApplicationBundleIdentifierKey": "com.example.a", "WIRApplicationNameKey": "A", "WIRIsApplicationProxyKey": true],
            "PID:8": ["WIRApplicationIdentifierKey": "PID:8"],
            "odd": ["WIRApplicationNameKey": "No pid"],
            "PID:9": "not a dictionary",
        ]])
        #expect(applications.count == 3)
        #expect(applications["PID:7"] == WebApplication(identifier: "PID:7", bundleIdentifier: "com.example.a", name: "A", pid: 7, proxy: true))
        #expect(applications["PID:8"] == WebApplication(identifier: "PID:8", bundleIdentifier: nil, name: nil, pid: 8, proxy: false))
        #expect(applications["odd"]?.pid == nil)
        let json = try #require(applications["PID:8"]?.json)
        #expect(json["bundleIdentifier"] is NSNull && json["name"] is NSNull && json["pid"] as? Int == 8)
        #expect(WebInspectorListing.applications([:]).isEmpty)

        let pages = WebInspectorListing.pages(["WIRListingKey": [
            "3": FakeInspector.page(3, type: "WIRTypeJavaScript"), "1": FakeInspector.page(1, title: "T", url: "https://example.invalid/"),
            "2": ["WIRPageIdentifierKey": 2], "x": ["WIRTypeKey": "WIRTypeWebPage"],
        ]])
        #expect(pages.map(\.id) == [1, 2, 3])
        #expect(pages[0] == WebPage(id: 1, wireType: "WIRTypeWebPage", title: "T", url: "https://example.invalid/") && pages[0].readable)
        #expect(pages[1].type == "unknown" && pages[1].title == nil && pages[1].url == nil && !pages[1].readable)
        #expect(pages[2].type == "javascript" && !pages[2].readable)
        #expect(WebInspectorListing.pages(["WIRListingKey": [String: Any]()]).isEmpty)
    }

    // MARK: web pages

    @Test(.timeLimit(.minutes(1)))
    func pagesIntroducesItselfAndAsksEachApplicationForItsListingOnce() async throws {
        let fake = FakeInspector(script: FakeInspector.standard())
        let output = try await WebPagesCommand(Self.target).execute(Self.environment(fake))
        await fake.ended.wait()
        #expect(fake.selectors == ["_rpc_reportIdentifier:", "_rpc_getConnectedApplications:", "_rpc_forwardGetListing:", "_rpc_forwardGetListing:"])
        #expect(fake.received.allSatisfy { $0.argument["WIRConnectionIdentifierKey"] as? String == "connection-1" })
        #expect(fake.received.dropFirst(2).map { $0.argument["WIRApplicationIdentifierKey"] as? String } == [FakeInspector.probe, FakeInspector.safari])
        // No session is opened by a listing.
        #expect(!fake.selectors.contains("_rpc_forwardSocketSetup:"))
        let result = try Self.object(output)
        #expect(result["operation"] as? String == "web-pages" && result["readOnly"] as? Bool == true)
        #expect(result["applicationCount"] as? Int == 2 && result["pageCount"] as? Int == 2)
        let applications = try #require(result["applications"] as? [[String: Any]])
        #expect(applications.map { $0["bundleIdentifier"] as? String } == ["com.apple.mobilesafari", "com.lemambo.manzanero.probeapp"])
        #expect(applications[0]["pid"] as? Int == 90308 && applications[0]["name"] as? String == "Safari")
        let page = try #require((applications[0]["pages"] as? [[String: Any]])?.first)
        #expect(page["page"] as? Int == 1 && page["type"] as? String == "web-page" && page["title"] as? String == "Inspector check")
        #expect(page["url"] as? String == "data:text/html,x" && page["readable"] as? Bool == true)
        // The icon is not passed on.
        #expect(!String(decoding: output.data, as: UTF8.self).contains("Icon"))
    }

    @Test(.timeLimit(.minutes(1)))
    func anApplicationThatSendsNoListingIsMarkedNotAnswered() async throws {
        let base = FakeInspector.standard()
        let fake = FakeInspector { message, fake in
            if message.selector == "_rpc_forwardGetListing:", message.argument["WIRApplicationIdentifierKey"] as? String == FakeInspector.probe { return [] }
            return base(message, fake)
        }
        let result = try Self.object(try await WebPagesCommand(Self.target).execute(Self.environment(fake, timeout: .milliseconds(300))))
        let applications = try #require(result["applications"] as? [[String: Any]])
        #expect(applications[1]["listingAnswered"] as? Bool == false && (applications[1]["pages"] as? [Any])?.isEmpty == true)
        #expect(applications[0]["listingAnswered"] == nil && result["note"] != nil)
    }

    @Test(.timeLimit(.minutes(1)))
    func aDaemonThatDoesNotAnswerTimesOut() async throws {
        let fake = FakeInspector { _, _ in [] }
        let failure = try await #require(throws: CommandFailure.self) {
            try await WebPagesCommand(Self.target).execute(Self.environment(fake, timeout: .milliseconds(200)))
        }
        #expect(failure.code == .timeout && failure.inputSent == .none && failure.description.contains("application list"))
    }

    @Test(.timeLimit(.minutes(1)))
    func anUnbootedSimulatorIsRefusedBeforeAnyConnection() async throws {
        let fake = FakeInspector(script: FakeInspector.standard())
        let failure = try await #require(throws: CommandFailure.self) {
            try await WebPagesCommand(Self.target).execute(Self.environment(fake, state: "Shutdown"))
        }
        #expect(failure.code == .deviceNotReady && failure.description.contains("not Booted"))
        let empty = try await #require(throws: CommandFailure.self) {
            try await WebReadCommand(Self.target, application: "com.apple.mobilesafari", page: nil).execute(Self.environment(fake, path: " \n"))
        }
        #expect(empty.code == .deviceNotReady && empty.description.contains("RWI_LISTEN_SOCKET"))
        fake.client.close()
        await fake.ended.wait()
        #expect(fake.received.isEmpty)
    }

    @Test func aMissingSocketIsADaemonThatDoesNotAnswer() throws {
        let failure = try #require(throws: CommandFailure.self) { try WebInspectorSocket.connect(path: "/nonexistent/manzanero-web-inspector.socket") }
        #expect(failure.code == .deviceNotReady && failure.inputSent == .none)
        #expect(throws: CommandFailure.self) { try WebInspectorSocket.connect(path: "relative.socket") }
    }

    // MARK: web read

    @Test(.timeLimit(.minutes(1)))
    func readOpensOneSessionSendsTheFixedReadsWrappedAndClosesIt() async throws {
        let fake = FakeInspector(script: FakeInspector.standard())
        let output = try await WebReadCommand(Self.target, application: "com.apple.mobilesafari", page: nil).execute(Self.environment(fake))
        await fake.ended.wait()
        #expect(fake.selectors == ["_rpc_reportIdentifier:", "_rpc_getConnectedApplications:", "_rpc_forwardGetListing:", "_rpc_forwardSocketSetup:"]
                + Array(repeating: "_rpc_forwardSocketData:", count: WebReadCommand.reads.count) + ["_rpc_forwardDidClose:"])
        let received = fake.received
        #expect(received[2].argument["WIRApplicationIdentifierKey"] as? String == FakeInspector.safari)
        let setup = received[3].argument
        #expect(setup["WIRPageIdentifierKey"] as? Int == 1 && setup["WIRSenderKey"] as? String == "session-2"
                && setup["WIRMessageDataTypeChunkSupportedKey"] as? Int == 0)
        let evaluations = received.compactMap(FakeInspector.evaluation)
        // Exactly the tool's constant expressions, in order, each by value,
        // inside Target.sendMessageToTarget for the announced target.
        #expect(evaluations.map(\.expression) == WebReadCommand.reads.map(\.expression))
        #expect(evaluations.allSatisfy { $0.byValue && $0.target == "page-7" && $0.outer == $0.inner })
        #expect(evaluations.map(\.inner) == Array(1...WebReadCommand.reads.count))
        let close = try #require(received.last?.argument)
        #expect(close["WIRSenderKey"] as? String == "session-2" && close["WIRPageIdentifierKey"] as? Int == 1
                && close["WIRApplicationIdentifierKey"] as? String == FakeInspector.safari)

        let result = try Self.object(output)
        #expect(result["operation"] as? String == "web-read" && result["readOnly"] as? Bool == true)
        #expect(result["title"] as? String == "Inspector check" && result["url"] as? String == "data:text/html,x")
        #expect(result["readyState"] as? String == "complete" && result["text"] as? String == "Check button")
        #expect(result["textLength"] as? Int == 12 && result["textTruncated"] as? Bool == false && result["note"] == nil)
        #expect((result["application"] as? [String: Any])?["pid"] as? Int == 90308)
        #expect((result["page"] as? [String: Any])?["page"] as? Int == 1)
    }

    @Test func theReadsAreTheseConstantsAndNothingElse() {
        #expect(WebReadCommand.reads.map(\.name) == ["title", "url", "readyState", "textLength", "text"])
        #expect(WebReadCommand.reads.map(\.expression) == [
            "document.title",
            "location.href",
            "document.readyState",
            "document.body ? document.body.innerText.length : 0",
            #"(document.body ? document.body.innerText : '').slice(0, 16384).replace(/[\uD800-\uDBFF]$/, '')"#,
        ])
    }

    @Test(.timeLimit(.minutes(1)))
    func aProtocolErrorFromThePageIsReportedWithItsCodeAndTheSessionClosed() async throws {
        let fake = FakeInspector(script: FakeInspector.standard(evaluate: { message, _ in
            guard let evaluation = FakeInspector.evaluation(message), evaluation.inner == 2 else { return nil }
            let inner = String(decoding: FakeInspector.data(["id": 2, "error": ["code": -32000, "message": "Execution context was destroyed."]]), as: UTF8.self)
            return [FakeInspector.sessionData(message, ["result": [String: Any](), "id": 2]),
                    FakeInspector.sessionData(message, ["method": "Target.dispatchMessageFromTarget", "params": ["targetId": "page-7", "message": inner]])]
        }))
        let failure = try await #require(throws: CommandFailure.self) {
            try await WebReadCommand(Self.target, application: "4242", page: "1").execute(Self.environment(fake))
        }
        await fake.ended.wait()
        #expect(failure.code == .transportFailed && failure.inputSent == .none)
        #expect(failure.description.contains("-32000") && failure.description.contains("Execution context was destroyed.") && failure.description.contains("url"))
        #expect(fake.selectors.last == "_rpc_forwardDidClose:")
    }

    @Test(.timeLimit(.minutes(1)))
    func aRefusedWrapperIsAProtocolErrorToo() async throws {
        let fake = FakeInspector(script: FakeInspector.standard(evaluate: { message, _ in
            [FakeInspector.sessionData(message, ["error": ["code": -32601, "message": "'Runtime' domain was not found"], "id": 1])]
        }))
        let failure = try await #require(throws: CommandFailure.self) {
            try await WebReadCommand(Self.target, application: "com.apple.mobilesafari", page: nil).execute(Self.environment(fake))
        }
        await fake.ended.wait()
        #expect(failure.code == .transportFailed && failure.description.contains("-32601") && failure.description.contains("'Runtime' domain was not found"))
        #expect(fake.selectors.last == "_rpc_forwardDidClose:")
    }

    @Test func aThrownExceptionRefusesTheRead() throws {
        let failure = try #require(throws: CommandFailure.self) {
            try WebInspectorClient.value(of: ["id": 1, "result": ["result": ["type": "object", "description": "TypeError: x"], "wasThrown": true]], read: "title")
        }
        #expect(failure.code == .transportFailed && failure.description.contains("TypeError: x"))
        #expect(try WebInspectorClient.value(of: ["id": 1, "result": ["result": ["type": "undefined"]]], read: "title") is NSNull)
        #expect(throws: CommandFailure.self) { try WebInspectorClient.value(of: ["id": 1], read: "title") }
    }

    @Test(.timeLimit(.minutes(1)))
    func aPageThatClosesMidReadStopsTheReadAndTheSessionIsClosed() async throws {
        let fake = FakeInspector(script: FakeInspector.standard(evaluate: { message, _ in
            guard FakeInspector.evaluation(message)?.inner == 3 else { return nil }
            return [FakeInspector.sessionData(message, ["method": "Target.targetDestroyed", "params": ["targetId": "page-7"]])]
        }))
        let failure = try await #require(throws: CommandFailure.self) {
            try await WebReadCommand(Self.target, application: "com.apple.mobilesafari", page: nil).execute(Self.environment(fake))
        }
        await fake.ended.wait()
        #expect(failure.code == .preconditionChanged && failure.inputSent == .none && failure.description.contains("closed"))
        #expect(fake.selectors.filter { $0 == "_rpc_forwardSocketData:" }.count == 3 && fake.selectors.last == "_rpc_forwardDidClose:")
    }

    @Test(.timeLimit(.minutes(1)))
    func aPageGoneFromTheListingOrAnApplicationGoneStopsTheRead() async throws {
        for gone in ["listing", "application"] {
            let fake = FakeInspector(script: FakeInspector.standard(evaluate: { message, _ in
                guard FakeInspector.evaluation(message)?.inner == 1 else { return nil }
                return gone == "listing"
                    ? [("_rpc_applicationSentListing:", ["WIRApplicationIdentifierKey": FakeInspector.safari, "WIRListingKey": [String: Any]()])]
                    : [("_rpc_applicationDisconnected:", ["WIRApplicationIdentifierKey": FakeInspector.safari])]
            }))
            let failure = try await #require(throws: CommandFailure.self) {
                try await WebReadCommand(Self.target, application: "90308", page: nil).execute(Self.environment(fake))
            }
            await fake.ended.wait()
            #expect(failure.code == .preconditionChanged, "\(gone)")
            #expect(failure.description.contains(gone == "listing" ? "Page 1" : "went away"), "\(gone)")
            #expect(fake.selectors.last == "_rpc_forwardDidClose:", "\(gone)")
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aDaemonThatHangsUpMidReadIsATransportFailure() async throws {
        let fake = FakeInspector(script: FakeInspector.standard(evaluate: { message, fake in
            guard FakeInspector.evaluation(message)?.inner == 2 else { return nil }
            fake.hangUp()
            return []
        }))
        let failure = try await #require(throws: CommandFailure.self) {
            try await WebReadCommand(Self.target, application: "com.apple.mobilesafari", page: nil).execute(Self.environment(fake))
        }
        await fake.ended.wait()
        #expect(failure.code == .transportFailed && failure.inputSent == .none && failure.description.contains("closed the connection"))
    }

    @Test(.timeLimit(.minutes(1)))
    func aTargetThatIsNeverAnnouncedTimesOutAndTheSessionIsClosed() async throws {
        let fake = FakeInspector(script: FakeInspector.standard(setup: { _ in [] }))
        let failure = try await #require(throws: CommandFailure.self) {
            try await WebReadCommand(Self.target, application: "com.apple.mobilesafari", page: nil).execute(Self.environment(fake, timeout: .milliseconds(200)))
        }
        await fake.ended.wait()
        #expect(failure.code == .timeout && failure.description.contains("Target.targetCreated"))
        #expect(fake.selectors.last == "_rpc_forwardDidClose:")
    }

    @Test(.timeLimit(.minutes(1)))
    func aCancelledReadClosesTheSession() async throws {
        let evaluating = TestSignal()
        let fake = FakeInspector(script: FakeInspector.standard(evaluate: { _, _ in
            evaluating.signal()
            return []
        }))
        let environment = Self.environment(fake, timeout: .seconds(50))
        let task = Task { try await WebReadCommand(Self.target, application: "com.apple.mobilesafari", page: nil).execute(environment) }
        await evaluating.wait()
        task.cancel()
        let result = await task.result
        let failure = try #require(throws: CommandFailure.self) { try result.get() }
        #expect(failure.code == .cancelled && failure.inputSent == .none)
        await fake.ended.wait()
        #expect(fake.selectors.last == "_rpc_forwardDidClose:")
    }

    // MARK: Choosing the application and the page

    static let applications = [
        WebApplication(identifier: "PID:1", bundleIdentifier: "com.example.twice", name: "A", pid: 1, proxy: false),
        WebApplication(identifier: "PID:2", bundleIdentifier: "com.example.twice", name: "B", pid: 2, proxy: false),
        WebApplication(identifier: "PID:3", bundleIdentifier: "com.apple.mobilesafari", name: "Safari", pid: 3, proxy: false),
    ]

    @Test func theApplicationIsOneListedApplicationOrARefusalWithTheList() throws {
        #expect(try WebApplicationSelector("com.apple.mobilesafari").resolve(in: Self.applications).pid == 3)
        #expect(try WebApplicationSelector("2").resolve(in: Self.applications).name == "B")
        let ambiguous = try #require(throws: CommandFailure.self) { try WebApplicationSelector("com.example.twice").resolve(in: Self.applications) }
        #expect(ambiguous.code == .targetUnresolved && ambiguous.description.contains("pid 1") && ambiguous.description.contains("pid 2"))
        let missing = try #require(throws: CommandFailure.self) { try WebApplicationSelector("com.example.none").resolve(in: Self.applications) }
        #expect(missing.code == .targetUnresolved && missing.description.contains("Safari (com.apple.mobilesafari, pid 3)"))
        #expect(throws: CommandFailure.self) { try WebApplicationSelector("9").resolve(in: Self.applications) }
    }

    @Test func thePageIsTheOneNamedOrTheOnlyOneNeverAGuess() throws {
        let application = Self.applications[2]
        let pages = [WebPage(id: 1, wireType: "WIRTypeWebPage", title: "One", url: "about:blank"),
                     WebPage(id: 4, wireType: "WIRTypeJavaScript", title: "JS", url: nil)]
        let anyPage = try WebReadCommand(Self.target, application: "com.apple.mobilesafari", page: nil)
        let ambiguous = try #require(throws: CommandFailure.self) { try anyPage.choosePage(pages, of: application) }
        #expect(ambiguous.code == .targetUnresolved && ambiguous.description.contains("2 pages") && ambiguous.description.contains("1 (web-page, \"One\", about:blank)"))
        let none = try #require(throws: CommandFailure.self) { try anyPage.choosePage([], of: application) }
        #expect(none.code == .targetUnresolved && none.description.contains("lists no pages"))
        #expect(try anyPage.choosePage([pages[0]], of: application).id == 1)
        let missing = try #require(throws: CommandFailure.self) {
            try WebReadCommand(Self.target, application: "3", page: "7").choosePage(pages, of: application)
        }
        #expect(missing.code == .targetUnresolved && missing.description.contains("Page 7") && missing.description.contains("4 (javascript"))
        let script = try #require(throws: CommandFailure.self) {
            try WebReadCommand(Self.target, application: "3", page: "4").choosePage(pages, of: application)
        }
        #expect(script.code == .unsupportedOperation && script.description.contains("javascript"))
    }

    @Test(.timeLimit(.minutes(1)))
    func anAmbiguousPageIsRefusedBeforeAnySession() async throws {
        let fake = FakeInspector(script: FakeInspector.standard(listings: [FakeInspector.safari: ["1": FakeInspector.page(1), "2": FakeInspector.page(2)]]))
        let failure = try await #require(throws: CommandFailure.self) {
            try await WebReadCommand(Self.target, application: "com.apple.mobilesafari", page: nil).execute(Self.environment(fake))
        }
        await fake.ended.wait()
        #expect(failure.code == .targetUnresolved && failure.inputSent == .none)
        #expect(!fake.selectors.contains("_rpc_forwardSocketSetup:"))
    }

    // MARK: The text's bound

    @Test func aCutTextIsSaidToBeCut() throws {
        let command = try WebReadCommand(Self.target, application: "com.apple.mobilesafari", page: nil)
        let long = String(repeating: "a", count: WebReadCommand.textLimit)
        let reading = try WebReadCommand.Reading(["title": "", "url": "about:blank", "readyState": "complete", "textLength": 20000, "text": long])
        let outcome = WebReadCommand.Outcome(application: Self.applications[2], page: WebPage(id: 1, wireType: "WIRTypeWebPage", title: nil, url: nil), reading: reading)
        let result = command.result(outcome)
        #expect(result["textTruncated"] as? Bool == true && result["textLimit"] as? Int == 16384)
        #expect((result["note"] as? String)?.contains("16384 of 20000") == true)
        #expect(WebReadCommand.reads.last?.expression.contains("slice(0, \(WebReadCommand.textLimit))") == true)
        // A value of the wrong type refuses the answer.
        #expect(throws: CommandFailure.self) { try WebReadCommand.Reading(["title": 1, "url": "", "readyState": "", "textLength": 0, "text": ""]) }
        #expect(throws: CommandFailure.self) { try WebReadCommand.Reading(["title": "", "url": "", "readyState": "", "textLength": true, "text": ""]) }
        // An empty page's length, 0, as the page's JSON answer decodes it, is a
        // number and not a boolean (a new Safari tab, 2026-11-28).
        let decoded = try #require(try JSONSerialization.jsonObject(with: Data(#"{"title":"","url":"about:blank","readyState":"complete","textLength":0,"text":""}"#.utf8)) as? [String: Any])
        #expect(try WebReadCommand.Reading(decoded).textLength == 0)
        let flag = try #require(try JSONSerialization.jsonObject(with: Data(#"{"title":"","url":"","readyState":"","textLength":false,"text":""}"#.utf8)) as? [String: Any])
        #expect(throws: CommandFailure.self) { try WebReadCommand.Reading(flag) }
    }

    // MARK: Parser, plans, MCP and batch

    @Test func aPhysicalDeviceIsRefusedBeforeAnythingIsContacted() throws {
        for arguments in [["web", "pages", "--device", "00008110-000A11112222801E"],
                          ["web", "read", "com.apple.mobilesafari", "--device", "00008110-000A11112222801E", "--dry-run"]] {
            let failure = try #require(throws: CommandFailure.self) { try CLI.parse(arguments, environment: [:]) }
            #expect(failure.code == .usage && failure.inputSent == .none && failure.description.contains("not built"))
            #expect(CommandFailure.exitCode(for: failure) == 64)
        }
    }

    @Test(arguments: [["web", "read", "0"], ["web", "read", "a b"], ["web", "read", "com.example", "x"], ["web", "read", "com.example", "01"],
                      ["web", "read"], ["web", "pages", "extra"], ["web", "read", "com.example", "1", "2"], ["web", "read", "--expression", "1+1", "com.example"]])
    func malformedOperandsAreUsageErrors(_ words: [String]) throws {
        let failure = try #require(throws: CommandFailure.self) { try CLI.parse(words + ["--simulator", Self.simulator], environment: [:]) }
        #expect(failure.code == .usage)
    }

    @Test func requestsAreReadOnlyObservations() throws {
        let pages = try request(["web", "pages", "--simulator", Self.simulator])
        let read = try request(["web", "read", "com.apple.mobilesafari", "1", "--simulator", Self.simulator])
        let expectedPages = CommandRequest.webPages(try WebPagesCommand(Self.target))
        let expectedRead = CommandRequest.webRead(try WebReadCommand(Self.target, application: "com.apple.mobilesafari", page: "1"))
        #expect(pages == expectedPages && read == expectedRead)
        for request in [pages, read] {
            #expect(request.isReadOnly)
            #expect(request.addressed?.platform == "simulator" && request.addressed?.device == Self.simulator)
        }
        #expect(pages.signalContext == nil && read.signalContext != nil)
    }

    @Test func dryRunPlansNameTheReadsAndTouchNothing() async throws {
        let service = CommandService()
        let pages = try Self.object(try await service.run(["web", "pages", "--simulator", Self.simulator, "--dry-run"]))
        #expect(pages["operation"] as? String == "web-pages" && pages["readOnly"] as? Bool == true)
        #expect((pages["socket"] as? [String: Any])?["arguments"] as? [String] == ["simctl", "getenv", Self.simulator, "RWI_LISTEN_SOCKET"])
        let messages = try #require(pages["messages"] as? [String])
        let opensSession = messages.contains { message in message.hasPrefix("_rpc_forwardSocketSetup:") }
        #expect(!opensSession)
        let read = try Self.object(try await service.run(["web", "read", "com.apple.mobilesafari", "--simulator", Self.simulator], dryRun: true))
        #expect(read["operation"] as? String == "web-read" && (read["application"] as? [String: Any])?["bundleIdentifier"] as? String == "com.apple.mobilesafari")
        let reads = try #require(read["reads"] as? [[String: String]])
        let expressions = reads.compactMap { entry in entry["expression"] }
        #expect(expressions == WebReadCommand.reads.map(\.expression))
        #expect((read["messages"] as? [String])?.last == "_rpc_forwardDidClose:")
    }

    @Test func theMCPToolsMapOntoTheCommandsAndCarryNoScript() throws {
        let list = try #require(MCPTools.definitions.first { $0.name == "list_web_pages" })
        let read = try #require(MCPTools.definitions.first { $0.name == "read_web_page" })
        #expect(list.readOnly && read.readOnly)
        let listed = try list.command(["device": .string(Self.simulator)])
        #expect(listed == ["web", "pages", "--simulator=\(Self.simulator)"])
        #expect(summary(try request(listed)) == ["simulator", Self.simulator, "web-pages"])
        let onePage = try read.command(["device": .string(Self.simulator), "application": .string("com.apple.mobilesafari"), "page": .int(2)])
        #expect(summary(try request(onePage)) == ["simulator", Self.simulator, "web-read", "com.apple.mobilesafari", "2"])
        let onlyPage = try read.command(["device": .string(Self.simulator), "application": .string("90308")])
        #expect(summary(try request(onlyPage)) == ["simulator", Self.simulator, "web-read", "90308"])
        // No field through which a caller could hand the page a script.
        #expect(Set(read.fields.map(\.name)) == ["device", "application", "page"])
        #expect(throws: (any Error).self) { try read.command(["device": .string(Self.simulator), "application": .string("a"), "expression": .string("1")]) }
    }

    @Test func bothAreBatchSteps() throws {
        let batch = try BatchCommand(target: Self.target, steps: [["web", "pages"], ["web", "read", "com.apple.mobilesafari"], ["tree"]])
        #expect(batch.requests.count == 3)
        #expect(summary(batch.requests[1]) == ["simulator", Self.simulator, "web-read", "com.apple.mobilesafari"])
        #expect(CommandRequest.batch(batch).signalContext == "batch")
        let readOnly = try BatchCommand(target: Self.target, steps: [["web", "pages"], ["web", "read", "com.apple.mobilesafari"]])
        #expect(CommandRequest.batch(readOnly).isReadOnly)
        #expect(throws: CommandFailure.self) { try BatchCommand(target: Target(platform: .physical, identifier: "00008110-000A11112222801E"), steps: [["web", "pages"]]) }
    }
}
