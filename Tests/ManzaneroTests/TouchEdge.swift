import AppleDeviceBridge
import Foundation
import Testing
@testable import Manzanero

/// `drag --from-edge`, `swipe --from-edge` and `gesture --from-edge`: a
/// one-contact touch whose Indigo digitizer events carry the edge the touch
/// starts at, or, on a display's own touchscreen, whose reports carry the
/// edge's swipe flags.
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

    /// A device's drag takes the edge since 2026-12-07 (the human owner's
    /// decision): the same samples as without it, sent once with the native
    /// edge, and never by the plain touch call.
    @Test func aPhysicalDragFromAnEdgeIsSentOnceWithItsEdge() throws {
        let fixtures = DirectPhysicalTouchTests()
        let input = try CoreDeviceInputTests().input(["drag", "0.5", "1", "0.5", "0.6", "2", "--from-edge", "bottom"])
        var plain = 0, edges: [UInt64] = [], counts: [Int] = []
        let output = try DirectPhysicalTouch.execute(input, query: { plan in
            try plan.arguments.contains("details") ? DirectPhysicalInputTests().details() : fixtures.display()
        }, send: { _, _, _ in plain += 1 }, sendEdge: { _, _, samples, edge in
            edges.append(edge)
            counts.append(samples.count)
        })
        #expect(plain == 0 && edges == [3] && counts == [32])
        let receipt = try #require(JSONSerialization.jsonObject(with: output) as? [String: Any])
        #expect(receipt["fromEdge"] as? String == "bottom" && receipt["digitizerEdge"] as? Int == 3)
        // A start off the edge is refused before anything is read.
        #expect(throws: CommandFailure.self) {
            _ = try CoreDeviceInput.validated(device: "00008110-000A11112222801E", operation: "swipe",
                                              operands: ["0.5", "0.5", "0.5", "0.2", "0.25", "--from-edge", "bottom"])
        }
        // The bridge refuses an edge it does not know before any device access.
        var error = [CChar](repeating: 0, count: 256)
        var sample = ADCTouchSample(nanoseconds: 0, x: 0.5, y: 1, phase: 0)
        #expect(ADCPerformEdgeTouch("fixture", "1", &sample, 1, 5, nil, &error, error.count) != 0)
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

    /// Report bits set in a 58-byte report at 424 and above.
    static func flagBits(_ report: ArraySlice<UInt8>) -> [Int] {
        let bytes = Array(report)
        return (424..<(58 * 8)).filter { bytes[$0 / 8] & UInt8(1 << ($0 % 8)) != 0 }
    }

    /// An unfolded Duo's inner display has no edge field: the same touch goes
    /// as its touchscreen's reports, each with the edge's swipe flags.
    @Test func anUnfoldedDuosInnerDisplayGetsTheSwipeFlagsInEveryReport() async throws {
        let sent = SimulatorInputTests.Sent(), edges = Edges()
        let receipt = try SimulatorInputTests.json(await Self.service(sent, edges, display: SimulatorActiveDisplayTests.duo(unfolded: true), info: SimulatorActiveDisplayTests.duoInfo)
            .run(["drag", "0.5", "1", "0.5", "0.6", "2", "--from-edge", "bottom", "--simulator", Self.uuid]))
        let call = try #require(sent.reports.first)
        #expect(edges.sent.isEmpty && sent.touches.isEmpty && sent.reports.count == 1)
        let edge = try #require(receipt["digitizerEdge"] as? Int)
        let flags = TouchEdge.reportFlags(digitizerEdge: UInt64(edge))
        #expect(receipt["route"] as? String == "universal-hid" && receipt["reportFlagBits"] as? [Int] == flags && flags.count == 2)
        let reports = stride(from: 0, to: call.bytes.count, by: 58).map { call.bytes[$0..<$0 + 58] }
        #expect(reports.count == call.times.count && reports.allSatisfy { Self.flagBits($0) == flags })
        // The last report releases the contact and keeps the flags, as Device Hub's.
        #expect(reports.last.map { $0[$0.startIndex + 3] } == 0)
    }

    @Test func eachNativeEdgeIsLockedAndTheDirectionAwayFromIt() {
        #expect(TouchEdge.reportFlags(digitizerEdge: 1) == [429, 439])
        #expect(TouchEdge.reportFlags(digitizerEdge: 2) == [429, 449])
        #expect(TouchEdge.reportFlags(digitizerEdge: 3) == [429, 434])
        #expect(TouchEdge.reportFlags(digitizerEdge: 4) == [429, 444])
        #expect(TouchEdge.reportFlags(digitizerEdge: 0).isEmpty)
    }

    static let upAndAside = #"{"frames":[{"ms":0,"touches":[{"id":0,"x":0.5,"y":1}]},{"ms":600,"touches":[{"id":0,"x":0.5,"y":0.6}]},{"ms":1200,"touches":[{"id":0,"x":0.1,"y":0.6}]},{"ms":1800,"touches":[{"id":0,"x":0.1,"y":0.6}]},{"ms":1816,"touches":[]}]}"#

    @Test func aGestureFromAnEdgeCarriesTheFlagsOnItsDisplaysTouchscreen() async throws {
        let sent = SimulatorInputTests.Sent(), edges = Edges()
        let plan = try SimulatorInputTests.json(await Self.service(.init(), .init(), info: SimulatorDeviceTests.info("Shutdown"))
            .run(["gesture", Self.upAndAside, "--from-edge", "bottom", "--simulator", Self.uuid], dryRun: true))
        #expect(plan["fromEdge"] as? String == "bottom" && (plan["execution"] as? String)?.contains("swipe flags") == true)
        let receipt = try SimulatorInputTests.json(await Self.service(sent, edges)
            .run(["gesture", Self.upAndAside, "--from-edge", "bottom", "--simulator", Self.uuid]))
        let call = try #require(sent.reports.first)
        #expect(receipt["fromEdge"] as? String == "bottom" && receipt["digitizerEdge"] as? Int == 3)
        #expect(receipt["reportFlagBits"] as? [Int] == [429, 434] && edges.sent.isEmpty)
        let reports = stride(from: 0, to: call.bytes.count, by: 58).map { call.bytes[$0..<$0 + 58] }
        #expect(reports.count == 5 && reports.allSatisfy { Self.flagBits($0) == [429, 434] })
    }

    @Test func aGestureWithoutTheOptionHasNoFlags() async throws {
        let sent = SimulatorInputTests.Sent()
        let receipt = try SimulatorInputTests.json(await Self.service(sent, Edges()).run(["gesture", Self.upAndAside, "--simulator", Self.uuid]))
        let call = try #require(sent.reports.first)
        #expect(receipt["fromEdge"] == nil && receipt["reportFlagBits"] == nil)
        #expect(stride(from: 0, to: call.bytes.count, by: 58).allSatisfy { Self.flagBits(call.bytes[$0..<$0 + 58]).isEmpty })
    }

    @Test(arguments: [
        (#"{"frames":[{"ms":0,"touches":[{"id":0,"x":0.5,"y":0.9}]},{"ms":100,"touches":[]}]}"#, "--from-edge bottom needs the drag to start on the interface's bottom edge: y1 0.98...1. No input sent."),
        (#"{"frames":[{"ms":0,"touches":[{"id":0,"x":0.5,"y":1},{"id":1,"x":0.6,"y":1}]},{"ms":100,"touches":[]}]}"#, "--from-edge takes a gesture of one contact (id 0). No input sent."),
    ])
    func aGestureFromAnEdgeIsOneContactStartingOnIt(_ json: String, _ message: String) async throws {
        let sent = SimulatorInputTests.Sent()
        let failure = try #require(await #expect(throws: CommandFailure.self) {
            _ = try await Self.service(sent, Edges()).run(["gesture", json, "--from-edge", "bottom", "--simulator", Self.uuid])
        })
        #expect(failure.code == .usage && failure.inputSent == .none && failure.description == message && sent.reports.isEmpty)
    }

    /// A device's gesture takes the edge since 2026-12-07 (the human owner's
    /// decision after a run on an iPhone): the same swipe flags in every
    /// report as a simulator's, and a start off the edge refused.
    @Test func aPhysicalGestureFromAnEdgeCarriesTheSwipeFlags() throws {
        let input = try CoreDeviceInput.validated(device: "00008110-000A11112222801E", operation: "gesture",
                                                  operands: [Self.upAndAside, "--from-edge", "bottom"])
        let flagged = try DirectPhysicalGesture.sequence(for: input)
        let plain = try DirectPhysicalGesture.sequence(for: CoreDeviceInput(device: input.device, operation: "gesture", operands: [Self.upAndAside]))
        #expect(flagged.times == plain.times && flagged.reports != plain.reports)
        let bits = TouchEdge.reportFlags(digitizerEdge: 3)
        for report in flagged.reports {
            for bit in bits { #expect(report[bit / 8] & (1 << (bit % 8)) != 0) }
        }
        #expect(throws: CommandFailure.self) {
            _ = try CoreDeviceInput.validated(device: "00008110-000A11112222801E", operation: "gesture",
                                              operands: [Self.upAndAside, "--from-edge", "top"])
        }
    }

    /// The bridge accepts a contact's locked and direction flags and nothing
    /// else at bit 424 and above: pending, cancel, or a flag of a contact the
    /// report lacks are refused before any connection.
    @Test func theBridgeAcceptsOnlyLockedAndDirectionFlagsOfItsContacts() {
        func message(_ flags: [Int]) -> String {
            let reports = [NativeTouchFrames.report(positions: [[100, 100]], active: [0], flags: flags),
                           NativeTouchFrames.report(positions: [[100, 100]], active: [], flags: flags)].flatMap { $0 }
            var error = [CChar](repeating: 0, count: 512), surface: UInt64 = 999
            _ = [UInt64(0), 16_000_000].withUnsafeBufferPointer { times in
                reports.withUnsafeBufferPointer {
                    ADCPerformCancellableDigitizerReports("invalid", "invalid", nil, times.baseAddress, $0.baseAddress, 2, nil, &surface, &error, error.count)
                }
            }
            return String(decoding: error.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
        }
        let refused = "Unsupported digitizer report fields; no input sent."
        for flags in [[429, 434], [429, 439], [429, 444], [429, 449], []] { #expect(message(flags) != refused) }
        for flags in [[424], [454], [429, 435], [430]] { #expect(message(flags) == refused) }
    }

    @Test func withoutTheOptionADragIsUnchanged() async throws {
        let sent = SimulatorInputTests.Sent(), edges = Edges()
        let receipt = try SimulatorInputTests.json(await Self.service(sent, edges)
            .run(["drag", "0.5", "1", "0.5", "0.6", "2", "--simulator", Self.uuid]))
        #expect(edges.sent.isEmpty && sent.touches.count == 1 && receipt["fromEdge"] == nil && receipt["digitizerEdge"] == nil)
    }
}
