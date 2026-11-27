import Foundation
import MCP
import Testing
@testable import Manzanero

/// `fill`: its parsing, its plan and its two routes, against scripted steps.
struct FillCommandTests {
    static let simulator = "11111111-2222-3333-4444-555555555555"
    static let device = "00008110-000A11112222801E"

    static func fill(_ arguments: [String]) throws -> FillCommand {
        guard case .fill(let fill) = try CLI.invocation(["fill"] + arguments).request else {
            throw CommandFailure(.internal, "not a fill", inputSent: .none)
        }
        return fill
    }

    static func data(_ value: [String: Any]) -> Data {
        (try? JSONSerialization.data(withJSONObject: value)) ?? Data()
    }

    /// Runs `fill` against scripted step outputs, recording the requests.
    final class Script: @unchecked Sendable {
        var requests: [CommandRequest] = []
        var answer: (CommandRequest) throws -> Data = { _ in Data("{}".utf8) }
        var watch = false

        func steps() -> FillCommand.Steps {
            FillCommand.Steps(perform: { request in
                self.requests.append(request)
                return CommandOutput(data: try self.answer(request))
            }, settle: {}, isAppleWatch: { self.watch })
        }
    }

    static func operation(_ request: CommandRequest) -> String {
        request.addressed?.operation ?? ""
    }

    @Test func parsesTheSelectorAndBuildsItsSteps() throws {
        let fill = try Self.fill(["--label", "Name", "--index", "2", "--match", "contains", "Año 🚀", "--simulator", Self.simulator])
        #expect(fill.text == "Año 🚀" && !fill.keysOnly && fill.type == nil)
        #expect(fill.selector == ["by": "label", "text": "Name", "index": "2", "match": "contains"])
        #expect(fill.setValue == .simulatorInput(try SimulatorInput(device: Self.simulator, operation: "set-value-label",
                                                                    operands: ["Name", "Año 🚀", "--match", "contains", "--index", "2"])))
        let keys = try Self.fill(["--keys", "--layout", "german", "--id", "field", "Grüße", "--device", Self.device])
        #expect(keys.setValue == nil && keys.layout == "german")
        #expect(keys.type == .physicalInput(try CoreDeviceInput.validated(device: Self.device, operation: "type", operands: ["Grüße", "german"])))
        #expect(keys.selectAll == .physicalInput(try CoreDeviceInput.validated(device: Self.device, operation: "key", operands: ["a", "command"])))
        #expect(keys.keyboardType == nil && keys.resolvedKeyboardType == "iso")
        let typed = try Self.fill(["--keys", "--layout", "latin-american", "--keyboard-type", "ansi", "--id", "field", "|°", "--device", Self.device])
        #expect(typed.resolvedKeyboardType == "ansi")
        #expect(typed.type == .physicalInput(try CoreDeviceInput.validated(device: Self.device, operation: "type", operands: ["|°", "latin-american", "ansi"])))
        let tool = try #require(MCPTools.definitions.first { $0.name == "fill_element" })
        #expect(try tool.command(["device": .string(Self.device), "by": "identifier", "text": "field", "value": "|", "keys": true,
                                  "layout": "latin-american", "keyboard_type": "ansi"]).contains("--keyboard-type=ansi"))
        let handle = try Self.fill(["--handle", "ax:42:00ff", "x", "--device", Self.device])
        #expect(Self.operation(handle.press) == "press-handle")
    }

    @Test func refusesBeforeAnythingIsSent() throws {
        // A layout only with the keys; text the layout cannot type; no selector.
        for arguments in [["--id", "f", "--layout", "us", "x"], ["--id", "f", "--keyboard-type", "ansi", "x"], ["--keys", "--id", "f", "--keyboard-type", "qwerty", "x"],
                          ["--keys", "--id", "f", "a→b"], ["x"], ["--id", "f", "--label", "g", "x"]] {
            let failure = try #require(throws: CommandFailure.self) { try Self.fill(arguments + ["--device", Self.device]) }
            #expect(failure.code == .usage && failure.inputSent == .none)
        }
    }

    @Test func requestRunsUnderTheSignalScopeAndIsNotReadOnly() throws {
        let physical = CommandRequest.fill(try Self.fill(["--id", "f", "x", "--device", Self.device]))
        let simulated = CommandRequest.fill(try Self.fill(["--id", "f", "x", "--simulator", Self.simulator]))
        #expect(physical.signalContext == "physical input" && simulated.signalContext == "simulator input")
        #expect(!physical.isReadOnly && physical.addressed?.operation == "fill" && physical.addressed?.device == Self.device)
        let batch = try BatchCommand(target: Target(platform: .simulator, identifier: Self.simulator), steps: [["fill", "--id", "f", "x"]])
        #expect(Self.operation(batch.requests[0]) == "fill")
    }

    @Test func setValueRouteReportsItsOwnReadBack() async throws {
        let script = Script()
        script.answer = { _ in Self.data(["status": "acknowledged", "valueMatches": true]) }
        let output = try await Self.fill(["--id", "f", "Año", "--simulator", Self.simulator]).run(script.steps())
        let receipt = try #require(try JSONSerialization.jsonObject(with: output.data) as? [String: Any])
        #expect(script.requests.map(Self.operation) == ["set-value-id"])
        #expect(receipt["route"] as? String == "set-value" && receipt["status"] as? String == "filled" && output.exitCode == 0)
        #expect((receipt["readBack"] as? [String: Any])?["valueMatches"] as? Bool == true)

        script.answer = { _ in Self.data(["status": "acknowledged", "valueMatches": false]) }
        let mismatch = try await Self.fill(["--id", "f", "Año", "--simulator", Self.simulator]).run(script.steps())
        let mismatched = try #require(try JSONSerialization.jsonObject(with: mismatch.data) as? [String: Any])
        #expect(mismatched["status"] as? String == "mismatch" && mismatch.exitCode == 1)
        #expect(((mismatched["readBack"] as? [String: Any])?["note"] as? String)?.contains("--keys") == true)

        script.answer = { _ in Self.data(["status": "acknowledged", "valueMatches": NSNull(), "readBack": "masked", "maskedLengthMatches": true]) }
        let masked = try await Self.fill(["--id", "f", "secret", "--simulator", Self.simulator]).run(script.steps())
        #expect(masked.exitCode == 0 && (Self.object(masked)["status"] as? String) == "filled")
    }

    @Test func aFieldThatIsNotSettableIsRefusedWithoutTheKeys() async throws {
        let script = Script()
        script.answer = { _ in
            throw CommandFailure(.targetUnresolved, "Native AX set-value: the target does not report a settable value (request type 3, attribute 53); nothing was sent.", inputSent: .none)
        }
        let failure = await #expect(throws: CommandFailure.self) {
            _ = try await Self.fill(["--id", "f", "x", "--simulator", Self.simulator]).run(script.steps())
        }
        #expect(failure?.inputSent == CommandFailure.InputSent.none && failure?.description.contains("fill --keys") == true)
        #expect(script.requests.count == 1)
    }

    @Test func keysRoutePressesSelectsTypesAndReadsBackByHandle() async throws {
        let script = Script()
        script.answer = { request in
            switch Self.operation(request) {
            case "press-id": Self.data(["status": "accepted", "application": ["pid": 42], "target": ["handle": "ax:42:0a"]])
            case "tree": Self.data(["nodes": [["handle": "ax:42:01", "value": "other"], ["handle": "ax:42:0a", "value": "hello"]]])
            default: Self.data(["status": "dispatched"])
            }
        }
        let output = try await Self.fill(["--keys", "--id", "f", "hello", "--simulator", Self.simulator]).run(script.steps())
        #expect(script.requests.map(Self.operation) == ["press-id", "key", "type", "tree"])
        #expect(script.requests.last == .simulatorInput(try SimulatorInput(device: Self.simulator, operation: "tree", operands: ["42"])))
        let receipt = Self.object(output)
        #expect(receipt["route"] as? String == "keys" && receipt["status"] as? String == "filled" && receipt["layout"] as? String == "us")
        #expect((receipt["steps"] as? [[String: Any]])?.map { $0["step"] as? String } == ["press", "select-all", "type"])

        // The field reads otherwise: mismatch, with what it read.
        let other = try await Self.fill(["--keys", "--id", "f", "hullo", "--simulator", Self.simulator]).run(script.steps())
        #expect(other.exitCode == 1 && (Self.object(other)["readBack"] as? [String: Any])?["readBackValue"] as? String == "hello")
    }

    @Test func keysReadBackComparesAMaskedFieldByLength() throws {
        let fill = try Self.fill(["--keys", "--id", "f", "abc", "--simulator", Self.simulator])
        #expect(fill.compare("•••", handle: "h")["readBack"] as? String == "masked")
        #expect(fill.compare("•••", handle: "h")["maskedLengthMatches"] as? Bool == true)
        #expect(fill.compare("••", handle: "h")["valueMatches"] as? Bool == false)
        #expect(fill.compare(nil, handle: "h")["readBack"] as? String == "not-found")
        #expect(fill.compare(.some(nil), handle: "h")["valueMatches"] as? Bool == false)
        #expect(FillCommand.value(in: Self.data(["nodes": [["handle": "h"]]]), handle: "h") == .some(nil))
    }

    @Test func aFailureAfterThePressSaysInputMayHaveBeenSent() async throws {
        let script = Script()
        script.answer = { request in
            if Self.operation(request) == "key" { throw CommandFailure(.deviceNotReady, "not ready", inputSent: .none) }
            return Self.data(["status": "accepted", "target": ["handle": "h"]])
        }
        let failure = await #expect(throws: CommandFailure.self) {
            _ = try await Self.fill(["--keys", "--id", "f", "x", "--simulator", Self.simulator]).run(script.steps())
        }
        #expect(failure?.inputSent == .possible)
    }

    @Test func anAppleWatchIsRefusedBeforeAnyStep() async throws {
        let script = Script()
        script.watch = true
        await #expect(throws: CommandFailure.self) {
            _ = try await Self.fill(["--id", "f", "x", "--simulator", Self.simulator]).run(script.steps())
        }
        #expect(script.requests.isEmpty)
    }

    @Test func dryRunPlansEveryStepWithoutContactingTheDevice() async throws {
        let service = CommandService(readinessQuery: { _ in Issue.record("Dry run queried a device"); return Data() })
        let plan = try Self.object(await service.run(["fill", "--keys", "--id", "f", "hi", "--device", Self.device], dryRun: true))
        let steps = try #require(plan["steps"] as? [String: Any])
        #expect(Set(steps.keys) == ["press", "select-all", "type"] && plan["route"] as? String == "keys")
        let tool = try #require(MCPTools.definitions.first { $0.name == "fill_element" })
        let arguments = try tool.command(["device": .string(Self.device), "by": "label", "text": "Name", "value": "-x", "keys": true, "layout": "german"])
        #expect(arguments == ["fill", "--device=\(Self.device)", "--label=Name", "--keys", "--layout=german", "--", "-x"])
        let simulated = try Self.object(await service.run(try tool.command(["device": .string(Self.simulator), "platform": "simulator",
                                                                             "by": "identifier", "text": "f", "value": "Año"]), dryRun: true))
        #expect(simulated["route"] as? String == "set-value" && (simulated["steps"] as? [String: Any])?["set-value"] != nil)
    }

    static func object(_ output: CommandOutput) -> [String: Any] {
        (try? JSONSerialization.jsonObject(with: output.data)) as? [String: Any] ?? [:]
    }
}
