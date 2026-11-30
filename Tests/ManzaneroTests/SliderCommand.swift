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

    /// A selector that matches nothing names the traits it asked for, as
    /// the other selector commands' refusals do; without traits it adds nothing.
    @Test func aRefusalForNoMatchNamesTheTraitsAskedFor() throws {
        var node = Self.node("25%")
        node["traitNames"] = ["adjustable"]
        let withTraits = try Self.slider(["--id", "level", "--trait", "button", "--trait", "adjustable", "50", "--simulator", Self.simulator])
        let failure = try #require(throws: CommandFailure.self) { try withTraits.read(Self.tree([node]), handle: nil) }
        #expect(failure.description.contains("matches no element that carries every trait asked for (button, adjustable)"))
        #expect(failure.inputSent == .none && failure.code == .targetUnresolved)
        let plain = try Self.slider(["--id", "missing", "50", "--simulator", Self.simulator])
        let none = try #require(throws: CommandFailure.self) { try plain.read(Self.tree([node]), handle: nil) }
        #expect(none.description.contains("matches no element in a fresh tree") && !none.description.contains("trait"))
    }

    @Test func pathGrabsTheThumbLeadsInAwayAndIsAValidSequence() throws {
        let from = SliderCommand.thumbX(25, frame: .init(x: 24, y: 260, width: 354, height: 31))
        #expect(abs(from - (24 + 15.5 + 0.25 * 323)) < 0.001)
        let path = SliderCommand.path(from: from, to: 300, toward: 1, y: 275.5, interface: (402, 874))
        let sequence = try NativeGestureSequence(json: path.sequence)
        _ = sequence
        let frames = try #require((try JSONSerialization.jsonObject(with: Data(path.sequence.utf8)) as? [String: Any])?["frames"] as? [[String: Any]])
        let xs = frames.compactMap { (($0["touches"] as? [[String: Any]])?.first?["x"] as? NSNumber)?.doubleValue }
        // Eight small steps away from the target and eight back, then the drag.
        #expect(abs(xs[0] - from / 402) < 0.0001 && xs[1] < xs[0] && abs(xs[1] - xs[0]) * 402 < 2.01)
        #expect(abs(xs[8] - (from - 16) / 402) < 0.0001 && abs(xs[16] - xs[0]) < 0.0001)
        #expect(abs((xs.last ?? 0) - 300 / 402) < 0.0001 && (frames.last?["touches"] as? [Any])?.isEmpty == true)
    }

    /// A slider that takes hold of the contact during the lead-in and ends
    /// where the finger does plus a surplus toward the target: `surplus`
    /// percentage points for a drag of 25 points or more and `shortSurplus`
    /// for a shorter one, as measured on a simulator (about 6 and 3).
    final class Scripted: @unchecked Sendable {
        var value: Double
        let surplus: Double
        let shortSurplus: Double
        var gestures = 0
        var travels: [Double] = []
        var frozen = false
        init(value: Double, surplus: Double, shortSurplus: Double? = nil) {
            self.value = value; self.surplus = surplus; self.shortSurplus = shortSurplus ?? surplus
        }

        func steps() -> SliderCommand.Steps {
            SliderCommand.Steps(perform: { request in
                guard case .simulatorInput(let input) = request else { throw CommandFailure(.internal, "unexpected", inputSent: .none) }
                if input.operation == "gesture" {
                    self.gestures += 1
                    let frames = ((try JSONSerialization.jsonObject(with: Data(input.operands[0].utf8)) as? [String: Any])?["frames"] as? [[String: Any]]) ?? []
                    let xs = frames.compactMap { (($0["touches"] as? [[String: Any]])?.first?["x"] as? NSNumber)?.doubleValue }
                    let planned = ((xs.last ?? 0) - xs[0]) * 402 / 323 * 100
                    // The lead-in goes away from the target.
                    let toward: Double = xs[1] < xs[0] ? 1 : -1
                    self.travels.append(planned)
                    let extra = abs(planned) >= 25 ? self.surplus : self.shortSurplus
                    if !self.frozen { self.value = min(max(self.value + planned + toward * extra, 0), 100).rounded() }
                    return CommandOutput(data: Data("{}".utf8))
                }
                return CommandOutput(data: SliderCommandTests.tree([SliderCommandTests.node("\(Int(self.value))%")]))
            }, settle: {})
        }
    }

    /// Long and short surpluses as measured, and some that are not: every
    /// target is reached within the tolerance, a correction after a long
    /// drag included, and no drag ends where it began (one that did moved
    /// the thumb by anything between 11 and 20 points on a simulator).
    @Test(arguments: [(6.0, 3.0), (3.0, 3.0), (9.0, 5.0), (7.0, 2.0), (4.0, 6.0)])
    func reachesTheTargetWhateverTheSurpluses(long: Double, short: Double) async throws {
        for (start, target) in [(25.0, "70"), (100.0, "30"), (92.0, "10"), (12.0, "65"), (50.0, "55"), (9.0, "5"), (91.0, "95")] {
            let scripted = Scripted(value: start, surplus: long, shortSurplus: short)
            let output = try await Self.slider(["--id", "level", target, "--simulator", Self.simulator]).run(scripted.steps())
            let receipt = try #require(try JSONSerialization.jsonObject(with: output.data) as? [String: Any])
            #expect(receipt["status"] as? String == "reached" && output.exitCode == 0, "\(start) to \(target): \(scripted.travels)")
            #expect(abs(scripted.value - (Double(target) ?? 0)) <= 2 && scripted.gestures <= 3, "\(start) to \(target): \(scripted.travels)")
            #expect(scripted.travels.allSatisfy { abs($0) >= 1 }, "a drag ended where it began: \(scripted.travels)")
            #expect((receipt["drags"] as? [Any])?.count == scripted.gestures && receipt["route"] as? String == "drag")
        }
    }

    /// With the surplus a simulator showed, a correction that has less to
    /// go than the surplus ends behind its own start.
    @Test func aCorrectionShorterThanTheSurplusEndsBehindItsStart() async throws {
        let scripted = Scripted(value: 50, surplus: 6, shortSurplus: 3)
        let output = try await Self.slider(["--id", "level", "52", "--tolerance", "0.5", "--simulator", Self.simulator]).run(scripted.steps())
        let receipt = try #require(try JSONSerialization.jsonObject(with: output.data) as? [String: Any])
        #expect(receipt["status"] as? String == "reached" && scripted.value == 52 && scripted.gestures == 1)
        #expect((scripted.travels.first ?? 0) < 0 && receipt["startPercent"] as? Double == 50)
    }

    /// The percentage compared with the tolerance is the element's own
    /// accessibility value, as precise as the element gives it. A SwiftUI
    /// slider gives a whole, rounded percentage: on a simulator on 2026-11-28
    /// it read "72%" while the app's value was 72.4, so 70 with the default
    /// tolerance of 2 is reached at "72%" although the app holds more than 72.
    /// An element that gives decimals is compared with them.
    @Test func comparesTheElementsOwnValueWithItsDecimals() async throws {
        func run(_ readings: [String], target: String) async throws -> (receipt: [String: Any], exit: Int32) {
            var remaining = readings
            let steps = SliderCommand.Steps(perform: { request in
                guard case .simulatorInput(let input) = request else { throw CommandFailure(.internal, "unexpected", inputSent: .none) }
                if input.operation == "gesture" { remaining.removeFirst(); return CommandOutput(data: Data("{}".utf8)) }
                return CommandOutput(data: Self.tree([Self.node(remaining[0])]))
            }, settle: {})
            let output = try await Self.slider(["--id", "level", target, "--simulator", Self.simulator]).run(steps)
            return (try #require(try JSONSerialization.jsonObject(with: output.data) as? [String: Any]), output.exitCode)
        }
        let rounded = try await run(["25%", "72%"], target: "70")
        #expect(rounded.receipt["status"] as? String == "reached" && rounded.exit == 0 && rounded.receipt["observedPercent"] as? Double == 72)
        let precise = try await run(["25%", "72,5 %", "70.4%"], target: "70")
        let drags = try #require(precise.receipt["drags"] as? [[String: Any]])
        #expect(drags.first?["afterPercent"] as? Double == 72.5 && drags.count == 2)
        #expect(precise.receipt["status"] as? String == "reached" && precise.receipt["observedPercent"] as? Double == 70.4)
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

    /// An application in a window whose place was not read: its frames are
    /// the window's, so the first read refuses and no drag is sent. A placed
    /// window, or another application's unplaced one, reads as before.
    @Test func refusesASliderInAWindowWhosePlaceWasNotRead() async throws {
        func tree(_ windows: [String: Any]) -> Data {
            (try? JSONSerialization.data(withJSONObject: ["display": ["bounds": ["x": 0, "y": 0, "width": 402, "height": 874]],
                "application": ["pid": 42], "applicationWindows": windows, "nodes": [Self.node("25%")]])) ?? Data()
        }
        let unplaced: [String: Any] = ["42": ["placed": false, "reason": "SpringBoard shows 2 cards for com.example.fixture or differing frames for one"]]
        let slider = try Self.slider(["--id", "level", "70", "--simulator", Self.simulator])
        let failure = try #require(throws: CommandFailure.self) { try slider.read(tree(unplaced), handle: nil) }
        #expect(failure.inputSent == .none && failure.code == .targetUnresolved)
        #expect(failure.description.hasPrefix("slider: The application is in a window whose place on the screen was not read (SpringBoard shows 2 cards"))
        #expect(failure.description.hasSuffix("Nothing was sent."))
        #expect(try slider.read(tree(["42": ["placed": true, "frame": ["x": 100, "y": 400, "width": 200, "height": 300]]]), handle: nil).percent == 25)
        #expect(try slider.read(tree(["77": ["placed": false, "reason": "x"]]), handle: nil).percent == 25)
        var gestures = 0
        let refused = try #require(await #expect(throws: CommandFailure.self) {
            _ = try await slider.run(SliderCommand.Steps(perform: { request in
                if case .simulatorInput(let input) = request, input.operation == "gesture" { gestures += 1 }
                return CommandOutput(data: tree(unplaced))
            }, settle: {}))
        })
        #expect(refused.inputSent == .none && gestures == 0)
    }

    /// `slider --pid`: every tree read names the PID, a --pid tree with
    /// `display` (as a --pid tree now has) reaches the drag, and one whose
    /// display read failed refuses before any drag.
    @Test(arguments: [Self.simulator, Self.device])
    func withAPIDEachTreeNamesItAndTheDragIsSent(_ target: String) async throws {
        let flag = target == Self.simulator ? "--simulator" : "--device"
        let slider = try Self.slider(["--id", "level", "70", "--pid", "42", flag, target])
        #expect(slider.pid == 42)
        var value = 25.0, gestures = 0, trees = 0
        func tree(display: Bool) -> Data {
            var root: [String: Any] = ["application": ["pid": 42, "selection": "explicit-pid"], "nodes": [Self.node("\(Int(value))%")]]
            if display { root["display"] = ["bounds": ["x": 0, "y": 0, "width": 402, "height": 874]] }
            else { root["displayUnavailable"] = "Primary display is off or its awake state is unknown." }
            return (try? JSONSerialization.data(withJSONObject: root)) ?? Data()
        }
        func steps(display: Bool) -> SliderCommand.Steps {
            SliderCommand.Steps(perform: { request in
                let (operation, operands): (String, [String]) = switch request {
                case .simulatorInput(let input): (input.operation, input.operands)
                case .physicalInput(let input): (input.operation, input.operands)
                default: throw CommandFailure(.internal, "unexpected request", inputSent: .none)
                }
                if operation == "gesture" { gestures += 1; value = 70; return CommandOutput(data: Data("{}".utf8)) }
                #expect(operation == "tree" && operands == ["42"])
                trees += 1
                return CommandOutput(data: tree(display: display))
            }, settle: {})
        }
        let output = try await slider.run(steps(display: true))
        let receipt = try #require(try JSONSerialization.jsonObject(with: output.data) as? [String: Any])
        #expect(receipt["status"] as? String == "reached" && gestures == 1 && trees == 2)
        value = 25; gestures = 0
        let refused = try #require(await #expect(throws: CommandFailure.self) { _ = try await slider.run(steps(display: false)) })
        #expect(refused.inputSent == .none && gestures == 0)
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
