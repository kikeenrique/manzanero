import Foundation

/// `back [--pid <pid>]`: the accessibility escape action, sent to what is on
/// top at the centre of the application's screen or window
/// (docs/guides/direct-accessibility.md#going-back-back).
///
/// Escape is what VoiceOver's two-finger scrub sends: UIKit hands it up
/// from the element it reaches until something takes it, so a navigation
/// stack goes back a level, a sheet that can be dismissed is dismissed and a
/// popover closes. Sent to the application's own element it is answered
/// `false` whatever is on the screen (an iOS 27.2 simulator, 2026-12-03),
/// so it goes to the element a container hit test answers at the centre of
/// the application's display, or of its window when the application is in
/// one: what is drawn on top there. Its number, 2, was read from the Mac's
/// AccessibilityPlatformTranslation (docs/internals/accessibility-protocol.md).
///
/// An alert in front is refused before anything is sent, by the human
/// owner's decision of 2026-12-03: escape answers an alert with its cancel
/// button, which is the alert's choice and not the caller's. An alert is a
/// visible element of a `_UIAlertController…` class (UIKit's, which
/// SwiftUI's alerts and confirmation dialogs use too).
///
/// The device's `true` says that something took the escape, not that the
/// screen changed (a sheet presented with `interactiveDismissDisabled`
/// answers `true` and stays), so the application's tree is read again after
/// a pause and compared: `screenChanged`. A `false` fails the command: there
/// was nothing to go back to there.
struct AccessibilityBack: Sendable, Equatable {
    static let operation = "back"
    let pid: Int32?

    /// Operands: `[pid]`.
    init(_ operands: [String]) throws {
        switch operands.count {
        case 0: pid = nil
        case 1:
            guard let pid = Int32(operands[0]), pid > 0 else { throw CommandFailure.usage("back --pid must be a positive PID. Nothing was sent.") }
            self.pid = pid
        default: throw CommandFailure.usage("back takes no operands other than an optional positive --pid. Nothing was sent.")
        }
    }

    /// The escape action's number in AccessibilityPlatformTranslation.
    static let escapeAction = AccessibilityRequest.Action.escape
    /// How long the screen is left to settle before it is read again: a
    /// pop or a sheet's dismissal animates for about a third of a second.
    static let settleSeconds = 0.8

    static let focusRefusal = "back is refused on an Apple TV: it is driven by focus, and its own way back is the remote's Menu button (remote menu). Nothing was sent."

    static let execution = "The display, the foreground application (or --pid's, with the rules press applies to it) and its whole tree, read once: a visible element of an alert (a _UIAlertController… class) refuses the command before anything is sent. Then one container hit test at the centre of the application's display, or of its window when it is in one, and an element hit test at the same point when another process answers the container hit (a host such as watchOS's Carousel); the answering element must be the application's, and the application, foreground and display are read again. Then one accessibility escape action (type 7, action 2) on that element, a pause, and the application's tree read again to compare. A false answer fails the command. No touch, no key, no fallback or replay."

    static func plan(_ back: AccessibilityBack, backend: String) -> [String: Any] {
        ["backend": backend, "operation": operation, "pid": back.pid.map { Int($0) as Any } ?? NSNull(),
         "deviceLease": "taken (input)", "action": "escape (type 7, action 2)", "execution": execution]
    }

    /// Whether a tree has an alert in front: a visible element of one of
    /// UIKit's alert controller classes. Returns its title when it has one.
    static func alert(in nodes: [AccessibilitySnapshot.Node]) -> (found: Bool, title: String?) {
        let views = nodes.filter { node in
            [node.nativeAttributes?["5003"], node.nativeAttributes?["5004"]].contains { $0?.hasPrefix("_UIAlertController") == true }
        }
        guard views.contains(where: { $0.visible != false }) else { return (false, nil) }
        for view in views { if case .string(let title)? = view.label, !title.isEmpty { return (true, title) } }
        return (true, nil)
    }

    static func alertRefusal(_ title: String?) -> String {
        "An alert is in front\(title.map { " (\"\($0)\")" } ?? ""): back is refused, because the escape action answers an alert with its cancel button, a choice that belongs to the alert. Press the button you mean (press --label <button> --trait button). Nothing was sent."
    }

    /// What a screen shows, for comparing the trees before and after: each
    /// visible element's class, label, identifier, value and frame.
    static func signature(_ nodes: [AccessibilitySnapshot.Node]) -> [String] {
        nodes.filter { $0.visible != false }.map { node in
            let frame = node.frame.map { "\(Int($0.x.rounded())),\(Int($0.y.rounded())),\(Int($0.width.rounded())),\(Int($0.height.rounded()))" } ?? "-"
            return [node.nativeAttributes?["5003"] ?? "", String(describing: node.label), String(describing: node.identifier),
                    String(describing: node.value), frame].joined(separator: "|")
        }.sorted()
    }

    func execute(device: String, resolved: String, session: any AccessibilityExchange, display: () throws -> AccessibilityDisplay,
                 settle: () -> Void = { Thread.sleep(forTimeInterval: AccessibilityBack.settleSeconds) }) throws -> Data {
        defer { session.close() }
        let platform = session.platform
        var stage = "display"
        var sent = false
        do {
            let geometry = try display()
            if geometry.focusDriven { throw CommandFailure.usage(Self.focusRefusal) }
            stage = "start"
            try session.start()
            stage = "select-process"
            let guards = DirectAccessibilityAction(guardsFor: Self.operation, by: "identifier", text: "-", pid: pid)
            let foreground = try guards.selectForeground(session: session, geometry: geometry).pid
            let chosen = try guards.chooseProcess(selected: foreground, session: session, focusDriven: geometry.focusDriven)
            stage = "application"
            let root = try session.application(pid: chosen.pid)
            stage = "snapshot"
            let before = try AccessibilitySnapshot.normalize(session.snapshot(root), root: root)
            let alert = Self.alert(in: before)
            if alert.found { throw CommandFailure(.targetUnresolved, Self.alertRefusal(alert.title), inputSent: .none) }
            var centre = (x: geometry.bounds.x + geometry.bounds.width / 2, y: geometry.bounds.y + geometry.bounds.height / 2)
            var windowJSON: [String: Any]?
            switch session.window(pid: root.pid) {
            case .placed(let frame)?:
                centre = (frame.x + frame.width / 2, frame.y + frame.height / 2)
                windowJSON = ["placed": true, "frame": ["x": frame.x, "y": frame.y, "width": frame.width, "height": frame.height]]
            case .unplaced(let reason)?:
                throw CommandFailure(.targetUnresolved, "\(ApplicationWindow.unplacedText(reason)), so the centre of its window is not known. Nothing was sent.", inputSent: .none)
            case nil: break
            }
            stage = "centre-hit"
            let place = windowJSON == nil ? "screen" : "window"
            var found = "container hit test at the centre"
            let container = try session.pointHit(x: centre.x, y: centre.y, container: true)
            var answer: AccessibilityRequest.Token?
            if case .element(let token) = container { answer = token }
            if answer?.pid != root.pid {
                // A host process can answer the container hit over an
                // application it shows (Carousel over a watch app): an element
                // hit at the same point then names the application's own
                // element, which escape is handed up from as well.
                if case .element(let token) = try session.pointHit(x: centre.x, y: centre.y, container: false), token.pid == root.pid {
                    answer = token
                    found = "element hit test at the centre"
                }
            }
            guard let target = answer else {
                throw CommandFailure(.targetUnresolved, "A container hit test at the centre of the application's \(place) (\(centre.x), \(centre.y)) was refused, so there is no element to send the escape to. Nothing was sent.", inputSent: .none)
            }
            guard target.pid == root.pid else {
                throw CommandFailure(.targetUnresolved, "The element at the centre of the application's \(place) belongs to another process (pid \(target.pid)), such as a system alert or overlay, not to the application (pid \(root.pid)). Nothing was sent.", inputSent: .none)
            }
            stage = "application/display-recheck"
            let again = try session.application(pid: root.pid)
            guard again.pid == root.pid, again.objectID == root.objectID else {
                throw CommandFailure(.preconditionChanged, "application identity changed before the escape. Nothing was sent.", inputSent: .none)
            }
            guard try session.foregroundProcess(geometry).pid == foreground else {
                throw CommandFailure(.preconditionChanged, "\(platform.selectionSubject) process changed before the escape. Nothing was sent.", inputSent: .none)
            }
            guard try display() == geometry else {
                throw CommandFailure(.preconditionChanged, "display geometry changed before the escape. Nothing was sent.", inputSent: .none)
            }
            try Task.checkCancellation()
            stage = "escape"
            sent = true
            let accepted = try session.performAction(target, action: Self.escapeAction) {}
            guard accepted else {
                throw CommandFailure(.targetUnresolved, "Nothing went back: the escape action sent to the element at the centre of the application's \(windowJSON == nil ? "screen" : "window") answered false, so nothing there takes it (a root screen with nothing to go back to, or a view that ignores escape). The screen was not changed by it.", inputSent: .none)
            }
            stage = "settle"
            settle()
            stage = "after-snapshot"
            let fresh = try session.application(pid: root.pid)
            let after = try AccessibilitySnapshot.normalize(session.snapshot(fresh), root: fresh)
            let changed = Self.signature(before) != Self.signature(after)
            try Task.checkCancellation()
            var result: [String: Any] = ["backend": platform.backend, "operation": Self.operation, "device": device, platform.resolvedKey: resolved,
                "application": guards.applicationJSON(root.pid, centre: foreground, platform: session.selectionPlatform, shown: chosen.shown,
                                                     placedWindow: chosen.placedWindow),
                "action": "escape", "accepted": true, "status": changed ? "went-back" : "accepted-no-change",
                "screenChanged": changed, "coordinateSpace": "device-logical-points",
                "target": ["pid": Int(target.pid), "handle": ElementHandle(pid: target.pid, objectID: target.objectID).description,
                           "point": ["x": centre.x, "y": centre.y], "found": found],
                "note": changed
                    ? "The application took the escape and its tree changed. Read the screen to see where it went."
                    : "The application took the escape, but its tree did not change in \(Self.settleSeconds) s: a sheet that cannot be dismissed answers this way. Read the screen before trying anything else."]
            if let windowJSON { result["applicationWindow"] = windowJSON }
            return try ReceiptSeconds.data(result)
        } catch let failure as CommandFailure {
            throw sent || failure.inputSent != .none ? failure : failure.noInputSent()
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            let message = "back failed at stage=\(stage): \(error)"
            throw sent ? CommandFailure(.inputOutcomeUnknown, message, inputSent: .possible) : CommandFailure(.transportFailed, message + " Nothing was sent.", inputSent: .none)
        }
    }
}
