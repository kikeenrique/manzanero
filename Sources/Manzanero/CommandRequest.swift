import Foundation

/// One operation, typed: what a parsed command line asks the command service
/// to run. Each case wraps the operation's own validated type, so building a
/// request is where operands are checked, before any device is contacted.
enum CommandRequest: Sendable, Equatable {
    /// Physical input and accessibility in process (`DirectPhysical*`).
    case physicalInput(CoreDeviceInput)
    /// Simulator input and accessibility in process (`DirectSimulator*`).
    case simulatorInput(SimulatorInput)
    case mediaStatus(device: String)
    case readiness(device: String)
    /// `battery`: a device's battery from its lockdown values.
    case battery(BatteryCommand)
    /// `storage`: a device's storage from its lockdown values.
    case storage(StorageCommand)
    /// `diagnostics battery`: a device's battery facts from the one fixed
    /// read its diagnostics relay is sent (`BatteryDiagnosticsCommand`).
    case batteryDiagnostics(BatteryDiagnosticsCommand)
    /// `web pages`: a simulator's inspectable web pages (`WebPagesCommand`).
    case webPages(WebPagesCommand)
    /// `web read`: fixed reads of one page through the Web Inspector (`WebReadCommand`).
    case webRead(WebReadCommand)
    case handoff(HandoffCommand)
    case screen(ScreenCommand)
    case record(RecordingCommand)
    /// `frames`: native video frames saved as JPEG files (physical).
    case frames(FramesCommand)
    /// `detect-layout`: a probe typed into a named field and read back.
    case detectLayout(LayoutDetectionCommand)
    /// `clear-quarantine`: remove this Mac's mark that an earlier input may
    /// have left something held on the device. Sends the device nothing.
    case clearQuarantine(Target)
    /// `pair`: a pairing of the tool's own with a physical device.
    case pair(PairCommand)
    case buildRun(BuildRunCommand)
    case diagnostics(AppDiagnosticsCommand)
    /// `crashes`: the Mac's crash reports of named processes in a window,
    /// grouped (`CrashesCommand`). It reads files on the Mac only, so it
    /// addresses no device, even with a simulator target.
    case crashes(CrashesCommand)
    /// A `devicectl` or `simctl` wrapper.
    case tool(DeviceOperation)
    /// `clipboard --set` or `--text-file`: text put on the clipboard (`ClipboardWriteCommand`).
    case clipboardWrite(ClipboardWriteCommand)
    /// Simulator `displays` and `screenshot` with a display choice.
    case simulatorDisplay(SimulatorDisplayRequest)
    case decodeArchive(path: String)
    case ocr(path: String)
    /// `devices`; the filter applies to simulators only.
    case devices(simulators: Bool, filter: SimulatorFilter = SimulatorFilter())
    /// `create-simulator`: `simctl create`, addressing no device yet.
    case createSimulator(name: String, type: String, runtime: String?)
    case doctor
    /// The keyboard layouts `type` accepts, read from this Mac.
    case keyboardLayouts
    /// `batch`: several commands for one device, in order.
    case batch(BatchCommand)
    /// `hold <x> <y>`: a batch step that keeps one contact down (`HoldStep`).
    case hold(HoldStep)
    /// `release`: the batch step that lifts the hold before it.
    case release(Target)
    /// `remote <button> --report-focus`: the press, then a fresh tree whose
    /// focused node goes into the press's receipt (`RemoteFocusReport`).
    indirect case reportingFocus(press: CommandRequest, tree: CommandRequest)
    /// `scrub --to <time>`: Apple's player moved to a time (`PlayerScrub`).
    case scrub(ScrubCommand)
    /// `fill`: a field pressed, emptied, given text and read back (`FillCommand`).
    indirect case fill(FillCommand)
    /// `slider <percent>`: a slider dragged to a value and read back (`SliderCommand`).
    case slider(SliderCommand)
    /// `press --tap-if-hidden`: the press's guards read, then a tap at the
    /// element's frame centre (`TapIfHiddenCommand`).
    indirect case tapIfHidden(TapIfHiddenCommand)
    /// `long-press`, `double-tap`, `multi-tap`, `swipe` or `drag` by
    /// element: every press guard read, then the gesture at the element's
    /// frame centre (`ElementGestureCommand`).
    indirect case elementGesture(ElementGestureCommand)
    /// `settings --hardware-keyboard` held for a while: on a device always,
    /// on a simulator in its timed form (`HardwareKeyboardCommand`).
    case hardwareKeyboard(HardwareKeyboardCommand)
    /// `tree --compact`: the tree read as usual, then shown in the compact
    /// view (`CompactTree`). Only the `tree` command builds it; no lookup
    /// reads a tree through it.
    indirect case compactTree(CommandRequest)
}

/// A wrapped Apple tool invocation and the operation it implements.
struct DeviceOperation: Sendable, Equatable {
    let platform: Target.Platform
    let device: String
    /// The operation's internal name; app-data and report operations keep
    /// `files`, `pull`, `push`, `reports` and `report`.
    let operation: String
    let command: DeviceCommand
    /// Physical `terminate <bundle>`: the bundle whose one running process
    /// is resolved just before the terminate runs.
    private(set) var bundleToResolve: String?

    init(_ target: Target, _ operation: String, _ operands: [String] = []) throws {
        platform = target.platform
        device = target.identifier
        self.operation = operation
        command = try DeviceCommand.plan(physical: target.platform == .physical, device: target.identifier, operation: operation, operands: operands)
        if command.arguments.contains(DeviceCommand.resolvedPIDPlaceholder) { bundleToResolve = operands.first }
        if operation == "launch" { launchBundle = operands.first }
    }

    /// `launch`: the bundle it launches, and `--wait-front`'s bound when given.
    private(set) var launchBundle: String?
    private(set) var waitFront: LaunchFront?

    /// `launch` with arguments, environment, language, locale, a relaunch
    /// or a wait until the app is in front.
    init(_ target: Target, launch bundle: String, options: LaunchOptions, waitFront: LaunchFront? = nil) throws {
        platform = target.platform
        device = target.identifier
        operation = "launch"
        command = try DeviceCommand.launch(physical: target.platform == .physical, device: target.identifier, bundle: bundle, options: options)
        launchBundle = bundle
        self.waitFront = waitFront
    }


    /// devicectl operations that first check Developer Mode.
    var needsPreflight: Bool {
        platform == .physical && (["launch", "terminate", "processes", "open-url", "screenshot"] + DeviceSettings.operations).contains(operation)
    }
}

extension CommandRequest {
    /// Input or accessibility on either platform; `operation` is the internal
    /// name (`press-id`, `wait-label`, `set-value-id` and so on).
    static func input(_ target: Target, _ operation: String, _ operands: [String] = []) throws -> Self {
        switch target.platform {
        case .physical: .physicalInput(try CoreDeviceInput.validated(device: target.identifier, operation: operation, operands: operands))
        case .simulator: .simulatorInput(try SimulatorInput(device: target.identifier, operation: operation, operands: operands))
        }
    }

    /// The device a request addresses: platform, identifier and operation, as
    /// the handoff pause and the read-only rule see it.
    var addressed: (platform: String, device: String, operation: String)? {
        switch self {
        case .physicalInput(let input): ("physical", input.device, input.operation)
        case .simulatorInput(let input): ("simulator", input.device, input.operation)
        case .mediaStatus(let device): ("physical", device, "media-status")
        case .readiness(let device): ("physical", device, "readiness")
        case .battery(let battery): ("physical", battery.device, BatteryCommand.operation)
        case .storage(let storage): ("physical", storage.device, StorageCommand.operation)
        case .batteryDiagnostics(let diagnostics): ("physical", diagnostics.device, BatteryDiagnosticsCommand.operation)
        case .webPages(let web): ("simulator", web.device, WebPagesCommand.operation)
        case .webRead(let web): ("simulator", web.device, WebReadCommand.operation)
        case .handoff(let handoff): (handoff.platform, handoff.device, "handoff")
        case .screen(let screen): (screen.platform, screen.device, "screen")
        case .record(let recording): (recording.physical ? "physical" : "simulator", recording.device, "record")
        case .frames(let frames): ("physical", frames.device, "frames")
        case .detectLayout(let detection): (detection.platform.rawValue, detection.device, "detect-layout")
        case .clearQuarantine(let target): (target.platform.rawValue, target.identifier, DeviceQuarantine.operation)
        case .pair(let pair): ("physical", pair.device, PairCommand.operation)
        case .buildRun(let build): (build.physical ? "physical" : "simulator", build.device, "build-run")
        case .diagnostics(let diagnostics): (diagnostics.physical ? "physical" : "simulator", diagnostics.device, diagnostics.operation)
        case .tool(let tool): (tool.platform.rawValue, tool.device, tool.operation)
        case .clipboardWrite(let write): (write.target.platform.rawValue, write.device, ClipboardWriteCommand.operation)
        case .simulatorDisplay(let display): ("simulator", display.device, display.operation)
        case .batch(let batch): (batch.target.platform.rawValue, batch.target.identifier, "batch")
        case .hold(let hold): (hold.simulator ? "simulator" : "physical", hold.device, HoldStep.operation)
        case .release(let target): (target.platform.rawValue, target.identifier, HoldStep.releaseOperation)
        case .reportingFocus(let press, _): press.addressed
        case .compactTree(let tree): tree.addressed
        case .scrub(let scrub): (scrub.target.platform.rawValue, scrub.target.identifier, ScrubCommand.operation)
        case .fill(let fill): (fill.target.platform.rawValue, fill.target.identifier, FillCommand.operation)
        case .slider(let slider): (slider.target.platform.rawValue, slider.target.identifier, SliderCommand.operation)
        case .tapIfHidden(let tap): (tap.target.platform.rawValue, tap.target.identifier, "press")
        case .elementGesture(let gesture): (gesture.target.platform.rawValue, gesture.target.identifier, gesture.operation)
        case .hardwareKeyboard(let keyboard): (keyboard.target.platform.rawValue, keyboard.target.identifier, HardwareKeyboardCommand.operation)
        case .decodeArchive, .ocr, .devices, .createSimulator, .doctor, .keyboardLayouts, .crashes: nil
        }
    }

    /// Commands that only read from the device (or touch no device at all).
    /// Their failures cannot have sent input. Any other command is not
    /// assumed read-only.
    var isReadOnly: Bool {
        // A batch is read-only only when every step is.
        if case .batch(let batch) = self { return batch.requests.allSatisfy(\.isReadOnly) }
        guard let addressed else { return true }
        return (CommandService.observationOperations + ["media-status", DeviceQuarantine.operation]).contains(addressed.operation)
    }

    /// True for a command a signal ends normally (`record` without seconds):
    /// its receipt is printed and its exit status kept, not 130/143.
    var signalStopsCommand: Bool {
        if case .record(let recording) = self { return recording.openEnded }
        return false
    }

    /// Operations that own a child process, send input or (`frames`) save
    /// work as they go run under the CLI's signal scope (`CLIInputSignals`):
    /// SIGINT/SIGTERM cancel them and wait for cleanup. The value names what
    /// is stopped in the diagnostic.
    var signalContext: String? {
        switch self {
        case .diagnostics(.logs), .diagnostics(.console): "app output capture"
        case .simulatorInput: "simulator input"
        case .hold(let hold) where hold.simulator: "simulator input"
        case .physicalInput, .hold, .release: "physical input"
        case .frames: "frame capture"
        // The in-process recording owns a stream on the device. Outside the
        // scope an interrupt ended the process at once and left the stream
        // running (the Apple TV 4K, 2026-11-21); inside it the loop stops
        // its own stream and releases the tunnel, as `frames` does.
        case .record(let recording) where recording.physical && recording.native && !recording.openEnded: "native recording"
        // An open-ended recording ends by the signal; a simulator's recorder
        // is a child process that an interrupt stops so that it finishes the
        // movie, which is then kept.
        case .record(let recording) where recording.openEnded || !recording.physical: CLIInputSignals.recordingContext
        case .detectLayout: "layout detection"
        case .batch(let batch): batch.requests.contains { $0.signalContext != nil } ? "batch" : nil
        case .reportingFocus(let press, _): press.signalContext
        case .compactTree(let tree): tree.signalContext
        case .scrub(let scrub): scrub.target.platform == .simulator ? "simulator input" : "physical input"
        case .fill(let fill): fill.target.platform == .simulator ? "simulator input" : "physical input"
        case .slider(let slider): slider.target.platform == .simulator ? "simulator input" : "physical input"
        case .tapIfHidden(let tap): tap.target.platform == .simulator ? "simulator input" : "physical input"
        case .elementGesture(let gesture): gesture.target.platform == .simulator ? "simulator input" : "physical input"
        // It owns a connection (or a simulator's setting) until it ends: an
        // interrupt must let it go before the process exits.
        case .hardwareKeyboard: "hardware keyboard"
        // It owns a session to a page: an interrupt closes it
        // (`_rpc_forwardDidClose:`) before the process exits.
        case .webRead: "web inspector session"
        // It owns xcodebuild. Outside the scope an interrupt ended the tool
        // at once and left xcodebuild building to its end (2026-11-28);
        // inside it the build is stopped, and a step already sent to the
        // device finishes before the command ends.
        // `CLIInputSignals.interruptedText` gives it its own wording.
        case .buildRun: CLIInputSignals.buildRunContext
        default: nil
        }
    }

    /// A batch's hardware-keyboard switch: true for `settings
    /// --hardware-keyboard on`, false for `off`, on either platform; nil for
    /// any other step, the timed form included.
    var hardwareKeyboardSwitch: Bool? {
        switch self {
        case .hardwareKeyboard(let keyboard) where keyboard.seconds == nil: keyboard.on
        case .simulatorInput(let input) where input.operation == SimulatorHardwareKeyboard.operation: input.operands.first == "on"
        default: nil
        }
    }

    /// A touch step's input, on either platform, which a hold takes into its
    /// stream (`HoldSegment.handles`); nil for any other step.
    var holdTouch: CoreDeviceInput? {
        switch self {
        case .physicalInput(let input) where HoldSegment.handles(input): input
        case .simulatorInput(let input) where HoldSegment.handles(input.coreDeviceInput): input.coreDeviceInput
        default: nil
        }
    }

    /// The accessibility tree of the foreground application. Without
    /// `maxNodes` it is whole or refused, as a command that looks an element
    /// up in it needs; `screen` passes the default bound and shows a larger
    /// tree in part.
    static func tree(platform: String, device: String, maxNodes: Int? = nil) throws -> Self {
        try input(Target(platform: platform == "simulator" ? .simulator : .physical, identifier: device), "tree",
                  TreeBound.operands(pid: nil, maxNodes: maxNodes))
    }
}
