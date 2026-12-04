import Foundation

/// `window zoom|minimize|close|left|right|top|bottom [--pid <pid>]`: one of an iPad window's own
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
///
/// `left`, `right`, `top` and `bottom` tile the window (the human owner's
/// word of 2026-12-03): Zoom is found as above and sent the show-context-
/// menu action (13), which opens the menu a held Zoom button opens. Its
/// items are SpringBoard's, in no tree, with labels and no identifiers, so
/// they are told apart by place: the column under (or over) Zoom is hit
/// tested for two rows of four items of one size, the upper row is Move &
/// Resize, and its items, ordered from left to right, are Left, Right, Top
/// and Bottom (an iPad simulator in English, 2026-12-03; the order in a
/// right-to-left language has not been seen). The chosen one is pressed by
/// accessibility.
struct WindowControl: Sendable, Equatable {
    static let operation = "window"

    enum Button: String, CaseIterable, Sendable {
        case zoom, minimize, close, left, right, top, bottom
        /// The button's accessibility identifier: Zoom's for a tile.
        var identifier: String {
            switch self {
            case .zoom, .left, .right, .top, .bottom: "Zoom-button"
            case .minimize: "Minimize-button"
            case .close: "Close-button"
            }
        }
        /// Its centre's distance from the window's left edge, in points.
        var offset: Double {
            switch self {
            case .close: 32.5
            case .minimize: 68
            case .zoom, .left, .right, .top, .bottom: 103.5
            }
        }
        /// For a tile, the item's place in the menu's Move & Resize row.
        var tileIndex: Int? {
            switch self {
            case .left: 0
            case .right: 1
            case .top: 2
            case .bottom: 3
            case .zoom, .minimize, .close: nil
            }
        }
    }

    /// The menu's search: hit tests down (then up) Zoom's column, `menuStep`
    /// apart up to `menuReach` away, for items of one size whose shorter side
    /// is at least `itemMinimum` points and longer side at most twice it (so
    /// the section titles and Enter Slide Over are not items); a row is
    /// walked from one of its items at its own width on each side.
    static let menuStep = 24.0
    static let menuReach = 336.0
    static let itemMinimum = 30.0
    static let rowItems = 4

    let button: Button
    let pid: Int32?

    /// Operands: `<zoom|minimize|close|left|right|top|bottom> [pid]`.
    init(_ operands: [String]) throws {
        guard (1...2).contains(operands.count), let button = Button(rawValue: operands[0]) else {
            throw CommandFailure.usage("window takes one of zoom, minimize, close, left, right, top or bottom, and an optional positive --pid. Nothing was sent.")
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

    static let tileExecution = "As for zoom up to Zoom-button answering, which is then sent the show-context-menu action (13) instead of a press: it opens the tiling menu. After a pause, element hit tests down Zoom's column (then up), 24 points apart up to 336 points away, until two rows of items of one size answer in SpringBoard's process; the upper row is Move & Resize. Its items are found by hit tests at the item's width on each side, four or the command fails, and the one at the requested place from the left (left, right, top, bottom) gets one accessibility press. The menu's items have labels and no identifiers, so they are chosen by place, not by words. No touch, no fallback or replay."

    static func plan(_ window: WindowControl, backend: String) -> [String: Any] {
        var plan: [String: Any] = ["backend": backend, "operation": operation, "button": window.button.rawValue, "buttonIdentifier": window.button.identifier,
         "pid": window.pid.map { Int($0) as Any } ?? NSNull(), "deviceLease": "taken (input)", "execution": execution]
        if let index = window.button.tileIndex {
            plan["menuItem"] = ["section": "Move & Resize", "indexFromLeft": index]
            plan["execution"] = tileExecution
        }
        return plan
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
                throw CommandFailure(.targetUnresolved, "\(ApplicationWindow.unplacedText(reason)), so its controls cannot be found. Nothing was sent. \(ApplicationWindow.recoveryText)", inputSent: .none)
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
            var actions: [[String: Any]] = [["identifier": pillName, "pid": Int(pill.token.pid), "point": ["x": pill.point.x, "y": pill.point.y]]]
            var note = "Both presses were accepted; the effect was not read. Zoom makes the application fill the screen, Minimize puts its window away with its process running (launch brings it back), and Close closes it. Read a tree to see the result."
            if let index = button.tileIndex {
                stage = "menu-open"
                pressed = 2
                guard try session.performAction(target, action: .showContextMenu, onSubmission: {}) else {
                    throw CommandFailure(.inputOutcomeUnknown, "\(button.identifier) refused the show-menu action, so the tiling menu did not open. The window controls may still be open: read the screen before trying again.", inputSent: .possible)
                }
                actions.append(["identifier": button.identifier, "pid": Int(target.pid), "point": ["x": place.x, "y": place.y], "action": "show-context-menu"])
                stage = "menu-search"
                pause(Self.openPause)
                try Task.checkCancellation()
                let row = try Self.moveAndResizeRow(session: session, column: place, owner: pill.token.pid, bounds: geometry.bounds, hits: &hits)
                guard row.count == Self.rowItems else {
                    throw CommandFailure(.inputOutcomeUnknown, "The tiling menu was opened, but its Move & Resize row was not found (\(row.count) of \(Self.rowItems) items answered under or over Zoom-button); nothing in it was pressed. The menu may still be open: read the screen before trying again.", inputSent: .possible)
                }
                let item = row[index]
                stage = "item-press"
                pressed = 3
                guard try session.performAction(item.token, action: .press, onSubmission: {}) else {
                    throw CommandFailure(.inputOutcomeUnknown, "The tiling menu's item \(button.rawValue) refused the press. The menu may still be open: read the screen before trying again.", inputSent: .possible)
                }
                var pressedItem: [String: Any] = ["section": "Move & Resize", "indexFromLeft": index, "pid": Int(item.token.pid),
                                                  "point": ["x": item.point.x, "y": item.point.y]]
                if let label = item.label { pressedItem["label"] = label }
                actions.append(pressedItem)
                note = "The show-menu action and the item's press were accepted; the effect was not read. The window takes that half of the screen; with no other window on the screen, iPadOS then shows the Home Screen with the window aside, to choose the app for the other half (tap its icon). Read a tree or a screenshot to see the result; window zoom makes the window fill the screen again."
            } else {
                stage = "button-press"
                pressed = 2
                guard try session.performAction(target, action: .press, onSubmission: {}) else {
                    throw CommandFailure(.inputOutcomeUnknown, "\(button.identifier) refused the press. The window controls may still be open: read the screen before trying again.", inputSent: .possible)
                }
                actions.append(["identifier": button.identifier, "pid": Int(target.pid), "point": ["x": place.x, "y": place.y]])
            }
            try Task.checkCancellation()
            let result: [String: Any] = ["backend": platform.backend, "operation": Self.operation, "device": device, platform.resolvedKey: resolved,
                "button": button.rawValue, "status": "accepted", "effectVerified": false, "coordinateSpace": "device-logical-points",
                "application": guards.applicationJSON(root.pid, centre: foreground, platform: session.selectionPlatform, shown: chosen.shown,
                                                     placedWindow: chosen.placedWindow).merging(["bundleIdentifier": bundle]) { $1 },
                "applicationWindow": ["placed": true, "frame": ["x": frame.x, "y": frame.y, "width": frame.width, "height": frame.height]],
                "pressed": actions, "hitTests": hits, "note": note]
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

extension WindowControl {
    /// A tiling menu's item: what answered, where, and its size.
    struct MenuItem {
        let token: AccessibilityRequest.Token
        let point: (x: Double, y: Double)
        let width: Double
        let height: Double
        let label: String?

        func sameSize(_ other: MenuItem) -> Bool { abs(width - other.width) <= 0.5 && abs(height - other.height) <= 0.5 }
    }

    /// The Move & Resize row of the open tiling menu, ordered from left to
    /// right; fewer than `rowItems` items when it was not found. Only
    /// elements of `owner` (the process that drew the window controls) of an
    /// item's shape count. The column is searched downward first, then
    /// upward, until two items of one size answer at least an item's height
    /// apart: the upper one's row is Move & Resize. The row is then walked at
    /// the item's width on each side. Item frames are used for their size
    /// only; places come from the hit points.
    static func moveAndResizeRow(session: any AccessibilityExchange, column: (x: Double, y: Double), owner: Int32,
                                 bounds: AccessibilityDisplay.Bounds, hits: inout Int) throws -> [MenuItem] {
        func item(at point: (x: Double, y: Double)) throws -> MenuItem? {
            guard bounds.contains(point) else { return nil }
            hits += 1
            guard case .element(let token) = try session.pointHit(x: point.x, y: point.y, container: false), token.pid == owner,
                  case .dictionary(let live) = try session.attributes([3, 21], of: token),
                  let value = live["21"], let frame = (try? AccessibilitySnapshot.rectangle(value)) ?? nil else { return nil }
            let short = min(frame.width, frame.height), long = max(frame.width, frame.height)
            guard short >= itemMinimum, long <= 2 * short else { return nil }
            return MenuItem(token: token, point: point, width: frame.width, height: frame.height,
                            label: live["3"].flatMap(AccessibilityArchiveValue.plainText))
        }
        var found: [MenuItem] = []
        var upper: MenuItem?
        search: for direction in [1.0, -1.0] {
            for step in 1...Int(menuReach / menuStep) {
                let point = (x: column.x, y: column.y + direction * Double(step) * menuStep)
                guard let candidate = try item(at: point), !found.contains(where: { $0.token.objectID == candidate.token.objectID }) else { continue }
                if let partner = found.first(where: { $0.sameSize(candidate) && abs($0.point.y - candidate.point.y) >= 0.9 * min($0.height, $0.width) }) {
                    upper = partner.point.y < candidate.point.y ? partner : candidate
                    break search
                }
                found.append(candidate)
            }
        }
        guard let upper else { return [] }
        var row: [MenuItem] = [upper]
        for offset in (-rowItems...rowItems) where offset != 0 {
            let point = (x: upper.point.x + Double(offset) * upper.width, y: upper.point.y)
            guard let candidate = try item(at: point), candidate.sameSize(upper),
                  !row.contains(where: { $0.token.objectID == candidate.token.objectID }) else { continue }
            row.append(candidate)
        }
        return row.sorted { $0.point.x < $1.point.x }
    }
}

private extension AccessibilityDisplay.Bounds {
    func contains(_ point: (x: Double, y: Double)) -> Bool {
        point.x >= x && point.x <= x + width && point.y >= y && point.y <= y + height
    }
}
