import AppleDeviceBridge
import Foundation
import Testing
@testable import Manzanero

/// `drag --from-edge` and `swipe --from-edge`: a one-contact touch whose
/// Indigo digitizer events carry the edge the touch starts at, on a
/// simulator's primary display only.
@Suite(.cleansLeaseDirectories)
struct TouchEdgeTests {
    static let uuid = SimulatorDeviceTests.uuid

    final class Edges: @unchecked Sendable {
        var sent: [(samples: [ADCTouchSample], edge: UInt64)] = []
    }

    static func service(_ sent: SimulatorInputTests.Sent, _ edges: Edges, display: Data? = nil,
                        info: SimulatorDeviceInfo = SimulatorDeviceTests.info("Booted")) -> CommandService {
        if let display { sent.displays = [display] }
        var environment = SimulatorInputTests.environment(sent)
        environment.lookup = { _ in info }
        environment.edgeTouch = { device, samples, edge in
            #expect(device == uuid)
            edges.sent.append((samples, edge))
        }
        return CommandService(leases: SimulatorAccessibilityTests.usableLeases(), simulator: environment,
                              readinessQuery: { _ in Issue.record("Simulator input queried CoreDevice"); return Data() })
    }

    @Test func theOptionTravelsAsTrailingOperandsAndShowsInThePlan() async throws {
        let plan = try SimulatorInputTests.json(await Self.service(.init(), .init(), info: SimulatorDeviceTests.info("Shutdown"))
            .run(["drag", "0.5", "1", "0.5", "0.6", "2", "--from-edge", "bottom", "--simulator", Self.uuid], dryRun: true))
        #expect(plan["operands"] as? [String] == ["0.5", "1", "0.5", "0.6", "2", "--from-edge", "bottom"])
        #expect(plan["fromEdge"] as? String == "bottom" && plan["sampleCount"] as? Int == 32)
        #expect((plan["execution"] as? String)?.contains("edge field") == true)
        let swipe = try SimulatorInputTests.json(await Self.service(.init(), .init(), info: SimulatorDeviceTests.info("Shutdown"))
            .run(["swipe", "0", "0.5", "0.5", "0.5", "--from-edge", "left", "--simulator", Self.uuid], dryRun: true))
        #expect(swipe["operands"] as? [String] == ["0", "0.5", "0.5", "0.5", defaultPathSeconds, "--from-edge", "left"])
    }

    @Test(arguments: [
        (["drag", "0.5", "0.9", "0.5", "0.6", "2", "--from-edge", "bottom"], "--from-edge bottom needs the drag to start on the interface's bottom edge: y1 0.98...1. No input sent."),
        (["drag", "0.5", "0.03", "0.5", "0.6", "2", "--from-edge", "top"], "--from-edge top needs the drag to start on the interface's top edge: y1 0...0.02. No input sent."),
        (["swipe", "0.97", "0.5", "0.5", "0.5", "--from-edge", "right"], "--from-edge right needs the drag to start on the interface's right edge: x1 0.98...1. No input sent."),
        (["swipe", "0", "0.5", "0.5", "0.5", "--from-edge", "sideways"], "--from-edge takes top, bottom, left, right. No input sent."),
        (["drag", "--id", "row", "--toward", "up", "--from-edge", "bottom"], "--from-edge takes coordinates that start on the edge, not a selector. No input sent."),
    ])
    func malformedOrMisplacedEdgesAreRefusedBeforeAnything(_ args: [String], _ message: String) async throws {
        let sent = SimulatorInputTests.Sent(), edges = Edges()
        let failure = try #require(await #expect(throws: CommandFailure.self) {
            _ = try await Self.service(sent, edges).run(args + ["--simulator", Self.uuid])
        })
        #expect(failure.code == .usage && failure.inputSent == .none && failure.description == message)
        #expect(edges.sent.isEmpty && sent.touches.isEmpty && sent.reports.isEmpty)
    }

    @Test func aPhysicalDeviceIsRefused() throws {
        let failure = try #require(#expect(throws: CommandFailure.self) {
            _ = try CoreDeviceInput.validated(device: "00008110-000A11112222801E", operation: "drag",
                                              operands: ["0.5", "1", "0.5", "0.6", "2", "--from-edge", "bottom"])
        })
        #expect(failure.code == .usage && failure.description == "--from-edge is for simulators only. No input sent.")
    }

    /// The edge sent is the native edge the first sample lies on: an interface
    /// bottom is the digitizer's bottom upright, its left edge at rot270 (both
    /// seen on simulators), its top at rot180 and its right at rot90.
    @Test(arguments: [("rot0", UInt64(3)), ("rot90", 4), ("rot180", 1), ("rot270", 2)])
    func theInterfacesBottomIsSentAsTheNativeEdgeItLiesOn(_ current: String, _ expected: UInt64) async throws {
        let sent = SimulatorInputTests.Sent(), edges = Edges()
        let receipt = try SimulatorInputTests.json(await Self.service(sent, edges, display: SimulatorInputTests.displayJSON(current: current))
            .run(["drag", "0.5", "1", "0.5", "0.6", "2", "--from-edge", "bottom", "--simulator", Self.uuid]))
        let call = try #require(edges.sent.first)
        #expect(edges.sent.count == 1 && call.edge == expected && sent.touches.isEmpty && sent.reports.isEmpty)
        #expect(call.samples.count == 32 && call.samples.first?.phase == 0 && call.samples.last?.phase == 2)
        #expect(receipt["fromEdge"] as? String == "bottom" && receipt["digitizerEdge"] as? Int == Int(expected))
    }

    @Test func everyInterfaceEdgeIsItsOwnNativeEdgeUpright() {
        #expect(TouchEdge.digitizerValue(nativeX: 0.5, nativeY: 0) == 1)
        #expect(TouchEdge.digitizerValue(nativeX: 0, nativeY: 0.5) == 2)
        #expect(TouchEdge.digitizerValue(nativeX: 0.5, nativeY: 1) == 3)
        #expect(TouchEdge.digitizerValue(nativeX: 1, nativeY: 0.5) == 4)
        #expect(TouchEdge.digitizerValue(nativeX: 0.5, nativeY: 0.985) == 3)
    }

    @Test func anUnfoldedDuosInnerDisplayIsRefusedWithNothingSent() async throws {
        let sent = SimulatorInputTests.Sent(), edges = Edges()
        let failure = try #require(await #expect(throws: CommandFailure.self) {
            _ = try await Self.service(sent, edges, display: SimulatorActiveDisplayTests.duo(unfolded: true), info: SimulatorActiveDisplayTests.duoInfo)
                .run(["drag", "0.5", "1", "0.5", "0.6", "2", "--from-edge", "bottom", "--simulator", Self.uuid])
        })
        #expect(failure.code == .unsupportedOperation && failure.inputSent == .none)
        #expect(failure.description.contains("LCD-1") && edges.sent.isEmpty && sent.reports.isEmpty && sent.touches.isEmpty)
    }

    @Test func withoutTheOptionADragIsUnchanged() async throws {
        let sent = SimulatorInputTests.Sent(), edges = Edges()
        let receipt = try SimulatorInputTests.json(await Self.service(sent, edges)
            .run(["drag", "0.5", "1", "0.5", "0.6", "2", "--simulator", Self.uuid]))
        #expect(edges.sent.isEmpty && sent.touches.count == 1 && receipt["fromEdge"] == nil && receipt["digitizerEdge"] == nil)
    }
}
