import Foundation
import Testing
@testable import Manzanero

/// The memory of simulator processes whose snapshot answers only without the
/// visibility attribute, kept across processes in a file. Every file here is
/// under the repository's `tmp/`.
struct SimulatorVisibilityMemoryTests {
    typealias Memory = SimulatorAccessibilitySession.VisibilityMemory
    typealias Start = Memory.ProcessStart

    static let uuid = SimulatorDeviceTests.uuid
    static let started = Start(seconds: 1_800_000_000, microseconds: 250_000)

    final class Starts: @unchecked Sendable {
        private let lock = NSLock()
        private var starts: [Int32: Start]
        init(_ starts: [Int32: Start]) { self.starts = starts }
        func set(_ pid: Int32, _ start: Start?) { lock.withLock { starts[pid] = start } }
        func callAsFunction(_ pid: Int32) -> Start? { lock.withLock { starts[pid] } }
    }

    static func file() -> URL {
        URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent("tmp/simulator-visibility-\(UUID().uuidString)/simulator-visibility.json")
    }

    static func memory(_ file: URL?, _ starts: Starts, now: @escaping @Sendable () -> Date = Date.init) -> Memory {
        Memory(file: file, now: now, startTime: { starts($0) })
    }

    @Test func anotherInstanceReadingTheFileSeesTheProcess() throws {
        let file = Self.file()
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        let starts = Starts([42: Self.started])
        Self.memory(file, starts).set(true, device: Self.uuid, pid: 42)
        #expect(Self.memory(file, starts).contains(device: Self.uuid, pid: 42))
        // The UUID and numbers only.
        let entries = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [[String: Any]])
        #expect(entries.count == 1 && Set(entries[0].keys) == ["device", "pid", "started", "saved"])
        #expect(entries[0]["device"] as? String == Self.uuid && entries[0]["pid"] as? Int == 42)
        let attributes = try FileManager.default.attributesOfItem(atPath: file.path)
        #expect((attributes[.posixPermissions] as? NSNumber)?.intValue == 0o600)
    }

    @Test func anotherStartTimePidOrSimulatorDoesNotMatch() {
        let file = Self.file()
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        Self.memory(file, Starts([42: Self.started])).set(true, device: Self.uuid, pid: 42)
        // The same pid given to a process started later (a reboot).
        #expect(!Self.memory(file, Starts([42: Start(seconds: 1_800_000_100, microseconds: 0)])).contains(device: Self.uuid, pid: 42))
        #expect(!Self.memory(file, Starts([43: Self.started])).contains(device: Self.uuid, pid: 43))
        #expect(!Self.memory(file, Starts([42: Self.started])).contains(device: "00000000-0000-0000-0000-000000000000", pid: 42))
        // A start time that cannot be read: nothing from the file.
        #expect(!Self.memory(file, Starts([:])).contains(device: Self.uuid, pid: 42))
        // Older than the bound: not used.
        let later = Date().addingTimeInterval(Memory.maximumAge + 60)
        #expect(!Self.memory(file, Starts([42: Self.started]), now: { later }).contains(device: Self.uuid, pid: 42))
    }

    @Test func forgettingRemovesTheProcessFromTheFile() throws {
        let file = Self.file()
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        let starts = Starts([42: Self.started, 43: Self.started])
        let memory = Self.memory(file, starts)
        memory.set(true, device: Self.uuid, pid: 42)
        memory.set(true, device: Self.uuid, pid: 43)
        memory.set(false, device: Self.uuid, pid: 42)
        #expect(!memory.contains(device: Self.uuid, pid: 42) && memory.contains(device: Self.uuid, pid: 43))
        let other = Self.memory(file, starts)
        #expect(!other.contains(device: Self.uuid, pid: 42) && other.contains(device: Self.uuid, pid: 43))
        let entries = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [[String: Any]])
        #expect(entries.map { $0["pid"] as? Int } == [43])
    }

    @Test func aProcessWithoutAStartTimeIsKeptInMemoryOnly() {
        let file = Self.file()
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        let memory = Self.memory(file, Starts([:]))
        memory.set(true, device: Self.uuid, pid: 42)
        #expect(memory.contains(device: Self.uuid, pid: 42))
        #expect(!FileManager.default.fileExists(atPath: file.path))
    }

    @Test(arguments: ["garbage", "unreadable", "oversized"])
    func aBadFileIsReadAsEmpty(kind: String) throws {
        let file = Self.file()
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        let entry: [String: Any] = ["device": Self.uuid, "pid": 42, "started": ["seconds": Self.started.seconds, "microseconds": Self.started.microseconds],
                                    "saved": Date().timeIntervalSinceReferenceDate]
        switch kind {
        case "garbage":
            try Data("not json {".utf8).write(to: file)
        case "unreadable":
            // A directory where the file should be.
            try FileManager.default.createDirectory(at: file, withIntermediateDirectories: true)
        default:
            // A valid entry padded past the size bound.
            var entries = [entry]
            entries.append(["padding": String(repeating: "x", count: Memory.maximumFileBytes)])
            try JSONSerialization.data(withJSONObject: entries).write(to: file)
        }
        let starts = Starts([42: Self.started])
        let memory = Self.memory(file, starts)
        #expect(!memory.contains(device: Self.uuid, pid: 42))
        // Remembering still works in memory, and is not an error.
        memory.set(true, device: Self.uuid, pid: 42)
        #expect(memory.contains(device: Self.uuid, pid: 42))
    }

    @Test func theRealStartTimeOfThisProcessIsRead() {
        let pid = ProcessInfo.processInfo.processIdentifier
        let start = Memory.processStart(pid)
        #expect(start != nil && start == Memory.processStart(pid))
        #expect(Memory.processStart(-1) == nil)
    }

    /// A remembered process is asked without the visibility attribute first,
    /// and each element's visibility is still read live.
    @Test func aRememberedProcessIsAskedWithoutTheAttributeFirst() throws {
        let fixture = SimulatorAXFixture()
        fixture.elements = [.init(identifier: "fixture.target", label: "Settings", visible: true),
                            .init(id: 4, identifier: "hidden", label: "Hidden", visible: false)]
        fixture.visibilityOverBudget = true
        let file = Self.file()
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        let starts = Starts([fixture.pid: Self.started])
        // Written by an earlier command.
        Self.memory(file, starts).set(true, device: Self.uuid, pid: fixture.pid)
        let session = fixture.session()
        session.visibilityMemory = (Self.memory(file, starts), Self.uuid)
        try session.start()
        let root = try session.application(pid: fixture.pid)
        let nodes = try AccessibilitySnapshot.normalize(session.snapshot(root), root: root)
        session.close()
        #expect(fixture.snapshotDepths == [48] && fixture.snapshotVisibility == [false])
        #expect(fixture.clock.slept == .zero && SimulatorAccessibilityTests.visibilityReads(fixture) >= 2)
        #expect(nodes.first { $0.identifier == .string("fixture.target") }?.visible == true)
        #expect(nodes.first { $0.identifier == .string("hidden") }?.visible == false)
    }

    /// Without an entry the session asks with the attribute first, as before,
    /// and remembers the process in the file once it answered without it.
    @Test func aSessionRemembersTheProcessInTheFile() throws {
        let fixture = SimulatorAXFixture()
        fixture.elements = [.init(identifier: "fixture.target", label: "Settings", visible: true)]
        fixture.visibilityOverBudget = true
        let file = Self.file()
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        let starts = Starts([fixture.pid: Self.started])
        let session = fixture.session()
        session.visibilityMemory = (Self.memory(file, starts), Self.uuid)
        try session.start()
        let root = try session.application(pid: fixture.pid)
        _ = try AccessibilitySnapshot.normalize(session.snapshot(root), root: root)
        session.close()
        #expect(fixture.snapshotVisibility == [true, false])
        #expect(Self.memory(file, starts).contains(device: Self.uuid, pid: fixture.pid))
    }
}
