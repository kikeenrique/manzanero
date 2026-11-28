import AppleDeviceBridge
import Foundation
import MCP
import Synchronization
import Testing
@testable import Manzanero

/// `remote select --at <x> <y>`: one contact held on the remote's touch-pad
/// service while select is pressed on its key, then lifted. The stream runs
/// through the C live scheduler with a local sink, so the order of reports
/// and the press is what a device would be sent.
@Suite(.cleansLeaseDirectories)
struct RemoteClickTests {
    static let uuid = SimulatorDeviceTests.uuid

    /// What went out, in order: touch-pad reports and select presses.
    final class Wire: Sendable {
        enum Event: Equatable {
            case report(active: Bool, x: Int, y: Int)
            case select(String)
        }
        private let log = Mutex<[Event]>([])
        /// What the select key's dispatch throws, while set.
        let keyFailure = Mutex<CommandFailure?>(nil)
        /// The settles asked for.
        let pauses = Mutex<[Duration]>([])
        var events: [Event] { log.withLock { $0 } }
        var reports: [Event] { events.filter { if case .report = $0 { true } else { false } } }
        func add(_ event: Event) { log.withLock { $0.append(event) } }
        func report(_ bytes: [UInt8]) {
            add(.report(active: bytes[3] & 0xc0 != 0, x: Int(bytes[4]) | Int(bytes[5]) << 8, y: Int(bytes[6]) | Int(bytes[7]) << 8))
        }
        var transport: HoldTransport { .local { [self] in report($0) } }
    }

    /// A stream that ends before its contact goes down, as the bridge does
    /// when it is stopped before transport setup.
    static let neverDown = HoldTransport { _, _, _, _ in
        HoldStream.Outcome(status: 1, surface: 0, message: "Input cancelled before transport setup; no input sent.")
    }

    /// The live scheduler with the sink, but a release the barrier did not confirm.
    static func unconfirmed(_ wire: Wire) -> HoldTransport {
        HoldTransport { _, _, next, shouldStop in
            _ = ADCRunLiveDigitizer(next, shouldStop) { report in
                if let report { wire.report(Array(UnsafeBufferPointer(start: report, count: 58))) }
            }
            return HoldStream.Outcome(status: ADCInputOutcomeUnknown, surface: 0, message: "Input was attempted, but the barrier was not confirmed.")
        }
    }

    static func click(_ x: String = "0.25", _ y: String = "0.75") throws -> RemoteClick { try RemoteClick(x: x, y: y) }

    static func service(_ wire: Wire, transport: HoldTransport? = nil) -> CommandService {
        var environment = SimulatorInputTests.environment(SimulatorInputTests.Sent())
        environment.lookup = { _ in
            var info = SimulatorDeviceTests.info()
            info.family = "Apple TV"
            return info
        }
        environment.key = { _, usage in
            if let failure = wire.keyFailure.withLock({ $0 }) { throw failure }
            wire.add(.select("key \(usage)"))
        }
        environment.keyboard = { _, samples in wire.add(.select("held \(samples.map(\.usage)) \(samples.map(\.nanoseconds))")) }
        environment.remoteTouch = { _, _, _ in Issue.record("A click sent a swipe") }
        environment.remoteTouchStream = transport ?? wire.transport
        environment.pause = { duration in wire.pauses.withLock { $0.append(duration) } }
        return CommandService(leases: SimulatorAccessibilityTests.usableLeases(), simulator: environment,
                              readinessQuery: { _ in Issue.record("Simulator input queried CoreDevice"); return Data() })
    }

    // MARK: - The sequence

    @Test func theContactGoesDownAtThePointAndSelectIsPressedInsideIt() async throws {
        let wire = Wire()
        let service = Self.service(wire)
        let receipt = try SimulatorInputTests.json(await service.run(["remote", "select", "--at", "0.25", "0.75", "--simulator", Self.uuid]))
        let events = wire.events
        // Down at the mapped point (16-bit, top-left origin), select inside
        // the contact, and the release last, where the contact was.
        #expect(events.first == .report(active: true, x: 16384, y: 49151))
        #expect(events.last == .report(active: false, x: 16384, y: 49151))
        let select = try #require(events.firstIndex(of: .select("key 40")))
        #expect(events.filter { $0 == .select("key 40") }.count == 1)
        #expect(events[..<select].allSatisfy { $0 == .report(active: true, x: 16384, y: 49151) })
        #expect(events[(select + 1)..<(events.count - 1)].allSatisfy { $0 == .report(active: true, x: 16384, y: 49151) })
        // The settle, once, before select.
        #expect(wire.pauses.withLock { $0 } == [.milliseconds(RemoteClick.settleMilliseconds)])
        let click = try #require(receipt["click"] as? [String: Any])
        #expect(click["x"] as? Double == 0.25 && click["y"] as? Double == 0.75 && click["release"] as? String == "confirmed-by-barrier")
        #expect(click["settleMilliseconds"] as? Int == 150 && click["refreshMilliseconds"] as? Int == HoldStep.refreshMilliseconds)
        #expect(click["contactReports"] as? Int == wire.reports.count - 1)
        #expect(click["sequence"] as? [String] == ["contact-down", "settle", "select-down", "select-up", "contact-up"])
        let route = try #require(receipt["route"] as? [String: Any])
        #expect(route["service"] as? String == "com.apple.coredevice.feature.remote.universalhidservice" && route["usage"] as? Int == 5)
        #expect((route["select"] as? [String: Any])?["usage"] as? Int == 40)
        #expect(receipt["remote"] as? String == "select" && receipt["status"] as? String == "dispatched" && receipt["holdMilliseconds"] == nil)
    }

    @Test func aHeldClickHoldsSelectAndTheContactAroundIt() async throws {
        let wire = Wire()
        let receipt = try SimulatorInputTests.json(await Self.service(wire).run(
            ["remote", "select", "--at", "1", "0", "--hold", "1", "--simulator", Self.uuid]))
        #expect(receipt["holdMilliseconds"] as? Int == 1000)
        #expect(wire.events.first == .report(active: true, x: 65535, y: 0) && wire.events.last == .report(active: false, x: 65535, y: 0))
        #expect(wire.events.contains(.select("held [40, 40] [0, 1000000000]")))
    }

    // MARK: - Cancellation and failures

    @Test func cancellationBeforeTheContactSendsNothing() throws {
        var pressed = false
        let failure = #expect(throws: CancellationError.self) {
            try Self.click().perform(start: { Self.neverDown.start($0, uuid: "fixture", version: "") }, press: { pressed = true },
                                     pause: { _ in Issue.record("settled before the contact") }, isCancelled: { true })
        }
        #expect(failure != nil && !pressed)
        // Not cancelled: a stream that never put its contact down is a
        // failure with nothing sent, and select is not pressed.
        let ended = #expect(throws: CommandFailure.self) {
            try Self.click().perform(start: { Self.neverDown.start($0, uuid: "fixture", version: "") }, press: { pressed = true }, pause: { _ in })
        }
        #expect(ended?.code == .transportFailed && ended?.inputSent == CommandFailure.InputSent.none && !pressed)
    }

    @Test(arguments: ["settle", "after-settle", "press"])
    func cancellationAfterTheContactLiftsIt(_ point: String) throws {
        let wire = Wire()
        let checks = Mutex(0)
        #expect(throws: CancellationError.self) {
            try Self.click().perform(
                start: { wire.transport.start($0, uuid: "fixture", version: "") },
                press: {
                    if point == "press" { throw CancellationError() }
                    Issue.record("select pressed after cancellation")
                },
                pause: { _ in if point == "settle" { throw CancellationError() } },
                // The first look (before the contact) is not cancelled.
                isCancelled: { checks.withLock { $0 += 1; return point == "after-settle" && $0 > 1 } })
        }
        #expect(wire.events.first == .report(active: true, x: 16384, y: 49151))
        #expect(wire.events.last == .report(active: false, x: 16384, y: 49151))
        #expect(!wire.events.contains(.select("key 40")))
    }

    @Test func selectNotSentAfterTheContactIsAFailureWithATouchSent() async throws {
        let wire = Wire()
        wire.keyFailure.withLock { $0 = CommandFailure(.transportFailed, "The simulator HID service did not become ready; no input sent.", inputSent: .none) }
        let service = Self.service(wire)
        let failure = await #expect(throws: CommandFailure.self) {
            _ = try await service.run(["remote", "select", "--at", "0.5", "0.5", "--simulator", Self.uuid])
        }
        #expect(failure?.code == .transportFailed && failure?.inputSent == .possible)
        #expect(failure?.description.contains("select was not sent") == true && failure?.description.contains("was lifted") == true)
        #expect(wire.events.last == .report(active: false, x: 32768, y: 32768))
        // The release was confirmed, so the device is not quarantined.
        wire.keyFailure.withLock { $0 = nil }
        _ = try await service.run(["remote", "select", "--simulator", Self.uuid])
        #expect(wire.events.last == .select("key 40"))
    }

    @Test func anUnknownSelectOrReleaseIsAnUnknownOutcomeThatQuarantines() async throws {
        // Select's own outcome unknown: the contact is still lifted.
        let wire = Wire()
        wire.keyFailure.withLock { $0 = CommandFailure.inputDispatch(status: ADCInputOutcomeUnknown, message: "Input stopped after cancellation or transport failure.") }
        let service = Self.service(wire)
        let pressFailure = await #expect(throws: CommandFailure.self) {
            _ = try await service.run(["remote", "select", "--at", "0.5", "0.5", "--simulator", Self.uuid])
        }
        #expect(pressFailure?.code == .inputOutcomeUnknown && wire.events.last == .report(active: false, x: 32768, y: 32768))
        let quarantined = await #expect(throws: CommandFailure.self) {
            _ = try await service.run(["remote", "select", "--simulator", Self.uuid])
        }
        #expect(quarantined?.code == .deviceQuarantined)
        // The contact's release unconfirmed: unknown, with select attempted.
        let other = Wire()
        let release = await #expect(throws: CommandFailure.self) {
            _ = try await Self.service(other, transport: Self.unconfirmed(other)).run(
                ["remote", "select", "--at", "0.5", "0.5", "--simulator", SimulatorRemoteTests.uuid])
        }
        #expect(release?.code == .inputOutcomeUnknown && release?.inputSent == .possible)
        #expect(release?.description.contains("release is not confirmed") == true && other.events.contains(.select("key 40")))
        #expect(DeviceQuarantine.canLeaveInputHeld("remote"))
    }

    // MARK: - Operands, plans and front ends

    @Test func operandsAreCheckedWhenTheRequestIsBuilt() throws {
        let parsed = try AppleTVRemote.parse(["select", "--at", "0.25", "0.75"])
        let expected = AppleTVRemote.Route.click(try Self.click())
        #expect(parsed.name == "select" && parsed.route == expected && parsed.holdMicroseconds == AppleTVRemote.holdMicroseconds)
        #expect(try AppleTVRemote.parse(["select", "--hold", "1", "--at", "0", "1"]).holdMicroseconds == 1_000_000)
        let physical = try AppleTVRemote.parsePhysical(["select", "--at", "0.25", "0.75", "--hold", "1"])
        #expect(physical.route == expected && physical.held == 1_000_000)
        for operands in [["menu", "--at", "0.5", "0.5"], ["swipe-up", "--at", "0.5", "0.5"], ["select", "--at", "1.5", "0.5"],
                         ["select", "--at", "0.5", "-0.1"], ["select", "--at", "x", "0.5"], ["select", "--at", "0.5"],
                         ["select", "--at", "0.5", "0.5", "--at", "0.5", "0.5"], ["select", "--at", "0.5", "0.5", "--travel", "0.5"],
                         ["select", "--at", "nan", "0.5"], ["--at", "0.5", "0.5"]] {
            let failure = #expect(throws: CommandFailure.self) { try AppleTVRemote.parse(operands) }
            #expect(failure?.code == .usage, "\(operands)")
        }
        // The command line: two values after --at, for a simulator and a device.
        #expect(try request(["remote", "select", "--at", "0.25", "0.75", "--simulator", Self.uuid])
            == .simulatorInput(try SimulatorInput(device: Self.uuid, operation: "remote", operands: ["select", "--at", "0.25", "0.75"])))
        #expect(try request(["remote", "select", "--at", "0.25", "0.75", "--device", "tv"])
            == .physicalInput(CoreDeviceInput(device: "tv", operation: "remote", operands: ["select", "--at", "0.25", "0.75"])))
        for arguments in [["remote", "select", "--at", "0.25", "--simulator", Self.uuid],
                          ["remote", "select", "--at", "0.1", "0.2", "0.3", "--simulator", Self.uuid],
                          ["remote", "home", "--at", "0.1", "0.2", "--device", "tv"]] {
            let failure = #expect(throws: CommandFailure.self) { try request(arguments) }
            #expect(failure?.code == .usage, "\(arguments)")
        }
        // --report-focus combines with it.
        guard case .reportingFocus(let press, _) = try request(["remote", "select", "--at", "0.1", "0.2", "--report-focus", "--simulator", Self.uuid]) else {
            Issue.record("no focus report"); return
        }
        #expect(press == .simulatorInput(try SimulatorInput(device: Self.uuid, operation: "remote", operands: ["select", "--at", "0.1", "0.2"])))
    }

    @Test func theDryRunPlansTheClickAndTouchesNothing() async throws {
        let wire = Wire()
        var environment = SimulatorInputTests.environment(SimulatorInputTests.Sent())
        environment.lookup = { _ in Issue.record("Dry run looked the simulator up"); return SimulatorDeviceTests.info() }
        environment.remoteTouchStream = HoldTransport { _, _, _, _ in
            Issue.record("Dry run started a stream"); return HoldStream.Outcome(status: 1, surface: 0, message: "")
        }
        let service = CommandService(leases: SimulatorAccessibilityTests.usableLeases(), simulator: environment)
        let plan = try SimulatorInputTests.json(await service.run(["remote", "select", "--at", "0.25", "0.75", "--simulator", Self.uuid], dryRun: true))
        let click = try #require(plan["click"] as? [String: Any])
        #expect(click["x"] as? Double == 0.25 && click["y"] as? Double == 0.75 && click["settleMilliseconds"] as? Int == 150)
        #expect((plan["select"] as? [String: Any])?["usage"] as? Int == 40 && plan["usagePage"] as? Int == 13)
        #expect((plan["execution"] as? String)?.hasPrefix("In-process host XPC to the simulator's dtuhidd: hold one contact") == true)
        let physical = try AppleTVRemote.plan(CoreDeviceInput(device: "tv", operation: "remote", operands: ["select", "--at", "0.25", "0.75"]))
        #expect(physical["click"] != nil && (physical["execution"] as? String)?.contains("touch-pad service created for this call") == true)
        #expect(wire.events.isEmpty)
    }

    /// A plain select is exactly what it was: the key, no stream, the same
    /// receipt and plan.
    @Test func aPlainSelectIsUnchanged() async throws {
        let wire = Wire()
        let service = Self.service(wire, transport: HoldTransport { _, _, _, _ in
            Issue.record("A plain select started a stream"); return HoldStream.Outcome(status: 1, surface: 0, message: "")
        })
        #expect(try AppleTVRemote.parse(["select"]).route == .key(40))
        let receipt = try SimulatorInputTests.json(await service.run(["remote", "select", "--simulator", Self.uuid]))
        #expect(wire.events == [.select("key 40")])
        #expect(Set(receipt.keys) == ["backend", "device", "operation", "platform", "releaseVerified", "remote", "resolvedSimulatorUUID",
                                      "route", "screen", "status", "verified"])
        let route = try #require(receipt["route"] as? [String: Any])
        #expect(Set(route.keys) == ["service", "usagePage", "usage"] && route["service"] as? String == "com.apple.coredevice.feature.remote.hid.keyboard")
        #expect(route["usagePage"] as? Int == 7 && route["usage"] as? Int == 40)
        let plan = try SimulatorInputTests.json(await service.run(["remote", "select", "--simulator", Self.uuid], dryRun: true))
        #expect(plan["click"] == nil && plan["service"] as? String == "com.apple.coredevice.feature.remote.hid.keyboard")
        #expect(plan["execution"] as? String == "In-process host XPC to the simulator's dtuhidd (com.apple.coredevice.feature.remote.hid.keyboard): readiness barrier, the physical Indigo keyboard schedule with release on stop, completion barrier and a short drain before disconnect. No clipboard, helper executable or automatic replay.")
        let physical = try AppleTVRemote.plan(CoreDeviceInput(device: "tv", operation: "remote", operands: ["select"]))
        #expect(physical["click"] == nil && physical["execution"] as? String == "Read the device's details; only if they say it is an Apple TV, send one press in process over Apple CoreDevice/RemoteXPC, or for a swipe create a touch-pad service on the device's Universal HID service and send it one finger's reports. No helper executable, no retry.")
    }

    @Test func mcpTakesThePointAsTwoNumbers() throws {
        let tool = try #require(MCPTools.definitions.first { $0.name == "press_remote" })
        let args = try tool.command(["device": .string(Self.uuid), "button": "select", "at_x": 0.25, "at_y": 0.75])
        #expect(args == ["remote", "--simulator=\(Self.uuid)", "--at=0.25", "--at=0.75", "--", "select"])
        #expect(try request(args) == .simulatorInput(try SimulatorInput(device: Self.uuid, operation: "remote", operands: ["select", "--at", "0.25", "0.75"])))
        // One of the two alone is refused when the request is built.
        let half = try tool.command(["device": .string(Self.uuid), "button": "select", "at_x": 0.25])
        let failure = #expect(throws: CommandFailure.self) { try request(half) }
        #expect(failure?.code == .usage && failure?.description == RemoteClick.usage)
        #expect(throws: MCPError.self) { try tool.command(["device": .string(Self.uuid), "button": "select", "at_x": "left"]) }
    }

    /// The physical route runs the same sequence: the same stream, select on
    /// the device's key, and the click in the receipt.
    @Test func aPhysicalAppleTVTakesTheSameSequence() throws {
        let wire = Wire()
        let details = try JSONSerialization.data(withJSONObject: ["info": ["outcome": "success", "version": "651.32"], "result": [
            "identifier": "6F1D2C3B-4A59-4E87-9C10-0A1B2C3D4E5F", "properties": ["state": ["developerModeStatus": "enabled"],
                                                                                 "hardware": ["deviceType": "appleTV"]]]])
        let input = try CoreDeviceInput.validated(device: "tv", operation: "remote", operands: ["select", "--at", "0", "0.5"])
        var settles: [Duration] = []
        let data = try AppleTVRemote.execute(input, query: { _ in details }, key: { wire.add(.select("\($0.name) \($0.usage)")) },
                                             button: { _ in Issue.record("a button was pressed") },
                                             swipe: { _ in Issue.record("a swipe was sent") },
                                             clickTransport: wire.transport, pause: { settles.append($0) })
        let receipt = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(wire.events.first == .report(active: true, x: 0, y: 32768) && wire.events.last == .report(active: false, x: 0, y: 32768))
        #expect(wire.events.filter { $0 == .select("select 40") }.count == 1 && settles == [.milliseconds(150)])
        #expect((receipt["click"] as? [String: Any])?["release"] as? String == "confirmed-by-barrier" && receipt["remote"] as? String == "select")
        // Refused on a device that is not an Apple TV, before any contact.
        let phone = try JSONSerialization.data(withJSONObject: ["info": ["outcome": "success", "version": "651.32"], "result": [
            "identifier": "6F1D2C3B-4A59-4E87-9C10-0A1B2C3D4E5F", "properties": ["hardware": ["deviceType": "iPhone"]]]])
        #expect(throws: CommandFailure.self) {
            _ = try AppleTVRemote.execute(input, query: { _ in phone }, clickTransport: HoldTransport { _, _, _, _ in
                Issue.record("a phone got a contact"); return HoldStream.Outcome(status: 1, surface: 0, message: "")
            }, pause: { _ in })
        }
    }
}
