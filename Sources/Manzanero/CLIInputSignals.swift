import Darwin
import Foundation
import Synchronization

/// One CLI runtime owns these process-wide handlers. Direct HID and MCP runtime
/// shutdown use the scope; MCP request cancellation remains a separate path.
/// Which commands run under it is `CommandRequest.signalContext`.
enum CLIInputSignals {
    final class Controller: Sendable {
        private struct State {
            var task: Task<CommandOutput, any Error>?
            var signal: Int32?
            var finished = false
        }
        private let state = Mutex(State())
        private let forceExit: @Sendable (Int32) -> Void
        private let diagnostic: @Sendable (String) -> Void
        private let queue: DispatchQueue
        private let grace: DispatchTimeInterval
        private let context: String

        init(queue: DispatchQueue, grace: DispatchTimeInterval = .seconds(30), context: String = "physical input",
             forceExit: @escaping @Sendable (Int32) -> Void = { Darwin._exit($0) },
             diagnostic: @escaping @Sendable (String) -> Void = { FileHandle.standardError.write(Data($0.utf8)) }) {
            self.queue = queue; self.grace = grace; self.context = context; self.forceExit = forceExit; self.diagnostic = diagnostic
        }

        func bind(_ task: Task<CommandOutput, any Error>) {
            let cancel = state.withLock { state in
                guard !state.finished else { return true }
                state.task = task
                return state.signal != nil
            }
            if cancel { task.cancel() }
        }

        func receive(_ signal: Int32) {
            guard signal == SIGINT || signal == SIGTERM else { return }
            let decision = state.withLock { state -> (first: Bool, task: Task<CommandOutput, any Error>?)? in
                guard !state.finished else { return nil }
                if state.signal != nil { return (false, nil) }
                state.signal = signal
                return (true, state.task)
            }
            guard let decision else { return }
            if !decision.first { forceExit(128 + signal); return }
            decision.task?.cancel()
            diagnostic(CLIInputSignals.interruptedText(signal: signal, context: context))
            queue.asyncAfter(deadline: .now() + grace) { [self] in
                let pending = state.withLock { $0.finished ? nil : $0.signal }
                if let pending {
                    diagnostic(CLIInputSignals.graceExceededText(context: context))
                    forceExit(128 + pending)
                }
            }
        }

        func finish() -> Int32? {
            state.withLock {
                $0.finished = true
                $0.task = nil
                return $0.signal.map { 128 + $0 }
            }
        }
    }

    /// The context `CommandRequest.signalContext` gives `build-run`. It holds
    /// nothing on the device to release, so its lines say what an interrupt
    /// does to it instead of the input commands' wording.
    static let buildRunContext = "build and run"

    /// The context of a simulator or in-process recording. For `record`
    /// without seconds the signal is the command's own stop
    /// (`CommandRequest.signalStopsCommand`): its movie is finished and its
    /// receipt printed.
    static let recordingContext = "recording"

    static func interruptedText(signal: Int32, context: String) -> String {
        let name = signal == SIGINT ? "SIGINT" : "SIGTERM"
        if context == buildRunContext {
            return "Interrupted by \(name); stopping build and run. A build under way is stopped; a device step under way "
                + "(install or launch) finishes, and nothing after it is sent. A second signal forces exit.\n"
        }
        if context == recordingContext {
            return "\(name) received; stopping the recording and finishing its movie. A second signal forces exit and loses the movie.\n"
        }
        return "Interrupted by \(name); stopping \(context) and attempting release. UI effect and release remain unverified. A second signal forces exit.\n"
    }

    static func graceExceededText(context: String) -> String {
        if context == buildRunContext {
            return "build and run did not stop within its 30-second grace period; forcing exit. Whether the device step under way finished is unknown.\n"
        }
        if context == recordingContext {
            return "The recording did not finish its movie within its 30-second grace period; forcing exit. The movie may be missing.\n"
        }
        return "\(context) cleanup exceeded its 30-second grace period; forcing exit. Device-side release is unknown.\n"
    }

    /// `signalStops`: the signal is the command's normal end (an open-ended
    /// recording), so a result it returns after the signal is printed with
    /// its own exit status instead of 130/143.
    static func run(context: String = "physical input", signalStops: Bool = false,
                    _ operation: @escaping @Sendable () async throws -> CommandOutput) async throws -> CommandOutput {
        let queue = DispatchQueue(label: "manzanero.cli.input-signals")
        let controller = Controller(queue: queue, context: context)
        let oldInterrupt = Darwin.signal(SIGINT, SIG_IGN)
        let oldTerminate = Darwin.signal(SIGTERM, SIG_IGN)
        let sources = [SIGINT, SIGTERM].map { signal in
            let source = DispatchSource.makeSignalSource(signal: signal, queue: queue)
            source.setEventHandler { controller.receive(signal) }
            source.resume()
            return source
        }
        defer {
            sources.forEach { $0.cancel() }
            Darwin.signal(SIGINT, oldInterrupt)
            Darwin.signal(SIGTERM, oldTerminate)
        }
        let task = Task { @concurrent in
            try Task.checkCancellation()
            return try await operation()
        }
        controller.bind(task)
        let result = await task.result
        if let code = controller.finish() {
            if signalStops, case .success(let output) = result { return output }
            return CommandOutput(data: Data(), exitCode: code)
        }
        return try result.get()
    }
}
