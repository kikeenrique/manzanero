import Foundation
import Testing
@testable import Manzanero

struct AccessibilitySnapshotTests {
    typealias Value = AccessibilityArchiveValue

    private func token(_ id: UInt64, pid: Int32 = 42) -> Value {
        .object(className: "AXPTranslationObject", fields: ["pid": .signed(Int64(pid)), "objectID": .unsigned(id),
            "isApplicationElement": .boolean(id == 1), "didPopuldateAppInfo": .boolean(true),
            "rawElementData": .data(Data([0x91, 0x92])), "bridgeDelegateToken": .null])
    }

    private func record(_ id: UInt64 = 1, pid: Int32 = 42, attributes: [String: Value] = [:],
                        children: [Value] = [], count: Value? = nil) -> Value {
        .dictionary(["UIAccessibilitySnapshotKeyElement": token(id, pid: pid),
            "UIAccessibilitySnapshotKeyAttributes": .dictionary(attributes),
            "UIAccessibilitySnapshotKeyChildren": .array(children),
            "UIAccessibilitySnapshotKeyChildrenCount": count ?? .unsigned(UInt64(children.count))])
    }

    private func root() throws -> AccessibilityRequest.Token { try AccessibilityResponse.token(token(1)) }
    private func rectangle(_ text: String) -> Value { .object(className: "NSValue", fields: ["NS.rectval": .string(text)]) }

    @Test func preservesParentPathsAndOmitsPrivateTokensFromJSON() throws {
        let leaf = record(4, attributes: ["2001": .string("Leaf")])
        let snapshot = record(children: [record(2, children: [leaf]), record(3)])
        let nodes = try AccessibilitySnapshot.normalize(snapshot, root: root())
        #expect(nodes.map(\.id) == ["n0", "n1", "n2", "n3"])
        #expect(nodes[0].parentId == nil && nodes[0].children == ["n1", "n2"])
        #expect(nodes[1].children == ["n3"] && nodes[3].parentId == "n1" && nodes[3].depth == 2)
        #expect(nodes[3].label == .string("Leaf") && nodes[3].token.objectID == 4)
        let bytes = try JSONEncoder().encode(nodes)
        let json = try #require(try JSONSerialization.jsonObject(with: bytes) as? [[String: Any]])
        #expect(json[0]["parentId"] is NSNull)
        #expect(json[0]["label"] == nil && json[0]["visible"] == nil && json[0]["frame"] == nil)
        let text = String(decoding: bytes, as: UTF8.self)
        for key in ["token", "objectID", "rawElementData", "bridgeDelegateToken"] { #expect(text.contains(key) == false) }
    }

    @Test func scalarAttributesFramesTraitsAndVisibilityRetainTheirMeanings() throws {
        let snapshot = record(attributes: ["2001": .string("Fixture"), "2002": .string("Hint"), "5019": .string("row"),
            "2006": .real(1.5), "2003": rectangle("{{-1, 2.5}, {375, 812}}"), "2004": .signed(-1),
            "2025": .signed(1), "5003": .string("AXButton"), "5004": .string("FixtureClass"), "3003": .string("test.fixture")])
        let node = try #require(try AccessibilitySnapshot.normalize(snapshot, root: root()).first)
        #expect(node.identifier == .string("row") && node.value == .real(1.5) && node.visible == true)
        #expect(node.frame == .init(x: -1, y: 2.5, width: 375, height: 812))
        #expect(node.traits == String(UInt64.max) && node.nativeAttributes?["5003"] == "AXButton")
        let nullFrame = try AccessibilitySnapshot.normalize(record(attributes: ["2003": rectangle("{{inf, inf}, {0, 0}}")]), root: root())
        #expect(nullFrame[0].frame == nil && nullFrame[0].frameUnavailable == "CGRectNull")
    }

    @Test func traitNamesListTheDocumentedBitsThatAreSet() throws {
        typealias Node = AccessibilitySnapshot.Node
        #expect(Node.traitNames("1") == ["button"])
        #expect(Node.traitNames("0") == [])
        // A button with an image, selected: bits 0, 2 and 3.
        #expect(Node.traitNames("13") == ["button", "image", "selected"])
        #expect(Node.traitNames("64") == ["staticText"] && Node.traitNames("4096") == ["adjustable"])
        #expect(Node.traitNames("65536") == ["header"] && Node.traitNames("32768") == ["tabBar"])
        #expect(Node.traitNames(String(UInt64(1) << 53)) == ["toggleButton"] && Node.traitNames(String(UInt64(1) << 46)) == ["supportsZoom"])
        // Bits with no public name are not named: bit 17 alone names nothing,
        // and beside the button bit only the button is named.
        #expect(Node.traitNames(String(UInt64(1) << 17)) == [])
        #expect(Node.traitNames(String(UInt64(1) << 17 | 1)) == ["button"])
        #expect(Node.traitNames(String(UInt64.max)) == Node.documentedTraits.map(\.name))
        #expect(Node.traitNames(nil) == nil)
        // Encoded beside traits, which is unchanged; absent when traits is.
        let snapshot = record(attributes: ["2004": .unsigned(65)], children: [record(2)])
        let nodes = try AccessibilitySnapshot.normalize(snapshot, root: root())
        let json = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(nodes)) as? [[String: Any]])
        #expect(json[0]["traits"] as? String == "65" && json[0]["traitNames"] as? [String] == ["button", "staticText"])
        #expect(json[1]["traits"] == nil && json[1]["traitNames"] == nil)
    }

    @Test(arguments: ["{{0, 0}, {-1, 1}}", "{{nan, 0}, {1, 1}}", "{{inf, 1}, {0, 0}}", "{0,0,1,1}",
                      "{{0, 0}, {1, 1}} trailing", "{{0, 0}, {1, 1}"])
    func refusesMalformedAndNonFiniteRectangles(_ text: String) {
        #expect(throws: CommandFailure.self) { try AccessibilitySnapshot.rectangle(rectangle(text)) }
    }

    @Test func refusesCountRootAndAttributeShapeMismatches() throws {
        for snapshot in [record(count: .unsigned(1)), record(count: .boolean(false)), record(2), record(pid: 43),
                         record(attributes: ["2001": .array([])]), record(attributes: ["2003": .string("rectangle")]),
                         record(attributes: ["2004": .boolean(true)]), record(attributes: ["2025": .real(1)]),
                         record(attributes: ["2025": .unsigned(2)]), record(attributes: ["5003": .signed(3)]), .dictionary([:])] {
            #expect(throws: CommandFailure.self) { try AccessibilitySnapshot.normalize(snapshot, root: root()) }
        }
        let notApplication = try AccessibilityResponse.token(token(2))
        #expect(throws: CommandFailure.self) { try AccessibilitySnapshot.normalize(record(2), root: notApplication) }
    }

    @Test func repeatedElementsRemainDistinctPathsAndForeignReferencesStayExplicit() throws {
        let repeated = record(2)
        let foreign = record(3, pid: 43, attributes: ["5003": .string("AXRemoteElement")])
        let nodes = try AccessibilitySnapshot.normalize(record(children: [repeated, repeated, foreign]), root: root())
        #expect(nodes.count == 4 && nodes[1].id != nodes[2].id && nodes[1].token.objectID == nodes[2].token.objectID)
        #expect(nodes[3].externalProcessReference == true && nodes[3].processIdentifier == 43)
        for child in [record(3, pid: 43), record(3, pid: 43, attributes: ["5003": .string("AXRemoteElement")], children: [record(4, pid: 43)])] {
            #expect(throws: CommandFailure.self) { try AccessibilitySnapshot.normalize(record(children: [child]), root: root()) }
        }
    }

    /// Web content: the content process's snapshot is rooted at the host
    /// application's remote element, with the page's own elements beneath.
    @Test func acceptsARootThatIsTheHostsRemoteElement() throws {
        let remote: [String: Value] = ["5003": .string("AXRemoteElement")]
        let page = record(3, attributes: ["2001": .string("Username")])
        let nodes = try AccessibilitySnapshot.normalize(record(2, pid: 43, attributes: remote, children: [page]), root: root())
        #expect(nodes.count == 2 && nodes[0].children == ["n1"])
        #expect(nodes[0].externalProcessReference == true && nodes[0].processIdentifier == 43)
        #expect(nodes[1].label == .string("Username") && nodes[1].externalProcessReference == nil)
        // Not a remote element, a foreign application element, or a third
        // process beneath the hosted root: still refused.
        for snapshot in [record(2, pid: 43, children: [page]), record(1, pid: 43, attributes: remote, children: [page]),
                         record(2, pid: 43, attributes: remote, children: [record(3, pid: 44)])] {
            #expect(throws: CommandFailure.self) { try AccessibilitySnapshot.normalize(snapshot, root: root()) }
        }
    }

    /// The strict read every selector command makes: whole up to the
    /// maximum, refused beyond it, never in part.
    @Test func enforcesExactNodeAndDepthBoundsWithoutPartialOutput() throws {
        let maximum = TreeBound.maximumNodes
        let children = (2...UInt64(maximum)).map { record($0) }
        #expect(try AccessibilitySnapshot.normalize(record(children: children), root: root()).count == maximum)
        #expect(try AccessibilitySnapshot.normalize(record(children: Array(children.prefix(600))), root: root()).count == 601)
        #expect(throws: CommandFailure.self) { try AccessibilitySnapshot.normalize(record(children: children + [record(UInt64(maximum) + 1)]), root: root()) }
        do {
            _ = try AccessibilitySnapshot.normalize(record(children: children + [record(UInt64(maximum) + 1)]), root: root())
        } catch let failure as CommandFailure {
            #expect(failure.code == .targetUnresolved)
            #expect(failure.description.contains("more than \(maximum) nodes") && failure.description.contains("never looked for in part of a tree"))
            #expect(failure.description.contains(TreeBound.option) && failure.description.contains("--pid"))
        }
        var chain = record(34)
        for id in stride(from: 33, through: 2, by: -1) { chain = record(UInt64(id), children: [chain]) }
        #expect(throws: CommandFailure.self) { try AccessibilitySnapshot.normalize(record(children: [chain]), root: root()) }
        var valid = record(33)
        for id in stride(from: 32, through: 2, by: -1) { valid = record(UInt64(id), children: [valid]) }
        #expect(try AccessibilitySnapshot.normalize(record(children: [valid]), root: root()).last?.depth == 32)
    }

    /// A bounded read keeps the first nodes in breadth-first order, so every
    /// kept node's parent is kept, and says what it left out.
    @Test func aBoundedReadKeepsAConsistentPrefixAndMarksTheCut() throws {
        // Root, two sections of 300 rows each: 603 records.
        let first = record(2, children: (0..<300).map { record(10 + UInt64($0)) })
        let second = record(3, children: (0..<300).map { record(1000 + UInt64($0)) })
        let snapshot = record(children: [first, second])
        let bounded = try AccessibilitySnapshot.normalize(snapshot, root: root(), maxNodes: 512, truncating: true)
        #expect(bounded.nodes.count == 512)
        #expect(bounded.nodes.map(\.id) == (0..<512).map { "n\($0)" })
        let ids = Set(bounded.nodes.map(\.id))
        #expect(bounded.nodes.allSatisfy { $0.parentId == nil || ids.contains($0.parentId!) })
        #expect(bounded.nodes.allSatisfy { $0.children.allSatisfy(ids.contains) })
        // Breadth first: both sections, then the first section's 300 rows, then 209 of the second's.
        #expect(bounded.nodes[1].children.count == 300 && bounded.nodes[1].childrenOmitted == nil)
        #expect(bounded.nodes[2].children.count == 209 && bounded.nodes[2].childrenOmitted == 91)
        #expect(bounded.nodes.last?.token.objectID == 1208)
        let truncation = try #require(bounded.truncation)
        #expect(truncation == AccessibilitySnapshot.Truncation(maxNodes: 512, nodesKept: 512, totalNodes: 603, depthLimited: false, valueLimited: false,
                                                               note: truncation.note))
        #expect(truncation.note.contains("first 512 nodes") && truncation.note.contains("of 603") && truncation.note.contains(TreeBound.option))
        // The same tree within its bound: whole and unmarked.
        let whole = try AccessibilitySnapshot.normalize(snapshot, root: root(), maxNodes: 603, truncating: true)
        #expect(whole.nodes.count == 603 && whole.truncation == nil && whole.nodes.allSatisfy { $0.childrenOmitted == nil })
        // Exactly at the bound is not a cut.
        #expect(try AccessibilitySnapshot.normalize(record(children: [record(2)]), root: root(), maxNodes: 2, truncating: true).truncation == nil)
    }

    @Test func aBoundedReadCutsAtTheDeepestLevelAndCapsTheBound() throws {
        var chain = record(40)
        for id in stride(from: 39, through: 2, by: -1) { chain = record(UInt64(id), children: [chain]) }
        let bounded = try AccessibilitySnapshot.normalize(record(children: [chain]), root: root(), maxNodes: 512, truncating: true)
        #expect(bounded.nodes.count == 33 && bounded.nodes.last?.depth == TreeBound.maximumDepth)
        #expect(bounded.nodes.last?.childrenOmitted == 1)
        #expect(bounded.truncation?.depthLimited == true && bounded.truncation?.totalNodes == 40)
        #expect(bounded.truncation?.note.contains("deeper than \(TreeBound.maximumDepth)") == true)
        // A bound above the maximum is held to it.
        let many = record(children: (2...UInt64(TreeBound.maximumNodes + 10)).map { record($0) })
        let capped = try AccessibilitySnapshot.normalize(many, root: root(), maxNodes: TreeBound.maximumNodes * 2, truncating: true)
        #expect(capped.nodes.count == TreeBound.maximumNodes && capped.truncation?.maxNodes == TreeBound.maximumNodes)
        #expect(capped.truncation?.totalNodes == TreeBound.maximumNodes + 10)
    }

    @Test func truncationIsEncodedOnTheNodesThatLostChildren() throws {
        let snapshot = record(children: [record(2, children: [record(4), record(5)]), record(3)])
        let bounded = try AccessibilitySnapshot.normalize(snapshot, root: root(), maxNodes: 4, truncating: true)
        let json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(bounded.nodes)) as? [[String: Any]])
        #expect(json[1]["childrenOmitted"] as? Int == 1 && json[0]["childrenOmitted"] == nil)
        #expect(bounded.truncation?.totalNodes == 5 && bounded.truncation?.nodesKept == 4)
        // A malformed record in the part left out leaves the total unknown.
        let broken = record(children: [record(2, children: [record(4), .string("x")]), record(3)])
        #expect(try AccessibilitySnapshot.normalize(broken, root: root(), maxNodes: 4, truncating: true).truncation?.totalNodes == nil)
    }

    @Test func treeOperandsTakeAPIDAndABound() throws {
        func parsed(_ operands: [String]) throws -> [Int?] {
            let tree = try TreeBound.parse(operands, subject: "Test")
            return [tree.pid.map(Int.init), tree.maxNodes]
        }
        #expect(try parsed([]) == [nil, nil])
        #expect(try parsed(["42"]) == [42, nil])
        #expect(try parsed(["42", "--max-nodes", "1024"]) == [42, 1024])
        #expect(try parsed(["--max-nodes", "1"]) == [nil, 1])
        for bad in [["--max-nodes", "0"], ["--max-nodes", "2049"], ["--max-nodes", "x"], ["0"], ["1", "2"], ["--max-nodes"]] {
            #expect(throws: CommandFailure.self) { try TreeBound.parse(bad, subject: "Test") }
        }
        #expect(TreeBound.operands(pid: 7, maxNodes: 9) == ["7", "--max-nodes", "9"])
        #expect(TreeBound.operands(pid: nil, maxNodes: nil).isEmpty)
    }

    @Test func binaryNativeSnapshotDecodesAndNormalizesBeyondOfflineInspectionDepth() throws {
        var children: [NSDictionary] = []
        for id in stride(from: 21, through: 1, by: -1) {
            children = [["UIAccessibilitySnapshotKeyElement": ArchiveToken(id: UInt64(id)),
                "UIAccessibilitySnapshotKeyAttributes": [NSNumber(value: 2001): "Fixture \(id)"],
                "UIAccessibilitySnapshotKeyChildren": children,
                "UIAccessibilitySnapshotKeyChildrenCount": children.count] as NSDictionary]
        }
        let coder = NSKeyedArchiver(requiringSecureCoding: true)
        coder.setClassName("AXPTranslationObject", for: ArchiveToken.self)
        coder.encode(children[0], forKey: NSKeyedArchiveRootObjectKey)
        coder.finishEncoding()
        if let error = coder.error { throw error }
        let archive = coder.encodedData
        let decoded = try KeyedArchiveInspector.decodeProtocol(archive)
        let nodes = try AccessibilitySnapshot.normalize(decoded, root: root())
        #expect(nodes.count == 21 && nodes.last?.depth == 20 && nodes.last?.label == .string("Fixture 21"))
        #expect(throws: CommandFailure.self) { try KeyedArchiveInspector.inspect(archive) }
    }

    @objc(ADCAXSnapshotTestToken)
    private final class ArchiveToken: NSObject, NSSecureCoding {
        static var supportsSecureCoding: Bool { true }
        let id: UInt64
        init(id: UInt64) { self.id = id }
        required init?(coder: NSCoder) { return nil }
        func encode(with coder: NSCoder) {
            coder.encode(Int32(42), forKey: "pid")
            coder.encode(NSNumber(value: id), forKey: "objectID")
            coder.encode(id == 1, forKey: "isApplicationElement")
            coder.encode(true, forKey: "didPopuldateAppInfo")
            coder.encode(nil as NSObject?, forKey: "rawElementData")
            coder.encode(nil as NSObject?, forKey: "bridgeDelegateToken")
        }
    }
}
