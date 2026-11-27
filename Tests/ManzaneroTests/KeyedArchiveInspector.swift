import Foundation
import Testing
@testable import Manzanero

struct KeyedArchiveInspectorTests {
    @Test func protocolDepthAccommodatesSnapshotWrappersWithoutWideningOfflineInspection() throws {
        var nested: NSObject = "leaf" as NSString
        for _ in 0..<100 { nested = [nested] as NSArray }
        let bytes = try NSKeyedArchiver.archivedData(withRootObject: nested, requiringSecureCoding: true)
        var decoded = try KeyedArchiveInspector.decodeProtocol(bytes)
        for _ in 0..<100 {
            guard case .array(let children) = decoded, children.count == 1 else { Issue.record("Missing nested collection"); return }
            decoded = children[0]
        }
        #expect(decoded == .string("leaf"))
        #expect(throws: CommandFailure.self) { try KeyedArchiveInspector.inspect(bytes) }
        for _ in 0..<100 { nested = [nested] as NSArray }
        let tooDeep = try NSKeyedArchiver.archivedData(withRootObject: nested, requiringSecureCoding: true)
        #expect(throws: CommandFailure.self) { try KeyedArchiveInspector.decodeProtocol(tooDeep) }
    }

    /// Foundation creates genuine binary UID scalars; table contents below are
    /// independent malformed/unknown-class fixtures, not decoded Swift objects.
    private func references() throws -> (root: Any, two: Any, three: Any) {
        let bytes = try NSKeyedArchiver.archivedData(withRootObject: ["first", "second"] as NSArray, requiringSecureCoding: true)
        let envelope = try #require(try PropertyListSerialization.propertyList(from: bytes, format: nil) as? [String: Any])
        let table = try #require(envelope["$objects"] as? [Any])
        let collection = try #require(table[1] as? [String: Any])
        let references = try #require(collection["NS.objects"] as? [Any])
        let top = try #require(envelope["$top"] as? [String: Any])
        return (try #require(top["root"]), references[0], references[1])
    }

    private func fixture(_ objects: [Any], root: Any) throws -> Data {
        try PropertyListSerialization.data(fromPropertyList: ["$archiver": "NSKeyedArchiver", "$version": 100000,
            "$objects": objects, "$top": ["root": root]], format: .binary, options: 0)
    }

    @Test func decodesFoundationCollectionsNestedArchiveAndOpaqueData() throws {
        let inner = try NSKeyedArchiver.archivedData(withRootObject: "nested" as NSString, requiringSecureCoding: true)
        let bytes = try NSKeyedArchiver.archivedData(withRootObject: ["label": "Fixture", "enabled": true,
            "count": 42, "opaque": Data([1, 2, 3]), "nested": inner] as NSDictionary, requiringSecureCoding: true)
        let result = try #require(try JSONSerialization.jsonObject(with: KeyedArchiveInspector.inspect(bytes)) as? [String: Any])
        let decoded = try #require(result["decoded"] as? [String: Any])
        #expect(decoded["label"] as? String == "Fixture" && decoded["enabled"] as? Bool == true)
        #expect(decoded["count"] as? Int == 42 && (decoded["opaque"] as? [String: Int])?["dataBytes"] == 3)
        #expect((decoded["nested"] as? [String: Any])?["nestedArchive"] as? String == "nested")
        #expect((result["statistics"] as? [String: Int])?["archives"] == 2)
        #expect(result["parsedHierarchy"] as? Bool == false)
    }

    @Test func unknownClassRemainsDataWithoutRuntimeClassLookup() throws {
        let refs = try references()
        let bytes = try fixture(["$null", ["$class": refs.three, "label": refs.two], "fixture label",
            ["$classname": "UninstalledDeviceClass", "$classes": ["UninstalledDeviceClass", "NSObject"]]], root: refs.root)
        let result = try #require(try JSONSerialization.jsonObject(with: KeyedArchiveInspector.inspect(bytes)) as? [String: Any])
        let decoded = try #require(result["decoded"] as? [String: Any])
        #expect(decoded["className"] as? String == "UninstalledDeviceClass")
        #expect((decoded["fields"] as? [String: Any])?["label"] as? String == "fixture label")
    }

    @Test func rejectsCyclesOutOfRangeReferencesDuplicateKeysAndMalformedTables() throws {
        let refs = try references()
        let cyclic = try fixture(["$null", ["$class": refs.three, "NS.objects": [refs.root]], "unused", ["$classname": "NSArray"]], root: refs.root)
        let missing = try fixture(["$null", refs.three], root: refs.root)
        let duplicate = try fixture(["$null", ["$class": refs.three, "NS.keys": [refs.two, refs.two],
            "NS.objects": [refs.two, refs.two]], "same", ["$classname": "NSDictionary"]], root: refs.root)
        let badClass = try fixture(["$null", ["$class": "not a UID"]], root: refs.root)
        for bytes in [cyclic, missing, duplicate, badClass, Data(), Data("not a plist".utf8)] {
            #expect(throws: (any Error).self) { try KeyedArchiveInspector.inspect(bytes) }
        }
    }

    @Test func enforcesExpansionDepthNestingBytesAndFiniteNumbers() throws {
        let refs = try references()
        var nested: Any = "leaf"
        for _ in 0..<70 { nested = [nested] }
        let depth = try fixture(["$null", nested], root: refs.root)
        let expanded = try fixture(["$null", ["$class": refs.three, "NS.objects": Array(repeating: refs.two, count: 1000)],
            String(repeating: "x", count: 40000), ["$classname": "NSArray"]], root: refs.root)
        let infinite = try fixture(["$null", Double.infinity], root: refs.root)
        var wrapped = try NSKeyedArchiver.archivedData(withRootObject: "leaf", requiringSecureCoding: true)
        for _ in 0..<4 { wrapped = try NSKeyedArchiver.archivedData(withRootObject: wrapped as NSData, requiringSecureCoding: true) }
        for bytes in [depth, expanded, infinite, wrapped, Data(repeating: 0, count: KeyedArchiveInspector.maximumBytes + 1)] {
            #expect(throws: (any Error).self) { try KeyedArchiveInspector.inspect(bytes) }
        }
    }

    @Test func rejectsWideUIDBeforeFoundationCanNarrowIt() throws {
        // Independent binary-plist fixture: one eight-byte UID 0x1_0000_0001,
        // an offset table at 17, and its standard 32-byte trailer.
        var bytes = Data("bplist00".utf8)
        bytes.append(contentsOf: [0x87, 0, 0, 0, 1, 0, 0, 0, 1, 8])
        bytes.append(contentsOf: [0, 0, 0, 0, 0, 0, 1, 1])
        bytes.append(contentsOf: [0, 0, 0, 0, 0, 0, 0, 1])
        bytes.append(contentsOf: [0, 0, 0, 0, 0, 0, 0, 0])
        bytes.append(contentsOf: [0, 0, 0, 0, 0, 0, 0, 17])
        do {
            _ = try KeyedArchiveInspector.inspect(bytes)
            Issue.record("Wide UID was not rejected")
        } catch { #expect(String(describing: error).contains("UID value or width")) }
    }

    @Test func cliAndMCPInspectLocalFileWithoutDeviceOrHelper() async throws {
        let directory = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("tmp/archive-inspection-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let path = directory.appendingPathComponent("fixture.plist").path
        let bytes = try NSKeyedArchiver.archivedData(withRootObject: "local fixture", requiringSecureCoding: true)
        try bytes.write(to: URL(fileURLWithPath: path))
        let service = CommandService(readinessQuery: { _ in Issue.record("Offline inspection queried device"); return Data() })
        let cli = try await service.run(["decode-ax-archive", path])
        let expected = try KeyedArchiveInspector.inspect(bytes)
        #expect(cli.data == expected)
        let mcp = try await MCPTools.call(name: "decode_accessibility_archive", arguments: ["path": .string(path)]) {
            try await service.run($0)
        }
        #expect(mcp.isError == false)
    }

    // MARK: - Snapshot records, breadth first

    /// A snapshot-shaped record: an element number, attributes and children.
    private func snapshotRecord(_ id: Int, children: [NSDictionary] = [], attributes: Int = 1) -> NSDictionary {
        let values = Dictionary(uniqueKeysWithValues: (0..<attributes).map { ("\(2000 + $0)", "value \(id) \($0)") })
        return [KeyedArchiveInspector.childrenKey: children as NSArray, KeyedArchiveInspector.childrenCountKey: children.count,
                "UIAccessibilitySnapshotKeyElement": id, "UIAccessibilitySnapshotKeyAttributes": values as NSDictionary]
    }

    private func decodeSnapshot(_ root: NSDictionary) throws -> AccessibilityArchiveValue {
        try KeyedArchiveInspector.decodeProtocol(NSKeyedArchiver.archivedData(withRootObject: root, requiringSecureCoding: true))
    }

    /// The decoded records in the tree's order, breadth first.
    private func breadthFirst(_ root: AccessibilityArchiveValue) -> [[String: AccessibilityArchiveValue]] {
        var records: [[String: AccessibilityArchiveValue]] = []
        var queue = [root]
        var cursor = 0
        while cursor < queue.count {
            guard case .dictionary(let record) = queue[cursor] else { Issue.record("not a record"); return records }
            cursor += 1
            records.append(record)
            if case .array(let children) = record[KeyedArchiveInspector.childrenKey] { queue.append(contentsOf: children) }
        }
        return records
    }

    private func element(_ record: [String: AccessibilityArchiveValue]) -> UInt64? {
        record["UIAccessibilitySnapshotKeyElement"]?.unsignedInteger
    }

    private func omitted(_ record: [String: AccessibilityArchiveValue]) -> UInt64? {
        record[KeyedArchiveInspector.omittedChildrenKey]?.unsignedInteger
    }

    @Test func aSnapshotInsideItsBudgetsIsDecodedWholeAndUnmarked() throws {
        let sections = (0..<3).map { section in snapshotRecord(10 + section, children: (0..<4).map { snapshotRecord(100 * (section + 1) + $0) }) }
        let records = breadthFirst(try decodeSnapshot(snapshotRecord(1, children: sections)))
        #expect(records.map(element) == [1, 10, 11, 12, 100, 101, 102, 103, 200, 201, 202, 203, 300, 301, 302, 303])
        #expect(records.allSatisfy { omitted($0) == nil && $0[KeyedArchiveInspector.cutKey] == nil && $0[KeyedArchiveInspector.totalRecordsKey] == nil })
        #expect(records[0][KeyedArchiveInspector.childrenCountKey]?.unsignedInteger == 3)
        #expect(records[1]["UIAccessibilitySnapshotKeyAttributes"] == .dictionary(["2000": .string("value 10 0")]))
        // Children that are not records are decoded as any other value.
        let odd: NSDictionary = [KeyedArchiveInspector.childrenKey: ["a", "b"] as NSArray, "UIAccessibilitySnapshotKeyElement": 1]
        #expect(try decodeSnapshot(odd) == .dictionary([KeyedArchiveInspector.childrenKey: .array([.string("a"), .string("b")]),
                                                       "UIAccessibilitySnapshotKeyElement": .signed(1)]))
    }

    /// Past the record bound the first records in the tree's order are kept,
    /// each with its parent, and what was left out is counted, not decoded.
    @Test func aSnapshotPastTheRecordBoundStopsThereBreadthFirst() throws {
        let sections = (0..<3).map { section in snapshotRecord(10 + section, children: (0..<1000).map { snapshotRecord(10_000 * (section + 1) + $0) }) }
        let records = breadthFirst(try decodeSnapshot(snapshotRecord(1, children: sections)))
        #expect(records.count == KeyedArchiveInspector.maximumRecords)
        // The root, three sections, two sections' rows whole and 45 of the third's.
        var expected: [UInt64?] = [1, 10, 11, 12]
        for (section, rows) in [(1, 1000), (2, 1000), (3, 45)] {
            for row in 0..<rows { expected.append(UInt64(10_000 * section + row)) }
        }
        #expect(records.map(element) == expected)
        #expect(records[0][KeyedArchiveInspector.cutKey] == .string("records"))
        #expect(records[0][KeyedArchiveInspector.totalRecordsKey]?.unsignedInteger == 3004)
        #expect(omitted(records[1]) == nil && omitted(records[2]) == nil && omitted(records[3]) == 955)
        // The count beside a shortened list is the count of what is listed.
        #expect(records[3][KeyedArchiveInspector.childrenCountKey]?.unsignedInteger == 45)
        #expect(records[2][KeyedArchiveInspector.childrenCountKey]?.unsignedInteger == 1000)
    }

    /// A snapshot of more values than the budget is not refused whole: the
    /// records decoded before the budget ended are returned and marked.
    @Test func aSnapshotPastTheValueBudgetStopsBeforeIt() throws {
        let rows = (0..<1000).map { snapshotRecord(100 + $0, attributes: 60) }
        let records = breadthFirst(try decodeSnapshot(snapshotRecord(1, children: rows)))
        #expect(records.count > 300 && records.count < 500)
        var expected: [UInt64?] = [1]
        for row in 0..<(records.count - 1) { expected.append(UInt64(100 + row)) }
        #expect(records.map(element) == expected)
        #expect(records[0][KeyedArchiveInspector.cutKey] == .string("values"))
        #expect(records[0][KeyedArchiveInspector.totalRecordsKey]?.unsignedInteger == 1001)
        #expect(omitted(records[0]) == UInt64(1001 - records.count))
        // One record larger than the whole budget is still refused.
        #expect(throws: CommandFailure.self) { try decodeSnapshot(snapshotRecord(1, attributes: 30_000)) }
    }

    /// An invalid archive is a malformed reply when it came from a device and
    /// a usage error when it is the caller's own file, as is a missing file.
    @Test func invalidArchivesAreClassifiedByWhereTheyCameFrom() async throws {
        let reply = try #require(throws: CommandFailure.self) { _ = try KeyedArchiveInspector.inspect(Data("not a plist".utf8)) }
        #expect(reply.code == .transportFailed && reply.inputSent == .unknown)

        let directory = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("tmp/archive-inspection-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let path = directory.appendingPathComponent("broken.plist").path
        try Data("not a plist".utf8).write(to: URL(fileURLWithPath: path))
        let service = CommandService(readinessQuery: { _ in Issue.record("Offline inspection queried device"); return Data() })
        for file in [path, directory.appendingPathComponent("missing.plist").path] {
            let failure = await #expect(throws: CommandFailure.self) { _ = try await service.run(["decode-ax-archive", file]) }
            #expect(failure?.code == .usage && failure?.inputSent == CommandFailure.InputSent.none && failure?.retry == .no)
        }
    }
}
