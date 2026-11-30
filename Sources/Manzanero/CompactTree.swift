import Foundation

/// `tree --compact` and `screen --compact`: the same tree with each node cut
/// down to the fields an agent reads, written one node per line. It is a
/// view of a tree that was read as usual; nothing that looks an element up
/// reads it, so selectors still resolve against the whole read. The bound
/// and the truncation marks are kept.
enum CompactTree {
    static let option = "--compact"
    static let view = "compact"
    static let frameFormat = "[x, y, width, height] in points, to 0.01"

    /// The node fields kept, when present: what an element is and where,
    /// the handle to act on it by, and what the tree's structure and its
    /// bound need (`id`, `parentId`, `childrenOmitted`, a hosted root's
    /// `processIdentifier` and `externalProcessReference`).
    static let nodeFields = ["id", "parentId", "identifier", "label", "value", "traitNames", "frame", "visible", "enabled", "focused",
                             "handle", "childrenOmitted", "processIdentifier", "externalProcessReference"]

    /// Top-level fields that say the same on every tree and are left out:
    /// the format's fixed descriptions and its long limitation sentences.
    static let droppedFields = ["limitations", "atomic", "rootStabilityScope", "referenceScope", "parsedHierarchy", "experimental",
                                "schemaVersion"]

    /// Whether a result is a tree in this view.
    static func isCompact(_ object: [String: Any]) -> Bool {
        object["view"] as? String == view || (object["hierarchy"] as? [String: Any])?["view"] as? String == view
    }

    /// A tree result in this view. Anything that is not a tree result with
    /// a node list is returned as it is.
    static func compact(_ tree: [String: Any]) -> [String: Any] {
        guard let nodes = tree["nodes"] as? [[String: Any]] else { return tree }
        var result = tree
        for field in droppedFields { result.removeValue(forKey: field) }
        result["view"] = view
        result["frameFormat"] = frameFormat
        result["nodes"] = nodes.map(node)
        return result
    }

    static func node(_ full: [String: Any]) -> [String: Any] {
        var node: [String: Any] = [:]
        for field in nodeFields {
            guard let value = full[field], !(value is NSNull) else { continue }
            switch field {
            case "traitNames":
                if let names = value as? [Any], names.isEmpty { continue }
                node[field] = value
            case "frame":
                guard let frame = value as? [String: Any] else { continue }
                node[field] = ["x", "y", "width", "height"].map { key -> Any in
                    guard let number = (frame[key] as? NSNumber)?.doubleValue, number.isFinite else { return NSNull() }
                    return (number * 100).rounded() / 100
                }
            default:
                node[field] = value
            }
        }
        return node
    }

    /// A tree result (or a `screen` result holding one) turned into this
    /// view and written; `data` lays it out.
    static func output(_ data: Data) throws -> Data {
        guard var object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { return data }
        if object["nodes"] is [Any] { object = compact(object) }
        else if let hierarchy = object["hierarchy"] as? [String: Any] { object["hierarchy"] = compact(hierarchy) }
        else { return data }
        return try Self.data(object)
    }

    /// Valid JSON with sorted keys, one top-level field per line, and each
    /// node of a `nodes` list (at the top or in a nested tree) on a line of
    /// its own, so a line-oriented tool such as grep finds an element and
    /// still reads it whole. Fractions are written as the shortest decimal
    /// that reads back as the same number, as `ReceiptSeconds.data` does.
    static func data(_ object: [String: Any]) throws -> Data {
        Data(try write(object, indent: "").utf8)
    }

    private static func write(_ object: [String: Any], indent: String) throws -> String {
        let inner = indent + "  "
        var lines: [String] = []
        for key in object.keys.sorted() {
            let value = object[key] as Any
            let text: String
            if key == "nodes", let nodes = value as? [Any] {
                text = nodes.isEmpty ? "[]"
                    : "[\n" + (try nodes.map { inner + "  " + (try json($0)) }.joined(separator: ",\n")) + "\n" + inner + "]"
            } else if let nested = value as? [String: Any], nested["nodes"] is [Any] {
                text = try write(nested, indent: inner)
            } else {
                text = try json(value)
            }
            lines.append(inner + (try json(key)) + ": " + text)
        }
        return lines.isEmpty ? "{}" : "{\n" + lines.joined(separator: ",\n") + "\n" + indent + "}"
    }

    private static func json(_ value: Any) throws -> String {
        let data = try JSONSerialization.data(withJSONObject: ReceiptSeconds.shortestDecimals(value),
                                              options: [.sortedKeys, .fragmentsAllowed, .withoutEscapingSlashes])
        return String(decoding: data, as: UTF8.self)
    }
}
