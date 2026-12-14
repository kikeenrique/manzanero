import Foundation
import Testing
@testable import Manzanero

// The recorder fixtures block on child processes with real startup and
// finalization timing; each test gets its own thread instead of a pool thread.
@Suite(.dedicatedThread)
struct RecordingCommandTests {
    let simulator = "11111111-2222-3333-4444-555555555555"

    @Test func nativeDurationAndTimeoutCoverWholePhysicalRecording() throws {
        var recording = try RecordingCommand(physical: true, device: "phone", output: "tmp/My Video.mp4", seconds: "300", codec: "hevc", backend: nil)
        // Planned only once the recorder's name has been read.
        #expect(throws: CommandFailure.self) { try recording.command(staging: URL(fileURLWithPath: "/project/tmp/capture.mp4")) }
        recording.screenRecordingSubcommand = "screen-record"
        let plan = try recording.command(staging: URL(fileURLWithPath: "/project/tmp/capture.mp4"))
        #expect(plan.arguments == ["devicectl", "device", "capture", "screen-record", "--device", "phone", "--destination", "/project/tmp/capture.mp4", "--duration", "300.0", "--codec", "hevc", "--timeout", "360", "--json-output", "-"])
        #expect(plan.jsonOutput)
    }

    /// Xcode 27.3's `devicectl device capture --help`, as it lists its subcommands.
    static let help273 = """
    OVERVIEW: Capture the device's screen.

    USAGE: devicectl device capture [--verbose] [--quiet] [--timeout <seconds>] <subcommand>

    OPTIONS:
      --version               Show the version.
      -h, --help              Show help information.

    SUBCOMMANDS:
      screenrecording         Record the device's screen.
      screenshot              Capture a screenshot from the device.

      See 'devicectl help device capture <subcommand>' for detailed help.
    """

    /// A fixture, not a copy of Apple's text: a SUBCOMMANDS block of the
    /// same shape listing the name Xcode 27.2's devicectl used, with a
    /// wrapped description line that must not count as a name.
    static let help272 = """
    OVERVIEW: Capture the device's screen.

    SUBCOMMANDS:
      screen-record           Record the device's screen for a fixed
                              duration.
      screenshot              Capture a screenshot from the device.

      See 'devicectl help device capture <subcommand>' for detailed help.
    """

    /// A fixture with neither name; `screenrecording` outside the list does not count.
    static let helpWithNeither = """
    OVERVIEW: Capture the device's screen (screenrecording is not listed below).

    SUBCOMMANDS:
      screenshot              Capture a screenshot from the device.

      See 'devicectl help device capture screenrecording' for detailed help.
    """

    @Test func theRecordersNameComesFromWhatDevicectlLists() throws {
        #expect(ScreenRecordingSubcommand.listed(help: Self.help273) == ["screenrecording", "screenshot"])
        #expect(try ScreenRecordingSubcommand.choose(help: Self.help273) == "screenrecording")
        #expect(ScreenRecordingSubcommand.listed(help: Self.help272) == ["screen-record", "screenshot"])
        #expect(try ScreenRecordingSubcommand.choose(help: Self.help272) == "screen-record")
        // Both listed: the newer name.
        let both = Self.help272.replacingOccurrences(of: "  screenshot  ", with: "  screenrecording  ")
        #expect(try ScreenRecordingSubcommand.choose(help: both) == "screenrecording")
        for help in [Self.helpWithNeither, "", "OVERVIEW: no list"] {
            let failure = try #require(throws: CommandFailure.self) { try ScreenRecordingSubcommand.choose(help: help) }
            #expect(failure.code == .unsupportedOperation && failure.inputSent == .none)
            #expect(failure.description.contains("neither screenrecording nor screen-record"))
        }
    }

    /// The plan names what would run, read through the injected lookup;
    /// a devicectl that lists neither name refuses the plan and the run
    /// before any device query.
    @Test func theDevicectlPlanUsesTheListedName() async throws {
        let udid = "00008110-000A11112222801E"
        for (help, name) in [(Self.help273, "screenrecording"), (Self.help272, "screen-record")] {
            let service = CommandService(readinessQuery: { _ in Issue.record("Dry run queried a device"); return Data() },
                                         screenRecordingSubcommand: { try ScreenRecordingSubcommand.choose(help: help) })
            let plan = try #require(JSONSerialization.jsonObject(with: try await service.run(
                ["record", "tmp/v.mp4", "2", "--device", udid], dryRun: true).data) as? [String: Any])
            let arguments = try #require(plan["arguments"] as? [String])
            #expect(Array(arguments.prefix(4)) == ["devicectl", "device", "capture", name])
        }
        let refusing = CommandService(readinessQuery: { _ in Issue.record("A refused recording queried a device"); return Data() },
                                      screenRecordingSubcommand: { try ScreenRecordingSubcommand.choose(help: Self.helpWithNeither) })
        for dryRun in [true, false] {
            do {
                _ = try await refusing.run(["record", "tmp/v.mp4", "2", "--device", udid], dryRun: dryRun)
                Issue.record("A devicectl listing neither name was accepted")
            } catch let failure as CommandFailure {
                #expect(failure.code == .unsupportedOperation && failure.inputSent == .none)
            }
        }
        // The in-process backend and a simulator never read it.
        let unused = CommandService(screenRecordingSubcommand: { Issue.record("Read the devicectl recorder's name"); return "" })
        _ = try await unused.run(["record", "tmp/v.mp4", "2", "--backend", "coredevice", "--device", udid], dryRun: true)
        _ = try await unused.run(["record", "tmp/v.mp4", "2", "--simulator", simulator], dryRun: true)
    }

    @Test func simulatorUsesExplicitTargetAndDoesNotForceOverwrite() throws {
        let recording = try RecordingCommand(physical: false, device: simulator, output: "tmp/video.mp4", seconds: "1.5", codec: nil, backend: nil)
        let plan = try recording.command(staging: URL(fileURLWithPath: "/project/tmp/video with spaces.mp4"))
        #expect(plan.arguments == ["simctl", "io", simulator, "recordVideo", "--codec=h264", "/project/tmp/video with spaces.mp4"])
    }

    /// Platform, device, output, seconds and an optional codec.
    @Test(arguments: [
        ["physical", "phone", "tmp/x.mp4", "0"],
        ["physical", "phone", "tmp/x.mp4", "301"],
        ["physical", "phone", "tmp/x.mp4", "nan"],
        ["physical", "phone", "tmp/x.mp4", "inf"],
        ["physical", "phone", "tmp/x.mov", "2"],
        ["physical", "phone", "-x.mp4", "2"],
        ["physical", "phone", "tmp/x.mp4", "2", "h265"],
        ["simulator", "booted", "tmp/x.mp4", "2"]
    ]) func invalidArguments(_ args: [String]) {
        #expect(throws: CommandFailure.self) {
            try RecordingCommand(physical: args[0] == "physical", device: args[1], output: args[2], seconds: args[3],
                                 codec: args.count > 4 ? args[4] : nil, backend: nil)
        }
    }

    @Test func refusesExistingDestinationBeforeStartingARecorder() async throws {
        let directory = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("tmp/record-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let destination = directory.appendingPathComponent("existing.mp4")
        let sentinel = Data("existing content must survive".utf8)
        try sentinel.write(to: destination)
        let recording = try RecordingCommand(physical: true, device: "nonexistent-device", output: destination.path, seconds: "1", codec: nil, backend: nil)
        await #expect(throws: CommandFailure.self) {
            try await recording.execute(directory: directory.appendingPathComponent("staging"), runner: ToolRunner())
        }
        #expect(try Data(contentsOf: destination) == sentinel)
        #expect(!FileManager.default.fileExists(atPath: directory.appendingPathComponent("staging").path))
    }

    @Test func invalidMediaIsNotAcceptedAsARecording() async throws {
        let url = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("tmp/invalid-recording-\(UUID().uuidString).mp4")
        try Data("not a movie".utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        await #expect(throws: (any Error).self) { try await VideoArtifact.inspect(url) }
    }

    @Test func recordingTimerStartsAfterFirstFrameAndWaitsForFinalization() throws {
        let script = """
        import signal,sys,time
        def stop(*args):
            sys.stderr.write('finalized\\n'); sys.stderr.flush(); sys.exit(0)
        signal.signal(signal.SIGINT, stop)
        time.sleep(0.10)
        sys.stderr.write('Recording sta'); sys.stderr.flush()
        time.sleep(0.03)
        sys.stderr.write('rted\\n'); sys.stderr.flush()
        while True: time.sleep(0.01)
        """
        let start = ContinuousClock.now
        // The startup and finalization deadlines keep their 30 s defaults: the
        // fixture meets both quickly, but the first `/usr/bin/python3` launch on
        // a fresh hosted image goes through a cold xcrun shim and can take
        // seconds before the child writes anything.
        try ToolRunner().recordSimulator(["-c", script], timing: .init(seconds: 0.05), executable: "/usr/bin/python3")
        #expect(ContinuousClock.now - start >= .milliseconds(170))
    }

    @Test func missingFirstFrameTimesOutAndStopsChild() {
        let script = "import signal,time,sys; signal.signal(signal.SIGINT, lambda *args: sys.exit(0)); time.sleep(10)"
        do {
            try ToolRunner().recordSimulator(["-c", script], timing: .init(seconds: 0.01, startupSeconds: 0.1, finalizationSeconds: 0.1), executable: "/usr/bin/python3")
            Issue.record("Expected startup deadline failure")
        } catch {
            #expect(String(describing: error).contains("startup deadline"))
        }
    }

    @Test func ignoredInterruptCannotHangFinalization() {
        let script = "import signal,time,sys; signal.signal(signal.SIGINT, signal.SIG_IGN); sys.stderr.write('Recording started\\n'); sys.stderr.flush(); time.sleep(10)"
        do {
            // Only the finalization deadline is under test; startup keeps its
            // default so a slow first interpreter launch cannot trip it instead.
            try ToolRunner().recordSimulator(["-c", script], timing: .init(seconds: 0.01, finalizationSeconds: 0.1), executable: "/usr/bin/python3")
            Issue.record("Expected finalization deadline failure")
        } catch {
            #expect(String(describing: error).contains("did not finalize"))
        }
    }

    /// Without seconds: open-ended, at most the limit, on a simulator or the
    /// in-process route; a codec alone is taken as the codec.
    @Test func withoutSecondsTheRecordingIsOpenEnded() throws {
        let open = try RecordingCommand(physical: false, device: simulator, output: "tmp/v.mp4", seconds: nil, codec: nil, backend: nil)
        #expect(open.openEnded && open.seconds == RecordingCommand.openLimitSeconds && open.codec == "h264")
        let hevc = try RecordingCommand(physical: false, device: simulator, output: "tmp/v.mp4", seconds: "hevc", codec: nil, backend: nil)
        #expect(hevc.openEnded && hevc.codec == "hevc")
        let fixed = try RecordingCommand(physical: false, device: simulator, output: "tmp/v.mp4", seconds: "12", codec: nil, backend: nil)
        #expect(!fixed.openEnded && fixed.seconds == 12)
        let native = try RecordingCommand(physical: true, device: "phone", output: "tmp/v.mp4", seconds: nil, codec: nil, backend: "coredevice")
        #expect(native.openEnded && native.native)
        // devicectl's recorder takes a fixed duration.
        #expect(throws: CommandFailure.self) {
            try RecordingCommand(physical: true, device: "phone", output: "tmp/v.mp4", seconds: nil, codec: nil, backend: nil)
        }
        #expect(throws: CommandFailure.self) {
            try RecordingCommand(physical: true, device: "phone", output: "tmp/v.mp4", seconds: nil, codec: nil, backend: "devicectl")
        }
        // A codec in both places is not a duration.
        #expect(throws: CommandFailure.self) {
            try RecordingCommand(physical: false, device: simulator, output: "tmp/v.mp4", seconds: "hevc", codec: "h264", backend: nil)
        }
    }

    /// A movie's duration prints as milliseconds, not as a binary fraction's
    /// seventeen digits (`6.2450000000000001` on a device, 2026-11-30).
    @Test func theMoviesDurationPrintsAsADecimal() throws {
        let artifact = VideoArtifact(duration: 6.245, width: 1136, height: 2464, codec: "avc1").json
        let text = String(decoding: try JSONSerialization.data(withJSONObject: ["artifact": artifact], options: [.sortedKeys]), as: UTF8.self)
        #expect(text.contains("\"durationSeconds\":6.245,") && text.contains("\"frameDecoded\":true"))
        let parsed = try #require((JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any])?["artifact"] as? [String: Any])
        #expect(parsed["durationSeconds"] as? Double == 6.245 && parsed["width"] as? Int == 1136 && parsed["codec"] as? String == "avc1")
    }

    @Test func anOpenRecordingsDryRunNamesItsLimitAndStop() async throws {
        let service = CommandService(readinessQuery: { _ in Issue.record("Dry run queried a device"); return Data() })
        let plan = try await service.run(["record", "tmp/v.mp4", "--simulator", simulator], dryRun: true)
        let object = try #require(JSONSerialization.jsonObject(with: plan.data) as? [String: Any])
        #expect(object["openEnded"] as? Bool == true && object["limitSeconds"] as? Double == RecordingCommand.openLimitSeconds)
        #expect(object["durationSeconds"] == nil && (object["stop"] as? String)?.contains("SIGINT or SIGTERM") == true)
        let fixed = try #require(JSONSerialization.jsonObject(with: try await service.run(
            ["record", "tmp/v.mp4", "3", "--simulator", simulator], dryRun: true).data) as? [String: Any])
        #expect(fixed["durationSeconds"] as? Double == 3 && fixed["openEnded"] == nil)
    }

    /// Its only stop is a signal, which ends the whole batch.
    @Test func aBatchRefusesAnOpenRecording() throws {
        do {
            _ = try request(["batch", #"[["record","tmp/v.mp4"]]"#, "--simulator", simulator])
            Issue.record("An open recording was accepted as a batch step")
        } catch let failure as CommandFailure {
            #expect(failure.description.contains("record without seconds"))
        }
        _ = try request(["batch", #"[["record","tmp/v.mp4","2"]]"#, "--simulator", simulator])
    }

    /// A cancellation after the first frame stops the recorder as the
    /// deadline does, waits for it to finish and says it was interrupted.
    @Test(.timeLimit(.minutes(1))) func cancellationAfterTheFirstFrameFinishesTheMovie() async throws {
        let started = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent("tmp/record-started-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: started) }
        // The fixture says on stderr that it records, as simctl does, and
        // then leaves a file for the test; it finishes only on SIGINT.
        let script = """
        import signal,sys,time
        def stop(*args):
            sys.stderr.write('finalized\\n'); sys.stderr.flush(); sys.exit(0)
        signal.signal(signal.SIGINT, stop)
        sys.stderr.write('Recording started\\n'); sys.stderr.flush()
        time.sleep(0.2)
        open(sys.argv[1], 'w').close()
        while True: time.sleep(0.01)
        """
        // The recorder blocks its thread until the child exits: not a pool thread.
        let executor = DedicatedThreadExecutor()
        defer { executor.stop() }
        let task = Task(executorPreference: executor) {
            try ToolRunner().recordSimulator(["-c", script, started.path], timing: .init(seconds: 120), executable: "/usr/bin/python3")
        }
        while !FileManager.default.fileExists(atPath: started.path) { try await Task.sleep(for: .milliseconds(50)) }
        task.cancel()
        #expect(try await task.value == .interrupted)
    }

    @Test func earlyRecorderFailurePreservesDiagnostics() {
        do {
            try ToolRunner().recordSimulator(["-c", "import sys; sys.stderr.write('fixture recorder failure'); sys.exit(7)"], timing: .init(seconds: 1), executable: "/usr/bin/python3")
            Issue.record("Expected recorder failure")
        } catch {
            #expect(String(describing: error).contains("fixture recorder failure"))
        }
    }
}
