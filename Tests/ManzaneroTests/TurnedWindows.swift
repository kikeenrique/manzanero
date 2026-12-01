import Foundation
import Testing
@testable import Manzanero

/// The iPad mini held in landscape on 2026-12-01: a native-landscape panel
/// (`nativeOrientation: rot270`, 2266 × 1488 pixels at scale 2), the
/// interface 1133 × 744, and a system alert in SpringBoard's
/// `SBAlertItemWindow` of 744 × 1133 whose "Don’t Allow" button read
/// 48 × 140 at (293.5, 422.5); `hit` answered it at (492.5, 426.5).
struct TurnedWindowsTests {
    static func iPadLandscape() throws -> AccessibilityDisplay {
        try AccessibilityDisplay(AccessibilityDisplayTests.data(scale: 2, bounds: [[0, 0], [2266, 1488]], native: "rot270"))
    }

    static func token(_ id: UInt64, pid: Int64 = 37, application: Bool = false) -> AccessibilityArchiveValue {
        .object(className: "AXPTranslationObject", fields: ["pid": .signed(pid), "objectID": .unsigned(id),
            "isApplicationElement": .boolean(application), "didPopuldateAppInfo": .boolean(true),
            "rawElementData": .null, "bridgeDelegateToken": .null])
    }

    static func record(_ id: UInt64, className: String, frame: AccessibilitySnapshot.Frame,
                       children: [AccessibilityArchiveValue] = [], application: Bool = false) -> AccessibilityArchiveValue {
        .dictionary(["UIAccessibilitySnapshotKeyElement": token(id, application: application),
                     "UIAccessibilitySnapshotKeyAttributes": .dictionary([
                        "5003": .string(className), "2003": SimulatorAccessibilitySession.rectangleValue(frame)]),
                     "UIAccessibilitySnapshotKeyChildren": .array(children),
                     "UIAccessibilitySnapshotKeyChildrenCount": .unsigned(UInt64(children.count))])
    }

    static func frame(_ value: AccessibilityArchiveValue) throws -> AccessibilitySnapshot.Frame? {
        guard case .dictionary(let record) = value, case .dictionary(let fields) = record["UIAccessibilitySnapshotKeyAttributes"] else { return nil }
        return try AccessibilitySnapshot.rectangle(fields["2003"] ?? .null)
    }

    static func children(_ value: AccessibilityArchiveValue) -> [AccessibilityArchiveValue] {
        guard case .dictionary(let record) = value, case .array(let children) = record["UIAccessibilitySnapshotKeyChildren"] else { return [] }
        return children
    }

    @Test func theInverseOfTheHitMappingGivesTheMeasuredPoint() throws {
        let display = try Self.iPadLandscape()
        #expect(display.bounds.width == 1133 && display.bounds.height == 744 && display.orientation == "rot270")
        let point = display.interface(fromNative: 317.5, 492.5)
        #expect(abs(point.x - 492.5) < 0.001 && abs(point.y - 426.5) < 0.001)
        let back = display.native(point.x, point.y)
        #expect(abs(back.x - 317.5) < 0.001 && abs(back.y - 492.5) < 0.001)
    }

    @Test(arguments: [90, 180, 270])
    func theInverseUndoesTheHitMappingForEveryTurn(turn: Int) throws {
        let display = try AccessibilityDisplay(AccessibilityDisplayTests.data(orientation: "rot\(turn)", bounds: [[0, 0], [1125, 2436]]))
        for (x, y) in [(10.0, 20.0), (300.0, 100.0), (display.bounds.width - 1, display.bounds.height - 1)] {
            let native = display.native(x, y)
            let back = display.interface(fromNative: native.x, native.y)
            #expect(abs(back.x - x) < 0.001 && abs(back.y - y) < 0.001)
        }
    }

    /// The alert's window and subtree move into interface points; a window
    /// already in the interface's shape (an application's) stays.
    @Test func aWindowInPortraitPointsIsTurnedAndAnotherIsNot() throws {
        let display = try Self.iPadLandscape()
        let button = Self.record(120, className: "_UIInterfaceActionCustomViewRepresentationView",
                                 frame: .init(x: 293.5, y: 422.5, width: 48, height: 140))
        let alertWindow = Self.record(19, className: "SBAlertItemWindow", frame: .init(x: 0, y: 0, width: 744, height: 1133), children: [button])
        let label = Self.record(30, className: "UILabel", frame: .init(x: 16, y: 64, width: 343, height: 92))
        let appWindow = Self.record(20, className: "UIWindow", frame: .init(x: 0, y: 0, width: 1133, height: 744), children: [label])
        let root = Self.record(1, className: "SpringBoard", frame: .init(x: 0, y: 0, width: 1133, height: 744),
                               children: [alertWindow, appWindow], application: true)
        var moved: [Int32: Set<UInt64>] = [:]
        let turned = TurnedWindows.turning(root, display: display, moved: &moved)
        let windows = Self.children(turned)
        #expect(try Self.frame(turned) == .init(x: 0, y: 0, width: 1133, height: 744))
        #expect(try Self.frame(windows[0]) == .init(x: 0, y: 0, width: 1133, height: 744))
        #expect(try Self.frame(Self.children(windows[0])[0]) == .init(x: 422.5, y: 402.5, width: 140, height: 48))
        #expect(try Self.frame(windows[1]) == .init(x: 0, y: 0, width: 1133, height: 744))
        #expect(try Self.frame(Self.children(windows[1])[0]) == .init(x: 16, y: 64, width: 343, height: 92))
        #expect(moved == [37: [19, 120]])
        // The moved button's live frame moves the same way.
        let live = TurnedWindows.turningLiveFrame(.dictionary(["21": SimulatorAccessibilitySession.rectangleValue(
            .init(x: 293.5, y: 422.5, width: 48, height: 140))]), display: display)
        guard case .dictionary(let fields) = live else { Issue.record("live frame"); return }
        #expect(try AccessibilitySnapshot.rectangle(fields["21"] ?? .null) == .init(x: 422.5, y: 402.5, width: 140, height: 48))
    }

    /// Nothing moves when the interface is not turned a quarter.
    @Test func anUnturnedInterfaceChangesNothing() throws {
        let display = try AccessibilityDisplay(AccessibilityDisplayTests.data())
        let window = Self.record(19, className: "SBAlertItemWindow", frame: .init(x: 0, y: 0, width: 375, height: 812))
        var moved: [Int32: Set<UInt64>] = [:]
        #expect(TurnedWindows.turning(window, display: display, moved: &moved) == window && moved.isEmpty)
    }
}
