import Foundation

/// A one-contact drag that starts at an edge of the screen and says so
/// (`drag --from-edge`, `swipe --from-edge`, and a one-contact
/// `gesture --from-edge`): every event of the touch carries
/// the Indigo digitizer payload's edge field, as Device Hub sets it for a touch
/// that begins at the edge (`DigitizerState.detectEdge`). The system's edge
/// gestures follow that field, not the point: without it a drag up from the
/// bottom reaches the app under it (docs/guides/simulator-input.md#edge-gestures).
/// On a display reached by its own touchscreen the edge travels as swipe
/// flags in the reports instead (`reportFlags`).
///
/// The values are CoreDevice's `DigitizerEdge` raw values, read from the
/// enum-case constants CoreDeviceUtilities exports: none 0, top 1, left 2,
/// bottom 3, right 4. They name an edge of the digitizer's native (portrait)
/// space, so the edge sent is the one the touch's first native sample lies
/// on, whatever the interface's rotation.
enum TouchEdge: String, CaseIterable, Sendable {
    case top, bottom, left, right

    static let option = "--from-edge"
    /// How close to the named edge of the interface the start must be, as a
    /// share of the interface's height (top, bottom) or width (left, right).
    static let band = 0.02

    static var choices: String { allCases.map(\.rawValue).joined(separator: ", ") }

    /// The operands' trailing `--from-edge <edge>`, if any; a malformed one is a usage error.
    static func parse(_ operands: [String]) throws -> TouchEdge? {
        guard operands.count == 7 else { return nil }
        guard operands[5] == option, let edge = TouchEdge(rawValue: operands[6]) else {
            throw CommandFailure.usage("\(option) takes \(choices). No input sent.")
        }
        return edge
    }

    /// A gesture's operands, the sequence and a trailing `--from-edge <edge>`.
    static func parseGesture(_ operands: [String]) throws -> TouchEdge? {
        guard operands.count != 1 else { return nil }
        guard operands.count == 3, operands[1] == option, let edge = TouchEdge(rawValue: operands[2]) else {
            throw CommandFailure.usage("gesture takes one JSON sequence, optionally followed by \(option) \(choices). No input sent.")
        }
        return edge
    }

    /// An edge gesture is one contact whose first frame lies on this edge:
    /// the edge is the touch's, and Device Hub marks one contact only.
    func checkGesture(_ sequence: NativeGestureSequence) throws {
        guard sequence.contactCount == 1, let start = sequence.frames.first?.touches.first else {
            throw CommandFailure.usage("\(Self.option) takes a gesture of one contact (id 0). No input sent.")
        }
        try checkStart(x: start.x, y: start.y)
    }

    /// Refuses a start that is not on this edge of the interface.
    func checkStart(x: Double, y: Double) throws {
        let distance: Double
        switch self {
        case .top: distance = y
        case .bottom: distance = 1 - y
        case .left: distance = x
        case .right: distance = 1 - x
        }
        guard distance <= Self.band else {
            throw CommandFailure.usage("\(Self.option) \(rawValue) needs the drag to start on the interface's \(rawValue) edge: \(startRange). No input sent.")
        }
    }

    var startRange: String {
        switch self {
        case .top: "y1 0...\(Self.band)"
        case .bottom: "y1 \(1 - Self.band)...1"
        case .left: "x1 0...\(Self.band)"
        case .right: "x1 \(1 - Self.band)...1"
        }
    }

    /// The digitizer edge value for a native-space start point: the native
    /// edge it is nearest to. A start inside the band of one interface edge
    /// lies on exactly one native edge after rotation.
    static func digitizerValue(nativeX x: Double, nativeY y: Double) -> UInt64 {
        let distances: [(UInt64, Double)] = [(1, y), (2, x), (3, 1 - y), (4, 1 - x)]
        return distances.min { $0.1 < $1.1 }!.0
    }

    /// The same edge on a display's own touchscreen (an unfolded iPhone Duo's
    /// inner display), whose Universal HID reports have no edge field: contact
    /// 0's per-contact swipe flags, locked and the direction away from the
    /// edge, set in every report of the touch. That is what Device Hub sends:
    /// `DigitizerState.TouchResult.digitizerEvent()` turns the touch's edge
    /// into the event mask's swipeLocked plus swipeDown (top), swipeRight
    /// (left), swipeUp (bottom) or swipeLeft (right), and UniversalHID's
    /// `DigitizerFilter.filterEvent` copies the finger event's mask bits 18,
    /// 24, 25, 26 and 27 into the report's flag fields at bits 429, 434,
    /// 439, 444 and 449 (contact n at bit + n). Pending (424) and cancel
    /// (454) are never set.
    static func reportFlags(digitizerEdge: UInt64) -> [Int] {
        let locked = 429
        switch digitizerEdge {
        case 1: return [locked, 439]   // top: swipe down
        case 2: return [locked, 449]   // left: swipe right
        case 3: return [locked, 434]   // bottom: swipe up
        case 4: return [locked, 444]   // right: swipe left
        default: return []
        }
    }
}
