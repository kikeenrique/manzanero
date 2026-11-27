import Foundation
import Testing
@testable import Manzanero

/// `tree --max-nodes` and what the selector commands do with a tree larger
/// than `tree`'s bound (docs/guides/direct-accessibility.md#how-large-a-tree-can-be),
/// on the simulator fixture, whose elements are all children of the root.
@Suite(.cleansLeaseDirectories)
struct TreeBoundTests {
    typealias Fixture = SimulatorAXFixture
    static let uuid = SimulatorAccessibilityTests.uuid

    /// `count` elements; the last one is the only `fixture.target`, at the
    /// default frame, and every other one sits in a corner no hit reaches.
    /// The others have no label (`plain`: no identifier or visibility either,
    /// so that a tree past the maximum still fits the archive decoder's values).
    /// `full`: a label and a value too, so that fewer elements than the
    /// maximum are already more values than the decoder takes.
    static func fixture(_ count: Int, plain: Bool = false, full: Bool = false) -> Fixture {
        let fixture = Fixture()
        fixture.elements = (0..<count).map { index in
            index == count - 1 ? .init(id: index + 2)
                : .init(id: index + 2, identifier: plain ? nil : "other.\(index)", label: full ? "Other \(index)" : nil,
                        value: full ? "value \(index)" : nil, visible: plain ? nil : true, frame: NSRect(x: 0, y: 0, width: 1, height: 1))
        }
        fixture.liveElement = count - 1
        return fixture
    }

    func run(_ fixture: Fixture, _ arguments: [String], leases: Bool = false) async throws -> [String: Any] {
        let service = try SimulatorAccessibilityTests.service(fixture, leases: leases ? SimulatorAccessibilityTests.usableLeases() : nil)
        return try SimulatorAccessibilityTests.json(await service.run(arguments + ["--simulator", Self.uuid]))
    }

    func failure(_ fixture: Fixture, _ arguments: [String]) async throws -> CommandFailure {
        let service = try SimulatorAccessibilityTests.service(fixture, leases: SimulatorAccessibilityTests.usableLeases())
        do {
            _ = try await service.run(arguments + ["--simulator", Self.uuid])
        } catch let failure as CommandFailure {
            return failure
        }
        Issue.record("\(arguments) was not refused")
        return CommandFailure(description: "not refused")
    }

    // MARK: - tree

    @Test func aTreeLargerThanItsBoundIsReturnedInPartAndMarked() async throws {
        let tree = try await run(Self.fixture(700), ["tree"])
        let nodes = try #require(tree["nodes"] as? [[String: Any]])
        #expect(nodes.count == 512 && tree["nodeCount"] as? Int == 512 && tree["maxNodes"] as? Int == 512)
        #expect(tree["truncated"] as? Bool == true)
        let truncation = try #require(tree["truncation"] as? [String: Any])
        #expect(truncation["nodesKept"] as? Int == 512 && truncation["totalNodes"] as? Int == 701 && truncation["maxNodes"] as? Int == 512)
        #expect(truncation["depthLimited"] as? Bool == false)
        #expect((truncation["note"] as? String)?.contains("may be in the part left out") == true)
        // The root kept its first 511 children and says how many it lost.
        #expect(nodes[0]["childrenOmitted"] as? Int == 189 && (nodes[0]["children"] as? [String])?.count == 511)
        // The kept part is the tree's first nodes: the target, last, is not among them.
        #expect(!nodes.contains { $0["identifier"] as? String == "fixture.target" })
    }

    @Test func aRaisedBoundReadsTheWholeTree() async throws {
        let tree = try await run(Self.fixture(700), ["tree", "--max-nodes", "1024"])
        #expect(tree["nodeCount"] as? Int == 701 && tree["truncated"] as? Bool == false && tree["truncation"] == nil)
        #expect(tree["maxNodes"] as? Int == 1024)
        #expect((tree["nodes"] as? [[String: Any]])?.last?["identifier"] as? String == "fixture.target")
    }

    @Test func aSmallTreeIsNotMarked() async throws {
        let tree = try await run(Self.fixture(3), ["tree"])
        #expect(tree["nodeCount"] as? Int == 4 && tree["truncated"] as? Bool == false && tree["truncation"] == nil)
    }

    @Test func theBoundIsCheckedBeforeTheSimulatorIsContacted() async throws {
        for bad in ["0", "2049", "many"] {
            let failure = try await failure(Self.fixture(3), ["tree", "--max-nodes", bad])
            #expect(failure.code == .usage)
        }
        let service = try SimulatorAccessibilityTests.service(Self.fixture(3))
        let plan = try SimulatorAccessibilityTests.json(await service.run(["tree", "--max-nodes", "2048", "--simulator", Self.uuid], dryRun: true))
        #expect(plan["maxNodes"] as? Int == 2048)
    }

    // MARK: - Selector commands read the whole tree

    @Test func pressFindsAnElementPastTheTreeBound() async throws {
        let fixture = Self.fixture(700)
        let press = try await run(fixture, ["press", "--id", "fixture.target"], leases: true)
        #expect(press["status"] as? String == "accepted")
        #expect(fixture.kinds.contains(7))
    }

    @Test func pressByHandleFindsAnElementPastTheTreeBound() async throws {
        let fixture = Self.fixture(700)
        let press = try await run(fixture, ["press", "--handle", "ax:42:\(String(701, radix: 16))"], leases: true)
        #expect(press["status"] as? String == "accepted")
    }

    @Test func setValueFindsAnElementPastTheTreeBound() async throws {
        let fixture = Self.fixture(700)
        let set = try await run(fixture, ["set-value", "--id", "fixture.target", "Año"], leases: true)
        #expect(set["status"] as? String == "acknowledged" && fixture.setValues == ["Año"])
    }

    @Test func waitFindsAnElementPastTheTreeBound() async throws {
        let wait = try await run(Self.fixture(700), ["wait", "--id", "fixture.target", "--timeout", "0"])
        #expect(wait["status"] as? String == "condition-met")
    }

    /// Past the most any read takes, every selector command refuses before
    /// sending anything, and says how to read the tree instead.
    @Test(arguments: [
        ["press", "--id", "fixture.target"],
        ["press", "--handle", "ax:42:2"],
        ["scroll", "--id", "fixture.target"],
        ["set-value", "--id", "fixture.target", "x"],
        ["wait", "--id", "fixture.target", "--timeout", "0"],
        ["wait", "--id", "missing", "--until", "gone", "--timeout", "0"],
    ])
    func aTreeLargerThanAnyReadIsRefusedBySelectorCommands(_ arguments: [String]) async throws {
        let fixture = Self.fixture(TreeBound.maximumNodes + 10, plain: true)
        let failure = try await failure(fixture, arguments)
        #expect(failure.code == .targetUnresolved && failure.inputSent == .none)
        #expect(failure.description.contains("never looked for in part of a tree") && failure.description.contains(TreeBound.option))
        // No action, set-value or hit was sent.
        #expect(!fixture.kinds.contains(7) && !fixture.kinds.contains(8) && !fixture.kinds.contains(6))
    }

    /// `tree` reads it in part even then, with the count of what it left out.
    @Test func treeReadsATreeLargerThanAnyReadInPart() async throws {
        let tree = try await run(Self.fixture(TreeBound.maximumNodes + 10, plain: true), ["tree", "--max-nodes", String(TreeBound.maximumNodes)])
        #expect(tree["nodeCount"] as? Int == TreeBound.maximumNodes && tree["truncated"] as? Bool == true)
        #expect((tree["truncation"] as? [String: Any])?["totalNodes"] as? Int == TreeBound.maximumNodes + 11)
    }

    // MARK: - More values than one read decodes

    /// 2,300 elements with every attribute the fixture has are more values
    /// than the archive decoder takes. `tree` lists the first of them, and
    /// says when the value budget, not its bound, ended the list.
    @Test func treeReadsATreeOfMoreValuesThanTheDecoderTakesInPart() async throws {
        let tree = try await run(Self.fixture(2300, full: true), ["tree"])
        let truncation = try #require(tree["truncation"] as? [String: Any])
        #expect(tree["nodeCount"] as? Int == 512 && tree["truncated"] as? Bool == true)
        #expect(truncation["totalNodes"] as? Int == 2301 && truncation["valueLimited"] as? Bool == false)
        let most = try await run(Self.fixture(2300, full: true), ["tree", "--max-nodes", String(TreeBound.maximumNodes)])
        let limited = try #require(most["truncation"] as? [String: Any])
        let kept = try #require(most["nodeCount"] as? Int)
        #expect(kept > 512 && kept < TreeBound.maximumNodes && most["truncated"] as? Bool == true)
        #expect(limited["nodesKept"] as? Int == kept && limited["totalNodes"] as? Int == 2301 && limited["valueLimited"] as? Bool == true)
        let note = try #require(limited["note"] as? String)
        #expect(note.contains("more values than one read decodes") && note.contains("first \(kept) nodes") && note.contains("of 2301"))
        // The root says how many of its children were left out.
        let root = try #require((most["nodes"] as? [[String: Any]])?.first)
        #expect(root["childrenOmitted"] as? Int == 2301 - kept)
    }

    /// The selector commands refuse it as they refuse a tree past the bound.
    @Test(arguments: [["press", "--id", "fixture.target"], ["set-value", "--id", "fixture.target", "x"],
                      ["wait", "--id", "missing", "--until", "gone", "--timeout", "0"]])
    func aTreeOfMoreValuesThanTheDecoderTakesIsRefusedBySelectorCommands(_ arguments: [String]) async throws {
        let fixture = Self.fixture(2300, full: true)
        let failure = try await failure(fixture, arguments)
        #expect(failure.code == .targetUnresolved && failure.inputSent == .none)
        #expect(failure.description.contains("more values than one read decodes") && failure.description.contains("never looked for in part of a tree"))
        #expect(!fixture.kinds.contains(7) && !fixture.kinds.contains(8) && !fixture.kinds.contains(6))
    }
}
