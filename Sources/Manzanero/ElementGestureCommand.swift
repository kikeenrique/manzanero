import Foundation

/// A point gesture by element: `long-press`, `double-tap`, `multi-tap`,
/// `swipe` or `drag` with a selector (`--id`, `--label`, `--with-value` or
/// `--handle`, with `--pid`, `--match` and `--index`) instead of coordinates
/// (docs/guides/direct-accessibility.md#gestures-by-element).
///
/// An agent used to read a frame from a tree and turn it into normalized
/// coordinates by hand, which was the step most often wrong. Two steps, each
/// run as it would alone:
///
/// 1. Read only (`DirectAccessibilityAction.locateForGesture`): the
///    element is chosen and checked exactly as `press` chooses and checks it
///    (one match, two snapshots, enabled, visible, the live identifier and
///    frame, the centre on the display, a hit test there that answers the
///    element, the application and display rechecked), and its frame's
///    centre is returned as a point of the current interface. Nothing is
///    pressed. There is no way past those guards: an element a press refuses
///    is refused here, and `press --tap-if-hidden` stays the one way past
///    them, for a tap only.
/// 2. The gesture's own request at that point (the coordinate form's, with
///    its schedule, lease, quarantine and receipt); the touch route maps it to
///    the display's orientation as it maps any touch.
///
/// Another process can act between the two steps, as between a `tree` and a
/// `tap`; the receipt says that the effect is unverified, as any touch's.
struct ElementGestureCommand: Sendable, Equatable {
    enum Gesture: Sendable, Equatable {
        case longPress(seconds: String)
        case doubleTap
        /// Contacts in a row through the frame's centre (`contactPoints`).
        case multiTap(contacts: Int)
        /// `swipe` or `drag`: from the frame's centre, `travel` of the
        /// interface toward a direction, in `seconds`.
        case path(operation: String, toward: DirectAccessibilityAction.SearchDirection, travel: Double, seconds: String)
    }

    static let route = "gesture-at-frame-centre"
    static let contactsOption = "--contacts"
    static let contactRange = 2...5
    static let defaultContacts = 2
    static let towardOption = "--toward"
    static let travelOption = "--travel"
    static let travelRange = 0.05...1.0
    static let defaultTravel = 0.25
    /// The most points between two neighbouring contacts of a multi-tap by
    /// element: about a fingertip's width, so a wide element (a map) is not
    /// touched at its far ends.
    static let maximumSpacing = 40.0

    let target: Target
    let selector: AccessibilitySelector
    let pid: Int32?
    let gesture: Gesture
    /// The read-only first step: the press request with the locate operands.
    let locate: CommandRequest

    /// The command's name, as the coordinate form's receipt gives it.
    var operation: String {
        switch gesture {
        case .longPress: "long-press"
        case .doubleTap: "double-tap"
        case .multiTap: "multi-tap"
        case .path(let operation, _, _, _): operation
        }
    }

    init<Requirement>(_ target: Target, selector options: ElementSelectorOptions<Requirement>, gesture: Gesture) throws {
        guard !target.identifier.isEmpty, !target.identifier.hasPrefix("-") else { throw CommandFailure.usage("Provide a valid device identifier.") }
        let operation = options.operation("press")
        let operands = options.operands + options.trailingOperands + DirectAccessibilityAction.gestureLocateOperands
        locate = try .input(target, operation, operands)
        let parsed = try DirectAccessibilityAction(CoreDeviceInput(device: target.identifier, operation: operation, operands: operands))
        self.target = target
        selector = parsed.selector
        pid = parsed.pid
        self.gesture = gesture
        // The gesture's own operands (a duration, a count) are checked now,
        // at a placeholder point, so a bad one fails before anything is read.
        _ = try request(at: Self.placeholder)
    }

    static func focusRefusal(_ operation: String) -> String {
        "\(operation) by element is refused on an Apple TV: it is driven by focus and has no touch screen; nothing was sent"
    }
    /// The locate step's own refusal, which does not know the gesture.
    static let locateFocusRefusal = "a gesture by element is refused on an Apple TV: it is driven by focus and has no touch screen; nothing was sent"
    static func watchRefusal(_ operation: String) -> String {
        "\(operation) by element is refused on an Apple Watch: like press --tap-if-hidden, a touch placed by an element's frame is for iPhone and iPad screens; on a watch, press the element, or send \(operation) at a point read from a fresh screenshot. Nothing was sent."
    }

    struct Steps {
        /// Runs one step's request (with its own lease, guards and quarantine).
        let perform: (CommandRequest) async throws -> CommandOutput
        /// `appleTV`, `appleWatch` or nil, read before anything is sent.
        let family: () async throws -> String?
    }

    /// Where the locate step found the element: its frame's centre,
    /// normalized to the current interface, and the sizes a multi-tap's row
    /// is laid out with, in interface points.
    struct Located: Equatable {
        let x: Double
        let y: Double
        let frameWidth: Double
        let frameHeight: Double
        let interfaceWidth: Double
        let interfaceHeight: Double

        init(x: Double, y: Double, frameWidth: Double, frameHeight: Double, interfaceWidth: Double, interfaceHeight: Double) {
            self.x = x
            self.y = y
            self.frameWidth = frameWidth
            self.frameHeight = frameHeight
            self.interfaceWidth = interfaceWidth
            self.interfaceHeight = interfaceHeight
        }

        init(_ object: [String: Any], operation: String) throws {
            func number(_ object: [String: Any]?, _ key: String) -> Double? { (object?[key] as? NSNumber)?.doubleValue }
            let normalized = object["normalized"] as? [String: Any], frame = object["frame"] as? [String: Any]
            let interface = object["interface"] as? [String: Any]
            guard let x = number(normalized, "x"), let y = number(normalized, "y"),
                  let width = number(frame, "width"), let height = number(frame, "height"),
                  let interfaceWidth = number(interface, "width"), let interfaceHeight = number(interface, "height"),
                  [x, y, width, height, interfaceWidth, interfaceHeight].allSatisfy(\.isFinite),
                  (0...1).contains(x), (0...1).contains(y), width > 0, height > 0, interfaceWidth > 0, interfaceHeight > 0 else {
                throw CommandFailure(.internal, "\(operation) by element: the locate step gave no point to touch. Nothing was sent.", inputSent: .none)
            }
            self.init(x: x, y: y, frameWidth: width, frameHeight: height, interfaceWidth: interfaceWidth, interfaceHeight: interfaceHeight)
        }
    }

    /// What a dry run and the build-time check place the gesture at.
    static let placeholder = Located(x: 0.5, y: 0.5, frameWidth: 100, frameHeight: 44, interfaceWidth: 400, interfaceHeight: 800)

    /// A multi-tap's contacts: a row through the frame's centre along its
    /// longer side, at the centres of equal parts of it but never more than
    /// `maximumSpacing` points apart, so every contact is inside the frame.
    func contactPoints(_ located: Located, contacts: Int) -> [(x: Double, y: Double)] {
        let horizontal = located.frameWidth >= located.frameHeight
        let length = horizontal ? located.frameWidth : located.frameHeight
        let spacing = min(length / Double(contacts), Self.maximumSpacing)
        return (0..<contacts).map { index in
            let offset = (Double(index) - Double(contacts - 1) / 2) * spacing
            return horizontal ? (located.x + offset / located.interfaceWidth, located.y)
                : (located.x, located.y + offset / located.interfaceHeight)
        }
    }

    /// A path's end: `travel` of the interface from the centre toward the
    /// direction, stopped at the interface's edge.
    static func end(from x: Double, _ y: Double, toward: DirectAccessibilityAction.SearchDirection, travel: Double) -> (x: Double, y: Double, clamped: Bool) {
        let (ex, ey): (Double, Double)
        switch toward {
        case .up: (ex, ey) = (x, y - travel)
        case .down: (ex, ey) = (x, y + travel)
        case .left: (ex, ey) = (x - travel, y)
        case .right: (ex, ey) = (x + travel, y)
        }
        let cx = min(max(ex, 0), 1), cy = min(max(ey, 0), 1)
        return (cx, cy, cx != ex || cy != ey)
    }

    /// The coordinate form's request at the located point, and what the
    /// receipt says about the points it used.
    func request(at located: Located) throws -> (request: CommandRequest, points: [String: Any]) {
        let x = Self.format(located.x), y = Self.format(located.y)
        switch gesture {
        case .longPress(let seconds):
            return (try .input(target, "long-press", [x, y, seconds]), ["x": located.x, "y": located.y])
        case .doubleTap:
            return (try .input(target, "gesture", [GesturePresets.doubleTap(x: located.x, y: located.y)]), ["x": located.x, "y": located.y])
        case .multiTap(let contacts):
            let points = contactPoints(located, contacts: contacts)
            guard points.allSatisfy({ (0...1).contains($0.x) && (0...1).contains($0.y) }) else {
                throw CommandFailure(.targetUnresolved, "multi-tap by element: a contact of the row through the element's centre falls outside the interface (the element reaches past an edge). Nothing was sent.", inputSent: .none)
            }
            return (try .input(target, "multi-tap", points.flatMap { [Self.format($0.x), Self.format($0.y)] }),
                    ["contacts": points.map { ["x": $0.x, "y": $0.y] }])
        case .path(let operation, let toward, let travel, let seconds):
            let end = Self.end(from: located.x, located.y, toward: toward, travel: travel)
            return (try .input(target, operation, [x, y, Self.format(end.x), Self.format(end.y), seconds]),
                    ["start": ["x": located.x, "y": located.y], "end": ["x": end.x, "y": end.y],
                     "toward": toward.rawValue, "travel": travel, "travelClamped": end.clamped])
        }
    }

    /// Six decimals, as `press --tap-if-hidden` sends its point.
    static func format(_ value: Double) -> String { TapIfHiddenCommand.format(value) }

    func run(_ steps: Steps, isolation: isolated (any Actor)? = #isolation) async throws -> CommandOutput {
        switch try await steps.family() {
        case "appleTV": throw CommandFailure.unsupported("\(Self.focusRefusal(operation)).")
        case "appleWatch": throw CommandFailure.unsupported(Self.watchRefusal(operation))
        default: break
        }
        let located: [String: Any]
        do {
            located = FillCommand.object(try await steps.perform(locate).data)
        } catch let failure as CommandFailure {
            throw CommandFailure(failure.code, "\(operation) by element: \(failure.description)", inputSent: failure.inputSent)
        }
        let place = try Located(located, operation: operation)
        let (request, points) = try request(at: place)
        let sent: CommandOutput
        do {
            sent = try await steps.perform(request)
        } catch let failure as CommandFailure {
            throw CommandFailure(failure.code, "\(operation) by element: the \(operation) at \(Self.format(place.x)), \(Self.format(place.y)) (the element's frame centre) failed: \(failure.description)",
                                 inputSent: failure.inputSent)
        }
        var receipt = FillCommand.object(sent.data)
        receipt["element"] = Self.element(located: located, points: points)
        let data = try ReceiptSeconds.data(receipt)
        return CommandOutput(data: data, exitCode: sent.exitCode, note: sent.note)
    }

    /// What the receipt adds to the coordinate form's: the element, the
    /// point its frame gave, and the read step's own record.
    static func element(located: [String: Any], points: [String: Any]) -> [String: Any] {
        var element: [String: Any] = ["route": route, "accessibilityPress": false, "effectVerified": false,
            "point": located["point"] ?? NSNull(), "normalized": located["normalized"] ?? NSNull(), "frame": located["frame"] ?? NSNull(),
            "interface": located["interface"] ?? NSNull(), "points": points, "coordinateSpace": "device-logical-points",
            "note": "The gesture was sent at the element's frame centre, after every press guard, as its coordinate form would send it there; no accessibility action was sent. Its effect is unverified: look at the screen or read the tree.",
            "locate": located]
        for key in ["selector", "application", "target", "letterboxOffset"] { if let value = located[key] { element[key] = value } }
        return element
    }

    /// The `--dry-run` plan, with the plans of its steps.
    func plan(locate locatePlan: [String: Any], gesture gesturePlan: [String: Any]) -> [String: Any] {
        var plan: [String: Any] = ["operation": operation, "route": Self.route, "platform": target.platform.rawValue, "device": target.identifier,
            "selector": selector.json, "pid": pid.map { Int($0) as Any } ?? NSNull(), "accessibilityPress": false,
            "steps": ["locate": locatePlan, "gesture": gesturePlan],
            "gesturePoint": "The element's frame centre, normalized to the current interface, from the locate step; the gesture plan shows the placeholder 0.5, 0.5 in its place.",
            "execution": "Refused on an Apple TV or an Apple Watch. Read only: the press's selection (one match, two snapshots) and every press guard (enabled, visible, live identifier and frame, the centre on the display, a hit test there that answers the element, the application and display rechecked); an application in a window whose place was not read is refused. Then the \(operation) at that point through its coordinate form's route, with its own lease, guards and quarantine. No accessibility action; the effect is not verified; nothing is retried. Nothing is queried by this dry run."]
        switch gesture {
        case .multiTap(let contacts):
            plan["contacts"] = contacts
            plan["layout"] = "A row through the frame's centre along its longer side, at the centres of \(contacts) equal parts of it, at most \(Int(Self.maximumSpacing)) points apart; only the centre is hit-tested."
        case .path(_, let toward, let travel, _):
            plan["toward"] = toward.rawValue
            plan["travel"] = travel
            plan["end"] = "From the frame's centre, \(travel) of the interface's \(toward == .up || toward == .down ? "height" : "width") \(toward.rawValue), stopped at the interface's edge."
        default: break
        }
        return plan
    }
}
