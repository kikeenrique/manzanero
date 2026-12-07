import Foundation

/// The last measurement that placed each application's window, kept for
/// the next command: in this process from memory, in another from a small
/// file beside the device leases.
///
/// A remembered place is never used as it is. `WindowPlace.place` asks the
/// hits that decided its edges again (`WindowPlace.confirms`) and measures
/// from nothing when one of them answers otherwise, so what is kept only
/// spares hit tests: a split view pane on the iPhone Duo's simulator cost 79
/// of them in every command and is confirmed with 6 (2026-12-08). An entry is
/// keyed by device and process, holds no name and nothing a hit answered,
/// and is dropped when it is not confirmed.
final class WindowPlaceMemory: @unchecked Sendable {
    static let shared = WindowPlaceMemory(file: DeviceLeaseRegistry.defaultDirectory
        .deletingLastPathComponent().appendingPathComponent("window-places.json"))

    /// An entry older than this is not used; a process identifier can be
    /// given to another application after a restart of the device.
    static let maximumAge: TimeInterval = 60 * 60
    static let maximumEntries = 32
    static let maximumFileBytes = 64 * 1024

    struct Entry: Codable, Equatable {
        var reading: WindowPlace.Reading
        var saved: Date
    }

    private let lock = NSLock()
    private var entries: [String: Entry] = [:]
    private let file: URL?
    private let now: @Sendable () -> Date

    /// `file` nil keeps the places in memory only.
    init(file: URL? = nil, now: @escaping @Sendable () -> Date = Date.init) {
        self.file = file
        self.now = now
    }

    private func key(_ device: String, _ pid: Int32) -> String { "\(device)|\(pid)" }

    private func fresh(_ entry: Entry?) -> WindowPlace.Reading? {
        guard let entry, abs(now().timeIntervalSince(entry.saved)) <= Self.maximumAge else { return nil }
        return entry.reading
    }

    private func stored() -> [String: Entry] {
        guard let file, let data = try? Data(contentsOf: file), data.count <= Self.maximumFileBytes,
              let entries = try? JSONDecoder().decode([String: Entry].self, from: data) else { return [:] }
        return entries
    }

    /// A failure to write is not an error: the window is measured again.
    private func store(_ entries: [String: Entry]) {
        guard let file else { return }
        let kept = entries.filter { fresh($0.value) != nil }.sorted { $0.value.saved > $1.value.saved }.prefix(Self.maximumEntries)
        guard let data = try? JSONEncoder().encode(Dictionary(uniqueKeysWithValues: kept.map { ($0.key, $0.value) })) else { return }
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true,
                                                 attributes: [.posixPermissions: 0o700])
        guard (try? data.write(to: file, options: .atomic)) != nil else { return }
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
    }

    func reading(device: String, pid: Int32) -> WindowPlace.Reading? {
        lock.withLock {
            let key = key(device, pid)
            if let reading = fresh(entries[key]) { return reading }
            guard let entry = stored()[key], let reading = fresh(entry) else { return nil }
            entries[key] = entry
            return reading
        }
    }

    /// Keeps `reading`, or with nil drops what was kept for the process.
    func remember(_ reading: WindowPlace.Reading?, device: String, pid: Int32) {
        lock.withLock {
            let key = key(device, pid)
            var all = stored()
            if let reading {
                let entry = Entry(reading: reading, saved: now())
                guard entries[key]?.reading != reading || all[key]?.reading != reading else { return }
                entries[key] = entry
                all[key] = entry
            } else {
                entries[key] = nil
                guard all.removeValue(forKey: key) != nil else { return }
            }
            store(all)
        }
    }
}
