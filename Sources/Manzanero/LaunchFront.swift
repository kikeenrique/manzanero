import Foundation

/// `launch --wait-front`: after the launch, look read-only until the
/// foreground application is the launched process, then return
/// (docs/guides/direct-accessibility.md#waiting-for-a-launched-app-launch---wait-front).
///
/// Apple's tools return once the app has started, before it is in front: a
/// tree sent at once after a launch read SpringBoard's Home Screen, or was
/// refused because the foreground process changed while it was read (a
/// simulator, 2026-11-28). Each look is a tree request that stops after the
/// foreground selection a tree without `--pid` makes (`TreeBound.frontOption`):
/// the frontmost application on a simulator; on a device the display-centre
/// process, or a frontmost application that does not fill the display
/// (`AccessibilitySession.foregroundProcess`); with the tree's
/// hosted-process rule. It takes no lease and sends
/// no input. Where no look can be made (an Apple TV the tool is not paired
/// with has no accessibility route, an Apple Watch's link may sleep) the
/// receipt says so; the app was launched either way.
struct LaunchFront: Sendable, Equatable {
    static let flag = "--wait-front"
    static let secondsOption = "--wait-front-seconds"
    static let defaultSeconds = 10.0
    static let secondsRange = 1.0...60.0
    static let interval: Duration = .milliseconds(500)
    /// The note a launch without the option carries: the limit, and the option.
    static let note = "The app may not be in front yet: launch returns once Apple's tool has started it. Add --wait-front to wait until the foreground application is the launched process."
    /// Those of `wait`: an answer, not a malfunction.
    static let timeoutExitCode = AccessibilityWait.timeoutExitCode

    let seconds: Double

    init(seconds text: String?) throws {
        guard let text else { seconds = Self.defaultSeconds; return }
        guard let value = Double(text), value.isFinite, Self.secondsRange.contains(value) else {
            throw CommandFailure.usage("\(Self.secondsOption) must be a number of seconds in 1...60. Nothing was launched.")
        }
        seconds = value
    }

    /// The launched process from Apple's tool's output: simctl's
    /// `<bundle>: <pid>` line, or devicectl's `result.process.processIdentifier`.
    static func launchedPID(_ data: Data, bundle: String) -> Int32? {
        if let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] {
            let process = (root["result"] as? [String: Any])?["process"] as? [String: Any]
            return (process?["processIdentifier"] as? NSNumber).flatMap { Int32(exactly: $0.intValue) }.flatMap { $0 > 0 ? $0 : nil }
        }
        return AppConsole.launchedPID(data, bundle: bundle)
    }

    /// A launch without the option: its output as before, with the note. A
    /// JSON object gains `note`; simctl's text gains it as a last line.
    static func noted(_ data: Data) -> Data {
        if var root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] {
            root["note"] = note
            if let encoded = try? ReceiptSeconds.data(root) { return encoded }
        }
        let text = String(decoding: data, as: UTF8.self)
        return Data((text + (text.hasSuffix("\n") || text.isEmpty ? "" : "\n") + "note: \(note)\n").utf8)
    }

    /// One look: which process is in front and whether it is the launched one.
    struct Look: Equatable {
        let pid: Int32
        let selection: String
        let inFront: Bool
        let hostedBy: Int32?

        init(pid: Int32, selection: String, inFront: Bool, hostedBy: Int32? = nil) {
            self.pid = pid; self.selection = selection; self.inFront = inFront; self.hostedBy = hostedBy
        }

        init(_ data: Data) throws {
            guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let application = root["application"] as? [String: Any], let pid = (application["pid"] as? NSNumber)?.int32Value,
                  let front = root["front"] as? [String: Any], let inFront = front["inFront"] as? Bool else {
                throw CommandFailure(.internal, "The front check's answer has no application or front.", inputSent: .none)
            }
            self.init(pid: pid, selection: application["selection"] as? String ?? "", inFront: inFront,
                      hostedBy: (front["hostedBy"] as? NSNumber)?.int32Value)
        }
    }

    /// Looks until the launched process is in front, the bound passes, or a
    /// look fails; the receipt carries the launch's own output under `launch`.
    func run<C: Clock>(launch data: Data, platform: Target.Platform, device: String, bundle: String,
                       look: (Int32) async throws -> Look, clock: C,
                       isolation: isolated (any Actor)? = #isolation) async throws -> CommandOutput where C.Duration == Duration {
        var receipt: [String: Any] = ["operation": "launch", "platform": platform.rawValue, "device": device, "bundleId": bundle,
            "launch": (try? JSONSerialization.jsonObject(with: data)) ?? String(decoding: data, as: UTF8.self)]
        var front: [String: Any] = ["timeoutSeconds": seconds, "intervalSeconds": Self.seconds(Self.interval),
            "readOnly": true, "deviceLease": "not taken (observation)"]
        func finish(_ status: String, exit: Int32) throws -> CommandOutput {
            front["status"] = status
            receipt["front"] = front
            receipt["status"] = status
            return CommandOutput(data: try ReceiptSeconds.data(receipt), exitCode: exit)
        }
        guard let pid = Self.launchedPID(data, bundle: bundle) else {
            receipt["pid"] = NSNull()
            front["inFront"] = false
            front["reason"] = "Apple's tool did not report the launched process's ID, so it cannot be looked for. The app was launched; read a tree before acting on it."
            return try finish("front-unknown", exit: 1)
        }
        receipt["pid"] = Int(pid)
        let start = clock.now
        let deadline = start.advanced(by: .milliseconds(Int64((seconds * 1000).rounded())))
        var polls = 0
        var last: Look?
        var observed: [Int32] = []
        while true {
            try Task.checkCancellation()
            polls += 1
            do {
                last = try await look(pid)
            } catch let failure as CommandFailure {
                // No look can be made here: say why, without failing the launch.
                front["polls"] = polls
                front["inFront"] = false
                front["elapsedSeconds"] = ReceiptSeconds.value(start.duration(to: clock.now))
                front["reason"] = "The foreground application could not be read, so whether the app is in front is unknown; the app was launched. \(failure.description)"
                if let last { front["observedPid"] = Int(last.pid) }
                return try finish("front-unknown", exit: 1)
            }
            front["polls"] = polls
            front["observedPid"] = Int(last!.pid)
            front["selection"] = last!.selection
            // The distinct foreground processes seen, in order (bounded).
            if !observed.contains(last!.pid), observed.count < 16 { observed.append(last!.pid) }
            front["processesObserved"] = observed.map(Int.init)
            if last!.inFront {
                if let host = last!.hostedBy { front["hostedBy"] = Int(host) }
                front["inFront"] = true
                front["elapsedSeconds"] = ReceiptSeconds.value(start.duration(to: clock.now))
                return try finish("in-front", exit: 0)
            }
            let now = clock.now
            if now >= deadline {
                front["inFront"] = false
                front["elapsedSeconds"] = ReceiptSeconds.value(start.duration(to: now))
                front["reason"] = "The launched process (\(pid)) was not the foreground application within \(Self.format(seconds)) s; the last look found \(last!.pid). The app was launched."
                return try finish("timed-out", exit: Self.timeoutExitCode)
            }
            try await clock.sleep(until: min(now.advanced(by: Self.interval), deadline), tolerance: nil)
        }
    }

    var plan: [String: Any] {
        ["timeoutSeconds": seconds, "intervalSeconds": Self.seconds(Self.interval), "deviceLease": "not taken (observation)",
         "timeoutExitCode": Int(Self.timeoutExitCode),
         "execution": "After the launch, read the launched process's ID from Apple's tool's output, then look every \(Self.format(Self.seconds(Self.interval))) s, read-only, at the foreground application, selected as a tree without --pid selects it (the frontmost application on a simulator; on a device the display-centre process, or a frontmost application that does not fill the display; or a process the launched one hosts), until it is the launched process or \(Self.format(seconds)) s pass (exit \(Self.timeoutExitCode)). A look that cannot be made ends the wait with status front-unknown (exit 1); the app is launched either way. No input. Nothing is queried by this dry run."]
    }

    static func seconds(_ duration: Duration) -> Double {
        let components = duration.components
        return ((Double(components.seconds) + Double(components.attoseconds) / 1e18) * 1000).rounded() / 1000
    }

    private static func format(_ value: Double) -> String { String(format: "%g", value) }
}
