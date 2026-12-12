import Foundation

/// How many nodes a tree may hold (docs/guides/direct-accessibility.md#how-large-a-tree-can-be).
/// A device answers a snapshot whole, whatever this bound, so the bound
/// protects the tool's own normalization and what a tree prints, not the
/// device's work.
enum TreeBound {
    /// The option of `tree` (MCP `max_nodes`) that sets how many nodes it returns.
    static let option = "--max-nodes"
    /// How many nodes `tree` and `screen` return unless told otherwise.
    static let defaultNodes = 512
    /// The most any read takes: `tree --max-nodes` at most, and the bound in
    /// which a selector command needs the whole tree. Set from the budget that
    /// stops a snapshot first: the archive decoder takes at most 100,000
    /// values (`KeyedArchiveInspector`), and a node with every attribute the
    /// request asks for is about 62 of them, so a snapshot of about 1,600
    /// such nodes is refused before it is normalized; nodes with fewer
    /// attributes go further. 2,048 nodes print as about 1.3 MB of JSON, and
    /// their archive is far inside the 16 MiB a DTX message may carry.
    static let maximumNodes = 2048
    static let nodeRange = 1...maximumNodes
    /// The deepest level a node may sit at; the request asks the device for 48.
    static let maximumDepth = 32

    /// A tree's operands: an optional positive PID, then optionally
    /// `--max-nodes <n>`. Without the bound a read is whole or refused, as a
    /// selector command needs it; `tree` itself always carries one.
    static func parse(_ operands: [String], subject: String) throws -> (pid: Int32?, maxNodes: Int?) {
        // A front check selects the foreground process and reads no tree.
        if operands.first == frontOption { _ = try frontOf(operands); return (nil, nil) }
        var rest = operands
        var maxNodes: Int?
        if rest.count >= 2, rest[rest.count - 2] == option {
            guard let value = Int(rest[rest.count - 1]), nodeRange.contains(value) else {
                throw CommandFailure.usage("\(option) must be a whole number in \(nodeRange.lowerBound)...\(nodeRange.upperBound).")
            }
            maxNodes = value
            rest.removeLast(2)
        }
        guard rest.count <= 1 else {
            throw CommandFailure.usage("\(subject) tree accepts one PID in 1...2147483647 and \(option) <n>.")
        }
        guard let text = rest.first else { return (nil, maxNodes) }
        guard let pid = Int32(text), pid > 0 else {
            throw CommandFailure.usage("\(subject) tree accepts one PID in 1...2147483647, or no PID for the foreground application.")
        }
        return (pid, maxNodes)
    }

    static func operands(pid: Int32?, maxNodes: Int?) -> [String] {
        (pid.map { [String($0)] } ?? []) + (maxNodes.map { [option, String($0)] } ?? [])
    }

    /// The internal operands of `launch --wait-front`'s look: a tree request
    /// that only selects the foreground process, as a tree without `--pid`
    /// does, and says whether it is this launched process (or a process
    /// it hosts). No command line reaches it.
    static let frontOption = "--front-of"

    /// The launched PID of a front check, or nil for an ordinary tree.
    static func frontOf(_ operands: [String]) throws -> Int32? {
        guard operands.first == frontOption else { return nil }
        guard operands.count == 2, let pid = Int32(operands[1]), pid > 0 else {
            throw CommandFailure.usage("A front check takes one launched PID in 1...2147483647.")
        }
        return pid
    }
}

/// Normalization of one native descendant snapshot. This does not select the
/// foreground app, prove root stability, or establish complete screen coverage.
enum AccessibilitySnapshot {
    enum Scalar: Encodable, Sendable, Equatable {
        case string(String), boolean(Bool), signed(Int64), unsigned(UInt64), real(Double)

        init(_ value: AccessibilityArchiveValue) throws {
            switch value {
            case .string(let value): self = .string(value)
            case .boolean(let value): self = .boolean(value)
            case .signed(let value): self = .signed(value)
            case .unsigned(let value): self = .unsigned(value)
            case .real(let value) where value.isFinite: self = .real(value)
            default: throw invalid("unsupported label/hint/identifier/value shape")
            }
        }

        func encode(to encoder: any Encoder) throws {
            var container = encoder.singleValueContainer()
            switch self {
            case .string(let value): try container.encode(value)
            case .boolean(let value): try container.encode(value)
            case .signed(let value): try container.encode(value)
            case .unsigned(let value): try container.encode(value)
            case .real(let value): try container.encode(value)
            }
        }
    }

    struct Frame: Encodable, Sendable, Equatable {
        let x: Double
        let y: Double
        let width: Double
        let height: Double
    }

    struct Node: Encodable, Sendable {
        let id: String
        let parentId: String?
        let depth: Int
        var children: [String] = []
        let attributeSource = "native-snapshot"
        var label: Scalar?
        var hint: Scalar?
        var identifier: Scalar?
        var value: Scalar?
        var frame: Frame?
        var frameUnavailable: String?
        var traits: String?
        /// The element's visibility: the snapshot's attribute 2025, or on a
        /// simulator read without it, the element's live attribute 32; nil
        /// when neither was given. A node whose visibility was deferred and
        /// not read (`visibilityUnread`) has none to give: reading it is a
        /// programming error, which traps in debug and test builds and in a
        /// release build answers nil, unknown, which every selector guard
        /// refuses or does not count as visible, so it is never taken for
        /// visible or hidden and no server session ends on it.
        var visible: Bool? {
            get {
                guard !visibilityUnread else {
                    assertionFailure("an element's deferred visibility was consumed without being read (SimulatorAccessibilitySession.readingVisibility)")
                    return nil
                }
                return storedVisible
            }
            set { storedVisible = newValue; visibilityUnread = false }
        }
        fileprivate var storedVisible: Bool?
        /// The simulator deferred this element's live visibility read and no
        /// one asked for it (`AccessibilitySnapshot.unreadVisibilityKey`).
        fileprivate(set) var visibilityUnread = false
        var nativeAttributes: [String: String]?
        var processIdentifier: Int32?
        var externalProcessReference: Bool?
        /// True on the application's focused element when focus was read
        /// (Apple TV simulators); absent otherwise.
        var focused: Bool?
        /// How many of this node's children a truncated tree left out; absent
        /// when it kept them all.
        var childrenOmitted: Int?
        // Fresh in-session identity, excluded from encoded agent observations.
        let token: AccessibilityRequest.Token

        enum CodingKeys: String, CodingKey {
            case id, parentId, depth, children, attributeSource, label, hint, identifier, value
            case frame, frameUnavailable, traits, traitNames, visible, nativeAttributes, processIdentifier, externalProcessReference, focused
            case childrenOmitted, handle
        }

        /// The bits of `UIAccessibilityTraits` that Apple's public SDK
        /// declares, by bit position. The SDK header declares the constants
        /// without values; these are the values UIKit gives them, printed on
        /// an iOS 27.2 simulator on 2026-11-28. A set bit with no public
        /// name is not given one: it stays in `traits` only.
        static let documentedTraits: [(bit: Int, name: String)] = [
            (0, "button"), (1, "link"), (2, "image"), (3, "selected"), (4, "playsSound"), (5, "keyboardKey"),
            (6, "staticText"), (7, "summaryElement"), (8, "notEnabled"), (9, "updatesFrequently"), (10, "searchField"),
            (11, "startsMediaSession"), (12, "adjustable"), (13, "allowsDirectInteraction"), (14, "causesPageTurn"),
            (15, "tabBar"), (16, "header"), (46, "supportsZoom"), (53, "toggleButton"),
        ]

        /// The documented names of the bits set in `traits`, lowest bit
        /// first; nil when `traits` is absent or not a number.
        static func traitNames(_ traits: String?) -> [String]? {
            guard let mask = traits.flatMap({ UInt64($0) }) else { return nil }
            return documentedTraits.filter { mask & (1 << UInt64($0.bit)) != 0 }.map(\.name)
        }

        var traitNames: [String]? { Self.traitNames(traits) }

        /// The live element this node was read from: its process and the
        /// object identifier accessibility gives it (`ElementHandle`).
        var handle: String { ElementHandle(pid: token.pid, objectID: token.objectID).description }

        func encode(to encoder: any Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(id, forKey: .id)
            try container.encode(parentId, forKey: .parentId)
            try container.encode(depth, forKey: .depth)
            try container.encode(children, forKey: .children)
            try container.encode(attributeSource, forKey: .attributeSource)
            try container.encodeIfPresent(label, forKey: .label)
            try container.encodeIfPresent(hint, forKey: .hint)
            try container.encodeIfPresent(identifier, forKey: .identifier)
            try container.encodeIfPresent(value, forKey: .value)
            try container.encodeIfPresent(frame, forKey: .frame)
            try container.encodeIfPresent(frameUnavailable, forKey: .frameUnavailable)
            try container.encodeIfPresent(traits, forKey: .traits)
            try container.encodeIfPresent(traitNames, forKey: .traitNames)
            guard !visibilityUnread else {
                throw EncodingError.invalidValue(id, .init(codingPath: encoder.codingPath,
                    debugDescription: "the element's deferred visibility was not read, so the node cannot be written"))
            }
            try container.encodeIfPresent(storedVisible, forKey: .visible)
            try container.encodeIfPresent(nativeAttributes, forKey: .nativeAttributes)
            try container.encodeIfPresent(processIdentifier, forKey: .processIdentifier)
            try container.encodeIfPresent(externalProcessReference, forKey: .externalProcessReference)
            try container.encodeIfPresent(focused, forKey: .focused)
            try container.encodeIfPresent(childrenOmitted, forKey: .childrenOmitted)
            try container.encode(handle, forKey: .handle)
        }
    }

    /// What a tree left out when it held more nodes than its bound.
    struct Truncation: Encodable, Sendable, Equatable {
        /// The bound in force.
        let maxNodes: Int
        let nodesKept: Int
        /// Every record in the snapshot the device sent, counted without being
        /// read; nil when a record past the kept ones is malformed.
        let totalNodes: Int?
        /// Some nodes were left out because they sit deeper than the deepest level kept.
        let depthLimited: Bool
        /// The list ends where the archive decoder's value budget did, before
        /// the bound asked for: no `--max-nodes` reads more of this tree.
        let valueLimited: Bool
        let note: String
    }

    struct Bounded {
        var nodes: [Node]
        var truncation: Truncation?
    }

    /// The whole tree, or a refusal when it holds more than
    /// `TreeBound.maximumNodes` nodes or sits deeper than
    /// `TreeBound.maximumDepth`: what every selector command reads, so that
    /// no element is found unique or absent in part of a tree.
    static func normalize(_ snapshot: AccessibilityArchiveValue, root: AccessibilityRequest.Token,
                          unreadVisibility: Bool = false) throws -> [Node] {
        try normalize(snapshot, root: root, maxNodes: TreeBound.maximumNodes, truncating: false, unreadVisibility: unreadVisibility).nodes
    }

    /// A record key the simulator session writes, in place of the live
    /// visibility it did not read, on each element of a snapshot read
    /// without the visibility attribute while it defers those reads
    /// (`SimulatorAccessibilitySession.defersVisibility`). Only a reader
    /// that passes `unreadVisibility` accepts such a snapshot, and it reads
    /// the visibility of the elements it uses
    /// (`AccessibilityExchange.readingVisibility`) before any visibility is
    /// consulted; every other reader refuses it.
    static let unreadVisibilityKey = "ManzaneroVisibilityUnread"

    /// Whether any record of a snapshot carries `unreadVisibilityKey`.
    static func holdsUnreadVisibility(_ snapshot: AccessibilityArchiveValue) -> Bool {
        guard case .dictionary(let record) = snapshot else { return false }
        if record[unreadVisibilityKey] != nil { return true }
        guard case .array(let children)? = record["UIAccessibilitySnapshotKeyChildren"] else { return false }
        return children.contains { holdsUnreadVisibility($0) }
    }

    /// The nodes in breadth-first order, the tree's own node order. With
    /// `truncating`, a tree larger than `maxNodes` (or deeper than the deepest
    /// level) is cut there: what is kept is the first nodes in that order, so
    /// each kept node's parent is kept, and the result says what was left out.
    /// Without it such a tree is refused.
    static func normalize(_ snapshot: AccessibilityArchiveValue, root: AccessibilityRequest.Token,
                          maxNodes: Int, truncating: Bool, unreadVisibility: Bool = false) throws -> Bounded {
        guard root.isApplicationElement else { throw invalid("expected root is not an application") }
        let maxNodes = min(max(maxNodes, 1), TreeBound.maximumNodes)
        var pending: [(AccessibilityArchiveValue, Int?, Int)] = [(snapshot, nil, 0)]
        var cursor = 0
        var nodes: [Node] = []
        var cutByCount = false, cutByDepth = false, cutByDecoder = false
        // A snapshot the decoder stopped in: which budget ended it, and how
        // many records the device sent (`KeyedArchiveInspector.records`).
        var decoderCut: String?, decoderTotal: Int?
        if case .dictionary(let record) = snapshot, case .string(let cut) = record[KeyedArchiveInspector.cutKey] {
            decoderCut = cut
            decoderTotal = record[KeyedArchiveInspector.totalRecordsKey]?.unsignedInteger.flatMap { Int(exactly: $0) }
        }
        let valuesEnded = decoderCut == "values"
        while cursor < pending.count {
            let (value, parent, depth) = pending[cursor]
            cursor += 1
            guard nodes.count < maxNodes, depth <= TreeBound.maximumDepth, case .dictionary(let record) = value,
                  let element = record["UIAccessibilitySnapshotKeyElement"],
                  case .array(let children) = record["UIAccessibilitySnapshotKeyChildren"],
                  record["UIAccessibilitySnapshotKeyChildrenCount"]?.unsignedInteger == UInt64(children.count),
                  case .dictionary(let attributes) = record["UIAccessibilitySnapshotKeyAttributes"] else {
                throw invalid("node/depth limit or malformed record/children count")
            }
            let token = try AccessibilityResponse.token(element)
            if parent == nil {
                // A process hosted inside another application's view (web
                // content inside a browser's WKWebView) answers its application
                // snapshot rooted at the host's AXRemoteElement, with its own
                // elements beneath. Seen on one iPhone with Chrome.
                let isApplication = token.pid == root.pid && token.objectID == root.objectID && token.isApplicationElement
                let isHostedRoot = token.pid != root.pid && !token.isApplicationElement
                    && attributes["5003"] == .string("AXRemoteElement")
                guard isApplication || isHostedRoot else {
                    throw invalid("snapshot root identity mismatch (asked for application pid \(root.pid), object \(root.objectID); "
                        + "the snapshot's root is pid \(token.pid), object \(token.objectID), application element \(token.isApplicationElement), "
                        + "class \(attributes["5003"]?.dictionaryKey ?? "unknown"), \(children.count) children)")
                }
            }
            if token.pid != root.pid, parent != nil {
                guard attributes["5003"] == .string("AXRemoteElement"), children.isEmpty else {
                    throw invalid("unsupported foreign-process subtree")
                }
            }
            // Bound pending storage before appending, not after expanding a
            // device-provided children array into an unbounded traversal queue.
            var queued = children.count
            // Children the decoder left out of this record.
            let undecoded = record[KeyedArchiveInspector.omittedChildrenKey]?.unsignedInteger.flatMap { Int(exactly: $0) } ?? 0
            if undecoded > 0 {
                guard truncating else { throw tooLarge(depth: false, maxNodes: maxNodes, valuesEnded: valuesEnded) }
                cutByDecoder = true
            }
            if depth >= TreeBound.maximumDepth, !children.isEmpty {
                guard truncating else { throw tooLarge(depth: true, maxNodes: maxNodes) }
                queued = 0
                cutByDepth = true
            } else if children.count > maxNodes - pending.count {
                guard truncating else { throw tooLarge(depth: false, maxNodes: maxNodes, valuesEnded: valuesEnded) }
                queued = maxNodes - pending.count
                cutByCount = true
            }
            let index = nodes.count
            var node = Node(id: "n\(index)", parentId: parent.map { "n\($0)" }, depth: depth, token: token)
            node.label = try scalar(attributes["2001"])
            node.hint = try scalar(attributes["2002"])
            node.identifier = try scalar(attributes["5019"])
            node.value = try scalar(attributes["2006"])
            if let value = attributes["2003"], value != .null {
                if let frame = try rectangle(value) { node.frame = frame }
                else { node.frameUnavailable = "CGRectNull" }
            }
            if let value = attributes["2004"], value != .null {
                switch value {
                case .signed(let value): node.traits = String(UInt64(bitPattern: value))
                case .unsigned(let value): node.traits = String(value)
                default: throw invalid("traits must be an integer bit pattern")
                }
            }
            if let value = attributes["2025"], value != .null {
                if case .boolean(let visible) = value { node.visible = visible }
                else if let visible = value.unsignedInteger, visible <= 1 { node.visible = visible == 1 }
                else { throw invalid("visibility is not Boolean or integer 0/1") }
            }
            if record[unreadVisibilityKey] != nil {
                guard unreadVisibility else {
                    throw invalid("an element's visibility was deferred and not read; this reader needs every element's visibility")
                }
                node.visibilityUnread = true
            }
            var metadata: [String: String] = [:]
            for key in ["5003", "5004", "3003"] {
                if let value = attributes[key], value != .null {
                    guard case .string(let text) = value else { throw invalid("class/bundle metadata is not a string") }
                    metadata[key] = text
                }
            }
            if !metadata.isEmpty { node.nativeAttributes = metadata }
            if queued < children.count || undecoded > 0 { node.childrenOmitted = children.count - queued + undecoded }
            if token.pid != root.pid { node.processIdentifier = token.pid; node.externalProcessReference = true }
            if let parent { nodes[parent].children.append(node.id) }
            nodes.append(node)
            pending.append(contentsOf: children.prefix(queued).map { ($0, index, depth + 1) })
        }
        guard cutByCount || cutByDepth || cutByDecoder else { return Bounded(nodes: nodes, truncation: nil) }
        // What the decoder left out is not in the snapshot to be counted.
        let total = decoderCut == nil ? recordCount(snapshot) : decoderTotal
        // The value budget, not the bound asked for, ended the list.
        let valueLimited = valuesEnded && cutByDecoder && nodes.count < maxNodes
        var reasons: [String] = []
        if valueLimited { reasons.append("more values than one read decodes (\(KeyedArchiveInspector.maximumValues))") }
        else if cutByCount || cutByDecoder { reasons.append("more than \(maxNodes) nodes") }
        if cutByDepth { reasons.append("levels deeper than \(TreeBound.maximumDepth)") }
        let more = valueLimited ? "No \(TreeBound.option) reads more of it; "
            : "\(TreeBound.option) up to \(TreeBound.maximumNodes) reads more; "
        let note = "The application's tree has \(reasons.joined(separator: " and ")); the first \(nodes.count) nodes in the tree's order are listed"
            + (total.map { " of \($0)" } ?? "") + ", and childrenOmitted counts what each listed node lost. "
            + "An element missing here may be in the part left out. \(more)"
            + "--pid of a narrower process (a web page's own) reads less."
        return Bounded(nodes: nodes, truncation: Truncation(maxNodes: maxNodes, nodesKept: nodes.count, totalNodes: total,
                                                            depthLimited: cutByDepth, valueLimited: valueLimited, note: note))
    }

    /// Every record of a snapshot as the device sent it, counted without
    /// reading their attributes; nil when one is malformed. The snapshot is
    /// already in memory, bounded by the DTX message size.
    static func recordCount(_ snapshot: AccessibilityArchiveValue) -> Int? {
        var stack = [snapshot]
        var count = 0
        while let value = stack.popLast() {
            guard case .dictionary(let record) = value, case .array(let children) = record["UIAccessibilitySnapshotKeyChildren"] else {
                return nil
            }
            count += 1
            stack.append(contentsOf: children)
        }
        return count
    }

    /// A tree that a selector command, or any read without a bound, cannot
    /// take whole. Nothing is resolved in part of it.
    private static func tooLarge(depth: Bool, maxNodes: Int, valuesEnded: Bool = false) -> CommandFailure {
        let what = depth ? "levels deeper than \(TreeBound.maximumDepth)"
            : valuesEnded ? "more values than one read decodes (\(KeyedArchiveInspector.maximumValues))" : "more than \(maxNodes) nodes"
        return CommandFailure(.targetUnresolved, "The application's accessibility tree has \(what), more than one read takes whole. "
            + "An element is never looked for in part of a tree (it could read as unique or absent there), so nothing was resolved. "
            + "tree \(TreeBound.option) <n> lists the first nodes in part; --pid of a narrower process (a web page's own) may be small enough.",
                              inputSent: .unknown)
    }

    private static func scalar(_ value: AccessibilityArchiveValue?) throws -> Scalar? {
        guard let value, value != .null else { return nil }
        return try Scalar(value)
    }

    /// Parse only the native NSValue rectangle spelling; no runtime NSValue
    /// decoding or inferred rectangle from arbitrary arrays/dictionaries.
    static func rectangle(_ value: AccessibilityArchiveValue) throws -> Frame? {
        guard case .object("NSValue", let fields) = value, case .string(let text) = fields["NS.rectval"], text.utf8.count <= 1024 else {
            throw invalid("missing bounded native NSValue rectangle")
        }
        let scanner = Scanner(string: text)
        scanner.charactersToBeSkipped = .whitespacesAndNewlines
        func take(_ token: String) throws {
            guard scanner.scanString(token) != nil else { throw invalid("rectangle syntax") }
        }
        func number(upTo separator: String) throws -> Double {
            guard let text = scanner.scanUpToString(separator), let number = Double(text.trimmingCharacters(in: .whitespacesAndNewlines)) else {
                throw invalid("rectangle number")
            }
            return number
        }
        try take("{"); try take("{")
        let x = try number(upTo: ","); try take(",")
        let y = try number(upTo: "}"); try take("}"); try take(","); try take("{")
        let width = try number(upTo: ","); try take(",")
        let height = try number(upTo: "}"); try take("}"); try take("}")
        guard scanner.isAtEnd else { throw invalid("rectangle trailing data") }
        if x == .infinity, y == .infinity, width == 0, height == 0 { return nil }
        guard [x, y, width, height].allSatisfy(\.isFinite), width >= 0, height >= 0 else { throw invalid("non-finite or negative-size rectangle") }
        return Frame(x: x, y: y, width: width, height: height)
    }

    private static func invalid(_ reason: String) -> CommandFailure {
        // A parser cannot know what its caller sent; callers refine inputSent.
        CommandFailure(.transportFailed, "Invalid native accessibility snapshot: \(reason).", inputSent: .unknown)
    }
}
