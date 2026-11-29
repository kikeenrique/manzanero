import Darwin
import Foundation
import Synchronization
import Testing
@testable import Manzanero

struct CLIInputSignalsTests {
    @Test func scopeMatchesOnlyValidatedDirectPhysicalInput() throws {
        let target = CoreDeviceInputTests().udid
        for operands in [["button", "home"], ["type", "fixture"], ["paste", "fixture"], ["key", "backspace"],
                         ["tap", "0.5", "0.5"], ["long-press", "0.5", "0.5", "9"],
                         ["multi-tap", "0.25", "0.5", "0.75", "0.5"], ["gesture", NativeGestureSequenceTests().doubleTap]] {
            // main.swift leaves dry runs outside the scope.
            #expect((try? request(operands + ["--device", target]))?.signalContext == "physical input", "\(operands)")
        }
        #expect(throws: CommandFailure.self) { try CLI.invocation(["mcp"]) }
        #expect(try request(["apps", "--device", target]).signalContext == nil)
        // Invalid input never becomes a request, so it never runs under the scope.
        for args in [["tap", "nan", "0", "--device", target], ["tap", "1", "1", "--simulator", target]] {
            #expect(throws: CommandFailure.self, "\(args)") { try request(args) }
        }
    }

    @Test(arguments: [SIGINT, SIGTERM]) func cancellationArrivingBeforeTaskBindingIsNotLost(signal: Int32) async {
        let forced = Mutex<[Int32]>([])
        // No grace period: this test is not about it, and on a starved pool
        // it took longer than the 30 s of the default, whose timer then
        // recorded a forced exit before the scope had finished.
        let controller = CLIInputSignals.Controller(queue: DispatchQueue(label: "test.cli.signal"), grace: .never,
            forceExit: { code in forced.withLock { $0.append(code) } }, diagnostic: { _ in })
        controller.receive(signal)
        let task = Task<CommandOutput, any Error> { @concurrent in
            try await Task.sleep(for: .seconds(30))
            return CommandOutput(data: Data("unexpected".utf8))
        }
        defer { task.cancel() }
        controller.bind(task)
        let result = await task.result
        if case .failure(let error) = result { #expect(error is CancellationError) }
        else { Issue.record("Early signal cancellation was lost") }
        #expect(controller.finish() == 128 + signal)
        #expect(forced.withLock { $0.isEmpty })
        controller.receive(SIGTERM)
        #expect(forced.withLock { $0.isEmpty })
    }

    @Test func repeatedSignalForcesExitAndCompletedScopeIgnoresLateSignals() {
        let forced = Mutex<[Int32]>([])
        let controller = CLIInputSignals.Controller(queue: DispatchQueue(label: "test.cli.repeated-signal"),
            forceExit: { code in forced.withLock { $0.append(code) } }, diagnostic: { _ in })
        controller.receive(SIGINT)
        controller.receive(SIGTERM)
        #expect(forced.withLock { $0 } == [143])
        #expect(controller.finish() == 130)
        controller.receive(SIGINT)
        #expect(forced.withLock { $0 } == [143])
        let completed = CLIInputSignals.Controller(queue: .global(), forceExit: { _ in Issue.record("Late signal forced exit") }, diagnostic: { _ in })
        #expect(completed.finish() == nil)
        completed.receive(SIGINT)
    }

    // Parks on a signal from the Dispatch timer instead of spinning against a
    // wall-clock limit, which starves the timer on a runner with few cores.
    @Test(.timeLimit(.minutes(1))) func stalledCleanupHasBoundedForceExit() async {
        let forced = Mutex<[Int32]>([]), fired = TestSignal()
        let controller = CLIInputSignals.Controller(queue: DispatchQueue(label: "test.cli.signal-timeout"), grace: .milliseconds(20),
            forceExit: { code in forced.withLock { $0.append(code) }; fired.signal() }, diagnostic: { _ in })
        controller.receive(SIGTERM)
        #expect(await fired.wait())
        #expect(forced.withLock { $0 } == [143])
        #expect(controller.finish() == 143)
    }

    // build-run holds nothing to release, so its line says what an interrupt
    // does to it; every other context keeps the input commands' wording.
    @Test func buildRunHasItsOwnInterruptText() throws {
        let parsed = try request(["build-run", "A.xcodeproj", "A", "--simulator", "11111111-2222-3333-4444-555555555555"])
        let context = try #require(parsed.signalContext)
        let texts = Mutex<[String]>([])
        let controller = CLIInputSignals.Controller(queue: DispatchQueue(label: "test.cli.build-run"), grace: .never, context: context,
            forceExit: { _ in }, diagnostic: { text in texts.withLock { $0.append(text) } })
        controller.receive(SIGTERM)
        #expect(controller.finish() == 143)
        let text = try #require(texts.withLock { $0.first })
        #expect(text.hasPrefix("Interrupted by SIGTERM; stopping build and run."))
        #expect(text.contains("nothing after it is sent"))
        #expect(!text.contains("release") && !text.contains("UI effect"))
        #expect(!CLIInputSignals.graceExceededText(context: context).contains("release"))
        for other in ["physical input", "simulator input", "native recording"] {
            #expect(CLIInputSignals.interruptedText(signal: SIGINT, context: other)
                == "Interrupted by SIGINT; stopping \(other) and attempting release. UI effect and release remain unverified. A second signal forces exit.\n")
        }
    }

    @Test func completionDisarmsCleanupDeadline() async throws {
        let forced = Mutex<[Int32]>([])
        let controller = CLIInputSignals.Controller(queue: DispatchQueue(label: "test.cli.signal-finished"), grace: .milliseconds(10),
            forceExit: { code in forced.withLock { $0.append(code) } }, diagnostic: { _ in })
        controller.receive(SIGINT)
        #expect(controller.finish() == 130)
        try await Task.sleep(for: .milliseconds(30))
        #expect(forced.withLock { $0.isEmpty })
    }
}
