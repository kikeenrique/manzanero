import Foundation
import MCP
import Testing
@testable import Manzanero

/// `hit <x> <y>`: parsing, the answer and how it is compared with the tree,
/// the refusals, the plan, and that it is an observation everywhere.
struct HitTestTests {
    typealias Value = AccessibilityArchiveValue
    typealias Fixture = TapIfHiddenTests.Session
    static let simulator = TapIfHiddenTests.simulator
    static let device = TapIfHiddenTests.device

    /// One application (pid 42) with a row (object 2) in its tree. The hit
    /// test answers `answer`, whose live attributes are `live`.
    final class Session: AccessibilityExchange {
        var answer: (id: UInt64, pid: Int32) = (2, 42)
        var live: [String: Value] = ["3": .string("Row"), "25": .string("fixture.row"), "21": Fixture.rect(10, 20, 30, 40),
                                     "27": .boolean(true), "32": .boolean(true)]
        var value: Value? = .string("On")
        var window: (width: Double, height: Double)?
        var hits: [(x: Double, y: Double)] = []
        var actions = 0
        var platform: AccessibilityPlatform { .physical }

        func start() throws {}
        func application(pid: Int32) throws -> AccessibilityRequest.Token { try AccessibilityResponse.token(Fixture.token(1, pid: pid)) }
        func foregroundProcess(_ display: AccessibilityDisplay) throws -> AccessibilityRequest.Token {
            try AccessibilityResponse.token(Fixture.token(5, pid: 42))
        }
        func hit(x: Double, y: Double) throws -> AccessibilityRequest.Token {
            hits.append((x, y))
            return try AccessibilityResponse.token(Fixture.token(answer.id, pid: answer.pid))
        }
        func snapshot(_ token: AccessibilityRequest.Token) throws -> Value {
            let row = Fixture.record(2, pid: token.pid, attributes: ["2001": .string("Row"), "5019": .string("fixture.row"),
                "2003": Fixture.rect(10, 20, 30, 40), "2004": .unsigned(1 << 6), "2025": .boolean(true)])
            var root: [String: Value] = ["2001": .string("App"), "2025": .boolean(true)]
            if let window { root["2003"] = Fixture.rect(0, 0, window.width, window.height) }
            return Fixture.record(1, pid: token.pid, attributes: root, children: [row])
        }
        func attributes(_ attributes: [Int], of token: AccessibilityRequest.Token) throws -> Value {
            if attributes == [AccessibilityRequest.valueAttribute] {
                guard let value else { throw CommandFailure(.toolFailed, "no value", inputSent: .none) }
                return .dictionary(["53": value])
            }
            return .dictionary(live)
        }
        func performAction(_ token: AccessibilityRequest.Token, action: AccessibilityRequest.Action, onSubmission: () -> Void) throws -> Bool {
            actions += 1
            return true
        }
        func close() -> AccessibilitySession.Cleanup { .notSubscribed }
    }

    static func run(_ session: Session, _ operands: [String] = ["0.1", "0.05"],
                    display: () throws -> AccessibilityDisplay = { try AccessibilityDisplay(AccessibilityDisplayTests.data()) }) throws -> [String: Any] {
        let data = try HitTest(operands).execute(device: "fixture", resolved: "uuid", session: session, display: display)
        return try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    @Test func parsesNormalizedCoordinatesAndAnOptionalPid() throws {
        let hit = try HitTest(["0.25", "1", "42"])
        #expect(hit.x == 0.25 && hit.y == 1 && hit.pid == 42)
        #expect(try HitTest(["0", "0.5"]).pid == nil)
        for bad in [["0.5"], ["1.5", "0.5"], ["nan", "0.5"], ["0.5", "0.5", "0"], ["0.5", "0.5", "x"], ["0.5", "0.5", "1", "2"]] {
            let failure = #expect(throws: CommandFailure.self) { _ = try HitTest(bad) }
            #expect(failure?.code == .usage, "\(bad)")
        }
        let request = try CLI.invocation(["hit", "0.5", "0.25", "--pid", "42", "--device", Self.device]).request
        #expect(request == .physicalInput(try CoreDeviceInput.validated(device: Self.device, operation: "hit", operands: ["0.5", "0.25", "42"])))
        #expect(request.isReadOnly && request.addressed?.operation == "hit")
        let simulated = try CLI.invocation(["hit", "0.5", "0.25", "--simulator", Self.simulator]).request
        #expect(simulated.isReadOnly)
        if case .simulatorInput(let input) = simulated { #expect(input.isObservation) } else { Issue.record("not a simulator input") }
        #expect(CommandService.nativeObservations.contains("hit") && CommandService.observationOperations.contains("hit"))
        #expect(throws: CommandFailure.self) { _ = try CLI.invocation(["hit", "2", "0.5", "--simulator", Self.simulator]) }
    }

    @Test func reportsTheAnsweringElementAndThatItIsInTheTree() throws {
        let session = Session()
        let result = try Self.run(session)
        // The point in interface points (375 x 812), as touch maps it.
        #expect(session.hits.count == 1 && abs(session.hits[0].x - 37.5) < 1e-9 && abs(session.hits[0].y - 40.6) < 1e-9)
        #expect(session.actions == 0 && result["sent"] as? Bool == false && result["readOnly"] as? Bool == true)
        let element = try #require(result["element"] as? [String: Any])
        #expect(element["label"] as? String == "Row" && element["identifier"] as? String == "fixture.row" && element["value"] as? String == "On")
        #expect(element["traitNames"] as? [String] == ["staticText"] && element["pid"] as? Int == 42 && element["handle"] as? String == "ax:42:2")
        #expect((element["frame"] as? [String: Any])?["width"] as? Double == 30)
        #expect(result["inApplicationTree"] as? Bool == true && result["treeMatch"] as? String == "same-object")
        #expect(result["answeredByApplicationProcess"] as? Bool == true && (result["application"] as? [String: Any])?["pid"] as? Int == 42)
    }

    @Test func anotherObjectWithTheRowsFrameAndIdentifierIsTheSameElement() throws {
        let session = Session()
        session.answer = (9, 42)
        session.value = nil
        let result = try Self.run(session)
        #expect(result["inApplicationTree"] as? Bool == true && result["treeMatch"] as? String == "same-element")
        // A value the element does not give is left out, not a failure.
        #expect((result["element"] as? [String: Any])?["value"] == nil)
    }

    @Test func aCoveringElementOrAnotherProcessIsNotInTheTree() throws {
        let covering = Session()
        covering.answer = (7, 42)
        covering.live = ["3": .string("Map"), "21": Fixture.rect(0, 0, 375, 812), "27": .boolean(true), "32": .boolean(true)]
        let map = try Self.run(covering)
        #expect(map["inApplicationTree"] as? Bool == false && map["treeMatch"] as? String == "none")
        #expect(map["answeredByApplicationProcess"] as? Bool == true)
        let element = try #require(map["element"] as? [String: Any])
        #expect(element["label"] as? String == "Map" && element["traitNamesUnavailable"] != nil && element["traitNames"] == nil)
        let overlay = Session()
        overlay.answer = (3, 77)
        let other = try Self.run(overlay)
        #expect(other["inApplicationTree"] as? Bool == false && other["answeredByApplicationProcess"] as? Bool == false)
        #expect((other["note"] as? String)?.contains("another process") == true)
        // With --pid the tree compared is that process's.
        let explicit = try Self.run(Session(), ["0.1", "0.05", "77"])
        #expect((explicit["application"] as? [String: Any])?["selection"] as? String == "explicit-pid" && explicit["inApplicationTree"] as? Bool == false)
        #expect(explicit["foregroundPid"] as? Int == 42)
    }

    @Test func anAppleTVIsAUsageErrorAndAPhysicalIPadsWindowIsSaidNotGuessed() throws {
        let tv = Session()
        let refused = try #require(throws: CommandFailure.self) {
            try Self.run(tv, display: { AccessibilityDisplay(bounds: .init(x: 0, y: 0, width: 1920, height: 1080), displayId: 1, pointScale: 1, orientation: "rot0", focusDriven: true) })
        }
        #expect(refused.code == .usage && refused.inputSent == .none && tv.hits.isEmpty)
        let windowed = Session()
        windowed.window = (400, 300)
        windowed.answer = (9, 42)
        let result = try Self.run(windowed, display: {
            var display = try AccessibilityDisplay(AccessibilityDisplayTests.data(orientation: "rot90"))
            display.windowedApps = true
            return display
        })
        let window = try #require(result["applicationWindow"] as? [String: Any])
        #expect(window["placed"] as? Bool == false && window["reason"] as? String == ApplicationWindow.deviceReason)
        // No frame comparison in a window whose place is not read.
        #expect(result["treeMatch"] as? String == "none" && (result["note"] as? String)?.contains("no frame was compared") == true)
        // The same root on a phone is a letterbox, reported as one.
        let letterboxed = Session()
        letterboxed.window = (400, 375)
        let phone = try Self.run(letterboxed, display: { try AccessibilityDisplay(AccessibilityDisplayTests.data(orientation: "rot90")) })
        #expect((phone["letterboxOffset"] as? [String: Any])?["dx"] as? Double == 206 && phone["applicationWindow"] == nil)
    }

    @Test func dryRunPlansWithoutContactingTheDeviceAndBatchAndMCPCarryIt() async throws {
        let service = CommandService(readinessQuery: { _ in Issue.record("Dry run queried a device"); return Data() })
        for target in [["--device", Self.device], ["--simulator", Self.simulator]] {
            let plan = TapIfHiddenTests.object(try await service.run(["hit", "0.5", "0.25"] + target, dryRun: true))
            #expect(plan["operation"] as? String == "hit" && plan["readOnly"] as? Bool == true)
            #expect(plan["deviceLease"] as? String == "not taken (observation)" && plan["y"] as? Double == 0.25)
        }
        let batch = try BatchCommand(target: Target(platform: .simulator, identifier: Self.simulator), steps: [["hit", "0.5", "0.5"], ["tree"]])
        #expect(batch.requests.count == 2 && CommandRequest.batch(batch).isReadOnly)
        let tool = try #require(MCPTools.definitions.first { $0.name == "hit_test" })
        #expect(tool.readOnly)
        #expect(try tool.command(["device": .string(Self.device), "x": 0.5, "y": 0.25, "pid": 42])
                == ["hit", "--device=\(Self.device)", "--pid=42", "--", "0.5", "0.25"])
        #expect(try tool.command(["platform": "simulator", "device": .string(Self.simulator), "x": 0, "y": 1])
                == ["hit", "--simulator=\(Self.simulator)", "--", "0", "1"])
    }
}
