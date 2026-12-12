import Foundation

/// `hit <x> <y> [--pid <pid>]`: what a tap at a point would reach, by the
/// hit test `press` relies on, read only (docs/guides/direct-accessibility.md#what-a-tap-would-reach-hit).
///
/// The point is normalized to the current interface, as `tap` takes it, and
/// turned into interface points by the same display reading the press
/// guards use (the interface display, its orientation). One hit test there,
/// then the answering element's live attributes, and the application's tree
/// to say whether that element is in it. Nothing is sent: an observation,
/// with no lease, no quarantine and no handoff pause.
///
/// An Apple TV has no pointer and its hit test can answer the system
/// process, so a press there makes none; `hit` is refused there as a usage
/// error. On a physical iPad an application in a window whose place is not
/// read is reported as such: the point is the screen's while the
/// application's frames are its window's own, so no frame is compared.
struct HitTest: Sendable, Equatable {
    static let operation = "hit"
    let x: Double
    let y: Double
    let pid: Int32?

    /// Operands: `<x> <y> [pid]`.
    init(_ operands: [String]) throws {
        guard (2...3).contains(operands.count), let x = Double(operands[0]), let y = Double(operands[1]),
              x.isFinite, y.isFinite, (0...1).contains(x), (0...1).contains(y) else {
            throw CommandFailure.usage("hit takes normalized x and y in 0...1, and an optional positive --pid. Nothing was sent.")
        }
        if operands.count == 3 {
            guard let pid = Int32(operands[2]), pid > 0 else { throw CommandFailure.usage("hit --pid must be a positive PID. Nothing was sent.") }
            self.pid = pid
        } else { pid = nil }
        self.x = x
        self.y = y
    }

    static let focusRefusal = "hit is refused on an Apple TV: it is driven by focus and has no pointer, and its hit test can answer the system process, so press makes none there; read the focus from a tree instead. Nothing was sent."

    static let execution = "Read only. The display (the interface display and its orientation, as touch and the press guards read it), the foreground application (or --pid's), one hit test at the point in interface points, the answering element's live attributes (label, frame, identifier, enabled, visible, then value), and one snapshot of the application's tree to say whether that element is in it (the same object, or an element with its frame and identifier, or its label without one, in its process); then the application, foreground and display rechecked. No lease, no input, no action. Refused on an Apple TV."

    static func plan(_ hit: HitTest, backend: String) -> [String: Any] {
        ["backend": backend, "operation": operation, "readOnly": true, "x": hit.x, "y": hit.y,
         "pid": hit.pid.map { Int($0) as Any } ?? NSNull(), "deviceLease": "not taken (observation)",
         "coordinateSpace": "normalized-current-interface", "execution": execution]
    }

    func execute(device: String, resolved: String, session: any AccessibilityExchange, display: () throws -> AccessibilityDisplay) throws -> Data {
        defer { session.close() }
        let platform = session.platform
        var stage = "display"
        do {
            let geometry = try display()
            if geometry.focusDriven { throw CommandFailure.usage(Self.focusRefusal) }
            stage = "start"
            try session.start()
            // The answering element's visibility is its live attribute 32,
            // read with its other attributes; the tree gives only frames,
            // identifiers, labels and traits, so a simulator leaves every
            // element's snapshot visibility unread.
            session.defersVisibility()
            stage = "select-process"
            let foreground = try session.foregroundProcess(geometry).pid
            let selected = pid ?? foreground
            stage = "application"
            let root = try session.application(pid: selected)
            let bounds = geometry.bounds
            let point = (x: bounds.x + x * bounds.width, y: bounds.y + y * bounds.height)
            stage = "hit"
            let hit: AccessibilityRequest.Token
            switch try session.pointHit(x: point.x, y: point.y, container: false) {
            case .element(let token): hit = token
            case .refused(let code):
                // Error 8 is the one refusal read for what it means: no
                // accessibility element at the point. Any other still fails.
                guard code == Self.noElementCode else { throw AccessibilityResponse.refusalFailure(code) }
                return try noElement(device: device, resolved: resolved, session: session, display: display, geometry: geometry,
                                     foreground: foreground, selected: selected, root: root, point: point, stage: &stage)
            }
            stage = "hit-attributes"
            guard case .dictionary(let live) = try session.attributes([3, 21, 25, 27, 32], of: hit) else {
                throw CommandFailure(.preconditionChanged, "the answering element's attributes are not a dictionary", inputSent: .none)
            }
            // The value is read on its own: an element without one may
            // refuse the request, which must not lose the rest.
            let valueFields: [String: AccessibilityArchiveValue]
            if case .dictionary(let fields)? = try? session.attributes([AccessibilityRequest.valueAttribute], of: hit) { valueFields = fields } else { valueFields = [:] }
            let liveFrame = try live["21"].flatMap { try AccessibilitySnapshot.rectangle($0) }
            stage = "snapshot"
            let bounded = try AccessibilitySnapshot.normalize(session.snapshot(root), root: root, maxNodes: TreeBound.maximumNodes, truncating: true,
                                                              unreadVisibility: true)
            let window = session.window(pid: root.pid) ?? ApplicationWindow.unnoticed(root: bounded.nodes.first, display: geometry)
            var unplaced: String?
            if case .unplaced(let reason)? = window { unplaced = reason }
            // The same object, or, as the press guard accepts it, an element
            // in the same process with the live frame and the identifier (or
            // the label without one): a table row is answered by another
            // object than the tree's. Not by frame in an unplaced window.
            let identifier = live["25"].flatMap(AccessibilityArchiveValue.plainText)
            let label = live["3"].flatMap(AccessibilityArchiveValue.plainText)
            var match = "none"
            var node = bounded.nodes.first { $0.token.pid == hit.pid && $0.token.objectID == hit.objectID }
            if node != nil { match = "same-object" }
            else if unplaced == nil, let liveFrame {
                node = bounded.nodes.first { candidate in
                    guard candidate.token.pid == hit.pid, candidate.frame == liveFrame else { return false }
                    if case .string(let own)? = candidate.identifier, !own.isEmpty { return own == identifier }
                    if case .string(let own)? = candidate.label, !own.isEmpty { return own == label }
                    return false
                }
                if node != nil { match = "same-element" }
            }
            stage = "letterbox"
            // Reported only: the point is the screen's either way.
            let offset = (try? DirectAccessibilityAction(guardsFor: Self.operation, by: "identifier", text: "-", pid: nil)
                .letterboxOffset(geometry: geometry, session: session, root: root)) ?? (dx: 0, dy: 0)
            try recheck(session: session, display: display, geometry: geometry, foreground: foreground, selected: selected, root: root, stage: &stage)
            var element: [String: Any] = ["pid": Int(hit.pid), "handle": ElementHandle(pid: hit.pid, objectID: hit.objectID).description]
            if let label { element["label"] = label }
            if let identifier { element["identifier"] = identifier }
            if let value = valueFields["53"].flatMap(AccessibilityArchiveValue.plainText) { element["value"] = value }
            if let liveFrame { element["frame"] = ["x": liveFrame.x, "y": liveFrame.y, "width": liveFrame.width, "height": liveFrame.height] }
            if let enabled = live["27"].flatMap(AccessibilityResponse.booleanResult) { element["enabled"] = enabled }
            if let visible = live["32"].flatMap(AccessibilityResponse.booleanResult) { element["visible"] = visible }
            if let node {
                element["traits"] = node.traits ?? NSNull()
                element["traitNames"] = node.traitNames ?? []
                element["nodeId"] = node.id
            } else {
                element["traitNamesUnavailable"] = "Traits are read from a tree, and this element is not in the application's tree."
            }
            var result: [String: Any] = ["backend": platform.backend, "operation": Self.operation, "readOnly": true, "sent": false,
                "device": device, platform.resolvedKey: resolved,
                "application": ["pid": Int(selected), "selection": pid == nil ? session.selectionPlatform.selection : "explicit-pid"],
                "foregroundPid": Int(foreground), "point": ["x": point.x, "y": point.y], "normalized": ["x": x, "y": y],
                "interface": ["x": bounds.x, "y": bounds.y, "width": bounds.width, "height": bounds.height, "orientation": geometry.orientation],
                "coordinateSpace": "device-logical-points", "element": element,
                "inApplicationTree": node != nil, "treeMatch": match, "answeredByApplicationProcess": hit.pid == selected,
                "note": Self.note(inTree: node != nil, ownProcess: hit.pid == selected, unplaced: unplaced)]
            if let truncation = bounded.truncation {
                result["treeTruncated"] = true
                result["treeNote"] = "The application's tree was larger than \(truncation.maxNodes) nodes and was read in part, so an element missing from it may be in the part left out."
            }
            if let unplaced { result["applicationWindow"] = ["placed": false, "reason": unplaced] }
            if case .placed(let frame)? = window {
                result["applicationWindow"] = ["placed": true, "frame": ["x": frame.x, "y": frame.y, "width": frame.width, "height": frame.height]]
            }
            if offset.dx != 0 || offset.dy != 0 { result["letterboxOffset"] = ["dx": offset.dx, "dy": offset.dy] }
            result["cleanup"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(DirectPhysicalAccessibility.Cleanup(session.close())))
            return try ReceiptSeconds.data(result)
        } catch {
            let cleanup = DirectPhysicalAccessibility.Cleanup(session.close())
            if error is CancellationError || Task.isCancelled { throw CancellationError() }
            if let failure = error as? CommandFailure, failure.code == .usage { throw failure }
            let reason = "\(error)".hasSuffix(".") ? "\(error)" : "\(error)."
            throw CommandFailure("\(platform.failurePrefix) hit failed: \(reason) AX hit stage=\(stage). Nothing was sent. Subscription cleanup: \(cleanup.subscriptionStop); confirmed=\(cleanup.confirmed).", wrapping: error).noInputSent()
        }
    }

    /// The refusal a hit test with the default client type gives at a point
    /// where no accessibility element is: an empty area of an app, and on a
    /// phone the status bar and the home indicator's strip, where the
    /// container hit names the application's own process (2026-11-30,
    /// docs/guides/direct-accessibility.md#what-a-tap-would-reach-hit).
    static let noElementCode: Int64 = 8

    /// No element at the point: the device refused the hit with error 8.
    /// One container hit test (client type 2, which answers the enclosing
    /// container where the default type is refused) names the process that
    /// owns the point, and the application, foreground and display are
    /// rechecked as for an element. A refused container hit is reported as
    /// `container: null`.
    private func noElement(device: String, resolved: String, session: any AccessibilityExchange,
                           display: () throws -> AccessibilityDisplay, geometry: AccessibilityDisplay,
                           foreground: Int32, selected: Int32, root: AccessibilityRequest.Token,
                           point: (x: Double, y: Double), stage: inout String) throws -> Data {
        let platform = session.platform
        stage = "container-hit"
        var container: [String: Any]?
        var containerPid: Int32?
        if case .element(let token) = try session.pointHit(x: point.x, y: point.y, container: true) {
            containerPid = token.pid
            var fields: [String: Any] = ["pid": Int(token.pid), "handle": ElementHandle(pid: token.pid, objectID: token.objectID).description]
            stage = "container-attributes"
            if case .dictionary(let live) = try session.attributes([3, 21, 25], of: token) {
                if let label = live["3"].flatMap(AccessibilityArchiveValue.plainText) { fields["label"] = label }
                if let identifier = live["25"].flatMap(AccessibilityArchiveValue.plainText) { fields["identifier"] = identifier }
                if let frame = try live["21"].flatMap({ try AccessibilitySnapshot.rectangle($0) }) {
                    fields["frame"] = ["x": frame.x, "y": frame.y, "width": frame.width, "height": frame.height]
                }
            }
            container = fields
        }
        // Whether the application is in a window, as the element path says
        // it: an unplaced window's point of the screen is not a point of its
        // frames (the iPad mini on 2026-12-01 answered no element at the
        // centre of a windowed probe, and this answer said nothing of it).
        stage = "snapshot"
        let rootNode = try AccessibilitySnapshot.normalize(session.snapshot(root), root: root, maxNodes: 1, truncating: true,
                                                           unreadVisibility: true).nodes.first
        let window = session.window(pid: root.pid) ?? ApplicationWindow.unnoticed(root: rootNode, display: geometry)
        try recheck(session: session, display: display, geometry: geometry, foreground: foreground, selected: selected, root: root, stage: &stage)
        let bounds = geometry.bounds
        var result: [String: Any] = ["backend": platform.backend, "operation": Self.operation, "readOnly": true, "sent": false,
            "device": device, platform.resolvedKey: resolved,
            "application": ["pid": Int(selected), "selection": pid == nil ? session.selectionPlatform.selection : "explicit-pid"],
            "foregroundPid": Int(foreground), "point": ["x": point.x, "y": point.y], "normalized": ["x": x, "y": y],
            "interface": ["x": bounds.x, "y": bounds.y, "width": bounds.width, "height": bounds.height, "orientation": geometry.orientation],
            "coordinateSpace": "device-logical-points", "element": NSNull(),
            "hitRefused": ["deviceError": Int(Self.noElementCode), "meaning": "no accessibility element at this point"],
            "container": container ?? NSNull(),
            "inApplicationTree": false, "treeMatch": "none",
            "answeredByApplicationProcess": containerPid.map { $0 == selected } as Any? ?? NSNull(),
            "note": Self.noElementNote(containerPid: containerPid, selected: selected)]
        switch window {
        case .unplaced(let reason)?: result["applicationWindow"] = ["placed": false, "reason": reason]
        case .placed(let frame)?:
            result["applicationWindow"] = ["placed": true, "frame": ["x": frame.x, "y": frame.y, "width": frame.width, "height": frame.height]]
        case nil: break
        }
        result["cleanup"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(DirectPhysicalAccessibility.Cleanup(session.close())))
        return try ReceiptSeconds.data(result)
    }

    /// The application, the foreground process and the display, read again:
    /// a change fails the command.
    private func recheck(session: any AccessibilityExchange, display: () throws -> AccessibilityDisplay, geometry: AccessibilityDisplay,
                         foreground: Int32, selected: Int32, root: AccessibilityRequest.Token, stage: inout String) throws {
        stage = "application/display-recheck"
        let after = try session.application(pid: selected)
        guard after.pid == root.pid, after.objectID == root.objectID else {
            throw CommandFailure(.preconditionChanged, "application identity changed during the hit test", inputSent: .none)
        }
        guard try session.foregroundProcess(geometry).pid == foreground else {
            throw CommandFailure(.preconditionChanged, "\(session.platform.selectionSubject) process changed during the hit test", inputSent: .none)
        }
        guard try display() == geometry else {
            throw CommandFailure(.preconditionChanged, "display geometry changed during the hit test", inputSent: .none)
        }
        try Task.checkCancellation()
    }

    static func noElementNote(containerPid: Int32?, selected: Int32) -> String {
        var note = "Accessibility's hit test answered no element at this point: the device refused it with error 8, its answer where no accessibility element is. A press or a gesture by element has nothing to resolve here, and a tap here reaches whatever is drawn, which accessibility does not describe."
        switch containerPid {
        case nil: note += " A container hit test at the point was refused too, so no process is named."
        case selected?: note += " A container hit test names an enclosing element of the application's own process: no element covers the point, which can be a part of the screen the system draws over the application, such as the status bar."
        case let other?: note += " A container hit test names an enclosing element of another process (pid \(other)), not the application's."
        }
        return note
    }

    /// The answer in words: what a tap there would reach, as accessibility
    /// models it.
    static func note(inTree: Bool, ownProcess: Bool, unplaced: String?) -> String {
        var note = inTree
            ? "Accessibility's hit test at this point answers an element of the application's tree: a press of that element passes the hit guard here, and a tap here reaches what accessibility places at the point."
            : ownProcess ? "Accessibility's hit test at this point answers an element of the application's process that its tree does not list."
                : "Accessibility's hit test at this point answers an element of another process (a system overlay, the keyboard, a hosted page or another application), not of the application's tree."
        note += " The hit test is the app's own accessibility answer and can be wrong: what is drawn there is what a real touch reaches, so compare with a screenshot when it matters."
        if let unplaced {
            note += " " + ApplicationWindow.unplacedText(unplaced) + ", so the point is a point of the screen while those frames are not, and no frame was compared."
        }
        return note
    }
}
