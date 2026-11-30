import Foundation
import MCP
import Testing
@testable import Manzanero

struct DirectPhysicalAccessibilityTests {
    @Test func foregroundCaptureBracketsTreeWithProcessAndDisplayChecks() throws {
        let fixture = AccessibilitySessionTests()
        for failure in ["none", "pid-changed", "display-changed"] {
            let after: Int32 = failure == "pid-changed" ? 43 : 42
            let wire = AccessibilitySessionTests.Transport([try fixture.reply(1, value: NSNumber(value: 26)), try fixture.reply(2),
                try fixture.reply(3), try fixture.callback(kind: 4, rootID: 1),
                try fixture.reply(4), try fixture.callback(kind: 6, rootID: 5),
                try fixture.reply(5), try fixture.callback(kind: 1, rootID: 1),
                try fixture.reply(6), try fixture.callback(kind: 2, attribute: 52, rootID: 1, nativeSnapshot: true),
                try fixture.reply(7), try fixture.callback(kind: 1, rootID: 1),
                try fixture.reply(8), try fixture.callback(kind: 4, pid: after, rootID: 1),
                try fixture.reply(9), try fixture.callback(kind: 6, pid: after, rootID: 7),
                try fixture.reply(10)])
            var queries = 0
            let capture = {
                try DirectPhysicalAccessibility.capture(device: "fixture", resolved: UUID().uuidString, pid: nil,
                    session: AccessibilitySession(transport: wire), display: {
                        queries += 1
                        return try AccessibilityDisplay(AccessibilityDisplayTests.data(scale: queries == 2 && failure == "display-changed" ? 2 : 3))
                    })
            }
            if failure == "none" {
                let tree = try #require(JSONSerialization.jsonObject(with: capture()) as? [String: Any])
                #expect((tree["application"] as? [String: Any])?["selection"] as? String == "frontmost")
                #expect((tree["application"] as? [String: Any])?["pid"] as? Int == 42)
                #expect((tree["display"] as? [String: Any])?["pointScale"] as? Int == 3)
                #expect(tree["nodeCount"] as? Int == 1)
            } else {
                let error = try #require(#expect(throws: CommandFailure.self) { try capture() })
                let stage = failure == "pid-changed" ? "selection-recheck" : "display-recheck"
                #expect(error.description.contains(". AX tree stage=\(stage). Subscription cleanup:"))
            }
            #expect(queries == (failure == "pid-changed" ? 1 : 2))
            #expect(wire.closed && wire.incoming.isEmpty)
            // Only read request types 4/6/1/2/1/4/6; never type 7 actions.
            let requests = try wire.outgoing.filter { $0.kind == .invocation }.compactMap { message -> AccessibilityArchiveValue? in
                guard try KeyedArchiveInspector.decodeProtocol(message.object) == .string("processDataFromHost:") else { return nil }
                return try KeyedArchiveInspector.decodeProtocol(message.archiveArgument())
            }
            #expect(requests.count == 7)
            for request in requests {
                guard case .object(_, let fields) = request else { Issue.record("Missing request"); continue }
                #expect([1, 2, 4, 6].contains(fields["requestType"]?.unsignedInteger ?? 0))
            }
        }
    }
    /// A failed tree names the step it failed in: the wire of the foreground
    /// capture above, cut after `answers` messages, fails at each step in turn.
    @Test(arguments: [(-1, "display"), (1, "start"), (2, "select-process"), (4, "select-process"), (6, "application"),
                      (8, "snapshot"), (10, "application-recheck"), (12, "selection-recheck"), (14, "selection-recheck")])
    func aFailedTreeNamesItsStage(answers: Int, stage: String) throws {
        let fixture = AccessibilitySessionTests()
        let all = [try fixture.reply(1, value: NSNumber(value: 26)), try fixture.reply(2),
            try fixture.reply(3), try fixture.callback(kind: 4, rootID: 1),
            try fixture.reply(4), try fixture.callback(kind: 6, rootID: 5),
            try fixture.reply(5), try fixture.callback(kind: 1, rootID: 1),
            try fixture.reply(6), try fixture.callback(kind: 2, attribute: 52, rootID: 1, nativeSnapshot: true),
            try fixture.reply(7), try fixture.callback(kind: 1, rootID: 1),
            try fixture.reply(8), try fixture.callback(kind: 4, rootID: 1),
            try fixture.reply(9), try fixture.callback(kind: 6, rootID: 7)]
        let wire = AccessibilitySessionTests.Transport(Array(all.prefix(max(answers, 0))))
        let failure = try #require(#expect(throws: CommandFailure.self) {
            try DirectPhysicalAccessibility.capture(device: "fixture", resolved: UUID().uuidString, pid: nil,
                session: AccessibilitySession(transport: wire), display: {
                    if answers < 0 { throw CommandFailure(.transportFailed, "Fixture display query failed.", inputSent: .none) }
                    return try AccessibilityDisplay(AccessibilityDisplayTests.data(scale: 3))
                })
        })
        #expect(failure.description.hasPrefix("Direct physical tree failed: "))
        #expect(failure.description.contains(" AX tree stage=\(stage). Subscription cleanup: "))
        #expect(failure.inputSent == .none && wire.closed)
    }

    /// A usage error raised before the device is asked anything names no stage.
    @Test func aRefusedPIDNamesNoStage() throws {
        let failure = try #require(#expect(throws: CommandFailure.self) {
            try DirectPhysicalAccessibility.capture(device: "fixture", resolved: UUID().uuidString, pid: 0,
                session: AccessibilitySession(transport: AccessibilitySessionTests.Transport([])))
        })
        #expect(failure.description.contains("Application PID must be positive.") && !failure.description.contains("stage="))
    }

    @Test func nativePipelineRejectsInvalidPIDsBeforeAnyQueryAndRetainsCleanupUncertainty() async throws {
        for operands in [["0"], ["-1"], ["42", "extra"]] {
            await #expect(throws: CommandFailure.self) {
                try await DirectPhysicalAccessibility.executeNativeRSD(.init(device: "fixture", operation: "tree", operands: operands),
                    query: { _ in Issue.record("Invalid native tree queried"); return Data() })
            }
        }
        let bytes = try DirectPhysicalAccessibility.capture(device: "fixture", resolved: UUID().uuidString, pid: 42,
            session: AccessibilitySession(transport: wire()))
        let annotated = try DirectPhysicalAccessibility.annotateNativeCleanup(bytes,
            release: .init(confirmed: false, status: "unconfirmed", diagnostic: "Fixture release lost"))
        let root = try #require(JSONSerialization.jsonObject(with: annotated) as? [String: Any])
        #expect((root["cleanup"] as? [String: Any])?["confirmed"] as? Bool == true)
        #expect((root["connectionCleanup"] as? [String: Any])?["confirmed"] as? Bool == false)
        #expect((root["connectionCleanup"] as? [String: Any])?["diagnostic"] as? String == "Fixture release lost")
        #expect(root["transport"] as? String == "apple-network-rsd")
    }
    func wire(afterRoot: UInt64 = 1, validSnapshot: Bool = true, cleanup: Bool = true) throws -> AccessibilitySessionTests.Transport {
        let fixture = AccessibilitySessionTests()
        var incoming = [try fixture.reply(1, value: NSNumber(value: 26)), try fixture.reply(2),
            try fixture.callback(kind: 1, rootID: 1), try fixture.reply(3), try fixture.reply(4),
            try fixture.callback(kind: 2, attribute: 52, rootID: 1, nativeSnapshot: validSnapshot)]
        if validSnapshot { incoming += [try fixture.callback(kind: 1, rootID: afterRoot), try fixture.reply(5)] }
        if cleanup { incoming.append(try fixture.reply(validSnapshot ? 6 : 5)) }
        return AccessibilitySessionTests.Transport(incoming)
    }

    @Test func captureRechecksRootAndEncodesAnHonestObservation() throws {
        let transport = try wire()
        let bytes = try DirectPhysicalAccessibility.capture(device: "fixture", resolved: UUID().uuidString, pid: 42,
            session: AccessibilitySession(transport: transport))
        let value = try #require(try JSONSerialization.jsonObject(with: bytes) as? [String: Any])
        #expect(value["format"] as? String == "accessibility-tree" && value["nodeCount"] as? Int == 1)
        #expect(value["parsedHierarchy"] as? Bool == true && value["atomic"] as? Bool == false)
        #expect(value["rootStabilityScope"] as? String == "application-identity")
        #expect((value["application"] as? [String: Any])?["selection"] as? String == "explicit-pid")
        #expect((value["cleanup"] as? [String: Any])?["subscriptionStop"] as? String == "acknowledged")
        #expect(transport.closed && transport.incoming.isEmpty)
        #expect(String(decoding: bytes, as: UTF8.self).contains("objectID") == false)
    }

    /// An Apple TV's external display: no backlight state, and `off` in it
    /// says nothing (`DeviceUIReadiness.isExternal`).
    static func externalDisplay() throws -> Data {
        let display: [String: Any] = ["primary": true, "backlightState": "off", "type": ["external": [String: Any]()],
            "bounds": [[0, 0], [3840, 2160]], "currentOrientation": "rot0", "nativeOrientation": "rot0",
            "displayId": 1, "pointScale": 1]
        return try JSONSerialization.data(withJSONObject: ["info": ["outcome": "success"], "result": ["displays": [display]]])
    }

    /// A --pid tree reads the display once and reports it, with no
    /// foreground selection or recheck (no request type 6, no second display
    /// read). A read that fails or cannot tell whether the display is awake
    /// leaves the tree without `display`, says why, and still returns the
    /// tree; an external display reads as it is.
    @Test(arguments: ["activeOn", "unknown", "failed", "external"])
    func aPIDTreeReportsTheDisplayWithoutSelectingByIt(_ backlight: String) throws {
        let transport = try wire()
        var queries = 0
        let bytes = try DirectPhysicalAccessibility.capture(device: "fixture", resolved: UUID().uuidString, pid: 42,
            session: AccessibilitySession(transport: transport), display: {
                queries += 1
                switch backlight {
                case "failed": throw CommandFailure(.transportFailed, "Fixture display query failed.", inputSent: .none)
                case "external": return try AccessibilityDisplay(Self.externalDisplay())
                default: return try AccessibilityDisplay(AccessibilityDisplayTests.data(scale: 3, backlight: backlight))
                }
            })
        let value = try #require(try JSONSerialization.jsonObject(with: bytes) as? [String: Any])
        #expect(queries == 1 && value["nodeCount"] as? Int == 1)
        #expect((value["application"] as? [String: Any])?["selection"] as? String == "explicit-pid")
        #expect((value["limitations"] as? [String])?.first?.hasPrefix("Explicit PID may identify a background app.") == true)
        switch backlight {
        case "activeOn":
            let display = try #require(value["display"] as? [String: Any])
            #expect(display["pointScale"] as? Int == 3 && (display["bounds"] as? [String: Any])?["width"] as? Int == 375)
            #expect(value["displayUnavailable"] == nil)
        case "external":
            let display = try #require(value["display"] as? [String: Any])
            #expect((display["bounds"] as? [String: Any])?["width"] as? Int == 1920 && value["displayUnavailable"] == nil)
        case "failed":
            #expect(value["display"] == nil)
            #expect((value["displayUnavailable"] as? String)?.contains("Fixture display query failed.") == true)
        default:
            #expect(value["display"] == nil)
            #expect((value["displayUnavailable"] as? String)?.contains("awake state is unknown") == true)
        }
        let requests = try transport.outgoing.filter { $0.kind == .invocation }.compactMap { message -> AccessibilityArchiveValue? in
            guard try KeyedArchiveInspector.decodeProtocol(message.object) == .string("processDataFromHost:") else { return nil }
            return try KeyedArchiveInspector.decodeProtocol(message.archiveArgument())
        }
        #expect(requests.count == 3)
        for request in requests {
            guard case .object(_, let fields) = request else { Issue.record("Missing request"); continue }
            #expect([1, 2].contains(fields["requestType"]?.unsignedInteger ?? 0))
        }
        #expect(transport.closed && transport.incoming.isEmpty)
    }

    /// A display known to be off (backlight `off`) refuses a --pid tree as it
    /// refuses a foreground tree: the same text, code and inputSent, at
    /// stage=display, before any accessibility request. On the iPhone 13 mini
    /// on 2026-11-28 a --pid tree on a dark phone got no snapshot at all.
    @Test func aPIDTreeOnADisplayKnownOffIsRefusedAsAForegroundTree() throws {
        func refusal(pid: Int32?) throws -> (CommandFailure, AccessibilitySessionTests.Transport) {
            let transport = AccessibilitySessionTests.Transport([])
            let failure = try #require(#expect(throws: CommandFailure.self) {
                try DirectPhysicalAccessibility.capture(device: "fixture", resolved: UUID().uuidString, pid: pid,
                    session: AccessibilitySession(transport: transport), display: {
                        try AccessibilityDisplay(AccessibilityDisplayTests.data(scale: 3, backlight: "off"))
                    })
            })
            return (failure, transport)
        }
        let (explicit, transport) = try refusal(pid: 42)
        let (foreground, _) = try refusal(pid: nil)
        #expect(explicit.description == foreground.description)
        #expect(explicit.code == .displayOff && foreground.code == .displayOff)
        #expect(explicit.inputSent == .none && foreground.inputSent == .none && explicit.action == foreground.action)
        #expect(explicit.description.hasPrefix("Direct physical tree failed: Primary display is off or its awake state is unknown."))
        #expect(explicit.description.contains(" AX tree stage=display. Subscription cleanup: "))
        #expect(transport.closed && transport.outgoing.filter { $0.kind == .invocation }.isEmpty)
    }

    @Test func changedRootsAndMalformedSnapshotsNeverReturnAPartialTree() throws {
        for (transport, stage) in [(try wire(afterRoot: 2), "application-recheck"), (try wire(validSnapshot: false), "normalize")] {
            let failure = try #require(#expect(throws: CommandFailure.self) {
                try DirectPhysicalAccessibility.capture(device: "fixture", resolved: UUID().uuidString, pid: 42,
                    session: AccessibilitySession(transport: transport))
            })
            #expect(failure.description.contains(" AX tree stage=\(stage). "))
            #expect(transport.closed)
        }
    }

    @Test func cleanupLossDoesNotBecomeConfirmedTeardown() throws {
        let transport = try wire(cleanup: false)
        let bytes = try DirectPhysicalAccessibility.capture(device: "fixture", resolved: UUID().uuidString, pid: 42,
            session: AccessibilitySession(transport: transport))
        let value = try #require(try JSONSerialization.jsonObject(with: bytes) as? [String: Any])
        let cleanup = try #require(value["cleanup"] as? [String: Any])
        #expect(cleanup["confirmed"] as? Bool == false && cleanup["subscriptionStop"] as? String == "unconfirmed")
        #expect(cleanup["diagnostic"] as? String != nil && transport.closed)
    }

    @Test func cliAndMCPDryRunsShareTheOptInRouteWithoutQuerying() async throws {
        let tool = try #require(MCPTools.definitions.first { $0.name == "get_ui_tree" })
        let args = try tool.command(["platform": "physical", "device": "fixture", "pid": 42])
        #expect(args == ["tree", "--device=fixture", "--pid=42"])
        #expect(try tool.command(["device": "fixture"]) == ["tree", "--device=fixture"])
        let service = CommandService(readinessQuery: { _ in Issue.record("Dry run queried a device"); return Data() })
        let cli = try await service.run(["tree", "--pid", "42", "--device", "fixture"], dryRun: true)
        let mcp = try await MCPTools.call(name: "get_ui_tree", arguments: ["device": "fixture", "pid": 42]) {
            try await service.run($0, dryRun: true)
        }
        #expect(mcp.isError == false && mcp.structuredContent?.objectValue?["result"]?.objectValue?["pid"] == 42)
        let plan = try #require(try JSONSerialization.jsonObject(with: cli.data) as? [String: Any])
        #expect(plan["liveVerified"] as? Bool == false && plan["executable"] == nil)
        let foreground = try await service.run(["tree", "--device", "fixture"], dryRun: true)
        let foregroundPlan = try #require(JSONSerialization.jsonObject(with: foreground.data) as? [String: Any])
        #expect(foregroundPlan["pid"] is NSNull)
        for invalid in [["tree", "--pid", "0", "--simulator", "fixture"],
                        ["tree", "--pid", "0", "--device", "fixture"]] {
            await #expect(throws: CommandFailure.self) { try await service.run(invalid, dryRun: true) }
        }
    }
}
