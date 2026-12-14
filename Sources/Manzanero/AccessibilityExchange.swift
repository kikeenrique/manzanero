import Foundation

/// The accessibility requests that trees, selector actions and waits make,
/// independent of how a request reaches the device. The physical raw-DTX
/// `AccessibilitySession` and the simulator's CoreSimulator session both send
/// the same `AccessibilityRequest` archives and decode the same
/// `AccessibilityResponse`s; only the carrier and process selection differ.
///
/// Implementations are synchronous, single-owner and not reusable after an
/// error, a timeout or `close()`. `close()` must be idempotent.
protocol AccessibilityExchange: AnyObject {
    /// Wording, backend names and selection names for results and errors.
    var platform: AccessibilityPlatform { get }
    func start() throws
    func application(pid: Int32) throws -> AccessibilityRequest.Token
    func hit(x: Double, y: Double) throws -> AccessibilityRequest.Token
    func snapshot(_ token: AccessibilityRequest.Token) throws -> AccessibilityArchiveValue
    func attributes(_ attributes: [Int], of token: AccessibilityRequest.Token) throws -> AccessibilityArchiveValue
    func performAction(_ token: AccessibilityRequest.Token, action: AccessibilityRequest.Action, onSubmission: () -> Void) throws -> Bool
    /// The process the platform treats as the foreground app of `display`.
    /// Physical devices take the display-centre process, or a frontmost
    /// application that does not fill the display (`AccessibilitySession`).
    func foregroundProcess(_ display: AccessibilityDisplay) throws -> AccessibilityRequest.Token
    /// The foreground process for a command whose `--pid` names `pid`:
    /// where a device session would ask whether a frontmost application off
    /// the centre is on the display and `pid`'s window is placed, it answers
    /// the centre process without asking, and every later
    /// `foregroundProcess` in the session answers from the frontmost request
    /// and the centre hit alone (`besidePlacedWindow`). Elsewhere the plain
    /// selection.
    func foregroundProcess(_ display: AccessibilityDisplay, besidePlacedWindowOf pid: Int32) throws -> AccessibilityRequest.Token
    /// The `--pid` whose placed window made this session's foreground
    /// selections the frontmost-and-centre answer; nil otherwise.
    var besidePlacedWindow: Int32? { get }
    @discardableResult func close() -> AccessibilitySession.Cleanup
    /// Whether the application `pid` runs in a window smaller than the
    /// screen, as this session's latest snapshot of it found, and where that
    /// window is; nil for a full-screen application and on every route that
    /// does not read window places (all but an iPad simulator's).
    func window(pid: Int32) -> ApplicationWindow?
    /// Whether that place was an earlier command's measurement, confirmed
    /// by this one's hit tests (`WindowPlace.confirms`).
    func windowConfirmed(pid: Int32) -> Bool
    /// A hit test at a point in interface points whose refusal by the device
    /// is returned, not thrown, and leaves the session open for more
    /// requests; `container` asks with client type 2. Only `hit` uses it.
    func pointHit(x: Double, y: Double, container: Bool) throws -> PointHit
    /// How the latest `foregroundProcess` chose its process, when the route
    /// chooses in more than one way (a physical iPad: `frontmost`, else
    /// `centre-hit-test`); nil where `platform.selection` says it.
    var lastForegroundSelection: String? { get }
    /// The display a `--pid` read was given, which selects nothing: a
    /// device session then maps hit points and places a window by hit
    /// tests, as it does after a foreground selection. A simulator reads
    /// its display itself (`SimulatorAccessibilitySession.readsDisplay`).
    func adoptDisplay(_ display: AccessibilityDisplay)
    /// Whether this session places an application's window on the screen
    /// (a device session with a touch display, an iPad simulator's), so a
    /// `--pid` naming another application's placed window can be checked.
    var placesWindows: Bool { get }
    /// Asks the session to leave each element's live visibility unread when
    /// a snapshot comes back only without the visibility attribute (a
    /// simulator's Home Screen), marking it instead
    /// (`AccessibilitySnapshot.unreadVisibilityKey`). For a command whose
    /// every visibility it consults is that of elements it names after
    /// selection; it reads those with `readingVisibility`. A no-op on every
    /// route that never reads visibility live (a device's).
    func defersVisibility()
    /// The snapshot with the live visibility of the given elements read and
    /// written where the snapshot would have carried it, the others still
    /// marked unread; unchanged where nothing was deferred.
    func readingVisibility(of elements: [AccessibilityRequest.Token], in snapshot: AccessibilityArchiveValue) throws -> AccessibilityArchiveValue
}

/// What a hit test answered: an element, or the device's refusal of the
/// point with its error code (8: no accessibility element there, with the
/// default client type).
enum PointHit {
    case element(AccessibilityRequest.Token)
    case refused(code: Int64)
}

extension AccessibilityExchange {
    func foregroundProcess(_ display: AccessibilityDisplay) throws -> AccessibilityRequest.Token {
        try hit(x: display.center.x, y: display.center.y)
    }

    func foregroundProcess(_ display: AccessibilityDisplay, besidePlacedWindowOf pid: Int32) throws -> AccessibilityRequest.Token {
        try foregroundProcess(display)
    }

    var besidePlacedWindow: Int32? { nil }

    /// For routes that cannot keep a refusal (test fakes): an element, or
    /// the failure itself.
    func pointHit(x: Double, y: Double, container: Bool) throws -> PointHit {
        .element(try hit(x: x, y: y))
    }

    func window(pid: Int32) -> ApplicationWindow? { nil }
    func windowConfirmed(pid: Int32) -> Bool { false }

    var lastForegroundSelection: String? { nil }

    func adoptDisplay(_ display: AccessibilityDisplay) {}

    var placesWindows: Bool { false }

    func defersVisibility() {}

    func readingVisibility(of elements: [AccessibilityRequest.Token], in snapshot: AccessibilityArchiveValue) throws -> AccessibilityArchiveValue {
        snapshot
    }

    /// `platform` with its selection name set to how the latest foreground
    /// selection was made, for `application.selection` in a result.
    var selectionPlatform: AccessibilityPlatform {
        var platform = platform
        if let selection = lastForegroundSelection { platform.selection = selection }
        return platform
    }
}

/// An application in a window smaller than the screen (an iPad's Windowed
/// Apps or Stage Manager). Its elements' frames arrive in the window's own
/// coordinates, while hit tests take screen points (an iPad simulator on
/// iOS 27.2, 2026-11-28). `placed` carries the window's place in interface
/// points, read from SpringBoard's card for the application; a session that
/// has it reports the window's elements in screen points. `unplaced` says
/// why the place could not be read: frames then stay the window's own, and
/// a hit test at a frame's centre asks about another point.
enum ApplicationWindow: Equatable, Sendable {
    case placed(AccessibilitySnapshot.Frame)
    case unplaced(String)

    /// Why a physical iPad's window is unplaced.
    static let deviceReason = "a device's window places are not read"

    /// A physical iPad's application in a window, told from the
    /// application's own tree and nothing outside it: its root is not the
    /// display's size (either way round, since a root can report its sides
    /// unrotated). On the iPad mini (2026-11-28) a windowed probe's root was
    /// 486 x 395 on a 1133 x 744 display and its frames were the window's
    /// own, while the window was at (369, 84): a hit test, a tap or a drag
    /// at such a frame is at another point of the screen. Nil for a root
    /// that fills the display, for a tree rooted at another process's
    /// element (a hosted web page, whose root is the web view's frame), and
    /// wherever `windowedApps` is not set.
    static func unnoticed(root: AccessibilitySnapshot.Node?, display: AccessibilityDisplay) -> ApplicationWindow? {
        guard display.windowedApps, let root, root.externalProcessReference != true,
              let frame = root.frame, frame.width > 0, frame.height > 0 else { return nil }
        let bounds = display.bounds
        guard abs(min(frame.width, frame.height) - min(bounds.width, bounds.height)) > 0.5
                || abs(max(frame.width, frame.height) - max(bounds.width, bounds.height)) > 0.5 else { return nil }
        return .unplaced(deviceReason)
    }

    /// The opening every refusal on an unplaced window shares: a refused
    /// hit test, `slider` and `press --tap-if-hidden` each add what follows
    /// from it for them.
    static func unplacedText(_ reason: String) -> String {
        "The application is in a window whose place on the screen was not read (\(reason)); its frames are in the window's own coordinates"
    }

    /// How a caller makes an unplaced window full screen again: `window
    /// zoom`, which looks for the controls along the screen's top (since
    /// 2026-12-04), and, where that finds none, commands that need no place,
    /// the window's own controls found by `hit`. A window past the screen's
    /// side edge is placed since the same day; one covered by another, or
    /// with two windows of one application on a simulator, is not.
    static let recoveryText = "To make it full screen: window zoom, which looks for the window's controls along the top of the screen when its window is the one in front (launch brings it there; --pid names its application when another is the foreground one). "
        + "If it finds none: look at the screen (screenshot) for the window's controls, three dots at its top-left; "
        + "hit <x> <y> there answers window-controls:<bundle id>; tap there opens the controls; "
        + "hit a little to the right finds Zoom-button, and tap on it fills the screen. Confirm each with hit before the tap."

    static let confirmedNote = "The application is in a window. Its elements' frames are given in screen points: the window's own coordinates moved by the window's place, which an earlier command measured by hit tests and this command's hit tests at its edges found unchanged."

    /// For results: the window and how its place was read. `byHits` says a
    /// simulator's window was measured by hit tests, as a device's is, and
    /// not read from SpringBoard's card
    /// (`SimulatorAccessibilitySession.readWindowPlace`).
    /// `confirmed` says the place is an earlier command's measurement that
    /// this command's hit tests found unchanged (`WindowPlace.confirms`).
    func json(byHits: Bool, confirmed: Bool = false) -> [String: Any] {
        switch self {
        case .placed(let frame) where confirmed:
            return ["placed": true, "source": "hit-tests", "confirmed": true,
                    "frame": ["x": frame.x, "y": frame.y, "width": frame.width, "height": frame.height],
                    "note": Self.confirmedNote]
        case .placed(let frame):
            return ["placed": true, "source": byHits ? "hit-tests" : "springboard-card",
                    "frame": ["x": frame.x, "y": frame.y, "width": frame.width, "height": frame.height],
                    "note": "The application is in a window. Its elements' frames are given in screen points: the window's own coordinates moved by the window's place, "
                        + (byHits ? "measured by hit tests once per command." : "read from SpringBoard's card for the application once per command.")]
        case .unplaced(let reason):
            return ["placed": false, "reason": reason,
                    "note": "The application is in a window whose place on the screen was not read: its elements' frames are in the window's own coordinates, not on the screen, and selector commands are refused at the hit test. " + Self.recoveryText]
        }
    }
}

/// The per-platform text of accessibility results. The physical values are
/// the strings the physical commands have always printed.
struct AccessibilityPlatform: Sendable {
    let backend: String
    /// JSON key naming the resolved identifier in a tree or wait result.
    let resolvedKey: String
    /// Reported in a tree; nil omits it.
    let deviceAPIVersion: Int?
    /// How the foreground process is chosen, lowercase, for error messages.
    let selectionSubject: String
    /// `application.selection` without a PID.
    var selection: String
    /// Prefix of a wrapped tree or wait failure.
    let failurePrefix: String
    let treeSelectionLimitation: String
    let waitSelectionLimitation: String
    let cleanupLimitation: String
    /// Whether `--pid` may also name a process the foreground one shows in a
    /// remote element: a web page inside Safari on a simulator, where the
    /// browser is the foreground application (the human owner's word of
    /// 2026-11-21), and on a phone or iPad since the human owner's word of
    /// 2026-11-25, for a web view embedded in native content, whose page is
    /// neither the display-centre process nor its host. Not on an Apple TV
    /// (a focus-driven display), where `--pid` stays as narrow as before.
    var acceptsShownProcess = false

    var capitalizedSelectionSubject: String { selectionSubject.prefix(1).uppercased() + selectionSubject.dropFirst() }

    static let physical = AccessibilityPlatform(
        backend: "coredevice-direct", resolvedKey: "resolvedCoreDeviceUUID", deviceAPIVersion: 26,
        selectionSubject: "foreground", selection: "centre-hit-test", failurePrefix: "Direct physical",
        treeSelectionLimitation: "The foreground process is the one at the display centre, which may be an overlay (an alert, Control Centre) or a web page, except that a frontmost application that does not fill the display (an iPad's window) is chosen over another process at the centre that it does not show. This is not a combined display tree.",
        waitSelectionLimitation: "Every poll re-selects the foreground process: the one at the display centre, or a frontmost application that does not fill the display (an iPad's window) over another process at the centre that it does not show. The condition is evaluated in that poll's process.",
        cleanupLimitation: "A disable acknowledgement is not independent verification of phone-side subscription teardown.",
        acceptsShownProcess: true)
}

extension AccessibilitySession: AccessibilityValueSetting {
    var platform: AccessibilityPlatform { .physical }
}
