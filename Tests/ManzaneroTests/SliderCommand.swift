import Foundation
import MCP
import Testing
@testable import Manzanero

/// `slider`: parsing, the tree read, the drag path and the correction loop
/// against a scripted slider.
struct SliderCommandTests {
    static let simulator = "11111111-2222-3333-4444-555555555555"
    static let device = "00008110-000A11112222801E"
    static let frame = ["x": 24.0, "y": 260.0, "width": 354.0, "height": 31.0]

    static func slider(_ arguments: [String]) throws -> SliderCommand {
        guard case .slider(let slider) = try CLI.invocation(["slider"] + arguments).request else {
            throw CommandFailure(.internal, "not a slider", inputSent: .none)
        }
        return slider
    }

    static func tree(_ nodes: [[String: Any]]) -> Data {
        (try? JSONSerialization.data(withJSONObject: ["display": ["bounds": ["x": 0, "y": 0, "width": 402, "height": 874]], "nodes": nodes])) ?? Data()
    }

    static func node(_ value: String, id: String = "n1", handle: String = "ax:1:01", identifier: String = "level",
                     traits: String = "8589938688", frame: [String: Double] = SliderCommandTests.frame, children: [String] = []) -> [String: Any] {
        ["id": id, "handle": handle, "identifier": identifier, "value": value, "traits": traits, "frame": frame, "children": children]
    }

    @Test func parsesThePercentageToleranceAndSelector() throws {
        let slider = try Self.slider(["--id", "level", "40%", "--tolerance", "1", "--simulator", Self.simulator])
        #expect(slider.percent == 40 && slider.tolerance == 1 && slider.selector.by == "identifier" && slider.selector.text == "level")
        #expect(try Self.slider(["--label", "Level", "--index", "2", "0", "--device", Self.device]).selector.index == 2)
        for bad in [["--id", "x", "101"], ["--id", "x", "-- -1"], ["--id", "x", "abc"], ["--id", "x", "50", "--tolerance", "60"], ["50"]] {
            #expect(throws: CommandFailure.self) { try Self.slider(bad + ["--device", Self.device]) }
        }
        let request = CommandRequest.slider(try Self.slider(["--id", "x", "5", "--device", Self.device]))
        #expect(request.signalContext == "physical input" && !request.isReadOnly && request.addressed?.operation == "slider")
    }

    @Test func readsPercentagesAsAccessibilityWritesThem() {
        #expect(SliderCommand.percentValue("27%") == 27 && SliderCommand.percentValue("27,5 %") == 27.5 && SliderCommand.percentValue(" 100% ") == 100)
        #expect(SliderCommand.percentValue("27") == nil && SliderCommand.percentValue(nil) == nil && SliderCommand.percentValue("x%") == nil)
    }

    @Test func readFindsOneAdjustableHorizontalSliderAndItsInnermostElement() throws {
        let slider = try Self.slider(["--id", "level", "50", "--simulator", Self.simulator])
        // The same element listed twice is one.
        let reading = try slider.read(Self.tree([Self.node("25%"), Self.node("25%", id: "n2")]), handle: nil)
        #expect(reading.percent == 25 && reading.handle == "ax:1:01" && reading.interface.width == 402)
        // A cell with the slider inside it: the inner, narrower element.
        let cell = Self.node("45%", frame: ["x": 16, "y": 740, "width": 370, "height": 80], children: ["n2"])
        let inner = Self.node("45%", id: "n2", handle: "ax:1:02", identifier: "", frame: ["x": 36, "y": 750, "width": 330, "height": 64])
        #expect(try slider.read(Self.tree([cell, inner]), handle: nil).handle == "ax:1:02")
        #expect(try slider.read(Self.tree([cell, inner]), handle: "ax:1:02").frame.width == 330)
        let refusals: [[[String: Any]]] = [
            [Self.node("25%", traits: "8589934592")],                                       // not adjustable
            [Self.node("25%", frame: ["x": 0, "y": 0, "width": 31, "height": 200])],       // vertical
            [Self.node("25%"), Self.node("25%", id: "n2", handle: "ax:1:09")],             // two sliders
            [],
        ]
        for nodes in refusals {
            let failure = try #require(throws: CommandFailure.self) { try slider.read(Self.tree(nodes), handle: nil) }
            #expect(failure.inputSent == .none)
        }
    }

    @Test func pathGrabsTheThumbLeadsInAwayAndIsAValidSequence() throws {
        let from = SliderCommand.thumbX(25, frame: .init(x: 24, y: 260, width: 354, height: 31))
        #expect(abs(from - (24 + 15.5 + 0.25 * 323)) < 0.001)
        let path = SliderCommand.path(from: from, to: 300, toward: 1, y: 275.5, interface: (402, 874))
        let sequence = try NativeGestureSequence(json: path.sequence)
        _ = sequence
        let frames = try #require((try JSONSerialization.jsonObject(with: Data(path.sequence.utf8)) as? [String: Any])?["frames"] as? [[String: Any]])
        let xs = frames.compactMap { (($0["touches"] as? [[String: Any]])?.first?["x"] as? NSNumber)?.doubleValue }
        #expect(abs(xs[0] - from / 402) < 0.0001 && xs[1] < xs[0] && abs(xs[2] - xs[0]) < 0.0001)
        #expect(abs((xs.last ?? 0) - 300 / 402) < 0.0001 && (frames.last?["touches"] as? [Any])?.isEmpty == true)
    }

    /// A slider that moves by what the finger planned plus a surplus toward
    /// the target, as one did on a simulator.
    final class Scripted: @unchecked Sendable {
        var value: Double
        let surplus: Double
        var gestures = 0
        var frozen = false
        init(value: Double, surplus: Double) { self.value = value; self.surplus = surplus }

        func steps() -> SliderCommand.Steps {
            SliderCommand.Steps(perform: { request in
                guard case .simulatorInput(let input) = request else { throw CommandFailure(.internal, "unexpected", inputSent: .none) }
                if input.operation == "gesture" {
                    self.gestures += 1
                    let frames = ((try JSONSerialization.jsonObject(with: Data(input.operands[0].utf8)) as? [String: Any])?["frames"] as? [[String: Any]]) ?? []
                    let xs = frames.compactMap { (($0["touches"] as? [[String: Any]])?.first?["x"] as? NSNumber)?.doubleValue }
                    let planned = ((xs.last ?? 0) - xs[0]) * 402 / 323 * 100
                    if !self.frozen { self.value = min(max(self.value + planned + (planned >= 0 ? self.surplus : -self.surplus), 0), 100).rounded() }
                    return CommandOutput(data: Data("{}".utf8))
                }
                return CommandOutput(data: SliderCommandTests.tree([SliderCommandTests.node("\(Int(self.value))%")]))
            }, settle: {})
        }
    }

    @Test func correctsBySurplusUntilWithinTolerance() async throws {
        let scripted = Scripted(value: 25, surplus: 9)
        let output = try await Self.slider(["--id", "level", "70", "--simulator", Self.simulator]).run(scripted.steps())
        let receipt = try #require(try JSONSerialization.jsonObject(with: output.data) as? [String: Any])
        #expect(receipt["status"] as? String == "reached" && output.exitCode == 0)
        #expect(abs(scripted.value - 70) <= 2 && (receipt["drags"] as? [Any])?.count == scripted.gestures && scripted.gestures <= SliderCommand.maximumDrags)
        #expect(receipt["startPercent"] as? Double == 25 && receipt["route"] as? String == "drag")
    }

    @Test func sendsNothingWhenAlreadyThereAndStopsWhenTheThumbIsNotCaught() async throws {
        let there = Scripted(value: 51, surplus: 0)
        let already = try await Self.slider(["--id", "level", "50", "--simulator", Self.simulator]).run(there.steps())
        #expect(there.gestures == 0 && already.exitCode == 0)
        let stuck = Scripted(value: 10, surplus: 0)
        stuck.frozen = true
        let output = try await Self.slider(["--id", "level", "60", "--simulator", Self.simulator]).run(stuck.steps())
        let receipt = try #require(try JSONSerialization.jsonObject(with: output.data) as? [String: Any])
        #expect(stuck.gestures == 1 && receipt["status"] as? String == "not-moved" && output.exitCode == 1)
    }

    @Test func mcpDryRunAndBatch() async throws {
        let tool = try #require(MCPTools.definitions.first { $0.name == "set_slider" })
        let arguments = try tool.command(["device": .string(Self.device), "by": "label", "text": "Level", "percent": 40, "tolerance": 1.5])
        #expect(arguments == ["slider", "--device=\(Self.device)", "--label=Level", "--tolerance=1.5", "--", "40"])
        let service = CommandService(readinessQuery: { _ in Issue.record("Dry run queried a device"); return Data() })
        let plan = try #require(try JSONSerialization.jsonObject(with: await service.run(arguments, dryRun: true).data) as? [String: Any])
        #expect(plan["route"] as? String == "drag" && plan["requestedPercent"] as? Double == 40)
        let target = Target(platform: .simulator, identifier: Self.simulator)
        #expect(try BatchCommand(target: target, steps: [["slider", "--id", "x", "50"]]).requests.count == 1)
        let failure = try #require(throws: CommandFailure.self) {
            try BatchCommand(target: target, steps: [["hold", "0.5", "0.5"], ["slider", "--id", "x", "50"], ["release"]])
        }
        #expect(failure.description.contains("slider"))
    }
}
