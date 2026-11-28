import Foundation

/// `remote gesture <sequence>` and `remote tap [--at <x> <y>] [--hold <seconds>]`:
/// one contact drawn on the Siri Remote's touch surface along a caller's path,
/// or put down and lifted where it is (docs/guides/apple-tv.md#remote-touch-surface).
///
/// The path is `gesture`'s JSON sequence, parsed and bounded by the same code
/// (`NativeGestureSequence`), with one contact only. Its points are normalized
/// 0...1 from the surface's top-left corner, as `select --at` takes them. The
/// schedule is a swipe's (`AppleTVRemote.touchPadFrames`): the contact's
/// report every `AppleTVRemote.swipeFrameMilliseconds` while it is down,
/// moved in a straight line between one frame and the next, held still
/// before a frame that lifts it, and the reports go to the same touch-pad
/// service by the same scheduled call as a swipe's. A tap is a path of two
/// frames: down at the point, up after the hold.
struct RemoteTouchPath: Equatable, Sendable {
    static let gesture = "gesture"
    static let tap = "tap"
    static let names = [gesture, tap]
    /// A tap's contact without `--hold`: a touch screen's tap, 80 ms.
    static let tapMilliseconds = 80
    /// The bridge's limit on a scheduled call's reports.
    static let maximumReports = 512

    static let gestureUsage = "remote gesture takes one JSON sequence, gesture's form {frames:[{ms:integer,touches:[{id:0,x:number,y:number}]}]}, with points 0...1 from the touch surface's top-left corner and no other option; no input sent."
    static let oneContact = "remote gesture draws one contact: the remote's touch surface takes one finger, so every touch must have id 0 and a frame at most one touch; no input sent."
    static let tapUsage = "remote tap takes --at <x> <y> (each 0...1 from the touch surface's top-left corner; the centre by default) and --hold <seconds> (0.08...3; 0.08 by default), each at most once; no input sent."
    static let execution = "create a touch-pad service on the Universal HID service for this call and send it one contact's complete-state reports at their times, as a swipe is sent: down at the first frame, a report every \(AppleTVRemote.swipeFrameMilliseconds) ms (or the shortest interval that keeps the schedule within \(maximumReports) reports) on a straight line from each frame to the next, and up at the frame that lifts it. Cancellation stops the movement and lifts the contact; a release that cannot be confirmed quarantines the device. No select, no helper executable, no retry."

    let kind: String
    let times: [UInt64]
    let reports: [[UInt8]]
    /// The caller's frames, before the points between them were added.
    let requestedFrames: Int
    let intervalMilliseconds: Int
    let tapPoint: [Double]?
    let tapHoldMilliseconds: Int?

    var durationMilliseconds: Int { Int((times.last ?? 0) / 1_000_000) }
    var flatReports: [UInt8] { reports.flatMap { $0 } }

    /// `gesture <json>` or `tap [--at <x> <y>] [--hold <seconds>]`, checked
    /// before any contact.
    init(_ operands: [String]) throws {
        switch operands.first {
        case Self.gesture:
            guard operands.count == 2 else { throw CommandFailure.usage(Self.gestureUsage) }
            let sequence = try NativeGestureSequence(json: operands[1])
            guard sequence.contactCount == 1 else { throw CommandFailure.usage(Self.oneContact) }
            try self.init(kind: Self.gesture, frames: sequence.frames, tapPoint: nil, tapHold: nil)
        case Self.tap:
            var point = [0.5, 0.5], hold = Self.tapMilliseconds, seen = Set<String>()
            var index = 1
            while index < operands.count {
                guard seen.insert(operands[index]).inserted else { throw CommandFailure.usage(Self.tapUsage) }
                switch operands[index] {
                case RemoteClick.option:
                    guard index + 2 < operands.count, let x = Double(operands[index + 1]), let y = Double(operands[index + 2]),
                          x.isFinite, y.isFinite, (0...1).contains(x), (0...1).contains(y) else { throw CommandFailure.usage(Self.tapUsage) }
                    point = [x, y]
                    index += 3
                case AppleTVRemote.holdOption:
                    guard index + 1 < operands.count, let seconds = Double(operands[index + 1]),
                          AppleTVRemote.holdRange.contains(seconds) else { throw CommandFailure.usage(Self.tapUsage) }
                    hold = Int((seconds * 1000).rounded())
                    index += 2
                default: throw CommandFailure.usage(Self.tapUsage)
                }
            }
            let frames = [NativeGestureSequence.Frame(ms: 0, touches: [.init(id: 0, x: point[0], y: point[1])]),
                          NativeGestureSequence.Frame(ms: hold, touches: [])]
            // Bounded by gesture's own checks too.
            _ = try NativeGestureSequence(frames: frames, maximumMilliseconds: 10000)
            try self.init(kind: Self.tap, frames: frames, tapPoint: point, tapHold: hold)
        default:
            throw CommandFailure.usage(AppleTVRemote.usage)
        }
    }

    private init(kind: String, frames: [NativeGestureSequence.Frame], tapPoint: [Double]?, tapHold: Int?) throws {
        var interval = Int(AppleTVRemote.swipeFrameMilliseconds)
        var points = Self.points(frames, intervalMilliseconds: interval)
        // A long path is sampled less often, never more often, to fit the call.
        while points.count > Self.maximumReports {
            interval += 1
            points = Self.points(frames, intervalMilliseconds: interval)
        }
        let schedule = AppleTVRemote.touchPadFrames(points)
        self.kind = kind
        self.times = schedule.times
        self.reports = schedule.reports
        self.requestedFrames = frames.count
        self.intervalMilliseconds = interval
        self.tapPoint = tapPoint
        self.tapHoldMilliseconds = tapHold
    }

    /// Every frame at its time, and between a frame whose contact is down and
    /// the next one, a point every interval on the straight line to the next
    /// frame's place (or at the same place when the next frame lifts it).
    static func points(_ frames: [NativeGestureSequence.Frame], intervalMilliseconds: Int) -> [AppleTVRemote.TouchPadPoint] {
        func position(_ x: Double, _ y: Double) -> [Int] { [x, y].map { Int(($0 * 65535).rounded()) } }
        var points: [AppleTVRemote.TouchPadPoint] = []
        for (index, frame) in frames.enumerated() {
            let here = frame.touches.first
            points.append(.init(nanoseconds: UInt64(frame.ms) * 1_000_000, position: here.map { position($0.x, $0.y) }))
            guard let here, index + 1 < frames.count else { continue }
            let next = frames[index + 1]
            let there = next.touches.first.map { ($0.x, $0.y) } ?? (here.x, here.y)
            var ms = frame.ms + intervalMilliseconds
            while ms < next.ms {
                let progress = Double(ms - frame.ms) / Double(next.ms - frame.ms)
                points.append(.init(nanoseconds: UInt64(ms) * 1_000_000,
                                    position: position(here.x + (there.0 - here.x) * progress, here.y + (there.1 - here.y) * progress)))
                ms += intervalMilliseconds
            }
        }
        return points
    }

    var json: [String: Any] {
        var json: [String: Any] = ["coordinateSpace": "normalized-touch-surface, origin top-left", "contacts": 1,
            "requestedFrames": requestedFrames, "reportCount": times.count, "intervalMilliseconds": intervalMilliseconds,
            "durationMilliseconds": durationMilliseconds, "select": false]
        if let tapPoint { json["x"] = tapPoint[0]; json["y"] = tapPoint[1] }
        if let tapHoldMilliseconds { json["holdMilliseconds"] = tapHoldMilliseconds }
        return json
    }
}
