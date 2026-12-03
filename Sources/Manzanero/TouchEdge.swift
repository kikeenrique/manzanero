import Foundation

/// A one-contact drag that starts at an edge of the screen and says so
/// (`drag --from-edge`, `swipe --from-edge`): every event of the touch carries
/// the Indigo digitizer payload's edge field, as Device Hub sets it for a touch
/// that begins at the edge (`DigitizerState.detectEdge`). The system's edge
/// gestures follow that field, not the point: without it a drag up from the
/// bottom reaches the app under it (docs/guides/simulator-input.md#edge-gestures).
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
}
