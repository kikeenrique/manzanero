import AppleDeviceBridge
import Foundation

/// The simulator carrier for accessibility requests: the same
/// `AccessibilityRequest` archives the physical DTX session sends, handed to
/// CoreSimulator one at a time, and the same `AccessibilityResponse` decoding
/// and matching. Differences from the physical session, all deliberate:
///
/// - no subscription, so `start` only opens the session and `close` reports
///   `notApplicable`;
/// - the foreground process is the frontmost application (request type 4),
///   because a display-centre hit over an empty area fails on the simulator;
///   when the simulator names none (no result, or a refused request) the
///   process under the display centre, as on a phone;
/// - as on a phone, the centre hit that selects a process asks with client
///   type 2 (container) and element hits with type 0: type 2 at a row's
///   centre answered with an outer container on iPhone Duo and Apple TV.
///
/// Synchronous and single-owner like `AccessibilitySession`; any failure
/// closes it.
final class SimulatorAccessibilitySession: AccessibilityValueSetting {
    /// Sends one request archive and returns the response archive. As with
    /// the DTX session, an action counts as submitted from just before the
    /// carrier runs, so any carrier failure after that is an unknown outcome.
    typealias Carrier = (_ request: Data, _ timeout: Duration) throws -> Data

    let platform = AccessibilityPlatform.simulator
    private enum State { case new, active, closed }
    private let carrier: Carrier
    private let now: () -> ContinuousClock.Instant
    private let cancelled: () -> Bool
    private let deadline: ContinuousClock.Instant
    private let requestTimeout: Duration
    private var state = State.new
    private var busy = false
    private(set) var requests = 0
    /// Blocks for at most the given chunk (10 ms in production); injectable
    /// so tests never wait.
    private let sleep: (Duration) -> Void

    init(carrier: @escaping Carrier, lifetime: Duration = .seconds(30), requestTimeout: Duration = .seconds(5),
         now: @escaping () -> ContinuousClock.Instant = { ContinuousClock.now },
         cancelled: @escaping () -> Bool = { Task.isCancelled },
         sleep: @escaping (Duration) -> Void = { Thread.sleep(forTimeInterval: Double($0.components.attoseconds) / 1e18 + Double($0.components.seconds)) }) {
        self.carrier = carrier
        self.now = now
        self.cancelled = cancelled
        self.requestTimeout = requestTimeout
        self.sleep = sleep
        deadline = now().advanced(by: lifetime)
    }

    /// Waits in 10 ms chunks; cancellation or the session deadline ends it
    /// and closes the session.
    private func pause(_ duration: Duration) throws {
        let end = now().advanced(by: duration)
        while now() < end {
            if cancelled() { _ = close(); throw CancellationError() }
            guard now() < deadline else { _ = close(); throw invalid("deadline exceeded; session must close") }
            sleep(min(.milliseconds(10), now().duration(to: end)))
        }
    }

    func start() throws {
        guard state == .new, !busy else { throw invalid("session already started or closed") }
        if cancelled() { _ = close(); throw CancellationError() }
        state = .active
    }

    func application(pid: Int32) throws -> AccessibilityRequest.Token {
        try AccessibilityResponse.token(exchange(AccessibilityRequest.application(pid: pid), expected: .application(pid: pid)))
    }

    func hit(x: Double, y: Double) throws -> AccessibilityRequest.Token {
        try hit(x: x, y: y, container: false)
    }

    func hit(x: Double, y: Double, container: Bool) throws -> AccessibilityRequest.Token {
        let point = hitMapping?.native(x, y) ?? (x, y)
        do {
            return try AccessibilityResponse.token(exchange(AccessibilityRequest.hit(x: point.0, y: point.1, container: container,
                                                                                     displayId: hitMapping?.displayId ?? 0), expected: .hit))
        } catch let failure as CommandFailure {
            // A refused hit in an application whose window place is unknown:
            // say why the point missed. The failure itself is unchanged.
            guard let pid = lastSnapshotPID, case .unplaced(let reason)? = windows[pid]?.window else { throw failure }
            let text = failure.description.hasSuffix(".") ? failure.description : failure.description + "."
            throw CommandFailure(failure.code, text + " " + ApplicationWindow.unplacedText(reason) + ", so a hit test at an element's centre asks about another point. "
                + "A tap at a point from a screenshot acts without the lookup.", inputSent: failure.inputSent)
        }
    }

    func pointHit(x: Double, y: Double, container: Bool) throws -> PointHit {
        let point = hitMapping?.native(x, y) ?? (x, y)
        do {
            let result = try exchange(AccessibilityRequest.hit(x: point.0, y: point.1, container: container,
                                                              displayId: hitMapping?.displayId ?? 0), expected: .hit, keepRefusedHit: true)
            return .element(try AccessibilityResponse.token(result))
        } catch RefusedHit.code(let code) {
            return .refused(code: code)
        }
    }

    /// Hit points arrive in interface points (the tree's frames); the
    /// simulator answers hit tests in native portrait points (measured in
    /// landscape). Set from the latest display read; nil sends them unchanged.
    var hitMapping: SimulatorHitMapping?

    /// The frontmost application, or nil when the simulator names none: a
    /// reply with no result, or a whole reply refusing the request (an error
    /// with no notification; errors 17 and 18 in the first seconds after a
    /// boot of the iPhone Duo simulator), read by
    /// `AccessibilityResponse.namesNoFrontmost` as the device session reads
    /// it. Either leaves the session usable; any other failure closes it.
    func frontmost() throws -> AccessibilityRequest.Token? {
        let result = try exchange(AccessibilityRequest.frontmost(displayId: hitMapping?.displayId ?? 0), expected: .frontmost,
                                  keepsFrontmostAbsence: true)
        return result == .null ? nil : try AccessibilityResponse.token(result)
    }

    /// How each foreground selection was made, in order.
    private(set) var selections: [String] = []

    /// The frontmost application; when the simulator names none (no result
    /// for minutes after a fresh boot, on the Home Screen and in apps alike,
    /// or a refused frontmost request in its first seconds), the element
    /// under the display centre, hit-tested with client type 2. A named
    /// frontmost application is taken first; the selection fails only when
    /// the centre hit is refused too (`notAnswering`).
    func foregroundProcess(_ display: AccessibilityDisplay) throws -> AccessibilityRequest.Token {
        if let token = try frontmost() {
            selections.append("frontmost")
            return token
        }
        selections.append("centre-hit")
        switch try pointHit(x: display.center.x, y: display.center.y, container: true) {
        case .element(let token): return token
        case .refused(let code):
            _ = close()
            throw Self.notAnswering(code)
        }
    }

    /// No frontmost application (no result, or a refused frontmost request)
    /// and a refused container hit at the screen centre: what a simulator
    /// answers while its accessibility is not up yet, in the first seconds
    /// after a boot (the iPhone Duo simulator, 2026-12-11 and 2026-12-12:
    /// error 8 then, while a screenshot showed the Home Screen; a read some
    /// seconds later answered). The code is the centre hit's.
    static func notAnswering(_ code: Int64) -> CommandFailure {
        CommandFailure(.transportFailed, "The simulator named no frontmost application and refused the hit test at the screen centre (error \(code)), "
            + "so no process could be selected. A simulator answers so while its accessibility is not up yet, as in the first seconds after a boot, "
            + "although a screenshot already shows the screen; a later read may answer. Nothing was sent.", inputSent: .none)
    }

    /// The shallower depth retried when a full-depth snapshot comes back empty.
    /// Measured on the iPhone 17e Home Screen: depth 10 answered in about 2 s
    /// and included the page's icons and the dock; depth 12 and deeper came
    /// back empty after the roughly three-second budget.
    static let shallowDepth = 10
    /// After an empty snapshot the app keeps answering every snapshot empty,
    /// at once, for several seconds (it is still building the abandoned one).
    /// The shallow request is therefore repeated once a second for at most
    /// this long; each empty answer costs about a millisecond.
    static let shallowRetryWindow: Duration = .seconds(12)

    /// Processes whose full-depth snapshot came back empty in this session;
    /// later snapshots of them use the shallow depth directly.
    private(set) var shallowPIDs: Set<Int32> = []
    /// Seconds spent waiting for the shallow retry, in total.
    private(set) var shallowWait: Duration = .zero

    /// Processes whose hosted snapshot this session has already read twice.
    private(set) var placedPIDs: Set<Int32> = []

    /// A process shown inside another's view, a web page in an app's
    /// `WKWebView`, answers its snapshot rooted at the host's remote element.
    /// The first snapshot any client reads of such a process has frames
    /// relative to the web view, not to the screen; from the next read on they
    /// are in screen points, however long after the page appeared the first
    /// read came (the probe's inset web view on an iOS 27.2 simulator,
    /// 2026-11-22: "Top button" at (12, 95), then (52, 249)). Safari's web
    /// view starts at the screen's corner, where both reads agree. So the
    /// first hosted snapshot of a process in a session is read again and the
    /// second one is used.
    func snapshot(_ token: AccessibilityRequest.Token) throws -> AccessibilityArchiveValue {
        var snapshot = try hostedSnapshot(token)
        lastSnapshotPID = token.pid
        if !readHomeScreen { readHomeScreen = Self.showsHomeScreen(snapshot) }
        // A window in the panel's portrait points under a turned interface
        // (a system alert on an iPad in landscape), as on a device.
        if let hitMapping { snapshot = TurnedWindows.turning(snapshot, display: hitMapping, moved: &turnedElements) }
        return readsWindowPlaces ? try placingWindow(snapshot, root: token) : snapshot
    }

    /// Whether a snapshot this session read was SpringBoard's with its Home
    /// Screen window in it.
    private(set) var readHomeScreen = false

    /// A SpringBoard snapshot (bundle attribute 3003 on its root) with a
    /// record of class `SBHomeScreenWindow` (attribute 5003) in it.
    static func showsHomeScreen(_ snapshot: AccessibilityArchiveValue) -> Bool {
        guard case .dictionary(let root) = snapshot, case .dictionary(let attributes)? = root["UIAccessibilitySnapshotKeyAttributes"],
              attributes["3003"] == .string("com.apple.springboard") else { return false }
        func holdsWindow(_ value: AccessibilityArchiveValue) -> Bool {
            guard case .dictionary(let record) = value else { return false }
            if case .dictionary(let fields)? = record["UIAccessibilitySnapshotKeyAttributes"], fields["5003"] == .string("SBHomeScreenWindow") { return true }
            guard case .array(let children)? = record["UIAccessibilitySnapshotKeyChildren"] else { return false }
            return children.contains { holdsWindow($0) }
        }
        return holdsWindow(snapshot)
    }

    /// Elements whose frames `TurnedWindows` moved, by process.
    private var turnedElements: [Int32: Set<UInt64>] = [:]

    private func hostedSnapshot(_ token: AccessibilityRequest.Token) throws -> AccessibilityArchiveValue {
        let first = try rawSnapshot(token)
        guard !placedPIDs.contains(token.pid) else { return first }
        placedPIDs.insert(token.pid)
        // The root's process reference only: no visibility is read here.
        guard (try? AccessibilitySnapshot.normalize(first, root: token, unreadVisibility: true).first?.externalProcessReference) == true else { return first }
        return try rawSnapshot(token)
    }

    // MARK: - Applications in windows (an iPad's Windowed Apps, Stage Manager)

    /// Set for an iPad simulator only, where windowed applications were
    /// measured (iOS 27.2, 2026-11-28): every other simulator, and every
    /// physical route, reads snapshots exactly as before.
    var readsWindowPlaces = false
    var placesWindows: Bool { readsWindowPlaces }
    /// Whether a window's place is read from SpringBoard's card first (an
    /// iPad simulator). Where it is not, or where the card does not give the
    /// place, the window is measured by hit tests as a device's is
    /// (`WindowPlace`): an iPhone Duo simulator's split view panes, and an
    /// iPad's windows once SpringBoard refuses its snapshot or shows two
    /// cards for the application.
    var readsCards = true

    /// Reads the display and updates `hitMapping`, for a command that has
    /// not read it: a `tree` or `wait` with `--pid` skips the foreground
    /// selection, which is where the display is otherwise read, and without
    /// the mapping no window could be placed. Called once, by the first
    /// snapshot that needs it, so such a command places a window exactly as
    /// it does without `--pid`.
    var readsDisplay: (() throws -> Void)?

    private struct WindowRecord {
        let window: ApplicationWindow
        /// Whether the place was measured by hit tests, not read from the card.
        var byHits = false
        /// The application root's frame the window was read for: a later
        /// snapshot with another root size reads the place again.
        let rootSize: (Double, Double)
        /// Elements whose frames were moved onto the screen: their live
        /// frame attribute (21) is moved the same way.
        var moved: Set<UInt64> = []
    }
    private var windows: [Int32: WindowRecord] = [:]
    /// The windows of an application measured as full screen although one
    /// of them is smaller than the display: not measured again while its
    /// windows are the same.
    private var fullScreenWindows: [Int32: [AccessibilitySnapshot.Frame?]] = [:]
    private var lastSnapshotPID: Int32?

    func window(pid: Int32) -> ApplicationWindow? { windows[pid]?.window }

    /// As the device session's: where a place measured by hit tests is
    /// kept for the next command, and read back to be confirmed.
    var windowMemory: (places: WindowPlaceMemory, device: String)?
    private var confirmedWindows: Set<Int32> = []
    func windowConfirmed(pid: Int32) -> Bool { confirmedWindows.contains(pid) }

    /// Every application this session found in a window, for results.
    var windowsJSON: [String: Any] {
        Dictionary(uniqueKeysWithValues: windows.map { (String($0.key), $0.value.window.json(byHits: $0.value.byHits, confirmed: confirmedWindows.contains($0.key))) })
    }

    /// An application's snapshot with its window's elements moved onto the
    /// screen, when it runs in a window smaller than the screen.
    ///
    /// Measured on an iPad simulator (iOS 27.2, 2026-11-28), in portrait and
    /// landscape, with the window in two places: each of the application's
    /// own windows (the root's children: `UIWindow`, `UITextEffectsWindow`)
    /// is at (0, 0) with the window's size, and its elements' frames, in
    /// snapshots and in the live frame attribute, are in that window's
    /// coordinates; a screen-sized window of the same process (the software
    /// keyboard's `UIRemoteKeyboardWindow`) is in screen points; the root's
    /// own frame is the window's size in the display's native orientation;
    /// hit tests take screen points and answer the element drawn there. The
    /// window's place is in SpringBoard's tree: one element per scene with
    /// the identifier `card:<bundle id>:sceneID:<scene>`, framed in native
    /// portrait points (the hit tests' space), which the hit mapping turns
    /// into interface points. A window behind another is drawn scaled and
    /// its card is smaller than the window: no window matches it then. Under
    /// Stage Manager (2026-11-28) the cards are the same, except that the
    /// card of the window in front reads not visible, so visibility is not
    /// read.
    ///
    /// The place is read once per session and application (again when the
    /// root's size changes). Nothing is inferred: without exactly one card
    /// for the application whose size is that of one of its windows, the
    /// snapshot is returned unchanged and the window is `unplaced`.
    private func placingWindow(_ snapshot: AccessibilityArchiveValue, root token: AccessibilityRequest.Token) throws -> AccessibilityArchiveValue {
        if hitMapping?.interfaceSize == nil, let readsDisplay { try readsDisplay() }
        guard let mapping = hitMapping, let display = mapping.interfaceSize,
              case .dictionary(var root) = snapshot, let element = root["UIAccessibilitySnapshotKeyElement"],
              let rootToken = try? AccessibilityResponse.token(element), rootToken.isApplicationElement, rootToken.pid == token.pid,
              case .dictionary(var attributes) = root["UIAccessibilitySnapshotKeyAttributes"],
              let rootFrame = Self.frame(attributes["2003"]), rootFrame.x == 0, rootFrame.y == 0, rootFrame.width > 0, rootFrame.height > 0,
              case .array(var children) = root["UIAccessibilitySnapshotKeyChildren"] else { return snapshot }
        // The display's size, either way round: a root can report its sides unrotated.
        func fillsDisplay(_ frame: AccessibilitySnapshot.Frame) -> Bool {
            abs(min(frame.width, frame.height) - min(display.0, display.1)) <= 0.5
                && abs(max(frame.width, frame.height) - max(display.0, display.1)) <= 0.5
        }
        // The application's own windows: the root's children at (0, 0).
        let windowFrames = children.map { child -> AccessibilitySnapshot.Frame? in
            guard case .dictionary(let record) = child, case .dictionary(let fields) = record["UIAccessibilitySnapshotKeyAttributes"],
                  let frame = Self.frame(fields["2003"]), frame.x == 0, frame.y == 0 else { return nil }
            return frame
        }
        // A full-screen application: its root is the display's size and so
        // are its windows. A root of the display's size does not say so by
        // itself: Settings and Safari in a split view pane of an iPhone Duo
        // simulator report the display (669 x 951) with windows of the
        // pane's size (469 x 669) under it, their frames in the pane's own
        // coordinates (2026-12-05). So under such a root a window smaller
        // than the display has the place measured as any window's is, and
        // the application is full screen only when the place read is the
        // display's.
        let rootFills = fillsDisplay(rootFrame)
        guard !rootFills || (windowFrames.contains(where: { $0.map { $0.width > 0 && $0.height > 0 && !fillsDisplay($0) } ?? false })
                             && fullScreenWindows[token.pid] != windowFrames) else {
            windows[token.pid] = nil
            return snapshot
        }
        let window: ApplicationWindow
        var byHits = false
        if let known = windows[token.pid], known.rootSize == (rootFrame.width, rootFrame.height) {
            window = known.window
            byHits = known.byHits
        } else {
            (window, byHits) = try readWindowPlace(pid: token.pid, bundle: attributes["3003"].flatMap(AccessibilityArchiveValue.plainText),
                                         sizes: windowFrames.compactMap { $0 },
                                         elementFrames: Self.windowElementFrames(snapshot, pid: token.pid), mapping: mapping, display: display)
        }
        // Under a root of the display's size, a place that is the display's
        // too is a full-screen application with a smaller window of its own
        // at the origin: nothing to move and no window to report.
        if rootFills, case .placed(let place) = window, place.x == 0, place.y == 0, fillsDisplay(place) {
            fullScreenWindows[token.pid] = windowFrames
            windows[token.pid] = nil
            return snapshot
        }
        var record = WindowRecord(window: window, byHits: byHits, rootSize: (rootFrame.width, rootFrame.height))
        guard case .placed(let place) = window else {
            windows[token.pid] = record
            return snapshot
        }
        for (index, frame) in windowFrames.enumerated() {
            guard let frame, abs(frame.width - place.width) <= 0.5, abs(frame.height - place.height) <= 0.5 else { continue }
            children[index] = Self.moving(children[index], dx: place.x, dy: place.y, pid: token.pid, moved: &record.moved)
        }
        windows[token.pid] = record
        root["UIAccessibilitySnapshotKeyChildren"] = .array(children)
        attributes["2003"] = Self.rectangleValue(place)
        root["UIAccessibilitySnapshotKeyAttributes"] = .dictionary(attributes)
        return .dictionary(root)
    }

    /// The application's elements' frames in the window's own coordinates,
    /// by accessibility object identifier.
    private static func windowElementFrames(_ snapshot: AccessibilityArchiveValue, pid: Int32) -> [UInt64: AccessibilitySnapshot.Frame] {
        var frames: [UInt64: AccessibilitySnapshot.Frame] = [:]
        AccessibilitySession.collectFrames(snapshot, pid: pid, into: &frames)
        return frames
    }

    /// The window's place and whether hit tests measured it. SpringBoard's
    /// card is read first where `readsCards` says so; when it does not give
    /// the place (no card or two, a card of another size, a snapshot
    /// SpringBoard refuses or returns empty), or with
    /// MANZANERO_WINDOW_PLACE=hits, the window is measured by hit tests, the
    /// device's way (`WindowPlace`), which refuses what it cannot tell.
    private func readWindowPlace(pid: Int32, bundle: String?, sizes: [AccessibilitySnapshot.Frame],
                                 elementFrames: @autoclosure () -> [UInt64: AccessibilitySnapshot.Frame],
                                 mapping: SimulatorHitMapping, display: (Double, Double)) throws -> (ApplicationWindow, byHits: Bool) {
        var card: ApplicationWindow?
        if readsCards, ProcessInfo.processInfo.environment["MANZANERO_WINDOW_PLACE"] != "hits" {
            let read = try readCard(pid: pid, bundle: bundle, sizes: sizes, mapping: mapping, display: display)
            if case .placed = read { return (read, false) }
            card = read
        }
        let bounds = AccessibilityDisplay.Bounds(x: 0, y: 0, width: display.0, height: display.1)
        let elementFrames = elementFrames()
        let read = try WindowPlace.place(pid: pid, bounds: bounds, windowSizes: sizes.map { ($0.width, $0.height) },
                                         remembered: windowMemory?.places.reading(device: windowMemory!.device, pid: pid), answers: { x, y in
            guard case .element(let answer) = try pointHit(x: x, y: y, container: true) else { return nil }
            return answer.pid
        }, element: { [self] x, y in
            // The application's own element at the point, as a device's
            // session reads it: for a window whose top is hidden or that
            // runs past the screen's side edge.
            guard case .element(let answer) = try pointHit(x: x, y: y, container: false), answer.pid == pid else { return nil }
            return elementFrames[answer.objectID]
        }, divider: { [self] x, y in
            guard x >= bounds.x, x < bounds.x + bounds.width, y >= bounds.y, y < bounds.y + bounds.height else { return false }
            guard case .element(let answer) = try pointHit(x: x, y: y, container: false), answer.pid != pid,
                  case .dictionary(let live) = try attributes([25], of: answer) else { return false }
            return live["25"].flatMap(AccessibilityArchiveValue.plainText) == WindowPlace.dividerIdentifier
        })
        let measured = read.window
        if read.confirmed { confirmedWindows.insert(pid) } else { confirmedWindows.remove(pid) }
        windowMemory?.places.remember(read.reading, device: windowMemory!.device, pid: pid)
        if case .unplaced(let why) = measured, case .unplaced(let cardWhy)? = card {
            return (.unplaced("\(cardWhy); by hit tests: \(why)"), true)
        }
        return (measured, true)
    }

    /// The window's place from SpringBoard's card for the application, or
    /// why not. A request SpringBoard refuses is a reason, not a failure: the
    /// session stays open for the hit measurement.
    private func readCard(pid: Int32, bundle: String?, sizes: [AccessibilitySnapshot.Frame],
                          mapping: SimulatorHitMapping, display: (Double, Double)) throws -> ApplicationWindow {
        guard let bundle, !bundle.isEmpty else { return .unplaced("the application's root names no bundle identifier") }
        // SpringBoard answers a container hit where no application window
        // is: one corner of the screen at least, since the window is smaller.
        let corners = [(1.0, 1.0), (display.0 - 1, 1.0), (1.0, display.1 - 1), (display.0 - 1, display.1 - 1)]
        var tried: Set<Int32> = [pid]
        var refused: Int64?
        for (x, y) in corners {
            guard case .element(let answer) = try pointHit(x: x, y: y, container: true) else { continue }
            let process = answer.pid
            guard tried.insert(process).inserted else { continue }
            let application = try self.application(pid: process)
            let snapshot: AccessibilityArchiveValue
            do {
                snapshot = try exchange(AccessibilityRequest.snapshot(application), expected: .snapshot(application),
                                        keepOpenOnEmptySnapshot: true, keepRefusal: true)
            } catch SnapshotEmpty.empty {
                return .unplaced("SpringBoard's snapshot came back empty")
            } catch RefusedRequest.code(let code) {
                // Seen once three windows were arranged side by side on an
                // iPad, and on an iPhone Duo in split view.
                refused = code
                continue
            }
            let nodes = try AccessibilitySnapshot.normalize(snapshot, root: application, maxNodes: TreeBound.maximumNodes, truncating: true).nodes
            guard nodes.first?.nativeAttributes?["3003"] == "com.apple.springboard" else { continue }
            return Self.window(from: nodes, bundle: bundle, sizes: sizes, mapping: mapping)
        }
        if let refused { return .unplaced("the snapshot of a process at a screen corner was refused (error \(refused)), so SpringBoard's tree was not read") }
        return .unplaced("no corner of the screen answered SpringBoard, so its tree was not reached")
    }

    /// The application's window from SpringBoard's nodes: its one card, in
    /// interface points, if its size is that of one of the application's windows.
    static func window(from springBoard: [AccessibilitySnapshot.Node], bundle: String, sizes: [AccessibilitySnapshot.Frame],
                       mapping: SimulatorHitMapping) -> ApplicationWindow {
        let prefix = "card:\(bundle):sceneID:"
        var cards: [String: AccessibilitySnapshot.Frame] = [:]
        var differing = false
        // Whatever the card's visibility: under Stage Manager the card of the
        // window in front reads not visible (with the window's frame) and
        // the cards behind it visible (scaled); in Windowed Apps the card of
        // a window alone read visible. The size check below is the guard.
        for node in springBoard {
            guard case .string(let identifier)? = node.identifier, identifier.hasPrefix(prefix), let frame = node.frame else { continue }
            if let seen = cards[identifier], seen != frame { differing = true }
            cards[identifier] = frame
        }
        guard !differing, cards.count == 1, let native = cards.first?.value else {
            return .unplaced(cards.isEmpty ? "SpringBoard shows no card for \(bundle)" : "SpringBoard shows \(cards.count) cards for \(bundle) or differing frames for one")
        }
        let a = mapping.interface(native.x, native.y), b = mapping.interface(native.x + native.width, native.y + native.height)
        // To a thousandth of a point: the turn's arithmetic leaves 77.99999…
        func round(_ value: Double) -> Double { (value * 1000).rounded() / 1000 }
        let place = AccessibilitySnapshot.Frame(x: round(min(a.0, b.0)), y: round(min(a.1, b.1)),
                                                width: round(abs(a.0 - b.0)), height: round(abs(a.1 - b.1)))
        guard sizes.contains(where: { abs($0.width - place.width) <= 0.5 && abs($0.height - place.height) <= 0.5 }) else {
            return .unplaced("SpringBoard's card for \(bundle) is \(place.width) x \(place.height) points and no window of the application has that size; a window behind another is drawn scaled")
        }
        return .placed(place)
    }

    /// A record and its subtree with every frame moved by (dx, dy); the
    /// application's elements among them are noted in `moved`.
    static func moving(_ value: AccessibilityArchiveValue, dx: Double, dy: Double, pid: Int32, moved: inout Set<UInt64>) -> AccessibilityArchiveValue {
        guard case .dictionary(var record) = value else { return value }
        if let element = record["UIAccessibilitySnapshotKeyElement"], let token = try? AccessibilityResponse.token(element), token.pid == pid {
            moved.insert(token.objectID)
        }
        if case .dictionary(var fields) = record["UIAccessibilitySnapshotKeyAttributes"], let frame = frame(fields["2003"]) {
            fields["2003"] = rectangleValue(AccessibilitySnapshot.Frame(x: frame.x + dx, y: frame.y + dy, width: frame.width, height: frame.height))
            record["UIAccessibilitySnapshotKeyAttributes"] = .dictionary(fields)
        }
        if case .array(let children) = record["UIAccessibilitySnapshotKeyChildren"] {
            record["UIAccessibilitySnapshotKeyChildren"] = .array(children.map { moving($0, dx: dx, dy: dy, pid: pid, moved: &moved) })
        }
        return .dictionary(record)
    }

    /// A frame attribute's rectangle; nil when absent, null or not a rectangle.
    private static func frame(_ value: AccessibilityArchiveValue?) -> AccessibilitySnapshot.Frame? {
        guard let value, value != .null else { return nil }
        return (try? AccessibilitySnapshot.rectangle(value)) ?? nil
    }

    /// The native NSValue rectangle spelling `AccessibilitySnapshot.rectangle` reads.
    static func rectangleValue(_ frame: AccessibilitySnapshot.Frame) -> AccessibilityArchiveValue {
        .object(className: "NSValue", fields: ["NS.rectval": .string("{{\(frame.x), \(frame.y)}, {\(frame.width), \(frame.height)}}")])
    }

    /// An empty snapshot that took at least this long to come back ran into
    /// the simulator's time budget (about three seconds); one that came back
    /// sooner is the application still busy with a snapshot it abandoned.
    static let budgetAnswer: Duration = .seconds(1)
    /// Answers without the visibility attribute that took the budget and
    /// are asked again, per read: the first one waited behind the snapshot
    /// the application abandoned (`rawSnapshot`).
    static let staleBudgetAnswers = 1
    /// Processes whose snapshot is read without the visibility attribute in
    /// this session, each element's visibility read live instead.
    private(set) var liveVisibilityPIDs: Set<Int32> = []
    /// Processes whose snapshot exceeded the budget without the visibility
    /// attribute too: they are read shallower.
    private var visibilityOverBudget: Set<Int32> = []
    /// Live visibility reads made to complete such snapshots.
    private(set) var liveVisibilityReads = 0

    /// A snapshot read without the visibility attribute, with each
    /// element's live visibility (attribute 32, which the press guards
    /// already compare with the snapshot's) written where the snapshot
    /// would have carried it. An element that refuses the read keeps no
    /// visibility, which every reader takes as unknown.
    ///
    /// While the session defers visibility (`defersVisibility`), nothing is
    /// read here: each such element is marked unread instead
    /// (`AccessibilitySnapshot.unreadVisibilityKey`), and the command reads
    /// the elements it uses with `readingVisibility`.
    private func completingVisibility(_ value: AccessibilityArchiveValue, pid: Int32) throws -> AccessibilityArchiveValue {
        guard case .dictionary(var record) = value else { return value }
        if let element = record["UIAccessibilitySnapshotKeyElement"], let token = try? AccessibilityResponse.token(element), token.pid == pid,
           case .dictionary(var attributes) = record["UIAccessibilitySnapshotKeyAttributes"] {
            if deferringVisibility {
                record[AccessibilitySnapshot.unreadVisibilityKey] = .boolean(true)
                deferredVisibility = true
            } else if let visible = try liveVisibility(token) {
                attributes[String(AccessibilityRequest.visibilityAttribute)] = .boolean(visible)
                record["UIAccessibilitySnapshotKeyAttributes"] = .dictionary(attributes)
            }
        }
        if case .array(let children) = record["UIAccessibilitySnapshotKeyChildren"] {
            record["UIAccessibilitySnapshotKeyChildren"] = .array(try children.map { try completingVisibility($0, pid: pid) })
        }
        return .dictionary(record)
    }

    /// One element's live visibility (attribute 32), counted in
    /// `liveVisibilityReads`; nil when the element refuses the read or
    /// answers no Boolean, which leaves it no visibility.
    private func liveVisibility(_ token: AccessibilityRequest.Token) throws -> Bool? {
        do {
            liveVisibilityReads += 1
            let live = try exchange(AccessibilityRequest.attributes([32], of: token), expected: .attributes(token), keepRefusal: true)
            guard case .dictionary(let fields) = live else { return nil }
            return fields["32"].flatMap(AccessibilityResponse.booleanResult)
        } catch RefusedRequest.code {
            return nil
        }
    }

    /// Set by `defersVisibility`, for the life of the session.
    private var deferringVisibility = false
    /// Whether a snapshot of this session had its visibility reads deferred.
    private(set) var deferredVisibility = false

    func defersVisibility() { deferringVisibility = true }

    /// Reads the live visibility of the named elements of a snapshot whose
    /// reads were deferred, by the same rule as `completingVisibility`: the
    /// element's own attribute 32, written where the snapshot would have
    /// carried it, and no visibility for an element that refuses. Each
    /// element is read once per call, whatever the number of its paths.
    /// Every other element stays marked unread.
    func readingVisibility(of elements: [AccessibilityRequest.Token], in snapshot: AccessibilityArchiveValue) throws -> AccessibilityArchiveValue {
        struct Key: Hashable { let pid: Int32; let objectID: UInt64 }
        let wanted = Set(elements.map { Key(pid: $0.pid, objectID: $0.objectID) })
        var read: [Key: Bool?] = [:]
        func walk(_ value: AccessibilityArchiveValue) throws -> AccessibilityArchiveValue {
            guard case .dictionary(var record) = value else { return value }
            if record[AccessibilitySnapshot.unreadVisibilityKey] != nil, let element = record["UIAccessibilitySnapshotKeyElement"],
               let token = try? AccessibilityResponse.token(element), wanted.contains(Key(pid: token.pid, objectID: token.objectID)),
               case .dictionary(var attributes) = record["UIAccessibilitySnapshotKeyAttributes"] {
                let key = Key(pid: token.pid, objectID: token.objectID)
                let visible: Bool?
                if let known = read[key] { visible = known } else {
                    visible = try liveVisibility(token)
                    read[key] = .some(visible)
                }
                if let visible {
                    attributes[String(AccessibilityRequest.visibilityAttribute)] = .boolean(visible)
                    record["UIAccessibilitySnapshotKeyAttributes"] = .dictionary(attributes)
                }
                record.removeValue(forKey: AccessibilitySnapshot.unreadVisibilityKey)
            }
            if case .array(let children) = record["UIAccessibilitySnapshotKeyChildren"] {
                record["UIAccessibilitySnapshotKeyChildren"] = .array(try children.map(walk))
            }
            return .dictionary(record)
        }
        return try walk(snapshot)
    }

    /// Processes of a simulator whose snapshot answered only without the
    /// visibility attribute, kept for the life of this process: a batch or
    /// an MCP session opens a session per step, and each would otherwise
    /// ask at full depth first, wait out the budget and then wait for the
    /// application to finish the snapshot it abandoned (about 9 s on the
    /// iPhone Duo simulator's Home Screen). Nothing is written to disk, and
    /// a process that answers empty without the attribute is forgotten.
    final class VisibilityMemory: @unchecked Sendable {
        static let shared = VisibilityMemory()
        private let lock = NSLock()
        private var slow: Set<String> = []
        func contains(device: String, pid: Int32) -> Bool { lock.withLock { slow.contains("\(device):\(pid)") } }
        func set(_ isSlow: Bool, device: String, pid: Int32) {
            lock.withLock { if isSlow { slow.insert("\(device):\(pid)") } else { slow.remove("\(device):\(pid)") } }
        }
    }
    /// Set by the production factory alone, as `windowMemory` is.
    var visibilityMemory: (processes: VisibilityMemory, device: String)?

    private func rawSnapshot(_ token: AccessibilityRequest.Token) throws -> AccessibilityArchiveValue {
        if let visibilityMemory, visibilityMemory.processes.contains(device: visibilityMemory.device, pid: token.pid),
           !visibilityOverBudget.contains(token.pid) {
            liveVisibilityPIDs.insert(token.pid)
        }
        if liveVisibilityPIDs.contains(token.pid) {
            do {
                return try completingVisibility(exchange(AccessibilityRequest.snapshot(token, visibility: false), expected: .snapshot(token),
                                                         keepOpenOnEmptySnapshot: true), pid: token.pid)
            } catch SnapshotEmpty.empty {
                // Answered before without the attribute and not now: wait
                // for it as after any empty answer.
            }
        } else if !shallowPIDs.contains(token.pid) {
            do {
                return try exchange(AccessibilityRequest.snapshot(token), expected: .snapshot(token), keepOpenOnEmptySnapshot: true)
            } catch SnapshotEmpty.empty {
                shallowPIDs.insert(token.pid)
            }
        }
        var started = now()
        // First the whole tree without the visibility attribute, which is
        // what took the iPhone Duo simulator's SpringBoard past the budget
        // (a folded Home Screen: over 3 s with it at depth 3, 0.09 s without
        // it at full depth, 2026-12-10); each element's is then read live.
        // An empty answer at once is the application still building the
        // abandoned snapshot. The answers at once stop before it is done: the
        // first request after them waited behind the rest of it and came back
        // empty after the budget, and the next request answered whole
        // (SpringBoard of the iPhone Duo simulator folded, 2026-12-11: 3.0 s
        // empty, then 0.17 to 0.19 s whole, three times of three; asked 12 s
        // after the abandoned snapshot instead, it answered at once). So the
        // first such answer is asked again, and only a second one is the
        // budget again, when the tree is asked for shallower.
        var withoutVisibility = !visibilityOverBudget.contains(token.pid)
        var budgetAnswers = 0
        while withoutVisibility {
            let asked = now()
            do {
                let result = try exchange(AccessibilityRequest.snapshot(token, visibility: false), expected: .snapshot(token),
                                          keepOpenOnEmptySnapshot: true)
                shallowWait += started.duration(to: now())
                shallowPIDs.remove(token.pid)
                liveVisibilityPIDs.insert(token.pid)
                visibilityMemory?.processes.set(true, device: visibilityMemory!.device, pid: token.pid)
                return try completingVisibility(result, pid: token.pid)
            } catch SnapshotEmpty.empty {
                if asked.duration(to: now()) >= Self.budgetAnswer, budgetAnswers < Self.staleBudgetAnswers {
                    // Behind the abandoned snapshot: wait for the application
                    // as after any empty answer, from now.
                    budgetAnswers += 1
                    shallowWait += started.duration(to: now())
                    started = now()
                    try pause(.seconds(1))
                } else if asked.duration(to: now()) >= Self.budgetAnswer {
                    visibilityOverBudget.insert(token.pid)
                    liveVisibilityPIDs.remove(token.pid)
                    visibilityMemory?.processes.set(false, device: visibilityMemory!.device, pid: token.pid)
                    withoutVisibility = false
                    shallowWait += started.duration(to: now())
                    started = now()
                } else {
                    guard started.duration(to: now()) < Self.shallowRetryWindow else {
                        _ = close()
                        throw invalid("the simulator returned no snapshot data for this application, with or without the visibility attribute, for \(Self.shallowRetryWindow): every answer came back empty at once, as from an application that is suspended in the background or still building a snapshot it abandoned")
                    }
                    try pause(.seconds(1))
                }
            }
        }
        while true {
            do {
                let result = try exchange(AccessibilityRequest.snapshot(token, maxDepth: Self.shallowDepth), expected: .snapshot(token),
                                          keepOpenOnEmptySnapshot: true)
                shallowWait += started.duration(to: now())
                var cut = 0
                let closed = Self.closingTruncatedRecords(result, count: &cut)
                truncatedRecords += cut
                // Nothing cut: the shallow answer is the whole tree.
                guard cut > 0, !returnsCutSnapshots else { return closed }
                // A lookup needs the whole tree. A full-depth snapshot can
                // come back empty once and answer on the next read (a large
                // screen right after a launch, and the Home Screen from one
                // read to the next), and the shallow answer shows the app is
                // answering again: ask at full depth once more, then refuse.
                do {
                    let whole = try exchange(AccessibilityRequest.snapshot(token), expected: .snapshot(token), keepOpenOnEmptySnapshot: true)
                    shallowPIDs.remove(token.pid)
                    truncatedRecords -= cut
                    return whole
                } catch SnapshotEmpty.empty {
                    throw Self.cutSnapshot(records: cut)
                }
            } catch SnapshotEmpty.empty {
                guard started.duration(to: now()) < Self.shallowRetryWindow else {
                    _ = close()
                    throw invalid("the simulator returned no snapshot data for this application, at full depth and at depth \(Self.shallowDepth) for \(Self.shallowRetryWindow); a large hierarchy such as the Home Screen's can exceed the simulator's snapshot time budget")
                }
                // Short chunks: cancellation and the session deadline end it.
                try pause(.seconds(1))
            }
        }
    }

    private enum SnapshotEmpty: Error { case empty }
    private enum RefusedHit: Error { case code(Int64) }
    private enum RefusedRequest: Error { case code(Int64) }

    /// Whether a snapshot cut at the shallow depth is returned. Only a
    /// bounded `tree` sets it, and says so in `shallowSnapshot`; every read
    /// that looks an element up refuses a cut snapshot, as it refuses a tree
    /// past `TreeBound.maximumNodes`: an element deeper than the cut would
    /// read as absent, or a match as unique.
    var returnsCutSnapshots = false

    /// A shallow snapshot with records cut: a tree in part, which no selector
    /// resolves in. Callers refine inputSent by stage, as for a tree too large.
    static func cutSnapshot(records: Int) -> CommandFailure {
        CommandFailure(.targetUnresolved, "The simulator answered this application's accessibility tree only to depth \(shallowDepth) "
            + "(its full-depth snapshot came back empty, twice), with \(records) element(s) cut there whose children are not listed. "
            + "An element is never looked for in part of a tree (it could read as unique or absent there), so nothing was resolved. "
            + "tree lists the part that was read, with shallowSnapshot; a tap at a point from it, or --pid of a narrower process, acts without the lookup.",
                       inputSent: .unknown)
    }

    /// Records at the shallow depth limit that report children the snapshot
    /// does not include, summed over this session's shallow snapshots.
    private(set) var truncatedRecords = 0

    /// A depth-limited snapshot keeps each cut record's children count but
    /// omits the children, which the shared normalizer rightly rejects as
    /// malformed. Such records (children empty, count above zero) get count
    /// zero here, and are counted so the result can say how many were cut.
    static func closingTruncatedRecords(_ value: AccessibilityArchiveValue, count: inout Int) -> AccessibilityArchiveValue {
        guard case .dictionary(var record) = value else { return value }
        if case .array(let children) = record["UIAccessibilitySnapshotKeyChildren"] {
            if children.isEmpty, let reported = record["UIAccessibilitySnapshotKeyChildrenCount"]?.unsignedInteger, reported > 0 {
                record["UIAccessibilitySnapshotKeyChildrenCount"] = .unsigned(0)
                count += 1
            } else {
                record["UIAccessibilitySnapshotKeyChildren"] = .array(children.map { closingTruncatedRecords($0, count: &count) })
            }
        }
        return .dictionary(record)
    }

    func attributes(_ attributes: [Int], of token: AccessibilityRequest.Token) throws -> AccessibilityArchiveValue {
        var result = try exchange(AccessibilityRequest.attributes(attributes, of: token), expected: .attributes(token))
        if let hitMapping, turnedElements[token.pid]?.contains(token.objectID) == true {
            result = TurnedWindows.turningLiveFrame(result, display: hitMapping)
        }
        // An element of a placed window: its live frame moves onto the
        // screen as its snapshot frame did, so the two still compare equal.
        guard let record = windows[token.pid], case .placed(let place) = record.window, record.moved.contains(token.objectID),
              case .dictionary(var fields) = result, let frame = Self.frame(fields["21"]) else { return result }
        fields["21"] = Self.rectangleValue(AccessibilitySnapshot.Frame(x: frame.x + place.x, y: frame.y + place.y, width: frame.width, height: frame.height))
        return .dictionary(fields)
    }

    func performAction(_ token: AccessibilityRequest.Token, action: AccessibilityRequest.Action, onSubmission: () -> Void) throws -> Bool {
        let result = try exchange(AccessibilityRequest.action(token, action: action), expected: .action, onSubmission: onSubmission)
        guard let accepted = AccessibilityResponse.booleanResult(result) else { throw invalid("unknown action result") }
        return accepted
    }

    func isSettable(_ token: AccessibilityRequest.Token) throws -> Bool {
        let result = try exchange(AccessibilityRequest.settable(token), expected: .settable)
        guard let settable = AccessibilityResponse.booleanResult(result) else { throw invalid("unknown settable result") }
        return settable
    }

    func setValue(_ token: AccessibilityRequest.Token, text: String, onSubmission: () -> Void) throws {
        _ = try exchange(AccessibilityRequest.setValue(token, text: text), expected: .setValue, onSubmission: onSubmission)
    }

    @discardableResult
    func close() -> AccessibilitySession.Cleanup {
        state = .closed
        return .notApplicable
    }

    private func exchange(_ archive: Data, expected: AccessibilityResponse.Expected, keepsFrontmostAbsence: Bool = false,
                          keepOpenOnEmptySnapshot: Bool = false, keepRefusedHit: Bool = false,
                          keepRefusal: Bool = false, onSubmission: () -> Void = {}) throws -> AccessibilityArchiveValue {
        guard state == .active, !busy else { throw invalid("session unavailable or request already active") }
        busy = true
        defer { busy = false }
        do {
            if cancelled() { throw CancellationError() }
            let remaining = now().duration(to: deadline)
            guard remaining > .zero else { throw invalid("deadline exceeded; session must close") }
            requests += 1
            onSubmission()
            let bytes = try carrier(archive, min(requestTimeout, remaining))
            if cancelled() { throw CancellationError() }
            guard try KeyedArchiveInspector.protocolResponseType(bytes) == expected.requestType else {
                throw invalid("response is for another request type")
            }
            let response = try AccessibilityResponse(archive: bytes)
            if keepsFrontmostAbsence, response.namesNoFrontmost(for: expected) {
                // No application named: no result, or a whole reply refusing
                // the request (the device session's rule); the session stays usable.
                return .null
            }
            if case .snapshot = expected, response.error == 0, response.result == .null {
                // Observed for SpringBoard: its full-depth snapshot exceeds a
                // roughly three-second budget and comes back empty.
                if keepOpenOnEmptySnapshot { throw SnapshotEmpty.empty }
                throw invalid("the simulator returned no snapshot data for this application; a large hierarchy such as the Home Screen's can exceed the simulator's snapshot time budget")
            }
            if keepRefusedHit, let code = response.hitRefusal(for: expected) { throw RefusedHit.code(code) }
            if keepRefusal, response.requestType == expected.requestType, response.notification == 0, response.error != 0 {
                throw RefusedRequest.code(response.error)
            }
            guard let result = try response.matchingResult(for: expected) else {
                throw invalid("response does not match the request")
            }
            return result
        } catch SnapshotEmpty.empty {
            // The caller retries shallower; the session stays usable.
            throw SnapshotEmpty.empty
        } catch RefusedHit.code(let code) {
            // A whole reply refusing the point; the session stays usable.
            throw RefusedHit.code(code)
        } catch RefusedRequest.code(let code) {
            // A whole reply refusing the request; the session stays usable.
            throw RefusedRequest.code(code)
        } catch {
            _ = close()
            throw error
        }
    }

    private func invalid(_ reason: String) -> CommandFailure {
        // As for the DTX session, callers refine inputSent by stage.
        CommandFailure(.transportFailed, "Simulator accessibility session: \(reason).", inputSent: .unknown)
    }

    /// The production carrier: one CoreSimulator request per call.
    static func bridge(device uuid: String, developerDirectory: String, lifetime: Duration) throws -> SimulatorAccessibilitySession {
        let owner = try SimulatorBridgeOwner(uuid: uuid, developerDirectory: developerDirectory, accessibility: true)
        let carrier: Carrier = { request, timeout in
            var error = [CChar](repeating: 0, count: 1024)
            var response = Data()
            let seconds = Double(timeout.components.seconds) + Double(timeout.components.attoseconds) / 1e18
            let status = request.withUnsafeBytes { bytes in
                ADCSimulatorAXExchange(owner.pointer, bytes.bindMemory(to: UInt8.self).baseAddress, bytes.count, seconds,
                                       { Task.isCancelled ? 1 : 0 }, { pointer, count in
                    if let pointer { response = Data(bytes: pointer, count: count) }
                }, &error, error.count)
            }
            guard status == 0 else {
                if Task.isCancelled { throw CancellationError() }
                // Callers refine inputSent by stage, as for the DTX session.
                let message = String(decoding: error.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
                throw CommandFailure(.transportFailed, "Simulator accessibility request failed: \(message)", inputSent: .unknown)
            }
            return response
        }
        let session = SimulatorAccessibilitySession(carrier: carrier, lifetime: lifetime)
        session.windowMemory = (.shared, uuid)
        session.visibilityMemory = (.shared, uuid)
        return session
    }
}

/// Converts interface points to the simulator's native portrait points for
/// hit tests, following the latest display read of one command.
final class SimulatorHitMapping: @unchecked Sendable, NativeTurnMapping {
    private let lock = NSLock()
    private var rotation = 0
    private var interface = (width: 1.0, height: 1.0)
    private var native = (width: 1.0, height: 1.0)
    private var display = 0
    private var updated = false

    /// The display ID point queries name: 0 for the primary display, else the
    /// interface display's screen ID (an unfolded iPhone Duo's LCD-1 is 3).
    var displayId: Int { lock.withLock { display } }

    /// The interface's size in points; nil before the first display read.
    var interfaceSize: (Double, Double)? { lock.withLock { updated ? interface : nil } }

    func update(_ display: SimulatorDisplay, _ info: SimulatorDeviceInfo) {
        let bounds = display.accessibility(info).bounds, size = display.native(info)
        update(rotation: display.rotation, interface: (bounds.width, bounds.height), native: (size.width, size.height),
               display: display.secondary?.id ?? 0)
    }

    func update(rotation: Int, interface: (Double, Double), native: (Double, Double), display: Int = 0) {
        lock.withLock {
            self.rotation = rotation
            self.interface = interface
            self.native = native
            self.display = display
            updated = true
        }
    }

    /// The native portrait size while the interface is turned a quarter
    /// (`TurnedWindows`); nil before a display read and otherwise.
    var quarterTurnedNativeSize: (width: Double, height: Double)? {
        lock.withLock { updated && (rotation == 90 || rotation == 270) ? native : nil }
    }

    func interface(fromNative x: Double, _ y: Double) -> (x: Double, y: Double) {
        let point = interface(x, y)
        return (point.0, point.1)
    }

    /// A native portrait point in interface points: the inverse of `native`.
    func interface(_ x: Double, _ y: Double) -> (Double, Double) {
        lock.withLock {
            let nx = x / native.width, ny = y / native.height
            let point: (Double, Double) = switch rotation {
            case 90: (1 - ny, nx)
            case 180: (1 - nx, 1 - ny)
            case 270: (ny, 1 - nx)
            default: (nx, ny)
            }
            return (point.0 * interface.width, point.1 * interface.height)
        }
    }

    /// The physical `DirectTouchDisplay.portrait` mapping, in points.
    func native(_ x: Double, _ y: Double) -> (Double, Double) {
        lock.withLock {
            let display = DirectTouchDisplay(rotation: rotation)
            let point = display.portrait(x / interface.width, y / interface.height)
            return (point.0 * native.width, point.1 * native.height)
        }
    }
}

/// Owns one bridge SimDevice reference for the lifetime of a simulator session.
final class SimulatorBridgeOwner {
    let pointer: UnsafeMutableRawPointer
    let info: SimulatorDeviceInfo

    init(uuid: String, developerDirectory: String, accessibility: Bool) throws {
        var error = [CChar](repeating: 0, count: 1024)
        if accessibility, ADCPrepareCoreSimulator(1, &error, error.count) != 0 {
            throw CommandFailure(.hostRequirement, String(decoding: error.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self), inputSent: .none)
        }
        var raw = ADCSimulatorInfo()
        var owner: UnsafeMutableRawPointer?
        let status = ADCOpenSimulatorDevice(developerDirectory, uuid, &raw, &owner, &error, error.count)
        let message = String(decoding: error.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
        guard status == 0, let owner else {
            ADCCloseSimulatorDevice(owner)
            throw CommandFailure(status == ADCSimulatorNotFound ? .targetUnresolved : .hostRequirement, message, inputSent: .none)
        }
        pointer = owner
        info = raw.swift(uuid: uuid)
    }

    deinit { ADCCloseSimulatorDevice(pointer) }
}

extension AccessibilityPlatform {
    static let simulator = AccessibilityPlatform(
        backend: "coresimulator-ax", resolvedKey: "resolvedSimulatorUUID", deviceAPIVersion: nil,
        selectionSubject: "foreground application", selection: "frontmost-or-centre-hit", failurePrefix: "Simulator",
        treeSelectionLimitation: "The foreground application is the simulator's frontmost application, or the process under the screen centre when the simulator reports none (see foregroundSelection); system overlays such as alerts or the keyboard belong to other processes. This is not a combined display tree.",
        waitSelectionLimitation: "Every poll re-selects the foreground application (frontmost, else the process under the screen centre); an app launch is followed once the simulator reports it, which can lag the launch by seconds. The condition is evaluated in that poll's process.",
        cleanupLimitation: "The simulator route has no accessibility subscription; each request is independent.",
        acceptsShownProcess: true)
}
