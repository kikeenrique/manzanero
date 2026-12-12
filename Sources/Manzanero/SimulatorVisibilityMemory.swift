import Darwin
import Foundation

extension SimulatorAccessibilitySession {
    /// Processes of a simulator whose snapshot answered only without the
    /// visibility attribute, kept for the next session: in this process from
    /// memory, in another from a small file beside the device leases
    /// (`simulator-visibility.json`, the human owner's decision of
    /// 2026-12-12). Without it every separate command on the iPhone Duo
    /// simulator's Home Screen asked at full depth first, waited out the
    /// budget and then waited for SpringBoard to finish the snapshot it
    /// abandoned, about 18 s; with it the first request goes without the
    /// attribute and each element's visibility is read live.
    ///
    /// Correctness never depends on an entry: visibility is read live either
    /// way, so a wrong entry costs only speed. An entry is keyed by the
    /// simulator's UUID, the process identifier and the process's start time
    /// (a simulator's processes are the Mac's own, so `sysctl` gives it), so
    /// a reused identifier or a SpringBoard started again by a reboot does
    /// not match. A process whose start time cannot be read is kept in
    /// memory only. The file holds that UUID and numbers, nothing a request
    /// answered; a process that answers empty without the attribute is
    /// forgotten, in the file too. A failure to read or write the file is
    /// not an error.
    final class VisibilityMemory: @unchecked Sendable {
        static let shared = VisibilityMemory(file: DeviceLeaseRegistry.defaultDirectory
            .deletingLastPathComponent().appendingPathComponent("simulator-visibility.json"))

        /// Generous: the start time already tells a process from a later one.
        static let maximumAge: TimeInterval = 24 * 60 * 60
        static let maximumEntries = 32
        static let maximumFileBytes = 16 * 1024

        /// A process's start time as the kernel gives it.
        struct ProcessStart: Codable, Hashable, Sendable {
            var seconds: Int64
            var microseconds: Int32
        }

        struct Entry: Codable, Equatable {
            var device: String
            var pid: Int32
            var started: ProcessStart
            var saved: Date
        }

        private struct Key: Hashable {
            var device: String
            var pid: Int32
            var started: ProcessStart?
        }

        private let lock = NSLock()
        private var slow: Set<Key> = []
        private let file: URL?
        private let now: @Sendable () -> Date
        private let startTime: @Sendable (Int32) -> ProcessStart?

        /// `file` nil keeps the processes in memory only.
        init(file: URL? = nil, now: @escaping @Sendable () -> Date = Date.init,
             startTime: @escaping @Sendable (Int32) -> ProcessStart? = VisibilityMemory.processStart) {
            self.file = file
            self.now = now
            self.startTime = startTime
        }

        /// The start time of a process of this Mac, or nil when the kernel
        /// does not give it (the process ended, or is not visible).
        static func processStart(_ pid: Int32) -> ProcessStart? {
            guard pid > 0 else { return nil }
            var info = kinfo_proc()
            var size = MemoryLayout<kinfo_proc>.stride
            var name: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
            guard sysctl(&name, u_int(name.count), &info, &size, nil, 0) == 0, size > 0,
                  info.kp_proc.p_pid == pid else { return nil }
            let started = info.kp_proc.p_starttime
            guard started.tv_sec > 0 else { return nil }
            return ProcessStart(seconds: Int64(started.tv_sec), microseconds: Int32(started.tv_usec))
        }

        private func fresh(_ entry: Entry) -> Bool { abs(now().timeIntervalSince(entry.saved)) <= Self.maximumAge }

        private func stored() -> [Entry] {
            guard let file, let data = try? Data(contentsOf: file), data.count <= Self.maximumFileBytes,
                  let entries = try? JSONDecoder().decode([Entry].self, from: data) else { return [] }
            return entries
        }

        private func store(_ entries: [Entry]) {
            guard let file else { return }
            let kept = Array(entries.filter(fresh).sorted { $0.saved > $1.saved }.prefix(Self.maximumEntries))
            guard let data = try? JSONEncoder().encode(kept), data.count <= Self.maximumFileBytes else { return }
            try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true,
                                                     attributes: [.posixPermissions: 0o700])
            guard (try? data.write(to: file, options: .atomic)) != nil else { return }
            try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
        }

        func contains(device: String, pid: Int32) -> Bool {
            let started = startTime(pid)
            return lock.withLock {
                let key = Key(device: device, pid: pid, started: started)
                if slow.contains(key) { return true }
                guard let started, stored().contains(where: { $0.device == device && $0.pid == pid && $0.started == started && fresh($0) })
                else { return false }
                slow.insert(key)
                return true
            }
        }

        /// `true` remembers the process, `false` forgets it, in the file too.
        func set(_ isSlow: Bool, device: String, pid: Int32) {
            let started = startTime(pid)
            lock.withLock {
                let key = Key(device: device, pid: pid, started: started)
                var all = stored()
                if isSlow {
                    slow.insert(key)
                    guard let started else { return }
                    guard !all.contains(where: { $0.device == device && $0.pid == pid && $0.started == started && fresh($0) }) else { return }
                    all.removeAll { $0.device == device && $0.pid == pid }
                    all.append(Entry(device: device, pid: pid, started: started, saved: now()))
                } else {
                    slow = slow.filter { $0.device != device || $0.pid != pid }
                    let count = all.count
                    all.removeAll { $0.device == device && $0.pid == pid }
                    guard all.count != count else { return }
                }
                store(all)
            }
        }
    }
}
