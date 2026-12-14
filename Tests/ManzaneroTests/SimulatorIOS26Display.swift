import AppleDeviceBridge
import Foundation
import Testing
@testable import Manzanero

/// An iOS 26.5 simulator's display information (Xcode 27.3, 2026-12-14)
/// names no `uniqueId` for its display and gives `backlightState: unknown`
/// for it while the screen is on. Trees and hit tests need neither; touch
/// takes an unlocked SpringBoard as awake, and a Universal HID touch goes to
/// the one touchscreen named `CoreDevice touchscreen(nil)` when the primary
/// display is the only one with a framebuffer. A display without an
/// identifier is accepted only on a runtime older than 27, as simctl's list
/// names it.
@Suite(.cleansLeaseDirectories)
struct SimulatorIOS26DisplayTests {
    static let uuid = SimulatorInputTests.uuid

    /// The answer's shape as read from the iOS 26.5 simulator (trimmed).
    static func ios26(backlight: String = "unknown", others: [[String: Any]] = ios26Others) -> Data {
        let display: [String: Any] = ["primary": true, "type": ["integrated": [String: Any]()], "backlightState": backlight,
            "displayId": 1, "bounds": [[0, 0], [1206, 2622]], "nativeSize": [1206, 2622], "nativeOrientation": "rot0",
            "currentOrientation": "rot0", "pointScale": 3, "name": "LCD"]
        let root: [String: Any] = ["info": ["outcome": "success"], "result": ["backlightState": "off", "displays": [display] + others,
            "orientation": ["currentDeviceNonFlatOrientation": "portrait", "currentDeviceOrientation": "unknown",
                            "currentDeviceOrientationLocked": false]]]
        return try! JSONSerialization.data(withJSONObject: root, options: [.sortedKeys])
    }

    /// The iOS 26.5 simulator's other displays, as measured: TVOut and
    /// Wireless, neither with a framebuffer.
    static var ios26Others: [[String: Any]] { [
        ["primary": false, "type": ["external": [String: Any]()], "backlightState": "unknown", "displayId": 2,
         "nativeSize": [0, 0], "nativeOrientation": "rot0", "currentOrientation": "rot0", "pointScale": 1, "name": "TVOut"],
        ["primary": false, "type": ["wireless": [String: Any]()], "backlightState": "unknown", "displayId": 3,
         "nativeSize": [0, 0], "nativeOrientation": "rot0", "currentOrientation": "rot0", "pointScale": 1, "name": "Wireless"]] }

    /// A second display with a framebuffer and no identifier, which leaves
    /// the unnamed touchscreen without one display to belong to.
    static var secondFramebuffer: [String: Any] { ["primary": false, "type": ["integrated": [String: Any]()],
        "backlightState": "unknown", "displayId": 4, "nativeSize": [1206, 2622], "nativeOrientation": "rot0",
        "currentOrientation": "rot0", "pointScale": 3, "name": "LCD-1"] }

    /// The display as an iOS 26.5 simulator's: the runtime simctl's list names.
    static func display26(backlight: String = "unknown") throws -> SimulatorDisplay {
        try SimulatorDisplay(ios26(backlight: backlight), runtime: { "iOS 26.5" })
    }

    @Test(arguments: [("iOS 26.5", 26), ("iOS 27.3", 27), ("tvOS 26.6.1", 26), ("watchOS 27", 27)])
    func runtimeMajorVersions(runtime: String, major: Int) {
        #expect(SimulatorListing.majorVersion(runtime) == major)
    }

    @Test func runtimesOfAnotherShapeHaveNoVersion() {
        for runtime in ["", "iOS", "xrOS-2-0", "iOS twenty", "iOS 26.5 beta"] {
            #expect(SimulatorListing.majorVersion(runtime) == nil, "\(runtime)")
        }
    }

    @Test func theRuntimeComesFromTheListing() throws {
        let simulators = [SimulatorListing(name: "old", udid: Self.uuid, state: "Booted", runtime: "iOS 26.5"),
                          SimulatorListing(name: "new", udid: "AAAAAAAA-0000-4000-8000-0000000000FF", state: "Booted", runtime: "iOS 27.3")]
        let found = try withSimulators(simulators) { () throws -> [String?] in
            try [Self.uuid, Self.uuid.lowercased(), "AAAAAAAA-0000-4000-8000-000000000ABC"].map { try SimulatorListing.runtime(of: $0) }
        }
        #expect(found == ["iOS 26.5", "iOS 26.5", nil])
    }

    @Test func aMissingIdentifierIsRefusedOnIOS27AndLater() throws {
        for runtime in ["iOS 27.3", "iOS 28.0"] {
            let failure = try #require(throws: CommandFailure.self) { try SimulatorDisplay(Self.ios26(), runtime: { runtime }) }
            #expect(failure.code == .transportFailed && failure.inputSent == .none, "\(runtime)")
            #expect(failure.description == SimulatorDisplay.noPrimary, "\(runtime)")
        }
    }

    @Test func aMissingIdentifierIsRefusedWhenTheRuntimeIsUnknown() throws {
        for runtime: String? in [nil, "iOS", "xrOS-2-0"] {
            let failure = try #require(throws: CommandFailure.self) { try SimulatorDisplay(Self.ios26(), runtime: { runtime }) }
            #expect(failure.code == .transportFailed && failure.inputSent == .none, "\(String(describing: runtime))")
        }
        let unread = try #require(throws: CommandFailure.self) { try SimulatorDisplay(Self.ios26()) }
        #expect(unread.description.contains("names no runtime"))
    }

    @Test func aDisplayWithAnIdentifierDoesNotAskTheRuntime() throws {
        var asked = 0
        let display = try SimulatorDisplay(SimulatorInputTests.displayJSON(), runtime: { asked += 1; return nil })
        #expect(display.displayUUID == SimulatorInputTests.primaryDisplay && asked == 0)
    }

    @Test func aTapOnIOS27WithoutAnIdentifierSendsNothing() async throws {
        let sent = SimulatorInputTests.Sent()
        sent.displays = [Self.ios26(backlight: "activeOn")]
        let failure = try #require(await #expect(throws: CommandFailure.self) {
            _ = try await SimulatorInputTests.service(sent).run(["tap", "0.5", "0.5", "--simulator", Self.uuid])
        })
        #expect(failure.code == .transportFailed && failure.inputSent == .none && failure.description == SimulatorDisplay.noPrimary)
        #expect(sent.touches.isEmpty && sent.runtimeReads == 1)
    }

    @Test func aDisplayWithoutAnIdentifierIsReadForAccessibility() throws {
        let display = try Self.display26()
        #expect(display.isPrimary && display.displayUUID == nil && display.rotation == 0 && display.backlight == "unknown")
        let info = SimulatorDeviceTests.info(width: 402, height: 874, scale: 3)
        let ax = display.accessibility(info)
        #expect(ax.bounds.width == 402 && ax.bounds.height == 874 && ax.orientation == "rot0")
    }

    @Test func touchWithoutAnAwakeStateIsRefusedWithTheReason() throws {
        let display = try Self.display26()
        let failure = try #require(throws: CommandFailure.self) { try display.touch() }
        #expect(failure.code == .displayOff && failure.inputSent == .none)
        #expect(failure.description.contains("gives no awake state") && failure.description.contains("iOS 26"))
        // An off display keeps the sentence it had.
        let off = try SimulatorDisplay(SimulatorInputTests.displayJSON(backlight: "off"))
        let dark = try #require(throws: CommandFailure.self) { try off.touch() }
        #expect(dark.code == .displayOff && dark.description.contains("Press button home"))
    }

    @Test func theOnlyFramebufferDisplayWithoutAnIdentifierNamesTheUnnamedTouchscreen() throws {
        #expect(try Self.display26().touchscreen() == ADCUnnamedTouchscreen && ADCUnnamedTouchscreen == "nil")
        // A display with an identifier (iOS 27.3) is unchanged.
        let named = try SimulatorDisplay(SimulatorInputTests.displayJSON())
        #expect(try named.touchscreen() == SimulatorInputTests.primaryDisplay)
    }

    @Test func aSecondFramebufferDisplayLeavesTheTouchscreenUnchosen() throws {
        let display = try SimulatorDisplay(Self.ios26(others: Self.ios26Others + [Self.secondFramebuffer]), runtime: { "iOS 26.5" })
        let failure = try #require(throws: CommandFailure.self) { try display.touchscreen() }
        #expect(failure.code == .unsupportedOperation && failure.inputSent == .none)
        #expect(failure.description.contains("not its only one with a framebuffer"))
    }

    // MARK: - The touchscreen's choice in a connectedServices listing (ADCSelectTouchscreen)

    /// The bridge's choice over a listing given as Product and service ID pairs.
    static func select(_ services: [(String?, UInt64)], _ display: String) -> UInt64? {
        let names: [UnsafeMutablePointer<CChar>?] = services.map { $0.0.flatMap { strdup($0) } }
        defer { names.forEach { free($0) } }
        let products: [UnsafePointer<CChar>?] = names.map { $0.map { UnsafePointer($0) } }
        let identifiers = services.map(\.1)
        var selected: UInt64 = 99
        let status = ADCSelectTouchscreen(products, identifiers, services.count, display, &selected)
        return status == 0 ? selected : (selected == 0 ? nil : 0)
    }

    /// The iOS 26.5 simulator's listing, as measured.
    static let listing26: [(String?, UInt64)] = [("CoreDevice touchscreen(nil)", 257), ("CoreDevice keyboard", 512),
                                                 ("CoreDevice mainScreenButtons", 1026), ("CoreDevice avpCustom", 1280)]

    @Test func theUnnamedTouchscreenIsChosenByItsExactName() {
        #expect(Self.select(Self.listing26, ADCUnnamedTouchscreen) == 257)
        // Never a near match: a UUID-named touchscreen is not the unnamed one.
        #expect(Self.select([("CoreDevice touchscreen(nil) ", 257), ("CoreDevice touchscreen(NIL)", 258)], ADCUnnamedTouchscreen) == nil)
    }

    @Test func aMissingTouchscreenIsNotChosen() {
        #expect(Self.select(Array(Self.listing26.dropFirst()), ADCUnnamedTouchscreen) == nil)
        #expect(Self.select([], ADCUnnamedTouchscreen) == nil)
        // A service without an identifier is not one to send to.
        #expect(Self.select([("CoreDevice touchscreen(nil)", 0)], ADCUnnamedTouchscreen) == nil)
    }

    @Test func twoCandidatesAreNotChosen() {
        #expect(Self.select(Self.listing26 + [("CoreDevice touchscreen(nil)", 260)], ADCUnnamedTouchscreen) == nil)
    }

    @Test func theIOS27ListingStillChoosesByTheDisplaysIdentifier() {
        let primary = SimulatorInputTests.primaryDisplay, resizable = "AAAAAAAA-0000-4000-8000-0000000000EE"
        let listing27: [(String?, UInt64)] = [("CoreDevice touchscreen(\(primary))", 257), ("CoreDevice touchscreen(\(resizable))", 260),
                                              ("CoreDevice keyboard", 512), (nil, 600), ("CoreDevice touchscreenGesture", 1281)]
        #expect(Self.select(listing27, primary) == 257 && Self.select(listing27, resizable) == 260)
        // The unnamed touchscreen is never taken for a display with an identifier, nor the reverse.
        #expect(Self.select(listing27, ADCUnnamedTouchscreen) == nil && Self.select(Self.listing26, primary) == nil)
        // Anything else as the display is refused.
        for display in ["", "PurpleMain", "nil)", primary.lowercased() + "x"] {
            #expect(Self.select(listing27 + [("CoreDevice touchscreen(\(display))", 700)], display) == nil, "\(display)")
        }
    }

    @Test func displaysListsTheTouchscreensAndTheDisplayTheyName() throws {
        let services: [[String: Any]] = [
            ["Product": "CoreDevice touchscreen(nil)", "_ServiceID": 257, "PrimaryUsagePage": 13, "PrimaryUsage": 4],
            ["Product": "CoreDevice touchscreen(\(SimulatorInputTests.primaryDisplay))", "_ServiceID": 258, "PrimaryUsagePage": 13, "PrimaryUsage": 4],
            ["Product": "CoreDevice touchscreenGesture", "_ServiceID": 1281, "PrimaryUsagePage": 1, "PrimaryUsage": 2],
            ["Product": "CoreDevice keyboard", "_ServiceID": 512, "PrimaryUsagePage": 0, "PrimaryUsage": 0]]
        let displays = try SimulatorDisplays.parse(SimulatorInputTests.displayJSON())
        let listed = try SimulatorTouchscreens.parse(JSONSerialization.data(withJSONObject: services), displays: displays)
        #expect(listed.count == 2)
        #expect(listed[0]["displayName"] as? String == "nil" && listed[0]["display"] is NSNull && listed[0]["serviceID"] as? UInt64 == 257)
        #expect(listed[1]["display"] as? Int == 1 && listed[1]["serviceID"] as? UInt64 == 258)
        #expect(throws: CommandFailure.self) { try SimulatorTouchscreens.parse(Data("{}".utf8), displays: displays) }
    }

    @Test func anIdentifierThatIsNotAUUIDIsRefused() throws {
        let failure = try #require(throws: CommandFailure.self) {
            try SimulatorDisplay(SimulatorInputTests.displayJSON(uniqueId: "not-a-uuid"))
        }
        #expect(failure.code == .transportFailed && failure.inputSent == .none && failure.description.contains("not a UUID"))
    }

    @Test func anAwakeDisplayWithoutAnIdentifierTapsAndSendsReportsToTheUnnamedTouchscreen() async throws {
        let sent = SimulatorInputTests.Sent()
        // One integrated display, as the iOS 26.5 answer has, but awake.
        sent.displays = [Self.ios26(backlight: "activeOn")]
        sent.runtime = "iOS 26.5"
        let service = SimulatorInputTests.service(sent)
        _ = try await service.run(["tap", "0.5", "0.5", "--simulator", Self.uuid])
        #expect(sent.touches.count == 1)
        _ = try await service.run(["multi-tap", "0.3", "0.45", "0.7", "0.45", "--simulator", Self.uuid])
        #expect(sent.reports.map(\.display) == [ADCUnnamedTouchscreen])
    }

    // MARK: - SpringBoard's lock state where the display gives no awake state

    static func lockState(_ value: String) -> Data { Data("com.apple.springboard.lockstate \(value)\n".utf8) }

    /// The iOS 26.5 answer with the lock state given.
    static func sent26(lock: Result<Data, CommandFailure>) -> SimulatorInputTests.Sent {
        let sent = SimulatorInputTests.Sent()
        sent.displays = [Self.ios26()]
        sent.runtime = "iOS 26.5"
        sent.lockState = lock
        return sent
    }

    @Test func theLockStateIsReadWithNotifyutilInsideTheSimulator() {
        #expect(SimulatorLockState.arguments(Self.uuid) == ["simctl", "spawn", Self.uuid, "notifyutil", "-g", "com.apple.springboard.lockstate"])
    }

    @Test func onlyZeroAndOneAreTaken() {
        #expect(SimulatorLockState.parse(Self.lockState("0")) == .unlocked)
        #expect(SimulatorLockState.parse(Self.lockState("1")) == .locked)
        for output in ["com.apple.springboard.lockstate 2", "com.apple.springboard.lockstate", "", "other.key 0",
                       "com.apple.springboard.lockstate 0 1", "com.apple.springboard.lockstate -1"] {
            if case .unreadable = SimulatorLockState.parse(Data(output.utf8)) {} else { Issue.record("taken: \(output)") }
        }
    }

    @Test func anUnlockedSimulatorWithoutAnAwakeStateIsTouchedByIndigo() async throws {
        let sent = Self.sent26(lock: .success(Self.lockState("0")))
        let service = SimulatorInputTests.service(sent)
        let receipt = try SimulatorInputTests.json(try await service.run(["tap", "0.5", "0.5", "--simulator", Self.uuid]))
        #expect(sent.touches.count == 1 && sent.reports.isEmpty && sent.lockStateReads == 1)
        #expect(receipt["awakeSource"] as? String == "springboard-lockstate")
        // Two contacts go by Indigo too, one lock read per command.
        _ = try await service.run(["pinch", "0.5", "0.5", "0.2", "0.5", "0.4", "--simulator", Self.uuid])
        #expect(sent.twoContacts.count == 1 && sent.lockStateReads == 2)
    }

    @Test func aLockedSimulatorIsRefusedWithTheWayToUnlock() async throws {
        let sent = Self.sent26(lock: .success(Self.lockState("1")))
        let failure = try #require(await #expect(throws: CommandFailure.self) {
            _ = try await SimulatorInputTests.service(sent).run(["tap", "0.5", "0.5", "--simulator", Self.uuid])
        })
        #expect(failure.code == .displayOff && failure.inputSent == .none && failure.description == SimulatorLockState.lockedSentence)
        #expect(failure.description.contains("button home twice"))
        #expect(sent.touches.isEmpty && sent.twoContacts.isEmpty && sent.lockStateReads == 1)
    }

    @Test(arguments: [Result<Data, CommandFailure>.success(Data("com.apple.springboard.lockstate 7\n".utf8)),
                      .success(Data()), .failure(CommandFailure(.toolFailed, "simctl spawn failed", inputSent: .none))])
    func anUnreadableLockStateIsRefused(lock: Result<Data, CommandFailure>) async throws {
        let sent = Self.sent26(lock: lock)
        let failure = try #require(await #expect(throws: CommandFailure.self) {
            _ = try await SimulatorInputTests.service(sent).run(["tap", "0.5", "0.5", "--simulator", Self.uuid])
        })
        #expect(failure.code == .displayOff && failure.inputSent == .none && failure.description.contains("could not be read"))
        #expect(sent.touches.isEmpty)
    }

    @Test func aKnownBacklightNeverReadsTheLockState() async throws {
        for backlight in ["activeOn", "off", "inactiveOn"] {
            let sent = SimulatorInputTests.Sent()
            sent.displays = [SimulatorInputTests.displayJSON(backlight: backlight)]
            let service = SimulatorInputTests.service(sent)
            let output = try? await service.run(["tap", "0.5", "0.5", "--simulator", Self.uuid])
            #expect(sent.lockStateReads == 0, "\(backlight)")
            if backlight == "activeOn" {
                let receipt = try SimulatorInputTests.json(try #require(output))
                #expect(receipt["awakeSource"] as? String == "display-backlight" && sent.touches.count == 1)
            } else {
                #expect(output == nil && sent.touches.isEmpty, "\(backlight)")
            }
        }
        let display = try SimulatorDisplay(SimulatorInputTests.displayJSON())
        var environment = SimulatorInputTests.environment(SimulatorInputTests.Sent())
        environment.lockState = { _ in Issue.record("lock state read"); return Data() }
        #expect(try display.readingLockState(Self.uuid, environment: environment).awakeSource == "display-backlight")
    }

    static let touchesAsReports = [["multi-tap", "0.3", "0.45", "0.7", "0.45"], ["double-tap", "0.5", "0.5"],
                                   ["gesture", #"{"frames":[{"ms":0,"touches":[{"id":0,"x":0.5,"y":0.4}]},{"ms":60,"touches":[]}]}"#]]

    @Test func universalHIDTouchesGoToTheUnnamedTouchscreenWhenUnlocked() async throws {
        let sent = Self.sent26(lock: .success(Self.lockState("0")))
        let service = SimulatorInputTests.service(sent)
        for operands in Self.touchesAsReports {
            let receipt = try SimulatorInputTests.json(try await service.run(operands + ["--simulator", Self.uuid]))
            #expect(receipt["awakeSource"] as? String == "springboard-lockstate", "\(operands[0])")
        }
        #expect(sent.touches.isEmpty && sent.reports.map(\.display) == Array(repeating: ADCUnnamedTouchscreen, count: 3))
        #expect(sent.lockStateReads == 3)
    }

    @Test func universalHIDTouchesAreRefusedWithASecondFramebufferDisplay() async throws {
        let sent = Self.sent26(lock: .success(Self.lockState("0")))
        sent.displays = [Self.ios26(others: Self.ios26Others + [Self.secondFramebuffer])]
        let service = SimulatorInputTests.service(sent)
        for operands in Self.touchesAsReports {
            let failure = await #expect(throws: CommandFailure.self) {
                _ = try await service.run(operands + ["--simulator", Self.uuid])
            }
            #expect(failure?.code == .unsupportedOperation && failure?.inputSent == CommandFailure.InputSent.none, "\(operands[0])")
            #expect(failure?.description.contains("names no identifier") == true, "\(operands[0])")
        }
        #expect(sent.touches.isEmpty && sent.reports.isEmpty && sent.lockStateReads == 0)
    }
}
