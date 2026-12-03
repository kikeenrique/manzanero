import Foundation

/// `window zoom|minimize|close [--pid <pid>]`: one of an iPad window's own
/// controls pressed by accessibility (docs/guides/direct-accessibility.md#a-windows-controls-window).
///
/// iPadOS draws a window's controls in SpringBoard: a pill at the window's
/// top-left (`window-controls:<bundle id>`) that opens to Close, Minimize
/// and Zoom (`Close-button`, `Minimize-button`, `Zoom-button`). They are in
/// no tree, SpringBoard's included, and only hit tests find them; the
/// buttons answer only once the pill is open. So the command reads the
/// application's window place, finds the pill by element hit tests down a
/// column 41.5 points in from the window's left edge (32, 43, 54 and 65
/// points below its top: 43 when the window's top is under the status
/// bar), presses it, waits for the named button to answer at its place
/// (32.5, 68 or 103.5 points in, at the pill's height) and presses that.
/// Measured on three iPad simulators and the iPad mini, 2026-12-02
/// (docs/verification/simulators.md, docs/verification/iphone.md).
///
/// Acting in SpringBoard: the human owner's decision of 2026-12-03, for
/// these four identifiers only and for the named application's own pill.
/// Nothing else of SpringBoard is pressed, no operand names a process or an
/// identifier, and an answer that is not exactly the expected identifier is
/// never pressed. `--pid` follows press's rules for choosing the application.
///
/// An application that hides the status bar or the home indicator shows no
/// controls (the probe's touch screen, 2026-12-02): the search then finds
/// no pill and the command is refused with nothing sent.
struct WindowControl: Sendable, Equatable {
    static let operation = "window"

    enum Button: String, CaseIterable, Sendable {
        case zoom, minimize, close
        /// The button's accessibility identifier.
        var identifier: String {
            switch self {
            case .zoom: "Zoom-button"
            case .minimize: "Minimize-button"
            case .close: "Close-button"
            }
        }
        /// Its centre's distance from the window's left edge, in points.
        var offset: Double {
            switch self {
            case .close: 32.5
            case .minimize: 68
            case .zoom: 103.5
            }
        }
    }

    let button: Button
    let pid: Int32?

    /// Operands: `<zoom|minimize|close> [pid]`.
    init(_ operands: [String]) throws {
        guard (1...2).contains(operands.count), let button = Button(rawValue: operands[0]) else {
            throw CommandFailure.usage("window takes one of zoom, minimize or close, and an optional positive --pid. Nothing was sent.")
        }
        if operands.count == 2 {
            guard let pid = Int32(operands[1]), pid > 0 else { throw CommandFailure.usage("window --pid must be a positive PID. Nothing was sent.") }
            self.pid = pid
        } else { pid = nil }
        self.button = button
    }

    static func pillIdentifier(_ bundle: String) -> String { "window-controls:\(bundle)" }
    /// The pill's centre from the window's left edge, and the heights below
    /// its top where it is looked for, in order.
    static let pillOffset = 41.5
    static let pillDrops: [Double] = [32, 43, 54, 65]
    /// After the pill's press: a first pause, then up to `buttonLooks` hit
    /// tests `buttonGap` apart for the button.
    static let openPause = 0.5
    static let buttonLooks = 4
    static let buttonGap = 0.25

    static let focusRefusal = "window is refused on an Apple TV, which has no windows. Nothing was sent."

    static let execution = "The display, the foreground application (or --pid's, with the rules press applies to it), its whole tree and its window's place (read from SpringBoard's card on a simulator, measured by hit tests on a device); an application that fills the screen or whose window is not placed is refused. Then element hit tests down the column 41.5 points in from the window's left edge, 32, 43, 54 and 65 points below its top, until one answers exactly window-controls:<the application's bundle id>; none refuses the command before anything is sent. The application, foreground and display read again, one accessibility press on the pill, then hit tests at the button's place until it answers exactly its identifier (Zoom-button, Minimize-button or Close-button), and one accessibility press on it. Nothing else in SpringBoard is pressed. No touch, no fallback or replay."

    static func plan(_ window: WindowControl, backend: String) -> [String: Any] {
        ["backend": backend, "operation": operation, "button": window.button.rawValue, "buttonIdentifier": window.button.identifier,
         "pid": window.pid.map { Int($0) as Any } ?? NSNull(), "deviceLease": "taken (input)", "execution": execution]
    }

    static func noPillRefusal(_ bundle: String, window: AccessibilitySnapshot.Frame) -> String {
        "No window controls answered for \(bundle)'s window at (\(window.x), \(window.y)): no hit test down its top-left corner answered \(pillIdentifier(bundle)). An application that hides the status bar or the home indicator shows no window controls, and a window covered at its corner cannot be reached. Nothing was sent."
    }

    func execute(device: String, resolved: String, session: any AccessibilityExchange, display: () throws -> AccessibilityDisplay,
                 pause: (Double) -> Void = { Thread.sleep(forTimeInterval: $0) }) throws -> Data {
        defer { session.close() }
        let platform = session.platform
        var stage = "display"
        var pressed = 0
        do {
            let geometry = try display()
            if geometry.focusDriven { throw CommandFailure.usage(Self.focusRefusal) }
            stage = "start"
            try session.start()
            stage = "select-process"
            let foreground = try session.foregroundProcess(geometry).pid
            let guards = DirectAccessibilityAction(guardsFor: Self.operation, by: "identifier", text: "-", pid: pid)
            let chosen = try guards.chooseProcess(selected: foreground, session: session, focusDriven: geometry.focusDriven)
            stage = "application"
            let root = try session.application(pid: chosen.pid)
            stage = "snapshot"
            let nodes = try AccessibilitySnapshot.normalize(session.snapshot(root), root: root)
            guard let bundle = nodes.first?.nativeAttributes?["3003"], !bundle.isEmpty else {
                throw CommandFailure(.targetUnresolved, "The application's bundle identifier was not in its tree, so its window controls cannot be named. Nothing was sent.", inputSent: .none)
            }
            let frame: AccessibilitySnapshot.Frame
            switch session.window(pid: root.pid) {
            case .placed(let placed)?: frame = placed
            case .unplaced(let reason)?:
                throw CommandFailure(.targetUnresolved, "\(ApplicationWindow.unplacedText(reason)), so its controls cannot be found. Nothing was sent.", inputSent: .none)
            case nil:
                throw CommandFailure(.targetUnresolved, "The application (pid \(root.pid)) is not in a window: it fills the screen. Window controls belong to a window smaller than the screen (an iPad in Windowed Apps or Stage Manager). Nothing was sent.", inputSent: .none)
            }
            func identifier(at point: (x: Double, y: Double)) throws -> (token: AccessibilityRequest.Token, identifier: String?)? {
                guard case .element(let token) = try session.pointHit(x: point.x, y: point.y, container: false) else { return nil }
                guard case .dictionary(let live) = try session.attributes([25], of: token) else { return (token, nil) }
                return (token, live["25"].flatMap(AccessibilityArchiveValue.plainText))
            }
            stage = "pill-search"
            let pillName = Self.pillIdentifier(bundle)
            let x = frame.x + Self.pillOffset
            var hits = 0
            var pill: (token: AccessibilityRequest.Token, point: (x: Double, y: Double))?
            for drop in Self.pillDrops {
                let point = (x: x, y: frame.y + drop)
                guard geometry.bounds.contains(point) else { continue }
                hits += 1
                if let answer = try identifier(at: point), answer.identifier == pillName {
                    pill = (answer.token, point)
                    break
                }
            }
            guard let pill else { throw CommandFailure(.targetUnresolved, Self.noPillRefusal(bundle, window: frame), inputSent: .none) }
            stage = "application/display-recheck"
            let again = try session.application(pid: root.pid)
            guard again.pid == root.pid, again.objectID == root.objectID else {
                throw CommandFailure(.preconditionChanged, "application identity changed before the press. Nothing was sent.", inputSent: .none)
            }
            guard try session.foregroundProcess(geometry).pid == foreground else {
                throw CommandFailure(.preconditionChanged, "\(platform.selectionSubject) process changed before the press. Nothing was sent.", inputSent: .none)
            }
            guard try display() == geometry else {
                throw CommandFailure(.preconditionChanged, "display geometry changed before the press. Nothing was sent.", inputSent: .none)
            }
            try Task.checkCancellation()
            stage = "pill-press"
            pressed = 1
            guard try session.performAction(pill.token, action: .press, onSubmission: {}) else {
                throw CommandFailure(.inputOutcomeUnknown, "The window controls (\(pillName)) refused the press, so they did not open. Read the screen before trying again.", inputSent: .possible)
            }
            stage = "button-search"
            let place = (x: frame.x + button.offset, y: pill.point.y)
            pause(Self.openPause)
            var target: AccessibilityRequest.Token?
            for look in 0..<Self.buttonLooks {
                if look > 0 { pause(Self.buttonGap) }
                try Task.checkCancellation()
                hits += 1
                if let answer = try identifier(at: place), answer.identifier == button.identifier {
                    target = answer.token
                    break
                }
            }
            guard let target else {
                throw CommandFailure(.inputOutcomeUnknown, "The window controls were pressed open, but \(button.identifier) did not answer at its place (\(place.x), \(place.y)); nothing else was pressed. The controls may still be open: read the screen before trying again.", inputSent: .possible)
            }
            stage = "button-press"
            pressed = 2
            guard try session.performAction(target, action: .press, onSubmission: {}) else {
                throw CommandFailure(.inputOutcomeUnknown, "\(button.identifier) refused the press. The window controls may still be open: read the screen before trying again.", inputSent: .possible)
            }
            try Task.checkCancellation()
            let result: [String: Any] = ["backend": platform.backend, "operation": Self.operation, "device": device, platform.resolvedKey: resolved,
                "button": button.rawValue, "status": "accepted", "effectVerified": false, "coordinateSpace": "device-logical-points",
                "application": guards.applicationJSON(root.pid, centre: foreground, platform: session.selectionPlatform, shown: chosen.shown,
                                                     placedWindow: chosen.placedWindow).merging(["bundleIdentifier": bundle]) { $1 },
                "applicationWindow": ["placed": true, "frame": ["x": frame.x, "y": frame.y, "width": frame.width, "height": frame.height]],
                "pressed": [["identifier": pillName, "pid": Int(pill.token.pid), "point": ["x": pill.point.x, "y": pill.point.y]],
                            ["identifier": button.identifier, "pid": Int(target.pid), "point": ["x": place.x, "y": place.y]]],
                "hitTests": hits,
                "note": "Both presses were accepted; the effect was not read. Zoom makes the application fill the screen, Minimize puts its window away with its process running (launch brings it back), and Close closes it. Read a tree to see the result."]
            return try ReceiptSeconds.data(result)
        } catch let failure as CommandFailure {
            throw pressed > 0 || failure.inputSent != .none ? failure : failure.noInputSent()
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            let message = "window failed at stage=\(stage): \(error)"
            throw pressed > 0 ? CommandFailure(.inputOutcomeUnknown, message + " The window controls may have been pressed: read the screen before trying again.", inputSent: .possible)
                : CommandFailure(.transportFailed, message + " Nothing was sent.", inputSent: .none)
        }
    }
}

private extension AccessibilityDisplay.Bounds {
    func contains(_ point: (x: Double, y: Double)) -> Bool {
        point.x >= x && point.x <= x + width && point.y >= y && point.y <= y + height
    }
}
