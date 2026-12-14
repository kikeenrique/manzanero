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
        /// The menu's Fill & Arrange row and its last item (the human
        /// owner's word of 2026-12-05, "do all tiles").
        case fill, halves, thirds, quarters
        case slideOver = "slide-over"
        /// The button's accessibility identifier: Zoom's for a menu item.
        var identifier: String {
            switch self {
            case .minimize: "Minimize-button"
            case .close: "Close-button"
            default: "Zoom-button"
            }
        }
        /// Its centre's distance from the window's left edge, in points.
        var offset: Double {
            switch self {
            case .close: 32.5
            case .minimize: 68
            default: 103.5
            }
        }
        /// For a menu item, where it is in Zoom's menu.
        var menuPlace: MenuPlace? {
            switch self {
            case .left: .item(row: 0, index: 0)
            case .right: .item(row: 0, index: 1)
            case .top: .item(row: 0, index: 2)
            case .bottom: .item(row: 0, index: 3)
            case .fill: .item(row: 1, index: 0)
            case .halves: .item(row: 1, index: 1)
            case .thirds: .item(row: 1, index: 2)
            case .quarters: .item(row: 1, index: 3)
            case .slideOver: .slideOver
            case .zoom, .minimize, .close: nil
            }
        }
        /// For a tile to a half, the item's place in the Move & Resize row.
        var tileIndex: Int? {
            if case .item(row: 0, let index)? = menuPlace { return index }
            return nil
        }
    }

    /// A place in Zoom's menu: an item of one of its two rows of four
    /// (Move & Resize above Fill & Arrange), counted from the left, or the
    /// wide item under them (Enter Slide Over).
    enum MenuPlace: Equatable, Sendable {
        case item(row: Int, index: Int)
        case slideOver

        static let sections = ["Move & Resize", "Fill & Arrange"]
        var json: [String: Any] {
            switch self {
            case .item(let row, let index): ["section": Self.sections[row], "indexFromLeft": index]
            case .slideOver: ["section": "Slide Over", "place": "the wide item under the two rows"]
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

    static let buttonNames = Button.allCases.map(\.rawValue).joined(separator: "|")

    /// Operands: `<zoom|minimize|close|left|right|top|bottom|fill|halves|thirds|quarters|slide-over> [pid]`.
    init(_ operands: [String]) throws {
        guard (1...2).contains(operands.count), let button = Button(rawValue: operands[0]) else {
            throw CommandFailure.usage("window takes one of zoom, minimize, close, left, right, top, bottom, fill, halves, thirds, quarters or slide-over, and an optional positive --pid. Nothing was sent.")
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
    /// For a window whose place was not read (`zoom` only): the heights
    /// below the screen's top where its pill is looked for, in order, and
    /// the distance between hit tests along each. The pill is 41 x 22 points
    /// (an iPad simulator, 2026-12-04), so rows 20 points apart and hits 36
    /// apart cannot pass over one whose centre is 20 to 100 points down; the
    /// first row is where a tiled window's pill is.
    static let bandRows: [Double] = [50, 30, 70, 90]
    static let bandStep = 36.0
    /// How far from a point of the pill its edges are looked for.
    static let bandReach = 48.0
    /// After the pill's press: a first pause, then up to `buttonLooks` hit
    /// tests `buttonGap` apart for the button.
    static let openPause = 0.5
    static let buttonLooks = 4
    static let buttonGap = 0.25

    static let focusRefusal = "window is refused on an Apple TV, which has no windows. Nothing was sent."

    static let execution = "The display, the foreground application (or --pid's, with the rules press applies to it), its whole tree and its window's place (read from SpringBoard's card on an iPad simulator, and measured by hit tests on a device and wherever the card does not give it); an application that fills the screen is refused, and one whose window is not placed is refused for every control but zoom, which then looks for the application's pill by element hit tests, first where the application's own elements put the window's top-left corner (up to 8 of them, each answering a hit test at its place in the window, its edges found by more hits), then along the top of the screen (rows 50, 30, 70 and 90 points down, 36 points apart), and measures the pill's centre by more of them. Then, for a placed window, element hit tests down the column 41.5 points in from the window's left edge, 32, 43, 54 and 65 points below its top, until one answers exactly window-controls:<the application's bundle id>; none refuses the command before anything is sent. The application, foreground and display read again, one accessibility press on the pill, then hit tests at the button's place until it answers exactly its identifier (Zoom-button, Minimize-button or Close-button), and one accessibility press on it. Nothing else in SpringBoard is pressed. No touch, no fallback or replay."

    static let tileExecution = "As for zoom up to the pill answering; a window whose place is not read is refused, and so is one so far past the screen's side edge that the menu's rows of items (13 to 227 points from the window's left edge) would not show whole, both before anything is sent. The pill is pressed, and Zoom-button, once it answers, is sent the show-context-menu action (13) instead of a press: it opens Zoom's menu. After a pause, element hit tests down Zoom's column (then up), 24 points apart up to 336 points away, until two rows of items of one size answer in SpringBoard's process: the upper row is Move & Resize (left, right, top, bottom), the lower Fill & Arrange (fill, halves, thirds, quarters). The requested row's items are found by hit tests at the item's width on each side, four or the command fails, and the one at the requested place from the left gets one accessibility press. slide-over presses the one wide item under the lower row, found by hit tests 12 points apart up to 96 points below it, which puts the window into Slide Over or takes it out. The menu's items have labels and no identifiers, so they are chosen by place, not by words; the result gives the pressed item's label. No touch, no fallback or replay."

    static func plan(_ window: WindowControl, backend: String) -> [String: Any] {
        var plan: [String: Any] = ["backend": backend, "operation": operation, "button": window.button.rawValue, "buttonIdentifier": window.button.identifier,
         "pid": window.pid.map { Int($0) as Any } ?? NSNull(), "deviceLease": "taken (input)", "execution": execution]
        if let place = window.button.menuPlace {
            plan["menuItem"] = place.json
            plan["execution"] = tileExecution
        }
        return plan
    }

    /// Where the menu's rows of items start and end, from the window's left
    /// edge (201 to 415 for a window at x 188 on an iPad simulator,
    /// 2026-12-05). The menu does not move to stay on the screen: for a
    /// window at x 558 of 756 its fourth items were cut by the edge, the row
    /// was not found, and the command failed with the menu open
    /// (2026-12-04). So a menu item is refused before anything is sent when
    /// the rows would not show whole.
    static let menuSpan = (left: 13.0, right: 227.0)

    static func cutMenuRefusal(windowX: Double, bounds: AccessibilityDisplay.Bounds) -> String? {
        let left = windowX + menuSpan.left, right = windowX + menuSpan.right
        guard left < bounds.x || right > bounds.x + bounds.width else { return nil }
        return "The window is too far past the screen's side edge for Zoom's menu to show whole: its rows of items would span x \(left) to \(right) on a screen \(bounds.width) points wide, and an item cut by the edge cannot be told from its place. Nothing was sent. window zoom makes the window full screen; make it a window on the screen again and repeat."
    }

    static func noPillRefusal(_ bundle: String, window: AccessibilitySnapshot.Frame, bounds: AccessibilityDisplay.Bounds) -> String {
        let column = window.x + pillOffset
        if column < bounds.x || column > bounds.x + bounds.width {
            return "The controls of \(bundle)'s window at (\(window.x), \(window.y)) are past the screen's side edge: they are \(pillOffset) points in from the window's left edge, at x \(column) on a screen \(bounds.width) points wide. Nothing was sent. window zoom is refused the same way. Drag the window by its top edge, from a point about 12 points below the window's top, until its top-left corner is on the screen, and repeat."
        }
        return "No window controls answered for \(bundle)'s window at (\(window.x), \(window.y)): no hit test down its top-left corner answered \(pillIdentifier(bundle)). An application that hides the status bar or the home indicator shows no window controls, and a window covered at its corner cannot be reached. Nothing was sent."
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
            let guards = DirectAccessibilityAction(guardsFor: Self.operation, by: "identifier", text: "-", pid: pid)
            let foreground = try guards.selectForeground(session: session, geometry: geometry).pid
            let chosen = try guards.chooseProcess(selected: foreground, session: session, focusDriven: geometry.focusDriven,
                                                  unplacedWindow: button == .zoom)
            stage = "application"
            let root = try session.application(pid: chosen.pid)
            stage = "snapshot"
            let raw = try session.snapshot(root)
            let nodes = try AccessibilitySnapshot.normalize(raw, root: root)
            // The application's elements' frames, which are the window's own
            // coordinates while its place is not read.
            var elementFrames: [UInt64: AccessibilitySnapshot.Frame] = [:]
            AccessibilitySession.collectFrames(raw, pid: root.pid, into: &elementFrames)
            var foundBy = "top-band-search"
            guard let bundle = nodes.first?.nativeAttributes?["3003"], !bundle.isEmpty else {
                throw CommandFailure(.targetUnresolved, "The application's bundle identifier was not in its tree, so its window controls cannot be named. Nothing was sent.", inputSent: .none)
            }
            var frame: AccessibilitySnapshot.Frame?
            var unplaced: String?
            switch session.window(pid: root.pid) {
            case .placed(let placed)?: frame = placed
            case .unplaced(let reason)?:
                // Only zoom looks for the controls of a window whose place
                // was not read (the human owner's decision of 2026-12-04):
                // it is the way back to a full screen.
                guard button == .zoom else {
                    throw CommandFailure(.targetUnresolved, "\(ApplicationWindow.unplacedText(reason)), so its controls cannot be found for \(button.rawValue). Nothing was sent. \(ApplicationWindow.recoveryText)", inputSent: .none)
                }
                unplaced = reason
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
            var hits = 0
            var pill: (token: AccessibilityRequest.Token, point: (x: Double, y: Double))?
            // The window's left edge, which the buttons' places are counted from.
            let windowX: Double
            if let frame {
                windowX = frame.x
                for drop in Self.pillDrops {
                    let point = (x: windowX + Self.pillOffset, y: frame.y + drop)
                    guard geometry.bounds.contains(point) else { continue }
                    hits += 1
                    if let answer = try identifier(at: point), answer.identifier == pillName {
                        pill = (answer.token, point)
                        break
                    }
                }
                guard pill != nil else { throw CommandFailure(.targetUnresolved, Self.noPillRefusal(bundle, window: frame, bounds: geometry.bounds), inputSent: .none) }
            } else {
                // A window whose place was not read: its pill is looked for
                // along the screen's top band, where a tiled window's and a
                // window dragged to the top are. Its centre, and with it the
                // window's left edge, is measured by hit tests that answer
                // the pill's identifier, not taken from a frame.
                let bounds = geometry.bounds
                func isPill(_ point: (x: Double, y: Double)) throws -> AccessibilityRequest.Token? {
                    guard bounds.contains(point) else { return nil }
                    hits += 1
                    guard let answer = try identifier(at: point), answer.identifier == pillName else { return nil }
                    return answer.token
                }
                // The pill's edge between a point of it and one `reach` away.
                func edge(from point: (x: Double, y: Double), dx: Double, dy: Double) throws -> Double {
                    var inner = 0.0, outer = Self.bandReach
                    while outer - inner > 0.5 {
                        let middle = (inner + outer) / 2
                        if try isPill((x: point.x + dx * middle, y: point.y + dy * middle)) != nil { inner = middle } else { outer = middle }
                    }
                    return (inner + outer) / 2
                }
                // First where the window in front is, from one of the
                // application's own elements, and the pill at its usual place
                // from there: a window in the middle of the screen is not in
                // the top band (an iPad simulator, 2026-12-05).
                if let origin = try Self.windowOrigin(session: session, pid: root.pid, frames: elementFrames, bounds: bounds, hits: &hits) {
                    for drop in Self.pillDrops {
                        let point = (x: origin.x + Self.pillOffset, y: origin.y + drop)
                        guard let token = try isPill(point) else { continue }
                        pill = (token, point)
                        foundBy = "element-origin"
                        break
                    }
                }
                search: for row in pill == nil ? Self.bandRows : [] {
                    try Task.checkCancellation()
                    var x = bounds.x + Self.bandStep / 2
                    while x < bounds.x + bounds.width {
                        defer { x += Self.bandStep }
                        let point = (x: x, y: bounds.y + row)
                        guard try isPill(point) != nil else { continue }
                        let centreX = try x + (edge(from: point, dx: 1, dy: 0) - edge(from: point, dx: -1, dy: 0)) / 2
                        let middle = (x: centreX, y: point.y)
                        let centre = (x: centreX, y: try point.y + (edge(from: middle, dx: 0, dy: 1) - edge(from: middle, dx: 0, dy: -1)) / 2)
                        guard let token = try isPill(centre) else { continue }
                        pill = (token, centre)
                        break search
                    }
                }
                guard let found = pill else {
                    throw CommandFailure(.targetUnresolved, "\(ApplicationWindow.unplacedText(unplaced ?? "")), and no hit test where its own elements put its top-left corner, nor along the screen's top band, answered \(pillName), so its controls were not found. Nothing was sent. \(ApplicationWindow.recoveryText)", inputSent: .none)
                }
                windowX = found.point.x - Self.pillOffset
            }
            guard let pill else { throw CommandFailure(.targetUnresolved, "No window controls answered for \(bundle). Nothing was sent.", inputSent: .none) }
            if button.menuPlace != nil, let refusal = Self.cutMenuRefusal(windowX: windowX, bounds: geometry.bounds) {
                throw CommandFailure(.targetUnresolved, refusal, inputSent: .none)
            }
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
            let place = (x: windowX + button.offset, y: pill.point.y)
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
            if let menuPlace = button.menuPlace {
                stage = "menu-open"
                pressed = 2
                guard try session.performAction(target, action: .showContextMenu, onSubmission: {}) else {
                    throw CommandFailure(.inputOutcomeUnknown, "\(button.identifier) refused the show-menu action, so the tiling menu did not open. The window controls may still be open: read the screen before trying again.", inputSent: .possible)
                }
                actions.append(["identifier": button.identifier, "pid": Int(target.pid), "point": ["x": place.x, "y": place.y], "action": "show-context-menu"])
                stage = "menu-search"
                pause(Self.openPause)
                try Task.checkCancellation()
                var upperWanted = false
                if case .item(row: 0, _) = menuPlace { upperWanted = true }
                let rows = try Self.menuRows(session: session, column: place, owner: pill.token.pid, bounds: geometry.bounds,
                                             wanted: (upperWanted, !upperWanted), hits: &hits)
                let item: MenuItem
                switch menuPlace {
                case .item(let row, let index):
                    let found = row == 0 ? rows.upper : rows.lower
                    guard found.count == Self.rowItems else {
                        throw CommandFailure(.inputOutcomeUnknown, "The tiling menu was opened, but its \(MenuPlace.sections[row]) row was not found (\(found.count) of \(Self.rowItems) items answered under or over Zoom-button); nothing in it was pressed. The menu may still be open: read the screen before trying again.", inputSent: .possible)
                    }
                    item = found[index]
                case .slideOver:
                    guard rows.lower.count == Self.rowItems,
                          let wide = try Self.wideItem(under: rows.lower, session: session, owner: pill.token.pid, bounds: geometry.bounds, hits: &hits) else {
                        throw CommandFailure(.inputOutcomeUnknown, "The tiling menu was opened, but the wide item under its two rows (Enter Slide Over) was not found; nothing in it was pressed. The menu may still be open: read the screen before trying again.", inputSent: .possible)
                    }
                    item = wide
                }
                stage = "item-press"
                pressed = 3
                guard try session.performAction(item.token, action: .press, onSubmission: {}) else {
                    throw CommandFailure(.inputOutcomeUnknown, "The tiling menu's item \(button.rawValue) refused the press. The menu may still be open: read the screen before trying again.", inputSent: .possible)
                }
                var pressedItem = menuPlace.json.merging(["pid": Int(item.token.pid), "point": ["x": item.point.x, "y": item.point.y]]) { $1 }
                if let label = item.label { pressedItem["label"] = label }
                actions.append(pressedItem)
                note = "The show-menu action and the item's press were accepted; the effect was not read. " + Self.menuNote(menuPlace)
                    + " Read a tree or a screenshot to see the result; window zoom makes the window fill the screen again."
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
                                                     placedWindow: chosen.placedWindow)
                    .filter { !(unplaced != nil && root.pid != foreground) || $0.key == "pid" }
                    .merging(unplaced != nil && root.pid != foreground
                             ? ["selection": "explicit-pid-unplaced-window", "foregroundPid": Int(foreground)] : [:]) { $1 }
                    .merging(["bundleIdentifier": bundle]) { $1 },
                "applicationWindow": frame.map { ["placed": true, "frame": ["x": $0.x, "y": $0.y, "width": $0.width, "height": $0.height]] }
                    ?? ["placed": false, "reason": unplaced ?? "", "controlsFoundBy": foundBy],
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
        try menuRows(session: session, column: column, owner: owner, bounds: bounds, wanted: (true, false), hits: &hits).upper
    }

    /// How many of the application's elements are measured for an origin.
    static let originElements = 8

    /// Where the application's window in front has its top-left corner, from
    /// one of its own elements: an element hit at the screen's centre and
    /// at the window search's grid points answers an element of `pid`, whose
    /// frame in the window's coordinates is known from the tree; its left
    /// and top edges are found on the screen by halving, and its right and
    /// bottom edges must be its width and height away, so an edge that is a
    /// child's or a neighbour's is passed over. The corner is those edges
    /// less the element's place in its window. Nil when none of
    /// `originElements` elements gives one. Only the window in front answers
    /// element hits where windows overlap, so this is that window's corner.
    static func windowOrigin(session: any AccessibilityExchange, pid: Int32, frames: [UInt64: AccessibilitySnapshot.Frame],
                             bounds: AccessibilityDisplay.Bounds, hits: inout Int) throws -> (x: Double, y: Double)? {
        guard !frames.isEmpty else { return nil }
        func object(_ x: Double, _ y: Double) throws -> UInt64? {
            guard bounds.contains((x: x, y: y)) else { return nil }
            hits += 1
            guard case .element(let token) = try session.pointHit(x: x, y: y, container: false), token.pid == pid else { return nil }
            return token.objectID
        }
        var tried: Set<UInt64> = []
        for (px, py) in [(bounds.x + bounds.width / 2, bounds.y + bounds.height / 2)] + WindowPlace.gridPoints(bounds) {
            guard tried.count < originElements else { break }
            try Task.checkCancellation()
            guard let id = try object(px, py), tried.insert(id).inserted, let frame = frames[id],
                  frame.width > 4, frame.height > 4, !(frame.x == 0 && frame.y == 0) else { continue }
            // How far the element reaches from the point, up to `reach`.
            func extent(dx: Double, dy: Double, reach: Double) throws -> Double {
                var inner = 0.0, outer = reach
                while outer - inner > WindowPlace.precision {
                    let middle = (inner + outer) / 2
                    if try object(px + dx * middle, py + dy * middle) == id { inner = middle } else { outer = middle }
                }
                return (inner + outer) / 2
            }
            let left = try px - extent(dx: -1, dy: 0, reach: frame.width + 1)
            guard try object(left + frame.width - 1, py) == id, try object(left + frame.width + 1, py) != id else { continue }
            let top = try py - extent(dx: 0, dy: -1, reach: frame.height + 1)
            guard try object(px, top + frame.height - 1) == id, try object(px, top + frame.height + 1) != id else { continue }
            func half(_ value: Double) -> Double { (value * 2).rounded() / 2 }
            return (half(left - frame.x), half(top - frame.y))
        }
        return nil
    }

    /// What the result says an accepted menu item does.
    static func menuNote(_ place: MenuPlace) -> String {
        switch place {
        case .item(row: 0, _):
            "The window takes that half of the screen; with no other window on the screen, iPadOS then shows the Home Screen with the window aside, to choose the app for the other half (tap its icon)."
        case .item:
            "Fill makes the window fill the screen. Halves puts it at one side and, with no other window on the screen, shows the Home Screen to choose the app for the other side (tap its icon); thirds and quarters arrange the windows on the screen in three columns or four quarters, this one among them. On a screen narrower than the windows' least widths together they overlap, and a window can end with its controls past the screen's edge."
        case .slideOver:
            "The one item puts the window into Slide Over, at the screen's side over the others, or takes a Slide Over window out again, back to where it was: the pressed item's label says which."
        }
    }

    /// An element of `owner` at a point with its live frame and label, nil
    /// off the screen or for another process's.
    private static func menuElement(at point: (x: Double, y: Double), session: any AccessibilityExchange, owner: Int32,
                                    bounds: AccessibilityDisplay.Bounds, hits: inout Int) throws -> MenuItem? {
        guard bounds.contains(point) else { return nil }
        hits += 1
        guard case .element(let token) = try session.pointHit(x: point.x, y: point.y, container: false), token.pid == owner,
              case .dictionary(let live) = try session.attributes([3, 21], of: token),
              let value = live["21"], let frame = (try? AccessibilitySnapshot.rectangle(value)) ?? nil else { return nil }
        return MenuItem(token: token, point: point, width: frame.width, height: frame.height,
                        label: live["3"].flatMap(AccessibilityArchiveValue.plainText))
    }

    /// The menu's wide item under its lower row (Enter Slide Over, 224 x 38
    /// points 9 under a row of 53.5 x 51.5 items on an iPad simulator,
    /// 2026-12-05): the first element of `owner` under the row's second
    /// item, looked for every `wideStep` points up to `wideReach` below it,
    /// that is at least three items wide and no taller than one. The menu's
    /// panel and its dismiss area, which answer around it, are as tall as
    /// the window and are passed over.
    /// Whether `found` has the wide item's shape beside a row's item: its
    /// long side at least three items, its short side no more than one. By
    /// sides, not by width and height: with the interface in landscape the
    /// menu's live frames are in the panel's portrait points, so the item
    /// answered 38 wide and 224 tall on an iPad simulator (2026-12-09) and
    /// was not found, the menu left open.
    static func isWide(_ found: MenuItem, beside anchor: MenuItem) -> Bool {
        let long = max(found.width, found.height), short = min(found.width, found.height)
        let item = max(anchor.width, anchor.height)
        return long >= 3 * item && short >= itemMinimum && short <= item
    }
    static let wideStep = 12.0
    static let wideReach = 96.0
    static func wideItem(under row: [MenuItem], session: any AccessibilityExchange, owner: Int32,
                         bounds: AccessibilityDisplay.Bounds, hits: inout Int) throws -> MenuItem? {
        guard row.count > 1 else { return nil }
        let anchor = row[1]
        for step in 1...Int(wideReach / wideStep) {
            let point = (x: anchor.point.x, y: anchor.point.y + anchor.height / 2 + Double(step) * wideStep)
            guard let found = try menuElement(at: point, session: session, owner: owner, bounds: bounds, hits: &hits),
                  !row.contains(where: { $0.token.objectID == found.token.objectID }),
                  Self.isWide(found, beside: anchor) else { continue }
            return found
        }
        return nil
    }

    /// Both rows of the open tiling menu, each ordered from left to right:
    /// Move & Resize above Fill & Arrange. A row has fewer than `rowItems`
    /// items when it was not found whole.
    static func menuRows(session: any AccessibilityExchange, column: (x: Double, y: Double), owner: Int32, bounds: AccessibilityDisplay.Bounds,
                         wanted: (upper: Bool, lower: Bool) = (true, true), hits: inout Int) throws -> (upper: [MenuItem], lower: [MenuItem]) {
        func item(at point: (x: Double, y: Double)) throws -> MenuItem? {
            guard let found = try menuElement(at: point, session: session, owner: owner, bounds: bounds, hits: &hits) else { return nil }
            let short = min(found.width, found.height), long = max(found.width, found.height)
            guard short >= itemMinimum, long <= 2 * short else { return nil }
            return found
        }
        var found: [MenuItem] = []
        var upper: MenuItem?, lower: MenuItem?
        search: for direction in [1.0, -1.0] {
            for step in 1...Int(menuReach / menuStep) {
                let point = (x: column.x, y: column.y + direction * Double(step) * menuStep)
                guard let candidate = try item(at: point), !found.contains(where: { $0.token.objectID == candidate.token.objectID }) else { continue }
                if let partner = found.first(where: { $0.sameSize(candidate) && abs($0.point.y - candidate.point.y) >= 0.9 * min($0.height, $0.width) }) {
                    (upper, lower) = partner.point.y < candidate.point.y ? (partner, candidate) : (candidate, partner)
                    break search
                }
                found.append(candidate)
            }
        }
        // A row from one of its items, at the item's width on each side.
        func walk(_ start: MenuItem?) throws -> [MenuItem] {
            guard let start else { return [] }
            var row: [MenuItem] = [start]
            for offset in (-rowItems...rowItems) where offset != 0 {
                let point = (x: start.point.x + Double(offset) * start.width, y: start.point.y)
                guard let candidate = try item(at: point), candidate.sameSize(start),
                      !row.contains(where: { $0.token.objectID == candidate.token.objectID }) else { continue }
                row.append(candidate)
            }
            return row.sorted { $0.point.x < $1.point.x }
        }
        return (wanted.upper ? try walk(upper) : [], wanted.lower ? try walk(lower) : [])
    }
}

private extension AccessibilityDisplay.Bounds {
    func contains(_ point: (x: Double, y: Double)) -> Bool {
        point.x >= x && point.x <= x + width && point.y >= y && point.y <= y + height
    }
}
