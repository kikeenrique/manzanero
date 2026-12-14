import Foundation

/// An owned transport must enforce the supplied monotonic deadline and poll
/// cancellation during I/O. close() must be idempotent. Session checks alone
/// cannot interrupt blocking I/O.
protocol AccessibilitySessionTransport: AnyObject {
    func read(until deadline: ContinuousClock.Instant, cancelled: () -> Bool) throws -> AccessibilityDTX
    func write(_ message: AccessibilityDTX, until deadline: ContinuousClock.Instant, cancelled: () -> Bool) throws
    func close()
}

/// Synchronous, single-owner AX exchange. Keep this object within one operation;
/// it is deliberately not Sendable or reusable after an error/timeout.
final class AccessibilitySession {
    enum Cleanup: Sendable, Equatable {
        case notSubscribed
        case stopAcknowledged
        case unconfirmed(String)
        /// The carrier has no subscription to stop (the simulator route).
        case notApplicable
    }

    /// Whole-session bounds against a slow, chatty or hostile peer. The
    /// standard values serve single observations and actions; a bounded wait
    /// scales them to its own maximum poll count. Cleanup keeps its separate
    /// three-second/32-frame allowance either way.
    /// The lifetime was 30 s until 2026-11-22, when a press in Control Centre
    /// on the iPhone 13 mini ran out of it: each snapshot of SpringBoard took
    /// 8 to 20 s there, and a press reads several.
    struct Limits: Sendable, Equatable {
        var lifetime: Duration = .seconds(120)
        var frames = 256
        var callbackBytes = 40 * 1024 * 1024
        static let standard = Limits()
    }

    private enum State { case new, active, closed }
    private let transport: any AccessibilitySessionTransport
    private let now: () -> ContinuousClock.Instant
    private let cancelled: () -> Bool
    private let limits: Limits
    private let deadline: ContinuousClock.Instant
    private var state = State.new
    private var busy = false
    private var stopping = false
    private var attemptedSubscription = false
    private var next: UInt32 = 1
    private var frames = 0
    private var callbackBytes = 0
    private var expected: AccessibilityResponse.Expected?
    private var results: [AccessibilityArchiveValue] = []
    private(set) var cleanup: Cleanup?
    /// Set by `pointHit` only: a refused hit is kept as a value.
    private var keepsHitRefusal = false
    private var keptHitRefusal: Int64?
    /// Set by an iPad's foreground selection only: a frontmost request that
    /// names no application (no result, or a refusal) is kept as a value, so
    /// the selection can fall back to the centre hit on the same session.
    private var keepsFrontmostAbsence = false
    /// How the latest foreground selection was made: `frontmost` or
    /// `centre-hit-test`.
    private(set) var lastForegroundSelection: String?
    /// The latest selection's frontmost answer, reported in a tree's
    /// `application` so a selection can be explained: the PID the device
    /// named (nil when it named none), and, when another process answered
    /// the centre, whether the frontmost application's root filled the
    /// display and, when that root could not be read, why (it then counts as
    /// filling it). On the iPad mini on 2026-12-01 every root read was
    /// refused this way until `rootRecord` existed, which these fields found.
    private(set) var lastFrontmostPid: Int32?
    private(set) var lastFrontmostFills: Bool?
    private(set) var lastFrontmostRootUnread: String?
    /// Whether a hit test on the display reached the frontmost application,
    /// asked only when it does not fill the display and another process
    /// answers the centre; false selects the centre process.
    private(set) var lastFrontmostOnDisplay: Bool?
    private var lastRootFailure: String?
    /// Whether the grid's hits reached each frontmost application asked about.
    private var reachedFrontmost: [Int32: Bool] = [:]
    /// The `--pid` whose placed window made this session's selections the
    /// frontmost-and-centre answer (`foregroundProcess(_:besidePlacedWindowOf:)`),
    /// and the frontmost application the first of them was given (an
    /// optional inside: the device may name none).
    private(set) var besidePlacedWindow: Int32?
    private var besideFrontmost: Int32??

    init(transport: any AccessibilitySessionTransport, limits: Limits = .standard,
         now: @escaping () -> ContinuousClock.Instant = { ContinuousClock.now },
         cancelled: @escaping () -> Bool = { Task.isCancelled }) {
        self.transport = transport
        self.now = now
        self.cancelled = cancelled
        self.limits = limits
        deadline = now().advanced(by: limits.lifetime)
    }

    deinit { transport.close() }

    func start() throws {
        guard state == .new, !busy else { throw invalid("session already started or closed") }
        busy = true
        defer { busy = false }
        do {
            let version = try invoke("deviceAPIVersion", argument: nil, until: phase())
            guard version?.unsignedInteger == 26 else { throw invalid("unsupported device API version") }
            // An ambiguous enable must still be followed by a disable attempt.
            attemptedSubscription = true
            _ = try invoke("clientNeedsAccessibility:", argument: NSNumber(value: true), until: phase())
            state = .active
        } catch {
            _ = close()
            throw error
        }
    }

    func application(pid: Int32) throws -> AccessibilityRequest.Token {
        let result = try exchange(AccessibilityRequest.application(pid: pid), expected: .application(pid: pid))
        return try AccessibilityResponse.token(result)
    }

    /// Hit points arrive in interface points (the tree's frames) and are sent
    /// in the display's native portrait points, as a simulator takes them.
    /// Set by each foreground selection from the display read for it.
    private var hitDisplay: AccessibilityDisplay?

    /// A `--pid` tree or wait reads the display and selects nothing; with
    /// it the session places that application's window by hit tests as a
    /// foreground tree's is placed. Before 2026-12-01 such a tree read no
    /// display into the session and marked the window unplaced.
    func adoptDisplay(_ display: AccessibilityDisplay) { hitDisplay = display }

    var placesWindows: Bool { hitDisplay.map { !$0.external } ?? false }

    func hit(x: Double, y: Double) throws -> AccessibilityRequest.Token {
        let point = hitDisplay?.native(x, y) ?? (x: x, y: y)
        let result = try exchange(AccessibilityRequest.hit(x: point.x, y: point.y, displayId: hitDisplay?.hitDisplayId ?? 0), expected: .hit)
        return try AccessibilityResponse.token(result)
    }

    func pointHit(x: Double, y: Double, container: Bool) throws -> PointHit {
        let point = hitDisplay?.native(x, y) ?? (x: x, y: y)
        keepsHitRefusal = true
        keptHitRefusal = nil
        defer { keepsHitRefusal = false; keptHitRefusal = nil }
        let result = try exchange(AccessibilityRequest.hit(x: point.x, y: point.y, container: container,
                                                           displayId: hitDisplay?.hitDisplayId ?? 0), expected: .hit)
        if let code = keptHitRefusal { return .refused(code: code) }
        return .element(try AccessibilityResponse.token(result))
    }

    /// The foreground process of `display`, chosen the same way on every
    /// physical device that has a touch point (the human owner's decision of
    /// 2026-11-30):
    ///
    /// 1. the frontmost application the device names, and the process at the
    ///    display centre, asked as a container hit (so an app whose centre
    ///    has no element, a canvas or an empty area, still answers);
    /// 2. when they are one process, or the centre hit is refused, the
    ///    frontmost application;
    /// 3. when another process answers the centre over a frontmost
    ///    application that fills the display (its root is the display's
    ///    size), that process, as the centre hit alone chose it: Control
    ///    Centre (SpringBoard, pressed by identifier on the iPhone 13 mini,
    ///    2026-11-22), an alert, a web page;
    /// 4. when the frontmost application does not fill the display (an
    ///    iPad's window, an app on the iPhone Duo's inner display), the
    ///    centre process only if the frontmost application shows it in a
    ///    remote element (a web page inside the app's web view, told by the
    ///    page's snapshot root, as the tree's hosted-process rule tells it),
    ///    else the frontmost application, beside whatever is at the centre,
    ///    when a container hit on the display answers it
    ///    (`WindowPlace.reaches`, the window search's grid, stopping at the
    ///    first); when none does, the centre process: on the iPhone Duo's
    ///    inner display (2026-12-02) the device named a system process,
    ///    a 466 x 678 root that no hit on that display reached, frontmost
    ///    while the probe filled it, so `launch --wait-front` timed out and
    ///    `press --pid` on the probe was refused;
    /// 5. the centre process when the device names no frontmost application
    ///    (no result, or a refusal).
    ///
    /// So a device whose frontmost application fills the screen selects what
    /// it selected before. Before it a device took the centre process alone,
    /// so an application that did not cover the centre was not the
    /// foreground one: on the iPad mini `launch --wait-front` timed out with
    /// the app on the screen (2026-11-29). `lastForegroundSelection` says
    /// `frontmost` when the frontmost application is chosen and
    /// `centre-hit-test` when the centre process is.
    ///
    /// On an external display (an Apple TV) the frontmost application is
    /// the whole answer: tvOS has no touch point to test, and the centre hit
    /// was refused there (error 8).
    func foregroundProcess(_ display: AccessibilityDisplay) throws -> AccessibilityRequest.Token {
        hitDisplay = display
        lastForegroundSelection = nil
        lastFrontmostPid = nil
        lastFrontmostFills = nil
        lastFrontmostRootUnread = nil
        lastFrontmostOnDisplay = nil
        if display.external {
            let token = try AccessibilityResponse.token(try exchange(AccessibilityRequest.frontmost(), expected: .frontmost))
            lastForegroundSelection = "frontmost"
            return token
        }
        keepsFrontmostAbsence = true
        let named: AccessibilityArchiveValue
        do {
            defer { keepsFrontmostAbsence = false }
            named = try exchange(AccessibilityRequest.frontmost(displayId: display.hitDisplayId), expected: .frontmost)
        }
        let frontmost = named == .null ? nil : try AccessibilityResponse.token(named)
        lastFrontmostPid = frontmost?.pid
        // Beside a placed window the answer below leaves the frontmost
        // application out whenever another process answers the centre, so
        // the application the device names frontmost is compared itself: a
        // recheck that finds another refuses as a changed selection would.
        if besidePlacedWindow != nil {
            if let expected = besideFrontmost {
                guard expected == frontmost?.pid else {
                    throw CommandFailure(.preconditionChanged, "the application the device names frontmost changed "
                        + "(pid \(expected.map(String.init) ?? "none"), now \(frontmost.map { String($0.pid) } ?? "none"))", inputSent: .none)
                }
            } else {
                besideFrontmost = .some(frontmost?.pid)
            }
        }
        let centre: AccessibilityRequest.Token
        switch try pointHit(x: display.center.x, y: display.center.y, container: true) {
        case .element(let token): centre = token
        case .refused(let code):
            guard let frontmost else { throw AccessibilityResponse.refusalFailure(code) }
            lastForegroundSelection = "frontmost"
            return frontmost
        }
        guard let frontmost else {
            lastForegroundSelection = "centre-hit-test"
            return centre
        }
        if centre.pid != frontmost.pid {
            // Beside a placed window (`besidePlacedWindow`) the centre
            // process, read no further: the selection's only use is the
            // receipt's `foregroundPid` and the recheck, which compares it
            // with an answer of the same kind, and the window's own place
            // already showed its application on the display. Every outcome
            // below but a reached grid is the centre process too.
            if besidePlacedWindow != nil {
                lastForegroundSelection = "centre-hit-test"
                return centre
            }
            // A frontmost root that cannot be read counts as filling the
            // display: the centre process is then chosen, as it always was.
            let frontRoot = try top(of: frontmost.pid)
            let fills = frontRoot.map { Self.fills($0, display: display) } ?? true
            lastFrontmostFills = fills
            if frontRoot == nil { lastFrontmostRootUnread = lastRootFailure ?? "no root record" }
            if fills {
                lastForegroundSelection = "centre-hit-test"
                return centre
            }
            if let page = try top(of: centre.pid), page.externalProcessReference == true, page.processIdentifier == frontmost.pid {
                lastForegroundSelection = "centre-hit-test"
                return centre
            }
            // Asked once per session, and in a batch once while its steps
            // are this kind (`BatchReads`): a frontmost application off the
            // display costs the whole grid, 48 hits, and each command asked
            // twice, before and after its action (2.5 s each time on the
            // iPhone Duo, 2026-12-08). Only "not reached" is kept by a batch.
            let reached: Bool
            if let known = reachedFrontmost[frontmost.pid] {
                reached = known
            } else if BatchReads.current?.frontmostOffDisplay(frontmost.pid) == true {
                reached = false
            } else if let pid = placedCandidate, pid != frontmost.pid, try placesWindow(of: pid, display: display) {
                // The grid's question is left unasked beside a placed
                // window (`foregroundProcess(_:besidePlacedWindowOf:)`): the
                // centre process, as when the grid reaches nothing.
                besidePlacedWindow = pid
                besideFrontmost = .some(frontmost.pid)
                lastForegroundSelection = "centre-hit-test"
                return centre
            } else {
                reached = try WindowPlace.reaches(pid: frontmost.pid, bounds: display.bounds) { x, y in
                    measuringFrames += Self.framesPerMeasuringHit
                    guard case .element(let answer) = try pointHit(x: x, y: y, container: true) else { return nil }
                    return answer.pid
                }
                if !reached { BatchReads.current?.noteFrontmostOffDisplay(frontmost.pid) }
            }
            reachedFrontmost[frontmost.pid] = reached
            lastFrontmostOnDisplay = reached
            if !reached {
                lastForegroundSelection = "centre-hit-test"
                return centre
            }
        }
        lastForegroundSelection = "frontmost"
        return frontmost
    }

    /// The `--pid` of the selection under way, while
    /// `foregroundProcess(_:besidePlacedWindowOf:)` runs.
    private var placedCandidate: Int32?

    /// A command whose `--pid` names an application in a placed window
    /// (`DirectAccessibilityAction.chooseProcess`, `explicit-pid-placed-window`)
    /// uses its foreground selection only for the receipt's `foregroundPid`
    /// and for the recheck before (and after) its action; the window's
    /// place, measured or confirmed by hits on the display, already shows
    /// the application there. So where the selection would ask the grid
    /// whether a frontmost application off the centre is on the display
    /// (48 hits when nothing reaches it, about 3 s on the iPhone Duo beside
    /// a split view pane, 2026-12-14), and `pid` is not that application,
    /// `pid`'s window is placed first (its root one level deep and, when it
    /// does not fill the display, its tree, as `chooseProcess` reads it);
    /// when it is placed the grid is not asked and the centre process is
    /// selected, as when the grid reaches nothing. Every later selection in
    /// the session then answers the same way, from the frontmost request and
    /// the centre hit alone: the centre process, or the frontmost
    /// application when it answers the centre or the centre hit is refused,
    /// refusing when the device names another frontmost application than
    /// the first answer's. Anywhere else, and for an unplaced window, the
    /// plain selection.
    func foregroundProcess(_ display: AccessibilityDisplay, besidePlacedWindowOf pid: Int32) throws -> AccessibilityRequest.Token {
        guard besidePlacedWindow == nil else { return try foregroundProcess(display) }
        placedCandidate = pid
        defer { placedCandidate = nil }
        return try foregroundProcess(display)
    }

    /// Whether `pid`'s window is placed on `display`, read as
    /// `chooseProcess` reads it; false for an application that fills it.
    private func placesWindow(of pid: Int32, display: AccessibilityDisplay) throws -> Bool {
        guard let root = try top(of: pid), !Self.fills(root, display: display) else { return false }
        _ = try snapshot(application(pid: pid))
        if case .placed? = window(pid: pid) { return true }
        return false
    }

    /// The root of `pid`'s application snapshot, read one level deep (the
    /// root is all these checks need, and one level keeps the read short
    /// when the process is a large one such as SpringBoard); nil when the
    /// snapshot is not in a shape the tree reads, which decides nothing and
    /// fails nothing here.
    private func top(of pid: Int32) throws -> AccessibilitySnapshot.Node? {
        let root = try application(pid: pid)
        let snapshot = try exchange(AccessibilityRequest.snapshot(root, maxDepth: Self.rootCheckDepth), expected: .snapshot(root),
                                    answerWithin: Self.snapshotAnswer)
        do {
            lastRootFailure = nil
            return try AccessibilitySnapshot.normalize(Self.rootRecord(snapshot), root: root, maxNodes: 1, truncating: true).nodes.first
        } catch {
            lastRootFailure = String("\(error)".prefix(300))
            return nil
        }
    }

    /// A snapshot's root record alone, its children dropped. At its depth
    /// limit the device counts a record's children but sends none (the iPad
    /// mini, 2026-12-01: every one-level read was refused as malformed by
    /// `normalize`), and only the root is wanted here.
    static func rootRecord(_ snapshot: AccessibilityArchiveValue) -> AccessibilityArchiveValue {
        guard case .dictionary(var record) = snapshot else { return snapshot }
        record["UIAccessibilitySnapshotKeyChildren"] = .array([])
        record["UIAccessibilitySnapshotKeyChildrenCount"] = .unsigned(0)
        return .dictionary(record)
    }

    /// Whether an application's root is the display's size, either way round
    /// (a root can report its sides unrotated), as `ApplicationWindow`
    /// tells a window. A root with no frame counts as filling it.
    static func fills(_ root: AccessibilitySnapshot.Node, display: AccessibilityDisplay) -> Bool {
        guard root.externalProcessReference != true, let frame = root.frame, frame.width > 0, frame.height > 0 else { return true }
        let bounds = display.bounds
        return abs(min(frame.width, frame.height) - min(bounds.width, bounds.height)) <= 0.5
            && abs(max(frame.width, frame.height) - max(bounds.width, bounds.height)) <= 0.5
    }

    /// The snapshot depth of the selection's root checks.
    static let rootCheckDepth = 1

    /// A window in the display's native portrait points under a turned
    /// interface (a system alert on the iPad mini in landscape) comes back
    /// in interface points (`TurnedWindows`), once a foreground selection
    /// has read the display or a `--pid` read has given it (`adoptDisplay`).
    ///
    /// An application whose root does not fill the display (an iPad's
    /// window, a portrait-only app on the iPhone Duo's inner display) has its
    /// window placed by hit tests (`WindowPlace`) and its frames moved onto
    /// the screen, as an iPad simulator's session places a window by
    /// SpringBoard's card; `window(pid:)` then says where, or why not.
    func snapshot(_ token: AccessibilityRequest.Token) throws -> AccessibilityArchiveValue {
        let snapshot = try exchange(AccessibilityRequest.snapshot(token), expected: .snapshot(token), answerWithin: Self.snapshotAnswer)
        guard let hitDisplay else { return snapshot }
        let turned = TurnedWindows.turning(snapshot, display: hitDisplay, moved: &turnedElements)
        guard !hitDisplay.external, token.isApplicationElement else { return turned }
        return try placingWindow(turned, root: token, display: hitDisplay)
    }

    /// An element moved by `TurnedWindows` has its live frame moved the
    /// same way, and an element of a placed window by its window's place,
    /// so the guards' comparison with its snapshot frame holds.
    func attributes(_ attributes: [Int], of token: AccessibilityRequest.Token) throws -> AccessibilityArchiveValue {
        var result = try exchange(AccessibilityRequest.attributes(attributes, of: token), expected: .attributes(token))
        if let hitDisplay, turnedElements[token.pid]?.contains(token.objectID) == true {
            result = TurnedWindows.turningLiveFrame(result, display: hitDisplay)
        }
        if let record = windows[token.pid], case .placed(let place) = record.window, record.moved.contains(token.objectID),
           case .dictionary(var fields) = result, let value = fields["21"], value != .null,
           let frame = try? AccessibilitySnapshot.rectangle(value) {
            fields["21"] = SimulatorAccessibilitySession.rectangleValue(
                AccessibilitySnapshot.Frame(x: frame.x + place.x, y: frame.y + place.y, width: frame.width, height: frame.height))
            result = .dictionary(fields)
        }
        return result
    }

    /// Elements whose frames `TurnedWindows` moved, by process.
    private var turnedElements: [Int32: Set<UInt64>] = [:]

    /// An application's window, read for one root size: a later snapshot
    /// with another root size measures again.
    private struct WindowRecord {
        let window: ApplicationWindow
        let rootSize: (Double, Double)
        var moved: Set<UInt64> = []
    }
    private var windows: [Int32: WindowRecord] = [:]

    /// Frames allowed on top of the session's budget for a window's
    /// measurement: each of its hit tests is a request, a reply and an
    /// acknowledgement, and in split view on the iPhone Duo (2026-12-01) a
    /// measurement passed the 256-frame budget inside one snapshot. Only the
    /// measurement's own hits add to it, so ordinary requests keep the limit.
    private var measuringFrames = 0
    static let framesPerMeasuringHit = 4

    func window(pid: Int32) -> ApplicationWindow? { windows[pid]?.window }

    /// Where a measured place is kept for the next command and read back
    /// to be confirmed (`WindowPlaceMemory`); nil measures every time.
    var windowMemory: (places: WindowPlaceMemory, device: String)?
    private var confirmedWindows: Set<Int32> = []
    func windowConfirmed(pid: Int32) -> Bool { confirmedWindows.contains(pid) }

    /// The snapshot with a window that does not fill the display placed by
    /// hit tests and its subtree moved onto the screen; unchanged for an
    /// application that fills the display (either way round, since a root
    /// can report its sides unrotated) and for a root that is not at the
    /// origin or names no frame.
    private func placingWindow(_ snapshot: AccessibilityArchiveValue, root token: AccessibilityRequest.Token,
                               display: AccessibilityDisplay) throws -> AccessibilityArchiveValue {
        guard case .dictionary(var root) = snapshot, let element = root["UIAccessibilitySnapshotKeyElement"],
              let rootToken = try? AccessibilityResponse.token(element), rootToken.isApplicationElement, rootToken.pid == token.pid,
              case .dictionary(var attributes) = root["UIAccessibilitySnapshotKeyAttributes"],
              let rootFrame = Self.frame(attributes["2003"]), rootFrame.x == 0, rootFrame.y == 0, rootFrame.width > 0, rootFrame.height > 0,
              case .array(var children) = root["UIAccessibilitySnapshotKeyChildren"] else { return snapshot }
        let bounds = display.bounds
        guard abs(min(rootFrame.width, rootFrame.height) - min(bounds.width, bounds.height)) > 0.5
                || abs(max(rootFrame.width, rootFrame.height) - max(bounds.width, bounds.height)) > 0.5 else {
            windows[token.pid] = nil
            return snapshot
        }
        // The application's own windows: the root's children at (0, 0).
        let windowFrames = children.map { child -> AccessibilitySnapshot.Frame? in
            guard case .dictionary(let record) = child, case .dictionary(let fields) = record["UIAccessibilitySnapshotKeyAttributes"],
                  let frame = Self.frame(fields["2003"]), frame.x == 0, frame.y == 0, frame.width > 0, frame.height > 0 else { return nil }
            return frame
        }
        let window: ApplicationWindow
        if let known = windows[token.pid], known.rootSize == (rootFrame.width, rootFrame.height) {
            window = known.window
        } else {
            // The application's elements' frames in the window's own
            // coordinates, for reading a window whose top is hidden.
            var elementFrames: [UInt64: AccessibilitySnapshot.Frame] = [:]
            Self.collectFrames(snapshot, pid: token.pid, into: &elementFrames)
            let read = try WindowPlace.place(pid: token.pid, bounds: bounds,
                                             windowSizes: windowFrames.compactMap { $0 }.map { ($0.width, $0.height) },
                                             remembered: windowMemory?.places.reading(device: windowMemory!.device, pid: token.pid),
                                             answers: { x, y in
                measuringFrames += Self.framesPerMeasuringHit
                guard case .element(let answer) = try pointHit(x: x, y: y, container: true) else { return nil }
                return answer.pid
            }, element: { [self] x, y in
                measuringFrames += Self.framesPerMeasuringHit
                guard case .element(let answer) = try pointHit(x: x, y: y, container: false), answer.pid == token.pid else { return nil }
                return elementFrames[answer.objectID]
            }, divider: { [self] x, y in
                // Whether a split view's divider, another process's, answers
                // beside the region: its one identifier, compared only.
                guard x >= bounds.x, x < bounds.x + bounds.width, y >= bounds.y, y < bounds.y + bounds.height else { return false }
                measuringFrames += Self.framesPerMeasuringHit
                guard case .element(let answer) = try pointHit(x: x, y: y, container: false), answer.pid != token.pid,
                      case .dictionary(let live) = try self.attributes([25], of: answer) else { return false }
                return live["25"].flatMap(AccessibilityArchiveValue.plainText) == WindowPlace.dividerIdentifier
            })
            window = read.window
            if read.confirmed { confirmedWindows.insert(token.pid) } else { confirmedWindows.remove(token.pid) }
            windowMemory?.places.remember(read.reading, device: windowMemory!.device, pid: token.pid)
        }
        var record = WindowRecord(window: window, rootSize: (rootFrame.width, rootFrame.height))
        guard case .placed(let place) = window else {
            windows[token.pid] = record
            return snapshot
        }
        for (index, frame) in windowFrames.enumerated() {
            guard let frame, abs(frame.width - place.width) <= 0.5, abs(frame.height - place.height) <= 0.5 else { continue }
            children[index] = SimulatorAccessibilitySession.moving(children[index], dx: place.x, dy: place.y, pid: token.pid, moved: &record.moved)
        }
        windows[token.pid] = record
        root["UIAccessibilitySnapshotKeyChildren"] = .array(children)
        attributes["2003"] = SimulatorAccessibilitySession.rectangleValue(place)
        root["UIAccessibilitySnapshotKeyAttributes"] = .dictionary(attributes)
        return .dictionary(root)
    }

    /// Every record's frame under `snapshot` whose element is `pid`'s, by
    /// accessibility object identifier.
    static func collectFrames(_ snapshot: AccessibilityArchiveValue, pid: Int32, into frames: inout [UInt64: AccessibilitySnapshot.Frame]) {
        guard case .dictionary(let record) = snapshot else { return }
        if let element = record["UIAccessibilitySnapshotKeyElement"], let token = try? AccessibilityResponse.token(element), token.pid == pid,
           case .dictionary(let attributes) = record["UIAccessibilitySnapshotKeyAttributes"], let frame = Self.frame(attributes["2003"]) {
            frames[token.objectID] = frame
        }
        guard case .array(let children) = record["UIAccessibilitySnapshotKeyChildren"] else { return }
        for child in children { collectFrames(child, pid: pid, into: &frames) }
    }

    private static func frame(_ value: AccessibilityArchiveValue?) -> AccessibilitySnapshot.Frame? {
        guard let value, value != .null else { return nil }
        return (try? AccessibilitySnapshot.rectangle(value)) ?? nil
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
    func close() -> Cleanup {
        if let cleanup { return cleanup }
        state = .closed
        expected = nil
        results.removeAll()
        stopping = true
        defer { stopping = false; transport.close() }
        guard attemptedSubscription else {
            cleanup = .notSubscribed
            return .notSubscribed
        }
        let started = now()
        do {
            // Cleanup has its own budget and ignores task cancellation so a
            // cancellation still attempts disable. Transport loss stays unknown.
            _ = try invoke("clientNeedsAccessibility:", argument: NSNumber(value: false),
                           until: started.advanced(by: .seconds(3)))
            cleanup = .stopAcknowledged
        } catch {
            // How long the stop ran and how much arrived meanwhile tells a
            // lost acknowledgement (the full 3 s, few frames) from a device
            // still sending callbacks (the 32-frame budget) or a closed link.
            let elapsed = started.duration(to: now())
            let milliseconds = elapsed.components.seconds * 1000 + elapsed.components.attoseconds / 1_000_000_000_000_000
            cleanup = .unconfirmed("\(error) (stop exchange: \(milliseconds) ms of 3000, \(cleanupFrames) of 32 cleanup frames read)")
        }
        return cleanup ?? .unconfirmed("missing cleanup outcome")
    }

    /// How long a snapshot's answer may take. Other answers have four
    /// seconds; a snapshot of a system process can take longer: with Control
    /// Centre open over an app, every tree on the iPhone 13 mini failed at
    /// four seconds (2026-11-22).
    static let snapshotAnswer: Duration = .seconds(40)

    private func exchange(_ archive: Data, expected: AccessibilityResponse.Expected, answerWithin: Duration = .seconds(4),
                          onSubmission: () -> Void = {}) throws -> AccessibilityArchiveValue {
        guard state == .active, !busy else { throw invalid("session unavailable or request already active") }
        busy = true
        self.expected = expected
        results.removeAll()
        defer { busy = false; self.expected = nil; results.removeAll() }
        do {
            _ = try invoke("processDataFromHost:", argument: archive as NSData, until: phase(), beforeWrite: onSubmission)
            let responseDeadline = min(deadline, now().advanced(by: answerWithin))
            while results.isEmpty { _ = try receive(until: responseDeadline) }
            try check(responseDeadline)
            guard results.count == 1 else { throw invalid("multiple matching semantic callbacks") }
            return results[0]
        } catch {
            _ = close()
            throw error
        }
    }

    private func phase() -> ContinuousClock.Instant { min(deadline, now().advanced(by: .seconds(4))) }

    private func check(_ limit: ContinuousClock.Instant) throws {
        if !stopping, cancelled() { throw CancellationError() }
        guard now() < limit else { throw invalid("deadline exceeded; session must close") }
    }

    private func invoke(_ selector: String, argument: NSObject?, until limit: ContinuousClock.Instant, beforeWrite: () -> Void = {}) throws -> AccessibilityArchiveValue? {
        try check(limit)
        let (following, overflow) = next.addingReportingOverflow(1)
        guard !overflow else { throw invalid("identifier overflow") }
        let message = try AccessibilityDTX.invocation(selector, argument: argument, identifier: next)
        next = following
        beforeWrite()
        try transport.write(message, until: limit, cancelled: { !self.stopping && self.cancelled() })
        while true {
            let frame = try receive(until: limit)
            guard frame.isReply(to: message) else { continue }
            switch frame.kind {
            case .acknowledgement: return nil
            case .object:
                guard frame.auxiliary.isEmpty else { throw invalid("object reply has unexpected arguments") }
                let value = try KeyedArchiveInspector.decodeProtocol(frame.object)
                try check(limit)
                return value
            default: throw invalid("remote DTX error reply to '\(selector)'")
            }
        }
    }

    @discardableResult
    private func receive(until limit: ContinuousClock.Instant) throws -> AccessibilityDTX {
        try check(limit)
        // Reserve a separate frame budget for cleanup after a read budget fails.
        if !stopping {
            guard frames < limits.frames + measuringFrames else { throw invalid("frame budget exceeded") }
            frames += 1
        } else {
            guard cleanupFrames < 32 else { throw invalid("cleanup frame budget exceeded") }
            cleanupFrames += 1
        }
        let frame = try transport.read(until: limit, cancelled: { !self.stopping && self.cancelled() })
        try check(limit)
        guard frame.kind == .invocation else { return frame }
        guard frame.channel == 0, frame.conversation == 0, frame.object.count <= 4096,
              case .string(let selector) = try KeyedArchiveInspector.decodeProtocol(frame.object) else {
            throw invalid("invalid callback channel, conversation or selector")
        }
        switch selector {
        // The daemon's service behind the shim (the older "remoteserver"
        // name, which Apple's Accessibility Inspector uses) spells it
        // hostApiVersion.
        case "hostAPIVersion", "hostApiVersion":
            guard frame.expectsReply, frame.auxiliary.isEmpty else { throw invalid("invalid host version invocation") }
            let version = try NSKeyedArchiver.archivedData(withRootObject: NSNumber(value: 7), requiringSecureCoding: true)
            try transport.write(frame.reply(object: version), until: limit, cancelled: { !self.stopping && self.cancelled() })
        case "_notifyOfPublishedCapabilities:", "processDataFromRemoteDevice:":
            if frame.expectsReply {
                try transport.write(frame.reply(), until: limit, cancelled: { !self.stopping && self.cancelled() })
            }
            if selector == "processDataFromRemoteDevice:" {
                let bytes = try frame.archiveArgument()
                guard bytes.count <= limits.callbackBytes - callbackBytes else { throw invalid("callback byte budget exceeded") }
                callbackBytes += bytes.count
                // Startup/cleanup callbacks cannot satisfy a later request.
                if let expected {
                    if try KeyedArchiveInspector.protocolResponseType(bytes) == expected.requestType {
                        let response = try AccessibilityResponse(archive: bytes)
                        if keepsHitRefusal, let code = response.hitRefusal(for: expected) {
                            // A whole, matching reply: the session stays usable.
                            guard results.count < 8 else { throw invalid("callback queue budget exceeded") }
                            keptHitRefusal = code
                            results.append(.null)
                        } else if keepsFrontmostAbsence, response.namesNoFrontmost(for: expected) {
                            // A whole, matching reply naming no application.
                            guard results.count < 8 else { throw invalid("callback queue budget exceeded") }
                            results.append(.null)
                        } else if let result = try response.matchingResult(for: expected) {
                            guard results.count < 8 else { throw invalid("callback queue budget exceeded") }
                            results.append(result)
                        }
                    }
                }
            }
        default: throw invalid("unsupported callback selector '\(selector.prefix(80))'")
        }
        try check(limit)
        return frame
    }

    private var cleanupFrames = 0

    private func invalid(_ reason: String) -> CommandFailure {
        // The session cannot know which stage its caller is in; callers refine inputSent.
        CommandFailure(.transportFailed, "Accessibility session: \(reason).", inputSent: .unknown)
    }
}
