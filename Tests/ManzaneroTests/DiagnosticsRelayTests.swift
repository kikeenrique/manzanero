import Darwin
import Foundation
import Testing
@testable import Manzanero

/// The diagnostics relay client: the one request it sends, that nothing else
/// can be sent, and its framing against a scripted service on a socket pair.
/// The service also restarts, shuts down and sleeps a device, which is why
/// these tests hold the request byte for byte.
struct DiagnosticsRelayTests {
    static let sources = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../Sources").standardized

    @Test func theOneRequestIsTheIORegistryReadOfThePowerSource() throws {
        #expect(DiagnosticsRelay.powerSourceRequest == ["Request": "IORegistry", "EntryClass": "IOPMPowerSource"])
        let frame = DiagnosticsRelay.powerSourceRequestFrame
        let length = frame.prefix(4).reduce(0) { $0 << 8 | Int($1) }
        #expect(length == frame.count - 4)
        let sent = try #require(try PropertyListSerialization.propertyList(from: frame.dropFirst(4), format: nil) as? [String: String])
        #expect(sent == ["Request": "IORegistry", "EntryClass": "IOPMPowerSource"])
    }

    /// The service's end of a socket pair, with its reply written before the
    /// client runs (it fits the socket's buffer), and everything the client
    /// wrote read back once the client has closed its end. No thread, no wait.
    static func exchange(reply: Data?, hangUp: Bool = false) throws -> (result: Result<[String: Any], Error>, sent: Data) {
        var pair: [Int32] = [0, 0]
        precondition(socketpair(AF_UNIX, SOCK_STREAM, 0, &pair) == 0)
        let service = pair[1]
        defer { close(service) }
        if let reply { _ = reply.withUnsafeBytes { write(service, $0.baseAddress!, reply.count) } }
        if hangUp { shutdown(service, SHUT_WR) }
        let relay = DiagnosticsRelay(taking: pair[0])
        let result = Result { try relay.readPowerSource() }
        var sent = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while true {
            let got = read(service, &buffer, buffer.count)
            if got <= 0 { break }
            sent.append(contentsOf: buffer[0..<got])
        }
        return (result, sent)
    }

    static func frame(_ plist: Any, format: PropertyListSerialization.PropertyListFormat = .xml) throws -> Data {
        let body = try PropertyListSerialization.data(fromPropertyList: plist, format: format, options: 0)
        var length = UInt32(body.count).bigEndian
        return Data(bytes: &length, count: 4) + body
    }

    @Test(arguments: [PropertyListSerialization.PropertyListFormat.xml, .binary])
    func theRequestIsSentOnceAndTheReplyIsRead(_ format: PropertyListSerialization.PropertyListFormat) throws {
        let reply: [String: Any] = ["Status": "Success", "Diagnostics": ["IORegistry": ["CycleCount": 724, "BatteryInstalled": true]]]
        let (result, sent) = try Self.exchange(reply: try Self.frame(reply, format: format))
        // Exactly the one frame and nothing after it, and the connection closed.
        #expect(sent == DiagnosticsRelay.powerSourceRequestFrame)
        let answer = try result.get()
        #expect(answer["Status"] as? String == "Success")
        let entry = (answer["Diagnostics"] as? [String: Any])?["IORegistry"] as? [String: Any]
        #expect(entry?["CycleCount"] as? Int == 724)
    }

    @Test func aServiceThatHangsUpIsAFailureAfterTheOneRequest() throws {
        let (result, sent) = try Self.exchange(reply: nil, hangUp: true)
        #expect(sent == DiagnosticsRelay.powerSourceRequestFrame)
        #expect(throws: CommandFailure.self) { try result.get() }
        if case .failure(let error as CommandFailure) = result { #expect(error.code == .transportFailed) }
    }

    @Test func aReplyLengthOutOfBoundsIsNotRead() throws {
        var huge = UInt32(DiagnosticsRelay.maximumReplyBytes + 1).bigEndian
        let (result, _) = try Self.exchange(reply: Data(bytes: &huge, count: 4))
        if case .failure(let error as CommandFailure) = result { #expect(error.code == .transportFailed) } else { Issue.record("accepted \(result)") }
        var zero = UInt32(0).bigEndian
        let (empty, _) = try Self.exchange(reply: Data(bytes: &zero, count: 4))
        if case .failure(let error as CommandFailure) = empty { #expect(error.code == .transportFailed) } else { Issue.record("accepted \(empty)") }
    }

    @Test func aReplyThatIsNotADictionaryIsRefused() throws {
        let (result, _) = try Self.exchange(reply: try Self.frame(["Success"]))
        if case .failure(let error as CommandFailure) = result { #expect(error.code == .transportFailed) } else { Issue.record("accepted \(result)") }
    }

    @Test func aClosedClientSendsNothingMore() throws {
        var pair: [Int32] = [0, 0]
        precondition(socketpair(AF_UNIX, SOCK_STREAM, 0, &pair) == 0)
        defer { close(pair[1]) }
        let relay = DiagnosticsRelay(taking: pair[0])
        relay.close()
        #expect(throws: CommandFailure.self) { try relay.readPowerSource() }
    }

    /// Every source file of the package, by path relative to `Sources`.
    static func sourceFiles() throws -> [String: String] {
        var files: [String: String] = [:]
        let enumerator = try #require(FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil))
        for case let url as URL in enumerator where ["swift", "m", "h", "c"].contains(url.pathExtension) {
            files[String(url.standardized.path.dropFirst(sources.path.count + 1))] = try String(contentsOf: url, encoding: .utf8)
        }
        return files
    }

    /// The request is a constant and the only path to the service: no other
    /// request name, entry class, entry name or plane appears where the
    /// service is spoken to, the service is opened in one place with its name
    /// fixed there, and the bytes written are the constant frame alone.
    @Test func noOtherRequestCanReachTheService() throws {
        let files = try Self.sourceFiles()
        let client = try #require(files["Manzanero/DiagnosticsRelay.swift"])
        let bridge = try #require(files["AppleDeviceBridge/AppleAccessibilityShim.m"])
        for name in ["Restart", "Shutdown", "Sleep", "MobileGestalt", "GasGauge", "NAND", "WiFi", "All", "Goodbye",
                     "CurrentPlane", "EntryName", "AppleSmartBatteryPack"] {
            #expect(!client.contains("\"\(name)\""), "\(name) in DiagnosticsRelay.swift")
            #expect(!bridge.contains("\"\(name)\""), "\(name) in the bridge")
        }
        #expect(client.components(separatedBy: "\"Request\"").count == 2, "one Request key, in the constant")
        #expect(client.components(separatedBy: "\"EntryClass\"").count == 2, "one EntryClass key, in the constant")
        // Every write is of the constant frame.
        let writes = client.components(separatedBy: "try write(").dropFirst()
        #expect(writes.count == 1)
        #expect(writes.allSatisfy { $0.hasPrefix("Self.powerSourceRequestFrame,") })
        // The service's name is a constant of one bridge function, which
        // takes no service, request or entry, and only the client opens it.
        for (path, text) in files {
            if text.contains("com.apple.mobile.diagnostics_relay\"") {
                #expect(["AppleDeviceBridge/AppleAccessibilityShim.m", "Manzanero/DiagnosticsRelay.swift"].contains(path),
                        "the service is named in \(path)")
            }
            // Only the client and the command's environment construct the client.
            if text.contains("DiagnosticsRelay(") && path.hasPrefix("Manzanero/") {
                #expect(["Manzanero/DiagnosticsRelay.swift", "Manzanero/BatteryDiagnosticsCommand.swift"].contains(path),
                        "the relay is constructed in \(path)")
            }
            if text.contains("ADCOpenDiagnosticsRelay(") {
                #expect(["AppleDeviceBridge/AppleAccessibilityShim.m", "AppleDeviceBridge/include/AppleDeviceBridge.h",
                         "Manzanero/DiagnosticsRelay.swift"].contains(path), "the relay is opened in \(path)")
            }
        }
        #expect(bridge.components(separatedBy: "com.apple.mobile.diagnostics_relay\"").count == 2)
        let header = try #require(files["AppleDeviceBridge/include/AppleDeviceBridge.h"])
        #expect(header.contains("int ADCOpenDiagnosticsRelay(const char *remoteUUID, int *descriptor, void **owner, char *error, size_t errorCapacity);"))
    }
}
