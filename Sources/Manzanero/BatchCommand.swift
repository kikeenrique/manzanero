import Foundation

/// `batch`: several existing commands for one device in one call, run in the
/// order given. Every step is parsed by the same parser as a single command,
/// before anything runs, so a mistake in a later step sends nothing. Each
/// step then runs exactly as it would alone, with its own lease, handoff
/// pause and quarantine check; the batch stops at the first step that fails
/// or answers a non-zero exit code, and never repeats a step.
struct BatchCommand: Sendable, Equatable {
    let target: Target
    /// The steps as given, without a target.
    let steps: [[String]]
    /// The same steps parsed for `target`, in the same order.
    let requests: [CommandRequest]
    /// The batch's holds (`hold` ... `release`), in order; at most one is
    /// down at a time.
    let holds: [HoldSpan]
    /// The batch's hardware keyboards (`settings --hardware-keyboard on` ...
    /// `off`), in order; at most one is on at a time.
    let keyboards: [HardwareKeyboardSpan]

    static let maximumSteps = 30
    static let usage = "batch takes a JSON array of 1...\(maximumSteps) steps, each an array of the words of one command without its target, for example '[[\"tap\",\"0.5\",\"0.5\"],[\"wait\",\"--id\",\"done\"]]'."
    /// Options the batch supplies or that make no sense inside it.
    static let refusedOptions = ["--device", "--simulator", "--dry-run", ErrorFormat.option]

    init(target: Target, json: String) throws {
        guard json.utf8.count <= 262_144, let data = json.data(using: .utf8),
              let steps = (try? JSONSerialization.jsonObject(with: data)) as? [[String]],
              (1...Self.maximumSteps).contains(steps.count), steps.allSatisfy({ !$0.isEmpty }) else {
            throw CommandFailure.usage(Self.usage)
        }
        try self.init(target: target, steps: steps)
    }

    init(target: Target, steps: [[String]]) throws {
        guard (1...Self.maximumSteps).contains(steps.count) else { throw CommandFailure.usage(Self.usage) }
        let option = (target.platform == .simulator ? "--simulator=" : "--device=") + target.identifier
        var requests: [CommandRequest] = []
        for (index, step) in steps.enumerated() {
            let number = index + 1
            // Words after `--` are operands, so only the options before it count.
            let options = step.prefix { $0 != "--" }
            guard !step.isEmpty, !options.contains(where: { word in Self.refusedOptions.contains { word == $0 || word.hasPrefix($0 + "=") } }) else {
                throw CommandFailure.usage("batch step \(number) must be one command without --device, --simulator, --dry-run or \(ErrorFormat.option): the batch supplies them. Nothing was run.")
            }
            // The target goes before `--`, so operands after it stay operands.
            let split = step.firstIndex(of: "--") ?? step.endIndex
            let arguments = Array(step[..<split]) + [option] + Array(step[split...])
            let request: CommandRequest
            do {
                request = try CLI.invocation(arguments).request
            } catch let failure as CommandFailure {
                throw CommandFailure(failure.code, "batch step \(number) (\(step[0])): \(failure.description) Nothing was run.", inputSent: .none)
            }
            if case .batch = request { throw CommandFailure.usage("batch step \(number): a batch cannot hold another batch. Nothing was run.") }
            if case .pair = request { throw CommandFailure.usage("batch step \(number): pair waits for a PIN and runs on its own, not inside a batch. Nothing was run.") }
            if case .frames(let frames) = request, frames.standardOutput {
                throw CommandFailure.usage("batch step \(number): frames --stdout writes pictures to standard output, which carries the batch's receipt; save them to a directory instead. Nothing was run.")
            }
            // Its only stop is a signal, which ends the whole batch, so the
            // steps after it would never run.
            if case .record(let recording) = request, recording.openEnded {
                throw CommandFailure.usage("batch step \(number): record without seconds runs until a signal, which would end the batch; give it seconds. Nothing was run.")
            }
            if case .handoff = request { throw CommandFailure.usage("batch step \(number): handoff waits for a person and runs on its own, not inside a batch. Nothing was run.") }
            if case .hardwareKeyboard(let keyboard) = request, keyboard.seconds != nil {
                throw CommandFailure.usage("batch step \(number): \(HardwareKeyboardCommand.notInBatch) Nothing was run.")
            }
            guard let addressed = request.addressed, addressed.device == target.identifier, addressed.platform == target.platform.rawValue else {
                throw CommandFailure.usage("batch step \(number) (\(step[0])) does not act on the batch's device. Nothing was run.")
            }
            requests.append(request)
        }
        self.target = target
        self.steps = steps
        self.requests = requests
        holds = try Self.holds(steps: steps, requests: requests)
        keyboards = try Self.keyboards(requests: requests)
    }

    /// Checks the batch's hardware-keyboard steps before anything runs: one
    /// on at a time, and an off only after an on.
    private static func keyboards(requests: [CommandRequest]) throws -> [HardwareKeyboardSpan] {
        var spans: [HardwareKeyboardSpan] = []
        var open: Int?
        for (index, request) in requests.enumerated() {
            let number = index + 1
            switch request.hardwareKeyboardSwitch {
            case true?:
                if let open {
                    throw CommandFailure.usage("batch step \(number): settings --hardware-keyboard on while the one of step \(spans[open].step) is still on. Switch it off first. Nothing was run.")
                }
                spans.append(HardwareKeyboardSpan(step: number))
                open = spans.count - 1
            case false?:
                guard let current = open else {
                    throw CommandFailure.usage("batch step \(number): settings --hardware-keyboard off without an on before it in the batch; it ends that on. (On a simulator, run off alone to switch off a setting left on.) Nothing was run.")
                }
                spans[current].offStep = number
                open = nil
            case nil:
                if let open { spans[open].stepsWhileOn.append(number) }
            }
        }
        return spans
    }

    /// The hardware keyboard a step runs under, if any (1-based).
    func keyboard(containing step: Int) -> HardwareKeyboardSpan? {
        keyboards.first { $0.stepsWhileOn.contains(step) }
    }

    /// Checks the batch's holds and touch steps inside them before anything
    /// runs: one hold at a time, a release only after a hold, and at most
    /// four contacts for a touch step merged beside the held one.
    private static func holds(steps: [[String]], requests: [CommandRequest]) throws -> [HoldSpan] {
        var holds: [HoldSpan] = []
        var open: Int?
        for (index, request) in requests.enumerated() {
            let number = index + 1
            switch request {
            case .hold(let hold):
                if let open {
                    throw CommandFailure.usage("batch step \(number): hold while the hold of step \(holds[open].step) is still down. One hold at a time: release it first. Nothing was run.")
                }
                holds.append(HoldSpan(step: number, x: hold.x, y: hold.y))
                open = holds.count - 1
            case .release:
                guard let current = open else {
                    throw CommandFailure.usage("batch step \(number): release without a hold before it. Nothing was run.")
                }
                holds[current].releaseStep = number
                open = nil
            default:
                guard let current = open else { continue }
                // Its drags are touches of their own, outside the held stream.
                if case .slider = request {
                    throw CommandFailure.usage("batch step \(number): slider drags with a contact of its own and cannot run while the contact of step \(holds[current].step) is held. Nothing was run.")
                }
                if case .tapIfHidden = request {
                    throw CommandFailure.usage("batch step \(number): press \(TapIfHiddenCommand.option) taps with a contact of its own and cannot run while the contact of step \(holds[current].step) is held. Nothing was run.")
                }
                if case .elementGesture(let gesture) = request {
                    throw CommandFailure.usage("batch step \(number): \(gesture.operation) by element touches with a contact of its own and cannot run while the contact of step \(holds[current].step) is held; its coordinate form joins the hold. Nothing was run.")
                }
                holds[current].stepsWhileHeld.append(number)
                guard let input = request.holdTouch else { continue }
                let segment = try HoldSegment(input)
                guard segment.contactCount <= HoldStep.maximumExtraContacts else {
                    throw CommandFailure.usage("batch step \(number) (\(steps[index][0])) uses \(segment.contactCount) contacts while the contact of step \(holds[current].step) is held; the digitizer takes five, so at most \(HoldStep.maximumExtraContacts) beside a hold. Nothing was run.")
                }
                holds[current].mergedSteps.append(number)
                holds[current].contactSlots = max(holds[current].contactSlots, segment.contactCount + 1)
            }
        }
        return holds
    }

    /// The hold a step runs inside, if any (1-based step numbers).
    func hold(containing step: Int) -> HoldSpan? {
        holds.first { $0.stepsWhileHeld.contains(step) }
    }

    /// The batch's own receipt. `results` holds one entry per step that ran.
    /// With holds, `holds` describes each one (the plan in a dry run), and
    /// `holdFailed` says that a release at the end of the batch was not
    /// confirmed although every step succeeded.
    static func receipt(_ batch: BatchCommand, results: [[String: Any]], failedStep: Int?, dryRun: Bool,
                        holds: [[String: Any]] = [], holdFailed: Bool = false, keyboards: [[String: Any]] = [],
                        keyboardFailed: Bool = false) -> [String: Any] {
        var receipt: [String: Any] = ["operation": "batch", "platform": batch.target.platform.rawValue, "device": batch.target.identifier,
            "stepCount": batch.steps.count, "completedSteps": failedStep.map { $0 - 1 } ?? results.count,
            "status": failedStep == nil && !holdFailed && !keyboardFailed ? (dryRun ? "planned" : "completed") : "failed",
            "failedStep": failedStep.map { $0 as Any } ?? NSNull(), "steps": results,
            "notRun": batch.steps.dropFirst(results.count).map { $0 as Any }]
        if failedStep != nil {
            receipt["note"] = "The batch stopped at the failed step. Earlier steps took effect and are not undone; no step is repeated. Inspect the device before continuing."
        }
        if !batch.holds.isEmpty {
            receipt["holds"] = holds
            if batch.holds.contains(where: { $0.releaseStep == nil }) {
                receipt["holdNote"] = "A hold without a release step is released when the batch ends."
            }
        }
        if !batch.keyboards.isEmpty {
            receipt["hardwareKeyboard"] = keyboards
            if batch.keyboards.contains(where: { $0.offStep == nil }) {
                receipt["hardwareKeyboardNote"] = "A hardware keyboard without an off step is switched off when the batch ends."
            }
        }
        if keyboardFailed {
            receipt["note"] = "Every step ran, but the hardware keyboard on at the end of the batch could not be switched off (see hardwareKeyboard): it may still be on."
        }
        if holdFailed {
            receipt["note"] = "Every step ran, but the release of a hold at the end of the batch was not confirmed: a contact may still be down. Inspect the device before continuing."
        }
        return receipt
    }

    /// A step's output: the JSON a command printed, or its text.
    static func output(_ data: Data) -> Any {
        (try? JSONSerialization.jsonObject(with: data)) ?? String(decoding: data, as: UTF8.self)
    }
}
