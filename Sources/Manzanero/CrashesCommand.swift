import Foundation

/// `crashes`: the crash reports of named apps in a window of time, grouped by
/// process and signature, read from the Mac's own report folders.
///
/// Origin: the `crashes` command found in armador's git history (the human
/// owner's other tool, same owner, MIT license), whose window, grouping,
/// signature and privacy rules this follows; armador calls this command
/// instead now. The report
/// parsing is `last-crash`'s (`IPSReport`), and `--symbols` is its
/// `CrashSymbolication`.
///
/// - `--mac`: the Mac's own processes: reports whose metadata `platform` is
///   not a simulator's and whose path is not in a simulator's folders.
/// - `--simulator`: one simulator's processes, every simulator platform (7
///   iOS, 8 tvOS, 9 watchOS, 12 visionOS, or a `CoreSimulator/Devices/` or
///   `.simruntime/` path), without a report whose `procPath` names another
///   simulator. A report carries no simulator runtime version: its
///   `os_version` is the Mac's.
/// - A physical device has no window here: it would download every report.
///
/// Only the named processes are reported, never another one. Files are read
/// newest first; a report outside the window or not of a named process is
/// read up to its first line only, and at most `maxHeaderReads` reports are
/// read at all.
struct CrashesCommand: Sendable, Equatable {
    enum Source: Sendable, Equatable {
        case mac
        case simulator(String)
    }

    /// `--since`: a duration back from now, or a date.
    enum Since: Sendable, Equatable {
        case duration(text: String, seconds: TimeInterval)
        case date(Date)

        var text: String {
            switch self {
            case .duration(let text, _): text
            case .date(let date): DiagnosticTime.iso8601(date)
            }
        }

        func start(now: Date) -> Date {
            switch self {
            case .duration(_, let seconds): now.addingTimeInterval(-seconds)
            case .date(let date): date
            }
        }
    }

    static let operation = "crashes"
    static let defaultSince = "24h"
    static let defaultLimit = 5
    static let maximumLimit = 50
    static let maxHeaderReads = 2000
    /// At most this many days back for a duration.
    static let maximumDays = 3650
    /// `--fail-on-crash` with a crash of a named process in the window.
    static let crashFoundExitCode: Int32 = 2
    static let simulatorPlatforms: [Int: String] = [7: "iOS", 8: "tvOS", 9: "watchOS", 12: "visionOS"]
    static let macPlatforms: [Int: String] = [1: "macOS", 2: "iOS", 6: "Mac Catalyst"]
    static let folder = "Library/Logs/DiagnosticReports"
    static let usage = "Usage: crashes (--mac | --simulator <UUID|name>) (--bundle <id> | --process <name>)... [--since <duration|ISO-8601>] [--limit <n>] [--symbols <dSYM|app|binary>] [--fail-on-crash]"
    static let deviceRefusal = "crashes reads the Mac's own report folders, for the Mac (--mac) or a simulator (--simulator); a physical device's window is not built, because it would download every report on the device. Use last-crash --device for its newest crash, or reports list and reports get for its report files."

    let source: Source
    let bundles: [String]
    let processes: [String]
    let since: Since
    let limit: Int
    let symbols: String?
    let failOnCrash: Bool

    init(source: Source, bundles: [String], processes: [String], since: String?, limit: String?, symbols: String?, failOnCrash: Bool,
         now: Date = Date()) throws {
        guard !bundles.isEmpty || !processes.isEmpty else {
            throw CommandFailure.usage("crashes needs at least one --bundle or --process: it reports only the processes named. \(Self.usage)")
        }
        self.source = source
        self.bundles = try Self.unique(bundles.map(DiagnosticNames.bundleIdentifier))
        self.processes = try Self.unique(processes.map(DiagnosticNames.processName))
        self.since = try Self.parseSince(since ?? Self.defaultSince, now: now)
        if let limit {
            guard let value = Int(limit), (0...Self.maximumLimit).contains(value) else {
                throw CommandFailure.usage("--limit takes a whole number of frames, 0...\(Self.maximumLimit).")
            }
            self.limit = value
        } else {
            self.limit = Self.defaultLimit
        }
        if let symbols, symbols.hasPrefix("-") || !FileManager.default.fileExists(atPath: symbols) {
            throw CommandFailure.usage("--symbols needs an existing .dSYM, .app or binary on this Mac: \(symbols).")
        }
        self.symbols = symbols
        self.failOnCrash = failOnCrash
    }

    private static func unique(_ values: [String]) -> [String] {
        var seen = Set<String>()
        return values.filter { seen.insert($0).inserted }
    }

    /// `90m`, `24h`, `7d`, `30s` (a whole number above zero), or an ISO-8601
    /// date-time (`2026-12-01T00:00:00Z`) or date (`2026-12-01`, UTC
    /// midnight) not in the future.
    static func parseSince(_ text: String, now: Date) throws -> Since {
        let refusal = CommandFailure.usage("--since takes a duration (a whole number with s, m, h or d, such as 90m, 24h or 7d; at most \(maximumDays)d) or an ISO-8601 date (2026-12-01T00:00:00Z or 2026-12-01), not '\(text)'.")
        if let unit = text.last, "smhd".contains(unit), let amount = Int(text.dropLast()), amount > 0, text.first?.isNumber == true {
            let unitSeconds: Double = switch unit { case "s": 1; case "m": 60; case "h": 3600; default: 86400 }
            let seconds = Double(amount) * unitSeconds
            guard seconds <= Double(maximumDays) * 86400 else { throw refusal }
            return .duration(text: text, seconds: seconds)
        }
        var date = DiagnosticTime.parseISO8601(text)
        if date == nil {
            let formatter = ISO8601DateFormatter()
            formatter.formatOptions = [.withFullDate]
            formatter.timeZone = TimeZone(secondsFromGMT: 0)
            date = text.count == 10 ? formatter.date(from: text) : nil
        }
        guard let date else { throw refusal }
        guard date <= now else {
            throw CommandFailure.usage("--since \(text) is in the future: give a date before now, or a duration such as 24h.")
        }
        return .date(date)
    }

    var targetObject: [String: Any] {
        switch source {
        case .mac: ["kind": "mac"]
        case .simulator(let uuid): ["kind": "simulator", "device": uuid]
        }
    }

    var directories: [String] { ["~/\(Self.folder)", "~/\(Self.folder)/Retired"] }

    func plan(now: Date = Date()) -> [String: Any] {
        var plan: [String: Any] = [
            "operation": Self.operation, "backend": "host-files", "readOnly": true, "target": targetObject,
            "match": ["bundleIds": bundles, "processes": processes, "bugType": LastCrashQuery.crashBugType] as [String: Any],
            "window": ["since": since.text, "start": DiagnosticTime.iso8601(since.start(now: now)), "end": "the time the command runs"],
            "directories": directories, "limit": limit, "maxHeaderReads": Self.maxHeaderReads, "failOnCrash": failOnCrash,
            "exitStatus": failOnCrash ? "0, or \(Self.crashFoundExitCode) when a crash of a named process is in the window (the receipt is still printed)" : "0, with or without crashes",
            "execution": "Lists the .ips and .crash files of both folders; .crash text reports are counted as not read. Reads .ips files newest first, at most \(Self.maxHeaderReads), each up to its first line (bug type 309, a named bundle or process, a timestamp in the window), and parses only the ones that match. \(source == .mac ? "Keeps the Mac's own processes (no simulator platform or path)." : "Keeps simulator processes (platforms 7, 8, 9, 12), excludes a report whose procPath names another simulator, and, when simctl's list of simulators names this one's runtime, a report of another simulator platform.") Groups by process and signature (exception type, signal, top frame). Contacts no device; nothing is read by this dry run.",
        ]
        if let symbols {
            plan["symbols"] = ["path": symbols, "execution": "xcrun dwarfdump --uuid once on the given Mach-O files; for each matching report image with the same UUID and architecture, one xcrun atos call for the frames shown. On the Mac only."]
        }
        return plan
    }
}

// MARK: Reading and grouping

extension CrashesCommand {
    /// One matching report, parsed and summarised.
    struct Crash {
        let file: String
        let date: Date
        let process: String
        let bundle: String?
        let platformCode: Int?
        let location: String
        let platform: String?
        let osVersion: String?
        let exceptionType: String
        let signal: String
        let terminationReason: Any
        let frames: [[String: Any]]
        let frameCount: Int
        let simulatorUnverified: Bool

        var topFrame: String {
            let texts = frames.map(CrashesCommand.frameText)
            return zip(frames, texts).first { $0.0["symbol"] is String }?.1 ?? texts.first ?? "no frame"
        }

        var signature: String {
            "\(exceptionType)\(signal.isEmpty ? "" : " (\(signal))") at \(topFrame)"
        }
    }

    /// What one pass over the folders found.
    struct Reading {
        var crashes: [Crash] = []
        var crashTextFiles = 0
        var unreadable = 0
        var headersRead = 0
        var outsideWindow = 0
        var otherSimulator = 0
        var otherPlatform = 0
        var candidates = 0
        var symbolsResolved = 0
        var symbolsMatchedImages: Set<String> = []
        var givenBinaries = 0
    }

    /// A frame as text: its symbol, else `<image> + <offset>`.
    static func frameText(_ frame: [String: Any]) -> String {
        if let symbol = frame["symbol"] as? String, !symbol.isEmpty { return symbol }
        let offset = (frame["imageOffset"] as? NSNumber).map { "\($0)" } ?? "0"
        return "\(frame["image"] as? String ?? "???") + \(offset)"
    }

    /// The location of a report: `mac` or `simulator`, and its platform name.
    static func location(platform: Int?, path: String) -> (location: String, platform: String?) {
        if let platform, let name = simulatorPlatforms[platform] { return ("simulator", name) }
        if path.contains("/CoreSimulator/Devices/") || path.contains(".simruntime/") { return ("simulator", nil) }
        return ("mac", platform.flatMap { macPlatforms[$0] })
    }

    /// The first line of a file, read in chunks so that a report's body is
    /// not read; nil when the file cannot be opened.
    static func headerLine(_ url: URL, limit: Int = 262_144) -> Data? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        var data = Data()
        while data.count < limit {
            guard let chunk = try? handle.read(upToCount: 16_384), !chunk.isEmpty else { break }
            if let newline = chunk.firstIndex(of: 10) {
                data.append(chunk[chunk.startIndex..<newline])
                return data
            }
            data.append(chunk)
        }
        return data
    }

    func matches(_ header: [String: Any]) -> Bool {
        if let bundle = header["bundleID"] as? String, bundles.contains(bundle) { return true }
        for key in ["app_name", "name"] {
            if let name = header[key] as? String, processes.contains(name) { return true }
        }
        return false
    }

    /// The `platform` code of a simulator runtime as the listing names it
    /// (`iOS 27.2`, `tvOS 27.2`, `watchOS 27.2`, `visionOS 27.2` or `xrOS …`).
    static func platformCode(runtime: String) -> Int? {
        let family = runtime.split(separator: " ").first.map(String.init) ?? ""
        return ["iOS": 7, "tvOS": 8, "watchOS": 9, "visionOS": 12, "xrOS": 12][family]
    }

    /// The simulator's platform code from the listing a name is resolved
    /// against (`SimulatorTarget.listing`); nil when it is not listed.
    static func listedPlatform(_ uuid: String) -> Int? {
        (try? SimulatorTarget.listing())?.first { $0.udid.caseInsensitiveCompare(uuid) == .orderedSame }
            .flatMap { platformCode(runtime: $0.runtime) }
    }

    /// `simulatorPlatform`: the target simulator's platform code when known;
    /// a report of another simulator platform is then another simulator's,
    /// which matters for system processes whose `procPath` names no device.
    func read(directory: URL, now: Date, simulatorPlatform: Int? = nil, run: (DeviceCommand) throws -> Data) throws -> Reading {
        var reading = Reading()
        let start = since.start(now: now)
        let manager = FileManager.default
        let keys: [URLResourceKey] = [.contentModificationDateKey, .isRegularFileKey]
        var candidates: [(url: URL, modified: Date)] = []
        for folder in [directory, directory.appendingPathComponent("Retired")] {
            let urls = (try? manager.contentsOfDirectory(at: folder, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles])) ?? []
            for url in urls {
                let values = try? url.resourceValues(forKeys: Set(keys))
                guard values?.isRegularFile == true else { continue }
                switch url.pathExtension {
                case "crash": reading.crashTextFiles += 1
                case "ips":
                    let modified = values?.contentModificationDate ?? .distantFuture
                    // A report's file is written after the crash, so a file
                    // older than the window holds an older crash.
                    if modified < start { reading.outsideWindow += 1; continue }
                    candidates.append((url, modified))
                default: continue
                }
            }
        }
        candidates.sort { $0.modified > $1.modified }
        reading.candidates = candidates.count
        let binaries = try symbols.map { try CrashSymbolication.binaries($0, run: run) }
        reading.givenBinaries = binaries?.count ?? 0
        let maxFrames = max(limit, LastCrashQuery.maxFrames)
        for candidate in candidates.prefix(Self.maxHeaderReads) {
            reading.headersRead += 1
            guard let line = Self.headerLine(candidate.url), let header = IPSReport.header(line) else {
                reading.unreadable += 1
                continue
            }
            guard IPSReport.bugType(header) == LastCrashQuery.crashBugType, matches(header) else { continue }
            guard let date = IPSReport.headerDate(header) else { reading.unreadable += 1; continue }
            guard date >= start else { reading.outsideWindow += 1; continue }
            guard let data = try? Data(contentsOf: candidate.url), let report = try? IPSReport(data) else {
                reading.unreadable += 1
                continue
            }
            let platformCode = IPSReport.platform(header)
            let place = Self.location(platform: platformCode, path: report.body["procPath"] as? String ?? "")
            var unverified = false
            switch source {
            case .mac:
                guard place.location == "mac" else { reading.otherPlatform += 1; continue }
            case .simulator(let uuid):
                guard place.location == "simulator" else { reading.otherPlatform += 1; continue }
                if let simulatorPlatform, let platformCode, Self.simulatorPlatforms[platformCode] != nil, platformCode != simulatorPlatform {
                    reading.otherSimulator += 1
                    continue
                }
                switch report.simulatorMatch(uuid) {
                case false?: reading.otherSimulator += 1; continue
                case nil: unverified = true
                case true?: break
                }
            }
            var summary = report.summary(maxFrames: maxFrames)
            if let symbols, let binaries {
                summary = try CrashSymbolication.apply(summary, report: report, symbols: symbols, binaries: binaries, maxFrames: maxFrames, run: run)
                let block = summary["symbols"] as? [String: Any]
                reading.symbolsResolved += block?["framesResolved"] as? Int ?? 0
                reading.symbolsMatchedImages.formUnion(block?["matchedImages"] as? [String] ?? [])
            }
            let thread = summary["faultingThread"] as? [String: Any]
            reading.crashes.append(Crash(
                file: candidate.url.lastPathComponent, date: date,
                process: summary["process"] as? String ?? "unknown",
                bundle: summary["bundleId"] as? String,
                platformCode: platformCode, location: place.location, platform: place.platform,
                osVersion: header["os_version"] as? String,
                exceptionType: summary["exceptionType"] as? String ?? "unknown",
                signal: summary["signal"] as? String ?? "",
                terminationReason: summary["terminationReason"] ?? NSNull(),
                frames: thread?["frames"] as? [[String: Any]] ?? [],
                frameCount: thread?["frameCount"] as? Int ?? 0,
                simulatorUnverified: unverified))
        }
        return reading
    }

    /// The groups of `crashes` by process and signature, the most crashes
    /// first, then by process and signature.
    func groups(_ crashes: [Crash], home: String) -> [[String: Any]] {
        let grouped = Dictionary(grouping: crashes) { "\($0.process)\u{0}\(Self.conceal($0.signature, home: home))" }
        let built: [(count: Int, process: String, signature: String, value: [String: Any])] = grouped.values.map { members in
            let sorted = members.sorted { $0.date < $1.date }
            let newest = sorted[sorted.count - 1]
            let signature = Self.conceal(newest.signature, home: home)
            var value: [String: Any] = [
                "process": newest.process, "bundleId": newest.bundle ?? NSNull(),
                "signature": signature, "exceptionType": newest.exceptionType,
                "signal": newest.signal.isEmpty ? NSNull() : newest.signal,
                "topFrame": Self.conceal(newest.topFrame, home: home),
                "count": sorted.count,
                "first": DiagnosticTime.iso8601(sorted[0].date), "last": DiagnosticTime.iso8601(newest.date),
                "location": newest.location, "platform": newest.platform ?? NSNull(), "platformCode": newest.platformCode ?? NSNull(),
                "osVersions": Array(Set(sorted.compactMap(\.osVersion))).sorted(),
                "newest": [
                    "file": Self.conceal(newest.file, home: home), "timestamp": DiagnosticTime.iso8601(newest.date),
                    "osVersion": newest.osVersion ?? NSNull(),
                    "terminationReason": newest.terminationReason,
                    "frameCount": newest.frameCount,
                    "frames": Self.concealAll(Array(newest.frames.prefix(limit)), home: home),
                ] as [String: Any],
            ]
            let unverified = sorted.filter(\.simulatorUnverified).count
            if case .simulator = source { value["simulatorUnverified"] = unverified }
            return (sorted.count, newest.process, signature, value)
        }
        return built.sorted { ($0.count, $1.process, $1.signature) > ($1.count, $0.process, $0.signature) }.map(\.value)
    }

    func receipt(_ reading: Reading, now: Date, home: String) -> [String: Any] {
        let groups = groups(reading.crashes, home: home)
        let reachedCap = reading.candidates > Self.maxHeaderReads
        var receipt: [String: Any] = [
            "operation": Self.operation, "target": targetObject,
            "match": ["bundleIds": bundles, "processes": processes] as [String: Any],
            "window": ["since": since.text, "start": DiagnosticTime.iso8601(since.start(now: now)), "end": DiagnosticTime.iso8601(now)],
            "directories": directories,
            "crashFound": !reading.crashes.isEmpty,
            "totals": [
                "crashes": reading.crashes.count, "groups": groups.count,
                "notRead": reading.crashTextFiles + reading.unreadable,
                "notReadCrashText": reading.crashTextFiles, "notReadUnreadable": reading.unreadable,
                "headersRead": reading.headersRead, "headerReadLimit": Self.maxHeaderReads, "headerReadLimitReached": reachedCap,
                "outsideWindow": reading.outsideWindow, "otherPlatform": reading.otherPlatform,
                "otherSimulator": reading.otherSimulator,
            ] as [String: Any],
            "groups": groups,
            "limit": limit,
        ]
        var notes: [String] = []
        if reachedCap {
            notes.append("Only the newest \(Self.maxHeaderReads) of \(reading.candidates) reports in the folders were read; older crashes in the window may be missing. Narrow --since.")
        }
        if case .simulator = source, reading.crashes.contains(where: \.simulatorUnverified) {
            notes.append("Some reports' procPath does not name a simulator (simulatorUnverified): they are of a named process on a simulator platform and may come from another simulator.")
        }
        if !notes.isEmpty { receipt["note"] = notes.joined(separator: " ") }
        if let symbols {
            var block: [String: Any] = ["path": Self.conceal(symbols, home: home), "framesResolved": reading.symbolsResolved,
                                        "matchedImages": reading.symbolsMatchedImages.sorted(), "givenBinaries": reading.givenBinaries]
            if reading.symbolsMatchedImages.isEmpty, !reading.crashes.isEmpty {
                block["note"] = "No image of a matching report has the UUID and architecture of a given binary, so nothing was resolved: the symbols are from another build."
            }
            receipt["symbols"] = block
        }
        return receipt
    }

    /// Reads the folders under `directory` and returns the receipt, with
    /// exit status 2 under `--fail-on-crash` when a crash was found.
    func execute(directory: URL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(CrashesCommand.folder),
                 home: String = FileManager.default.homeDirectoryForCurrentUser.path, now: Date = Date(),
                 simulatorPlatform: Int? = nil, run: (DeviceCommand) throws -> Data) throws -> CommandOutput {
        let reading = try read(directory: directory, now: now, simulatorPlatform: simulatorPlatform, run: run)
        var value = receipt(reading, now: now, home: home)
        if case .simulator = source {
            var target = targetObject
            target["platform"] = simulatorPlatform.flatMap { Self.simulatorPlatforms[$0] } ?? NSNull()
            value["target"] = target
        }
        let data = try ReceiptSeconds.data(value)
        return CommandOutput(data: data, exitCode: failOnCrash && !reading.crashes.isEmpty ? Self.crashFoundExitCode : 0)
    }
}

// MARK: Privacy

extension CrashesCommand {
    private static let uuidPattern = "[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12}"

    /// The home folder as `~`, a simulator's UUID as `<device>`, any other
    /// UUID (an app's install folder) as `<id>` (armador's rule).
    static func conceal(_ text: String, home: String) -> String {
        var shown = text
        if !home.isEmpty, home != "/" {
            if shown == home { shown = "~" }
            shown = shown.replacingOccurrences(of: home + "/", with: "~/")
        }
        shown = shown.replacingOccurrences(of: "/Devices/\(uuidPattern)/", with: "/Devices/<device>/", options: .regularExpression)
        return shown.replacingOccurrences(of: uuidPattern, with: "<id>", options: .regularExpression)
    }

    static func concealAll(_ value: Any, home: String) -> Any {
        switch value {
        case let text as String: conceal(text, home: home)
        case let array as [Any]: array.map { concealAll($0, home: home) }
        case let object as [String: Any]: object.mapValues { concealAll($0, home: home) }
        default: value
        }
    }
}
