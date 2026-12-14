import ArgumentParser

// One type per operation. Each declares its operands and options and builds
// its `CommandRequest`, the one place that says what the command service runs.
// Operands stay text here: the operations' own validators convert and check
// them while the request is built, so their messages do not depend on the parser.

private let receiptCaveat = "A receipt reports what was sent, not what the app did; inspect the screen afterward."
private let coordinateNote = "Coordinates are normalized 0...1 from the top left of the current interface."
/// `swipe` and `drag`'s duration when none is given: a deliberate drag,
/// slow enough for a list or a slider to follow it. MCP `drag` uses it too.
let defaultPathSeconds = "0.5"
private let elementNote = "By element, instead of coordinates: the element is chosen and checked exactly as press chooses and checks it (one match, --index, --match, --trait, --handle and --pid as for press; enabled, visible, live identifier and frame, its centre on the display and a hit test there that answers it; the application and display rechecked), then the gesture is sent at its frame's centre through the coordinate form's route, whose receipt gains an element object. An element a press refuses is refused, with nothing sent; refused on an Apple TV and an Apple Watch, and as a batch step while a hold is down. Give coordinates or a selector, not both."
private let pathElementNote = "By element the contact starts at the element's frame centre and moves --toward up, down, left or right by --travel, a share of the interface's height or width (default \(ElementGestureCommand.defaultTravel)), stopping at the interface's edge; the only operand is the optional duration."

/// The usage error of a point gesture given both forms, or neither.
private func elementUsage(_ operation: String, _ elementOperands: String, coordinates: String? = nil) -> String {
    let element = "\(operation) (--id|--label|--with-value|--handle) <selector>\(elementOperands.isEmpty ? "" : " \(elementOperands)")"
    guard let coordinates else { return "\(operation) takes coordinates or an element selector, not both; by element: \(element). No input sent." }
    return "\(operation) needs coordinates, \(operation) \(coordinates), or an element selector, \(element). No input sent."
}
private let pathNote = "The contact goes down at x1 y1, moves to x2 y2 in the given seconds (0.03...10, default \(defaultPathSeconds)) and is lifted; a short duration flicks, a long one drags."

extension ManzaneroCLI {
    // MARK: Touch and keys

    struct Tap: TargetedCommand {
        static let configuration = CommandConfiguration(commandName: "tap", abstract: "Tap one point.",
                                                        discussion: "\(coordinateNote) \(receiptCaveat)")
        @OptionGroup var target: TargetOptions
        @OptionGroup var common: CommonOptions
        @Argument(help: "Normalized x, 0...1.") var x: String
        @Argument(help: "Normalized y, 0...1.") var y: String
        func request(_ target: Target) throws -> CommandRequest { try .input(target, "tap", [x, y]) }
    }

    struct LongPress: TargetedCommand {
        static let configuration = CommandConfiguration(commandName: "long-press", abstract: "Hold one touch at a point or on an element, then release.",
                                                        discussion: "long-press x y seconds, or long-press (--id|--label|--with-value|--handle) <selector> seconds. \(coordinateNote) \(elementNote) \(receiptCaveat)")
        @OptionGroup var target: TargetOptions
        @OptionGroup var common: CommonOptions
        @OptionGroup var selector: OptionalSelectorOptions
        @Argument(help: "Normalized x, 0...1 (not with a selector).") var x: String?
        @Argument(help: "Normalized y, 0...1 (not with a selector).") var y: String?
        @Argument(help: "Hold duration, 0.1...10 seconds; with a selector, the only operand.") var seconds: String?
        func request(_ target: Target) throws -> CommandRequest {
            let operands = [x, y, seconds].compactMap { $0 }
            if selector.given {
                // A missing duration is said as such: "not both" misled when
                // only the seconds were left out (the iPad mini, 2026-12-01).
                guard !operands.isEmpty else {
                    throw CommandFailure.usage("long-press by element needs its hold duration: long-press (--id|--label|--with-value|--handle) <selector> <seconds>, 0.1...10. No input sent.")
                }
                guard operands.count == 1 else { throw CommandFailure.usage(elementUsage("long-press", "<seconds>")) }
                return .elementGesture(try ElementGestureCommand(target, selector: selector, gesture: .longPress(seconds: operands[0])))
            }
            guard operands.count == 3 else { throw CommandFailure.usage(elementUsage("long-press", "<seconds>", coordinates: "<x> <y> <seconds>")) }
            return try .input(target, "long-press", operands)
        }
    }

    /// The operands of `swipe` and `drag`, which are one movement: four
    /// coordinates, or with a selector a direction and a share to move.
    struct PathOperands: ParsableArguments {
        @Argument(help: "Normalized start x (not with a selector).") var x1: String?
        @Argument(help: "Normalized start y (not with a selector).") var y1: String?
        @Argument(help: "Normalized end x (not with a selector).") var x2: String?
        @Argument(help: "Normalized end y (not with a selector).") var y2: String?
        @Argument(help: "Duration of the movement, 0.03...10 seconds (default \(defaultPathSeconds)).") var seconds: String?
        @Option(help: ArgumentHelp("With a selector: the way the contact moves from the element's centre, up, down, left or right.", valueName: "direction"),
                completion: .list(DirectAccessibilityAction.SearchDirection.allCases.map(\.rawValue))) var toward: String?
        @Option(help: ArgumentHelp("With a selector: how far it moves, a share of the interface's height (up, down) or width (left, right), \(ElementGestureCommand.travelRange.lowerBound)...\(ElementGestureCommand.travelRange.upperBound) (default \(ElementGestureCommand.defaultTravel)); it stops at the interface's edge.", valueName: "share")) var travel: String?

        @Option(name: .customLong("from-edge"), help: ArgumentHelp("With coordinates: mark the touch as starting at this edge of the screen, \(TouchEdge.choices), as Device Hub does, so the system's edge gestures (Home, the app switcher) take it instead of the app. The start must lie on that edge of the interface (within \(TouchEdge.band)). On a simulator or a physical device; refused as a step inside a hold.", valueName: "edge"),
                completion: .list(TouchEdge.allCases.map(\.rawValue))) var fromEdge: String?

        func request<Requirement>(_ target: Target, _ operation: String, selector: ElementSelectorOptions<Requirement>) throws -> CommandRequest {
            let operands = [x1, y1, x2, y2, seconds].compactMap { $0 }
            guard selector.given else {
                guard toward == nil, travel == nil else {
                    throw CommandFailure.usage("\(ElementGestureCommand.towardOption) and \(ElementGestureCommand.travelOption) belong to \(operation) by element; with coordinates give the end point. No input sent.")
                }
                guard (4...5).contains(operands.count) else {
                    throw CommandFailure.usage(elementUsage(operation, "--toward <direction> [--travel <share>] [<seconds>]", coordinates: "<x1> <y1> <x2> <y2> [<seconds>]"))
                }
                let edge = fromEdge.map { [TouchEdge.option, $0] } ?? []
                return try .input(target, operation, Array(operands.prefix(4)) + [operands.count == 5 ? operands[4] : defaultPathSeconds] + edge)
            }
            guard fromEdge == nil else {
                throw CommandFailure.usage("\(TouchEdge.option) takes coordinates that start on the edge, not a selector. No input sent.")
            }
            guard operands.count <= 1 else { throw CommandFailure.usage(elementUsage(operation, "--toward <direction> [--travel <share>] [<seconds>]")) }
            guard let toward, let direction = DirectAccessibilityAction.SearchDirection(rawValue: toward) else {
                throw CommandFailure.usage("\(operation) by element needs \(ElementGestureCommand.towardOption) up, down, left or right: the way the contact moves from the element's centre. No input sent.")
            }
            let share = try travel.map { text in
                guard let value = Double(text), value.isFinite, ElementGestureCommand.travelRange.contains(value) else {
                    throw CommandFailure.usage("\(ElementGestureCommand.travelOption) is a share of the interface, \(ElementGestureCommand.travelRange.lowerBound)...\(ElementGestureCommand.travelRange.upperBound). No input sent.")
                }
                return value
            } ?? ElementGestureCommand.defaultTravel
            return .elementGesture(try ElementGestureCommand(target, selector: selector, gesture: .path(
                operation: operation, toward: direction, travel: share, seconds: operands.first ?? defaultPathSeconds)))
        }
    }

    struct Swipe: TargetedCommand {
        static let configuration = CommandConfiguration(commandName: "swipe", abstract: "Move one contact in a straight line, between two points or from an element (same as drag).",
                                                        discussion: "\(pathNote) \(coordinateNote) \(pathElementNote) \(elementNote) \(receiptCaveat)")
        @OptionGroup var target: TargetOptions
        @OptionGroup var common: CommonOptions
        @OptionGroup var selector: OptionalSelectorOptions
        @OptionGroup var path: PathOperands
        func request(_ target: Target) throws -> CommandRequest { try path.request(target, "swipe", selector: selector) }
    }

    struct Drag: TargetedCommand {
        static let configuration = CommandConfiguration(commandName: "drag", abstract: "Move one contact in a straight line, between two points or from an element (same as swipe).",
                                                        discussion: "\(pathNote) \(coordinateNote) \(pathElementNote) \(elementNote) \(receiptCaveat)")
        @OptionGroup var target: TargetOptions
        @OptionGroup var common: CommonOptions
        @OptionGroup var selector: OptionalSelectorOptions
        @OptionGroup var path: PathOperands
        func request(_ target: Target) throws -> CommandRequest { try path.request(target, "drag", selector: selector) }
    }

    struct Pinch: TargetedCommand {
        static let configuration = CommandConfiguration(commandName: "pinch", abstract: "Pinch or spread two horizontal contacts.",
            discussion: "Spans are fractions of the screen width and must differ; a smaller end span pinches in. \(receiptCaveat)")
        @OptionGroup var target: TargetOptions
        @OptionGroup var common: CommonOptions
        @Argument(help: "Normalized centre x.") var centerX: String
        @Argument(help: "Normalized centre y.") var centerY: String
        @Argument(help: "Start span, a positive fraction of the width.") var startSpan: String
        @Argument(help: "End span, a positive fraction of the width.") var endSpan: String
        @Argument(help: "Duration, 0.03...10 seconds.") var seconds: String
        func request(_ target: Target) throws -> CommandRequest {
            try .input(target, "pinch", [centerX, centerY, startSpan, endSpan, seconds])
        }
    }

    struct MultiTap: TargetedCommand {
        static let configuration = CommandConfiguration(commandName: "multi-tap", abstract: "Touch two to five points at once, or an element with two to five contacts, then release after 80 ms.",
                                                        discussion: "multi-tap x y x y ..., or multi-tap (--id|--label|--with-value|--handle) <selector> [--contacts <n>]: n contacts (2...5, default \(ElementGestureCommand.defaultContacts)) in a row through the element's centre along its longer side, at the centres of n equal parts of it and at most \(Int(ElementGestureCommand.maximumSpacing)) points apart, so every contact is inside the frame; only the centre is hit-tested. \(coordinateNote) \(elementNote) \(receiptCaveat)")
        @OptionGroup var target: TargetOptions
        @OptionGroup var common: CommonOptions
        @OptionGroup var selector: OptionalSelectorOptions
        @Option(help: ArgumentHelp("With a selector: how many contacts, 2...5 (default \(ElementGestureCommand.defaultContacts)).", valueName: "n")) var contacts: String?
        @Argument(help: ArgumentHelp("Two to five x y pairs (not with a selector).", valueName: "x y")) var coordinates: [String] = []
        func request(_ target: Target) throws -> CommandRequest {
            guard selector.given else {
                guard contacts == nil else { throw CommandFailure.usage("\(ElementGestureCommand.contactsOption) belongs to multi-tap by element; with coordinates each pair is a contact. No input sent.") }
                guard !coordinates.isEmpty else { throw CommandFailure.usage(elementUsage("multi-tap", "[--contacts <n>]", coordinates: "<x> <y> <x> <y> ...")) }
                return try .input(target, "multi-tap", coordinates)
            }
            guard coordinates.isEmpty else { throw CommandFailure.usage(elementUsage("multi-tap", "[--contacts <n>]")) }
            let count = try contacts.map { text in
                guard let value = Int(text), ElementGestureCommand.contactRange.contains(value) else {
                    throw CommandFailure.usage("\(ElementGestureCommand.contactsOption) is a whole number of contacts, \(ElementGestureCommand.contactRange.lowerBound)...\(ElementGestureCommand.contactRange.upperBound). No input sent.")
                }
                return value
            } ?? ElementGestureCommand.defaultContacts
            return .elementGesture(try ElementGestureCommand(target, selector: selector, gesture: .multiTap(contacts: count)))
        }
    }

    struct MultiDrag: TargetedCommand {
        static let configuration = CommandConfiguration(commandName: "multi-drag", abstract: "Move two to five contacts along straight paths.",
            discussion: "Each path is start-x start-y end-x end-y. Two crossing or overlapping paths are refused. \(receiptCaveat)")
        @OptionGroup var target: TargetOptions
        @OptionGroup var common: CommonOptions
        @Argument(help: "Duration, 0.03...10 seconds.") var seconds: String
        @Argument(help: ArgumentHelp("Two to five paths of four normalized numbers.", valueName: "path")) var paths: [String]
        func request(_ target: Target) throws -> CommandRequest { try .input(target, "multi-drag", [seconds] + paths) }
    }

    struct Gesture: TargetedCommand {
        static let configuration = CommandConfiguration(commandName: "gesture", abstract: "Send one touch sequence of up to five contacts.",
            discussion: "The sequence is JSON: {\"frames\":[{\"ms\":0,\"touches\":[{\"id\":0,\"x\":0.5,\"y\":0.5}]},…]}. See docs/guides/gesture-sequences.md. \(receiptCaveat)")
        @OptionGroup var target: TargetOptions
        @OptionGroup var common: CommonOptions
        @Argument(help: "The JSON sequence.") var sequence: String
        @Option(name: .customLong("from-edge"), help: ArgumentHelp("One contact only: mark the touch as starting at this edge of the screen, \(TouchEdge.choices), as Device Hub does, so the system takes it (on an iPhone Duo's inner display a slow move up from the bottom, then aside and held, puts the app in split view). The first frame must lie on that edge of the interface (within \(TouchEdge.band)). On a physical device too: a quick move up from the bottom edge is the Home gesture, which leaves the app. Refused as a step inside a hold.", valueName: "edge"),
                completion: .list(TouchEdge.allCases.map(\.rawValue))) var fromEdge: String?
        func request(_ target: Target) throws -> CommandRequest {
            try .input(target, "gesture", [sequence] + (fromEdge.map { [TouchEdge.option, $0] } ?? []))
        }
    }

    struct DoubleTap: TargetedCommand {
        static let configuration = CommandConfiguration(commandName: "double-tap", abstract: "Tap twice at one point or on an element.",
            discussion: "double-tap x y, or double-tap (--id|--label|--with-value|--handle) <selector>. Two 60 ms taps 160 ms apart, sent as one gesture sequence. \(coordinateNote) \(elementNote) \(receiptCaveat)")
        @OptionGroup var target: TargetOptions
        @OptionGroup var common: CommonOptions
        @OptionGroup var selector: OptionalSelectorOptions
        @Argument(help: "Normalized x, 0...1 (not with a selector).") var x: Double?
        @Argument(help: "Normalized y, 0...1 (not with a selector).") var y: Double?
        func request(_ target: Target) throws -> CommandRequest {
            if selector.given {
                guard x == nil, y == nil else { throw CommandFailure.usage(elementUsage("double-tap", "")) }
                return .elementGesture(try ElementGestureCommand(target, selector: selector, gesture: .doubleTap))
            }
            guard let x, let y else { throw CommandFailure.usage(elementUsage("double-tap", "", coordinates: "<x> <y>")) }
            return try .input(target, "gesture", [GesturePresets.doubleTap(x: x, y: y)])
        }
    }

    struct Button: TargetedCommand {
        static let configuration = CommandConfiguration(commandName: "button", abstract: "Press a hardware button.",
                                                        discussion: "lock toggles the display. side is the Apple Watch side button and action the Apple Watch Ultra's Action button, on a watch simulator or a physical watch (another device is refused before input). \(receiptCaveat)")
        @OptionGroup var target: TargetOptions
        @OptionGroup var common: CommonOptions
        @Argument(help: ArgumentHelp("home, lock, volume-up, volume-down, or side or action (Apple Watch).", valueName: "button"),
                  completion: .list(["home", "lock", "volume-up", "volume-down", "side", "action"])) var name: String
        func request(_ target: Target) throws -> CommandRequest { try .input(target, "button", [name]) }
    }

    struct Batch: TargetedCommand {
        static let configuration = CommandConfiguration(commandName: "batch", abstract: "Run several commands for one device in one call, in order.",
            discussion: "The steps are a JSON array; each step is the words of one command without --device or --simulator, which the batch supplies, for example '[[\"press\",\"--id\",\"login\"],[\"wait\",\"--label\",\"Welcome\"]]'. At most 30 steps. Every step is checked before any runs. Each then runs as it would alone; the batch stops at the first step that fails or exits non-zero (a wait that times out), reports what ran and what did not, and exits 1. Earlier steps are not undone and nothing is repeated. On a physical device the batch reads the device's details and its displays once, for all its steps, and its lock state once when it ends: the result has displayChanged (whether the displays read again then differ) and passcodeRequired, and a step's own result has no passcodeRequired. A step refused before anything was sent because the device's tunnel changed during the batch runs once more. handoff and batch cannot be steps. With --dry-run every step prints its plan. [\"hold\",\"x\",\"y\"] keeps one contact down while the following steps run and [\"release\"] lifts it; the end of the batch, a failed step or an interrupt also release it. Touch steps between them join the held contact's stream as extra contacts, so they cannot lift it; other steps run as usual. One hold at a time; hold while holding, release without a hold and a touch step of five contacts inside a hold are refused before anything runs. See docs/guides/gesture-sequences.md.")
        @OptionGroup var target: TargetOptions
        @OptionGroup var common: CommonOptions
        @Argument(help: "The JSON array of steps.") var steps: String
        func request(_ target: Target) throws -> CommandRequest { .batch(try BatchCommand(target: target, json: steps)) }
    }

    struct Hold: TargetedCommand {
        static let configuration = CommandConfiguration(commandName: "hold", abstract: "Batch step only: keep one contact down until release.",
            discussion: "Only as a step of batch, on a physical device or a simulator with a touch screen. Puts contact 0 down at x, y and keeps it down while the following steps run; release lifts it, and so does the end of the batch, a failed step or an interrupt. Touch steps in between join the same live stream as contacts 1...4 (at most four contacts each); accessibility steps, screenshots, buttons and keys run as usual. One hold at a time. See docs/guides/gesture-sequences.md. \(coordinateNote) \(receiptCaveat)")
        @OptionGroup var target: TargetOptions
        @OptionGroup var common: CommonOptions
        @Argument(help: "Normalized x, 0...1.") var x: String
        @Argument(help: "Normalized y, 0...1.") var y: String
        func request(_ target: Target) throws -> CommandRequest { .hold(try HoldStep(target, x: x, y: y)) }
    }

    struct Release: TargetedCommand {
        static let configuration = CommandConfiguration(commandName: "release", abstract: "Batch step only: lift the contact of the hold before it.",
            discussion: "Only as a step of batch, after a hold. The release is confirmed by the input service's barrier, not by the device's screen.")
        @OptionGroup var target: TargetOptions
        @OptionGroup var common: CommonOptions
        func request(_ target: Target) throws -> CommandRequest { .release(target) }
    }

    struct Remote: TargetedCommand {
        static let configuration = CommandConfiguration(commandName: "remote", abstract: "Press one Siri Remote button (Apple TV).",
            discussion: "The arrows move focus and select clicks the focused item (keyboard usages); menu goes back, home opens the Home Screen and play-pause toggles playback (consumer buttons). swipe-up, swipe-down, swipe-left and swipe-right draw one finger across the remote's touch surface: focus moves several items, where an arrow moves one; --travel and --seconds set a swipe's length and duration, and how far the focus then goes is the app's doing. gesture <sequence> draws one contact on the touch surface along a path: the sequence is gesture's JSON with every touch's id 0 and points 0...1 from the surface's top-left corner, checked by gesture's own limits; the contact goes down at the first frame, moves in a straight line from each frame to the next (a report every 20 ms, as a swipe's), and lifts at the frame with no touch. tap touches the surface at its centre and lifts, with no click, for 0.08 s or --hold <seconds>. Neither presses select. A gesture's first point only sets where the path starts on the surface: an app sees the movement, not the point, because tvOS starts each touch from the remote at the middle of the screen, so there is no option for a point. sleep and wake are for a physical Apple TV: sleep opens Control Centre with the power button (on a device that takes no screenshots, one held Home) and presses Power Off there by accessibility, by its identifier, or by place when the tree has no such identifier (the first cell of Control Centre's grid, the one square cell larger than all the others), with no remote select; wake presses Home once on a device that gives no screenshot; each sends nothing when the device is already so. Apple TV has no touch screen, so touch commands are refused there; remote gesture and remote tap draw on the remote's surface instead. Any command to a sleeping Apple TV may switch it on, and its television with it. \(receiptCaveat)")
        @OptionGroup var target: TargetOptions
        @OptionGroup var common: CommonOptions
        @Argument(help: ArgumentHelp("select, menu, home, play-pause, up, down, left, right, or swipe-up, swipe-down, swipe-left, swipe-right; gesture or tap on the touch surface; sleep or wake on a physical Apple TV.", valueName: "button"),
                  completion: .list(AppleTVRemote.forms)) var name: String
        @Argument(help: ArgumentHelp("With gesture only: the JSON sequence, {\"frames\":[{\"ms\":0,\"touches\":[{\"id\":0,\"x\":0.3,\"y\":0.5}]},{\"ms\":400,\"touches\":[{\"id\":0,\"x\":0.7,\"y\":0.5}]},{\"ms\":420,\"touches\":[]}]}.", valueName: "sequence")) var sequence: String?
        @Option(help: ArgumentHelp("Hold the button this long, 0.08...3 seconds. On a simulator a 1.5 s hold on home opens Control Centre. On a physical Apple TV a held home goes to a consumer button service the tool creates on the device for the call, not to the button service a plain home uses; whether the system takes it as a long press of Home is the device's answer. With tap: how long the contact rests (default 0.08).", valueName: "seconds")) var hold: String?
        @Option(help: ArgumentHelp("A swipe's length as a share of the touch surface, 0.05...0.9 (default 0.5).", valueName: "share")) var travel: String?
        @Option(help: ArgumentHelp("A swipe's duration, 0.04...2 seconds (default 0.4; on a physical Apple TV a swipe of 0.2 s or less often moves nothing).", valueName: "seconds")) var seconds: String?
        @Flag(name: .customLong("report-focus"), help: "After the press, read a fresh tree and add the focused element (label, identifier, value, frame) to the receipt as focus. On a physical Apple TV it needs the tool's own tunnel (manzanero pair); without it the receipt says why in focusUnavailable. Not for sleep or wake.") var reportFocus = false
        func request(_ target: Target) throws -> CommandRequest {
            if (sequence != nil) != (name == RemoteTouchPath.gesture) {
                throw CommandFailure.usage(name == RemoteTouchPath.gesture ? RemoteTouchPath.gestureUsage : AppleTVRemote.usage)
            }
            let press = try CommandRequest.input(target, "remote", [name] + (sequence.map { [$0] } ?? []) + (hold.map { [AppleTVRemote.holdOption, $0] } ?? [])
                + (travel.map { [AppleTVRemote.travelOption, $0] } ?? []) + (seconds.map { [AppleTVRemote.secondsOption, $0] } ?? []))
            guard reportFocus else { return press }
            if AppleTVPower.handles([name]) { throw CommandFailure.usage("\(RemoteFocusReport.flag) is for a button, a swipe, a gesture or a tap, not for sleep or wake; no input sent.") }
            return .reportingFocus(press: press, tree: try .input(target, "tree"))
        }
    }

    struct Scrub: TargetedCommand {
        static let configuration = CommandConfiguration(commandName: "scrub", abstract: "Move Apple's video player to a time (Apple TV).",
            discussion: """
            Reads the player's own times from the accessibility tree (AXElapsedTime, AXRemainingTime and the preview's \
            marker, in any language), presses play-pause once if its controls are hidden (which pauses and shows them), \
            swipes the paused preview toward the time, reading it after every swipe and sizing each swipe from the last, \
            at most \(ScrubCommand.maximumSwipes) swipes (quicker ones go further), then presses select, which commits and \
            plays from there. The \
            receipt gives the target, where it started and where it landed (status reached or not-reached, exit 1). \
            For Apple's player (AVPlayerViewController), in an app or the tvOS probe's -ProbeVideo; on a physical \
            Apple TV the reads need the tool's own pairing. Protected video still scrubs: the times come from the \
            controls, not the picture. \(receiptCaveat)
            """)
        @OptionGroup var target: TargetOptions
        @OptionGroup var common: CommonOptions
        @Option(help: ArgumentHelp("Seconds (95), mm:ss (1:35), h:mm:ss (1:02:03) or a share of the length (40%).", valueName: "time")) var to: String
        @Option(help: ArgumentHelp("How close counts as there, 1...120 seconds (default \(ScrubCommand.defaultTolerance)).", valueName: "seconds")) var tolerance: String?
        func request(_ target: Target) throws -> CommandRequest { .scrub(try ScrubCommand(target, to: to, tolerance: tolerance)) }
    }

    struct Crown: TargetedCommand {
        static let configuration = CommandConfiguration(commandName: "crown", abstract: "Turn the Digital Crown of an Apple Watch, simulated or physical.",
            discussion: "Units are integer scroll deltas, the same on a simulator and on a watch's own scroll service; positive scrolls toward later content. They are sent as events 1 s apart, slow enough that watchOS does not accelerate them: 200 units moved a SwiftUI digitalCrownRotation value by 1 at low sensitivity. Lists move by rows per event (Watch Settings: one row for each event of 100 units or more, none below 100), so use --events to scroll several rows. \(receiptCaveat)")
        @OptionGroup var target: TargetOptions
        @OptionGroup var common: CommonOptions
        @Argument(help: ArgumentHelp("Non-zero integer units, -10000...10000; put -- before a negative amount.", valueName: "units")) var units: String
        @Option(help: ArgumentHelp("Split the units evenly over 1...20 events (default: the fewest of at most 1000 units).", valueName: "n")) var events: String?
        func request(_ target: Target) throws -> CommandRequest {
            try .input(target, "crown", [units] + (events.map { [$0] } ?? []))
        }
    }

    struct Key: TargetedCommand {
        static let configuration = CommandConfiguration(commandName: "key", abstract: "Press one named key, alone or with modifiers, at the current focus.",
            discussion: """
            Keys: return, escape, backspace, tab, space, up, down, left, right, delete-forward, home, end, page-up, \
            page-down, the letters a...z, the digits 0...9, minus, equal, left-bracket, right-bracket, backslash, \
            semicolon, quote, grave, comma, period, slash, and f1...f12. A letter, digit or punctuation name is a key \
            by its place on a US keyboard, not a character: the device's hardware-keyboard layout says what it types \
            (for text use type). --modifier holds command, shift, option or control around the key (repeatable), as \
            in key a --modifier command for Command-A; what a combination does is the app's and the system's \
            business. Without modifiers the nine original keys are one press held 80 ms; anything else is one \
            keyboard schedule: modifiers down, the key held 80 ms, modifiers up. Keyboard events do not reach \
            watchOS: an Apple Watch simulator refuses key, and a physical watch is sent the key, which watchOS delivers to no app. \(receiptCaveat)
            """)
        @OptionGroup var target: TargetOptions
        @OptionGroup var common: CommonOptions
        @Argument(help: ArgumentHelp("The key's name (see the discussion), such as return, a, 7, f5 or page-down.", valueName: "key"),
                  completion: .list(DirectPhysicalKeyboard.keyNames)) var name: String
        @Option(help: ArgumentHelp("A modifier held around the key: command, shift, option or control; repeatable.", valueName: "modifier"),
                completion: .list(DirectPhysicalKeyboard.modifierNames)) var modifier: [String] = []
        func request(_ target: Target) throws -> CommandRequest {
            try .input(target, "key", [name.lowercased()] + modifier.map { $0.lowercased() })
        }
    }

    struct TypeText: TargetedCommand {
        static let configuration = CommandConfiguration(commandName: "type", abstract: "Type text at the current focus in a named keyboard layout.",
            discussion: """
            Sends 1...512 characters as keyboard events; the clipboard is untouched. The device turns key codes into \
            characters with its own hardware-keyboard layout, so name that layout: --layout, else \
            $\(KeyboardLayout.environmentVariable), else us. Any character the layout produces with Shift, Option or one \
            dead key is accepted, plus tab and newline; the first one it cannot produce refuses the whole text before \
            anything is sent. List layout names with `manzanero keyboard-layouts`.

            The device's keyboard type (ANSI, ISO or JIS; on iOS a row of Settings › General › Keyboard › Hardware \
            Keyboard) also changes what some keys type in some layouts: between ANSI and ISO the key left of 1 and \
            the key beside the left Shift, in 13 layouts such as latin-american; JIS changes more keys in more \
            layouts. --keyboard-type builds the table for that type; without it the table is ISO's. A device's type \
            cannot be read; detect-layout reports it where the layout's tables differ by type, and \
            keyboard-layouts lists which layouts they differ in.

            A simulator's layout setting is read first: a different explicit layout is refused, and an automatic one \
            (hw=Automatic, the default) is reported as automatic, which is not a fault; detect-layout finds what it \
            resolves to. A physical device's layout cannot be read; the receipt says so. For text no layout \
            types, use set-value, which replaces a named element's whole value, or paste (physical), which replaces the \
            clipboard.

            An Apple Watch, simulated or physical, takes no keyboard events, so there type taps the keys of the keyboard watchOS shows \
            for a text field (press the field first): ASCII letters, digits, space and the numbers and symbols pages' \
            characters, switching case and page as needed, then Done, which hands the text to the app. Accented letters \
            and emoji are refused. --layout and --keyboard-type do not apply. If the sheet shows handwriting instead \
            of keys, type refuses: choose Keyboard with the sheet's Change input method button.

            A physical Apple Watch sleeps: its display dims within seconds of a wake and then reads as unknown, and \
            its link to the Mac drops between commands, so commands are refused or fail until it is woken. Before a \
            run, open an app on the watch (Apple's Home app brings the link back), set a long Wake Duration on it \
            (Settings › Display & Brightness, Wake for 70 seconds), launch the app under test and send the steps after \
            it in one batch. --pid (a physical Apple Watch only) names the app whose text-input sheet to type into, or \
            the sheet's own process, when the watch's foreground cannot be read. \
            \(receiptCaveat)
            """)
        @OptionGroup var target: TargetOptions
        @OptionGroup var common: CommonOptions
        @Option(help: ArgumentHelp("Keyboard layout the device uses, such as us, spanish-iso, german or french (default: $\(KeyboardLayout.environmentVariable), else us).",
                                   valueName: "name")) var layout: String?
        @Option(name: .customLong("keyboard-type"),
                help: ArgumentHelp("The device's keyboard type: ansi, iso or jis (default iso). It matters only in layouts whose tables differ by type.",
                                   valueName: "type"),
                completion: .list(KeyboardLayout.KeyboardType.names)) var keyboardType: String?
        @Argument(help: "The text; put -- before text that begins with '-'. Or --text-file.") var text: String?
        @Option(help: ArgumentHelp("Physical Apple Watch only: the app whose text-input sheet to type into, or the sheet's own process, when the watch's foreground cannot be read.", valueName: "pid")) var pid: Int32?
        @Option(name: .customLong("text-file"), help: ArgumentHelp("Read the text from this file instead of the argument; - reads standard input. One trailing line ending is dropped. Keeps a password off the command line, and the text out of messages and read-backs.", valueName: "path")) var textFile: String?
        /// The explicit option wins over the environment; MCP passes no environment.
        func request(environment: [String: String]) throws -> CommandRequest {
            let fallback = environment[KeyboardLayout.environmentVariable].flatMap { $0.isEmpty ? nil : $0 } ?? KeyboardLayout.defaultName
            let resolved = try target.resolve(environment)
            return try .input(resolved, "type", [TextInput.resolve(text, file: textFile), layout ?? fallback] + typeOperand + pidOperand(resolved))
        }
        func request(_ target: Target) throws -> CommandRequest { try .input(target, "type", [TextInput.resolve(text, file: textFile), layout ?? KeyboardLayout.defaultName] + typeOperand + pidOperand(target)) }
        /// `--pid` goes to a physical Apple Watch only; a simulator is refused here.
        private func pidOperand(_ target: Target) throws -> [String] {
            guard let pid else { return [] }
            guard target.platform == .physical else { throw CommandFailure.usage(WatchTypingTarget.notAWatch) }
            guard pid > 0 else { throw CommandFailure.usage("type --pid takes one PID in 1...2147483647. No input sent.") }
            return [WatchTypingTarget.option, String(pid)]
        }
        /// The keyboard type, only when one is given: without it the operands are as they always were.
        private var typeOperand: [String] { keyboardType.map { [$0] } ?? [] }
    }

    struct DetectLayout: TargetedCommand {
        static let configuration = CommandConfiguration(commandName: "detect-layout", abstract: "Find out which hardware-keyboard layout the device applies to typed keys.",
            discussion: """
            Types a short probe into one named, settable text field and compares what arrives with what each \
            keyboard layout on this Mac would type under each keyboard type (ANSI, ISO, JIS). The probe is computed \
            from those tables: letter, digit and punctuation keys, with and without Shift, never Option, Return, \
            Tab, space or arrows, ending with no dead key pending. Steps: read the field (tree), set-value it to "x" \
            (the press guards apply), type, read it back, then delete what is there with backspaces; if it does not \
            read as before, the first value is set back with set-value. The receipt names the matching layouts (one, \
            several that the probe cannot tell apart, or none), the text that arrived and whether the restore was \
            confirmed. With the layout it reports the keyboard type: determined (the types listed type that layout \
            alike, and keyboardType is the one to pass), not-needed (the layout types the same under every type) or \
            undetermined (the matching types type that layout differently on keys the probe does not press). \
            typeOptions is what to pass to type: --layout, and --keyboard-type when it matters. Autocorrection, auto-capitalisation, smart punctuation and input methods change what \
            arrives: use a plain field with them off, such as the probe app's probe.text.field. A simulator's own \
            layout setting is reported alongside. The field is named by --id or --label, exactly, with --index among \
            several and --pid for another process: --with-value, --handle, --match and --trait are refused. Sends input; \
            changes no setting.
            """)
        @OptionGroup var target: TargetOptions
        @OptionGroup var common: CommonOptions
        @OptionGroup var selector: SelectorOptions
        func request(_ target: Target) throws -> CommandRequest {
            .detectLayout(try LayoutDetectionCommand(target, selector: selector))
        }
    }

    struct Paste: TargetedCommand {
        static let configuration = CommandConfiguration(commandName: "paste", abstract: "Paste Unicode text at the focused field (physical devices).",
            discussion: "Replaces the device clipboard with the text and does not restore it, then pastes once at the focused caret or selection. \(receiptCaveat)")
        @OptionGroup var target: TargetOptions
        @OptionGroup var common: CommonOptions
        @Argument(help: "1...65536 UTF-8 bytes without NUL.") var text: String
        // A simulator refuses paste with its own message (SimulatorInput).
        func request(_ target: Target) throws -> CommandRequest { try .input(target, "paste", [text]) }
    }

    struct Wake: TargetedCommand {
        static let configuration = CommandConfiguration(commandName: "wake", abstract: "Wake a physical device whose display is off.",
            discussion: "Presses the side button once, only if the display reads off twice, then Home once to leave the lock screen when no passcode is required. No press when the display is on or unknown; never enters a passcode.")
        @OptionGroup var target: TargetOptions
        @OptionGroup var common: CommonOptions
        @Flag(help: "Do not press Home to leave the lock screen.") var noDismiss = false
        func request(_ target: Target) throws -> CommandRequest {
            try .input(target, DirectPhysicalWake.operation, noDismiss ? [DirectPhysicalWake.noDismissFlag] : [])
        }
    }

    // MARK: Accessibility

    struct Tree: TargetedCommand {
        static let configuration = CommandConfiguration(commandName: "tree", abstract: "Read the accessibility tree of one application.",
            discussion: """
            Without --pid, on a phone or an iPad: the process at the display's centre (an alert, Control Centre or a \
            web page there included), except that a frontmost application that does not fill the display (an iPad's \
            window, an app on an iPhone Duo's inner display) is chosen over another process at the centre that it does \
            not show, when a hit test on the display reaches it; application.selection says centre-hit-test or frontmost. On an Apple TV and a simulator, the \
            frontmost application (on a simulator, else the process at the screen's centre).

            With --pid: that process, with no foreground selection or recheck. The display is read once and reported as \
            display, as without --pid. A physical display known to be off refuses the tree as without --pid (code \
            display-off), because an application on a dark device answers no tree; when the read fails or cannot tell \
            whether the display is awake, the tree is read all the same, without display, and displayUnavailable says why.

            A tree of more than --max-nodes nodes (default \(TreeBound.defaultNodes), at most \(TreeBound.maximumNodes)), or deeper \
            than \(TreeBound.maximumDepth) levels, is returned in part: the first nodes in the tree's own order (breadth first, so \
            every listed node's parent is listed), with truncated true and a truncation object (maxNodes, nodesKept, totalNodes, \
            depthLimited, valueLimited, note); each listed node that lost children says how many in childrenOmitted. A tree \
            of more values than one read decodes ends where that budget does, with valueLimited true; no --max-nodes reads \
            more of it. An element missing from a truncated tree may be in the part left out. Commands that look an element up (press, scroll, set-value, wait, fill, \
            slider, detect-layout, handoff --until) never do so in part of a tree: they read it whole, up to \
            \(TreeBound.maximumNodes) nodes, or refuse.

            A node's traits is Apple's UIAccessibilityTraits bit mask as a decimal string; traitNames lists the \
            names of the bits set that Apple's SDK declares publicly (button, link, image, selected, staticText, \
            adjustable, header, tabBar, toggleButton and the others). A set bit without a public name stays in \
            traits only. Absent when traits is.

            --compact gives the same tree in a smaller form: each node keeps only id, parentId, identifier, label, \
            value, traitNames (when not empty), frame as [x, y, width, height] rounded to 0.01 point, visible, \
            focused, handle and childrenOmitted, with one node per line, and the fixed descriptions and limitation \
            sentences are left out; the result says view: compact. It is still one JSON object, and the bound and \
            truncation marks are unchanged. It is only a view of what was read: commands that look an element up \
            read the whole tree as always.
            """)
        @OptionGroup var target: TargetOptions
        @OptionGroup var common: CommonOptions
        @Option(help: ArgumentHelp("Positive PID of the application to read.", valueName: "pid")) var pid: String?
        @Option(help: ArgumentHelp("At most this many nodes, 1...\(TreeBound.maximumNodes) (default \(TreeBound.defaultNodes)); a larger tree is returned in part and marked truncated.",
                                   valueName: "n")) var maxNodes: String?
        @Flag(name: .customLong("compact"), help: "Each node cut to id, parentId, identifier, label, value, traitNames, frame as [x, y, width, height], visible, focused, handle and childrenOmitted, one node per line; the tree's own facts (application, display, nodeCount, maxNodes, truncated, truncation, cleanup) kept. Still one JSON object.")
        var compact = false
        func request(_ target: Target) throws -> CommandRequest {
            let tree = try CommandRequest.input(target, "tree", (pid.map { [$0] } ?? []) + [TreeBound.option, maxNodes ?? String(TreeBound.defaultNodes)])
            return compact ? .compactTree(tree) : tree
        }
    }

    struct Hit: TargetedCommand {
        static let configuration = CommandConfiguration(commandName: "hit", abstract: "Say, read-only, what a tap at a point would reach.",
            discussion: """
            Makes the hit test press relies on at one point, in the current interface's normalized coordinates as tap \
            takes them (the interface display and its orientation, as touch reads them), and reports the element that \
            answers: label, identifier, value, frame, enabled, visible, handle and process (pid), with traits and \
            traitNames when the element is in the application's tree. inApplicationTree says whether it is in the tree \
            of the foreground application (or --pid's), and treeMatch how: same-object, or same-element (another object \
            with its frame and identifier, as a table row answers); answeredByApplicationProcess whether it is that \
            application's at all (a system overlay, the keyboard or a hosted web page is not). The hit test is the app's \
            own accessibility answer and can be wrong, as for press: what is drawn there is what a touch reaches. \
            Where no accessibility element is (an empty area, and on a phone the status bar or the home indicator's \
            strip) the device refuses the hit test with error 8: the result then has element null, hitRefused, and \
            container, the enclosing element a container hit test answers there and its process (null when that is \
            refused too), with exit 0. Any other refusal fails the command. \
            Sends no input: no lease, no quarantine, no handoff pause. Refused on an Apple TV, which has no pointer. On a \
            physical iPad, an application in a window whose place is not read is reported in applicationWindow, and no \
            frame is compared.
            """)
        @OptionGroup var target: TargetOptions
        @OptionGroup var common: CommonOptions
        @Argument(help: "Normalized x, 0...1.") var x: String
        @Argument(help: "Normalized y, 0...1.") var y: String
        @Option(help: ArgumentHelp("Positive PID of the application whose tree the answer is compared with (default: the foreground application).", valueName: "pid")) var pid: String?
        func request(_ target: Target) throws -> CommandRequest { try .input(target, HitTest.operation, [x, y] + (pid.map { [$0] } ?? [])) }
    }

    struct Back: TargetedCommand {
        static let configuration = CommandConfiguration(commandName: "back", abstract: "Go back: the accessibility escape action on what is on top.",
            discussion: """
            Sends the accessibility escape action, VoiceOver's two-finger scrub, to the element a container hit test \
            answers at the centre of the foreground application's screen (or of its window, when it is in one). The app \
            hands it up until something takes it: a navigation stack goes back a level, a sheet that can be dismissed is \
            dismissed, a popover closes. No coordinates, no words, no touch. \
            Refused before anything is sent when an alert is in front, because escape answers an alert with its cancel \
            button: press the button you mean instead. Refused when the centre belongs to another process (a system \
            alert, an overlay). A false answer fails the command: nothing there takes the escape (a root screen). A true \
            answer says something took it, not that the screen changed, so the tree is read again after a short pause: \
            screenChanged (a sheet that cannot be dismissed answers true and stays). \
            Takes the input lease. Refused on an Apple TV, whose way back is remote menu.
            """)
        @OptionGroup var target: TargetOptions
        @OptionGroup var common: CommonOptions
        @Option(help: ArgumentHelp("Positive PID of the application to send it to, with the rules press applies to --pid (default: the foreground application).", valueName: "pid")) var pid: String?
        func request(_ target: Target) throws -> CommandRequest { try .input(target, AccessibilityBack.operation, pid.map { [$0] } ?? []) }
    }

    struct Window: TargetedCommand {
        static let configuration = CommandConfiguration(commandName: "window", abstract: "Zoom, minimize, close or tile an iPad app's window by its own controls.",
            discussion: """
            For an application in a window smaller than the screen (an iPad in Windowed Apps or Stage Manager), presses \
            the window's own controls by accessibility: the pill at the window's top-left, then Zoom (the window fills \
            the screen), Minimize (the window is put away; its process keeps running and launch brings it back) or Close. \
            left, right, top and bottom tile the window to that half of the screen: Zoom is sent the accessibility \
            show-menu action, which opens the menu a held Zoom button opens, and the item at that place in its Move & \
            Resize row is pressed. The menu's items have no identifiers, so they are found by hit tests and chosen by \
            place, never by their words. With no other window on the screen, the Home Screen then shows beside the \
            window to choose the app for the other half. \
            fill, halves, thirds and quarters press the items of the same menu's Fill & Arrange row: fill makes the \
            window fill the screen, halves puts it at one side with another app beside it, and thirds and quarters \
            arrange the windows on the screen in three columns or four quarters (on a narrow screen they overlap, and \
            a window can end with its controls past the edge). slide-over presses the one wide item under the rows, \
            which puts the window into Slide Over or takes a Slide Over window out again; the result gives the \
            pressed item's label. \
            The controls are drawn by the system and are in no tree, so they are found by hit tests down the window's \
            top-left corner, and only an answer with exactly the control's identifier (window-controls:<bundle id>, \
            Zoom-button, Minimize-button, Close-button) is pressed, and for a menu item that one item: nothing else of the \
            system's is. \
            Refused before anything is sent when the application fills the screen and when no controls answer: an \
            application that hides the status bar or the home indicator shows none. A window whose place the tool \
            could not read (tree lists it with placed false) is refused too, except by zoom, which then looks for \
            the application's controls by hit tests, where its own elements put the window's corner and along the \
            top of the screen, and makes it full screen; they \
            answer only for the window in front, which launch brings there, and zoom alone takes the --pid of an \
            application whose window is not placed. A window so far past the screen's side edge that Zoom's menu \
            would be cut by it is refused for every menu item before anything is sent: zoom it first. The \
            effect is not read: read a tree afterwards. Takes the input lease. Refused on an Apple TV.
            """)
        @OptionGroup var target: TargetOptions
        @OptionGroup var common: CommonOptions
        @Argument(help: ArgumentHelp("The control to press.", valueName: WindowControl.buttonNames)) var button: String
        @Option(help: ArgumentHelp("Positive PID of the application whose window it is, with the rules press applies to --pid (default: the foreground application).", valueName: "pid")) var pid: String?
        func request(_ target: Target) throws -> CommandRequest { try .input(target, WindowControl.operation, [button] + (pid.map { [$0] } ?? [])) }
    }

    struct Press: TargetedCommand {
        static let configuration = CommandConfiguration(commandName: "press", abstract: "Press one element by identifier, label or value.",
            discussion: """
            Two fresh unique snapshots and live state, frame and hit checks precede one accessibility press. \
            --trait <name> (repeatable, all required) keeps only elements whose traitNames carry it, before --index \
            chooses among what is left: a button and a static text with the same label are told apart by --trait button. On a physical Apple TV a press goes first by the tool's own tunnel (once `manzanero pair` has paired the tool with it), then, for --id or --label, by Apple's Accessibility Inspector cursor (result route: inspector), which makes none of those checks; when neither can take it the press is refused, with both reasons, because Apple's tunnel is not used for an Apple TV's accessibility (it left the Mac's connection stale). A press by a later route says why an earlier one was passed over in ownTunnelUnavailable and inspectorUnavailable. \
            --tap-if-hidden sends a real tap at the centre of the element's frame instead of a press, for an element that \
            accessibility reports not visible, or whose centre its hit test answers with another element, while a fresh \
            screenshot shows it in front. Selection, enabled, frame and the centre on the display are checked as for press; \
            the visibility and the hit are read and reported, not relied on; an element both say a press can take is refused. \
            The tap lands on whatever is drawn there: on an element that is really covered, the covering view gets it. \
            Refused on an Apple TV and an Apple Watch; not as a batch step while a hold is down. \(receiptCaveat)
            """)
        @OptionGroup var target: TargetOptions
        @OptionGroup var common: CommonOptions
        @OptionGroup var selector: SelectorOptions
        @Flag(name: .customLong("tap-if-hidden"),
              help: "Tap the frame's centre instead of pressing, for an element accessibility reports hidden or covered that is drawn in front; skips the visibility and hit checks, so the tap goes to whatever is really there.")
        var tapIfHidden = false
        func request(_ target: Target) throws -> CommandRequest {
            if tapIfHidden { return .tapIfHidden(try TapIfHiddenCommand(target, selector: selector)) }
            return try .input(target, selector.operation("press"), selector.operands + selector.trailingOperands)
        }
    }

    struct Scroll: TargetedCommand {
        static let configuration = CommandConfiguration(commandName: "scroll", abstract: "Scroll one element into view by identifier, label or value.",
            discussion: "The element must already be in the snapshot, unless --search is given: a list that loads its rows as it moves holds only the rows near the screen. --search moves down one step at a time, or the way --toward names, reading the tree after each, until the element appears, the list stops moving or the steps run out; it does not move the list back. Visibility is observed afterward and reported separately.")
        @OptionGroup var target: TargetOptions
        @OptionGroup var common: CommonOptions
        @OptionGroup var selector: SelectorOptions
        @Option(help: ArgumentHelp("Look forward for an element not yet in the tree, at most this many steps (1...200).", valueName: "steps")) var search: String?
        @Option(help: ArgumentHelp("The way --search moves: down (the default), up, left or right.", valueName: "direction")) var toward: String?
        func request(_ target: Target) throws -> CommandRequest {
            guard toward == nil || search != nil else {
                throw CommandFailure.usage("\(DirectAccessibilityAction.towardOption) belongs to scroll \(DirectAccessibilityAction.searchOption).")
            }
            return try .input(target, selector.operation("scroll"), selector.operands + selector.trailingOperands
                       + (search.map { [DirectAccessibilityAction.searchOption, $0] } ?? [])
                       + (toward.map { [DirectAccessibilityAction.towardOption, $0] } ?? []))
        }
    }

    struct Wait: TargetedCommand {
        static let configuration = CommandConfiguration(commandName: "wait", abstract: "Wait, read-only, until an element meets a condition.",
            discussion: "visible (default) needs exactly one visible match; gone means no match or none visible; value needs --value; focused needs the element to have focus; present needs exactly one match whatever accessibility says of its visibility, for content it misreports as not visible. Exits 0 when met and 124 on timeout, with JSON on stdout either way; a timeout's timeoutDetail says how many elements matched and why none met the condition. Sends no input.")
        @OptionGroup var target: TargetOptions
        @OptionGroup var common: CommonOptions
        @OptionGroup var selector: SelectorOptions
        @Option(help: ArgumentHelp("visible, gone, enabled, disabled, value, focused or present.", valueName: "condition"),
                completion: .list(AccessibilityWait.conditionNames)) var until: String?
        @Option(parsing: .unconditional, help: ArgumentHelp("Exact expected value, for --until value.", valueName: "text")) var value: String?
        @Option(help: ArgumentHelp("Seconds, 0...600 (default 10).", valueName: "seconds")) var timeout: String?
        @Option(help: ArgumentHelp("Seconds between polls, 0.25...5 (default 0.5).", valueName: "seconds")) var interval: String?
        /// AccessibilityWait reads the options after the selector, by name.
        func request(_ target: Target) throws -> CommandRequest {
            try .input(target, selector.operation("wait"), selector.operands + selector.trailingOperands
                + [("--until", until), ("--value", value), ("--timeout", timeout), ("--interval", interval)]
                    .flatMap { name, value in value.map { [name, $0] } ?? [] })
        }
    }

    struct SetValue: TargetedCommand {
        static let configuration = CommandConfiguration(commandName: "set-value", abstract: "Replace an element's whole value with Unicode text.",
            discussion: "Selection and guards are those of press; the element must report its value settable. No keyboard or clipboard is used; the value is read back once.")
        @OptionGroup var target: TargetOptions
        @OptionGroup var common: CommonOptions
        @OptionGroup var selector: SelectorOptions
        @Argument(help: "The new value, 1...65536 UTF-8 bytes without NUL. Or --text-file.") var text: String?
        @Option(name: .customLong("text-file"), help: ArgumentHelp("Read the text from this file instead of the argument; - reads standard input. One trailing line ending is dropped. Keeps a password off the command line, and the text out of messages and read-backs.", valueName: "path")) var textFile: String?
        func request(_ target: Target) throws -> CommandRequest {
            try .input(target, selector.operation("set-value"), selector.operands + [TextInput.resolve(text, file: textFile)] + selector.trailingOperands)
        }
    }

    struct Fill: TargetedCommand {
        static let configuration = CommandConfiguration(commandName: FillCommand.operation, abstract: "Press a text field, empty it, enter text and read it back.",
            discussion: """
            By default one set-value replaces the element's whole value (any Unicode text, no keyboard, the press \
            guards) and reads it back; an element that does not report its value settable is refused with nothing \
            sent. --keys goes by the keyboard instead, for a field that ignores set-value (a web input) or acts only \
            on real key events: press the element, Command-A to select all, type the text in --layout (default us) \
            and --keyboard-type (default iso), then read the element back from a fresh tree by its handle; the text must be one the layout types. \
            Neither route falls back to the other. The receipt says the route, each step's receipt and the read-back: \
            status filled (exit 0), mismatch (exit 1; the field reads otherwise, as a web input does after set-value) \
            or unconfirmed (exit 1; not read). A secure field reads back as one bullet per character, compared by \
            length only. Each step takes the device as it would alone, so another process can act between them. \
            Refused on an Apple Watch. Works as a batch step. \(receiptCaveat)
            """)
        @OptionGroup var target: TargetOptions
        @OptionGroup var common: CommonOptions
        @OptionGroup var selector: SelectorOptions
        @Flag(help: "Press, select all and type, instead of set-value.") var keys = false
        @Option(help: ArgumentHelp("With --keys: the device's keyboard layout (default us; see keyboard-layouts).", valueName: "name")) var layout: String?
        @Option(name: .customLong("keyboard-type"),
                help: ArgumentHelp("With --keys: the device's keyboard type, ansi, iso or jis (default iso); see type.", valueName: "type"),
                completion: .list(KeyboardLayout.KeyboardType.names)) var keyboardType: String?
        @Argument(help: "The text, 1...65536 UTF-8 bytes without NUL (1...512 characters with --keys); put -- before text that begins with '-'. Or --text-file.") var text: String?
        @Option(name: .customLong("text-file"), help: ArgumentHelp("Read the text from this file instead of the argument; - reads standard input. One trailing line ending is dropped. Keeps a password off the command line, and the text out of messages and read-backs.", valueName: "path")) var textFile: String?
        func request(_ target: Target) throws -> CommandRequest {
            .fill(try FillCommand(target, selector: selector, text: TextInput.resolve(text, file: textFile), keys: keys, layout: layout, keyboardType: keyboardType))
        }
    }

    struct Slider: TargetedCommand {
        static let configuration = CommandConfiguration(commandName: SliderCommand.operation, abstract: "Drag a slider to a percentage and read the value back.",
            discussion: """
            Reads a tree: the element must match once (or by --index or --handle), carry the adjustable trait, be \
            wider than tall and report its value as a percentage, as system sliders do. Drags the thumb from the \
            point the current value puts it at to the target's point, both computed from the element's frame, then \
            reads the value again and corrects at most twice by how far the last drag moved it. The receipt gives \
            the requested, start and observed percentages and each drag; status reached or already-there (exit 0), \
            not-reached (a stepped slider may have no step within --tolerance) or not-moved (the drag did not catch \
            the thumb), exit 1. The percentage compared with --tolerance is the element's own accessibility value, \
            as precise as the element gives it; an app may round it to a whole percentage, so the app's own value \
            can sit up to half a point beyond the tolerance. Accessibility set-value is not used: system sliders \
            acknowledged it without changing their value. A slider whose ends are drawn inset (with images at its ends) is reached by the corrections. \
            Not as a batch step while a hold is down. \(receiptCaveat)
            """)
        @OptionGroup var target: TargetOptions
        @OptionGroup var common: CommonOptions
        @OptionGroup var selector: SelectorOptions
        @Option(help: ArgumentHelp("How close counts as there, in percentage points, 0.5...50 (default \(SliderCommand.defaultTolerance)).", valueName: "points")) var tolerance: String?
        @Argument(help: "The target, 0...100, with or without %.") var percent: String
        func request(_ target: Target) throws -> CommandRequest {
            .slider(try SliderCommand(target, selector: selector, percent: percent, tolerance: tolerance))
        }
    }

    // MARK: Screen

    struct Screenshot: TargetedCommand {
        static let configuration = CommandConfiguration(commandName: "screenshot", abstract: "Save a PNG screenshot.",
            discussion: "A simulator with several displays (iPhone Duo) captures its primary display unless --display names another.")
        @OptionGroup var target: TargetOptions
        @OptionGroup var common: CommonOptions
        @Argument(help: "Output path ending in .png.", completion: .file(extensions: ["png"])) var output: String
        @Option(help: ArgumentHelp("Simulator display: name, device name or screen ID (see displays).", valueName: "display")) var display: String?
        func request(_ target: Target) throws -> CommandRequest {
            if target.platform == .simulator { return .simulatorDisplay(try .screenshot(target, output: output, display: display)) }
            _ = try SimulatorDisplays.validated(display, physical: true, operation: "screenshot")
            return .tool(try DeviceOperation(target, "screenshot", [output]))
        }
    }

    struct Fold: TargetedCommand {
        static let configuration = CommandConfiguration(commandName: "fold", abstract: "Close a foldable simulator (iPhone Duo) to the outer display.",
            discussion: "Sets the hinge to 0 degrees with the event Device Hub's hinge control sends, then reads the display information until the outer (primary) display is awake and the inner one is off, for at most 20 s. The receipt names the active display and whether that was observed. Refused on simulators without two integrated displays and on physical devices.")
        @OptionGroup var target: TargetOptions
        @OptionGroup var common: CommonOptions
        func request(_ target: Target) throws -> CommandRequest { try SimulatorHinge.request(target, "fold") }
    }

    struct Unfold: TargetedCommand {
        static let configuration = CommandConfiguration(commandName: "unfold", abstract: "Open a foldable simulator (iPhone Duo) to the inner display.",
            discussion: "Sets the hinge to 180 degrees, then reads the display information until the inner display is awake and the outer one is off, for at most 20 s. Unfolded, the interface is on the inner display in landscape. The receipt names the active display and whether that was observed.")
        @OptionGroup var target: TargetOptions
        @OptionGroup var common: CommonOptions
        func request(_ target: Target) throws -> CommandRequest { try SimulatorHinge.request(target, "unfold") }
    }

    struct Hinge: TargetedCommand {
        static let configuration = CommandConfiguration(commandName: "hinge", abstract: "Read or set a foldable simulator's hinge angle (iPhone Duo).",
            discussion: "Without an angle, reads one sample of the hinge angle (CoreDevice's hinge-angle stream, closed after the first sample) with the active display; sends no input. With an angle, 0 is closed and 180 fully open; the simulator animates to it. Whether an intermediate angle swaps the display depends on how the hinge got there (0 to 110 in one step unfolded, the same in small steps did not), so the receipt only reports the display awake right after sending. Use fold or unfold for a confirmed display.")
        @OptionGroup var target: TargetOptions
        @OptionGroup var common: CommonOptions
        @Argument(help: ArgumentHelp("Angle in degrees, 0...180; omit it to read the angle.", valueName: "degrees")) var degrees: String?
        func request(_ target: Target) throws -> CommandRequest {
            guard let degrees else { return try SimulatorHinge.request(target, SimulatorHinge.angleOperation) }
            return try SimulatorHinge.request(target, "hinge", [degrees])
        }
    }

    struct Displays: TargetedCommand {
        static let configuration = CommandConfiguration(commandName: "displays", abstract: "List a simulator's displays (simulators).",
            discussion: "Name, screen ID, size, backlight and active state, and which display is primary, read from the simulator's display information; and the touchscreens its Universal HID service lists (product, service ID, the display their name points to), where a touch sent as reports goes. Sends no input.")
        @OptionGroup var target: TargetOptions
        @OptionGroup var common: CommonOptions
        func request(_ target: Target) throws -> CommandRequest { .simulatorDisplay(try .list(target)) }
    }

    struct Screen: TargetedCommand {
        static let configuration = CommandConfiguration(commandName: "screen", abstract: "Capture the screen and describe it through accessibility or OCR.",
            discussion: "auto prefers a useful accessibility tree, then Vision OCR, and reports image-only when both fail.")
        @OptionGroup var target: TargetOptions
        @OptionGroup var common: CommonOptions
        @Argument(help: "auto (default), tree or ocr.", completion: .list(["auto", "tree", "ocr"])) var mode: String?
        @Option(help: ArgumentHelp("Simulator display: name, device name or screen ID (see displays); the tree follows only the display the interface is on.", valueName: "display")) var display: String?
        @Flag(name: .customLong("compact"), help: "Give the hierarchy in tree --compact's form, one node per line.") var compact = false
        func request(_ target: Target) throws -> CommandRequest {
            var screen = try ScreenCommand(platform: target.platform.rawValue, device: target.identifier, mode: mode)
            screen.display = try SimulatorDisplays.validated(display, physical: target.platform == .physical, operation: "screen")
            screen.compact = compact
            return .screen(screen)
        }
    }

    struct Record: TargetedCommand {
        static let configuration = CommandConfiguration(commandName: "record", abstract: "Record the screen to a new MP4 file.",
            discussion: """
            The destination must not exist and its parent directory must. --backend coredevice records a physical device in process. \
            Without seconds the recording is open-ended: it runs until SIGINT or SIGTERM, which stop it and keep the movie (exit 0, \
            stopCause interrupted), or ends by itself after \(Int(RecordingCommand.openLimitSeconds)) s (stopCause limit). The open \
            form is a simulator's and --backend coredevice's (devicectl's recorder takes a fixed duration), and is not a batch step. \
            On a simulator or with --backend coredevice, a recording with seconds that is interrupted keeps the movie \
            captured so far and exits 130 or 143.
            """)
        @OptionGroup var target: TargetOptions
        @OptionGroup var common: CommonOptions
        @Argument(help: "New output path ending in .mp4.", completion: .file(extensions: ["mp4"])) var output: String
        @Argument(help: "Duration, 1...300 seconds; leave it out to record until SIGINT or SIGTERM (at most \(Int(RecordingCommand.openLimitSeconds)) s).") var seconds: String?
        @Argument(help: "h264 (default) or hevc.", completion: .list(["h264", "hevc"])) var codec: String?
        @Option(help: ArgumentHelp("Physical recording backend: devicectl (default) or coredevice.", valueName: "backend"),
                completion: .list(["devicectl", "coredevice"])) var backend: String?
        @Option(help: ArgumentHelp("Simulator display: name, device name or screen ID (see displays).", valueName: "display")) var display: String?
        @Flag(help: "Physical, with --backend coredevice: record the device's sound too. It captures what the device plays and plays nothing; some apps mute their player while the screen is captured.") var audio = false
        func request(_ target: Target) throws -> CommandRequest {
            var recording = try RecordingCommand(physical: target.platform == .physical, device: target.identifier, output: output,
                                                 seconds: seconds, codec: codec, backend: backend).withAudio(audio)
            recording.display = try SimulatorDisplays.validated(display, physical: target.platform == .physical, operation: "record")
            return .record(recording)
        }
    }

    struct Frames: TargetedCommand {
        static let configuration = CommandConfiguration(commandName: "frames", abstract: "Save live screen frames as numbered JPEG files (physical devices).",
            discussion: """
            Opens one in-process video stream (as record --backend coredevice does) and saves frames as \
            frame-0001.jpg, frame-0002.jpg, … with an index, \(FramesCommand.indexName): file, time offset from the first \
            frame, pixel size and bytes of each. Repeated screenshots without a devicectl run per image. Stops at --count \
            frames (default \(FramesCommand.defaultCount); at most \(FramesCommand.maximumCount)), after --seconds from the \
            first frame, or when \(FramesCommand.byteLimit / (1024 * 1024)) MiB have been written, whichever comes first. \
            --interval saves the first frame that arrives at or after each multiple of that many milliseconds from \
            the first frame, so a late frame does not delay the rest; saved frames are never closer than \
            \(FramesCommand.minimumSpacingMilliseconds) ms. A phone's still screen still delivers frames; an Apple TV's \
            stops sending pictures after about five seconds until something moves. The directory is created if missing \
            (its parent must exist); a non-empty one is refused unless --overwrite. The first frame must arrive within \
            \(FramesCommand.firstFrameBudgetSeconds) s. A stream lost after the first frame is restarted, at most three \
            times, as a recording's is; the index's recovery object lists restarts and gaps, and a run whose pictures \
            stop with no restart left ends with stopReason stream-stalled. SIGINT or SIGTERM stops the stream, keeps \
            the frames saved so far and writes the index. Frames are turned into the interface's orientation, as a screenshot is. Simulators: \
            use screenshot.

            --stdout writes the pictures to standard output instead, for a viewer or a pipe, and no file: each saved \
            frame's JPEG bytes, one after another with nothing between them (\(FramesCommand.streamFormat), which \
            ffmpeg reads with -f mjpeg -i - or -f image2pipe -i -). Standard output carries nothing else; the receipt \
            (the same fields, with each frame's streamOffset and bytes instead of a file) goes to standard error at \
            the end, and so do messages. Standard output must not be a terminal. A reader that closes the pipe ends \
            the run with stopReason output-closed, and the stream is stopped as usual. Not as a batch step, and not \
            over MCP, whose standard output is the protocol.
            """)
        @OptionGroup var target: TargetOptions
        @OptionGroup var common: CommonOptions
        @Argument(help: "Directory for the frames and the index (not with --stdout).", completion: .directory) var directory: String?
        @Flag(help: "Write the JPEG pictures, concatenated, to standard output, and the receipt to standard error.") var stdout = false
        @Option(help: ArgumentHelp("Frames to save, 1...\(FramesCommand.maximumCount) (default \(FramesCommand.defaultCount), or \(FramesCommand.maximumCount) with --seconds alone).", valueName: "n")) var count: String?
        @Option(help: ArgumentHelp("Stop this long after the first frame, 0.5...300 seconds.", valueName: "seconds")) var seconds: String?
        @Option(help: ArgumentHelp("Save one frame per this many milliseconds, 0...60000 (default 0: every frame, at most 30 per second).", valueName: "ms")) var interval: String?
        @Flag(help: "Write into a non-empty directory, replacing same-named frames and the index.") var overwrite = false
        func request(_ target: Target) throws -> CommandRequest {
            guard target.platform == .physical else {
                throw CommandFailure.unsupported("frames reads a physical device's video stream; for a simulator use screenshot. No device was contacted.")
            }
            return .frames(try FramesCommand(device: target.identifier, directory: directory, count: count, seconds: seconds,
                                             interval: interval, overwrite: overwrite, standardOutput: stdout))
        }
    }

    // MARK: Apps and files

    struct Apps: TargetedCommand {
        static let configuration = CommandConfiguration(commandName: "apps", abstract: "List installed apps.")
        @OptionGroup var target: TargetOptions
        @OptionGroup var common: CommonOptions
        func request(_ target: Target) throws -> CommandRequest { .tool(try DeviceOperation(target, "apps")) }
    }

    struct Launch: TargetedCommand {
        static let configuration = CommandConfiguration(commandName: "launch", abstract: "Launch an app.",
            discussion: """
            Arguments after -- are passed to the app, for example `launch <bundle-id> --device <UDID> -- -ProbeList YES`. \
            --language and --locale become the app's -AppleLanguages and -AppleLocale arguments, ahead of those; \
            they change that launch only, not the device's settings. --env sets a variable in the app's environment \
            (devicectl --environment-variables on a device, a SIMCTL_CHILD_ variable on a simulator). \
            Without --relaunch, an app that is already running is brought to the front and may ignore the new arguments.

            Apple's tool returns once the app has started, before it is in front, so a tree read at once can be \
            another app's, or refused because the foreground changed while it was read; the receipt says so in a \
            note. --wait-front then looks, read-only, until the foreground application is the launched process \
            (selected as a tree without --pid selects it), at most --wait-front-seconds (default \
            \(Int(LaunchFront.defaultSeconds)), 1...\(Int(LaunchFront.secondsRange.upperBound))). The receipt says \
            whether it was in front (front.inFront) and after how long; status timed-out exits \
            \(LaunchFront.timeoutExitCode) as wait does, and front-unknown (no look could be made, such as on an \
            Apple TV the tool is not paired with) exits 1; the app is launched either way. No lease, no input.
            """)
        @OptionGroup var target: TargetOptions
        @OptionGroup var common: CommonOptions
        @Argument(help: "Bundle identifier.") var bundleID: String
        @Option(help: ArgumentHelp("An environment variable for the app; repeatable.", valueName: "name=value")) var env: [String] = []
        @Option(help: ArgumentHelp("The app's language for this launch, such as es or pt-BR.", valueName: "code")) var language: String?
        @Option(help: ArgumentHelp("The app's locale for this launch, such as es_ES.", valueName: "identifier")) var locale: String?
        @Flag(help: "End a running copy of the app first.") var relaunch = false
        @Flag(help: "After the launch, wait until the app is the foreground application (read-only).") var waitFront = false
        @Option(help: ArgumentHelp("With --wait-front: the longest wait, 1...60 seconds (default 10).", valueName: "seconds")) var waitFrontSeconds: String?
        @Argument(parsing: .postTerminator, help: ArgumentHelp("Arguments for the app, after --.", valueName: "app-argument")) var appArguments: [String] = []
        func request(_ target: Target) throws -> CommandRequest {
            guard waitFront || waitFrontSeconds == nil else {
                throw CommandFailure.usage("\(LaunchFront.secondsOption) needs \(LaunchFront.flag). Nothing was launched.")
            }
            return .tool(try DeviceOperation(target, launch: bundleID, options: LaunchOptions(arguments: appArguments, environment: env,
                                                                                                language: language, locale: locale, relaunch: relaunch),
                                             waitFront: waitFront ? LaunchFront(seconds: waitFrontSeconds) : nil))
        }
    }

    struct Terminate: TargetedCommand {
        static let configuration = CommandConfiguration(commandName: "terminate", abstract: "Terminate an app.",
            discussion: """
            Takes a bundle identifier, or on a device also a PID (see processes). On a device a bundle is resolved \
            first, from the app and process lists, to the one running process whose executable is in the app's \
            folder; when none or several run, nothing is terminated. \(SimctlReceipt.help)
            """)
        @OptionGroup var target: TargetOptions
        @OptionGroup var common: CommonOptions
        @Argument(help: ArgumentHelp("Bundle identifier, or a PID on a device.", valueName: "bundle-id-or-pid")) var app: String
        func request(_ target: Target) throws -> CommandRequest { .tool(try DeviceOperation(target, "terminate", [app])) }
    }

    struct Install: TargetedCommand {
        static let configuration = CommandConfiguration(commandName: "install", abstract: "Install an app bundle.",
                                                        discussion: SimctlReceipt.help)
        @OptionGroup var target: TargetOptions
        @OptionGroup var common: CommonOptions
        @Argument(help: "Path of the .app.", completion: .directory) var appPath: String
        func request(_ target: Target) throws -> CommandRequest { .tool(try DeviceOperation(target, "install", [appPath])) }
    }

    struct Uninstall: TargetedCommand {
        static let configuration = CommandConfiguration(commandName: "uninstall", abstract: "Uninstall an app and delete its data.",
                                                        discussion: SimctlReceipt.help)
        @OptionGroup var target: TargetOptions
        @OptionGroup var common: CommonOptions
        @Argument(help: "Bundle identifier.") var bundleID: String
        func request(_ target: Target) throws -> CommandRequest { .tool(try DeviceOperation(target, "uninstall", [bundleID])) }
    }

    struct OpenURL: TargetedCommand {
        static let configuration = CommandConfiguration(commandName: "open-url", abstract: "Open a URL.",
                                                        discussion: SimctlReceipt.help)
        @OptionGroup var target: TargetOptions
        @OptionGroup var common: CommonOptions
        @Argument(help: "An absolute URL with a scheme.") var url: String
        func request(_ target: Target) throws -> CommandRequest { .tool(try DeviceOperation(target, "open-url", [url])) }
    }

    // MARK: Settings

    static let settingsCaveat = "Through devicectl, on a device or a booted simulator. On a device it changes the owner's device: ask first."

    struct Rotate: TargetedCommand {
        static let configuration = CommandConfiguration(commandName: "rotate", abstract: "Turn the interface to an orientation.",
            discussion: "\(settingsCaveat) An app that supports only some orientations stays as it is; read the tree afterwards (its screen orientation says where the interface went).")
        @OptionGroup var target: TargetOptions
        @OptionGroup var common: CommonOptions
        @Argument(help: ArgumentHelp("portrait, portrait-upside-down, landscape-left or landscape-right.", valueName: "orientation"),
                  completion: .list(DeviceSettings.orientations.map(\.name))) var orientation: String
        func request(_ target: Target) throws -> CommandRequest { .tool(try DeviceOperation(target, "rotate", [orientation])) }
    }

    struct Settings: TargetedCommand {
        static let configuration = CommandConfiguration(commandName: "settings", abstract: "Read, or set, appearance, text size, contrast, reduced motion, VoiceOver, StandBy, biometric enrolment or the hardware keyboard.",
            discussion: """
            Without options it reads the current values (devicectl device info appearance: userInterfaceStyle, textSize, increaseContrast, reduceMotion and others), read-only, so a change can be put back as it was. With options it changes them: \(settingsCaveat) An accessibility text size also turns Larger Accessibility Sizes on.

            --hardware-keyboard is not devicectl. While it is on, iOS counts a hardware keyboard as attached and shows no software keyboard: a focused field keeps its focus and takes type, set-value and fill, and an app lays itself out as if no keyboard were on screen, so a check of keyboard avoidance sees other behaviour. Settings shows a Hardware Keyboard page meanwhile; its keyboard type and layouts are the device's own settings and this command does not touch them. On a booted simulator on and off are CoreSimulator's own call, and the state lasts until switched off or a shutdown. On a physical iPhone or iPad it lasts only while something holds it: the device's Universal HID service creates a keyboard service of the tool's own, and the state ends when that connection closes. So on a device take one of two forms: --hardware-keyboard on --hardware-keyboard-seconds <n> holds it in the foreground until the time is up or SIGINT or SIGTERM (exit 130 or 143, released first), and settings --hardware-keyboard on and off as steps of a batch hold it while the steps between run (also let go at the end of the batch, a failed step or a cancellation). A bare on or off on a device is refused before it is contacted. The timed form and the batch pair work on a simulator too, switching its setting off again at the end. No key is sent through the service and it takes no input lease, so type and press go on meanwhile, from other processes too; an Apple TV and an Apple Watch are refused.
            """)
        @OptionGroup var target: TargetOptions
        @OptionGroup var common: CommonOptions
        @Option(help: ArgumentHelp("light or dark.", valueName: "style")) var appearance: String?
        @Option(help: ArgumentHelp("extra-small … extra-extra-extra-large, or accessibility-medium … accessibility-extra-extra-extra-large.", valueName: "size"),
                completion: .list(DeviceSettings.textSizes)) var textSize: String?
        @Option(help: ArgumentHelp("on or off.", valueName: "state")) var increaseContrast: String?
        @Option(help: ArgumentHelp("on or off.", valueName: "state")) var reduceMotion: String?
        @Option(help: ArgumentHelp("on or off; alone, in a call of its own. VoiceOver changes how every touch is taken, so turn it off again.", valueName: "state")) var voiceover: String?
        @Option(help: ArgumentHelp("show or hide; alone, in a call of its own. StandBy shows only from the lock screen.", valueName: "state")) var standby: String?
        @Option(help: ArgumentHelp("With --standby show: keep StandBy up this long, 1...600 seconds, and wait for it.", valueName: "seconds")) var standbySeconds: String?
        @Option(help: ArgumentHelp("on or off enrols or removes Face ID (Touch ID) biometrics, so an app's biometric prompt can appear; state reads the enrolment, read-only; match or nomatch answers the prompt on a simulator's screen with a matching or a non-matching face (simulators only). Alone, in a call of its own.", valueName: "state"),
                completion: .list(["on", "off", "state", "match", "nomatch"])) var biometrics: String?
        @Option(help: ArgumentHelp("on or off: iOS counts a hardware keyboard as attached, so it shows no software keyboard and an app lays itself out as if none were on screen; type, set-value and fill still enter text. On a simulator it stays until switched off or a shutdown and cannot be read back; on a device it lasts only while held, with --hardware-keyboard-seconds or as a pair of batch steps (see below). Alone, in a call of its own.", valueName: "state"),
                completion: .list(SimulatorHardwareKeyboard.states)) var hardwareKeyboard: String?
        @Option(help: ArgumentHelp("With --hardware-keyboard on: hold it this long, 1...600 seconds, in the foreground, and switch it off at the end or on SIGINT or SIGTERM.", valueName: "seconds")) var hardwareKeyboardSeconds: String?
        func request(_ target: Target) throws -> CommandRequest {
            let own = [("--voiceover", voiceover), ("--standby", standby), ("--standby-seconds", standbySeconds), ("--biometrics", biometrics)]
                .flatMap { name, value in value.map { [name, $0] } ?? [] }
            let appearancePairs = [("--appearance", appearance), ("--text-size", textSize), ("--increase-contrast", increaseContrast), ("--reduce-motion", reduceMotion)]
                .flatMap { name, value in value.map { [name, $0] } ?? [] }
            if let hardwareKeyboard {
                guard own.isEmpty, appearancePairs.isEmpty else { throw CommandFailure.usage(SimulatorHardwareKeyboard.usage) }
                return try HardwareKeyboardCommand.request(target, hardwareKeyboard, seconds: hardwareKeyboardSeconds)
            }
            guard hardwareKeyboardSeconds == nil else { throw CommandFailure.usage(HardwareKeyboardCommand.secondsUsage) }
            if !own.isEmpty, !appearancePairs.isEmpty {
                throw CommandFailure.usage("settings takes --voiceover, --standby or --biometrics alone, in a call of its own: each is a devicectl subcommand of its own.")
            }
            if biometrics == "state" {
                guard own.count == 2 else {
                    throw CommandFailure.usage("settings --biometrics state reads the enrolment alone, in a call of its own.")
                }
                return .tool(try DeviceOperation(target, DeviceSettings.biometricsReadOperation))
            }
            if let outcome = biometrics, ["match", "nomatch"].contains(outcome) {
                guard own.count == 2 else {
                    throw CommandFailure.usage("settings --biometrics \(outcome) answers the prompt alone, in a call of its own.")
                }
                guard target.platform == .simulator else {
                    throw CommandFailure.unsupported("settings --biometrics \(outcome) is for a simulator: a device's sensor takes only a real face or finger. No device was contacted.")
                }
                return .tool(try DeviceOperation(target, DeviceSettings.biometricsSendOperation, [outcome]))
            }
            let pairs = own + appearancePairs
            return .tool(try DeviceOperation(target, pairs.isEmpty ? DeviceSettings.readOperation : "settings", pairs))
        }
    }

    struct Location: TargetedCommand {
        static let configuration = CommandConfiguration(commandName: "location", abstract: "Simulate a location, or clear it.",
            discussion: "\(settingsCaveat) A southern or western coordinate begins with '-': put it after --, as in `location --simulator <UUID> -- -33.8688,151.2093`.")
        @OptionGroup var target: TargetOptions
        @OptionGroup var common: CommonOptions
        @Argument(help: ArgumentHelp("Latitude and longitude in decimal degrees, joined by a comma.", valueName: "latitude,longitude")) var coordinate: String?
        @Flag(help: "Stop simulating a location.") var clear = false
        func request(_ target: Target) throws -> CommandRequest {
            switch (coordinate, clear) {
            case (nil, true): return .tool(try DeviceOperation(target, "location", [DeviceSettings.clear]))
            case (let coordinate?, false):
                let parts = coordinate.split(separator: ",", omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) }
                guard parts.count == 2 else { throw CommandFailure.usage("location takes <latitude>,<longitude>, or --clear.") }
                return .tool(try DeviceOperation(target, "location", parts))
            default: throw CommandFailure.usage("location takes <latitude>,<longitude> or --clear, not both.")
            }
        }
    }

    struct StatusBar: TargetedCommand {
        static let configuration = CommandConfiguration(commandName: "status-bar", abstract: "Override what the status bar shows, or clear the overrides.",
            discussion: "\(settingsCaveat) Give at least one option, or --clear.")
        @OptionGroup var target: TargetOptions
        @OptionGroup var common: CommonOptions
        @Option(help: ArgumentHelp("The time to show, such as 9:41.", valueName: "text")) var time: String?
        @Option(help: ArgumentHelp("0...100.", valueName: "percent")) var batteryLevel: String?
        @Option(help: ArgumentHelp("draining, charging or charged.", valueName: "state")) var batteryState: String?
        @Option(help: ArgumentHelp("Wi-Fi bars, 1...3.", valueName: "bars")) var wifiBars: String?
        @Option(help: ArgumentHelp("Cellular bars, 1...5.", valueName: "bars")) var cellularBars: String?
        @Option(help: ArgumentHelp("hide, wifi, hotspot, 1x, GPRS, Edge, UMTS, 4G, LTE, LTEA, LTEPlus, 5G, 5GPlus, 5GUWB or 5GUC.", valueName: "type")) var dataNetwork: String?
        @Flag(help: "Remove every override.") var clear = false
        func request(_ target: Target) throws -> CommandRequest {
            let pairs = [("--time", time), ("--battery-level", batteryLevel), ("--battery-state", batteryState),
                         ("--wifi-bars", wifiBars), ("--cellular-bars", cellularBars), ("--data-network", dataNetwork)]
                .flatMap { name, value in value.map { [name, $0] } ?? [] }
            guard !(clear && !pairs.isEmpty) else { throw CommandFailure.usage("status-bar takes overrides or --clear, not both.") }
            return .tool(try DeviceOperation(target, "status-bar", clear ? [DeviceSettings.clear] : pairs))
        }
    }

    struct Clipboard: TargetedCommand {
        static let configuration = CommandConfiguration(commandName: "clipboard", abstract: "Read the text on the clipboard, or put text on it.",
            discussion: """
            Through devicectl, on a device or a booted simulator. Without options it reads, read-only: the first item's \
            text (at most \(DeviceSettings.clipboardLimit) bytes), its type and size, or empty: true. With --set <text> or \
            --text-file <path> it writes: the text (1...\(ClipboardWriteCommand.maximumBytes) UTF-8 bytes without NUL) \
            replaces the clipboard's items as plain text, through devicectl device pasteboard copy, which reads it from \
            standard input. The receipt gives the text's bytes and characters, never the text; read it back with clipboard. \
            Nothing is pasted: on a simulator a paste is then the app's own (its edit menu, or Command+V where it reaches the app).
            """)
        @OptionGroup var target: TargetOptions
        @OptionGroup var common: CommonOptions
        @Option(name: .customLong("set"), help: ArgumentHelp("Put this text on the clipboard; write --set=<text> for text that begins with '-'. Or --text-file.", valueName: "text")) var set: String?
        @Option(name: .customLong("text-file"), help: ArgumentHelp("Put the text of this file on the clipboard instead; - reads standard input. One trailing line ending is dropped. Keeps the text off the command line.", valueName: "path")) var textFile: String?
        func request(_ target: Target) throws -> CommandRequest {
            if set == nil, textFile == nil { return .tool(try DeviceOperation(target, "clipboard")) }
            return .clipboardWrite(try ClipboardWriteCommand(target, text: TextInput.resolve(set, file: textFile)))
        }
    }

    struct Files: ParsableCommand {
        static let configuration = CommandConfiguration(commandName: "files", abstract: "List or copy files in an app's data container (physical devices).",
            discussion: "Remote paths are relative to the container; '.' is its root. pull and push copy a file or a whole directory with everything under it: files pull <bundle-id> . <directory> saves the whole container (Documents, Library, SystemData, tmp) as a folder. Copies may overwrite the destination, and nothing in a container can be deleted from here.",
            subcommands: [List.self, Pull.self, Push.self])

        struct List: TargetedCommand {
            static let configuration = CommandConfiguration(commandName: "list", abstract: "List one directory, without recursion.")
            @OptionGroup var target: TargetOptions
            @OptionGroup var common: CommonOptions
            @Argument(help: "Bundle identifier.") var bundleID: String
            @Argument(help: "Relative directory; '.' for the root.") var remotePath: String
            func request(_ target: Target) throws -> CommandRequest { .tool(try DeviceOperation(target, "files", [bundleID, remotePath])) }
        }

        struct Pull: TargetedCommand {
            static let configuration = CommandConfiguration(commandName: "pull", abstract: "Copy a file or a directory from the container to the Mac.")
            @OptionGroup var target: TargetOptions
            @OptionGroup var common: CommonOptions
            @Argument(help: "Bundle identifier.") var bundleID: String
            @Argument(help: "Relative path in the container.") var remotePath: String
            @Argument(help: "Destination on the Mac.", completion: .file()) var localPath: String
            func request(_ target: Target) throws -> CommandRequest {
                .tool(try DeviceOperation(target, "pull", [bundleID, remotePath, localPath]))
            }
        }

        struct Push: TargetedCommand {
            static let configuration = CommandConfiguration(commandName: "push", abstract: "Copy a file or a directory from the Mac into the container.")
            @OptionGroup var target: TargetOptions
            @OptionGroup var common: CommonOptions
            @Argument(help: "Bundle identifier.") var bundleID: String
            @Argument(help: "Source on the Mac.", completion: .file()) var localPath: String
            @Argument(help: "Relative path in the container.") var remotePath: String
            func request(_ target: Target) throws -> CommandRequest {
                .tool(try DeviceOperation(target, "push", [bundleID, localPath, remotePath]))
            }
        }
    }

    struct Reports: ParsableCommand {
        static let configuration = CommandConfiguration(commandName: "reports", abstract: "List or download saved crash and diagnostic reports (physical devices).",
            discussion: "Paths are relative to the device's crash logs; '.' is their root.",
            subcommands: [List.self, Get.self])

        struct List: TargetedCommand {
            static let configuration = CommandConfiguration(commandName: "list", abstract: "List one directory of reports, without recursion.")
            @OptionGroup var target: TargetOptions
            @OptionGroup var common: CommonOptions
            @Argument(help: "Relative directory (default '.').") var directory: String?
            func request(_ target: Target) throws -> CommandRequest { .tool(try DeviceOperation(target, "reports", directory.map { [$0] } ?? [])) }
        }

        struct Get: TargetedCommand {
            static let configuration = CommandConfiguration(commandName: "get", abstract: "Download one report to the Mac.",
                                                            discussion: "May overwrite the destination.")
            @OptionGroup var target: TargetOptions
            @OptionGroup var common: CommonOptions
            @Argument(help: "Relative report path.") var remotePath: String
            @Argument(help: "Destination on the Mac.", completion: .file()) var localPath: String
            func request(_ target: Target) throws -> CommandRequest { .tool(try DeviceOperation(target, "report", [remotePath, localPath])) }
        }
    }

    struct Profile: ParsableCommand {
        static let configuration = CommandConfiguration(commandName: "profile", abstract: "List or remove installed profiles (physical devices).",
            discussion: "Through devicectl (device profile). There is no install: Apple's logging profiles go on through the paired iPhone.",
            subcommands: [List.self, Remove.self])

        struct List: TargetedCommand {
            static let configuration = CommandConfiguration(commandName: "list", abstract: "List the device's configuration and provisioning profiles; read-only.")
            @OptionGroup var target: TargetOptions
            @OptionGroup var common: CommonOptions
            func request(_ target: Target) throws -> CommandRequest { .tool(try DeviceOperation(target, ProfileCommand.listOperation)) }
        }

        struct Remove: TargetedCommand {
            static let configuration = CommandConfiguration(commandName: "remove", abstract: "Remove one profile by the identifier profile list shows.",
                discussion: """
                Removing Apple's watchOS logging profile switches the watch's unified-log streaming off again; Apple's \
                instructions then restart the watch (reboot). A profile whose removal is disallowed is refused by the device.
                """)
            @OptionGroup var target: TargetOptions
            @OptionGroup var common: CommonOptions
            @Argument(help: "The profile's identifier, as profile list shows it.") var identifier: String
            @Option(help: ArgumentHelp("configuration or provisioning; devicectl works it out when omitted.", valueName: "type")) var type: String?
            func request(_ target: Target) throws -> CommandRequest {
                .tool(try DeviceOperation(target, ProfileCommand.removeOperation, [identifier] + (type.map { [$0] } ?? [])))
            }
        }
    }

    struct BuildRun: TargetedCommand {
        static let configuration = CommandConfiguration(commandName: "build-run", abstract: "Build an Xcode project or workspace, then install and launch its app.",
            discussion: """
            Runs the project's build scripts and requires xcsift on PATH. Physical builds use the signing assets \
            already on the Mac. --allow-provisioning-updates lets Xcode use the account in its settings to create \
            or change certificates, app IDs and profiles on Apple's developer services; it is physical-only and off by \
            default. The tool never registers a device with a team: a device the team lacks is added from Xcode first. \
            While xcodebuild runs, a progress line goes to stderr every 10 seconds (the time so far, the steps the \
            log names and the latest one); stdout stays the JSON result.
            """)
        @OptionGroup var target: TargetOptions
        @OptionGroup var common: CommonOptions
        @Argument(help: "An .xcodeproj or .xcworkspace.", completion: .file(extensions: ["xcodeproj", "xcworkspace"])) var project: String
        @Argument(help: "The scheme to build.") var scheme: String
        @Option(help: "Build configuration (default Debug).") var configuration: String?
        @Option(help: ArgumentHelp("The application target, when the scheme builds several.", valueName: "name")) var appTarget: String?
        @Flag(help: "Let Xcode create or update signing assets on Apple's developer services (physical).") var allowProvisioningUpdates = false
        @Option(help: ArgumentHelp("Stop xcodebuild after this many seconds, 30...7200, before anything reaches the device; the log so far is kept.", valueName: "seconds")) var buildTimeout: String?
        func request(_ target: Target) throws -> CommandRequest {
            .buildRun(try BuildRunCommand(physical: target.platform == .physical, device: target.identifier, project: project, scheme: scheme,
                                          configuration: configuration, appTarget: appTarget,
                                          allowProvisioningUpdates: allowProvisioningUpdates,
                                          buildTimeout: buildTimeout))
        }
    }

    // MARK: Diagnostics

    struct Logs: TargetedCommand {
        static let configuration = CommandConfiguration(commandName: "logs", abstract: "Capture one app's unified-log entries.",
            discussion: """
            Give one time selection (--seconds, --last, or --start with optional --end) and the processes: one \
            --pid, --bundle and --process (each repeatable; together a group), or --all. --subsystem and \
            --category (repeatable) and --match narrow the entries further. On a simulator Apple's log tool runs \
            in it with a predicate built from these fields; --last and --start read persisted entries, which \
            exclude debug. On a physical device the device's log relay streams from now (--seconds only, up to \
            600), debug included: one process (a --pid, or a --bundle or --process that matches one running \
            process) is streamed until it ends; a group or --all streams every process and keeps the selected \
            ones on the Mac, a --bundle by its app's folder, so an app that starts meanwhile is included. \
            Messages can contain private data.
            """)
        @OptionGroup var target: TargetOptions
        @OptionGroup var common: CommonOptions
        @Option(help: ArgumentHelp("Stream from now for 1...60 seconds (1...600 on a physical device).", valueName: "seconds")) var seconds: String?
        @Option(help: ArgumentHelp("Read the last 1...3600 seconds of persisted entries.", valueName: "seconds")) var last: String?
        @Option(help: ArgumentHelp("ISO-8601 start of a persisted window.", valueName: "date")) var start: String?
        @Option(help: ArgumentHelp("ISO-8601 end of the window; needs --start.", valueName: "date")) var end: String?
        @Option(help: ArgumentHelp("Bundle identifier of an app; repeatable.", valueName: "bundle-id")) var bundle: [String] = []
        @Option(help: ArgumentHelp("PID of one process.", valueName: "pid")) var pid: String?
        @Option(help: ArgumentHelp("Process name; repeatable.", valueName: "name")) var process: [String] = []
        @Flag(help: "Every process.") var all = false
        @Option(help: ArgumentHelp("Only this subsystem; repeatable.", valueName: "subsystem")) var subsystem: [String] = []
        @Option(help: ArgumentHelp("Only this category; repeatable; needs --subsystem.", valueName: "category")) var category: [String] = []
        @Option(help: ArgumentHelp("Only messages that contain this text.", valueName: "text")) var match: String?
        @Option(help: ArgumentHelp("default (default), info or debug.", valueName: "level"),
                completion: .list(LogCapture.Level.allCases.map(\.rawValue))) var level: String?
        @Option(help: ArgumentHelp("At most this many entries (default 2000, at most 10000).", valueName: "n")) var maxEntries: String?
        @Option(help: ArgumentHelp("At most this many bytes (default 1 MiB, at most 8 MiB).", valueName: "n")) var maxBytes: String?
        @Option(help: ArgumentHelp("Write every kept entry as NDJSON to this new file.", valueName: "path"), completion: .file()) var output: String?
        func request(_ target: Target) throws -> CommandRequest {
            let options = DiagnosticOptions(values: [
                "--seconds": seconds, "--last": last, "--start": start, "--end": end, "--pid": pid, "--match": match, "--level": level,
                "--max-entries": maxEntries, "--max-bytes": maxBytes, "--output": output], flags: ["--all": all],
                lists: ["--bundle": bundle, "--process": process, "--subsystem": subsystem, "--category": category])
            return .diagnostics(try .make(physical: target.platform == .physical, device: target.identifier, operation: "logs", options: options))
        }
    }

    struct Console: TargetedCommand {
        static let configuration = CommandConfiguration(commandName: "console", abstract: "Relaunch an app and return the tails of its stdout and stderr.",
            discussion: """
            Arguments after -- are passed to the app. --os-log mirrors its os_log lines (info and above) to \
            stderr. Simulator: output goes to files under tmp/ and the app keeps running unless --terminate. \
            Physical: the app is ended by SIGINT at the duration. Launches an app, so it is not read-only.
            """)
        @OptionGroup var target: TargetOptions
        @OptionGroup var common: CommonOptions
        @Argument(help: "Bundle identifier.") var bundleID: String
        @Option(help: ArgumentHelp("Capture duration, 1...60 seconds.", valueName: "seconds")) var seconds: String
        @Option(help: ArgumentHelp("Bytes kept per stream, 1024...1048576 (default 65536).", valueName: "n")) var maxBytes: String?
        @Flag(help: "Mirror the app's os_log lines to its stderr.") var osLog = false
        @Flag(help: "Simulator: terminate the app at the end.") var terminate = false
        @Argument(parsing: .postTerminator, help: ArgumentHelp("Arguments for the app, after --.", valueName: "app-argument")) var appArguments: [String] = []
        func request(_ target: Target) throws -> CommandRequest {
            let options = DiagnosticOptions(values: ["--seconds": seconds, "--max-bytes": maxBytes],
                                            flags: ["--os-log": osLog, "--terminate": terminate],
                                            positional: [bundleID], trailing: appArguments)
            return .diagnostics(try .make(physical: target.platform == .physical, device: target.identifier, operation: "console", options: options))
        }
    }

    struct LastCrash: TargetedCommand {
        static let configuration = CommandConfiguration(commandName: "last-crash", abstract: "Summarise the newest crash report for one app.",
            discussion: "Give exactly one of --bundle or --process. Simulator reports are read from the Mac; device reports are listed and downloaded through reports.")
        @OptionGroup var target: TargetOptions
        @OptionGroup var common: CommonOptions
        @Option(help: ArgumentHelp("Bundle identifier of the app.", valueName: "bundle-id")) var bundle: String?
        @Option(help: ArgumentHelp("Process name of the app.", valueName: "name")) var process: String?
        @Option(help: ArgumentHelp("Ignore reports older than this ISO-8601 date.", valueName: "date")) var since: String?
        @Option(help: ArgumentHelp("Copy the report into this existing directory.", valueName: "dir"), completion: .directory) var download: String?
        @Option(help: ArgumentHelp("Resolve the frames of the images whose UUID this .dSYM, .app or binary has, with atos (symbol, file and line).", valueName: "path"), completion: .file()) var symbols: String?
        func request(_ target: Target) throws -> CommandRequest {
            let options = DiagnosticOptions(values: ["--bundle": bundle, "--process": process, "--since": since, "--download": download, "--symbols": symbols])
            return .diagnostics(try .make(physical: target.platform == .physical, device: target.identifier, operation: "last-crash", options: options))
        }
    }

    struct Crashes: CLICommand {
        static let configuration = CommandConfiguration(commandName: "crashes", abstract: "Group the crash reports of named apps in a window of time, on the Mac or a simulator.",
            discussion: """
            Reads the Mac's own crash reports (bug type 309) in ~/Library/Logs/DiagnosticReports and its Retired folder: \
            with --mac the Mac's own processes, with --simulator that simulator's (iOS, tvOS, watchOS or visionOS), without \
            another simulator's reports. Give at least one --bundle or --process, each repeatable (an app and its \
            extensions); no other process is reported. --since takes a duration (90m, 24h, 7d) or an ISO-8601 date \
            (default 24h). Crashes are grouped by process and signature (exception type, signal and the top frame of the \
            crashed thread), each with its count, first and last time, where it ran, the OS versions, and the top --limit \
            frames (default 5) of the newest report with its file name. The home folder is shown as ~, a simulator's UUID \
            as <device> and any other UUID as <id>. .crash text reports and unreadable reports are counted as not read. \
            A report carries no simulator runtime version: its OS version is the Mac's.

            Exit status: 0 with or without crashes; with --fail-on-crash, 2 when a crash of a named process is in the \
            window (the receipt is still printed). A physical device's window is not built: use last-crash --device or \
            reports. Contacts no device.
            """)
        @OptionGroup var targets: CrashesTargetOptions
        @OptionGroup var common: CommonOptions
        @Option(help: ArgumentHelp("Bundle identifier of a process to report; repeat it for several.", valueName: "bundle-id")) var bundle: [String] = []
        @Option(help: ArgumentHelp("Process name to report; repeat it for several.", valueName: "name")) var process: [String] = []
        @Option(help: ArgumentHelp("The window: a duration back from now (30s, 90m, 24h, 7d) or an ISO-8601 date (default 24h).", valueName: "duration|date")) var since: String?
        @Option(help: ArgumentHelp("Frames of the newest report shown per group, 0...\(CrashesCommand.maximumLimit) (default \(CrashesCommand.defaultLimit)).", valueName: "n")) var limit: String?
        @Option(help: ArgumentHelp("Resolve the frames of the images whose UUID this .dSYM, .app or binary has, with atos.", valueName: "path"), completion: .file()) var symbols: String?
        @Flag(help: "Exit 2 when a crash of a named process is in the window.") var failOnCrash = false
        func request(environment: [String: String]) throws -> CommandRequest {
            let source = try targets.resolve(environment)
            return .crashes(try CrashesCommand(source: source, bundles: bundle, processes: process, since: since, limit: limit,
                                               symbols: symbols, failOnCrash: failOnCrash))
        }
    }

    // MARK: Device state

    struct Devices: CLICommand {
        static let configuration = CommandConfiguration(commandName: "devices", abstract: "List physical devices, or simulators, as JSON.",
                                                        discussion: "Each physical device carries ownTunnel: cable, network, paired or unavailable, which says whether a tunnel of the tool's own can be opened to it now. cable and network are read from the Mac's usbmuxd, which lists a device on its cable, or on the network once it has been trusted over a cable and network access is on; paired is a device usbmuxd does not list that the tool holds a pairing of its own with (manzanero pair, an Apple TV), whose tunnel opens while the device is reachable. No device is contacted. The same list is printed on stderr after the JSON. An iPhone or iPad that is not listed is reached over Apple's tunnel; an Apple TV that is not listed needs manzanero pair for its accessibility commands.")
        @OptionGroup var common: CommonOptions
        @Flag(help: "List available simulators instead of physical devices.") var simulators = false
        @Flag(help: "With --simulators: only booted simulators.") var booted = false
        @Option(help: ArgumentHelp("With --simulators: only simulators with exactly this name (case and spaces included; not a search).", valueName: "name"))
        var name: String?
        func validate() throws {
            if !simulators, booted || name != nil {
                throw ValidationError("--booted and --name filter simulators: add --simulators. Physical devices are not filtered.")
            }
        }
        func request(environment: [String: String]) throws -> CommandRequest {
            .devices(simulators: simulators, filter: SimulatorFilter(booted: booted, name: name))
        }
    }

    struct CreateSimulator: CLICommand {
        static let configuration = CommandConfiguration(commandName: "create-simulator", abstract: "Create a simulator and print its UUID.",
            discussion: "simctl create. --type is a device type's name or identifier (xcrun simctl list devicetypes), such as \"iPad mini (A20 Pro)\"; --runtime a runtime's (xcrun simctl list runtimes), else the newest that fits the type. The new simulator is shut down; boot it with boot --simulator <UUID>. Nothing is deleted or changed.")
        @OptionGroup var common: CommonOptions
        @Argument(help: "The new simulator's name.") var name: String
        @Option(help: ArgumentHelp("Device type name or identifier.", valueName: "type")) var type: String
        @Option(help: ArgumentHelp("Runtime name or identifier.", valueName: "runtime")) var runtime: String?
        func request(environment: [String: String]) throws -> CommandRequest {
            for (label, value) in [("name", name), ("--type", type), ("--runtime", runtime ?? "x")] {
                guard (1...200).contains(value.utf8.count), !value.contains("\0"), !value.hasPrefix("-") else {
                    throw CommandFailure.usage("create-simulator's \(label) must be 1...200 bytes, not beginning with '-'.")
                }
            }
            return .createSimulator(name: name, type: type, runtime: runtime)
        }
    }

    struct Details: TargetedCommand {
        static let configuration = CommandConfiguration(commandName: "details", abstract: "Show CoreDevice details (physical devices).")
        @OptionGroup var target: TargetOptions
        @OptionGroup var common: CommonOptions
        func request(_ target: Target) throws -> CommandRequest { .tool(try DeviceOperation(target, "details")) }
    }

    struct Processes: TargetedCommand {
        static let configuration = CommandConfiguration(commandName: "processes", abstract: "List running processes (physical devices).")
        @OptionGroup var target: TargetOptions
        @OptionGroup var common: CommonOptions
        func request(_ target: Target) throws -> CommandRequest { .tool(try DeviceOperation(target, "processes")) }
    }

    struct Pair: TargetedCommand {
        static let configuration = CommandConfiguration(commandName: PairCommand.operation,
            abstract: "Pair the tool itself with a device, for a tunnel of its own.",
            discussion: """
            For a device the Mac reaches only over the network, an Apple TV: with a pairing of its own the tool \
            opens its own tunnel to it, and tree, wait, press, scroll and set-value no longer disturb the Mac's \
            connection to the device. \(PairCommand.screenHint) The device then shows a PIN, typed at the terminal \
            or, with --pin-file, written to that file by whoever reads the screen. The device lists the host as \
            \(RemotePairingClient.hostName); this Mac keeps the identity in a file only its owner can read, under \
            Application Support. A device already paired is left as it is. --forget deletes this Mac's identity \
            and sends the device nothing. An iPhone or iPad on its cable or trusted over one needs no pairing.
            """)
        @OptionGroup var target: TargetOptions
        @OptionGroup var common: CommonOptions
        @Option(name: .customLong("pin-file"), help: "Read the PIN from this file once it is written there, instead of asking at the terminal.") var pinFile: String?
        @Flag(help: "Delete this Mac's pairing identity for the device.") var forget = false
        func request(_ target: Target) throws -> CommandRequest {
            guard target.platform == .physical, !target.identifier.isEmpty, !target.identifier.hasPrefix("-") else {
                throw CommandFailure.usage("pair takes a physical device (--device <UDID>).")
            }
            return .pair(PairCommand(device: target.identifier, pinFile: pinFile, forget: forget))
        }
    }

    struct ClearQuarantine: TargetedCommand {
        static let configuration = CommandConfiguration(commandName: DeviceQuarantine.operation,
            abstract: "Allow input again after an input whose release is unknown.",
            discussion: """
            A device is quarantined on this Mac when a touch, button or key input ended with an unknown outcome, \
            or when the process sending it exited before releasing (a crash or a kill): a contact, key or button \
            may still be held. Input is then refused with code device-quarantined, in every manzanero process; \
            tree, screen, screenshot and recording still work. Inspect the device, then run this. It removes the \
            mark and sends nothing to the device: it does not release anything held there.
            """)
        @OptionGroup var target: TargetOptions
        @OptionGroup var common: CommonOptions
        func request(_ target: Target) throws -> CommandRequest {
            guard !target.identifier.isEmpty, !target.identifier.hasPrefix("-") else { throw CommandFailure.usage("Provide a valid device identifier.") }
            return .clearQuarantine(target)
        }
    }

    struct Readiness: TargetedCommand {
        static let configuration = CommandConfiguration(commandName: "readiness", abstract: "Check CoreDevice prerequisites and observe display and passcode state (physical devices).",
            discussion: "Exits 1 unless the prerequisites are present. Does not verify UI Automation or prove that the UI is unlocked.")
        @OptionGroup var target: TargetOptions
        @OptionGroup var common: CommonOptions
        /// A simulator has no readiness report: devicectl's refusal applies.
        func request(_ target: Target) throws -> CommandRequest {
            guard target.platform == .physical else { return .tool(try DeviceOperation(target, "readiness")) }
            guard !target.identifier.isEmpty, !target.identifier.hasPrefix("-") else { throw CommandFailure.usage("Provide a valid device identifier.") }
            return .readiness(device: target.identifier)
        }
    }

    struct Battery: TargetedCommand {
        static let configuration = CommandConfiguration(commandName: BatteryCommand.operation,
            abstract: "Read a device's battery level and charging state (physical devices).",
            discussion: """
            Read-only: the device's lockdown domain com.apple.mobile.battery alone, read through Apple's \
            MobileDevice framework over the Mac's own remoted; no input is sent. Status read gives battery \
            (present, level in percent, charging, fullyCharged, externalPower and the other flags the device \
            returns), each with the lockdown key it came from, and lists in notReturned every fact the device did \
            not return; nothing is guessed. Status no-battery, with the note "This device has no battery.", is the \
            device's own HasBattery false. Status not-available is an answer that cannot tell: the device refused \
            the domain, or answered it with neither HasBattery nor a level. Storage is the storage command's. The \
            battery's cycle count, capacities, voltage and current are read with diagnostics battery; a read receipt \
            says so in its more field. A simulator is refused.
            """)
        @OptionGroup var target: TargetOptions
        @OptionGroup var common: CommonOptions
        func request(_ target: Target) throws -> CommandRequest { .battery(try BatteryCommand(target)) }
    }

    struct Storage: TargetedCommand {
        static let configuration = CommandConfiguration(commandName: StorageCommand.operation,
            abstract: "Read a device's storage capacity and free space (physical devices).",
            discussion: """
            Read-only: the device's lockdown domain com.apple.disk_usage alone, read through Apple's MobileDevice \
            framework over the Mac's own remoted; no input is sent. The result gives storage in bytes (totalBytes; \
            availableBytes, which is the device's TotalDataAvailable, the free space Settings shows as available; \
            amountDataAvailableBytes, its AmountDataAvailable, a smaller free-space value; and the other capacity \
            values it returns), each with the lockdown key it came from, and lists in notReturned every fact the \
            device did not return; nothing is guessed. A domain the device refuses is a failure \
            (unsupported-operation). A simulator is refused.
            """)
        @OptionGroup var target: TargetOptions
        @OptionGroup var common: CommonOptions
        func request(_ target: Target) throws -> CommandRequest { .storage(try StorageCommand(target)) }
    }

    struct Diagnostics: ParsableCommand {
        static let configuration = CommandConfiguration(commandName: "diagnostics",
            abstract: "Read a device's diagnostics: today its battery's cycle count, capacities, voltage and current (physical devices).",
            discussion: """
            Read-only, through the device's diagnostics relay (com.apple.mobile.diagnostics_relay), opened by Apple's \
            MobileDevice framework over the Mac's own remoted. That service also restarts, shuts down and sleeps a \
            device, so the tool sends it one fixed request, a constant in its source, and nothing a caller chooses: no \
            operand, option, environment variable or MCP field carries a request, an entry or a plane to it. A \
            simulator is refused.
            """,
            subcommands: [Battery.self])

        struct Battery: TargetedCommand {
            static let configuration = CommandConfiguration(commandName: "battery",
                abstract: "Read the battery's cycle count, capacities, temperature, voltage and current.",
                discussion: """
                Sends the diagnostics relay its one request, the IORegistry entry of class IOPMPowerSource, reads the \
                reply and closes the connection. Status read gives battery: cycleCount; designCapacityMAh, \
                fullChargeCapacityMAh and currentCapacityMAh; fullChargeOfDesignPercent, FullChargeCapacity over \
                DesignCapacity, only when both were returned (fullChargeOfDesignBasis says so); temperatureCelsius \
                with temperatureRaw and the conversion; voltageMV and currentMA; charging, fullyCharged, \
                externalPower and present as this service says them. Settings' Battery Health maximum capacity is \
                Apple's own figure, not in this reply, and can differ from that ratio; a read receipt says so in its \
                note. sourceKeys names the entry's key for each fact, and notReturned \
                lists every fact the device did not return; nothing is guessed. Other keys of the entry, identifying \
                ones such as serial numbers among them, are left out. Status no-battery, with the note "This device has \
                no battery.", is the entry's own BatteryInstalled false; status not-available is an answer that cannot \
                tell (no power-source entry, or a Status other than Success). The level and charging state alone are \
                the battery command's.
                """)
            @OptionGroup var target: TargetOptions
            @OptionGroup var common: CommonOptions
            func request(_ target: Target) throws -> CommandRequest { .batteryDiagnostics(try BatteryDiagnosticsCommand(target)) }
        }
    }

    struct Web: ParsableCommand {
        static let configuration = CommandConfiguration(commandName: "web",
            abstract: "List and read a simulator's inspectable web pages through its Web Inspector (simulators).",
            discussion: """
            Read-only, through the simulator's own webinspectord, the route Safari's Develop menu uses: web pages \
            lists the applications with inspectable web content and their pages, and web read reads a fixed set of \
            facts from one page. Evaluating a caller's script is not built: no operand, option, environment variable \
            or MCP field carries a script, a selector or an expression to a page, and nothing navigates, clicks, \
            changes the document or reads cookies or storage; whether to add any of that is the human owner's \
            decision. A physical device is refused: its route is not built.
            """,
            subcommands: [Pages.self, Read.self])

        struct Pages: TargetedCommand {
            static let configuration = CommandConfiguration(commandName: "pages",
                abstract: "List the applications with inspectable web content and their pages.",
                discussion: """
                For each application its bundleIdentifier, name and pid, and for each page its number (page), type, \
                title and url, as webinspectord lists them; readable says whether web read reads it. Opens no session \
                to a page and evaluates nothing. An application whose web view is not inspectable is not listed.
                """)
            @OptionGroup var target: TargetOptions
            @OptionGroup var common: CommonOptions
            func request(_ target: Target) throws -> CommandRequest { .webPages(try WebPagesCommand(target)) }
        }

        struct Read: TargetedCommand {
            static let configuration = CommandConfiguration(commandName: "read",
                abstract: "Read one page's title, address, ready state and visible text.",
                discussion: """
                Opens one inspector session to the page, evaluates the tool's own fixed reads by value (document.title, \
                location.href, document.readyState, and document.body.innerText with its length) and closes the session. \
                The text is cut at \(WebReadCommand.textLimit) UTF-16 units; textTruncated and a note say so. Name the \
                application by bundle identifier or pid and the page by the number web pages prints; the page may be \
                left out when the application has exactly one. A page that is ambiguous, missing or not a web page is \
                refused with the application's pages listed, never guessed. Nothing the caller writes is evaluated.
                """)
            @OptionGroup var target: TargetOptions
            @OptionGroup var common: CommonOptions
            @Argument(help: "The application: its bundle identifier or pid, as web pages prints them.") var application: String
            @Argument(help: "The page's number from web pages; optional when the application has one page.") var page: String?
            func request(_ target: Target) throws -> CommandRequest {
                .webRead(try WebReadCommand(target, application: application, page: page))
            }
        }
    }

    struct MediaStatus: TargetedCommand {
        static let configuration = CommandConfiguration(commandName: "media-status", abstract: "Read native media support and status (physical devices).",
                                                        discussion: "Never starts or stops a stream.")
        @OptionGroup var target: TargetOptions
        @OptionGroup var common: CommonOptions
        func request(_ target: Target) throws -> CommandRequest {
            guard target.platform == .physical else { return .tool(try DeviceOperation(target, "media-status")) }
            guard !target.identifier.isEmpty, !target.identifier.hasPrefix("-") else { throw CommandFailure.usage("Usage: media-status --device <UDID>") }
            return .mediaStatus(device: target.identifier)
        }
    }

    struct Boot: TargetedCommand {
        static let configuration = CommandConfiguration(commandName: "boot", abstract: "Boot a simulator.",
            discussion: SimctlReceipt.help)
        @OptionGroup var target: TargetOptions
        @OptionGroup var common: CommonOptions
        func request(_ target: Target) throws -> CommandRequest { .tool(try DeviceOperation(target, "boot")) }
    }

    struct Shutdown: TargetedCommand {
        static let configuration = CommandConfiguration(commandName: "shutdown", abstract: "Shut down a simulator; running apps are interrupted.",
            discussion: SimctlReceipt.help)
        @OptionGroup var target: TargetOptions
        @OptionGroup var common: CommonOptions
        func request(_ target: Target) throws -> CommandRequest { .tool(try DeviceOperation(target, "shutdown")) }
    }

    struct Reboot: TargetedCommand {
        static let configuration = CommandConfiguration(commandName: "reboot", abstract: "Restart a device or a simulator; running apps are interrupted.",
            discussion: """
            A device gets a full reboot through devicectl (device reboot), which returns once the device has accepted it, \
            not when it is back: follow it with readiness or devices. A device with a passcode is locked after it, and \
            most input waits for someone to unlock it. Any call to a sleeping Apple TV may switch on its television. \
            A simulator is shut down and booted again through simctl (reboot), which prints nothing: the result is a \
            receipt of the simctl arguments sent and its exit status 0, not a reading of the simulator's state.
            """)
        @OptionGroup var target: TargetOptions
        @OptionGroup var common: CommonOptions
        func request(_ target: Target) throws -> CommandRequest { .tool(try DeviceOperation(target, "reboot")) }
    }

    struct Handoff: TargetedCommand {
        static let configuration = CommandConfiguration(commandName: "handoff", abstract: "Ask a person to do a step on the device, then wait until it is done.",
            discussion: """
            Automation of this device pauses meanwhile. With --until the device is watched and the handoff ends by \
            itself when it shows the condition, or at the timeout; nobody has to answer, no terminal is needed, and \
            a step that is already done returns at once. unlocked (display on, no passcode required) and paired \
            (connected and paired) are for physical devices; visible, gone, enabled, disabled, value and focused \
            are wait's conditions and take --id, --label or --with-value, for example --until gone --label Allow for a \
            permission prompt. Without --until a person answers in the terminal (done, decline, cancel) and the \
            answer is not verified on the device. Do not put secrets in the message.
            """)
        @OptionGroup var target: TargetOptions
        @OptionGroup var common: CommonOptions
        @Argument(help: "What the person should do, 1...2048 UTF-8 bytes.") var message: String
        @Argument(help: "Seconds to wait, 1...3600 (default 300).") var timeout: String?
        @Option(help: ArgumentHelp("End when the device shows this: \(HandoffCondition.names.joined(separator: ", ")).", valueName: "condition"),
                completion: .list(HandoffCondition.names)) var until: String?
        @Option(parsing: .unconditional, help: ArgumentHelp("Element to watch, by exact accessibility identifier.", valueName: "identifier")) var id: String?
        @Option(parsing: .unconditional, help: ArgumentHelp("Element to watch, by exact accessibility label.", valueName: "label")) var label: String?
        @Option(parsing: .unconditional, help: ArgumentHelp("Element to watch, by its exact current value.", valueName: "value")) var withValue: String?
        @Option(help: ArgumentHelp("Position among several matching elements, counted from 1.", valueName: "position")) var index: String?
        @Option(name: .customLong("trait"), help: ArgumentHelp("Element to watch carries this public trait (button, staticText, …); repeat it for several, all required. Applied before --index.", valueName: "name"),
                completion: .list(AccessibilitySelector.traitNames)) var traits: [String] = []
        @Option(parsing: .unconditional, help: ArgumentHelp("Exact expected value, for --until value.", valueName: "text")) var value: String?
        func request(_ target: Target) throws -> CommandRequest {
            .handoff(try HandoffCommand(platform: target.platform.rawValue, device: target.identifier, message: message, timeout: timeout,
                                        until: until, id: id, label: label, withValue: withValue, index: index, value: value, traits: traits))
        }
    }

    // MARK: Host

    struct Doctor: CLICommand {
        static let configuration = CommandConfiguration(commandName: "doctor", abstract: "Check Xcode, device services and private interfaces on this Mac.",
                                                        discussion: "Contacts no device.")
        @OptionGroup var common: CommonOptions
        func request(environment: [String: String]) throws -> CommandRequest { .doctor }
    }

    struct KeyboardLayouts: CLICommand {
        static let configuration = CommandConfiguration(commandName: "keyboard-layouts", abstract: "List the keyboard layout names type accepts.",
            discussion: "The layouts this Mac ships, as JSON: name (for --layout), macOS identifier, localized name and keyboardTypes, the keyboard types (for --keyboard-type) grouped by the table they give: one group [ansi, iso, jis] when the layout types the same under every type, several when the type changes what some keys type. Names match ignoring case, spaces and punctuation, so iOS names such as \"Spanish - ISO\" work too. Contacts no device.")
        @OptionGroup var common: CommonOptions
        func request(environment: [String: String]) throws -> CommandRequest { .keyboardLayouts }
    }

    struct OCR: CLICommand {
        static let configuration = CommandConfiguration(commandName: "ocr", abstract: "Recognize text in an image, with normalized bounds.")
        @OptionGroup var common: CommonOptions
        @Argument(help: "Image path.", completion: .file()) var imagePath: String
        func request(environment: [String: String]) throws -> CommandRequest { .ocr(path: imagePath) }
    }

    struct DecodeAXArchive: CLICommand {
        static let configuration = CommandConfiguration(commandName: "decode-ax-archive", abstract: "Inspect a saved accessibility keyed archive offline.")
        @OptionGroup var common: CommonOptions
        @Argument(help: "Local plist path.", completion: .file()) var path: String
        func request(environment: [String: String]) throws -> CommandRequest {
            guard !path.isEmpty else { throw CommandFailure.usage("Usage: decode-ax-archive <local-plist>") }
            return .decodeArchive(path: path)
        }
    }

    struct MCPServe: ParsableCommand {
        static let configuration = CommandConfiguration(commandName: "mcp", abstract: "Serve the MCP tools over stdio.",
            discussion: """
            End of input, SIGINT or SIGTERM cancels running tools and waits for their cleanup; a forced exit cannot guarantee release.

            Register it in an MCP host as a stdio server: the executable's absolute path (`command -v manzanero` prints it when the tool is on the shell's PATH) with the one argument mcp. Many hosts take this JSON:
              {"mcpServers": {"manzanero": {
                "command": "/absolute/path/to/manzanero",
                "args": ["mcp"]}}}
            In Claude Code:
              if m="$(command -v manzanero)"; then claude mcp add --scope user manzanero -- "$m" mcp; else echo "manzanero is not on PATH" >&2; fi
            Relative paths in tool arguments are resolved against the server's working directory, which the host sets. A host keeps running the binary it started: after upgrading or rebuilding manzanero, reconnect or restart the server in the host.
            """)
        @OptionGroup var common: CommonOptions
    }
}
