import Foundation
import MCP
import Testing
@testable import Manzanero

/// `remote sleep` and `remote wake` on a physical Apple TV: what is pressed,
/// and what is not, for each thing the device can answer.
struct AppleTVPowerTests {
    private static let uuid = "6F1D2C3B-4A59-4E87-9C10-0A1B2C3D4E5F"

    private static func details(type: String = "appleTV") throws -> Data {
        try JSONSerialization.data(withJSONObject: ["info": ["outcome": "success", "version": "651.32"], "result": [
            "identifier": uuid, "properties": ["state": ["developerModeStatus": "enabled"], "hardware": ["deviceType": type]]]])
    }

    /// A device that is awake or asleep by turns: each capture takes the
    /// next answer, and the last one repeats.
    private final class Device: @unchecked Sendable {
        var awake: [Bool]
        var pressed: [String] = []
        var captures = 0
        init(awake: [Bool]) { self.awake = awake }

        /// `controlCentre`: whether the system UI's tree shows Power Off.
        func environment(controlCentre: Bool = true) -> AppleTVPower.Environment {
            AppleTVPower.Environment(
                capture: {
                    self.captures += 1
                    let awake = self.awake.count > 1 ? self.awake.removeFirst() : self.awake[0]
                    return awake ? URL(fileURLWithPath: "/nonexistent/power.png") : nil
                },
                pressPowerOff: {
                    guard controlCentre else { return .notFound("Power Off is not in the tree.") }
                    self.pressed.append("power-off")
                    return .pressed(chosenBy: "identifier")
                },
                press: { self.pressed.append($0) },
                settle: { _ in })
        }
    }

    private static func run(_ name: String, _ environment: AppleTVPower.Environment, type: String = "appleTV",
                            isolation: isolated (any Actor)? = #isolation) async throws -> [String: Any] {
        let input = try CoreDeviceInput.validated(device: uuid, operation: "remote", operands: [name])
        let data = try await AppleTVPower.execute(input, details: try details(type: type), environment: environment)
        return try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    @Test func sleepOpensControlCentreAndPressesPowerOffByAccessibility() async throws {
        // Awake before, then asleep. No Home and no select.
        let device = Device(awake: [true, false])
        let result = try await Self.run("sleep", device.environment())
        #expect(device.pressed == ["lock", "power-off"])
        #expect(result["status"] as? String == "asleep" && result["verified"] as? Bool == true && result["exitCode"] as? Int == 0)
        #expect(result["pressed"] as? [String] == ["lock", "power-off"])
        #expect(result["controlCentreOpenedBy"] as? String == "lock" && result["powerOffChosenBy"] as? String == "identifier")
    }

    @Test func sleepPressesNothingMoreWhenControlCentreDoesNotShowPowerOff() async throws {
        let unseen = Device(awake: [true])
        let result = try await Self.run("sleep", unseen.environment(controlCentre: false))
        #expect(unseen.pressed == ["lock"] && result["pressed"] as? [String] == ["lock"])
        #expect(result["status"] as? String == "power-off-not-found" && result["exitCode"] as? Int == 1)
        #expect(result["powerOffChosenBy"] == nil && (result["action"] as? String)?.contains("Power Off is not in the tree.") == true)
        // No screenshot is taken to wait for a sleep that was not asked for.
        #expect(unseen.captures == 1)
    }

    @Test func sleepPressesNothingOnASleepingDeviceAndSaysWhenItStaysAwake() async throws {
        let asleep = Device(awake: [false])
        let first = try await Self.run("sleep", asleep.environment())
        #expect(asleep.pressed.isEmpty && asleep.captures == 1 && first["status"] as? String == "already-asleep")
        // Power Off was pressed and the device still gives screenshots:
        // said, and nothing pressed again.
        let stubborn = Device(awake: [true])
        let second = try await Self.run("sleep", stubborn.environment())
        #expect(stubborn.pressed == ["lock", "power-off"] && second["status"] as? String == "not-asleep")
        #expect(second["verified"] as? Bool == false && second["exitCode"] as? Int == 1)
        #expect(stubborn.captures == 1 + AppleTVPower.checks)
    }

    @Test func wakePressesHomeOnceOnlyOnASleepingDevice() async throws {
        let awake = Device(awake: [true])
        let first = try await Self.run("wake", awake.environment())
        #expect(awake.pressed.isEmpty && first["status"] as? String == "already-awake")
        let asleep = Device(awake: [false, false, true])
        let second = try await Self.run("wake", asleep.environment())
        #expect(asleep.pressed == ["home"] && second["status"] as? String == "awake" && second["exitCode"] as? Int == 0)
        let slow = Device(awake: [false])
        let third = try await Self.run("wake", slow.environment())
        #expect(slow.pressed == ["home"] && third["status"] as? String == "not-awake" && third["exitCode"] as? Int == 1)
    }

    private static let hidNotReady = CommandFailure(.transportFailed, "Apple HID service did not become ready; no input sent.", inputSent: .none)

    /// A device asleep for hours refuses the press before any input; the
    /// wake waits and asks again, and still presses Home once.
    @Test func wakeWaitsForTheHIDServiceAndStillPressesOnce() async throws {
        let device = Device(awake: [false, false, true])
        var environment = device.environment()
        var refusals = 2, waits: [Duration] = []
        environment.press = { name in
            if refusals > 0 { refusals -= 1; throw Self.hidNotReady }
            device.pressed.append(name)
        }
        environment.settle = { waits.append($0) }
        let result = try await Self.run("wake", environment)
        #expect(device.pressed == ["home"] && result["status"] as? String == "awake" && result["hidWaits"] as? Int == 2)
        #expect(waits.prefix(2) == [AppleTVPower.hidWaitInterval, AppleTVPower.hidWaitInterval])
    }

    @Test func wakeGivesUpOnTheHIDServiceWithNothingSentAndRetriesNothingElse() async throws {
        let device = Device(awake: [false])
        var environment = device.environment()
        var asked = 0
        environment.press = { _ in asked += 1; throw Self.hidNotReady }
        let failure = await #expect(throws: CommandFailure.self) { _ = try await Self.run("wake", environment) }
        #expect(failure?.code == .deviceNotReady && failure?.inputSent == CommandFailure.InputSent.none)
        #expect(asked == AppleTVPower.hidWaits + 1 && device.pressed.isEmpty)
        // Any other failure is not waited on.
        asked = 0
        environment.press = { _ in asked += 1; throw CommandFailure(.transportFailed, "The connection failed.", inputSent: .none) }
        let other = await #expect(throws: CommandFailure.self) { _ = try await Self.run("wake", environment) }
        #expect(other?.code == .transportFailed && asked == 1)
    }

    @Test func wakeOnAnAppleTVIsRemoteWakeUnderItsOwnName() async throws {
        let asleep = Device(awake: [false, true])
        let input = try CoreDeviceInput.validated(device: Self.uuid, operation: "remote", operands: ["wake"])
        let data = try await AppleTVPower.execute(input, details: try Self.details(), environment: asleep.environment(), operation: "wake")
        let result = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(result["operation"] as? String == "wake" && result["remote"] == nil && result["status"] as? String == "awake")
        let service = CommandService(readinessQuery: { _ in Issue.record("Dry run queried the device"); return Data() })
        let plan = try #require(JSONSerialization.jsonObject(with: try await service.run(["wake", "--device", Self.uuid], dryRun: true).data) as? [String: Any])
        #expect((plan["appleTV"] as? String)?.contains("remote wake") == true)
    }

    @Test func aFailureAfterAPressSaysInputMayHaveGone() async throws {
        let device = Device(awake: [true])
        var environment = device.environment()
        environment.pressPowerOff = { throw CommandFailure(.transportFailed, "The session failed.", inputSent: .none) }
        let failure = await #expect(throws: CommandFailure.self) { _ = try await Self.run("sleep", environment) }
        #expect(device.pressed == ["lock"] && failure?.inputSent != CommandFailure.InputSent.none)
    }

    @Test func anotherDeviceAndOptionsAreRefusedBeforeAnyPress() async throws {
        let device = Device(awake: [true])
        let failure = await #expect(throws: CommandFailure.self) { _ = try await Self.run("sleep", device.environment(), type: "iPhone") }
        #expect(failure?.code == .unsupportedOperation && device.pressed.isEmpty && device.captures == 0)
        for operands in [["sleep", "--hold", "1"], ["wake", "--travel", "0.5"]] {
            let usage = #expect(throws: CommandFailure.self) { try CoreDeviceInput.validated(device: Self.uuid, operation: "remote", operands: operands) }
            #expect(usage?.code == .usage)
        }
    }

    private static let captureFailed = CommandFailure(.toolFailed, "xcrun failed (1): ERROR: The screen capture operation failed (com.apple.dt.CoreDeviceError error 25004 (0x61AC))", inputSent: .none)

    /// Error 25004 before a wake: Home is pressed once, as on a sleeping
    /// device, and 25004 while waiting means not awake yet.
    @Test func wakePressesHomeOnceWhenTheScreenshotIsRefusedWith25004() async throws {
        let device = Device(awake: [false])
        var environment = device.environment()
        var answers: [Bool?] = [nil, nil, true]  // nil: refused with 25004
        environment.capture = {
            device.captures += 1
            let next = answers.count > 1 ? answers.removeFirst() : answers[0]
            guard let awake = next else { throw Self.captureFailed }
            return awake ? URL(fileURLWithPath: "/nonexistent/power.png") : nil
        }
        let result = try await Self.run("wake", environment)
        #expect(device.pressed == ["home"] && result["status"] as? String == "awake" && result["exitCode"] as? Int == 0)
        #expect((result["screenshotRefused"] as? String)?.contains("25004") == true)
        // Still refused after the press: said, and Home not pressed again.
        let stubborn = Device(awake: [false])
        var refusing = stubborn.environment()
        refusing.capture = { stubborn.captures += 1; throw Self.captureFailed }
        let second = try await Self.run("wake", refusing)
        #expect(stubborn.pressed == ["home"] && second["status"] as? String == "not-awake" && second["exitCode"] as? Int == 1)
        #expect(stubborn.captures == 1 + AppleTVPower.checks)
    }

    /// `sleep` does not take 25004 for sleep or for awake: it presses nothing.
    @Test func sleepPressesNothingWhenTheScreenshotIsRefusedWith25004() async throws {
        let device = Device(awake: [true])
        var environment = device.environment()
        environment.capture = { throw Self.captureFailed }
        _ = await #expect(throws: CommandFailure.self) { _ = try await Self.run("sleep", environment) }
        #expect(device.pressed.isEmpty)
        #expect(AppleTVPower.captureRefused(Self.captureFailed) && !AppleTVPower.isAsleep(Self.captureFailed))
    }

    @Test func aSleepingDeviceIsToldByItsRefusedScreenshot() {
        #expect(AppleTVPower.isAsleep(CommandFailure(.toolFailed, "xcrun failed (1): ERROR: Display reports zero-sized native size (com.apple.dt.CoreDeviceError error 25005 (0x61AD))", inputSent: .none)))
        #expect(!AppleTVPower.isAsleep(CommandFailure(.timeout, "devicectl timed out.", inputSent: .none)))
    }

    @Test func theSystemUIProcessIsFoundAmongTheDevicesProcesses() throws {
        let processes = try JSONSerialization.data(withJSONObject: ["result": ["runningProcesses": [
            ["executable": "file:///Applications/PineBoard.app/PineBoard", "processIdentifier": 41],
            ["executable": "file:///Applications/TVSystemUIService.app/TVSystemUIService", "processIdentifier": 10040]]]])
        #expect(AppleTVPower.systemUIProcess(processes) == 10040)
        #expect(AppleTVPower.systemUIProcess(Data("{}".utf8)) == nil)
    }

    /// CoreDevice's refusal of every screenshot on a device without the
    /// capability, as `ToolRunner` throws it.
    static let noScreenshots = CommandFailure(.toolFailed, """
        xcrun failed (1): ERROR: This device does not support “Capture Screenshot”. (com.apple.dt.CoreDeviceError error 1001 (0x3E9))
               CapabilityName = Capture Screenshot
        """, inputSent: .unknown)

    /// A device that takes no screenshots: each tree read takes the next
    /// answer (asleep or not, or a failure), and the last one repeats.
    private final class TreeDevice: @unchecked Sendable {
        var asleep: [Bool?]
        var pressed: [String] = []
        var trees = 0
        /// How Power Off is chosen, or nil when it is not found.
        var powerOff: String? = "place"
        init(asleep: [Bool?]) { self.asleep = asleep }
        func environment() -> AppleTVPower.Environment {
            AppleTVPower.Environment(
                capture: { throw AppleTVPowerTests.noScreenshots },
                pressPowerOff: {
                    guard self.powerOff != nil else { return .notFound("Power Off was found neither way.") }
                    self.pressed.append("power-off")
                    return .pressed(chosenBy: self.powerOff!)
                },
                press: { self.pressed.append($0) },
                settle: { _ in },
                treeShowsSleep: {
                    self.trees += 1
                    let answer = self.asleep.count > 1 ? self.asleep.removeFirst() : self.asleep[0]
                    guard let answer else { throw CommandFailure(.transportFailed, "AX tree stage=snapshot failed.", inputSent: .none) }
                    return answer
                })
        }
    }

    @Test func withoutScreenshotsSleepAndWakeReadTheTree() async throws {
        let sleeper = TreeDevice(asleep: [false, true])
        let slept = try await Self.run("sleep", sleeper.environment())
        // Control Centre opened by one held Home, not the power button; the
        // sleep is then read from the tree.
        #expect(sleeper.pressed == ["home-hold", "power-off"] && slept["status"] as? String == "asleep")
        #expect(slept["sleepStateFrom"] as? String == "tree" && slept["controlCentreOpenedBy"] as? String == "home-hold")
        #expect(slept["powerOffChosenBy"] as? String == "place" && sleeper.trees == 2)
        let waker = TreeDevice(asleep: [true, false])
        let woke = try await Self.run("wake", waker.environment())
        #expect(waker.pressed == ["home"] && woke["status"] as? String == "awake" && woke["sleepStateFrom"] as? String == "tree")
        // Already in the state asked for: nothing pressed.
        let asleep = TreeDevice(asleep: [true])
        #expect(try await Self.run("sleep", asleep.environment())["status"] as? String == "already-asleep" && asleep.pressed.isEmpty)
        let awake = TreeDevice(asleep: [false])
        #expect(try await Self.run("wake", awake.environment())["status"] as? String == "already-awake" && awake.pressed.isEmpty)
    }

    /// A hold toggles Control Centre: when Power Off is not found after it,
    /// no second hold (and no power button) is sent.
    @Test func withoutScreenshotsTheHoldIsSentOnceEvenWhenPowerOffIsNotFound() async throws {
        let device = TreeDevice(asleep: [false])
        device.powerOff = nil
        let result = try await Self.run("sleep", device.environment())
        #expect(device.pressed == ["home-hold"] && result["pressed"] as? [String] == ["home-hold"])
        #expect(result["status"] as? String == "power-off-not-found" && result["exitCode"] as? Int == 1)
        #expect((result["action"] as? String)?.contains("Home was held once") == true)
        // No tree read waits for a sleep that was not asked for.
        #expect(device.trees == 1)
    }

    /// After a press by place the sleep check still runs, on the tree.
    @Test func withoutScreenshotsAPressByPlaceIsCheckedOnTheTree() async throws {
        let device = TreeDevice(asleep: [false])
        let result = try await Self.run("sleep", device.environment())
        #expect(device.pressed == ["home-hold", "power-off"] && result["status"] as? String == "not-asleep")
        #expect(result["powerOffChosenBy"] as? String == "place" && device.trees == 1 + AppleTVPower.checks)
    }

    // MARK: Power Off by place

    private static let systemUIPid = 10040

    /// A system UI tree: a collection (`_TVSPCollectionView`, 5004
    /// `UICollectionView`) whose children are cells of the given sizes, in
    /// order, under the application element; an identifier on the first
    /// cell when `identifier` is given.
    private static func systemUITree(cells: [(Double, Double)], identifier: String? = nil, firstVisible: Bool = true,
                                     collections: Int = 1, firstClass: String = "UICollectionViewCell") throws -> Data {
        var nodes: [[String: Any]] = [["id": "n0", "depth": 0, "children": [], "label": "TVSystemUIService",
                                       "handle": "ax:\(systemUIPid):1"]]
        var rootChildren: [String] = []
        for collection in 0..<collections {
            let gridID = "n\(nodes.count)"
            rootChildren.append(gridID)
            let grid = nodes.count
            nodes.append(["id": gridID, "parentId": "n0", "depth": 1, "children": [], "visible": true,
                          "frame": ["x": 1400, "y": 140, "width": 560, "height": 560],
                          "nativeAttributes": ["5003": "_TVSPCollectionView", "5004": "UICollectionView"],
                          "handle": "ax:\(systemUIPid):\(String(100 + collection, radix: 16))"])
            var children: [String] = []
            for (index, size) in cells.enumerated() {
                let id = "n\(nodes.count)"
                children.append(id)
                var cell: [String: Any] = ["id": id, "parentId": gridID, "depth": 2, "children": [],
                    "label": "Tile \(index)", "visible": index == 0 ? firstVisible : true,
                    "frame": ["x": 1418, "y": 155, "width": size.0, "height": size.1],
                    "nativeAttributes": ["5003": "_TVSPRendererHostingCollectionViewCell",
                                         "5004": index == 0 ? firstClass : "UICollectionViewCell"],
                    "handle": "ax:\(systemUIPid):\(String(1000 * (collection + 1) + index, radix: 16))"]
                if index == 0, let identifier { cell["identifier"] = identifier }
                nodes.append(cell)
            }
            nodes[grid]["children"] = children
        }
        nodes[0]["children"] = rootChildren
        // Status items with identifiers, as tvOS 26.6.1 has around the grid.
        nodes.append(["id": "n\(nodes.count)", "parentId": "n0", "depth": 1, "children": [], "visible": true,
                      "identifier": "com.apple.status.clockItem", "handle": "ax:\(systemUIPid):ffff"])
        return try JSONSerialization.data(withJSONObject: ["application": ["pid": systemUIPid, "selection": "explicit-pid"], "nodes": nodes])
    }

    /// tvOS 26.6.1's grid: Power Off 208 x 208 first, four 208 x 96 and four 96 x 96.
    private static let tvOS26Cells: [(Double, Double)] = [(208, 208)] + Array(repeating: (208, 96), count: 4) + Array(repeating: (96, 96), count: 4)

    private static let missing = CommandFailure(.targetUnresolved, "Native AX press failed: selector has no match in the fresh bounded snapshot.", inputSent: .none)

    /// Runs `pressPowerOff` against fakes: the identifier press refused as
    /// missing unless `identifierPresses`, and `tree` as the system UI's tree.
    private static func choose(tree: Data, identifierPresses: Bool = false, handleFailure: CommandFailure? = nil,
                               isolation: isolated (any Actor)? = #isolation) async throws -> (AppleTVPower.PowerOffPress, [String], Int) {
        var presses: [String] = [], reads = 0
        let outcome = try await AppleTVPower.pressPowerOff(systemUI: Int32(systemUIPid), pressByIdentifier: {
            guard identifierPresses else { throw missing }
            presses.append("identifier")
        }, readTree: {
            reads += 1
            return tree
        }, pressByHandle: { handle in
            if let handleFailure { throw handleFailure }
            presses.append(handle)
        })
        return (outcome, presses, reads)
    }

    @Test func aTvOS26GridWithoutIdentifiersHasPowerOffChosenByPlace() async throws {
        let (outcome, presses, reads) = try await Self.choose(tree: Self.systemUITree(cells: Self.tvOS26Cells))
        #expect(outcome == .pressed(chosenBy: "place") && reads == 1)
        // The first cell's handle, the 208 x 208 square.
        #expect(presses == ["ax:\(Self.systemUIPid):\(String(1000, radix: 16))"])
    }

    @Test func anIdentifierIsPressedAsBeforeAndNoTreeIsRead() async throws {
        let (outcome, presses, reads) = try await Self.choose(tree: Data(), identifierPresses: true)
        #expect(outcome == .pressed(chosenBy: "identifier") && presses == ["identifier"] && reads == 0)
    }

    /// The identifier in the tree with its press refused: no place is chosen instead.
    @Test func aRefusedPressOfThePresentIdentifierChoosesNoPlace() async throws {
        let tree = try Self.systemUITree(cells: Self.tvOS26Cells, identifier: AppleTVPower.powerOffIdentifier)
        let (outcome, presses, _) = try await Self.choose(tree: tree)
        guard case .notFound(let reason) = outcome else { Issue.record("pressed: \(outcome)"); return }
        #expect(presses.isEmpty && reason.contains("is in the system UI's tree"))
    }

    @Test func aGridThatDoesNotGivePowerOffByPlaceIsRefusedWithNothingPressed() async throws {
        let cases: [(String, Data)] = [
            ("no collection", try JSONSerialization.data(withJSONObject: ["nodes": [["id": "n0", "children": [], "handle": "ax:1:1"]]])),
            ("tie", try Self.systemUITree(cells: [(208, 208), (208, 208)] + Array(repeating: (96, 96), count: 4))),
            ("first not the largest", try Self.systemUITree(cells: [(96, 96), (208, 208)] + Array(repeating: (96, 96), count: 4))),
            ("not square", try Self.systemUITree(cells: [(208, 300)] + Array(repeating: (96, 96), count: 5))),
            ("fewer than 5 cells", try Self.systemUITree(cells: [(208, 208), (96, 96), (96, 96), (96, 96)])),
            ("not visible", try Self.systemUITree(cells: Self.tvOS26Cells, firstVisible: false)),
            ("two collections", try Self.systemUITree(cells: Self.tvOS26Cells, collections: 2)),
            ("first child not a cell", try Self.systemUITree(cells: Self.tvOS26Cells, firstClass: "UIView")),
        ]
        for (name, tree) in cases {
            let (outcome, presses, _) = try await Self.choose(tree: tree)
            guard case .notFound(let reason) = outcome else { Issue.record("\(name): pressed"); continue }
            #expect(presses.isEmpty, "\(name)")
            #expect(reason.contains("found neither by its identifier sleep nor by place"), "\(name): \(reason)")
        }
    }

    /// No label is compared: the same grid in another language gives the same choice.
    @Test func thePlaceDoesNotDependOnLabels() throws {
        let tree = try Self.systemUITree(cells: Self.tvOS26Cells)
        var root = try #require(JSONSerialization.jsonObject(with: tree) as? [String: Any])
        root["nodes"] = (root["nodes"] as? [[String: Any]])?.map { node in var node = node; node.removeValue(forKey: "label"); return node }
        let unlabelled = try JSONSerialization.data(withJSONObject: root)
        #expect(try AppleTVPower.powerOffByPlace(tree).get() == AppleTVPower.powerOffByPlace(unlabelled).get())
    }

    @Test func aPressByPlaceThatSendsNothingIsNotFoundAndAnyOtherFailureIsThrown() async throws {
        let tree = try Self.systemUITree(cells: Self.tvOS26Cells)
        let (outcome, _, _) = try await Self.choose(tree: tree, handleFailure: Self.missing)
        guard case .notFound(let reason) = outcome else { Issue.record("pressed"); return }
        #expect(reason.contains("chosen by place"))
        let sent = CommandFailure(.transportFailed, "The session ended.", inputSent: .unknown)
        await #expect(throws: CommandFailure.self) { _ = try await Self.choose(tree: tree, handleFailure: sent) }
        let none = try await AppleTVPower.pressPowerOff(systemUI: nil, pressByIdentifier: { Issue.record("pressed") },
            readTree: { Issue.record("read"); return Data() }, pressByHandle: { _ in Issue.record("pressed") })
        guard case .notFound = none else { Issue.record("pressed without a process"); return }
    }

    @Test func withoutScreenshotsATreeThatCannotBeReadSendsNothing() async throws {
        for name in ["sleep", "wake"] {
            let device = TreeDevice(asleep: [nil])
            let failure = await #expect(throws: CommandFailure.self) { try await Self.run(name, device.environment()) }
            #expect(device.pressed.isEmpty && failure?.inputSent == CommandFailure.InputSent.none)
            #expect(failure?.description.contains("whether it is asleep is unknown") == true)
        }
    }

    /// A device that gives screenshots never reads its tree.
    @Test func theScreenshotRouteDoesNotReadTheTree() async throws {
        let device = Device(awake: [true, false])
        var environment = device.environment()
        environment.treeShowsSleep = { Issue.record("The tree was read"); return false }
        let result = try await Self.run("sleep", environment)
        #expect(result["status"] as? String == "asleep" && result["sleepStateFrom"] as? String == "screenshot")
        #expect(!AppleTVPower.captureCapabilityRefusal(Self.captureFailed) && AppleTVPower.captureCapabilityRefusal(Self.noScreenshots))
        #expect(!AppleTVPower.captureCapabilityRefusal(AssumedDisplayTests.refusal))
    }

    @Test func sleepIsPineBoardFrontmostWithItsBlackWindow() throws {
        let processes = try JSONSerialization.data(withJSONObject: ["result": ["runningProcesses": [
            ["executable": "file:///Applications/PineBoard.app/PineBoard", "processIdentifier": 41],
            ["executable": "file:///Applications/TVSystemUIService.app/TVSystemUIService", "processIdentifier": 10040]]]])
        func tree(pid: Int, labels: [String]) throws -> Data {
            try JSONSerialization.data(withJSONObject: ["application": ["pid": pid, "selection": "frontmost"],
                "nodes": labels.map { ["id": 0, "label": $0, "nativeAttributes": ["class": $0]] }])
        }
        #expect(try AppleTVPower.asleepInTree(tree(pid: 41, labels: ["PineBoard", "PBHotBlackWindow"]), processes: processes))
        #expect(try !AppleTVPower.asleepInTree(tree(pid: 41, labels: ["PineBoard", "Home"]), processes: processes))
        #expect(try !AppleTVPower.asleepInTree(tree(pid: 10040, labels: ["PBHotBlackWindow"]), processes: processes))
        #expect(throws: CommandFailure.self) { try AppleTVPower.asleepInTree(Data("{}".utf8), processes: processes) }
        #expect(throws: CommandFailure.self) { try AppleTVPower.asleepInTree(tree(pid: 41, labels: []), processes: Data("{}".utf8)) }
    }

    @Test func theDryRunPlanNamesThePressesAndTheMCPToolTakesTheNames() async throws {
        let service = CommandService(readinessQuery: { _ in Issue.record("Dry run queried the device"); return Data() })
        for (name, presses) in [("sleep", ["lock": 1, "home-hold": 1, "power-off": 1]), ("wake", ["home": 1])] {
            let output = try await service.run(["remote", name, "--device", Self.uuid], dryRun: true)
            let plan = try #require(JSONSerialization.jsonObject(with: output.data) as? [String: Any])
            #expect(plan["remote"] as? String == name && plan["maximumPresses"] as? [String: Int] == presses)
        }
        let tool = try #require(MCPTools.definitions.first { $0.name == "press_remote" })
        let args = try tool.command(["device": .string(Self.uuid), "platform": "physical", "button": "sleep"])
        #expect(args == ["remote", "--device=\(Self.uuid)", "--", "sleep"])
    }
}
