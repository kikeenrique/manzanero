import Foundation

/// Operand validation shared by native physical touch, multitouch, button and
/// key input, and by simulator touch and key input. Coordinates are normalized
/// 0...1 with the origin at the top left. `subject` names the platform in
/// messages; the physical default keeps their established text.
enum PhysicalInputOperands {
    static func validate(_ operation: String, _ operands: [String], subject: String = "Physical") throws {
        func require(_ count: Int) throws {
            guard operands.count == count else {
                throw CommandFailure.usage("\(operation) expects \(count) operands. See --help.")
            }
        }
        // The 16-bit quantization keeps the pinch distinctness check below
        // identical to the digitizer's coordinate resolution.
        func coordinate(_ value: String) throws -> Int {
            guard let number = Double(value), number.isFinite, (0...1).contains(number) else {
                throw CommandFailure.usage("\(subject) input coordinates must be normalized numbers from 0 to 1.")
            }
            return Int((number * 65535).rounded())
        }
        switch operation {
        case "tap":
            try require(2)
            _ = try operands.map(coordinate)
        case "multi-tap":
            guard (4...10).contains(operands.count), operands.count.isMultiple(of: 2) else {
                throw CommandFailure.usage("multi-tap expects two to five pairs of normalized coordinates.")
            }
            _ = try operands.map(coordinate)
        case "drag", "swipe":
            // A trailing --from-edge <edge> (TouchEdge): a simulator's; a device takes it with gesture only.
            let edge = try TouchEdge.parse(operands)
            if edge != nil, subject != "Simulator" {
                throw CommandFailure.usage("On a physical device \(TouchEdge.option) is for a one-contact gesture only. No input sent.")
            }
            if edge == nil { try require(5) }
            guard let duration = Double(operands[4]), duration.isFinite, (0.03...10).contains(duration) else {
                throw CommandFailure.usage("\(subject) drag/swipe duration must be 0.03...10 seconds.")
            }
            let start = try operands.prefix(4).map(coordinate)
            try edge?.checkStart(x: Double(start[0]) / 65535, y: Double(start[1]) / 65535)
        case "multi-drag":
            guard (9...21).contains(operands.count), (operands.count - 1).isMultiple(of: 4),
                  let duration = Double(operands[0]), duration.isFinite, (0.03...10).contains(duration) else {
                throw CommandFailure.usage("Usage: multi-drag <seconds: 0.03...10> <start-x> <start-y> <end-x> <end-y> ... (two to five contact paths)")
            }
            _ = try operands.dropFirst().map(coordinate)
        case "pinch":
            try require(5)
            let values = try operands.map { value -> Double in
                guard let number = Double(value), number.isFinite else { throw CommandFailure.usage("Pinch operands must be finite numbers.") }
                return number
            }
            let (cx, cy, start, end, duration) = (values[0], values[1], values[2], values[3], values[4])
            guard start > 0, end > 0, start != end, (0.03...10).contains(duration) else {
                throw CommandFailure.usage("Pinch requires different positive start/end spans and 0.03...10 seconds. Spans are fractions of screen width.")
            }
            let points = [cx - start / 2, cy, cx - end / 2, cy, cx + start / 2, cy, cx + end / 2, cy]
            let converted = try points.map { try coordinate(String($0)) }
            guard converted[0] != converted[4], converted[2] != converted[6], converted[0] != converted[2], converted[4] != converted[6] else {
                throw CommandFailure.usage("Pinch spans must remain distinct after 16-bit coordinate conversion.")
            }
        case "button":
            try require(1)
            guard ["home", "lock", "volume-up", "volume-down", "side", "action"].contains(operands[0]) else {
                throw CommandFailure.usage("Supported physical buttons: home, lock, volume-up, volume-down, and side and action on an Apple Watch.")
            }
        case "key":
            guard (1...5).contains(operands.count) else { throw CommandFailure.usage("key expects one key and up to four modifiers. See --help.") }
            _ = try DirectPhysicalKeyboard.Combination(operands, subject: subject)
        default:
            throw CommandFailure.unsupported("Unsupported native input operation.")
        }
    }
}
