import Foundation

/// Windows whose frames are in the display's native portrait points while
/// the interface is turned a quarter.
///
/// On the iPad mini held in landscape (`rot270`, 1133 × 744 points) on
/// 2026-12-01, a system alert sat in SpringBoard's `SBAlertItemWindow`,
/// whose frame was 744 × 1133 at (0, 0): the panel's portrait size, while
/// SpringBoard's own root and the probe's windows were 1133 × 744. Every
/// frame under that window was in portrait points (the alert's buttons 48
/// wide and 140 tall), so `press` hit-tested the frame's centre as an
/// interface point and the device answered no element there; `hit` at the
/// same point turned into the interface answered the button. Such a window
/// and its subtree are moved into interface points here, by the inverse of
/// the hit test's own mapping (`AccessibilityDisplay.interface(fromNative:)`),
/// and the elements moved are noted so their live frame attribute is moved
/// the same way. A window already in the interface's shape is left as it is,
/// as is everything when the interface is not turned a quarter (a half turn
/// keeps the shape and cannot be told this way).
/// What `TurnedWindows` needs of a display: the panel's portrait size while
/// the interface is turned a quarter, and native points as interface
/// points. A device's `AccessibilityDisplay` and a simulator's
/// `SimulatorHitMapping` give both; an iPad simulator in landscape showed
/// the same alert frames (48 x 140) as the iPad mini on 2026-12-01.
protocol NativeTurnMapping {
    var quarterTurnedNativeSize: (width: Double, height: Double)? { get }
    func interface(fromNative x: Double, _ y: Double) -> (x: Double, y: Double)
}

extension AccessibilityDisplay: NativeTurnMapping {}

enum TurnedWindows {
    /// `snapshot` with every turned window's subtree in interface points;
    /// the moved elements' object identifiers, by process, added to `moved`.
    static func turning(_ snapshot: AccessibilityArchiveValue, display: any NativeTurnMapping,
                        moved: inout [Int32: Set<UInt64>]) -> AccessibilityArchiveValue {
        guard let native = display.quarterTurnedNativeSize else { return snapshot }
        return visit(snapshot, display: display, native: native, moved: &moved)
    }

    /// A live frame (attribute 21) of a moved element, in interface points.
    static func turningLiveFrame(_ value: AccessibilityArchiveValue, display: any NativeTurnMapping) -> AccessibilityArchiveValue {
        guard case .dictionary(var fields) = value, let frame = frame(fields["21"]) else { return value }
        fields["21"] = SimulatorAccessibilitySession.rectangleValue(interface(frame, display: display))
        return .dictionary(fields)
    }

    private static func visit(_ value: AccessibilityArchiveValue, display: any NativeTurnMapping,
                              native: (width: Double, height: Double), moved: inout [Int32: Set<UInt64>]) -> AccessibilityArchiveValue {
        guard case .dictionary(var record) = value else { return value }
        if case .dictionary(let fields) = record["UIAccessibilitySnapshotKeyAttributes"],
           case .string(let className)? = fields["5003"], className.hasSuffix("Window"),
           let frame = frame(fields["2003"]), abs(frame.x) <= 0.5, abs(frame.y) <= 0.5,
           abs(frame.width - native.width) <= 0.5, abs(frame.height - native.height) <= 0.5 {
            return turn(value, display: display, moved: &moved)
        }
        if case .array(let children) = record["UIAccessibilitySnapshotKeyChildren"] {
            record["UIAccessibilitySnapshotKeyChildren"] = .array(children.map { visit($0, display: display, native: native, moved: &moved) })
        }
        return .dictionary(record)
    }

    /// A record and its whole subtree in interface points.
    private static func turn(_ value: AccessibilityArchiveValue, display: any NativeTurnMapping,
                             moved: inout [Int32: Set<UInt64>]) -> AccessibilityArchiveValue {
        guard case .dictionary(var record) = value else { return value }
        if let element = record["UIAccessibilitySnapshotKeyElement"], let token = try? AccessibilityResponse.token(element) {
            moved[token.pid, default: []].insert(token.objectID)
        }
        if case .dictionary(var fields) = record["UIAccessibilitySnapshotKeyAttributes"], let frame = frame(fields["2003"]) {
            fields["2003"] = SimulatorAccessibilitySession.rectangleValue(interface(frame, display: display))
            record["UIAccessibilitySnapshotKeyAttributes"] = .dictionary(fields)
        }
        if case .array(let children) = record["UIAccessibilitySnapshotKeyChildren"] {
            record["UIAccessibilitySnapshotKeyChildren"] = .array(children.map { turn($0, display: display, moved: &moved) })
        }
        return .dictionary(record)
    }

    /// A native portrait frame as an interface frame, to a thousandth of a
    /// point (the turn's arithmetic leaves 77.99999…).
    static func interface(_ frame: AccessibilitySnapshot.Frame, display: any NativeTurnMapping) -> AccessibilitySnapshot.Frame {
        let a = display.interface(fromNative: frame.x, frame.y)
        let b = display.interface(fromNative: frame.x + frame.width, frame.y + frame.height)
        func round(_ value: Double) -> Double { (value * 1000).rounded() / 1000 }
        return AccessibilitySnapshot.Frame(x: round(min(a.x, b.x)), y: round(min(a.y, b.y)),
                                           width: round(abs(a.x - b.x)), height: round(abs(a.y - b.y)))
    }

    private static func frame(_ value: AccessibilityArchiveValue?) -> AccessibilitySnapshot.Frame? {
        guard let value, value != .null else { return nil }
        return (try? AccessibilitySnapshot.rectangle(value)) ?? nil
    }
}
