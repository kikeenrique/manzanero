import Foundation
import Testing
@testable import Manzanero

/// `crashes` (`CrashesCommand`), on synthetic `.ips` files under the
/// repository's `tmp/`; no test reads the Mac's own report folders.
@Suite(.dedicatedThread)
struct CrashesTests {
    static let simulator = "6F1D2C3B-4A59-4E87-9C10-0A1B2C3D4E5F"
    static let otherSimulator = "AAAAAAAA-2222-3333-4444-555555555555"
    static let home = "/Users/example"
    /// 2026-12-10 12:00:00 UTC.
    static let now = Date(timeIntervalSince1970: 1_796_904_000)

    /// One `.ips` report: the metadata line, then the body.
    static func ips(name: String = "Example", bundle: String? = "com.example.app", bugType: String = "309",
                    timestamp: String = "2026-12-10 10:00:00.00 +0000", platform: Int = 1,
                    path: String = "/Applications/Example.app/Contents/MacOS/Example",
                    type: String = "EXC_CRASH", signal: String? = "SIGABRT", top: String? = "Example.crash()",
                    frames: Int = 8) -> Data {
        var header: [String: Any] = ["bug_type": bugType, "timestamp": timestamp, "os_version": "macOS 26.6 (25G100)",
                                     "platform": platform, "app_name": name, "name": name]
        if let bundle { header["bundleID"] = bundle }
        var list: [[String: Any]] = [["imageIndex": 0, "imageOffset": 4096]]
        if let top { list.append(["imageIndex": 0, "imageOffset": 4200, "symbol": top]) }
        for index in 0..<frames { list.append(["imageIndex": 1, "imageOffset": 100 + index, "symbol": "frame\(index) in \(home)/src/F.swift"]) }
        var exception: [String: Any] = ["type": type]
        if let signal { exception["signal"] = signal }
        let body: [String: Any] = ["procName": name, "procPath": path, "exception": exception, "faultingThread": 0,
                                   "threads": [["frames": list]], "usedImages": [["name": name], ["name": "libsystem"]]]
        let first = try! JSONSerialization.data(withJSONObject: header, options: [.sortedKeys])
        let rest = try! JSONSerialization.data(withJSONObject: body, options: [.sortedKeys])
        return first + Data("\n".utf8) + rest
    }

    /// A fresh folder with a `Retired` subfolder, removed by the caller.
    static func folder(_ files: [(String, Data)]) throws -> URL {
        let directory = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("tmp/crashes-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory.appendingPathComponent("Retired"), withIntermediateDirectories: true)
        for (name, data) in files { try data.write(to: directory.appendingPathComponent(name)) }
        return directory
    }

    static func command(_ arguments: [String], environment: [String: String] = [:]) throws -> CrashesCommand {
        guard case .run(let invocation) = try CLI.parse(["crashes"] + arguments, environment: environment),
              case .crashes(let command) = invocation.request else { throw CommandFailure(.internal, "not crashes", inputSent: .none) }
        return command
    }

    static func run(_ command: CrashesCommand, _ directory: URL) throws -> (receipt: [String: Any], exitCode: Int32) {
        let output = try command.execute(directory: directory, home: home, now: now) { _ in
            Issue.record("No tool runs without --symbols"); return Data()
        }
        return (try #require(try JSONSerialization.jsonObject(with: output.data) as? [String: Any]), output.exitCode)
    }

    static func isUsage(_ error: any Error) -> Bool { (error as? CommandFailure)?.code == .usage }

    @Test func groupsNamedProcessesOnTheMacAcrossBothFolders() throws {
        let directory = try Self.folder([
            ("Example-1.ips", Self.ips(timestamp: "2026-12-10 08:00:00.00 +0000")),
            ("Example-2.ips", Self.ips(timestamp: "2026-12-10 09:00:00.00 +0000")),
            ("Example-3.ips", Self.ips(timestamp: "2026-12-10 11:00:00.00 +0000", type: "EXC_BAD_ACCESS", signal: "SIGSEGV", top: "Example.other()")),
            ("Widget-1.ips", Self.ips(name: "ExampleWidget", bundle: "com.example.app.widget", top: "Widget.draw()")),
            ("Helper-1.ips", Self.ips(name: "exampled", bundle: nil, top: "serve()")),
            ("Other-1.ips", Self.ips(name: "Other", bundle: "com.other.app")),
            ("Hang-1.ips", Self.ips(bugType: "288")),
            ("Sim-1.ips", Self.ips(platform: 7, path: "/x/CoreSimulator/Devices/\(Self.simulator)/data/Example")),
            ("Old-1.crash", Data("text report".utf8)),
            ("Garbage-1.ips", Data("not json at all\n{}".utf8)),
            ("Retired/Example-0.ips", Self.ips(timestamp: "2026-12-10 07:00:00.00 +0000")),
            ("Retired/Older-1.crash", Data("text report".utf8)),
        ])
        defer { try? FileManager.default.removeItem(at: directory) }
        let command = try Self.command(["--mac", "--bundle", "com.example.app", "--bundle", "com.example.app.widget", "--process", "exampled"])
        let (receipt, exitCode) = try Self.run(command, directory)
        #expect(exitCode == 0 && receipt["crashFound"] as? Bool == true)
        let totals = try #require(receipt["totals"] as? [String: Any])
        #expect(totals["crashes"] as? Int == 6 && totals["groups"] as? Int == 4)
        #expect(totals["notReadCrashText"] as? Int == 2 && totals["notReadUnreadable"] as? Int == 1 && totals["notRead"] as? Int == 3)
        #expect(totals["otherPlatform"] as? Int == 1 && totals["headerReadLimitReached"] as? Bool == false)
        let groups = try #require(receipt["groups"] as? [[String: Any]])
        let first = groups[0]
        #expect(first["process"] as? String == "Example" && first["count"] as? Int == 3)
        #expect(first["signature"] as? String == "EXC_CRASH (SIGABRT) at Example.crash()")
        #expect(first["first"] as? String == "2026-12-10T07:00:00Z" && first["last"] as? String == "2026-12-10T09:00:00Z")
        #expect(first["location"] as? String == "mac" && first["platform"] as? String == "macOS")
        let newest = try #require(first["newest"] as? [String: Any])
        #expect(newest["file"] as? String == "Example-2.ips")
        #expect((newest["frames"] as? [[String: Any]])?.count == CrashesCommand.defaultLimit)
        // Never a process that was not named.
        #expect(!groups.contains { ["Other"].contains($0["process"] as? String ?? "") })
        #expect(Set(groups.compactMap { $0["process"] as? String }) == ["Example", "ExampleWidget", "exampled"])
        let segv = try #require(groups.first { ($0["signature"] as? String)?.contains("SIGSEGV") == true })
        #expect(segv["count"] as? Int == 1 && segv["topFrame"] as? String == "Example.other()")
        let window = try #require(receipt["window"] as? [String: Any])
        #expect(window["since"] as? String == "24h" && window["start"] as? String == "2026-12-09T12:00:00Z" && window["end"] as? String == "2026-12-10T12:00:00Z")
    }

    @Test func aReportOutsideTheWindowIsReadToItsFirstLineOnly() throws {
        // The body after an old header is not JSON: it is never parsed, so it
        // counts as outside the window, not as unreadable.
        var old = Self.ips(timestamp: "2026-12-01 10:00:00.00 +0000")
        old = old.prefix(upTo: old.firstIndex(of: 10)!) + Data("\nnot a body".utf8)
        let directory = try Self.folder([("Example-old.ips", old), ("Example-new.ips", Self.ips())])
        defer { try? FileManager.default.removeItem(at: directory) }
        // A file whose modification date is older than the window is not opened.
        let stale = directory.appendingPathComponent("Retired/Example-stale.ips")
        try Data("unreadable".utf8).write(to: stale)
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: 0)], ofItemAtPath: stale.path)
        let (receipt, _) = try Self.run(try Self.command(["--mac", "--process", "Example"]), directory)
        let totals = try #require(receipt["totals"] as? [String: Any])
        #expect(totals["crashes"] as? Int == 1 && totals["outsideWindow"] as? Int == 2 && totals["notReadUnreadable"] as? Int == 0)
        #expect(totals["headersRead"] as? Int == 2)
    }

    @Test func headerLineStopsAtTheFirstNewline() throws {
        let directory = try Self.folder([("A.ips", Data("{\"a\":1}\n{\"b\":".utf8))])
        defer { try? FileManager.default.removeItem(at: directory) }
        #expect(CrashesCommand.headerLine(directory.appendingPathComponent("A.ips")) == Data("{\"a\":1}".utf8))
    }

    @Test func aSimulatorTargetKeepsEverySimulatorPlatformAndExcludesAnotherSimulator() throws {
        let path = { (device: String) in "/x/CoreSimulator/Devices/\(device)/data/Containers/Bundle/Application/\(UUID().uuidString)/Example.app/Example" }
        let directory = try Self.folder([
            ("iOS.ips", Self.ips(name: "ExampleiOS", platform: 7, path: path(Self.simulator))),
            ("tvOS.ips", Self.ips(name: "ExampletvOS", platform: 8, path: path(Self.simulator))),
            ("watchOS.ips", Self.ips(name: "ExamplewatchOS", platform: 9, path: path(Self.simulator))),
            ("visionOS.ips", Self.ips(name: "ExamplevisionOS", platform: 12, path: path(Self.simulator))),
            ("other.ips", Self.ips(name: "ExampleiOS", platform: 7, path: path(Self.otherSimulator))),
            ("redacted.ips", Self.ips(name: "ExampleiOS", platform: 7, path: "/Volumes/VOLUME/*/Example.app/Example", type: "EXC_BREAKPOINT")),
            ("mac.ips", Self.ips(name: "ExampleiOS")),
        ])
        defer { try? FileManager.default.removeItem(at: directory) }
        let names = ["ExampleiOS", "ExampletvOS", "ExamplewatchOS", "ExamplevisionOS"].flatMap { ["--process", $0] }
        let (receipt, _) = try Self.run(try Self.command(["--simulator", Self.simulator] + names), directory)
        let totals = try #require(receipt["totals"] as? [String: Any])
        #expect(totals["crashes"] as? Int == 5 && totals["otherSimulator"] as? Int == 1 && totals["otherPlatform"] as? Int == 1)
        let groups = try #require(receipt["groups"] as? [[String: Any]])
        let platforms = Set(groups.compactMap { $0["platform"] as? String })
        #expect(platforms == ["iOS", "tvOS", "watchOS", "visionOS"] && groups.allSatisfy { $0["location"] as? String == "simulator" })
        #expect(groups.compactMap { $0["simulatorUnverified"] as? Int }.reduce(0, +) == 1 && receipt["note"] != nil)
        #expect((receipt["target"] as? [String: Any])?["device"] as? String == Self.simulator)
        // A Mac target leaves every simulator report out.
        let mac = try Self.run(try Self.command(["--mac"] + names), directory).receipt
        #expect((mac["totals"] as? [String: Any])?["crashes"] as? Int == 1 && (mac["totals"] as? [String: Any])?["otherPlatform"] as? Int == 6)
    }

    @Test func aKnownSimulatorPlatformLeavesOtherPlatformsReportsOut() throws {
        // A system process's procPath names no device: only the platform tells
        // a tvOS simulator's report from an iOS simulator's.
        let redacted = "/Volumes/VOLUME/*/Service.app/Service"
        let directory = try Self.folder([
            ("iOS.ips", Self.ips(name: "Service", platform: 7, path: redacted)),
            ("tvOS.ips", Self.ips(name: "Service", platform: 8, path: redacted)),
        ])
        defer { try? FileManager.default.removeItem(at: directory) }
        let command = try Self.command(["--simulator", Self.simulator, "--process", "Service"])
        let output = try command.execute(directory: directory, home: Self.home, now: Self.now, simulatorPlatform: 8) { _ in Data() }
        let receipt = try #require(try JSONSerialization.jsonObject(with: output.data) as? [String: Any])
        #expect((receipt["totals"] as? [String: Any])?["crashes"] as? Int == 1 && (receipt["totals"] as? [String: Any])?["otherSimulator"] as? Int == 1)
        #expect((receipt["target"] as? [String: Any])?["platform"] as? String == "tvOS")
        #expect((receipt["groups"] as? [[String: Any]])?.first?["platform"] as? String == "tvOS")
        #expect(CrashesCommand.platformCode(runtime: "watchOS 27.2") == 9 && CrashesCommand.platformCode(runtime: "xrOS 26.0") == 12
                && CrashesCommand.platformCode(runtime: "macOS 26") == nil)
        let listed = withSimulators([SimulatorListing(name: "tv", udid: Self.simulator, state: "Shutdown", runtime: "tvOS 27.2")]) {
            CrashesCommand.listedPlatform(Self.simulator.lowercased())
        }
        #expect(listed == 8)
    }

    @Test func locationFallsBackToTheSimulatorPath() {
        #expect(CrashesCommand.location(platform: nil, path: "/a/CoreSimulator/Devices/X/b") == ("simulator", nil))
        #expect(CrashesCommand.location(platform: 2, path: "/a/iOS.simruntime/b").location == "simulator")
        #expect(CrashesCommand.location(platform: 1, path: "/Applications/A.app/A") == ("mac", "macOS"))
    }

    @Test func privacyReplacesTheHomeFolderAndUUIDs() {
        let text = "\(Self.home)/Library/Developer/CoreSimulator/Devices/\(Self.simulator)/data/Containers/\(Self.otherSimulator)/A.app"
        #expect(CrashesCommand.conceal(text, home: Self.home) == "~/Library/Developer/CoreSimulator/Devices/<device>/data/Containers/<id>/A.app")
        #expect(CrashesCommand.conceal("frame in \(Self.home)/src/F.swift:3", home: Self.home) == "frame in ~/src/F.swift:3")
        #expect(CrashesCommand.conceal("\(Self.home)other/x", home: Self.home) == "\(Self.home)other/x")
    }

    @Test func framesInTheReceiptAreConcealedAndLimited() throws {
        let directory = try Self.folder([("Example.ips", Self.ips())])
        defer { try? FileManager.default.removeItem(at: directory) }
        let (receipt, _) = try Self.run(try Self.command(["--mac", "--process", "Example", "--limit", "4"]), directory)
        let newest = try #require((receipt["groups"] as? [[String: Any]])?.first?["newest"] as? [String: Any])
        let frames = try #require(newest["frames"] as? [[String: Any]])
        #expect(frames.count == 4 && frames[3]["symbol"] as? String == "frame1 in ~/src/F.swift")
        #expect(newest["frameCount"] as? Int == 10)
        let none = try Self.run(try Self.command(["--mac", "--process", "Example", "--limit", "0"]), directory).receipt
        #expect(((none["groups"] as? [[String: Any]])?.first?["newest"] as? [String: Any])?["frames"] as? [Any] != nil)
        #expect((((none["groups"] as? [[String: Any]])?.first?["newest"] as? [String: Any])?["frames"] as? [Any])?.isEmpty == true)
    }

    @Test func failOnCrashExitsTwoOnlyWhenACrashIsFound() throws {
        let directory = try Self.folder([("Example.ips", Self.ips())])
        defer { try? FileManager.default.removeItem(at: directory) }
        #expect(try Self.run(try Self.command(["--mac", "--process", "Example", "--fail-on-crash"]), directory).exitCode == 2)
        #expect(try Self.run(try Self.command(["--mac", "--process", "Example"]), directory).exitCode == 0)
        let missing = try Self.run(try Self.command(["--mac", "--process", "Nothing", "--fail-on-crash"]), directory)
        #expect(missing.exitCode == 0 && missing.receipt["crashFound"] as? Bool == false && (missing.receipt["groups"] as? [Any])?.isEmpty == true)
        #expect(CrashesCommand.crashFoundExitCode == 2)
    }

    @Test func sinceTakesDurationsAndDatesAndRefusesTheRest() throws {
        #expect(try CrashesCommand.parseSince("90m", now: Self.now) == .duration(text: "90m", seconds: 5400))
        #expect(try CrashesCommand.parseSince("7d", now: Self.now).start(now: Self.now) == Self.now.addingTimeInterval(-7 * 86400))
        #expect(try CrashesCommand.parseSince("30s", now: Self.now) == .duration(text: "30s", seconds: 30))
        #expect(try CrashesCommand.parseSince("2026-12-01T00:00:00Z", now: Self.now) == .date(Date(timeIntervalSince1970: 1_796_083_200)))
        #expect(try CrashesCommand.parseSince("2026-12-01", now: Self.now) == .date(Date(timeIntervalSince1970: 1_796_083_200)))
        for bad in ["0h", "-1h", "24", "h", "1w", "yesterday", "3651d", "2027-01-01T00:00:00Z", "2026-13-01", "+5h"] {
            #expect { try CrashesCommand.parseSince(bad, now: Self.now) } throws: { Self.isUsage($0) }
        }
        #expect(try Self.command(["--mac", "--process", "A"]).since.text == "24h")
    }

    @Test func parsingNeedsANameAndAValidLimit() throws {
        for bad in [["--mac"], ["--mac", "--bundle", "a\"b"], ["--mac", "--process", "A", "--limit", "51"], ["--mac", "--process", "A", "--limit", "x"],
                    ["--mac", "--process", "A", "--symbols", "tmp/no-such-file.dSYM"]] {
            #expect { try Self.command(bad) } throws: { Self.isUsage($0) }
        }
        let command = try Self.command(["--mac", "--bundle", "a.b", "--bundle", "a.b", "--process", "A", "--limit", "50"])
        #expect(command.bundles == ["a.b"] && command.processes == ["A"] && command.limit == 50)
    }

    @Test func targetsAndTheirPrecedence() throws {
        let environment = [Target.deviceVariable: "00008110-000A11112222801E"]
        // An explicit --mac wins over either environment default.
        #expect(try Self.command(["--mac", "--process", "A"], environment: environment).source == .mac)
        #expect(try Self.command(["--mac", "--process", "A"], environment: [Target.simulatorVariable: Self.simulator]).source == .mac)
        // Without an option the environment decides; a device is refused.
        #expect(try Self.command(["--process", "A"], environment: [Target.simulatorVariable: Self.simulator]).source == .simulator(Self.simulator))
        #expect { try Self.command(["--process", "A"], environment: environment) } throws: {
            Self.isUsage($0) && ($0 as? CommandFailure)?.description.contains("last-crash --device") == true
        }
        #expect { try Self.command(["--process", "A", "--device", "00008110-000A11112222801E"]) } throws: { Self.isUsage($0) }
        #expect { try Self.command(["--process", "A"]) } throws: { Self.isUsage($0) }
        #expect { try Self.command(["--process", "A", "--mac", "--simulator", Self.simulator]) } throws: { Self.isUsage($0) }
        #expect { try Self.command(["--process", "A", "--simulator", "booted"]) } throws: { Self.isUsage($0) || ($0 as? CommandFailure)?.code == .targetUnresolved }
        // A simulator's name is resolved in the parser.
        let named = try withSimulators([SimulatorListing(name: "phone", udid: Self.simulator, state: "Shutdown", runtime: "iOS 27.2")]) { () throws -> CrashesCommand.Source in
            try Self.command(["--process", "A", "--simulator", "phone"]).source
        }
        #expect(named == .simulator(Self.simulator))
    }

    @Test func macIsRefusedByEveryOtherCommand() {
        for arguments in [["tree", "--mac"], ["last-crash", "--process", "A", "--mac"], ["doctor", "--mac"]] {
            #expect { try CLI.invocation(arguments) } throws: { Self.isUsage($0) }
        }
        #expect(CommandFailure.exitCode(for: CommandFailure.usage("x")) == 64)
    }

    @Test func itIsAReadOnlyCommandThatAddressesNoDeviceAndIsNoBatchStep() throws {
        let request = try CLI.invocation(["crashes", "--mac", "--process", "A"]).request
        #expect(request.isReadOnly && request.addressed == nil && request.signalContext == nil)
        #expect(CommandService.observationOperations.contains(CrashesCommand.operation))
        #expect(throws: CommandFailure.self) { try BatchCommand(target: Target(platform: .simulator, identifier: Self.simulator), steps: [["crashes", "--process", "A"]]) }
    }

    @Test func aDryRunPlansAndReadsNothing() async throws {
        let output = try await CommandService(readinessQuery: { _ in Issue.record("Dry run queried CoreDevice"); return Data() })
            .run(["crashes", "--mac", "--bundle", "com.example.app", "--since", "7d", "--fail-on-crash"], dryRun: true)
        let plan = try #require(try JSONSerialization.jsonObject(with: output.data) as? [String: Any])
        #expect(plan["operation"] as? String == "crashes" && plan["readOnly"] as? Bool == true && plan["backend"] as? String == "host-files")
        #expect((plan["target"] as? [String: Any])?["kind"] as? String == "mac")
        #expect((plan["window"] as? [String: Any])?["since"] as? String == "7d")
        #expect((plan["exitStatus"] as? String)?.contains("2") == true && output.exitCode == 0)
        // By name, a dry run looks nothing up and shows the name.
        let named = try await withSimulators {
            try await CommandService().run(["crashes", "--simulator", "phone", "--process", "A"], dryRun: true)
        }
        let namedPlan = try #require(try JSONSerialization.jsonObject(with: named.data) as? [String: Any])
        #expect((namedPlan["target"] as? [String: Any])?["device"] as? String == "phone" && namedPlan["simulatorName"] as? String == "phone")
    }

    @Test func theMCPToolMapsToTheSameArguments() throws {
        let tool = try #require(MCPTools.definitions.first { $0.name == "list_crashes" })
        #expect(tool.readOnly && tool.answerExitCodes == [0, 2])
        let mac = try tool.command(["target": "mac", "bundle_ids": ["com.example.app", "com.example.app.widget"], "processes": ["exampled"],
                                    "since": "7d", "limit": 3, "fail_on_crash": true])
        #expect(mac == ["crashes", "--mac", "--bundle=com.example.app", "--bundle=com.example.app.widget", "--process=exampled", "--since=7d", "--limit=3", "--fail-on-crash"])
        #expect(summary(try request(mac)) == ["mac", "crashes", "--bundle", "com.example.app", "--bundle", "com.example.app.widget", "--process", "exampled",
                                              "--since", "7d", "--limit", "3", "--fail-on-crash"])
        let simulator = try tool.command(["target": "simulator", "device": .string(Self.simulator), "processes": ["Example"]])
        #expect(simulator == ["crashes", "--simulator=\(Self.simulator)", "--process=Example"])
        #expect(summary(try request(simulator)) == ["simulator", Self.simulator, "crashes", "--process", "Example"])
        // A device with target mac is two targets, refused by the parser.
        #expect(throws: CommandFailure.self) { try request(try tool.command(["target": "mac", "device": "x", "processes": ["A"]])) }
    }
}
