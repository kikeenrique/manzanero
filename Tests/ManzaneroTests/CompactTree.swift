import Foundation
import MCP
import Testing
@testable import Manzanero

/// `tree --compact` (MCP `compact`): a view of a tree that was read as usual.
struct CompactTreeTests {
    typealias Value = AccessibilityArchiveValue
    private let device = "00008110-000A11112222801E"

    private func token(_ id: UInt64) -> Value {
        .object(className: "AXPTranslationObject", fields: ["pid": .signed(42), "objectID": .unsigned(id),
            "isApplicationElement": .boolean(id == 1), "didPopuldateAppInfo": .boolean(true),
            "rawElementData": .data(Data([0x91])), "bridgeDelegateToken": .null])
    }

    private func record(_ id: UInt64, label: String? = nil, identifier: String? = nil, traits: UInt64? = nil, children: [Value] = []) -> Value {
        var attributes: [String: Value] = ["2003": .object(className: "NSValue", fields: ["NS.rectval": .string("{{10.123, 20.456}, {30, 40.006}}")]),
                                           "2025": .boolean(true),
                                           "2002": .string("A hint"), "5003": .string("UIButton")]
        if let label { attributes["2001"] = .string(label) }
        if let identifier { attributes["5019"] = .string(identifier) }
        if let traits { attributes["2004"] = .unsigned(traits) }
        return .dictionary(["UIAccessibilitySnapshotKeyElement": token(id),
            "UIAccessibilitySnapshotKeyAttributes": .dictionary(attributes),
            "UIAccessibilitySnapshotKeyChildren": .array(children),
            "UIAccessibilitySnapshotKeyChildrenCount": .unsigned(UInt64(children.count))])
    }

    /// A full tree result as `tree` prints it, cut at three nodes so it
    /// carries truncation marks.
    private func fullTree() throws -> [String: Any] {
        let snapshot = record(1, label: "App", children: [
            record(5, label: "Save", traits: 64), record(7, label: "Save", identifier: "save.button", traits: 1 | (1 << 33)),
            record(9, label: "More", children: [record(11, label: "Deep")])])
        let bounded = try AccessibilitySnapshot.normalize(snapshot, root: AccessibilityResponse.token(token(1)), maxNodes: 3, truncating: true)
        let truncation = try #require(bounded.truncation)
        let nodes = try JSONSerialization.jsonObject(with: JSONEncoder().encode(bounded.nodes))
        return ["format": "accessibility-tree", "schemaVersion": 1, "parsedHierarchy": true, "experimental": true,
                "application": ["pid": 42, "selection": "explicit-pid"], "display": ["bounds": ["width": 402, "height": 874]],
                "nodes": nodes, "nodeCount": 3, "maxNodes": 3, "truncated": true,
                "truncation": try JSONSerialization.jsonObject(with: JSONEncoder().encode(truncation)),
                "atomic": false, "rootStabilityScope": "application-identity", "referenceScope": "snapshot-local-paths",
                "coordinateSpace": "device-logical-points", "cleanup": ["subscriptionStop": "acknowledged", "confirmed": true],
                "limitations": ["a", "b"], "serviceDirectory": "own-tunnel"]
    }

    @Test func eachNodeKeepsOnlyTheUsefulFieldsAndTheTreeItsFacts() throws {
        let full = try fullTree()
        let data = try CompactTree.data(CompactTree.compact(full))
        let compact = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(compact["view"] as? String == "compact" && compact["frameFormat"] as? String != nil)
        // The tree's own facts and its bound are kept; fixed descriptions go.
        for kept in ["application", "display", "nodeCount", "maxNodes", "truncated", "truncation", "cleanup", "coordinateSpace", "format", "serviceDirectory"] {
            #expect(compact[kept] != nil, "\(kept) was dropped")
        }
        for dropped in CompactTree.droppedFields { #expect(compact[dropped] == nil, "\(dropped) was kept") }
        #expect((compact["truncation"] as? [String: Any])?["nodesKept"] as? Int == 3)
        let nodes = try #require(compact["nodes"] as? [[String: Any]])
        let fullNodes = try #require(full["nodes"] as? [[String: Any]])
        #expect(nodes.count == fullNodes.count)
        #expect(nodes.map { $0["handle"] as? String } == fullNodes.map { $0["handle"] as? String })
        for node in nodes {
            #expect(Set(node.keys).isSubset(of: Set(CompactTree.nodeFields)))
            #expect(node["hint"] == nil && node["nativeAttributes"] == nil && node["traits"] == nil && node["depth"] == nil && node["children"] == nil)
        }
        #expect(nodes[0]["label"] as? String == "App" && nodes[0]["parentId"] == nil && nodes[0]["traitNames"] == nil)
        #expect(nodes[1]["traitNames"] as? [String] == ["staticText"] && nodes[1]["parentId"] as? String == "n0")
        #expect(nodes[2]["identifier"] as? String == "save.button" && nodes[2]["traitNames"] as? [String] == ["button"])
        #expect((nodes[1]["frame"] as? [NSNumber])?.map(\.doubleValue) == [10.12, 20.46, 30, 40.01])
        #expect(nodes[0]["visible"] as? Bool == true)
        // The node that lost children says so in both forms.
        #expect(fullNodes[0]["childrenOmitted"] as? Int == 1 && nodes[0]["childrenOmitted"] as? Int == 1)
    }

    /// One field per line at the top, one node per line in the list: grep
    /// finds an element and reads it whole, and the whole is still JSON.
    @Test func theLayoutPutsOneNodeOnEachLine() throws {
        let text = String(decoding: try CompactTree.data(CompactTree.compact(fullTree())), as: UTF8.self)
        let lines = text.split(separator: "\n")
        let nodeLines = lines.filter { $0.contains("\"handle\":\"ax:42:") }
        #expect(nodeLines.count == 3)
        #expect(nodeLines.allSatisfy { line in
            let body = line.trimmingCharacters(in: .whitespaces).trimmingCharacters(in: CharacterSet(charactersIn: ","))
            return (try? JSONSerialization.jsonObject(with: Data(body.utf8))) is [String: Any]
        })
        #expect(lines.first == "{" && lines.last == "}")
        #expect(lines.contains { $0.hasPrefix("  \"truncated\": true") })
        // A screen result nests the tree under hierarchy, laid out the same way.
        let screen = String(decoding: try CompactTree.data(["method": "accessibility", "hierarchy": CompactTree.compact(fullTree())]), as: UTF8.self)
        #expect(screen.split(separator: "\n").filter { $0.contains("\"handle\":\"ax:42:") }.count == 3)
        #expect(try JSONSerialization.jsonObject(with: Data(screen.utf8)) is [String: Any])
    }

    /// The default output is the tree as it always was: `tree` without the
    /// flag builds the same request as before and nothing compacts it.
    @Test func theDefaultTreeIsUnchanged() async throws {
        let target = Target(platform: .physical, identifier: device)
        let plain = try request(["tree", "--device", device])
        #expect(plain == (try CommandRequest.input(target, "tree", [TreeBound.option, String(TreeBound.defaultNodes)])))
        guard case .compactTree(let inner) = try request(["tree", "--compact", "--pid", "7", "--device", device]) else {
            Issue.record("--compact did not ask for the compact view"); return
        }
        #expect(inner == (try request(["tree", "--pid", "7", "--device", device])))
        // A real capture, then the compact view of it: the full bytes are
        // what tree prints, and the view keeps its node and handle.
        let bytes = try DirectPhysicalAccessibility.capture(device: "fixture", resolved: UUID().uuidString, pid: 42,
            session: AccessibilitySession(transport: DirectPhysicalAccessibilityTests().wire()))
        let full = try #require(JSONSerialization.jsonObject(with: bytes) as? [String: Any])
        #expect(full["view"] == nil && full["limitations"] != nil && full["parsedHierarchy"] as? Bool == true)
        let compact = try #require(JSONSerialization.jsonObject(with: CompactTree.output(bytes)) as? [String: Any])
        #expect(compact["view"] as? String == "compact" && compact["nodeCount"] as? Int == 1)
        #expect((compact["nodes"] as? [[String: Any]])?.first?["handle"] as? String == (full["nodes"] as? [[String: Any]])?.first?["handle"] as? String)
        // Anything that is not a tree passes through untouched.
        let other = Data("{\"status\":\"accepted\"}".utf8)
        #expect(try CompactTree.output(other) == other)
    }

    @Test func dryRunsMCPAndScreenCarryTheView() async throws {
        let service = CommandService(readinessQuery: { _ in Issue.record("Dry run queried a device"); return Data() })
        let plan = try await service.run(["tree", "--compact", "--device", device], dryRun: true)
        let object = try #require(JSONSerialization.jsonObject(with: plan.data) as? [String: Any])
        #expect(object["view"] as? String == "compact" && object["operation"] as? String == "tree")
        let tool = try #require(MCPTools.definitions.first { $0.name == "get_ui_tree" })
        #expect(try tool.command(["device": .string(device), "compact": true]) == ["tree", "--device=\(device)", "--compact"])
        #expect(try tool.command(["device": .string(device)]) == ["tree", "--device=\(device)"])
        #expect(try tool.command(["device": .string(device), "compact": false]) == ["tree", "--device=\(device)"])
        let screen = try #require(MCPTools.definitions.first { $0.name == "get_screen" })
        let args = try screen.command(["platform": "physical", "device": .string(device), "method": "tree", "compact": true])
        #expect(args.contains("--compact"))
        guard case .screen(let command) = try request(args) else { Issue.record("not a screen"); return }
        #expect(command.compact)
        guard case .screen(let plainScreen) = try request(["screen", "--device", device]) else { Issue.record("not a screen"); return }
        #expect(!plainScreen.compact)
        // Read-only and addressed as the tree it wraps.
        let compact = try request(["tree", "--compact", "--device", device])
        let plainTree = try request(["tree", "--device", device])
        #expect(compact.isReadOnly && compact.addressed?.operation == "tree" && compact.signalContext == plainTree.signalContext)
    }
}
