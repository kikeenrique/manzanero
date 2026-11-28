import AppleDeviceBridge
import Foundation
import MCP
import Synchronization
import Testing
@testable import Manzanero

/// `remote gesture <sequence>` and `remote tap`: one contact on the remote's
/// touch-pad service along a caller's path, by the swipes' scheduled call.
@Suite(.cleansLeaseDirectories)
struct RemoteTouchPathTests {
    static let uuid = SimulatorDeviceTests.uuid

    static func json(_ frames: [(ms: Int, point: (Double, Double)?)]) -> String {
        let body = frames.map { frame in
            let touches = frame.point.map { "[{\"id\":0,\"x\":\($0.0),\"y\":\($0.1)}]" } ?? "[]"
            return "{\"ms\":\(frame.ms),\"touches\":\(touches)}"
        }
        return "{\"frames\":[\(body.joined(separator: ","))]}"
    }

    /// An L: right along the top, then down, then lifted.
    static let lShape = json([(0, (0.2, 0.2)), (100, (0.6, 0.2)), (200, (0.6, 0.8)), (220, nil)])

    static func point(_ report: [UInt8]) -> (active: Bool, x: Int, y: Int) {
        (report[3] & 0xc0 != 0, Int(report[4]) | Int(report[5]) << 8, Int(report[6]) | Int(report[7]) << 8)
    }
    static func unit(_ value: Double) -> Int { Int((value * 65535).rounded()) }

    final class Sent: @unchecked Sendable {
        var touches: [(times: [UInt64], reports: [UInt8])] = []
        var keys: [UInt64] = []
        var failure: CommandFailure?
    }

    static func service(family: String = "Apple TV", _ sent: Sent) -> CommandService {
        var environment = SimulatorInputTests.environment(SimulatorInputTests.Sent())
        environment.lookup = { _ in
            var info = SimulatorDeviceTests.info()
            info.family = family
            return info
        }
        environment.remoteTouch = { _, times, reports in
            if let failure = sent.failure { throw failure }
            sent.touches.append((times, reports))
        }
        environment.key = { _, usage in sent.keys.append(usage) }
        environment.keyboard = { _, _ in Issue.record("A path pressed a key") }
        environment.remoteButton = { _, _, _, _ in Issue.record("A path pressed a button") }
        return CommandService(leases: SimulatorAccessibilityTests.usableLeases(), simulator: environment,
                              readinessQuery: { _ in Issue.record("Simulator input queried CoreDevice"); return Data() })
    }

    // MARK: - The schedule

    @Test func aPathGoesDownAtTheFirstFrameFollowsEveryFrameAndLiftsAtTheLast() throws {
        let path = try RemoteTouchPath(["gesture", Self.lShape])
        // A report every 20 ms from 0 to 200, then the lift at 220.
        #expect(path.times == stride(from: 0, through: 220, by: 20).map { UInt64($0) * 1_000_000 })
        #expect(path.reports.allSatisfy { $0.count == 58 } && path.requestedFrames == 4 && path.intervalMilliseconds == 20)
        let points = path.reports.map(Self.point)
        // Every requested frame's point, mapped from the top-left corner.
        #expect(points[0] == (true, Self.unit(0.2), Self.unit(0.2)))
        #expect(points[5] == (true, Self.unit(0.6), Self.unit(0.2)))
        #expect(points[10] == (true, Self.unit(0.6), Self.unit(0.8)))
        // Between frames, a straight line: 40 ms into the first leg is 0.36.
        #expect(points[2] == (true, Self.unit(0.36), Self.unit(0.2)))
        #expect(points[7] == (true, Self.unit(0.6), Self.unit(0.2 + 0.6 * 0.4)))
        // The turn is in order: x moves first and y stays, then y moves.
        #expect(points[1...5].allSatisfy { $0.y == Self.unit(0.2) } && points[6...10].allSatisfy { $0.x == Self.unit(0.6) })
        // The last report lifts the contact where it stopped.
        #expect(points[11] == (false, Self.unit(0.6), Self.unit(0.8)))
        #expect(path.durationMilliseconds == 220)
    }

    @Test func framesOffTheIntervalLiftsAndSecondStrokesKeepTheirTimes() throws {
        // A frame at 50 ms keeps its own time between the 20 ms points.
        let odd = try RemoteTouchPath(["gesture", Self.json([(0, (0.5, 0.5)), (50, (0.9, 0.5)), (60, nil)])])
        #expect(odd.times == [0, 20, 40, 50, 60].map { UInt64($0) * 1_000_000 })
        // A lift in the middle and a second touch: the contact rests until
        // its lift, and nothing is drawn while it is up.
        let twice = try RemoteTouchPath(["gesture", Self.json([(0, (0.3, 0.3)), (30, nil), (100, (0.7, 0.7)), (120, nil)])])
        #expect(twice.times == [0, 20, 30, 100, 120].map { UInt64($0) * 1_000_000 })
        let points = twice.reports.map(Self.point)
        #expect(points.map(\.active) == [true, true, false, true, false])
        #expect(points[1].x == Self.unit(0.3) && points[2].x == Self.unit(0.3) && points[3].x == Self.unit(0.7) && points[4].x == Self.unit(0.7))
    }

    @Test func aLongPathIsSampledLessOftenToFitTheCall() throws {
        // 300 frames 30 ms apart: one point between each pair at 20 ms would
        // make 599 reports, so the interval grows to 30 and none is added.
        var frames: [(ms: Int, point: (Double, Double)?)] = (0..<299).map { ($0 * 30, (Double($0 % 10) / 10, 0.5)) }
        frames.append((299 * 30, nil))
        let path = try RemoteTouchPath(["gesture", Self.json(frames)])
        #expect(path.intervalMilliseconds == 30 && path.times.count == 300 && path.times.count <= RemoteTouchPath.maximumReports)
        // A ten-second two-frame path stays at 20 ms.
        let slow = try RemoteTouchPath(["gesture", Self.json([(0, (0.1, 0.5)), (9000, (0.9, 0.5)), (10000, nil)])])
        #expect(slow.intervalMilliseconds == 20 && slow.times.count == 501)
    }

    @Test func aTapRestsAtTheCentreAndLifts() throws {
        let centre = try RemoteTouchPath(["tap"])
        #expect(centre.times == [0, 20, 40, 60, 80].map { UInt64($0) * 1_000_000 })
        let points = centre.reports.map(Self.point)
        #expect(points.allSatisfy { $0.x == 32768 && $0.y == 32768 } && points.map(\.active) == [true, true, true, true, false])
        let held = try RemoteTouchPath(["tap", "--hold", "0.1"])
        #expect(held.times.count == 6 && held.times.last == 100_000_000 && held.tapPoint == [0.5, 0.5] && held.tapHoldMilliseconds == 100)
        #expect(held.reports.map(Self.point).allSatisfy { $0.x == 32768 && $0.y == 32768 })
        #expect(try RemoteTouchPath(["tap", "--hold", "3"]).durationMilliseconds == 3000)
        // A point is not taken: it does not reach an app on tvOS.
        for operands in [["tap", "--at", "0", "1"], ["tap", "--hold", "0.1", "--at", "0.5", "0.5"], ["tap", "--hold", "0.1", "--hold", "0.2"]] {
            let failure = #expect(throws: CommandFailure.self) { try RemoteTouchPath(operands) }
            #expect(failure?.code == .usage && failure?.description == RemoteTouchPath.tapUsage, "\(operands)")
        }
    }

    // MARK: - Checks when the request is built

    @Test func aSecondContactIsRefusedWithTheRemotesOwnReason() throws {
        let two = "{\"frames\":[{\"ms\":0,\"touches\":[{\"id\":0,\"x\":0.2,\"y\":0.5},{\"id\":1,\"x\":0.8,\"y\":0.5}]},{\"ms\":100,\"touches\":[]}]}"
        let after = "{\"frames\":[{\"ms\":0,\"touches\":[{\"id\":0,\"x\":0.2,\"y\":0.5}]},{\"ms\":50,\"touches\":[{\"id\":1,\"x\":0.8,\"y\":0.5}]},{\"ms\":100,\"touches\":[]}]}"
        for sequence in [two, after] {
            let failure = #expect(throws: CommandFailure.self) { try request(["remote", "gesture", sequence, "--simulator", Self.uuid]) }
            #expect(failure?.code == .usage && failure?.description == RemoteTouchPath.oneContact)
            #expect(failure?.description.contains("takes one finger") == true)
        }
    }

    /// The limits are gesture's: the same parser gives the same refusals.
    @Test(arguments: [
        "{\"frames\":[]}",
        "not json",
        "{\"frames\":[{\"ms\":0,\"touches\":[{\"id\":0,\"x\":0.5,\"y\":0.5}]},{\"ms\":10001,\"touches\":[]}]}",
        "{\"frames\":[{\"ms\":0,\"touches\":[{\"id\":0,\"x\":1.5,\"y\":0.5}]},{\"ms\":100,\"touches\":[]}]}",
        "{\"frames\":[{\"ms\":0,\"touches\":[{\"id\":0,\"x\":0.5,\"y\":0.5}]},{\"ms\":100,\"touches\":[{\"id\":0,\"x\":0.6,\"y\":0.5}]}]}",
        "{\"frames\":[{\"ms\":0,\"touches\":[{\"id\":0,\"x\":0.5,\"y\":0.5}]},{\"ms\":0,\"touches\":[]}]}",
        "{\"frames\":[{\"ms\":0,\"touches\":[{\"id\":1,\"x\":0.5,\"y\":0.5}]},{\"ms\":100,\"touches\":[]}]}"])
    func gesturesLimitsApply(_ sequence: String) throws {
        let remote = #expect(throws: CommandFailure.self) { try RemoteTouchPath(["gesture", sequence]) }
        let gesture = #expect(throws: CommandFailure.self) { try NativeGestureSequence(json: sequence) }
        // A decoding error's own words can differ between two runs; the
        // sentence before them cannot.
        #expect(remote?.code == .usage && remote?.description.prefix(60) == gesture?.description.prefix(60))
    }

    @Test func tooManyFramesAreRefusedAsGestureRefusesThem() throws {
        var frames: [(ms: Int, point: (Double, Double)?)] = (0..<512).map { ($0 * 10, (0.5, 0.5)) }
        frames.append((5120, nil))
        let failure = #expect(throws: CommandFailure.self) { try RemoteTouchPath(["gesture", Self.json(frames)]) }
        #expect(failure?.code == .usage && failure?.description.contains("2...512 frames") == true)
    }

    @Test func theCommandLineCarriesTheSequenceAndTheTapsOptions() throws {
        #expect(try request(["remote", "gesture", Self.lShape, "--simulator", Self.uuid])
            == .simulatorInput(try SimulatorInput(device: Self.uuid, operation: "remote", operands: ["gesture", Self.lShape])))
        #expect(try request(["remote", "gesture", Self.lShape, "--device", "tv"])
            == .physicalInput(CoreDeviceInput(device: "tv", operation: "remote", operands: ["gesture", Self.lShape])))
        #expect(try request(["remote", "tap", "--hold", "1", "--simulator", Self.uuid])
            == .simulatorInput(try SimulatorInput(device: Self.uuid, operation: "remote", operands: ["tap", "--hold", "1"])))
        #expect(try request(["remote", "tap", "--device", "tv"]) == .physicalInput(CoreDeviceInput(device: "tv", operation: "remote", operands: ["tap"])))
        for arguments in [["remote", "gesture"], ["remote", "select", Self.lShape], ["remote", "gesture", Self.lShape, "--hold", "1"],
                          ["remote", "gesture", Self.lShape, "--at", "0.5", "0.5"], ["remote", "tap", "--travel", "0.5"],
                          ["remote", "tap", "--seconds", "0.5"], ["remote", "tap", "--at", "0.5", "0.5"], ["remote", "select", "--at", "0.5", "0.5"],
                          ["remote", "tap", "--hold", "5"], ["remote", "tap", "--hold", "0.01"], ["remote", "tap", Self.lShape]] {
            for target in [["--simulator", Self.uuid], ["--device", "tv"]] {
                let failure = #expect(throws: CommandFailure.self) { try request(arguments + target) }
                #expect(failure?.code == .usage, "\(arguments + target)")
            }
        }
        // --at is gone: the parser refuses it as an unknown option.
        for name in ["tap", "select"] {
            let at = #expect(throws: CommandFailure.self) { try request(["remote", name, "--at", "0.5", "0.5", "--simulator", Self.uuid]) }
            #expect(at?.description.contains("--at") == true, "\(name)")
        }
        // The usage says what a tap takes.
        let tap = #expect(throws: CommandFailure.self) { try request(["remote", "tap", "--hold", "5", "--simulator", Self.uuid]) }
        #expect(tap?.description == RemoteTouchPath.tapUsage)
        // --report-focus reads the focus after a path as after a swipe.
        guard case .reportingFocus(let press, _) = try request(["remote", "gesture", Self.lShape, "--report-focus", "--simulator", Self.uuid]) else {
            Issue.record("no focus report"); return
        }
        #expect(press == .simulatorInput(try SimulatorInput(device: Self.uuid, operation: "remote", operands: ["gesture", Self.lShape])))
        // Two more forms of remote, and the buttons as they were.
        #expect(AppleTVRemote.forms == AppleTVRemote.names + ["gesture", "tap"] && AppleTVRemote.forms.count == 16)
        #expect(AppleTVRemote.routes["gesture"] == nil && AppleTVRemote.routes["tap"] == nil)
    }

    // MARK: - Execution

    @Test func aSimulatorSendsThePathsReportsByTheSwipesCall() async throws {
        let sent = Sent()
        let service = Self.service(sent)
        let receipt = try SimulatorInputTests.json(await service.run(["remote", "gesture", Self.lShape, "--simulator", Self.uuid]))
        let path = try RemoteTouchPath(["gesture", Self.lShape])
        #expect(sent.touches.count == 1 && sent.touches[0].times == path.times && sent.touches[0].reports == path.flatReports)
        #expect(sent.keys.isEmpty && receipt["remote"] as? String == "gesture" && receipt["frameCount"] as? Int == 12)
        let route = try #require(receipt["route"] as? [String: Any])
        #expect(route["service"] as? String == "com.apple.coredevice.feature.remote.universalhidservice")
        #expect((route["gesture"] as? [String: Any])?["select"] as? Bool == false && receipt["holdMilliseconds"] == nil)
        // A tap, with no select either.
        let tap = try SimulatorInputTests.json(await service.run(["remote", "tap", "--simulator", Self.uuid]))
        #expect(sent.touches.count == 2 && sent.touches[1].times.count == 5 && sent.keys.isEmpty)
        #expect(((tap["route"] as? [String: Any])?["tap"] as? [String: Any])?["holdMilliseconds"] as? Int == 80)
    }

    @Test func anUnknownOutcomeQuarantinesAndNothingIsRetried() async throws {
        let sent = Sent()
        sent.failure = CommandFailure.inputDispatch(status: ADCInputOutcomeUnknown, message: "Input stopped after cancellation or transport failure.")
        let service = Self.service(sent)
        let failure = await #expect(throws: CommandFailure.self) {
            _ = try await service.run(["remote", "gesture", Self.lShape, "--simulator", Self.uuid])
        }
        #expect(failure?.code == .inputOutcomeUnknown && failure?.inputSent == .possible && sent.touches.isEmpty)
        sent.failure = nil
        let quarantined = await #expect(throws: CommandFailure.self) {
            _ = try await service.run(["remote", "tap", "--simulator", Self.uuid])
        }
        #expect(quarantined?.code == .deviceQuarantined && sent.touches.isEmpty)
        // A failure before input is not an unknown outcome.
        let other = Sent()
        other.failure = CommandFailure.inputDispatch(status: 1, message: "The simulator's Universal HID service did not create a touch-pad service for the remote; no report sent.")
        let plain = await #expect(throws: CommandFailure.self) {
            _ = try await Self.service(other).run(["remote", "tap", "--simulator", SimulatorRemoteTests.uuid])
        }
        #expect(plain?.code == .transportFailed && plain?.inputSent == CommandFailure.InputSent.none)
    }

    @Test func theDryRunPlansThePathAndTouchesNothing() async throws {
        var environment = SimulatorInputTests.environment(SimulatorInputTests.Sent())
        environment.lookup = { _ in Issue.record("Dry run looked the simulator up"); return SimulatorDeviceTests.info() }
        environment.remoteTouch = { _, _, _ in Issue.record("Dry run sent reports") }
        let service = CommandService(leases: SimulatorAccessibilityTests.usableLeases(), simulator: environment)
        let plan = try SimulatorInputTests.json(await service.run(["remote", "gesture", Self.lShape, "--simulator", Self.uuid], dryRun: true))
        let gesture = try #require(plan["gesture"] as? [String: Any])
        #expect(gesture["reportCount"] as? Int == 12 && gesture["requestedFrames"] as? Int == 4 && gesture["durationMilliseconds"] as? Int == 220)
        #expect(plan["service"] as? String == "com.apple.coredevice.feature.remote.universalhidservice" && plan["holdMilliseconds"] == nil)
        #expect(plan["execution"] as? String == "In-process host XPC to the simulator's dtuhidd: " + RemoteTouchPath.execution)
        let tap = try SimulatorInputTests.json(await service.run(["remote", "tap", "--hold", "2", "--simulator", Self.uuid], dryRun: true))
        #expect((tap["tap"] as? [String: Any])?["holdMilliseconds"] as? Int == 2000)
        let physical = try AppleTVRemote.plan(CoreDeviceInput(device: "tv", operation: "remote", operands: ["tap"]))
        #expect((physical["tap"] as? [String: Any])?["x"] as? Double == 0.5 && physical["holdMilliseconds"] == nil)
        #expect((physical["execution"] as? String)?.hasSuffix(RemoteTouchPath.execution) == true && physical["remote"] as? String == "tap")
        let device = CommandService(readinessQuery: { _ in Issue.record("Dry run queried the device"); return Data() })
        let output = try await device.run(["remote", "gesture", Self.lShape, "--device", "00008110-000A11112222801E"], dryRun: true)
        let printed = try #require(JSONSerialization.jsonObject(with: output.data) as? [String: Any])
        #expect(printed["gesture"] != nil && (printed["execution"] as? String)?.contains("No select") == true)
    }

    /// A physical Apple TV gets the same reports through the swipes' call.
    @Test func aPhysicalAppleTVTakesThePathByTheSwipesCall() throws {
        let details = try JSONSerialization.data(withJSONObject: ["info": ["outcome": "success", "version": "651.32"], "result": [
            "identifier": "6F1D2C3B-4A59-4E87-9C10-0A1B2C3D4E5F", "properties": ["state": ["developerModeStatus": "enabled"],
                                                                                 "hardware": ["deviceType": "appleTV"]]]])
        var swipes: [AppleTVRemote.Swipe] = []
        for operands in [["gesture", Self.lShape], ["tap", "--hold", "0.5"]] {
            let input = try CoreDeviceInput.validated(device: "tv", operation: "remote", operands: operands)
            let data = try AppleTVRemote.execute(input, query: { _ in details }, key: { _ in Issue.record("a key was pressed") },
                                                 button: { _ in Issue.record("a button was pressed") },
                                                 heldKey: { _ in Issue.record("a key was held") }, swipe: { swipes.append($0) })
            let receipt = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
            let path = try RemoteTouchPath(operands)
            #expect(swipes.last?.times == path.times && swipes.last?.reports == path.flatReports)
            #expect(receipt["remote"] as? String == operands[0] && receipt["holdMilliseconds"] == nil && receipt[operands[0]] != nil)
        }
        #expect(swipes.count == 2 && swipes.allSatisfy { $0.uuid == "6F1D2C3B-4A59-4E87-9C10-0A1B2C3D4E5F" })
        // A phone is refused before anything is sent.
        let phone = try JSONSerialization.data(withJSONObject: ["info": ["outcome": "success", "version": "651.32"], "result": [
            "identifier": "6F1D2C3B-4A59-4E87-9C10-0A1B2C3D4E5F", "properties": ["hardware": ["deviceType": "iPhone"]]]])
        let failure = #expect(throws: CommandFailure.self) {
            _ = try AppleTVRemote.execute(try CoreDeviceInput.validated(device: "tv", operation: "remote", operands: ["tap"]),
                                          query: { _ in phone }, swipe: { _ in Issue.record("a phone got a contact") })
        }
        #expect(failure?.code == .unsupportedOperation && failure?.inputSent == CommandFailure.InputSent.none)
    }

    // MARK: - Families

    @Test func otherFamiliesRefuseItAndAnAppleTVPointsToIt() async throws {
        let sent = Sent()
        for family in ["iPhone", "iPad", "Apple Watch"] {
            for arguments in [["remote", "gesture", Self.lShape], ["remote", "tap"]] {
                let failure = await #expect(throws: CommandFailure.self) {
                    _ = try await Self.service(family: family, sent).run(arguments + ["--simulator", Self.uuid])
                }
                #expect(failure?.code == .unsupportedOperation && failure?.inputSent == CommandFailure.InputSent.none)
            }
        }
        #expect(sent.touches.isEmpty)
        // An Apple TV refuses the touch-screen gesture and tap, naming these.
        let service = Self.service(sent)
        let sequence = "{\"frames\":[{\"ms\":0,\"touches\":[{\"id\":0,\"x\":0.5,\"y\":0.5}]},{\"ms\":60,\"touches\":[]}]}"
        for arguments in [["gesture", sequence], ["tap", "0.5", "0.5"]] {
            let failure = await #expect(throws: CommandFailure.self) { _ = try await service.run(arguments + ["--simulator", Self.uuid]) }
            #expect(failure?.code == .unsupportedOperation && failure?.description == AppleTVRemote.touchRefusal)
        }
        #expect(AppleTVRemote.touchRefusal.contains("remote gesture") && AppleTVRemote.touchRefusal.contains("remote tap"))
        #expect(sent.touches.isEmpty)
    }

    // MARK: - MCP

    @Test func mcpTakesTheSequenceOnPressRemote() throws {
        let tool = try #require(MCPTools.definitions.first { $0.name == "press_remote" })
        #expect(tool.fields.contains { $0.name == "sequence" } && tool.fields.first { $0.name == "button" }?.choices == AppleTVRemote.forms)
        let gesture = try tool.command(["device": .string(Self.uuid), "button": "gesture", "sequence": .string(Self.lShape)])
        #expect(gesture == ["remote", "--simulator=\(Self.uuid)", "--", "gesture", Self.lShape])
        #expect(try request(gesture) == .simulatorInput(try SimulatorInput(device: Self.uuid, operation: "remote", operands: ["gesture", Self.lShape])))
        let tap = try tool.command(["device": .string(Self.uuid), "platform": "physical", "button": "tap", "hold_seconds": 0.5])
        #expect(tap == ["remote", "--device=\(Self.uuid)", "--hold=0.5", "--", "tap"])
        #expect(try request(tap) == .physicalInput(CoreDeviceInput(device: Self.uuid, operation: "remote", operands: ["tap", "--hold", "0.5"])))
        // The point fields are gone: a host that sends them is told so.
        #expect(!tool.fields.contains { $0.name == "at_x" || $0.name == "at_y" })
        for button in ["select", "tap"] {
            #expect(throws: MCPError.self) { try tool.command(["device": .string(Self.uuid), "button": .string(button), "at_x": 0.25, "at_y": 0.75]) }
        }
        // A sequence without gesture, and gesture without one, are refused when the request is built.
        for arguments: [String: Value] in [["device": .string(Self.uuid), "button": "select", "sequence": .string(Self.lShape)],
                                           ["device": .string(Self.uuid), "button": "gesture"]] {
            let failure = #expect(throws: CommandFailure.self) { try request(try tool.command(arguments)) }
            #expect(failure?.code == .usage)
        }
    }
}

/// The swipes stay what they were: the shared touch-pad builder gives the
/// bytes the swipe builder gave before it was shared.
struct RemoteSwipeScheduleTests {
    static func before(dx: Double, dy: Double, shape: AppleTVRemote.SwipeShape) -> (times: [UInt64], reports: [[UInt8]]) {
        let moves = max(1, Int(shape.milliseconds / 20))
        func position(_ progress: Double) -> [Int] {
            [dx, dy].map { Int(((0.5 + $0 * shape.travel * (progress - 0.5)) * 65535).rounded()) }
        }
        var times: [UInt64] = [], reports: [[UInt8]] = []
        for step in 0...moves {
            times.append(UInt64(step) * 20 * 1_000_000)
            reports.append(NativeTouchFrames.report(positions: [position(Double(step) / Double(moves))], active: [0]))
        }
        times.append(UInt64(moves + 1) * 20 * 1_000_000)
        reports.append(NativeTouchFrames.report(positions: [position(1)], active: []))
        return (times, reports)
    }

    @Test func everySwipeIsByteForByteWhatItWas() {
        let shapes = [AppleTVRemote.SwipeShape.standard, .init(travel: 0.05, milliseconds: 40), .init(travel: 0.9, milliseconds: 2000),
                      .init(travel: 0.33, milliseconds: 250)]
        for (dx, dy) in [(0.0, -1.0), (0.0, 1.0), (-1.0, 0.0), (1.0, 0.0)] {
            for shape in shapes {
                let now = AppleTVRemote.swipeFrames(dx: dx, dy: dy, shape: shape), then = Self.before(dx: dx, dy: dy, shape: shape)
                #expect(now.times == then.times && now.reports == then.reports, "\(dx),\(dy) \(shape)")
            }
        }
    }
}

/// Cancellation in the middle of a path: the C schedule stops the movement
/// and lifts the contact at its last place.
@Suite(.dedicatedThread)
struct RemoteTouchPathCancellationTests {
    @Test func cancellationMidPathLiftsTheContactWhereItWas() throws {
        let path = try RemoteTouchPath(["gesture", RemoteTouchPathTests.lShape])
        let bytes = path.flatReports
        var sent: [[UInt8]] = []
        let result = path.times.withUnsafeBufferPointer { times in
            bytes.withUnsafeBufferPointer { reports in
                ADCRunDigitizerSchedule(times.baseAddress, reports.baseAddress, times.count, { sent.count >= 3 ? 1 : 0 }) { report in
                    if let report { sent.append(Array(UnsafeBufferPointer(start: report, count: 58))) }
                }
            }
        }
        #expect(result == 1 && sent.count == 4)
        #expect(Array(sent.prefix(3)) == Array(path.reports.prefix(3)))
        let last = RemoteTouchPathTests.point(sent[3]), third = RemoteTouchPathTests.point(path.reports[2])
        #expect(!last.active && last.x == third.x && last.y == third.y)
    }
}
