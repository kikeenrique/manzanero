import Foundation

/// One native action after fresh sequential guards. These checks reduce stale
/// targeting; they are not an atomic transaction or XCTest hittability.
struct DirectAccessibilityAction {
    let action: AccessibilityRequest.Action
    var operation: String { operationName ?? (action == .press ? "press" : "scroll-to-visible") }
    let pid: Int32?
    let by: String
    let text: String
    /// `--index`: the position among the distinct matches, counted from 1.
    let index: Int?
    /// `--match`: how the selector's text is compared; exact unless given.
    var match: AccessibilitySelector.MatchMode = .exact
    /// `--trait`: public trait names every match must carry.
    var traits: [String] = []
    /// `--search`, scroll only: how many steps to look forward for a target
    /// that is not in the tree yet (a list that loads its rows as it moves).
    let search: Int?
    /// One session serves a whole search, and the standard allowance (256
    /// frames, 30 seconds) ends a long one: on an Apple TV 4K a search of
    /// 21 steps finished and one of about 39 stopped with "frame budget
    /// exceeded". A step is a scroll request and the snapshots that follow
    /// it until the tree settles, so each step adds to every limit.
    var sessionLimits: AccessibilitySession.Limits {
        guard let search else { return .standard }
        return .init(lifetime: .seconds(120 + 3 * search), frames: 256 + 32 * search,
                     callbackBytes: 40 * 1024 * 1024 + 2 * 1024 * 1024 * search)
    }
    static let searchOption = "--search"
    static let searchRange = 1...200
    /// How many anchors a search tries at one position before it stops.
    static let searchCandidates = 4
    /// `--toward`, with `--search`: the way the search moves; down unless given.
    let toward: SearchDirection
    /// A process that draws over the application in front and may be acted
    /// on although it is neither that application nor its host. No operand
    /// sets it: only `remote sleep` does, for an Apple TV's system UI
    /// process, whose Control Centre is on the screen while PineBoard is the
    /// frontmost application (`AppleTVPower`). `--pid` stays as narrow as
    /// `actionProcess` says.
    var overlayProcess: Int32? = nil
    /// The wait between two reads while a scrolled tree settles; tests make it free.
    var settlePause: () -> Void = { Thread.sleep(forTimeInterval: 0.15) }
    static let towardOption = "--toward"
    /// `press --tap-if-hidden`'s first step (`TapIfHiddenCommand`): the press's
    /// selection and guards up to the hit, read only, and the point a tap
    /// would take; no action is sent. Set by the trailing operands below,
    /// which only that command appends.
    private(set) var locatesForTap = false
    /// Two words, so a selector or PID that is itself the marker is never
    /// read as one: the shortest operands that carry it are three.
    static let tapLocateOperands = ["--locate-for-tap", "frame-centre"]
    static let locatePlan = "Read only, for press --tap-if-hidden: the press's foreground selection and two unique snapshots, then enabled, live identifier and frame, a live visibility that agrees with the snapshot (its value not required), the centre on the display, one hit test at it, and the application and display rechecked. Refused when the element reads visible and the hit answers it; otherwise returns the centre as a point of the current interface. No action is sent."
    /// A point gesture's first step by element (`ElementGestureCommand`):
    /// every guard of a press, read only, and the point the gesture takes
    /// instead of the press. Set by the trailing operands below, which only
    /// that command appends.
    private(set) var locatesForGesture = false
    static let gestureLocateOperands = ["--locate-for-gesture", "frame-centre"]
    static let gestureLocatePlan = "Read only, for a gesture by element: the press's foreground selection and two unique snapshots, then every press guard (enabled, visible in the snapshot and live, live identifier and frame, the centre on the display, a hit test there that answers the element, the application and display rechecked); an application in a window whose place was not read is refused. Returns the frame and its centre as a point of the current interface instead of pressing. No action is sent."
    /// Either read-only locate step: nothing is pressed or scrolled.
    var locates: Bool { locatesForTap || locatesForGesture }

    /// The edge of the tree a search step scrolls from.
    enum SearchDirection: String, CaseIterable, Sendable {
        case down, up, left, right

        /// How far a frame reaches in this direction; the largest is the anchor.
        func reach(_ frame: AccessibilitySnapshot.Frame) -> Double {
            switch self {
            case .down: frame.y + frame.height
            case .up: -frame.y
            case .right: frame.x + frame.width
            case .left: -frame.x
            }
        }
    }
    /// Set only by another operation that reuses these guards (set-value);
    /// it names that operation in messages instead of press.
    private var operationName: String? = nil

    /// The selector and guards for an operation other than press or scroll
    /// (`DirectAccessibilitySetValue`); `execute` is not used with it.
    init(guardsFor operation: String, by: String, text: String, pid: Int32?, index: Int? = nil, match: AccessibilitySelector.MatchMode = .exact,
         traits: [String] = []) {
        action = .press
        operationName = operation
        self.by = by
        self.text = text
        self.pid = pid
        self.index = index
        self.match = match
        self.traits = traits
        search = nil
        toward = .down
    }

    /// Operands: `[pid] <selector> [--trait <names>] [--match <mode>] [--index <n>] [--search <steps> [--toward <direction>]]`.
    init(_ input: CoreDeviceInput) throws {
        var operands = input.operands
        if operands.count >= 3, Array(operands.suffix(2)) == Self.tapLocateOperands {
            guard input.operation.hasPrefix("press-") else {
                throw CommandFailure.usage("The frame-centre tap belongs to press --tap-if-hidden.")
            }
            locatesForTap = true
            operands.removeLast(2)
        } else if operands.count >= 3, Array(operands.suffix(2)) == Self.gestureLocateOperands {
            guard input.operation.hasPrefix("press-") else {
                throw CommandFailure.usage("The gesture's locate step belongs to a gesture by element.")
            }
            locatesForGesture = true
            operands.removeLast(2)
        }
        if operands.count >= 5, operands[operands.count - 2] == Self.towardOption, operands[operands.count - 4] == Self.searchOption {
            guard let direction = SearchDirection(rawValue: operands[operands.count - 1]) else {
                throw CommandFailure.usage("\(Self.towardOption) is down, up, left or right, and belongs to scroll \(Self.searchOption).")
            }
            toward = direction
            operands.removeLast(2)
        } else { toward = .down }
        if operands.count >= 3, operands[operands.count - 2] == Self.searchOption {
            guard input.operation.hasPrefix("scroll-"), let steps = Int(operands[operands.count - 1]), Self.searchRange.contains(steps) else {
                throw CommandFailure.usage("\(Self.searchOption) belongs to scroll and must be a whole number of steps in \(Self.searchRange.lowerBound)...\(Self.searchRange.upperBound).")
            }
            search = steps
            operands.removeLast(2)
        } else { search = nil }
        index = try AccessibilitySelector.takeIndex(&operands, minimumCount: 3)
        let match = try AccessibilitySelector.takeMatch(&operands, minimumCount: 3)
        traits = try AccessibilitySelector.takeTraits(&operands, minimumCount: 3)
        guard Self.operations.contains(input.operation), (1...2).contains(operands.count),
              let text = operands.last, (1...4096).contains(text.utf8.count), !text.contains("\0") else {
            throw CommandFailure.usage("Native AX selector action requires an optional positive PID and 1...4096 UTF-8 bytes of exact selector without NUL.")
        }
        try match.validate(text)
        self.match = match
        if operands.count == 2 {
            guard let pid = Int32(operands[0]), pid > 0 else { throw CommandFailure.usage("Native AX selector PID must be positive.") }
            self.pid = pid
        } else { pid = nil }
        action = input.operation.hasPrefix("scroll-") ? .scrollToVisible : .press
        by = AccessibilitySelector.by(operation: input.operation)
        self.text = text
        try selector.validateTraits()
    }

    /// `press-…` and `scroll-…` for every selector kind.
    static let operations = AccessibilitySelector.operations("press") + AccessibilitySelector.operations("scroll")

    var selector: AccessibilitySelector { AccessibilitySelector(by: by, text: text, index: index, match: match, traits: traits) }

    /// With `session`, a snapshot whose visibility the session deferred has
    /// the visibility of every match read (`AccessibilitySelector.matches`);
    /// only the matches' visibility is consulted below.
    func resolve(_ snapshot: AccessibilityArchiveValue, root: AccessibilityRequest.Token,
                 session: (any AccessibilityExchange)? = nil) throws -> AccessibilitySnapshot.Node {
        try resolveCounting(snapshot, root: root, session: session).node
    }

    /// `resolve`, and how many distinct elements matched the selector, for
    /// refusals that say so.
    func resolveCounting(_ snapshot: AccessibilityArchiveValue, root: AccessibilityRequest.Token,
                         session: (any AccessibilityExchange)? = nil) throws -> (node: AccessibilitySnapshot.Node, matches: Int) {
        // One entry per distinct element; repeated paths must agree.
        var distinct: [AccessibilitySelector.Match] = []
        let found: [AccessibilitySelector.Match]
        if let session {
            found = try selector.matches(snapshot, root: root, session: session, failure: { failure($0, .transportFailed) })
        } else {
            found = try selector.matches(snapshot, root: root, failure: { failure($0, .transportFailed) })
        }
        for match in found {
            guard match.node.token.pid == root.pid else { throw failure("target belongs to another process", .targetUnresolved) }
            if let first = distinct.first(where: { sameIdentity($0.node.token, match.node.token) }) {
                guard first.attributes == match.attributes else {
                    throw failure("selector has multiple distinct or inconsistent matches", .targetUnresolved)
                }
            } else { distinct.append(match) }
        }
        guard let first = distinct.first else {
            throw failure(selector.by == "handle"
                ? "the handle's element is not in the fresh bounded snapshot: it is gone, was replaced, or belongs to another process than the one acted in (read a fresh tree for current handles)"
                : "selector has no match in the fresh bounded snapshot" + Self.traitClause(selector.traits), .targetUnresolved)
        }
        // The caller chose by position: the nth distinct element in node
        // order, whatever its visibility. The guards that follow (a second
        // snapshot with the same identity, live state, frame and hit) still
        // apply to it.
        if let index {
            guard index <= distinct.count else {
                throw failure("selector index \(index) is beyond the \(distinct.count) matching element(s): \(Self.describe(distinct.map(\.node)))", .targetUnresolved)
            }
            return (distinct[index - 1].node, distinct.count)
        }
        if distinct.count == 1 { return (first.node, 1) }
        // A list row and the text inside it often share one label, with only the
        // row visible (observed in Settings). When exactly one match is visible
        // and every other is explicitly hidden, the visible one is the target.
        // The same rule as a wait; any unknown visibility keeps it ambiguous.
        let shown = distinct.filter { $0.node.visible == true }
        guard shown.count == 1, distinct.allSatisfy({ $0.node.visible != nil }) else {
            throw failure("selector has multiple distinct or inconsistent matches: \(Self.describe(distinct.map(\.node)))", .targetUnresolved)
        }
        return (shown[0].node, distinct.count)
    }

    /// Looks forward for a target the tree does not hold yet. A list that
    /// loads its rows as it moves has only the rows near the screen in the
    /// tree: the tvOS probe's forty-row list showed 13, and each scroll to
    /// the lowest of them added one. Each step asks for the lowest element
    /// of a list to be scrolled into view, then reads the tree again once
    /// it has settled. It stops when the selector matches, when no anchor
    /// moves the tree along the axis (the end of the list), or after
    /// `maximum` steps. One way only, and never repeated.
    /// "Lowest" is for a search downward; `toward` makes it the highest,
    /// leftmost or rightmost instead. Returns the number of steps taken.
    func searchForward(maximum: Int, root: AccessibilityRequest.Token, session: any AccessibilityExchange,
                       displayHeight: Double, displayWidth: Double = .infinity, onSubmission: () -> Void,
                       pause: () -> Void = { Thread.sleep(forTimeInterval: 0.15) }) throws -> Int {
        func layout(_ nodes: [AccessibilitySnapshot.Node]) -> [String] {
            nodes.map { "\($0.token.objectID) \($0.frame.map { "\($0.x) \($0.y) \($0.width) \($0.height)" } ?? "")" }
        }
        func reach(_ node: AccessibilitySnapshot.Node) -> Double { node.frame.map(toward.reach) ?? 0 }
        /// Where a node sits along the axis the search moves on.
        func position(_ node: AccessibilitySnapshot.Node) -> Double? {
            node.frame.map { toward == .down || toward == .up ? $0.y : $0.x }
        }
        /// Whether the tree moved along the search's axis, the search's way:
        /// content moves up in a search downward. A strip that moves sideways
        /// during a search downward is another list, not progress; nor is a
        /// list that moved back, which a staggered list did on 2026-11-22
        /// (an anchor above the screen), and which counted as progress and
        /// walked the search back to the top.
        func progressed(_ before: [AccessibilitySnapshot.Node], _ after: [AccessibilitySnapshot.Node]) -> Bool {
            let positions = Dictionary(before.map { ($0.token.objectID, position($0)) }, uniquingKeysWith: { first, _ in first })
            let common = after.filter { positions[$0.token.objectID] != nil }
            guard !common.isEmpty else { return layout(after) != layout(before) }
            let forward = toward == .down || toward == .right ? -1.0 : 1.0
            var ahead = 0, back = 0
            for node in common {
                guard let old = positions[node.token.objectID] ?? nil, let new = position(node), new != old else { continue }
                if (new - old) * forward > 0 { ahead += 1 } else { back += 1 }
            }
            return ahead > back
        }
        /// The tree once it has stopped changing. A scroll is animated, and a
        /// list loads its next rows after it: read at once, the probe's list
        /// still had the old row as its lowest. Bounded: at most six reads.
        // The search reads frames, labels and identifiers, never a
        // visibility: a simulator's deferred visibility stays unread here.
        func settled() throws -> [AccessibilitySnapshot.Node] {
            var current = try AccessibilitySnapshot.normalize(session.snapshot(root), root: root, unreadVisibility: true)
            for _ in 0..<5 {
                pause()
                let next = try AccessibilitySnapshot.normalize(session.snapshot(root), root: root, unreadVisibility: true)
                if layout(next) == layout(current) { return next }
                current = next
            }
            return current
        }
        var steps = 0
        /// Candidates tried at this position that moved nothing along the axis.
        var failed = 0
        /// The line of the last anchor that moved the tree: the list being searched.
        var preferred: Double?
        while true {
            try Task.checkCancellation()
            let snapshot = try session.snapshot(root)
            if try !selector.matches(snapshot, root: root, unreadVisibility: true, failure: { failure($0, .transportFailed) }).isEmpty { return steps }
            let sent: CommandFailure.InputSent = steps > 0 ? .possible : .none
            guard steps < maximum else {
                throw failure("selector not found after \(steps) search step(s); the list was moved and not moved back", .targetUnresolved, inputSent: sent)
            }
            let nodes = try AccessibilitySnapshot.normalize(snapshot, root: root, unreadVisibility: true)
            // Not the list itself: a container taller than the display is the
            // lowest element of all once its content has grown, and scrolling
            // to it put the tvOS probe's list back at its top.
            let placed = nodes.dropFirst().filter {
                $0.token.pid == root.pid && ($0.frame?.height ?? 0) > 0 && ($0.frame?.height ?? 0) <= displayHeight
                    && ($0.frame?.width ?? 0) <= displayWidth
            }
            // Nor any other container: a strip as wide as the display reaches
            // further right than its last column. Elements without children.
            // And only ones that say what they are: the probe's tree also has
            // unnamed, hidden backdrops the size of the display.
            let leaves = placed.filter { $0.children.isEmpty && ($0.label != nil || $0.identifier != nil || $0.value != nil) }
            /// Where a node starts across the axis: the elements of one list
            /// share it (the probe's rows start at one x, its columns at one
            /// y). Their parents do not say: each row has a parent of its own.
            func line(_ node: AccessibilitySnapshot.Node) -> Double? {
                node.frame.map { toward == .down || toward == .up ? $0.x.rounded() : $0.y.rounded() }
            }
            // A screen can hold several lists, and the furthest element of
            // all may belong to another one: the tvOS probe's strip of
            // columns lies below its list of rows. So each line offers its
            // furthest element, and they are tried in turn until one moves
            // the tree along the axis: the line that moved last first, then
            // by reach. Hidden elements get no preference: the probe's rows
            // have hidden parts on screen, and a hidden row above the screen
            // moved a search downward back up.
            // A line with one element is no list along this axis (each
            // column of the strip, in a search downward), and scrolling to
            // it would move a list that runs the other way: such lines are
            // left out when another remains.
            var candidates: [AccessibilitySnapshot.Node] = []
            let groups = Dictionary(grouping: leaves.isEmpty ? Array(placed) : leaves, by: { line($0) ?? .nan }).values
            let along = groups.filter { Set($0.compactMap(position)).count > 1 }
            // When no line holds a list along the axis (a staggered list,
            // whose rows each start at their own x), every element is a line
            // of its own. Then leave out the ones that form a list the other
            // way, sharing a position along the axis with others, such as the
            // probe's strip of columns in a search upward.
            func across(_ node: AccessibilitySnapshot.Node) -> Double { position(node)?.rounded() ?? .nan }
            let crosswise = Set(Dictionary(grouping: leaves.isEmpty ? Array(placed) : leaves, by: across).values
                .filter { $0.count > 1 && Set($0.compactMap(line)).count > 1 }.joined().map(\.token.objectID))
            let lone = Array(groups).filter { $0.contains { !crosswise.contains($0.token.objectID) } }
            for group in along.isEmpty ? (lone.isEmpty ? Array(groups) : lone) : along {
                if let furthest = group.max(by: { reach($0) < reach($1) }) { candidates.append(furthest) }
            }
            candidates.sort { first, second in
                let listed = (preferred != nil && line(first) == preferred, preferred != nil && line(second) == preferred)
                if listed.0 != listed.1 { return listed.0 }
                if reach(first) != reach(second) { return reach(first) > reach(second) }
                return first.token.objectID < second.token.objectID
            }
            // The rows themselves too: a watch shrinks a list's rows towards
            // its edges, so the texts inside them start at different x and
            // few share a line, while the rows do (Watch Ultra Settings on
            // 2026-11-21: texts at x 42.5, 43.8 and 85, rows at x 2; the
            // search stopped after one step). Rows come after the texts when
            // some texts form a list, and before them when none do.
            let rows = placed.filter { !$0.children.isEmpty && ($0.label != nil || $0.identifier != nil) }
            let rowGroups = Dictionary(grouping: rows, by: { line($0) ?? .nan }).values.filter { Set($0.compactMap(position)).count > 1 }
            let known = Set(candidates.map(\.token.objectID))
            let rowCandidates = rowGroups.compactMap { $0.max(by: { reach($0) < reach($1) }) }
                .filter { !known.contains($0.token.objectID) }
                .sorted { reach($0) != reach($1) ? reach($0) > reach($1) : $0.token.objectID < $1.token.objectID }
            candidates = along.isEmpty ? rowCandidates + candidates : candidates + rowCandidates
            guard !candidates.isEmpty else {
                throw failure("selector not found and the tree has no element to scroll from", .targetUnresolved, inputSent: sent)
            }
            guard failed < min(candidates.count, Self.searchCandidates) else {
                throw failure("selector not found: the list stopped moving after \(steps) search step(s)", .targetUnresolved, inputSent: sent)
            }
            let anchor = candidates[failed]
            _ = try session.performAction(anchor.token, action: .scrollToVisible, onSubmission: onSubmission)
            steps += 1
            let after = try settled()
            if progressed(Array(nodes), after) {
                failed = 0
                preferred = line(anchor)
            } else { failed += 1 }
        }
    }

    /// What an ambiguous selector matched, so the caller can choose a unique
    /// identifier or a position instead: at most five elements, in the
    /// order `--index` counts them, with their identifier, visibility and
    /// frame. Nothing is chosen for the caller.
    static func describe(_ nodes: [AccessibilitySnapshot.Node]) -> String {
        let listed = nodes.prefix(5).map { node -> String in
            var parts: [String] = []
            if case .string(let identifier) = node.identifier { parts.append("identifier '\(identifier.prefix(120))'") } else { parts.append("no identifier") }
            parts.append(node.visible.map { $0 ? "visible" : "hidden" } ?? "visibility unknown")
            if let frame = node.frame {
                parts.append("frame \(Int(frame.x.rounded())),\(Int(frame.y.rounded())) \(Int(frame.width.rounded()))x\(Int(frame.height.rounded()))")
            }
            if let names = node.traitNames, !names.isEmpty { parts.append("traits \(names.joined(separator: " "))") }
            return parts.joined(separator: ", ")
        }
        let more = nodes.count > listed.count ? "; and \(nodes.count - listed.count) more" : ""
        return "\(nodes.count) elements (\(listed.joined(separator: "; "))\(more)). Select one by a unique identifier, by a trait only it carries with --trait, or by its position in this list with --index"
    }

    func execute(session: any AccessibilityExchange, display: () throws -> AccessibilityDisplay) throws -> Data {
        defer { session.close() }
        let platform = session.platform
        var state = "not-sent"
        var stage = "display"
        do {
            let geometry = try display()
            if locatesForTap, geometry.focusDriven { throw failure(TapIfHiddenCommand.focusRefusal, .unsupportedOperation) }
            if locatesForGesture, geometry.focusDriven { throw failure(ElementGestureCommand.locateFocusRefusal, .unsupportedOperation) }
            stage = "start"
            try session.start()
            // Every visibility this command consults is a match's: a
            // simulator snapshot that needs live visibility reads only those
            // (`AccessibilitySelector.matches(_:root:session:failure:)`).
            session.defersVisibility()
            stage = "select-process"
            let selected = try selectForeground(session: session, geometry: geometry)
            let (process, shown, placedWindow) = try chooseProcess(selected: selected.pid, session: session, focusDriven: geometry.focusDriven)
            stage = "application"
            let root = try session.application(pid: process)
            var searchSteps: Int?
            if let search, action == .scrollToVisible {
                stage = "search"
                searchSteps = try searchForward(maximum: search, root: root, session: session, displayHeight: geometry.bounds.height, displayWidth: geometry.bounds.width, onSubmission: { state = "search-submitted" })
            }
            stage = "first-snapshot"
            let first = try resolve(session.snapshot(root), root: root, session: session)
            stage = "second-snapshot"
            let (target, matches) = try resolveCounting(session.snapshot(root), root: root, session: session)
            guard sameIdentity(first.token, target.token) else { throw failure("selector identity changed between snapshots", .preconditionChanged) }
            stage = "live-attributes"
            if locatesForTap {
                var result = try locateForTap(target, matches: matches, root: root, centre: selected.pid, shown: shown,
                                              placedWindow: placedWindow, geometry: geometry,
                                              session: session, display: display, stage: &stage)
                try Task.checkCancellation()
                result["cleanup"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(DirectPhysicalAccessibility.Cleanup(session.close())))
                return try JSONSerialization.data(withJSONObject: result, options: [.prettyPrinted, .sortedKeys])
            }
            if locatesForGesture {
                var result = try locateForGesture(target, matches: matches, root: root, centre: selected.pid, shown: shown,
                                                  placedWindow: placedWindow, geometry: geometry,
                                                  session: session, display: display, stage: &stage)
                try Task.checkCancellation()
                result["cleanup"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(DirectPhysicalAccessibility.Cleanup(session.close())))
                return try JSONSerialization.data(withJSONObject: result, options: [.prettyPrinted, .sortedKeys])
            }
            let before = try checkedLiveState(target, matches: matches, session: session, requireVisible: action == .press, geometry: geometry)
            if action == .press {
                stage = "target-hit"
                try verifyHit(target, frame: before.frame, geometry: geometry, session: session, root: root)
            }
            stage = "application/display-recheck"
            try verifySelection(root, centre: selected.pid, geometry: geometry, session: session, display: display)
            stage = operation
            let native = try session.performAction(target.token, action: action, onSubmission: { state = "submitted" })
            var result: [String: Any] = ["backend": platform.backend, "operation": operation,
                "verified": false, "atomic": false,
                "application": applicationJSON(root.pid, centre: selected.pid, platform: session.selectionPlatform, shown: shown,
                                               placedWindow: placedWindow),
                "selector": selector.json, "coordinateSpace": "device-logical-points",
                "limitations": ["Sequential guards are not atomic or a complete hittability check.",
                    "Unit attribute/action replies can lack target/sequence identity; one request is outstanding.",
                    "No coordinate fallback or automatic replay. Inspect a fresh observation before retrying."]]
            if action == .press {
                state = native ? "accepted" : "refused"
                guard native else { throw failure("native press was refused", .inputOutcomeUnknown, inputSent: .possible) }
                result["status"] = state
                result["nativeAccepted"] = true
                result["effectVerified"] = false
                result["target"] = before.json
                if let note = Self.inertTargetNote(traitNames: before.json["traitNames"] as? [String]) { result["targetNote"] = note }
            } else {
                state = native ? "native-true" : "native-false"
                result["nativeResult"] = native
                if let searchSteps { result["search"] = ["steps": searchSteps, "maximum": search ?? 0, "toward": toward.rawValue] }
                result["before"] = before.json
                stage = "post-action-observation"
                do {
                    // A web page scrolls with an animation: read at once, the
                    // probe's web view gave the target hidden in the snapshot
                    // and shown by its live attributes (iOS 27.2 simulator,
                    // 2026-11-22). Read until the target's frame stops moving,
                    // at most six reads, then check.
                    var afterTarget = try resolve(session.snapshot(root), root: root, session: session)
                    for _ in 0..<5 {
                        settlePause()
                        let next = try resolve(session.snapshot(root), root: root, session: session)
                        defer { afterTarget = next }
                        if next.frame == afterTarget.frame && next.visible == afterTarget.visible { break }
                    }
                    guard sameIdentity(afterTarget.token, target.token) else { throw failure("target identity changed after scroll", .preconditionChanged) }
                    let after = try checkedLiveState(afterTarget, matches: matches, session: session, requireVisible: true, geometry: geometry)
                    try verifyHit(afterTarget, frame: after.frame, geometry: geometry, session: session, root: root)
                    try verifySelection(root, centre: selected.pid, geometry: geometry, session: session, display: display)
                    result["after"] = after.json
                    result["status"] = "postcondition-verified"
                    result["postconditionVerified"] = true
                } catch {
                    if error is CancellationError || Task.isCancelled { throw CancellationError() }
                    result["status"] = "postcondition-failed"
                    result["postconditionVerified"] = false
                    result["postconditionFailure"] = String(String(describing: error).prefix(2000))
                }
            }
            try Task.checkCancellation()
            let cleanup = DirectPhysicalAccessibility.Cleanup(session.close())
            try Task.checkCancellation()
            result["cleanup"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(cleanup))
            return try JSONSerialization.data(withJSONObject: result, options: [.prettyPrinted, .sortedKeys])
        } catch {
            let cleanup = DirectPhysicalAccessibility.Cleanup(session.close())
            let detail = "AX \(operation) state=\(state), stage=\(stage); UI effect unverified. No automatic retry. Subscription cleanup: \(cleanup.subscriptionStop); confirmed=\(cleanup.confirmed). \(cleanup.diagnostic ?? "")"
            if error is CancellationError || Task.isCancelled {
                FileHandle.standardError.write(Data("\(detail)\n".utf8))
                throw CancellationError()
            }
            // Before submission only read-only AX requests were sent; after it
            // the action may have reached the app whatever failed next.
            let failure = CommandFailure("\(error) \(detail)", wrapping: error)
            throw state == "not-sent" ? failure.noInputSent()
                : CommandFailure(.inputOutcomeUnknown, failure.description, inputSent: .possible)
        }
    }

    func liveState(_ target: AccessibilitySnapshot.Node, session: any AccessibilityExchange,
                           requireVisible: Bool) throws -> (frame: AccessibilitySnapshot.Frame, json: [String: Any]) {
        let live = try session.attributes([21, 25, 27, 32], of: target.token)
        guard case .dictionary(let fields) = live else {
            throw failure("target enabled/visible state is unavailable: the live attributes are not a dictionary", .preconditionChanged)
        }
        let enabled = fields["27"].flatMap(AccessibilityResponse.booleanResult)
        let liveVisible = fields["32"].flatMap(AccessibilityResponse.booleanResult)
        if let reason = Self.stateRefusal(snapshotVisible: target.visible, liveVisible: liveVisible, enabled: enabled, requireVisible: requireVisible) {
            throw failure("target enabled/visible state is unsuitable: \(reason)", .preconditionChanged)
        }
        let visible = liveVisible ?? false
        if let identifier = target.identifier {
            guard case .string(let identifier) = identifier, fields["25"] == .string(identifier) else { throw failure("live identifier differs", .preconditionChanged) }
        }
        guard let frame = target.frame, frame.width > 0, frame.height > 0, let liveFrame = fields["21"],
              try AccessibilitySnapshot.rectangle(liveFrame) == frame else { throw failure("live geometry is unavailable or differs", .preconditionChanged) }
        guard var json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(target)) as? [String: Any] else {
            throw failure("invalid internal target JSON", .internal)
        }
        for key in ["id", "parentId", "children", "depth"] { json.removeValue(forKey: key) }
        json["enabled"] = true
        json["visible"] = visible
        return (frame, json)
    }

    /// The traits that say a press on an element does something.
    static let actingTraits: Set<String> = ["button", "link", "toggleButton", "adjustable", "keyboardKey", "searchField", "tabBar"]

    /// A note for a press receipt when the target is a text, an image or a
    /// header that carries none of `actingTraits`: accessibility accepts the
    /// activation of such an element and nothing need happen (a SwiftUI
    /// `Text` on an iPhone simulator, 2026-11-30). Not a refusal: an element
    /// with a tap handler can lack the button trait and still act.
    static func inertTargetNote(traitNames: [String]?) -> String? {
        guard let traitNames else { return nil }
        let names = Set(traitNames)
        let inert = names.intersection(["staticText", "image", "header"])
        guard !inert.isEmpty, names.isDisjoint(with: actingTraits) else { return nil }
        let carried = traitNames.filter { inert.contains($0) }.joined(separator: " ")
        return "The pressed element is marked \(carried) and carries no trait that says a press acts (button, link, toggleButton, adjustable): accessibility accepted the activation, which on such an element often does nothing. If a control shares its label, select it with --trait or --index; read the screen to see whether anything changed."
    }

    /// Why live state refuses a target, or nil when it is suitable: enabled,
    /// a live visibility that agrees with the snapshot, and visible when the
    /// operation needs it. The same rule as before, said precisely.
    static func stateRefusal(snapshotVisible: Bool?, liveVisible: Bool?, enabled: Bool?, requireVisible: Bool) -> String? {
        guard let enabled else { return "the live enabled attribute is unavailable" }
        guard enabled else { return "the element is not enabled" }
        guard let liveVisible else { return "the live visibility attribute is unavailable" }
        guard snapshotVisible == liveVisible else {
            return "its visibility changed between the snapshot (\(snapshotVisible.map(String.init) ?? "absent")) and the live read (\(liveVisible))"
        }
        guard !requireVisible || liveVisible else {
            return "accessibility reports the element not visible (snapshot and live visibility attributes false)"
        }
        return nil
    }

    /// `liveState` for the first guard of an action, with a refusal that
    /// says how many elements matched and, for an element accessibility
    /// reports not visible, what its hit test answers at the element's
    /// centre. The extra reads are made only after a refusal, only read,
    /// and never change the outcome.
    func checkedLiveState(_ target: AccessibilitySnapshot.Node, matches: Int, session: any AccessibilityExchange,
                          requireVisible: Bool, geometry: AccessibilityDisplay) throws -> (frame: AccessibilitySnapshot.Frame, json: [String: Any]) {
        do {
            return try liveState(target, session: session, requireVisible: requireVisible)
        } catch let refusal as CommandFailure {
            var reason = refusal.description.hasSuffix(".") ? String(refusal.description.dropLast()) : refusal.description
            reason += "; \(matches) element\(matches == 1 ? "" : "s") matched the selector."
            if target.visible == false, !geometry.focusDriven, let frame = target.frame, frame.width > 0, frame.height > 0,
               let centre = try? Self.centreDescription(target, frame: frame, session: session) {
                reason += " \(centre.text)"
                if !centre.itself {
                    reason += " A covered element reads the same way, so nothing is sent; if a fresh screenshot shows this element in front, a tap at its centre sends a real touch."
                }
            }
            throw CommandFailure(refusal.code, reason, inputSent: refusal.inputSent)
        }
    }

    /// One read-only hit test at a target's centre, described for a refusal:
    /// the element itself, or another element by label, identifier and
    /// frame. Accessibility can place a hosted view (a map) over the content
    /// drawn in front of it; this is what makes that readable.
    static func centreDescription(_ target: AccessibilitySnapshot.Node, frame: AccessibilitySnapshot.Frame,
                                  session: any AccessibilityExchange) throws -> (itself: Bool, text: String) {
        let hit = try session.hit(x: frame.x + frame.width / 2, y: frame.y + frame.height / 2)
        if hit.pid == target.token.pid && hit.objectID == target.token.objectID {
            return (true, "Accessibility's hit test at its centre answers the element itself.")
        }
        let other = describeHit(try session.attributes([3, 21, 25], of: hit), pid: hit.pid, targetPid: target.token.pid)
        return (false, "Accessibility's hit test at its centre answers another element (\(other)), which accessibility places over this one.")
    }

    /// Label, identifier and frame of a hit's live attributes, for messages.
    static func describeHit(_ attributes: AccessibilityArchiveValue, pid: Int32, targetPid: Int32) -> String {
        guard case .dictionary(let fields) = attributes else { return "attributes unavailable" }
        var parts: [String] = []
        if let label = fields["3"].flatMap(AccessibilityArchiveValue.plainText), !label.isEmpty { parts.append("label '\(label.prefix(120))'") }
        if let identifier = fields["25"].flatMap(AccessibilityArchiveValue.plainText), !identifier.isEmpty {
            parts.append("identifier '\(identifier.prefix(120))'")
        }
        if let value = fields["21"], let frame = try? AccessibilitySnapshot.rectangle(value) {
            parts.append("frame \(Int(frame.x.rounded())),\(Int(frame.y.rounded())) \(Int(frame.width.rounded()))x\(Int(frame.height.rounded()))")
        }
        if pid != targetPid { parts.append("process \(pid)") }
        return parts.isEmpty ? "no label, identifier or frame" : parts.joined(separator: ", ")
    }

    func verifyHit(_ target: AccessibilitySnapshot.Node, frame: AccessibilitySnapshot.Frame,
                           geometry: AccessibilityDisplay, session: any AccessibilityExchange,
                           root: AccessibilityRequest.Token? = nil) throws {
        // The element may reach past an edge: a web page zoomed by focusing a
        // field puts a 392-point field on a 375-point display. Its centre
        // must be on the display, and the hit test there must answer the
        // element itself, which is what says it can be pressed.
        let (x, y) = try centreOnDisplay(frame, geometry: geometry)
        // An Apple TV has no pointer: activation goes to the element, not to
        // a point, and the hit test there can answer the system process.
        if geometry.focusDriven { return }
        // An application in a window whose place was not read (a device's
        // window or an app beside the centre of the iPhone Duo's inner
        // display that hit tests could not place, an iPad simulator's
        // window without a card): the frame's centre is a point of the
        // window, so a hit test there asks about another point of the
        // screen and says nothing of the element. Refused before the hit,
        // which on the iPad mini answered another element and on the Duo
        // was refused with the bare error 8.
        if case .unplaced(let reason)? = try root.flatMap({ session.window(pid: $0.pid) }) ?? deviceWindow(geometry: geometry, session: session, root: root) {
            throw failure(ApplicationWindow.unplacedText(reason) + ", so a hit test at the centre of the element's frame asks about another point of the screen. "
                + "Make the application full screen first", .targetUnresolved)
        }
        let offset = try letterboxOffset(geometry: geometry, session: session, root: root)
        let hit = try session.hit(x: x + offset.dx, y: y + offset.dy)
        guard try sameIdentity(hit, target.token) || sameElement(hit, as: target, frame: frame, session: session) else {
            let other = (try? session.attributes([3, 21, 25], of: hit)).map { Self.describeHit($0, pid: hit.pid, targetPid: target.token.pid) }
            throw failure("target centre hit is another native element\(other.map { " (\($0))" } ?? "")", .targetUnresolved)
        }
    }

    /// The centre of a frame, which must lie on the display.
    func centreOnDisplay(_ frame: AccessibilitySnapshot.Frame, geometry: AccessibilityDisplay) throws -> (x: Double, y: Double) {
        let bounds = geometry.bounds
        let x = frame.x + frame.width / 2, y = frame.y + frame.height / 2
        guard x >= bounds.x, y >= bounds.y, x < bounds.x + bounds.width, y < bounds.y + bounds.height else {
            throw failure("target centre is outside the primary display", .targetUnresolved)
        }
        return (x, y)
    }

    /// A physical iPad's application found in a window by its own root
    /// (`ApplicationWindow.unnoticed`); nil on every other route, and for a
    /// session that reads window places itself (an iPad simulator's).
    func deviceWindow(geometry: AccessibilityDisplay, session: any AccessibilityExchange,
                      root: AccessibilityRequest.Token?) throws -> ApplicationWindow? {
        guard geometry.windowedApps, let root, session.window(pid: root.pid) == nil else { return nil }
        return ApplicationWindow.unnoticed(root: try AccessibilitySnapshot.normalize(session.snapshot(root), root: root, maxNodes: 1, truncating: true,
                                                                                     unreadVisibility: true).nodes.first,
                                           display: geometry)
    }

    /// How far a letterboxed application's window is moved inside the
    /// interface; zero for any other.
    func letterboxOffset(geometry: AccessibilityDisplay, session: any AccessibilityExchange,
                         root: AccessibilityRequest.Token?) throws -> (dx: Double, dy: Double) {
        let bounds = geometry.bounds
        // A letterboxed app: an iPhone Duo's inner display centres a
        // portrait-only app's window, 469 points wide in a 951-point
        // interface, and its frames are relative to that window (measured on
        // a simulator, 2026-11-21); a hit at the frame's own point lands in
        // the margin and is refused (error 8), and a refusal ends the session.
        // So in a landscape-shaped interface, the only place a portrait-only
        // window is letterboxed, the application's root is read first, and a
        // root smaller than the display moves the hit to the window's centred
        // offset. The identity rule after it is unchanged. A letterboxed
        // window fits inside the interface; a full-screen app's root can
        // report its frame unrotated instead (Settings on the Duo's inner
        // display: 669 x 951 in a 951 x 669 interface, 2026-11-22), which is
        // no letterbox, and moving the hit for it made every press fail.
        // An application the session found in a window of an iPad's
        // (`window(pid:)`) is never taken as letterboxed: its frames are
        // already on the screen, or its place is unknown and not guessed.
        // Nor is any application of a physical iPad's (`windowedApps`): a
        // smaller root there is a window, which is not centred (the iPad
        // mini's was at (369, 84) where this would have put it at
        // (323.5, 174.5), 2026-11-28).
        var offset = (dx: 0.0, dy: 0.0)
        if bounds.width > bounds.height, !geometry.windowedApps, let root,
           let window = try AccessibilitySnapshot.normalize(session.snapshot(root), root: root, unreadVisibility: true).first?.frame,
           session.window(pid: root.pid) == nil,
           window.x == 0, window.y == 0, window.width > 0, window.height > 0,
           window.width <= bounds.width + 0.5, window.height <= bounds.height + 0.5,
           window.width < bounds.width - 0.5 || window.height < bounds.height - 0.5 {
            offset = ((bounds.width - window.width) / 2, (bounds.height - window.height) / 2)
        }
        return offset
    }

    /// `press --tap-if-hidden`'s reading (`TapIfHiddenCommand`): after the
    /// press's selection and two snapshots, the same live checks with the
    /// visibility not required (enabled; visibility read and unchanged since
    /// the snapshot; identifier; frame), the centre on the display, the
    /// letterboxed point a hit test takes, one hit test there, and the
    /// application and display rechecked. It acts only where a plain press
    /// would refuse at the visibility or the hit guard: an element that
    /// accessibility reports visible and whose centre answers it is refused,
    /// because a press takes it with its checks. Read only; nothing is sent.
    func locateForTap(_ target: AccessibilitySnapshot.Node, matches: Int, root: AccessibilityRequest.Token, centre: Int32, shown: Bool,
                      placedWindow: Bool = false,
                      geometry: AccessibilityDisplay, session: any AccessibilityExchange,
                      display: () throws -> AccessibilityDisplay, stage: inout String) throws -> [String: Any] {
        let live = try checkedLiveState(target, matches: matches, session: session, requireVisible: false, geometry: geometry)
        let visible = live.json["visible"] as? Bool ?? false
        // An application in a window whose place was not read (an iPad
        // simulator's, `window(pid:)`): the frame's centre is a point of the
        // window, not of the screen, and a tap there would land elsewhere.
        // A press refuses at its hit test; the tap, which makes none, is
        // refused here, before the hit that is read and not relied on.
        if case .unplaced(let reason)? = try session.window(pid: root.pid) ?? deviceWindow(geometry: geometry, session: session, root: root) {
            throw failure(ApplicationWindow.unplacedText(reason) + ", so the centre of the element's frame is another point of the screen "
                + "and a tap there would land elsewhere. Nothing was sent", .targetUnresolved)
        }
        stage = "centre"
        let (x, y) = try centreOnDisplay(live.frame, geometry: geometry)
        let offset = try letterboxOffset(geometry: geometry, session: session, root: root)
        let point = (x: x + offset.dx, y: y + offset.dy)
        stage = "centre-hit"
        let hit = try session.hit(x: point.x, y: point.y)
        let answersTarget = try sameIdentity(hit, target.token) || sameElement(hit, as: target, frame: live.frame, session: session)
        if visible, answersTarget {
            throw failure(TapIfHiddenCommand.pressableRefusal, .preconditionChanged)
        }
        let other = answersTarget ? nil : (try? session.attributes([3, 21, 25], of: hit)).map { Self.describeHit($0, pid: hit.pid, targetPid: target.token.pid) }
        stage = "application/display-recheck"
        try verifySelection(root, centre: centre, geometry: geometry, session: session, display: display)
        let bounds = geometry.bounds
        func normal(_ value: Double, _ origin: Double, _ length: Double) -> Double { min(max((value - origin) / length, 0), 1) }
        var accessibility: [String: Any] = ["visible": visible, "hitAtCentre": answersTarget ? "the-element" : "another-element"]
        if !answersTarget { accessibility["hitElement"] = other ?? "attributes unavailable" }
        var result: [String: Any] = ["backend": session.platform.backend, "operation": operation, "step": "locate-for-tap", "sent": false,
            "application": applicationJSON(root.pid, centre: centre, platform: session.selectionPlatform, shown: shown, placedWindow: placedWindow),
            "selector": selector.json, "target": live.json, "accessibility": accessibility,
            "point": ["x": point.x, "y": point.y], "normalized": ["x": normal(point.x, bounds.x, bounds.width), "y": normal(point.y, bounds.y, bounds.height)],
            "interface": ["width": bounds.width, "height": bounds.height, "orientation": geometry.orientation],
            "coordinateSpace": "device-logical-points"]
        if offset.dx != 0 || offset.dy != 0 { result["letterboxOffset"] = ["dx": offset.dx, "dy": offset.dy] }
        return result
    }

    /// A gesture by element's reading (`ElementGestureCommand`): after the
    /// press's selection and two snapshots, every guard a press relies on,
    /// unchanged (enabled and visible, live identifier and frame, the
    /// centre on the display, a hit test there that answers the element,
    /// the application and display rechecked), then the frame's centre as
    /// a point of the current interface instead of the press. An
    /// application in a window whose place was not read is refused before
    /// the hit, on every route. Read only; nothing is sent.
    func locateForGesture(_ target: AccessibilitySnapshot.Node, matches: Int, root: AccessibilityRequest.Token, centre: Int32, shown: Bool,
                          placedWindow: Bool = false,
                          geometry: AccessibilityDisplay, session: any AccessibilityExchange,
                          display: () throws -> AccessibilityDisplay, stage: inout String) throws -> [String: Any] {
        let live = try checkedLiveState(target, matches: matches, session: session, requireVisible: true, geometry: geometry)
        if case .unplaced(let reason)? = try session.window(pid: root.pid) ?? deviceWindow(geometry: geometry, session: session, root: root) {
            throw failure(ApplicationWindow.unplacedText(reason) + ", so the centre of the element's frame is another point of the screen "
                + "and a gesture there would land elsewhere. Make the application full screen first. Nothing was sent", .targetUnresolved)
        }
        stage = "target-hit"
        try verifyHit(target, frame: live.frame, geometry: geometry, session: session, root: root)
        stage = "centre"
        let (x, y) = try centreOnDisplay(live.frame, geometry: geometry)
        let offset = try letterboxOffset(geometry: geometry, session: session, root: root)
        let point = (x: x + offset.dx, y: y + offset.dy)
        stage = "application/display-recheck"
        try verifySelection(root, centre: centre, geometry: geometry, session: session, display: display)
        let bounds = geometry.bounds
        func normal(_ value: Double, _ origin: Double, _ length: Double) -> Double { min(max((value - origin) / length, 0), 1) }
        var result: [String: Any] = ["backend": session.platform.backend, "operation": operation, "step": "locate-for-gesture", "sent": false,
            "application": applicationJSON(root.pid, centre: centre, platform: session.selectionPlatform, shown: shown, placedWindow: placedWindow),
            "selector": selector.json, "target": live.json,
            "point": ["x": point.x, "y": point.y], "normalized": ["x": normal(point.x, bounds.x, bounds.width), "y": normal(point.y, bounds.y, bounds.height)],
            "frame": ["x": live.frame.x + offset.dx, "y": live.frame.y + offset.dy, "width": live.frame.width, "height": live.frame.height],
            "interface": ["x": bounds.x, "y": bounds.y, "width": bounds.width, "height": bounds.height, "orientation": geometry.orientation],
            "coordinateSpace": "device-logical-points"]
        if offset.dx != 0 || offset.dy != 0 { result["letterboxOffset"] = ["dx": offset.dx, "dy": offset.dy] }
        return result
    }

    /// The process the action runs in. Without `--pid`, or with the PID of
    /// the display-centre process, that process. With another PID, only the
    /// process that hosts the centre one: a web page's content process
    /// answers its snapshot rooted at the browser's remote element, and the
    /// browser's own controls (address bar, toolbar) are in the browser's
    /// tree. Any other PID is refused, as before. The guards that follow are
    /// unchanged, and the hit test at the target's centre still has to
    /// answer the target itself, in that process.
    func actionProcess(selected: Int32, session: any AccessibilityExchange) throws -> Int32 {
        try chooseProcess(selected: selected, session: session).pid
    }

    /// The foreground selection of a command that acts: with `--pid` (not
    /// the overlay process, not on a focus-driven display) the session is
    /// told the PID, so a device session that would ask the off-display grid
    /// and finds that application's window placed answers without it
    /// (`AccessibilitySession.foregroundProcess(_:besidePlacedWindowOf:)`),
    /// and its rechecks answer the same way. Without `--pid`, the plain
    /// selection.
    func selectForeground(session: any AccessibilityExchange, geometry: AccessibilityDisplay) throws -> AccessibilityRequest.Token {
        guard let pid, pid != overlayProcess, !geometry.focusDriven else { return try session.foregroundProcess(geometry) }
        return try session.foregroundProcess(geometry, besidePlacedWindowOf: pid)
    }

    /// The process the action runs in, and whether it is one the centre
    /// process shows rather than hosts. On a simulator (by the human owner's
    /// word of 2026-11-21) and on a phone or iPad (2026-11-25, for an app's
    /// embedded web view), but not on an Apple TV, `--pid` may also name a process
    /// that one of the foreground application's remote elements points to:
    /// Safari is the foreground application and the page is the process it
    /// shows, the reverse of a phone (iOS 27.2 simulator, 2026-11-21; the
    /// remote element reported itself hidden while the page was on screen,
    /// so visibility is not required, only a frame). The hit test at the
    /// target's centre must still answer the target, in that process.
    ///
    /// Since the human owner's word of 2026-12-01 ("--pid on any window"),
    /// `--pid` may also name an application whose window the session placed
    /// on the screen (an iPad's window, device or simulator): with two
    /// windows the device names one application frontmost, and it does not
    /// follow the window on top (the iPad mini, 2026-12-01), so the other
    /// window could not be acted on. Not on a focus-driven display. The
    /// window must be placed, not merely listed, and the hit test at the
    /// target's centre must still answer the target, so a window under
    /// another is refused at its hit.
    ///
    /// `unplacedWindow` is `window zoom`'s alone (the human owner's word of
    /// 2026-12-05, "add to window zoom the --pid support"): `--pid` then
    /// also names an application whose window the session listed and could
    /// not place, because zoom looks for that window's controls without a
    /// place and presses only the pill named for that application's own
    /// bundle. No command that acts at a frame may pass it.
    func chooseProcess(selected: Int32, session: any AccessibilityExchange, focusDriven: Bool = false, unplacedWindow: Bool = false) throws
        -> (pid: Int32, shown: Bool, placedWindow: Bool) {
        guard let pid, pid != selected else { return (selected, false, false) }
        if pid == overlayProcess { return (pid, false, false) }
        let platform = session.platform
        // An application whose window the session places is taken first:
        // its own snapshot says so, and the selected process's tree, read
        // below only for evidence, need not be read at all. Beside a pane on
        // the iPhone Duo that tree was SpringBoard's, 2 s of a 10 s press,
        // followed by a second of hit tests measuring SpringBoard as if it
        // were a window (2026-12-08).
        if !focusDriven, session.placesWindows {
            // Placed by this command's own snapshot, read during its
            // selection (`selectForeground`): not read again.
            if session.besidePlacedWindow == pid, case .placed? = session.window(pid: pid) { return (pid, false, true) }
            _ = try session.snapshot(session.application(pid: pid))
            if case .placed? = session.window(pid: pid) { return (pid, false, true) }
        }
        let page = try session.application(pid: selected)
        // Read with the tree's bound, not whole: this read only looks for
        // evidence that the selected process hosts or shows `pid`, so a tree
        // too large or too deep to take whole (another app beside the
        // requested one in an iPhone Duo's split view, 2026-12-03) gives its
        // first nodes, and evidence in the part left out is not found; the
        // request then goes on to the placed-window check or is refused.
        let nodes = try AccessibilitySnapshot.normalize(session.snapshot(page), root: page,
                                                        maxNodes: TreeBound.maximumNodes, truncating: true, unreadVisibility: true).nodes
        if let host = nodes.first, host.externalProcessReference == true, host.processIdentifier == pid { return (pid, false, false) }
        let acceptsShown = platform.acceptsShownProcess && !focusDriven
        if acceptsShown, nodes.contains(where: {
            $0.externalProcessReference == true && $0.processIdentifier == pid && ($0.frame.map { $0.width > 0 && $0.height > 0 } ?? false)
        }) { return (pid, true, false) }
        if !focusDriven, session.placesWindows, unplacedWindow, case .unplaced? = session.window(pid: pid) { return (pid, false, false) }
        let shown = acceptsShown ? ", and no remote element of it shows that process" : ""
        // Why its window was not placed, when the session measured it: an
        // application the device names frontmost that no hit reaches is not
        // the foreground one (2026-12-02), and this says where it was looked for.
        var unplaced = ""
        if case .unplaced(let reason)? = session.window(pid: pid) { unplaced = ". " + ApplicationWindow.unplacedText(reason) + "." }
        throw failure("requested PID differs from \(platform.selectionSubject) process and does not host it\(shown), and is not an application whose window is placed on the screen\(unplaced)", .targetUnresolved)
    }

    /// `application` in a receipt: the process acted on and how it was chosen.
    func applicationJSON(_ process: Int32, centre: Int32, platform: AccessibilityPlatform, shown: Bool = false,
                         placedWindow: Bool = false) -> [String: Any] {
        guard process != centre else {
            return ["pid": process, "selection": pid == nil ? platform.selection : "explicit-pid+\(platform.selection)"]
        }
        if process == overlayProcess { return ["pid": process, "selection": "overlay-process", "frontmostPid": centre] }
        if shown { return ["pid": process, "selection": "explicit-pid-shown-by-\(platform.selection)", "hostPid": centre] }
        if placedWindow { return ["pid": process, "selection": "explicit-pid-placed-window", "foregroundPid": centre] }
        return ["pid": process, "selection": "explicit-pid-hosting-\(platform.selection)", "hostedPid": centre]
    }

    /// `centre` is the display-centre process seen at selection; it differs
    /// from `root.pid` only when the action runs in the process hosting it.
    func verifySelection(_ root: AccessibilityRequest.Token, centre: Int32? = nil, geometry: AccessibilityDisplay,
                                 session: any AccessibilityExchange, display: () throws -> AccessibilityDisplay) throws {
        let after = try session.application(pid: root.pid)
        guard sameIdentity(after, root) else { throw failure("application identity changed", .preconditionChanged) }
        let displayed = try session.foregroundProcess(geometry)
        guard displayed.pid == centre ?? root.pid else { throw failure("\(session.platform.selectionSubject) process changed", .preconditionChanged) }
        guard try display() == geometry else { throw failure("display geometry changed", .preconditionChanged) }
    }

    /// Whether a hit answered the target by another object. A plain table
    /// row has two: the cell, which a snapshot holds, and UIKit's element
    /// for it, which a hit test answers (an iOS 27.2 simulator, 2026-11-20:
    /// same identifier, label and frame, another object). It is the same
    /// element only if it is in the same process, has the target's frame,
    /// and has the target's identifier, or its label when it has no
    /// identifier; a view that merely covers the target has neither.
    func sameElement(_ hit: AccessibilityRequest.Token, as target: AccessibilitySnapshot.Node,
                     frame: AccessibilitySnapshot.Frame, session: any AccessibilityExchange) throws -> Bool {
        guard hit.pid == target.token.pid, case .dictionary(let fields) = try session.attributes([3, 21, 25], of: hit),
              let liveFrame = fields["21"], try AccessibilitySnapshot.rectangle(liveFrame) == frame else { return false }
        if case .string(let identifier)? = target.identifier, !identifier.isEmpty { return fields["25"] == .string(identifier) }
        if case .string(let label)? = target.label, !label.isEmpty { return fields["3"] == .string(label) }
        return false
    }

    /// Names the traits in a refusal of a selector that asked for some.
    static func traitClause(_ traits: [String]) -> String {
        traits.isEmpty ? "" : " that carries every trait asked for (\(traits.joined(separator: ", ")))"
    }

    func sameIdentity(_ a: AccessibilityRequest.Token, _ b: AccessibilityRequest.Token) -> Bool {
        a.pid == b.pid && a.objectID == b.objectID
    }
    func failure(_ reason: String, _ code: CommandFailure.Code, inputSent: CommandFailure.InputSent = .none) -> CommandFailure {
        CommandFailure(code, "Native AX \(operation): \(reason).", inputSent: inputSent)
    }
}

/// One exact identifier, label or value selector, shared by actions and waits so
/// both read a snapshot the same way. Matching is exact, case-sensitive string
/// equality on the normalized node field; non-string scalars never match.
struct AccessibilitySelector: Sendable, Equatable {
    struct Match {
        let node: AccessibilitySnapshot.Node
        /// The node's full native attribute record, for duplicate-path checks.
        let attributes: AccessibilityArchiveValue
    }

    let by: String
    let text: String
    /// 1-based position among the distinct matching elements, in the tree's
    /// node order (the order an ambiguous-selector failure lists them); nil
    /// requires the selector to settle on one element by itself.
    var index: Int? = nil
    /// How `text` is compared with the node's field.
    var match: MatchMode = .exact
    /// `--trait`: public trait names (`AccessibilitySnapshot.Node.documentedTraits`)
    /// that a matching node's `traitNames` must all carry. They narrow the
    /// candidates before ambiguity and `--index` are considered; empty
    /// filters nothing. Never with a handle, which names one element.
    var traits: [String] = []

    static let indexOption = "--index"
    static let indexRange = 1...512
    static let matchOption = "--match"
    static let traitOption = "--trait"
    /// The names `--trait` accepts: the public ones `traitNames` gives, and
    /// no private bit (`AccessibilitySnapshot.Node.documentedTraits`).
    static let traitNames = AccessibilitySnapshot.Node.documentedTraits.map(\.name)

    /// Checks trait names, in the order given, without repeats; refuses an
    /// unknown name with the list of the ones accepted.
    static func parseTraits(_ names: [String]) throws -> [String] {
        var result: [String] = []
        for name in names {
            guard traitNames.contains(name) else {
                throw CommandFailure.usage("\(traitOption) '\(name)' is not a public accessibility trait name; one of: \(traitNames.joined(separator: ", ")).")
            }
            if !result.contains(name) { result.append(name) }
        }
        return result
    }

    /// Removes a trailing `--trait <name,name…>` from positional selector
    /// operands, after any `--index` and `--match` have been taken;
    /// `minimumCount` as for `takeIndex`.
    static func takeTraits(_ operands: inout [String], minimumCount: Int) throws -> [String] {
        guard operands.count >= minimumCount, operands[operands.count - 2] == traitOption else { return [] }
        let names = try parseTraits(operands[operands.count - 1].split(separator: ",", omittingEmptySubsequences: false).map(String.init))
        operands.removeLast(2)
        return names
    }

    /// `--trait <name,name…>` as the selector operations carry it, or nothing.
    static func traitOperands(_ traits: [String]) -> [String] {
        traits.isEmpty ? [] : [traitOption, traits.joined(separator: ",")]
    }

    /// Refuses traits with a handle, which names one element exactly.
    func validateTraits() throws {
        guard by == "handle", !traits.isEmpty else { return }
        throw CommandFailure.usage("--handle names one element exactly: it takes no \(Self.traitOption).")
    }

    /// Whether a node's `traitNames` carries every trait the selector asks for.
    func acceptsTraits(_ names: [String]?) -> Bool {
        traits.isEmpty || traits.allSatisfy { (names ?? []).contains($0) }
    }

    /// `exact` (the default) is the whole field, case-sensitive. `contains`
    /// finds the text anywhere in it, ignoring case and diacritics. `regex`
    /// is an ICU regular expression searched anywhere in it (anchor it with
    /// `^…$`; `(?i)` ignores case).
    enum MatchMode: String, CaseIterable, Sendable {
        case exact, contains, regex

        /// Refuses a pattern that does not compile, before any device is contacted.
        func validate(_ text: String) throws {
            guard self == .regex else { return }
            do { _ = try NSRegularExpression(pattern: text) }
            catch { throw CommandFailure.usage("\(AccessibilitySelector.matchOption) regex: '\(text)' is not a valid regular expression.") }
        }
    }

    /// Whether a node's field matches the selector.
    func accepts(_ candidate: String?) -> Bool {
        guard let candidate else { return false }
        switch match {
        case .exact: return candidate == text
        case .contains: return candidate.range(of: text, options: [.caseInsensitive, .diacriticInsensitive]) != nil
        case .regex:
            guard let expression = try? NSRegularExpression(pattern: text) else { return false }
            return expression.firstMatch(in: candidate, range: NSRange(candidate.startIndex..., in: candidate)) != nil
        }
    }

    /// Removes a trailing `--match <mode>` from positional selector operands,
    /// after any `--index` has been taken; as for `takeIndex`, `minimumCount`
    /// keeps a selector or value that is itself "--match" from being read as one.
    static func takeMatch(_ operands: inout [String], minimumCount: Int) throws -> MatchMode {
        guard operands.count >= minimumCount, operands[operands.count - 2] == matchOption else { return .exact }
        let mode = try parseMatch(operands[operands.count - 1])
        operands.removeLast(2)
        return mode
    }

    static func parseMatch(_ text: String) throws -> MatchMode {
        guard let mode = MatchMode(rawValue: text) else {
            throw CommandFailure.usage("\(matchOption) is exact, contains or regex.")
        }
        return mode
    }

    /// The node fields a selector can compare, by the suffix of the internal
    /// operation name (`press-id`, `wait-label`, `set-value-value`). `value`
    /// is for elements with neither label nor identifier, such as a search
    /// field that only carries its placeholder.
    /// `handle` is a tree node's `handle` (`ElementHandle`): the same live
    /// element, matched exactly, in the fresh snapshot.
    static let kinds: [(suffix: String, by: String)] = [("id", "identifier"), ("label", "label"), ("value", "value"), ("handle", "handle")]

    /// `press` gives `press-id`, `press-label` and `press-value`.
    static func operations(_ base: String) -> [String] { kinds.map { "\(base)-\($0.suffix)" } }

    /// The field an operation name selects by; `label` for anything else.
    static func by(operation: String) -> String {
        let suffix = operation.split(separator: "-").last.map(String.init) ?? ""
        return kinds.first { $0.suffix == suffix }?.by ?? "label"
    }

    /// The operation-name suffix for a field name, the inverse of `by(operation:)`.
    static func suffix(by: String) -> String { kinds.first { $0.by == by }?.suffix ?? "label" }

    /// The selector as receipts and plans print it.
    var json: [String: Any] {
        var json: [String: Any] = ["by": by, "text": text]
        if let index { json["index"] = index }
        if match != .exact { json["match"] = match.rawValue }
        if !traits.isEmpty { json["traits"] = traits }
        return json
    }

    /// Removes a trailing `--index <n>` from positional selector operands.
    /// `minimumCount` is the smallest operand count that can carry one, so a
    /// selector or value that is itself "--index" is not mistaken for it.
    static func takeIndex(_ operands: inout [String], minimumCount: Int) throws -> Int? {
        guard operands.count >= minimumCount, operands[operands.count - 2] == indexOption else { return nil }
        let index = try parseIndex(operands[operands.count - 1])
        operands.removeLast(2)
        return index
    }

    static func parseIndex(_ text: String) throws -> Int {
        guard let index = Int(text), indexRange.contains(index) else {
            throw CommandFailure.usage("\(indexOption) must be a whole number in \(indexRange.lowerBound)...\(indexRange.upperBound): the position among the matching elements, counted from 1.")
        }
        return index
    }

    /// `matches`, for a command that defers visibility
    /// (`AccessibilityExchange.defersVisibility`): when the snapshot's
    /// elements' visibility was left unread, the matches are found first,
    /// then the live visibility of every one of them is read (all of them,
    /// so ties, `--index` counting and refusals see what a full read gives),
    /// and the matches are taken again from that snapshot. Every element
    /// that does not match stays unread, and nothing returned is.
    func matches(_ snapshot: AccessibilityArchiveValue, root: AccessibilityRequest.Token, session: any AccessibilityExchange,
                 failure: (String) -> CommandFailure) throws -> [Match] {
        guard AccessibilitySnapshot.holdsUnreadVisibility(snapshot) else { return try matches(snapshot, root: root, failure: failure) }
        let found = try matches(snapshot, root: root, unreadVisibility: true, failure: failure)
        guard !found.isEmpty else { return found }
        let read = try session.readingVisibility(of: found.map(\.node.token), in: snapshot)
        return try matches(read, root: root, unreadVisibility: true, failure: failure)
    }

    /// Normalizes the snapshot (its node/depth bounds apply) and returns every
    /// matching node in traversal order, including repeated paths and foreign
    /// process references. Callers decide what ambiguity means. A snapshot
    /// with unread visibility is refused unless `unreadVisibility` is set.
    func matches(_ snapshot: AccessibilityArchiveValue, root: AccessibilityRequest.Token, unreadVisibility: Bool = false,
                 failure: (String) -> CommandFailure) throws -> [Match] {
        let nodes = try AccessibilitySnapshot.normalize(snapshot, root: root, unreadVisibility: unreadVisibility)
        var records = [snapshot]
        var found: [Match] = []
        let expression = match == .regex ? try? NSRegularExpression(pattern: text) : nil
        func accepts(_ field: AccessibilitySnapshot.Scalar?) -> Bool {
            guard case .string(let candidate)? = field else { return false }
            if let expression { return expression.firstMatch(in: candidate, range: NSRange(candidate.startIndex..., in: candidate)) != nil }
            return self.accepts(candidate)
        }
        for (index, node) in nodes.enumerated() {
            guard case .dictionary(let record) = records[index], case .array(let children) = record["UIAccessibilitySnapshotKeyChildren"],
                  let attributes = record["UIAccessibilitySnapshotKeyAttributes"] else { throw failure("invalid snapshot record") }
            records.append(contentsOf: children)
            if by == "handle" {
                if node.handle == text { found.append(Match(node: node, attributes: attributes)) }
                continue
            }
            let value = by == "identifier" ? node.identifier : by == "value" ? node.value : node.label
            if accepts(value), acceptsTraits(node.traitNames) { found.append(Match(node: node, attributes: attributes)) }
        }
        return found
    }
}
