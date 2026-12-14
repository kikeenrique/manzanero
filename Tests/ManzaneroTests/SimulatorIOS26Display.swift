import Foundation
import Testing
@testable import Manzanero

/// An iOS 26.5 simulator's display information (Xcode 27.3, 2026-12-14)
/// names no `uniqueId` for its display and gives `backlightState: unknown`
/// for it while the screen is on. Trees and hit tests need neither; touch is
/// refused with a sentence, and a Universal HID touch refuses for want of the
/// touchscreen's name. A display without an identifier is accepted only on a
/// runtime older than 27, as simctl's list names it.
@Suite(.cleansLeaseDirectories)
struct SimulatorIOS26DisplayTests {
    static let uuid = SimulatorInputTests.uuid

    /// The answer's shape as read from the iOS 26.5 simulator (trimmed).
    static func ios26(backlight: String = "unknown") -> Data {
        let display: [String: Any] = ["primary": true, "type": ["integrated": [String: Any]()], "backlightState": backlight,
            "displayId": 1, "bounds": [[0, 0], [1206, 2622]], "nativeSize": [1206, 2622], "nativeOrientation": "rot0",
            "currentOrientation": "rot0", "pointScale": 3, "name": "LCD"]
        let root: [String: Any] = ["info": ["outcome": "success"], "result": ["backlightState": "off", "displays": [display],
            "orientation": ["currentDeviceNonFlatOrientation": "portrait", "currentDeviceOrientation": "unknown",
                            "currentDeviceOrientationLocked": false]]]
        return try! JSONSerialization.data(withJSONObject: root, options: [.sortedKeys])
    }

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

    @Test func universalHIDTouchNeedsTheDisplaysIdentifier() throws {
        let display = try Self.display26()
        let failure = try #require(throws: CommandFailure.self) { try display.touchscreen() }
        #expect(failure.code == .unsupportedOperation && failure.inputSent == .none)
        let named = try SimulatorDisplay(SimulatorInputTests.displayJSON())
        #expect(try named.touchscreen() == SimulatorInputTests.primaryDisplay)
    }

    @Test func anIdentifierThatIsNotAUUIDIsRefused() throws {
        let failure = try #require(throws: CommandFailure.self) {
            try SimulatorDisplay(SimulatorInputTests.displayJSON(uniqueId: "not-a-uuid"))
        }
        #expect(failure.code == .transportFailed && failure.inputSent == .none && failure.description.contains("not a UUID"))
    }

    @Test func anAwakeDisplayWithoutAnIdentifierTapsButRefusesReports() async throws {
        let sent = SimulatorInputTests.Sent()
        // One integrated display, as the iOS 26.5 answer has, but awake.
        sent.displays = [Self.ios26(backlight: "activeOn")]
        sent.runtime = "iOS 26.5"
        let service = SimulatorInputTests.service(sent)
        _ = try await service.run(["tap", "0.5", "0.5", "--simulator", Self.uuid])
        #expect(sent.touches.count == 1)
        let failure = await #expect(throws: CommandFailure.self) {
            _ = try await service.run(["multi-tap", "0.3", "0.45", "0.7", "0.45", "--simulator", Self.uuid])
        }
        #expect(failure?.code == .unsupportedOperation && failure?.inputSent == CommandFailure.InputSent.none && sent.reports.isEmpty)
    }

    @Test func touchOnTheIOS26AnswerSendsNothing() async throws {
        let sent = SimulatorInputTests.Sent()
        sent.displays = [Self.ios26()]
        sent.runtime = "iOS 26.5"
        let service = SimulatorInputTests.service(sent)
        for operands in [["tap", "0.5", "0.5"], ["multi-tap", "0.3", "0.45", "0.7", "0.45"]] {
            let failure = await #expect(throws: CommandFailure.self) {
                _ = try await service.run(operands + ["--simulator", Self.uuid])
            }
            #expect(failure?.code == .displayOff && failure?.inputSent == CommandFailure.InputSent.none, "\(operands[0])")
        }
        #expect(sent.touches.isEmpty && sent.reports.isEmpty)
    }
}
