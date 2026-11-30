import Foundation

/// `slider`: a slider set to a percentage by dragging its thumb, each drag
/// computed from the element's frame and read back from a fresh tree
/// (docs/guides/direct-accessibility.md#setting-a-slider-slider).
///
/// Accessibility set-value is not used. On iOS 27.2 a system slider answered
/// the settable query, acknowledged the request and kept its value: a SwiftUI
/// slider's thumb moved while the app's value and the accessibility value
/// stayed where they were, and a slider cell in Settings put the text into
/// one of its labels (docs/verification/simulators.md#sliders-on-a-simulator).
/// So the thumb is dragged, as a person does it: from where the value says it
/// is to where the target is, then read, and corrected at most twice by how
/// far the last drag moved the value.
struct SliderCommand: Sendable, Equatable {
    static let operation = "slider"
    static let toleranceRange = 0.5...50.0
    static let defaultTolerance = 2.0
    static let maximumDrags = 4
    static let dragSeconds = 0.6
    static let settle: Duration = .milliseconds(400)
    /// Half a system slider thumb's width: the thumb's centre travels this
    /// far inside each end of the slider's frame.
    static let thumbInset = 15.5
    /// UIAccessibilityTraitAdjustable.
    static let adjustableTrait: UInt64 = 4096

    let target: Target
    let selector: AccessibilitySelector
    let pid: Int32?
    let percent: Double
    let tolerance: Double

    init(_ target: Target, selector options: SelectorOptions, percent text: String, tolerance: String?) throws {
        guard !target.identifier.isEmpty, !target.identifier.hasPrefix("-") else { throw CommandFailure.usage("Provide a valid device identifier.") }
        let trimmed = text.hasSuffix("%") ? String(text.dropLast()) : text
        guard let value = Double(trimmed), value.isFinite, (0...100).contains(value) else {
            throw CommandFailure.usage("slider takes a percentage, 0...100 (50 or 50%). Nothing was sent.")
        }
        var limit = Self.defaultTolerance
        if let tolerance {
            guard let parsed = Double(tolerance), parsed.isFinite, Self.toleranceRange.contains(parsed) else {
                throw CommandFailure.usage("--tolerance is percentage points, 0.5...50. Nothing was sent.")
            }
            limit = parsed
        }
        let match = try options.match.map(AccessibilitySelector.parseMatch) ?? .exact
        try match.validate(options.text)
        guard (1...4096).contains(options.text.utf8.count), !options.text.contains("\0") else {
            throw CommandFailure.usage("slider requires a selector of 1...4096 UTF-8 bytes without NUL.")
        }
        if let value = options.pid {
            guard let number = Int32(value), number > 0 else { throw CommandFailure.usage("Native AX selector PID must be positive.") }
            pid = number
        } else { pid = nil }
        self.target = target
        selector = AccessibilitySelector(by: options.by, text: options.text, index: try options.index.map(AccessibilitySelector.parseIndex), match: match,
                                         traits: try AccessibilitySelector.parseTraits(options.traits))
        try selector.validateTraits()
        self.percent = value
        self.tolerance = limit
    }

    /// One read of the slider: its handle, frame, value and the interface size.
    struct Reading: Equatable {
        let handle: String
        let frame: AccessibilitySnapshot.Frame
        let percent: Double?
        let rawValue: String?
        let interface: (width: Double, height: Double)

        static func == (a: Reading, b: Reading) -> Bool {
            a.handle == b.handle && a.frame == b.frame && a.percent == b.percent && a.rawValue == b.rawValue
                && a.interface.width == b.interface.width && a.interface.height == b.interface.height
        }
    }

    /// `27%`, `27 %` or `27,5 %` as a number; nil for anything else.
    static func percentValue(_ text: String?) -> Double? {
        guard var text = text?.trimmingCharacters(in: .whitespaces), text.hasSuffix("%") else { return nil }
        text = String(text.dropLast()).trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")
        return Double(text).flatMap { $0.isFinite ? $0 : nil }
    }

    /// The slider in a tree: by the selector, or by its handle once known.
    func read(_ tree: Data, handle: String?) throws -> Reading {
        guard let root = try JSONSerialization.jsonObject(with: tree) as? [String: Any],
              let nodes = root["nodes"] as? [[String: Any]],
              let bounds = (root["display"] as? [String: Any])?["bounds"] as? [String: Any],
              let width = (bounds["width"] as? NSNumber)?.doubleValue, let height = (bounds["height"] as? NSNumber)?.doubleValue,
              width > 0, height > 0 else {
            throw CommandFailure(.transportFailed, "The accessibility tree has no node list or display bounds.", inputSent: .none)
        }
        // An application in a window whose place was not read (an iPad
        // simulator's `applicationWindows`): its frames are the window's, so
        // a drag computed from them lands on another point of the screen.
        // Every hit-tested command refuses there; the drags make no hit
        // test, so the tree read before each of them refuses instead. It is
        // the read the slider makes anyway, so no request and no guard of a
        // step is added, and the first read refuses before any drag.
        if let application = (root["application"] as? [String: Any])?["pid"] as? Int,
           let window = (root["applicationWindows"] as? [String: Any])?[String(application)] as? [String: Any],
           window["placed"] as? Bool == false {
            throw CommandFailure(.targetUnresolved, "slider: " + ApplicationWindow.unplacedText(window["reason"] as? String ?? "no reason given")
                + ", so a drag computed from them would land on another point of the screen. Nothing was sent.", inputSent: .none)
        }
        var matches: [[String: Any]] = []
        for node in nodes {
            let hit = handle.map { node["handle"] as? String == $0 }
                ?? (selector.accepts(node[selector.by] as? String) && selector.acceptsTraits(node["traitNames"] as? [String]))
            // A node listed twice (a cell and its copy) is one element.
            if hit, !matches.contains(where: { $0["handle"] as? String != nil && $0["handle"] as? String == node["handle"] as? String }) {
                matches.append(node)
            }
        }
        var chosen: [String: Any]
        if handle == nil, let index = selector.index {
            guard index <= matches.count else {
                throw CommandFailure(.targetUnresolved, "slider: --index \(index) is beyond the \(matches.count) matching element(s). Nothing was sent.", inputSent: .none)
            }
            chosen = matches[index - 1]
        } else {
            guard matches.count == 1, let only = matches.first else {
                throw CommandFailure(.targetUnresolved, handle == nil
                    ? (matches.isEmpty
                        // As the other selector commands do, a refusal names the traits asked for.
                        ? "slider: the selector matches no element\(DirectAccessibilityAction.traitClause(selector.traits)) in a fresh tree. Nothing was sent."
                        : "slider: the selector matches \(matches.count) elements in a fresh tree; it needs one (use --index or --handle). Nothing was sent.")
                    : "slider: the slider (\(handle ?? "")) is no longer in a fresh tree.", inputSent: .none)
            }
            chosen = only
        }
        // A table cell that carries a slider's value (Settings' text size)
        // is wider than the slider inside it: take the innermost adjustable
        // element with the same value, whose frame is the slider's own.
        if handle == nil {
            let byID = Dictionary(nodes.compactMap { node in (node["id"] as? String).map { ($0, node) } }, uniquingKeysWith: { first, _ in first })
            var queue = chosen["children"] as? [String] ?? []
            while !queue.isEmpty {
                guard let child = byID[queue.removeFirst()] else { continue }
                if UInt64(child["traits"] as? String ?? "").map({ $0 & Self.adjustableTrait != 0 }) == true,
                   child["value"] as? String == chosen["value"] as? String, child["handle"] is String, child["frame"] is [String: Any] {
                    chosen = child
                }
                queue += child["children"] as? [String] ?? []
            }
        }
        guard let nodeHandle = chosen["handle"] as? String, let frame = chosen["frame"] as? [String: Any],
              let x = (frame["x"] as? NSNumber)?.doubleValue, let y = (frame["y"] as? NSNumber)?.doubleValue,
              let w = (frame["width"] as? NSNumber)?.doubleValue, let h = (frame["height"] as? NSNumber)?.doubleValue, w > 0, h > 0 else {
            throw CommandFailure(.targetUnresolved, "slider: the element has no handle or frame in the tree. Nothing was sent.", inputSent: .none)
        }
        let traits = UInt64(chosen["traits"] as? String ?? "") ?? 0
        guard traits & Self.adjustableTrait != 0 else {
            throw CommandFailure(.targetUnresolved, "slider: the element is not adjustable (no adjustable trait): select the slider itself. Nothing was sent.", inputSent: .none)
        }
        guard w > h else {
            throw CommandFailure.unsupported("slider: the element is taller than it is wide; only horizontal sliders are dragged. Nothing was sent.")
        }
        let raw = chosen["value"] as? String
        return Reading(handle: nodeHandle, frame: .init(x: x, y: y, width: w, height: h), percent: Self.percentValue(raw), rawValue: raw,
                       interface: (width, height))
    }

    /// The centre of the thumb at a value, in interface points.
    static func thumbX(_ percent: Double, frame: AccessibilitySnapshot.Frame) -> Double {
        let inset = min(thumbInset, frame.width / 4)
        return frame.x + inset + max(0, min(100, percent)) / 100 * (frame.width - 2 * inset)
    }

    /// A drag over at least this many percentage points is a long one,
    /// whose surplus is measured apart from a short correction's.
    static let longDragPercent = 25.0

    /// How far the contact first moves away from the target, in points, in
    /// steps of `leadInStep` points every `leadInStepMilliseconds`.
    static let leadIn = 16.0
    static let leadInStep = 2.0
    static let leadInStepMilliseconds = 20
    static let frameMilliseconds = 30
    /// What a drag moves the thumb beyond the finger's own travel, in
    /// points, before any drag has been measured: a slider takes hold of
    /// the contact once it has moved about this far, during the lead-in
    /// away from the target, and keeps that distance to it afterwards.
    static let grabOffset = 10.0
    /// The least the contact's end point differs from its start, in points:
    /// a contact that came back to where it began moved the thumb by
    /// anything between 11 and 20 points.
    static let leastTravel = 4.0

    /// One contact as a gesture sequence: down on the thumb, a lead-in of
    /// `leadIn` points away from the target and back in small steps, then
    /// the move to the end point in steps of 30 ms over `dragSeconds`, then
    /// up. The lead-in is what makes the slider take the contact (it took
    /// no move of about ten points that started straight from rest), and
    /// its small steps are what make the point where it takes hold the same
    /// every time: as one jump of 24 points and back, the slider took hold
    /// at the far point on some drags and on the way back on others, and
    /// the thumb ended 8 or 24 points beyond the finger's travel.
    /// `toward` is the target's side: +1 right, -1 left. Normalized coordinates.
    static func path(from: Double, to: Double, toward: Double, y: Double, interface: (width: Double, height: Double))
        -> (sequence: String, from: Double, to: Double, y: Double)
    {
        func normal(_ x: Double) -> Double { min(max(x / interface.width, 0), 1) }
        let ny = min(max(y / interface.height, 0), 1)
        var frames: [(Int, Double?)] = [(0, normal(from))]
        let leadSteps = Int(leadIn / leadInStep)
        for step in 1...leadSteps {
            let x = from - toward * leadIn * Double(step) / Double(leadSteps)
            frames.append((step * leadInStepMilliseconds, normal(min(max(x, 1), interface.width - 1))))
        }
        for step in 1...leadSteps {
            let x = from - toward * leadIn * Double(leadSteps - step) / Double(leadSteps)
            frames.append(((leadSteps + step) * leadInStepMilliseconds, normal(min(max(x, 1), interface.width - 1))))
        }
        let start = 2 * leadSteps * leadInStepMilliseconds
        let steps = max(1, Int(dragSeconds * 1000) / frameMilliseconds)
        for step in 1...steps {
            frames.append((start + step * frameMilliseconds, normal(from + (to - from) * Double(step) / Double(steps))))
        }
        frames.append(((frames.last?.0 ?? 0) + frameMilliseconds, nil))
        let json = frames.map { time, x in
            x.map { #"{"ms":\#(time),"touches":[{"id":0,"x":\#(String(format: "%.4f", $0)),"y":\#(String(format: "%.4f", ny))}]}"# }
                ?? #"{"ms":\#(time),"touches":[]}"#
        }.joined(separator: ",")
        return (#"{"frames":[\#(json)]}"#, normal(from), normal(to), ny)
    }

    struct Steps {
        let perform: (CommandRequest) async throws -> CommandOutput
        let settle: () async throws -> Void
    }

    func run(_ steps: Steps, isolation: isolated (any Actor)? = #isolation) async throws -> CommandOutput {
        let treeRequest = try CommandRequest.input(target, "tree", pid.map { [String($0)] } ?? [])
        func look(_ handle: String?) async throws -> Reading { try read(try await steps.perform(treeRequest).data, handle: handle) }
        let first = try await look(nil)
        guard let start = first.percent else {
            throw CommandFailure(.targetUnresolved, "slider: the element's value (\(first.rawValue ?? "none")) is not a percentage, so its position cannot be read or confirmed. Nothing was sent.", inputSent: .none)
        }
        var receipt: [String: Any] = ["operation": Self.operation, "platform": target.platform.rawValue, "device": target.identifier,
            "selector": selector.json, "handle": first.handle, "requestedPercent": percent, "startPercent": start,
            "tolerancePercent": tolerance, "route": "drag",
            "setValue": "not used: system sliders acknowledged it without changing their value"]
        var current = start, reading = first
        // The thumb ends where the finger does plus the distance at which
        // the slider took hold of it, toward the target: about ten points
        // for a short drag, steadily, and nearer twenty for a long one,
        // measured on a simulator. Each kind's surplus is measured apart
        // (a long drag's says nothing about a correction's) and the next
        // drag of that kind aims short by it, ending behind its own start
        // when the distance left is less than the surplus. For a
        // correction the smaller of the last two is used, so one drag that
        // went further does not skew the next.
        var longSurplus: Double?, shortSurpluses: [Double] = []
        var drags: [[String: Any]] = []
        var status = abs(current - percent) <= tolerance ? "already-there" : "not-reached"
        do {
            while status == "not-reached", drags.count < Self.maximumDrags {
                let frame = reading.frame
                let usable = frame.width - 2 * min(Self.thumbInset, frame.width / 4)
                let toward: Double = percent >= current ? 1 : -1
                let remaining = percent - current
                let long = abs(remaining) >= Self.longDragPercent
                let prior = Self.grabOffset / usable * 100
                let surplus = long ? (longSurplus ?? prior) : (shortSurpluses.suffix(2).min() ?? prior)
                let from = Self.thumbX(current, frame: frame)
                let least = Self.leastTravel / usable * 100
                var planned = remaining - toward * surplus
                if abs(planned) < least { planned = (planned < 0 ? -1 : 1) * least }
                // Past the ends, so the thumb stops at them.
                if percent <= 0 || percent >= 100 { planned = (percent - current) + toward * Self.thumbInset / usable * 100 }
                let to = min(max(from + planned / 100 * usable, frame.x - Self.thumbInset), frame.x + frame.width + Self.thumbInset)
                let y = frame.y + frame.height / 2
                let path = Self.path(from: from, to: to, toward: toward, y: y, interface: reading.interface)
                _ = try await steps.perform(try CommandRequest.input(target, "gesture", [path.sequence]))
                try await steps.settle()
                let after = try await look(reading.handle)
                guard let observed = after.percent else {
                    throw CommandFailure(.inputOutcomeUnknown, "slider: after a drag the value (\(after.rawValue ?? "none")) is not a percentage.", inputSent: .possible)
                }
                drags.append(["fromX": path.from, "toX": path.to, "y": path.y, "beforePercent": current, "afterPercent": observed])
                let moved = observed - current
                current = observed
                reading = after
                if abs(current - percent) <= tolerance { status = "reached"; break }
                if abs(moved) < 0.5 {
                    // The first drag did not catch the thumb, or the slider
                    // does not move.
                    if drags.count == 1 { status = "not-moved"; break }
                    // A correction shorter than a stepped slider's step
                    // moves nothing: aim the next one at the target itself.
                    if long { longSurplus = 0 } else { shortSurpluses.append(0) }
                } else {
                    let measured = toward * (moved - (to - from) / usable * 100)
                    if long { longSurplus = measured } else { shortSurpluses.append(measured) }
                }
            }
        } catch let failure as CommandFailure where !drags.isEmpty || failure.inputSent != .none {
            throw CommandFailure(failure.code, "slider stopped after \(drags.count) drag(s) from \(start)%: \(failure.description)",
                                 inputSent: failure.inputSent == .none ? .possible : failure.inputSent)
        }
        receipt["observedPercent"] = current
        receipt["drags"] = drags
        receipt["status"] = status
        let data = try JSONSerialization.data(withJSONObject: receipt, options: [.prettyPrinted, .sortedKeys])
        return CommandOutput(data: data, exitCode: status == "reached" || status == "already-there" ? 0 : 1)
    }

    var plan: [String: Any] {
        ["operation": Self.operation, "platform": target.platform.rawValue, "device": target.identifier, "selector": selector.json,
         "pid": pid.map { Int($0) as Any } ?? NSNull(), "requestedPercent": percent, "tolerancePercent": tolerance, "route": "drag",
         "maximumDrags": Self.maximumDrags, "dragSeconds": NSDecimalNumber(string: String(Self.dragSeconds)),
         "execution": "Read a tree; the element must match once, carry the adjustable trait, be wider than tall and report its value as a percentage. Put one contact on the thumb's centre for the current value, move it \(Self.leadIn) points away from the target and back in small steps, then to the target's point in \(Self.dragSeconds) s (one gesture sequence, a frame every \(Self.frameMilliseconds) ms), both points computed from the frame with the thumb's half width (\(Self.thumbInset) points) inside each end; wait, read the element again by its handle; correct at most \(Self.maximumDrags - 1) more times, aiming short by the surplus the last drag of its kind (long, or a short correction) moved beyond what it planned. Stops when within the tolerance, when a drag moved nothing, or after \(Self.maximumDrags) drags. No set-value. Nothing is queried by this dry run."]
    }
}
