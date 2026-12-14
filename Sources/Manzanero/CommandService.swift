import Foundation

struct CommandOutput: Sendable {
    let data: Data
    var exitCode: Int32 = 0
    /// Lines for a person, which the CLI prints on stderr after the output;
    /// the same facts are in `data`.
    var note: String?
    /// `frames --stdout`: standard output already carried the pictures, so
    /// the CLI prints `data`, the receipt, on standard error.
    var receiptOnStandardError = false
}

/// CLI and MCP share validation, backend selection, and execution. Synchronous
/// actions serialize here; asynchronous observations/recording can interleave.
actor CommandService {
    // Device operations block: child processes, XPC replies and timed input
    // schedules. Running them on the shared cooperative pool would hold one of
    // its few threads for a whole gesture or query and starve unrelated work,
    // such as the MCP server's request handling. This actor therefore runs on a
    // thread of its own queue; `Task.isCancelled` still reaches its callbacks.
    private let queue = DispatchSerialQueue(label: "manzanero.command-service")
    nonisolated var unownedExecutor: UnownedSerialExecutor { queue.asUnownedSerialExecutor() }

    private let runner = ToolRunner()
    private let readinessQuery: @Sendable (String) throws -> Data
    private let uiReadinessQuery: @Sendable (DeviceCommand) throws -> Data
    private var pendingHandoffs: Set<DeviceTarget> = []
    private let leases: DeviceLeaseRegistry
    private let simulator: SimulatorEnvironment

    init(leases: DeviceLeaseRegistry = .shared, simulator: SimulatorEnvironment = .live, readinessQuery: @escaping @Sendable (String) throws -> Data = { device in
        let plan = try DeviceCommand.plan(physical: true, device: device, operation: "details")
        return try ToolRunner().run(plan.arguments + ["--quiet"])
    }, uiReadinessQuery: @escaping @Sendable (DeviceCommand) throws -> Data = { plan in
        try ToolRunner().run(plan.arguments, executable: plan.executable, timeout: 15)
    }, handoffWatchPause: Duration = .seconds(2), connectionState: @escaping @Sendable () throws -> Data = StaleDeviceConnection.liveDump,
       tunnelLinks: @escaping @Sendable () -> [String: String] = DeviceTunnelLinks.live,
       inspector: @escaping InspectorRoute.Open = InspectorRoute.live, holdTransport: HoldTransport = .live,
       simulatorHoldTransport: HoldTransport = .simulator, keyboardService: KeyboardServiceTransport = .live,
       keyboardWait: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) },
       screenRecordingSubcommand: @escaping ScreenRecordingSubcommand.Lookup = ScreenRecordingSubcommand.live) {
        self.screenRecordingSubcommand = screenRecordingSubcommand
        self.keyboardService = keyboardService
        self.keyboardWait = keyboardWait
        self.inspector = inspector
        self.holdTransport = holdTransport
        self.simulatorHoldTransport = simulatorHoldTransport
        self.connectionState = connectionState
        self.tunnelLinks = tunnelLinks
        self.leases = leases
        self.simulator = simulator
        self.readinessQuery = readinessQuery
        self.uiReadinessQuery = uiReadinessQuery
        self.handoffWatchPause = handoffWatchPause
    }

    /// The devicectl recorder's name, read from the selected devicectl's help.
    private let screenRecordingSubcommand: ScreenRecordingSubcommand.Lookup
    /// The pause between two looks at the device while a handoff watches it.
    private let handoffWatchPause: Duration
    /// remoted's state dump, read only after a query has timed out.
    private let connectionState: @Sendable () throws -> Data
    /// Opens the audit server behind the accessibility shim, for a press
    /// on an Apple TV.
    private let inspector: InspectorRoute.Open
    /// The devices usbmuxd lists, for `devices`.
    private let tunnelLinks: @Sendable () -> [String: String]
    /// Runs a `hold` step's live digitizer stream, on a device or a simulator.
    private let holdTransport: HoldTransport
    private let simulatorHoldTransport: HoldTransport
    /// A device's keyboard service for `settings --hardware-keyboard`.
    private let keyboardService: KeyboardServiceTransport
    /// The foreground hardware keyboard's wait, in slices.
    private let keyboardWait: @Sendable (Duration) async throws -> Void

    private nonisolated func staleConnection(_ failure: CommandFailure) -> CommandFailure {
        StaleDeviceConnection.annotate(failure, dump: connectionState)
    }

    private func readiness(_ device: String) throws -> DeviceReadiness {
        guard !device.isEmpty, !device.hasPrefix("-") else { throw CommandFailure.usage("Provide a valid device identifier.") }
        return try DeviceReadiness.decode(readinessQuery(device), device: device)
    }

    private func preflight(_ device: String, operation: String) throws {
        let report: DeviceReadiness
        do { report = try readiness(device) }
        catch {
            // Not fatal: the Apple tool that runs next enforces its own prerequisites.
            FileHandle.standardError.write(Data("Unable to determine CoreDevice readiness: \(CommandFailure.sentence("\(error)")) The selected backend will enforce its own prerequisites.\n".utf8))
            return
        }
        try report.requireDeveloperMode(operation: operation)
    }

    /// A command line in the CLI's grammar, parsed by the CLI's parser: how MCP
    /// tools run. `dryRun` adds to a parsed `--dry-run`. The environment never
    /// supplies the target.
    func run(_ arguments: [String], dryRun: Bool = false, allowInteractive: Bool = false,
             handoffConfirmation: (@Sendable (HandoffCommand) async throws -> HandoffStatus)? = nil) async throws -> CommandOutput {
        // A dry run asked for by the caller is parsed as one, so a
        // simulator's name is not looked up.
        let invocation = try CLI.invocation(arguments, dryRun: dryRun)
        return invocation.annotate(try await TextInput.$concealed.withValue(invocation.concealsText) {
            try await execute(invocation.request, dryRun: dryRun || invocation.dryRun, allowInteractive: allowInteractive,
                              handoffConfirmation: handoffConfirmation)
        })
    }

    func execute(_ request: CommandRequest, dryRun: Bool = false, allowInteractive: Bool = false,
                 handoffConfirmation: (@Sendable (HandoffCommand) async throws -> HandoffStatus)? = nil) async throws -> CommandOutput {
        do {
            return try await perform(request, dryRun: dryRun, allowInteractive: allowInteractive, handoffConfirmation: handoffConfirmation)
        } catch let failure as CommandFailure where dryRun {
            // A dry run never contacts a device, whatever stage failed; the
            // message is unchanged.
            throw failure.noInputSent()
        } catch let failure as CommandFailure {
            // A query that timed out may mean the stale connection, which a
            // retry prolongs; the failure then says so.
            let named = staleConnection(failure)
            // An observation sends the device nothing, whatever stage failed.
            throw request.isReadOnly ? named.noInputSent() : named
        }
    }

    /// The target's family as the element-placed touches refuse by it:
    /// `appleTV`, `appleWatch` or nil, read before anything is sent.
    private func family(_ target: Target) -> () async throws -> String? {
        let lookup = simulator.lookup, details = readinessQuery
        return {
            do {
                if target.platform == .simulator {
                    let info = try lookup(target.identifier)
                    return info.isAppleTV ? "appleTV" : info.isAppleWatch ? "appleWatch" : nil
                }
                return AppleTVRemote.deviceType(try details(target.identifier))
            } catch let failure as CommandFailure { throw failure.noInputSent() }
        }
    }

    private func perform(_ request: CommandRequest, dryRun: Bool, allowInteractive: Bool,
                         handoffConfirmation: (@Sendable (HandoffCommand) async throws -> HandoffStatus)?) async throws -> CommandOutput {
        try Task.checkCancellation()
        switch request {
        case .mediaStatus(let device):
            if dryRun {
                return try json(["backend": "coredevice-direct", "operation": "media-status", "readOnly": true,
                    "execution": "Read native Apple media support/status only; no stream start/stop, negotiation or decoding."])
            }
            return CommandOutput(data: try NativeMediaInspection.execute(device: device, query: { plan in
                try self.runner.run(plan.arguments, executable: plan.executable, timeout: 20)
            }))
        case .decodeArchive(let path):
            if dryRun { return try json(["backend": "foundation", "operation": "decode-ax-archive", "path": path, "execution": "In-process structural inspection; no device query or helper executable."]) }
            return CommandOutput(data: try KeyedArchiveInspector.inspectFile(path))
        case .physicalInput(let native):
            return try await executePhysical(native, dryRun: dryRun)
        case .scrub(let scrub):
            if dryRun { return try json(scrub.plan) }
            try checkHandoffPause(request)
            let target = scrub.target
            let result = try await PlayerScrub.run(scrub, read: {
                PlayerPosition(tree: try await self.perform(.tree(platform: target.platform.rawValue, device: target.identifier),
                                                            dryRun: false, allowInteractive: false, handoffConfirmation: nil).data)
            }, press: { words in
                _ = try await self.perform(.input(target, "remote", words), dryRun: false, allowInteractive: false, handoffConfirmation: nil)
            })
            return CommandOutput(data: try ReceiptSeconds.data(result),
                                 exitCode: result["status"] as? String == "reached" ? 0 : 1)
        case .fill(let fill):
            if dryRun {
                var plans: [String: Any] = [:]
                let steps: [(String, CommandRequest?)] = [("set-value", fill.setValue), ("press", fill.press), ("select-all", fill.selectAll), ("type", fill.type)]
                for (name, step) in steps {
                    guard let step else { continue }
                    plans[name] = FillCommand.object(try await perform(step, dryRun: true, allowInteractive: false, handoffConfirmation: nil).data)
                }
                return try json(fill.plan(plans))
            }
            try checkHandoffPause(request)
            let target = fill.target
            let lookup = simulator.lookup, details = readinessQuery
            return try await fill.run(FillCommand.Steps(
                perform: { try await self.perform($0, dryRun: false, allowInteractive: false, handoffConfirmation: nil) },
                settle: { try await Task.sleep(for: FillCommand.settle) },
                isAppleWatch: {
                    do {
                        return target.platform == .simulator ? try lookup(target.identifier).isAppleWatch
                            : AppleTVRemote.deviceType(try details(target.identifier)) == "appleWatch"
                    } catch let failure as CommandFailure { throw failure.noInputSent() }
                }))
        case .slider(let slider):
            if dryRun { return try json(slider.plan) }
            try checkHandoffPause(request)
            return try await slider.run(SliderCommand.Steps(
                perform: { try await self.perform($0, dryRun: false, allowInteractive: false, handoffConfirmation: nil) },
                settle: { try await Task.sleep(for: SliderCommand.settle) }))
        case .tapIfHidden(let command):
            if dryRun {
                let locate = FillCommand.object(try await perform(command.locate, dryRun: true, allowInteractive: false, handoffConfirmation: nil).data)
                let tap = FillCommand.object(try await perform(try .input(command.target, "tap", ["0.5", "0.5"]), dryRun: true,
                                                               allowInteractive: false, handoffConfirmation: nil).data)
                return try json(command.plan(locate: locate, tap: tap))
            }
            try checkHandoffPause(request)
            return try await command.run(TapIfHiddenCommand.Steps(
                perform: { try await self.perform($0, dryRun: false, allowInteractive: false, handoffConfirmation: nil) },
                family: family(command.target)))
        case .elementGesture(let command):
            if dryRun {
                let locate = FillCommand.object(try await perform(command.locate, dryRun: true, allowInteractive: false, handoffConfirmation: nil).data)
                let gesture = FillCommand.object(try await perform(try command.request(at: ElementGestureCommand.placeholder).request, dryRun: true,
                                                                   allowInteractive: false, handoffConfirmation: nil).data)
                return try json(command.plan(locate: locate, gesture: gesture))
            }
            try checkHandoffPause(request)
            return try await command.run(ElementGestureCommand.Steps(
                perform: { try await self.perform($0, dryRun: false, allowInteractive: false, handoffConfirmation: nil) },
                family: family(command.target)))
        case .reportingFocus(let press, let tree):
            let pressed = try await perform(press, dryRun: dryRun, allowInteractive: allowInteractive, handoffConfirmation: handoffConfirmation)
            if dryRun {
                var plan = (try? JSONSerialization.jsonObject(with: pressed.data)) as? [String: Any] ?? [:]
                plan["reportFocus"] = RemoteFocusReport.plan
                return try json(plan)
            }
            return await RemoteFocusReport.annotate(pressed) {
                try await Task.sleep(for: RemoteFocusReport.settle)
                return try await self.perform(tree, dryRun: false, allowInteractive: allowInteractive, handoffConfirmation: handoffConfirmation)
            }
        case .compactTree(let tree):
            let output = try await perform(tree, dryRun: dryRun, allowInteractive: allowInteractive, handoffConfirmation: handoffConfirmation)
            if dryRun {
                var plan = (try? JSONSerialization.jsonObject(with: output.data)) as? [String: Any] ?? [:]
                plan["view"] = CompactTree.view
                return try json(plan)
            }
            return CommandOutput(data: try CompactTree.output(output.data), exitCode: output.exitCode, note: output.note,
                                 receiptOnStandardError: output.receiptOnStandardError)
        case .simulatorInput(let simulator):
            if dryRun { return try json(simulator.plan()) }
            return try await executeSimulator(simulator)
        case .handoff(let handoff):
            if dryRun {
                var plan: [String: Any] = ["platform": handoff.platform, "device": handoff.device, "message": handoff.message, "action": "Request human completion; no device action or prompt is executed by this dry run."]
                if let condition = handoff.condition {
                    plan["until"] = condition.json
                    plan["timeoutSeconds"] = handoff.timeoutSeconds
                    plan["action"] = "Read the device for the condition, then ask a person and keep reading (read-only, about every 2 s) until it is seen or the timeout passes. Nobody has to answer; at a terminal done, decline and cancel are also taken. Nothing is queried by this dry run."
                }
                return try json(plan)
            }
            guard pendingHandoffs.insert(handoff.target).inserted else { throw CommandFailure(.handoffPending, "A handoff is already pending for this device.", inputSent: .none) }
            defer { pendingHandoffs.remove(handoff.target) }
            if let condition = handoff.condition {
                return try await watchHandoff(handoff, until: condition, terminal: allowInteractive)
            }
            if let handoffConfirmation {
                let status = try await handoffConfirmation(handoff)
                return try handoff.output(status, mechanism: "mcp-form")
            }
            guard allowInteractive else { throw CommandFailure(.hostRequirement, "Handoff requires a terminal or an MCP host with form elicitation.", inputSent: .none) }
            return try handoff.output(TerminalHandoff.confirm(handoff), mechanism: "terminal")
        case .ocr(let path):
            guard !dryRun else { throw CommandFailure.usage(CLI.noPlanMessage) }
            let result = try await ScreenText.recognize(path: path)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            return CommandOutput(data: try encoder.encode(result))
        case .devices(let simulators, let filter):
            guard !dryRun else { throw CommandFailure.usage(CLI.noPlanMessage) }
            let data = try runner.run(simulators ? SimulatorListing.arguments
                                                 : ["devicectl", "list", "devices", "--timeout", "15", "--json-output", "-"])
            _ = try JSONSerialization.jsonObject(with: data)
            guard !simulators else { return CommandOutput(data: try filter.apply(data)) }
            // Which of them a tunnel of the tool's own can be opened to.
            let annotated = try DeviceTunnelLinks.annotate(data, links: tunnelLinks())
            return CommandOutput(data: annotated.data, note: annotated.summary.joined(separator: "\n"))
        case .createSimulator(let name, let type, let runtime):
            let arguments = ["simctl", "create", name, type] + (runtime.map { [$0] } ?? [])
            if dryRun { return try json(["executable": "/usr/bin/xcrun", "arguments": arguments]) }
            let uuid = String(decoding: try runner.run(arguments, timeout: 120), as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            guard UUID(uuidString: uuid) != nil else {
                throw CommandFailure(.toolFailed, "simctl create did not print a simulator UUID: \(uuid.prefix(200))", inputSent: .none)
            }
            return try json(["status": "created", "udid": uuid, "name": name, "deviceType": type, "runtime": runtime.map { $0 as Any } ?? NSNull(), "state": "Shutdown"] as [String: Any])
        case .doctor:
            guard !dryRun else { throw CommandFailure.usage(CLI.noPlanMessage) }
            return try Doctor.run { try runner.run($0) }
        case .batch(let batch):
            let active = ActiveHold()
            return try await withTaskCancellationHandler {
                try await runBatch(batch, dryRun: dryRun, active: active)
            } onCancel: {
                active.stop()
            }
        case .hold, .release:
            throw CommandFailure.usage(HoldStep.batchOnly)
        case .hardwareKeyboard(let keyboard):
            return try await executeHardwareKeyboard(keyboard, dryRun: dryRun)
        case .keyboardLayouts:
            guard !dryRun else { throw CommandFailure.usage(CLI.noPlanMessage) }
            let groups = KeyboardLayout.installedTypeGroups()
            return try json(KeyboardLayout.available().map {
                ["name": $0.name, "identifier": $0.identifier, "localizedName": $0.localizedName,
                 "keyboardTypes": (groups[$0.identifier] ?? [KeyboardLayout.KeyboardType.allCases]).map { $0.map(\.rawValue) }] as [String: Any]
            })
        case .screen(let screen):
            if !dryRun { try checkHandoffPause(request) }
            return try await executeScreen(screen, dryRun: dryRun)
        case .readiness(let device):
            if !dryRun { try checkHandoffPause(request) }
            return try executeReadiness(device, dryRun: dryRun)
        case .battery(let battery):
            // An observation: no lease, no quarantine, and the handoff pause
            // lets it through.
            if dryRun { return try json(battery.plan()) }
            return try battery.execute(LockdownValues.Environment(details: readinessQuery))
        case .storage(let storage):
            if dryRun { return try json(storage.plan()) }
            return try storage.execute(LockdownValues.Environment(details: readinessQuery))
        case .batteryDiagnostics(let diagnostics):
            // An observation too; it sends the diagnostics relay its one
            // fixed request and nothing else.
            if dryRun { return try json(diagnostics.plan()) }
            return try diagnostics.execute(BatteryDiagnosticsCommand.Environment(details: readinessQuery))
        case .webPages(let web):
            // Observations too: no lease, no input, no quarantine, no handoff pause.
            if dryRun { return try json(web.plan()) }
            return try await web.execute(WebInspectionRoute.Environment(lookup: simulator.lookup))
        case .webRead(let web):
            if dryRun { return try json(web.plan()) }
            return try await web.execute(WebInspectionRoute.Environment(lookup: simulator.lookup))
        case .record(let recording):
            if !dryRun { try checkHandoffPause(request) }
            return try await executeRecording(recording, dryRun: dryRun)
        case .frames(let frames):
            if dryRun { return try json(frames.plan()) }
            try checkHandoffPause(request)
            return try await executeFrames(frames)
        case .detectLayout(let detection):
            return try await executeLayoutDetection(detection, dryRun: dryRun)
        case .pair(let pair):
            if dryRun { return try json(pair.plan()) }
            try checkHandoffPause(request)
            return CommandOutput(data: try pair.execute(details: readinessQuery(pair.device)))
        case .clearQuarantine(let target):
            if dryRun { return try json(DeviceQuarantine.plan(target)) }
            // The mark is keyed like the lease: by the resolved CoreDevice
            // identifier (a read-only query) or the simulator UUID.
            let key = target.platform == .physical
                ? try CoreDeviceInput.resolve(readinessQuery(target.identifier), requested: target.identifier) : target.identifier
            return try json(DeviceQuarantine.clear(target, key: key, leases: leases))
        case .buildRun(let command):
            if !dryRun { try checkHandoffPause(request) }
            return try executeBuildRun(command, dryRun: dryRun)
        case .diagnostics(let diagnostics):
            if !dryRun { try checkHandoffPause(request) }
            return try await executeDiagnostics(diagnostics, dryRun: dryRun)
        case .crashes(let command):
            // Files on the Mac only: no device, lease, quarantine or handoff pause.
            if dryRun { return try json(command.plan()) }
            let runner = self.runner
            // The simulator's platform, from the listing (it sends nothing to
            // any simulator), tells another platform's reports apart.
            var platform: Int?
            if case .simulator(let uuid) = command.source { platform = CrashesCommand.listedPlatform(uuid) }
            return try command.execute(simulatorPlatform: platform) { try runner.run($0.arguments, executable: $0.executable, timeout: 120) }
        case .clipboardWrite(let write):
            // A change of the target's state, as a setting is: no input
            // lease, and the handoff pause holds it.
            if dryRun { return try json(write.plan()) }
            try checkHandoffPause(request)
            let runner = runner
            return try write.execute { command, text in try runner.run(command.arguments, executable: command.executable, inputData: text) }
        case .tool(let tool):
            if !dryRun { try checkHandoffPause(request) }
            let command = tool.command
            if dryRun {
                var plan: [String: Any] = ["executable": command.executable, "arguments": command.arguments]
                if !command.environment.isEmpty { plan["environment"] = command.environment }
                if let bundle = tool.bundleToResolve {
                    plan["resolve"] = ["bundleId": bundle, "from": ["devicectl device info apps", "devicectl device info processes"],
                                       "rule": "Exactly one running process whose executable is in the app's folder; none or several refuse with nothing terminated."]
                }
                if let front = tool.waitFront { plan["waitFront"] = front.plan }
                return try json(plan)
            }
            if tool.needsPreflight { try preflight(tool.device, operation: tool.operation) }
            var arguments = command.arguments
            if let bundle = tool.bundleToResolve {
                func query(_ operation: String) throws -> Data {
                    let plan = try DeviceCommand.plan(physical: true, device: tool.device, operation: operation)
                    return try runner.run(plan.arguments, executable: plan.executable)
                }
                let pid = try RunningApp.pid(of: bundle, apps: query("apps"), processes: query("processes"))
                arguments = arguments.map { $0 == DeviceCommand.resolvedPIDPlaceholder ? String(pid) : $0 }
            }
            if tool.operation == "clipboard" {
                // The text is devicectl's stdout; its JSON result goes to a file of this run.
                let directory = URL(fileURLWithPath: "tmp", isDirectory: true)
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                let file = directory.appendingPathComponent("clipboard-\(UUID().uuidString).json")
                defer { try? FileManager.default.removeItem(at: file) }
                let text = try runner.run(arguments.map { $0 == DeviceSettings.resultPlaceholder ? file.path : $0 }, executable: command.executable)
                return try json(DeviceSettings.clipboardResult(stdout: text, resultFile: Data(contentsOf: file)))
            }
            if tool.operation == DeviceSettings.biometricsSendOperation {
                // notifyutil prints nothing: the receipt says what was posted.
                _ = try runner.run(arguments, executable: command.executable)
                return try json(["operation": "settings", "biometrics": arguments.contains { $0.hasSuffix(".nomatch") } ? "nomatch" : "match",
                                 "platform": "simulator", "device": tool.device, "status": "posted", "verified": false,
                                 "notifications": arguments.filter { $0.hasPrefix("com.apple.BiometricKit_Sim.") },
                                 "note": "Posted inside the simulator for the biometric prompt on its screen; with none showing it does nothing. Read the app, or the prompt's process (LocalAuthenticationUIService), to see the outcome."])
            }
            if tool.platform == .physical, tool.operation == "screenshot",
               let unique = DeviceUIReadiness.interfaceUniqueId(try? uiReadinessQuery(AccessibilityDisplay.plan(device: tool.device))) {
                // devicectl captures the primary display unless told
                // otherwise; an unfolded iPhone Duo's interface is on its
                // inner display.
                arguments += ["--display-unique-id", unique]
            }
            var data = try runner.run(arguments, executable: command.executable, environment: command.environment)
            if command.jsonOutput { _ = try JSONSerialization.jsonObject(with: data) }
            if tool.operation == "launch", let bundle = tool.launchBundle {
                guard let front = tool.waitFront else { return CommandOutput(data: LaunchFront.noted(data)) }
                // Each look is a tree request that stops after the
                // foreground selection: read-only, no lease, no input.
                let target = Target(platform: tool.platform, identifier: tool.device)
                return try await front.run(launch: data, platform: tool.platform, device: tool.device, bundle: bundle, look: { pid in
                    try LaunchFront.Look(try await self.perform(.input(target, "tree", [TreeBound.frontOption, String(pid)]), dryRun: false,
                                                                allowInteractive: false, handoffConfirmation: nil).data)
                }, clock: ContinuousClock())
            }
            if arguments.contains("settings"), arguments.contains("biometrics") { data = DeviceSettings.annotateBiometrics(data) }
            if tool.platform == .physical, tool.operation == "screenshot" {
                let annotated = DeviceUIReadiness.annotateScreenshot(data, device: tool.device, query: uiReadinessQuery)
                let blank = ScreenshotBlank.annotate(annotated, image: ScreenshotBlank.destination(arguments))
                // A black Apple TV picture: one tree says whether Apple's
                // player is in front (on the tool's own tunnel only, as
                // every Apple TV accessibility command).
                return CommandOutput(data: await ScreenshotBlank.annotatePlayer(blank) {
                    try await self.perform(.tree(platform: "physical", device: tool.device), dryRun: false,
                                           allowInteractive: false, handoffConfirmation: nil).data
                })
            }
            if tool.platform == .simulator, !command.jsonOutput,
               let receipt = try SimctlReceipt.receipt(for: data, operation: tool.operation, device: tool.device,
                                                       executable: command.executable, arguments: arguments) {
                return CommandOutput(data: receipt)
            }
            return CommandOutput(data: data)
        case .simulatorDisplay(let display):
            if dryRun { return try json(display.plan()) }
            try checkHandoffPause(request)
            return CommandOutput(data: try display.execute(environment: simulator, run: { try runner.run($0.arguments, executable: $0.executable) }))
        }
    }

    /// `batch`: each step runs as it would alone (its own lease, pause check
    /// and quarantine), except inside a hold, where touch steps join the held
    /// contact's stream. The batch stops at the first failure or non-zero exit
    /// code and repeats nothing. A hold still down when the batch ends, fails
    /// or is cancelled is released then.
    private func runBatch(_ batch: BatchCommand, dryRun: Bool, active: ActiveHold) async throws -> CommandOutput {
        var results: [[String: Any]] = []
        var failedStep: Int?
        var holdSummaries: [[String: Any]] = dryRun ? batch.holds.map(\.plan) : []
        var holdFailed = false
        var session: HoldSession?
        // The hardware keyboard on in the batch, and what each one ended as.
        var keyboard: HardwareKeyboardSession?
        var keyboardSummaries: [[String: Any]] = dryRun ? batch.keyboards.map(\.plan) : []
        var keyboardFailed = false
        func endKeyboard(by reason: String, offStep: Int?) -> [String: Any]? {
            guard let current = keyboard else { return nil }
            keyboard = nil
            let summary = finishHardwareKeyboard(current, reason: reason, offStep: offStep)
            keyboardSummaries.append(summary)
            return summary
        }
        // Ends the hold, quarantines the device when the end is unknown, and
        // keeps its summary for the receipt.
        func endHold(by reason: String, releaseStep: Int?, stop: Bool = false) -> (HoldSession, HoldStream.Outcome)? {
            guard let current = session else { return nil }
            session = nil
            active.set(nil)
            let outcome = current.finish(stop: stop)
            if let failure = outcome.failure {
                DeviceQuarantine.note(failure, device: current.uuid, operation: HoldStep.operation, leases: leases)
            }
            holdSummaries.append(current.summary(releasedBy: reason, releaseStep: releaseStep, outcome: outcome))
            return (current, outcome)
        }
        // A physical batch reads the device's details and its displays once,
        // at the first step that needs them, and its lock state once, after
        // the last step (`BatchReads`).
        let reads: BatchReads? = !dryRun && batch.target.platform == .physical ? BatchReads() : nil
        do {
            for (index, step) in batch.requests.enumerated() {
                try Task.checkCancellation()
                let number = index + 1
                var result: [String: Any] = ["step": number, "command": batch.steps[index]]
                if let session, !batch.holds.contains(where: { $0.releaseStep == number }) { session.stepsWhileHeld.append(number) }
                if let keyboard, step.hardwareKeyboardSwitch == nil { keyboard.stepsWhileOn.append(number) }
                do {
                    let output: CommandOutput
                    switch step {
                    case _ where step.hardwareKeyboardSwitch == true:
                        if dryRun {
                            output = try await hardwareKeyboardStepPlan(step)
                        } else {
                            let started = try await startHardwareKeyboard(batch.target, step: number)
                            keyboard = started
                            var receipt = started.onReceipt()
                            receipt["offBy"] = batch.keyboards.first { $0.step == number }?.offStep.map { "step \($0)" } ?? "the end of the batch"
                            output = try json(receipt)
                        }
                    case _ where step.hardwareKeyboardSwitch == false:
                        if dryRun {
                            output = try await hardwareKeyboardStepPlan(step)
                        } else {
                            guard var summary = endKeyboard(by: "off-step", offStep: number) else {
                                throw CommandFailure(.internal, "off found no hardware keyboard on; nothing was sent.", inputSent: .none)
                            }
                            summary.merge(["operation": "settings", "hardwareKeyboard": "off", "platform": batch.target.platform.rawValue,
                                           "device": batch.target.identifier]) { _, new in new }
                            output = CommandOutput(data: try ReceiptSeconds.data(summary),
                                                   exitCode: summary["status"] as? String == "released" ? 0 : 1)
                        }
                    case .hold(let hold):
                        guard let span = batch.holds.first(where: { $0.step == number }) else {
                            throw CommandFailure(.internal, "The batch lost its hold plan; nothing was sent.", inputSent: .none)
                        }
                        if dryRun {
                            output = try json(holdPlan(hold, span: span))
                        } else {
                            let started = try startHold(hold, span: span, active: active)
                            session = started
                            output = try json(started.holdReceipt())
                        }
                    case .release:
                        if dryRun {
                            output = try json(["backend": "coredevice-direct", "operation": HoldStep.releaseOperation,
                                "holdStep": batch.holds.first { $0.releaseStep == number }.map { $0.step as Any } ?? NSNull(),
                                "execution": "End the hold's live stream: every active contact released in one report, then the service barrier and the drain, as for other touch input. Nothing is queried by this dry run."])
                        } else {
                            guard let (ended, outcome) = endHold(by: "release-step", releaseStep: number) else {
                                throw CommandFailure(.internal, "release found no hold; nothing was sent.", inputSent: .none)
                            }
                            if let failure = outcome.failure { throw failure }
                            var receipt = ended.summary(releasedBy: "release-step", releaseStep: number, outcome: outcome)
                            receipt.merge(["backend": ended.backend, "operation": HoldStep.releaseOperation, "status": "released",
                                           "releaseVerified": false, "device": batch.target.identifier, "holdStep": ended.span.step]) { _, new in new }
                            let data = try ReceiptSeconds.data(receipt)
                            // A simulator has no passcode state to report.
                            output = CommandOutput(data: ended.simulatorDisplay != nil ? data
                                : DeviceUIReadiness.annotateInput(data, uuid: ended.uuid, query: uiReadinessQuery))
                        }
                    case _ where step.holdTouch != nil && batch.hold(containing: number) != nil:
                        let input = step.holdTouch!
                        if dryRun {
                            output = try json(mergedPlan(input, span: batch.hold(containing: number)!))
                        } else {
                            guard let session else {
                                throw CommandFailure(.internal, "The hold of this step is not down; nothing was sent.", inputSent: .none)
                            }
                            output = try mergeIntoHold(input, request: step, session: session, step: number)
                        }
                    default:
                        reads?.beginStep()
                        if case .physicalInput = step {} else { reads?.forgetFrontmost() }
                        do {
                            output = try await BatchReads.$current.withValue(reads) { try await execute(step, dryRun: dryRun) }
                        } catch let failure as CommandFailure where failure.description.contains(NativeTunnelAssertion.addressChanged)
                                    && reads?.dropDetailsIfServed() == true {
                            // The tunnel was replaced since the step that read
                            // the details: nothing was sent, so the step runs
                            // once with details read now.
                            output = try await BatchReads.$current.withValue(reads) { try await execute(step, dryRun: dryRun) }
                        }
                    }
                    result["exitCode"] = Int(output.exitCode)
                    result["output"] = BatchCommand.output(output.data)
                    if output.exitCode != 0 { failedStep = number }
                } catch {
                    if error is CancellationError || Task.isCancelled { throw CancellationError() }
                    let failure = CommandFailure.classify(error)
                    result["exitCode"] = Int(CommandFailure.exitCode(for: error))
                    result["error"] = failure.fields.compactMapValues { $0 }
                    failedStep = number
                }
                results.append(result)
                if failedStep != nil { break }
            }
        } catch {
            // Cancelled: the handler has already stopped the stream; wait
            // for its release before the cancellation goes on.
            _ = endHold(by: "cancelled", releaseStep: nil, stop: true)
            _ = endKeyboard(by: "cancelled", offStep: nil)
            throw error
        }
        let reason = failedStep.map { "failed-step \($0)" } ?? "end-of-batch"
        if session != nil {
            if let (_, outcome) = endHold(by: reason, releaseStep: nil), outcome.failure != nil, failedStep == nil {
                holdFailed = true
            }
        }
        if let summary = endKeyboard(by: reason, offStep: nil), summary["status"] as? String != "released", failedStep == nil {
            keyboardFailed = true
        }
        var receipt = BatchCommand.receipt(batch, results: results, failedStep: failedStep, dryRun: dryRun,
                                           holds: holdSummaries, holdFailed: holdFailed, keyboards: keyboardSummaries,
                                           keyboardFailed: keyboardFailed)
        if let reads { receipt.merge(reads.closing(query: uiReadinessQuery)) { _, new in new } }
        return CommandOutput(data: try ReceiptSeconds.data(receipt),
                             exitCode: failedStep == nil && !holdFailed && !keyboardFailed ? 0 : 1)
    }

    /// A hardware-keyboard batch step's plan: a device's own, or a
    /// simulator's existing setting.
    private func hardwareKeyboardStepPlan(_ step: CommandRequest) async throws -> CommandOutput {
        if case .hardwareKeyboard(let keyboard) = step {
            return try json(keyboard.plan(identity: try CoreDeviceInput(device: keyboard.target.identifier, operation: HardwareKeyboardCommand.operation,
                                                                        operands: []).identityPlan().arguments))
        }
        return try await execute(step, dryRun: true)
    }

    /// The foreground form, `--hardware-keyboard on --hardware-keyboard-seconds
    /// <n>`: on, a wait in half-second slices that a cancellation (SIGINT,
    /// SIGTERM) ends, then off. A bare on or off on a device is a batch step only.
    private func executeHardwareKeyboard(_ command: HardwareKeyboardCommand, dryRun: Bool) async throws -> CommandOutput {
        guard let seconds = command.seconds else {
            throw CommandFailure.usage(command.on ? HardwareKeyboardCommand.batchOnly : HardwareKeyboardCommand.nothingToSwitchOff)
        }
        if dryRun {
            let identity = command.target.platform == .physical
                ? try CoreDeviceInput(device: command.target.identifier, operation: HardwareKeyboardCommand.operation, operands: []).identityPlan().arguments
                : nil
            return try json(command.plan(identity: identity))
        }
        let session = try await startHardwareKeyboard(command.target, step: nil)
        FileHandle.standardError.write(Data("Hardware keyboard on for \(seconds) s; SIGINT or SIGTERM switches it off sooner.\n".utf8))
        var reason = "deadline"
        do {
            var remaining = Duration.seconds(seconds)
            while remaining > .zero {
                let slice = min(remaining, .milliseconds(500))
                try await keyboardWait(slice)
                remaining -= slice
                if !session.isOpen { reason = "connection-lost"; break }
            }
        } catch {
            _ = finishHardwareKeyboard(session, reason: "cancelled", offStep: nil)
            throw error
        }
        var receipt = session.onReceipt()
        receipt.merge(finishHardwareKeyboard(session, reason: reason, offStep: nil)) { _, new in new }
        receipt["seconds"] = seconds
        if reason == "connection-lost" {
            receipt["note"] = "The keyboard service's connection closed before the time was up, and the device took the hardware keyboard away then."
        }
        return CommandOutput(data: try ReceiptSeconds.data(receipt),
                             exitCode: reason == "deadline" && receipt["status"] as? String == "released" ? 0 : 1)
    }

    /// Switches the hardware keyboard on and returns what holds it: on a
    /// device a keyboard service (its own lock, not the input lease), on a
    /// simulator its existing setting under the simulator's lease for the
    /// call only.
    private func startHardwareKeyboard(_ target: Target, step: Int?) async throws -> HardwareKeyboardSession {
        try checkHandoffPause(.hardwareKeyboard(HardwareKeyboardCommand(target: target, on: true, seconds: nil)))
        if target.platform == .simulator {
            let output = try await executeSimulator(try SimulatorInput(device: target.identifier, operation: SimulatorHardwareKeyboard.operation, operands: ["on"]))
            let uuid = ((try? JSONSerialization.jsonObject(with: output.data)) as? [String: Any])?["resolvedSimulatorUUID"] as? String ?? target.identifier
            return HardwareKeyboardSession(holder: .simulator(uuid: uuid), target: target, step: step)
        }
        let identity: (uuid: String, version: String)
        let lock: DeviceLease
        do {
            let details = try readinessQuery(target.identifier)
            if let family = AppleTVRemote.deviceType(details), ["appleTV", "appleWatch"].contains(family) {
                throw CommandFailure.unsupported("settings --hardware-keyboard is for an iPhone or iPad; an Apple TV and an Apple Watch are refused. Nothing was sent.")
            }
            identity = try DirectPhysicalInput.identity(CoreDeviceInput(device: target.identifier, operation: HardwareKeyboardCommand.operation, operands: []),
                                                        query: { _ in details })
            do {
                lock = try leases.exclusive(device: identity.uuid, purpose: HardwareKeyboardCommand.lockPurpose)
            } catch let failure as CommandFailure where failure.code == .deviceBusy {
                throw CommandFailure(.deviceBusy, "The device's hardware keyboard is already held by another command or batch; it ends when that one ends. (\(failure.description))", inputSent: .none)
            }
        } catch let failure as CommandFailure {
            throw failure.noInputSent()
        }
        let owner: KeyboardServiceOwner
        do {
            try Task.checkCancellation()
            owner = try keyboardService.open(identity.uuid, identity.version)
        } catch {
            lock.release()
            if let failure = error as? CommandFailure { throw failure.noInputSent() }
            throw error
        }
        return HardwareKeyboardSession(holder: .device(owner: owner, lock: lock, uuid: identity.uuid, version: identity.version), target: target, step: step)
    }

    /// Lets the hardware keyboard go once and returns its summary.
    private func finishHardwareKeyboard(_ session: HardwareKeyboardSession, reason: String, offStep: Int?) -> [String: Any] {
        let environment = simulator
        return session.finish(releasedBy: reason, offStep: offStep, switchOff: { try environment.hardwareKeyboard($0, false) })
    }

    private func holdPlan(_ hold: HoldStep, span: HoldSpan) throws -> [String: Any] {
        var plan = span.plan
        if hold.simulator {
            plan.merge(["backend": DirectSimulatorInput.backend, "operation": HoldStep.operation, "liveVerified": false,
                        "execution": "Handoff pause, the booted simulator, its lease for the whole hold, two reads of its display information that must agree, then ADCSimulatorPerformLiveDigitizerReports on the interface display's touchscreen, on a thread of its own; the step returns once contact 0's first report was sent. Nothing is queried by this dry run."]) { _, new in new }
            return plan
        }
        let identity = try CoreDeviceInput(device: hold.device, operation: HoldStep.operation, operands: []).identityPlan()
        plan.merge(["backend": "coredevice-direct", "operation": HoldStep.operation, "identityArguments": identity.arguments,
                    "displayArguments": Self.displayPlan("<resolved CoreDevice UUID>").arguments, "liveVerified": false,
                    "execution": "Handoff pause, readiness and identity, the device lease for the whole hold, two display reads that must agree, then ADCPerformLiveDigitizerReports on a thread of its own; the step returns once contact 0's first report was sent. Nothing is queried by this dry run."]) { _, new in new }
        return plan
    }

    private func mergedPlan(_ input: CoreDeviceInput, span: HoldSpan) throws -> [String: Any] {
        let segment = try HoldSegment(input)
        return ["backend": "coredevice-direct", "operation": input.operation, "operands": input.operands, "mergedIntoHold": true,
                "holdStep": span.step, "contactIDs": Array(1...segment.contactCount), "contactSlots": span.contactSlots,
                "frameCount": segment.frames.count, "durationMilliseconds": Int(segment.durationNanoseconds / 1_000_000),
                "execution": "A fresh display read that must match the hold's, then the step's frames sent in the hold's live stream beside contact 0, as contact ids \(Array(1...segment.contactCount).map(String.init).joined(separator: ", ")); no connection of its own. Nothing is queried by this dry run."]
    }

    private static func displayPlan(_ uuid: String) -> DeviceCommand {
        DeviceCommand(arguments: ["devicectl", "device", "info", "displays", "--device", uuid,
            "--timeout", "15", "--json-output", "-", "--quiet"], jsonOutput: true)
    }

    /// One read-only display query; its failures sent nothing.
    private func holdDisplay(_ uuid: String) throws -> DirectTouchDisplay {
        do { return try DirectTouchDisplay(uiReadinessQuery(Self.displayPlan(uuid))) }
        catch let failure as CommandFailure { throw failure.noInputSent() }
    }

    /// `hold`: the pause check, identity, the lease (kept until the hold
    /// ends), fresh display checks, then the stream on its own thread. Returns
    /// once contact 0's first report was sent.
    private func startHold(_ hold: HoldStep, span: HoldSpan, active: ActiveHold) throws -> HoldSession {
        try checkHandoffPause(.hold(hold))
        if hold.simulator { return try startSimulatorHold(hold, span: span, active: active) }
        let input = CoreDeviceInput(device: hold.device, operation: HoldStep.operation, operands: [])
        let identity: (uuid: String, version: String)
        let lease: DeviceLease
        let display: DirectTouchDisplay
        do {
            let details = try readinessQuery(hold.device)
            identity = try DirectPhysicalInput.identity(input, query: { _ in details })
            lease = try leases.acquire(device: identity.uuid, operation: HoldStep.operation)
        } catch let failure as CommandFailure {
            throw failure.noInputSent()
        }
        do {
            display = try holdDisplay(identity.uuid)
            guard try holdDisplay(identity.uuid) == display else {
                throw CommandFailure(.preconditionChanged, "Display changed before the hold; no input sent.", inputSent: .none)
            }
            try Task.checkCancellation()
        } catch {
            lease.release()
            throw error
        }
        let point = display.portrait(hold.x, hold.y)
        let stream = HoldStream(slots: span.contactSlots, held: [point.0, point.1].map { Int((min(max($0, 0), 1) * 65535).rounded()) })
        let session = HoldSession(span: span, stream: stream, device: hold.device, uuid: identity.uuid, display: display, lease: lease)
        active.set(session)
        holdTransport.start(stream, uuid: identity.uuid, version: identity.version, touchscreen: display.touchscreen)
        guard let early = stream.waitUntilHolding() else { return session }
        // The stream ended before the contact was down: nothing is held.
        active.set(nil)
        let outcome = session.finish()
        let failure = early.failure ?? outcome.failure
            ?? CommandFailure(.internal, "The hold's stream ended before its first report; nothing is held.", inputSent: .none)
        DeviceQuarantine.note(failure, device: identity.uuid, operation: HoldStep.operation, leases: leases)
        throw failure
    }

    /// `hold` on a simulator: the booted simulator, its lease (kept until
    /// the hold ends), two display reads that must agree, then the stream on
    /// the interface display's touchscreen. Returns once contact 0's first
    /// report was sent.
    private func startSimulatorHold(_ hold: HoldStep, span: HoldSpan, active: ActiveHold) throws -> HoldSession {
        let lease: DeviceLease
        let display: SimulatorDisplay
        let touch: DirectTouchDisplay
        let touchscreen: String
        do {
            _ = try SimulatorDevice.requireBooted(hold.device, operation: HoldStep.operation, lookup: simulator.lookup)
            lease = try leases.acquire(device: hold.device, operation: HoldStep.operation)
        } catch let failure as CommandFailure {
            throw failure.noInputSent()
        }
        do {
            // The touchscreen's identifier first: a hold without one is
            // refused before SpringBoard's lock state would be read.
            let read = try SimulatorDisplay.read(hold.device, environment: simulator)
            touchscreen = try read.touchscreen()
            display = try read.readingLockState(hold.device, environment: simulator)
            touch = try display.touch()
            let again = try SimulatorDisplay.read(hold.device, environment: simulator).carryingLockState(of: display)
            guard again == display, try again.touch() == touch else {
                throw CommandFailure(.preconditionChanged, "Simulator display changed before the hold; no input sent.", inputSent: .none)
            }
            try Task.checkCancellation()
        } catch {
            lease.release()
            if let failure = error as? CommandFailure { throw failure.noInputSent() }
            throw error
        }
        let point = touch.portrait(hold.x, hold.y)
        let stream = HoldStream(slots: span.contactSlots, held: [point.0, point.1].map { Int((min(max($0, 0), 1) * 65535).rounded()) })
        let session = HoldSession(span: span, stream: stream, device: hold.device, uuid: hold.device, display: touch, lease: lease,
                                  simulatorDisplay: display)
        active.set(session)
        simulatorHoldTransport.start(stream, uuid: hold.device, version: touchscreen)
        guard let early = stream.waitUntilHolding() else { return session }
        active.set(nil)
        let outcome = session.finish()
        let failure = early.failure ?? outcome.failure
            ?? CommandFailure(.internal, "The hold's stream ended before its first report; nothing is held.", inputSent: .none)
        DeviceQuarantine.note(failure, device: hold.device, operation: HoldStep.operation, leases: leases)
        throw failure
    }

    /// A touch step inside a hold: its frames go into the hold's stream as
    /// contacts after the held one; it opens no connection of its own.
    private func mergeIntoHold(_ input: CoreDeviceInput, request: CommandRequest, session: HoldSession, step: Int) throws -> CommandOutput {
        try checkHandoffPause(request)
        if let held = session.simulatorDisplay {
            let now = try SimulatorDisplay.read(input.device, environment: simulator)
                .readingLockState(input.device, environment: simulator)
            guard now == held, try now.touch() == session.display else {
                throw CommandFailure(.preconditionChanged, "Simulator display changed during the hold; this step sent nothing, and the hold is released when the batch stops.", inputSent: .none)
            }
        } else {
            guard try holdDisplay(session.uuid) == session.display else {
                throw CommandFailure(.preconditionChanged, "Display changed during the hold; this step sent nothing, and the hold is released when the batch stops.", inputSent: .none)
            }
        }
        let segment = try HoldSegment(input, display: session.display)
        try Task.checkCancellation()
        session.mergedSteps.append(step)
        if let ended = session.stream.perform(segment) {
            throw ended.failure ?? CommandFailure(.inputOutcomeUnknown, "The hold's stream ended while this step was sent; its effect is unknown.", inputSent: .possible)
        }
        return try json(["backend": session.backend, "operation": input.operation, "status": "dispatched", "verified": false,
            "releaseVerified": false, "device": input.device,
            session.simulatorDisplay == nil ? "resolvedCoreDeviceUUID" : "resolvedSimulatorUUID": session.uuid, "mergedIntoHold": true,
            "holdStep": session.span.step, "contactIDs": Array(1...segment.contactCount), "frameCount": segment.frames.count,
            "durationMilliseconds": Int(segment.durationNanoseconds / 1_000_000),
            "coordinateSpace": "normalized-current-interface", "displayRotationDegrees": session.display.rotation])
    }

    /// The simulator display a capture uses (`SimulatorDisplays.select`); nil
    /// for a physical device. Reading it sends no input.
    private func captureDisplay(physical: Bool, device: String, requested: String?) throws -> SimulatorDisplaySelection? {
        guard !physical else { return nil }
        do { return try SimulatorDisplays.select(requested, in: SimulatorDisplays.read(device, environment: simulator)) }
        catch let failure as CommandFailure { throw failure.noInputSent() }
    }

    /// Native physical input and accessibility: dry-run plans, the handoff
    /// pause, readiness and identity, the lease for anything but an
    /// observation, then the operation.
    private func executePhysical(_ native: CoreDeviceInput, dryRun: Bool) async throws -> CommandOutput {
            if dryRun {
                let identity = try native.identityPlan()
                if DirectAccessibilityAction.operations.contains(native.operation) {
                    let press = try DirectAccessibilityAction(native)
                    if press.locatesForTap {
                        return try json(["backend": "coredevice-direct", "operation": press.operation, "step": "locate-for-tap", "selector": press.selector.json,
                            "identityArguments": identity.arguments, "liveVerified": false, "sent": false,
                            "execution": DirectAccessibilityAction.locatePlan])
                    }
                    if press.locatesForGesture {
                        return try json(["backend": "coredevice-direct", "operation": press.operation, "step": "locate-for-gesture", "selector": press.selector.json,
                            "identityArguments": identity.arguments, "liveVerified": false, "sent": false,
                            "execution": DirectAccessibilityAction.gestureLocatePlan])
                    }
                    return try json(["backend": "coredevice-direct", "operation": press.operation, "selector": press.selector.json,
                        "identityArguments": identity.arguments, "liveVerified": false,
                        "execution": "Native AX: primary portrait display selection, two unique snapshots and live state/frame guards before one action. Press checks exact hit; scroll follows with fresh visibility/frame/hit and selection checks. No fallback or replay."])
                }
                if DirectAccessibilitySetValue.operations.contains(native.operation) {
                    let action = try DirectAccessibilitySetValue(native)
                    return try json(["backend": "coredevice-direct", "operation": action.operation,
                        "selector": action.guards.selector.json, "pid": action.guards.pid.map { $0 as Any } ?? NSNull(),
                        "requestedUTF8Bytes": action.value.utf8.count, "identityArguments": identity.arguments, "liveVerified": false,
                        "execution": "Native AX: foreground selection (the display-centre process, or a frontmost application that does not fill the display), two unique snapshots, live state/frame guards and an exact centre hit as for press; then a settable query (request type 3, attribute 53) that must answer true, one set-value request (type 8, attribute 53) replacing the element's whole value, and one read-back of the value. No keyboard, clipboard, fallback or replay."])
                }
                if AccessibilityWait.operations.contains(native.operation) {
                    return try json(AccessibilityWait(native).plan(identityArguments: identity.arguments))
                }
                if native.operation == DirectPhysicalWake.operation { return try json(DirectPhysicalWake.plan(native)) }
                if native.operation == AccessibilityBack.operation || native.operation == WindowControl.operation {
                    var plan = native.operation == AccessibilityBack.operation
                        ? AccessibilityBack.plan(try AccessibilityBack(native.operands), backend: "coredevice-direct")
                        : WindowControl.plan(try WindowControl(native.operands), backend: "coredevice-direct")
                    plan["identityArguments"] = identity.arguments
                    plan["liveVerified"] = false
                    plan["execution"] = (plan["execution"] as? String ?? "") + " The foreground application is the display-centre process, or a frontmost application that does not fill the display; the device's details are read first and an Apple TV is refused before any connection."
                    return try json(plan)
                }
                if native.operation == HitTest.operation {
                    var plan = HitTest.plan(try HitTest(native.operands), backend: "coredevice-direct")
                    plan["identityArguments"] = identity.arguments
                    plan["execution"] = HitTest.execution + " The foreground application is the display-centre process, or a frontmost application that does not fill the display; the device's details are read first and an Apple TV is refused before any connection."
                    return try json(plan)
                }
                if native.operation == "tree" {
                    let tree = try TreeBound.parse(native.operands, subject: "Direct physical")
                    return try json(["backend": "coredevice-direct", "operation": "tree", "pid": tree.pid.map { Int($0) as Any } ?? NSNull(),
                        "maxNodes": tree.maxNodes.map { $0 as Any } ?? NSNull(),
                        "identityArguments": identity.arguments, "liveVerified": false,
                        "execution": "Native Apple tunnel assertion, exact-address RSD discovery, Apple Network/RemoteXPC directory, raw AX DTX reads and application identity recheck. Omitted PID selects/rechecks the foreground process (the display-centre process, or a frontmost application that does not fill the display and does not show the centre process) and Apple display geometry; no helper or fallback."
                            + (tree.pid == nil ? "" : " With a PID: no selection or recheck; Apple display geometry is read once and only reported; a display known to be off refuses the tree before any AX request, and a read that fails or cannot tell leaves display out (displayUnavailable says why).")])
                }
                if DirectPhysicalGesture.handles(native) {
                    let sequence = try DirectPhysicalGesture.sequence(for: native)
                    let edge = native.operation == "gesture" ? try TouchEdge.parseGesture(native.operands) : nil
                    var plan: [String: Any] = ["backend": "coredevice-direct", "operation": native.operation, "identityArguments": identity.arguments,
                        "frameCount": sequence.times.count, "contactSlots": sequence.contactCount,
                        "durationMilliseconds": sequence.times.last ?? 0,
                        "execution": "In-process Apple Universal HID; fresh display checks and touchscreen discovery; no helper executable or automatic replay."
                            + (edge == nil ? "" : " With \(TouchEdge.option), every report carries contact 0's swipe flags for the native edge the first frame lies on, locked and the direction away from it, so the system takes the touch.")]
                    if let edge { plan["fromEdge"] = edge.rawValue }
                    return try json(plan)
                }
                if native.operation == "paste" {
                    return try json(["backend": "coredevice-direct", "operation": "paste", "identityArguments": identity.arguments,
                        "clipboardArguments": native.clipboardPlan("<resolved CoreDevice UUID>").arguments,
                        "stdinUTF8Bytes": native.operands[0].utf8.count,
                        "clipboardEffect": "Replace device clipboard; paste once at current focus; clipboard is not restored; no automatic replay.",
                        "execution": "Apple devicectl clipboard write followed by in-process Indigo Command+V; no helper executable."])
                }
                if native.operation == "type" {
                    let (typeOperands, typePid) = try WatchTypingTarget.split(native.operands)
                    let (text, layout) = try DirectPhysicalTyping.request(typeOperands, subject: "Physical")
                    var plan = DirectPhysicalTyping.fields(text, layout: layout, samples: try layout.samples(text))
                    plan.merge(["backend": "coredevice-direct", "operation": "type", "identityArguments": identity.arguments,
                                "deviceLayoutCheck": DeviceKeyboardLayout.physical(layout),
                                "execution": "In-process Apple Indigo keyboard at current focus; no clipboard operation or helper executable."]) { _, new in new }
                    if let typePid {
                        plan["pid"] = NSNumber(value: typePid)
                        plan["execution"] = "On a physical Apple Watch only: the text-input sheet of process \(typePid) (or the process its remote element names) is read by PID and its on-screen keys tapped; refused on any other device before input."
                    }
                    return try json(plan)
                }
                if native.operation == "remote" { return try json(AppleTVRemote.plan(native)) }
                if native.operation == "crown" {
                    let units = try DigitalCrown.units(native.operands[0])
                    let events = try DigitalCrown.events(native.operands.count == 2 ? native.operands[1] : nil, units: units)
                    return try json(["backend": "coredevice-direct", "operation": "crown", "identityArguments": identity.arguments,
                        "crown": DigitalCrown.describe(units, events: events),
                        "execution": "Read the device's details; only if they say it is an Apple Watch, send the steps to its hid.scroll service in process. No helper executable or automatic replay."])
                }
                if native.operation == "key" {
                    var plan = try DirectPhysicalKeyboard.Combination(native.operands).fields
                    plan.merge(["backend": "coredevice-direct", "identityArguments": identity.arguments, "operation": "key", "operands": native.operands,
                                "execution": "In-process Apple Indigo keyboard at the current focus: one key press (80 ms), or with modifiers or another key one keyboard schedule (modifiers down, the key, modifiers up), with release on stop and transport barriers; no helper executable or automatic replay."]) { $1 }
                    return try json(plan)
                }
                guard (["button"] + DirectPhysicalTouch.operations).contains(native.operation) else {
                    throw CommandFailure.unsupported("Unsupported native physical operation: \(native.operation).")
                }
                var plan: [String: Any] = ["backend": "coredevice-direct", "identityArguments": identity.arguments,
                    "operation": native.operation, "operands": native.operands,
                    "execution": "In-process Apple CoreDevice/RemoteXPC; fresh display checks for touch; no helper executable."]
                if ["drag", "swipe"].contains(native.operation), let edge = try TouchEdge.parse(native.operands) {
                    plan["operands"] = Array(native.operands.prefix(5))
                    plan["fromEdge"] = edge.rawValue
                    plan["execution"] = (plan["execution"] as? String ?? "") + " With \(TouchEdge.option), every event carries the native edge the first sample lies on (the Indigo digitizer event's edge field; on a display with its own touchscreen, the reports' swipe flags), so the system takes the touch."
                }
                return try json(plan)
            }
            try checkHandoffPause(.physicalInput(native))
            let identity = try native.identityPlan()
            // Input and AX actions own the device across processes for their
            // duration; tree reads and waits are observations and take no lease.
            // Readiness and identity are checked first, so preparation errors
            // keep their meaning and the lease is keyed by the resolved CoreDevice
            // identifier, whichever alias the caller used. The operation then
            // reuses these details for its own first identity read instead of
            // querying the device a second time.
            var details: Data?
            let lease: DeviceLease?
            var leased: String?
            do {
                let batchReads = BatchReads.current
                if let kept = batchReads?.details(for: native.device) {
                    details = kept
                } else {
                    details = try readinessQuery(native.device)
                    if let details { batchReads?.keep(details: details, for: native.device) }
                }
                if Self.nativeObservations.contains(native.operation) {
                    lease = nil
                } else {
                    let resolved = try DirectPhysicalInput.identity(native, query: { _ in details ?? Data() })
                    lease = try leases.acquire(device: resolved.uuid, operation: native.operation)
                    leased = resolved.uuid
                }
            } catch let failure as CommandFailure {
                throw failure.noInputSent()
            }
            defer { lease?.release() }
            // An Apple TV that does not report its display gets the assumed
            // one (`AssumedDisplay`); its receipt says so.
            let assumedDisplay = AssumedDisplay.Use()
            // Only read-only devicectl queries (details, displays, lock state)
            // run through this closure, so its failures cannot have sent input.
            let query: (DeviceCommand) throws -> Data = { plan in
                do {
                    if plan.executable == identity.executable, plan.arguments == identity.arguments {
                        // The details read above serve every identity read
                        // of this command: until 2026-12-08 only the first,
                        // and each command asked Apple's tool twice.
                        if let prefetched = details { return prefetched }
                        let read = try self.readinessQuery(native.device)
                        details = read
                        return read
                    }
                    if BatchReads.isDisplays(plan) {
                        // In a batch the displays are read once (`BatchReads`).
                        return try AssumedDisplay.read(plan, details: details, reads: BatchReads.current, use: assumedDisplay) {
                            try self.runner.run(plan.arguments, executable: plan.executable, timeout: 40)
                        }
                    }
                    return try self.runner.run(plan.arguments, executable: plan.executable, timeout: 40)
                } catch let failure as CommandFailure {
                    throw failure.noInputSent()
                }
            }
            // An input's receipt says whether the device was locked afterwards
            // (one read-only query; observations hold no lease and get none).
            let inputDevice = leased
            let lockQuery = uiReadinessQuery
            func sent(_ data: Data) -> CommandOutput {
                // In a batch the lock state is read once, after the last step.
                if let reads = BatchReads.current, let inputDevice {
                    reads.noteInput(uuid: inputDevice)
                    return CommandOutput(data: data)
                }
                return CommandOutput(data: inputDevice.map { DeviceUIReadiness.annotateInput(data, uuid: $0, query: lockQuery) } ?? data)
            }
            func appleTVPower(_ name: String, operation: String, details: Data) async throws -> CommandOutput {
                let directory = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("tmp/power-\(UUID().uuidString)")
                defer { try? FileManager.default.removeItem(at: directory) }
                let power = CoreDeviceInput(device: native.device, operation: "remote", operands: [name])
                return try DirectPhysicalWake.output(await AppleTVPower.execute(power, details: details,
                    environment: AppleTVPower.live(power, details: details, directory: directory, query: query), operation: operation))
            }
            func body() async throws -> CommandOutput {
            if native.operation == DirectPhysicalWake.operation {
                // An Apple TV has no side button: its wake is remote wake's.
                let details = try query(identity)
                if AppleTVRemote.deviceType(details) == "appleTV" {
                    return try await appleTVPower("wake", operation: DirectPhysicalWake.operation, details: details)
                }
                return try DirectPhysicalWake.output(DirectPhysicalWake.execute(native, query: { plan in
                    plan.executable == identity.executable && plan.arguments == identity.arguments ? details : try query(plan)
                }))
            }
            if AccessibilityWait.operations.contains(native.operation) {
                // A wait suspends between polls, so other calls to this
                // service can run then; each poll's requests still block it.
                return try AccessibilityWait.output(await DirectPhysicalAccessibility.executeNativeRSD(native, query: query))
            }
            if native.operation == AccessibilityBack.operation || native.operation == WindowControl.operation {
                // An Apple TV has no windows, and its way back is the remote's
                // Menu: refused before any connection.
                if AppleTVRemote.deviceType(try query(identity)) == "appleTV" {
                    throw CommandFailure.usage(native.operation == AccessibilityBack.operation ? AccessibilityBack.focusRefusal : WindowControl.focusRefusal)
                }
                return sent(try await DirectPhysicalAccessibility.executeNativeRSD(native, query: query))
            }
            if native.operation == HitTest.operation {
                // An Apple TV has no pointer: refused before any connection.
                if AppleTVRemote.deviceType(try query(identity)) == "appleTV" { throw CommandFailure.usage(HitTest.focusRefusal) }
                return try await CommandOutput(data: DirectPhysicalAccessibility.executeNativeRSD(native, query: query))
            }
            if (["tree"] + DirectAccessibilityAction.operations + DirectAccessibilitySetValue.operations).contains(native.operation) {
                // A press on an Apple TV goes by the tool's own tunnel, then
                // by the Inspector's cursor, and is refused when neither can
                // take it: Apple's tunnel is not used for an Apple TV. Each
                // route passes to the next only what it has not pressed.
                if let details = try InspectorRoute.appleTVPress(native, query: query) {
                    let open = inspector
                    let data = try await InspectorRoute.pressInOrder(
                        ownTunnel: { try await DirectPhysicalAccessibility.executeNativeRSD(native, ownTunnelOnly: true, query: query) },
                        inspector: InspectorRoute.enabled ? { try InspectorRoute.press(native, details: details, open: open) } : nil)
                    return sent(data)
                }
                return sent(try await DirectPhysicalAccessibility.executeNativeRSD(native, query: query))
            }
            if native.operation == "key" {
                return sent(try DirectPhysicalKeyboard.execute(native, query: query))
            }
            if native.operation == "remote", AppleTVPower.handles(native.operands) {
                try AppleTVPower.validate(native.operands)
                return try await appleTVPower(native.operands[0], operation: "remote", details: try query(identity))
            }
            if native.operation == "remote" {
                return sent(try AppleTVRemote.execute(native, query: query))
            }
            if native.operation == "crown" {
                return sent(try DirectPhysicalCrown.execute(native, query: query))
            }
            if DirectPhysicalGesture.handles(native) {
                return sent(try DirectPhysicalGesture.execute(native, query: query))
            }
            if native.operation == "type", AppleTVRemote.deviceType(try query(identity)) == "appleWatch" {
                // Keyboard events do not reach watchOS: the on-screen keys are tapped.
                return sent(try await PhysicalWatchTyping.execute(native, query: query))
            }
            if native.operation == "type" {
                if try WatchTypingTarget.split(native.operands).pid != nil { throw CommandFailure.usage(WatchTypingTarget.notAWatch) }
                return sent(try DirectPhysicalTyping.execute(native, query: query))
            }
            if native.operation == "paste" {
                return sent(try DirectPhysicalPaste.execute(native, query: query, copy: { plan, data in
                    try self.runner.run(plan.arguments, executable: plan.executable, timeout: 40, inputData: data)
                }))
            }
            if native.operation != "button" {
                return sent(try DirectPhysicalTouch.execute(native, query: query))
            }
            return sent(try DirectPhysicalInput.execute(native, query: query))
            }
            do {
                return assumedDisplay.annotate(try await body())
            } catch {
                // An input whose end is unknown quarantines the device.
                DeviceQuarantine.note(error, device: leased, operation: native.operation, leases: leases)
                throw error
            }
    }

    private func executeScreen(_ screen: ScreenCommand, dryRun: Bool) async throws -> CommandOutput {
            let directory = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("tmp/screen-\(UUID().uuidString)")
            if dryRun {
                let plan = try screen.capturePlan(image: directory.appendingPathComponent("screen.png"))
                var output: [String: Any] = ["executable": plan.executable, "arguments": plan.arguments, "analysisMode": screen.mode.rawValue,
                    "analysis": "Prefer accessibility in auto mode (physical selects the app at the display centre, or a frontmost app that does not fill the display; simulators the frontmost application, else the one at screen centre); fall back to Vision OCR, then explicitly report image-only if analysis fails."]
                if screen.compact { output["hierarchyView"] = CompactTree.view }
                if screen.platform == "simulator" {
                    output["display"] = ["requested": screen.display.map { $0 as Any } ?? NSNull(),
                                         "resolution": SimulatorDisplays.resolution + " A display the interface is not on is described by OCR only."]
                }
                return try json(output)
            }
            if screen.platform == "physical" { try preflight(screen.device, operation: "capture screen") }
            var screen = screen
            screen.selection = try captureDisplay(physical: screen.platform == "physical", device: screen.device, requested: screen.display)
            return CommandOutput(data: try await screen.execute(directory: directory,
                run: { try runner.run($0.arguments, executable: $0.executable) },
                hierarchy: { try await self.execute(.tree(platform: screen.platform, device: screen.device, maxNodes: TreeBound.defaultNodes)).data }))
    }

    private func executeReadiness(_ device: String, dryRun: Bool) throws -> CommandOutput {
            if dryRun {
                let plan = try DeviceCommand.plan(physical: true, device: device, operation: "details")
                return try json(["executable": plan.executable, "arguments": plan.arguments + ["--quiet"],
                    "additionalReadOnlyQueries": ["displays", "lockState", "screenshot (an external display only: an Apple TV refuses it while asleep)"],
                    "targetResolution": "Additional UI observations use the UUID resolved from fresh details; no queries are performed in dry run."] as [String: Any])
            }
            let details = try readinessQuery(device)
            var report = try DeviceReadiness.decode(details, device: device)
            let directory = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("tmp/readiness-\(UUID().uuidString)")
            defer { try? FileManager.default.removeItem(at: directory) }
            let query = uiReadinessQuery
            report.ui = try DeviceUIReadiness.observe(details: details, device: device, query: query).observingSleep {
                try AppleTVPower.screenshot(device: device, to: directory.appendingPathComponent("sleep.png"), query: query)
            }
            return try report.output()
    }

    private func executeRecording(_ recording: RecordingCommand, dryRun: Bool) async throws -> CommandOutput {
            let directory = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
                .appendingPathComponent("tmp/recording-\(UUID().uuidString)")
            var recording = recording
            // The devicectl backend's recorder name, read from the selected
            // devicectl's own help (local, no device), for the plan and the run
            // alike, before anything reaches the device.
            if recording.physical, !recording.native {
                do {
                    recording.screenRecordingSubcommand = try screenRecordingSubcommand()
                } catch let failure as CommandFailure {
                    throw failure.noInputSent()
                }
            }
            if dryRun {
                // An open-ended recording has no duration: a limit and the signals that stop it.
                let timing: [String: Any] = recording.openEnded
                    ? ["openEnded": true, "limitSeconds": recording.seconds,
                       "stop": "SIGINT or SIGTERM to this process, or the limit; the movie is kept and the receipt says which (stopCause interrupted or limit)."]
                    : ["durationSeconds": recording.seconds]
                if recording.native {
                    return try json(timing.merging(["execution": "in-process", "backend": "coredevice-videotoolbox",
                        "frameworks": ["AVConference", "VideoToolbox", "AVFoundation"], "destination": recording.destination.path,
                        "codec": recording.codec, "audio": recording.audio,
                        "stopPolicy": "Owned stream stop and fresh absence check, VideoToolbox invalidation, tunnel assertion release; publish only after artifact validation."] as [String: Any]) { $1 })
                }
                let plan = try recording.command(staging: directory.appendingPathComponent("capture.mp4"))
                var output: [String: Any] = timing.merging(["executable": plan.executable, "arguments": plan.arguments,
                    "destination": recording.destination.path,
                    "stopPolicy": recording.physical ? "devicectl --duration"
                        : (recording.openEnded ? "Wait for first frame, then SIGINT at the signal or the limit; wait for finalization."
                            : "Wait for first frame, then SIGINT after duration; wait for finalization.")] as [String: Any]) { $1 }
                if !recording.physical {
                    output["display"] = ["requested": recording.display.map { $0 as Any } ?? NSNull(), "resolution": SimulatorDisplays.resolution]
                }
                return try json(output)
            }
            // Recording sends no input, so none of its failures can have.
            do {
                if recording.physical { try preflight(recording.device, operation: "record screen") }
                recording.selection = try captureDisplay(physical: recording.physical, device: recording.device, requested: recording.display)
                // The native stream is owned for the whole capture. This process
                // may still send input meanwhile; another process may not.
                let lease = recording.native
                    ? try leases.acquire(device: CoreDeviceInput.resolve(readinessQuery(recording.device), requested: recording.device), operation: "record")
                    : nil
                defer { lease?.release() }
                let data = try await recording.execute(directory: directory, runner: runner)
                // A partial recording is published, and still not a success.
                let partial = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["status"] as? String == "partial"
                return CommandOutput(data: data, exitCode: partial ? 1 : 0)
            } catch let failure as CommandFailure {
                throw failure.noInputSent()
            }
    }

    /// `frames`: the directory is checked before the device is contacted; the
    /// lease is held for the whole stream, as for a native recording.
    private func executeFrames(_ frames: FramesCommand) async throws -> CommandOutput {
        do {
            if frames.standardOutput, isatty(STDOUT_FILENO) != 0 {
                throw CommandFailure.usage("frames --stdout writes JPEG bytes: send standard output to a pipe or a file, not a terminal. Nothing was contacted.")
            }
            try frames.prepareDirectory()
            try preflight(frames.device, operation: "capture frames")
            let lease = try leases.acquire(device: CoreDeviceInput.resolve(readinessQuery(frames.device), requested: frames.device), operation: "frames")
            defer { lease.release() }
            return CommandOutput(data: try await NativeFrameCapture.execute(frames, runner: runner), receiptOnStandardError: frames.standardOutput)
        } catch let failure as CommandFailure {
            // Frame capture sends no input, so none of its failures can have.
            throw failure.noInputSent()
        }
    }

    /// `detect-layout`: the lease is held for the whole detection; each step
    /// is an existing operation (tree read, guarded set-value, keyboard
    /// schedule), run on this service's queue (docs/guides/physical-typing.md).
    private func executeLayoutDetection(_ command: LayoutDetectionCommand, dryRun: Bool) async throws -> CommandOutput {
        let probe = try LayoutProbe.installed()
        if dryRun { return try json(command.plan(probe)) }
        try checkHandoffPause(.detectLayout(command))
        let lease: DeviceLease
        let leased: String
        let keyboard: LayoutDetection.Keyboard
        var setting: @Sendable () -> [String: Any]? = { nil }
        do {
            switch command.platform {
            case .physical:
                let details = try readinessQuery(command.device)
                let identity = try DirectPhysicalInput.identity(CoreDeviceInput(device: command.device, operation: "type", operands: []),
                                                                query: { _ in details })
                lease = try leases.acquire(device: identity.uuid, operation: "detect-layout")
                leased = identity.uuid
                keyboard = .physical(uuid: identity.uuid, version: identity.version)
            case .simulator:
                let booted = try SimulatorDevice.requireBooted(command.device, operation: "detect-layout", lookup: simulator.lookup)
                // Its probe is typed, and keyboard events do not reach watchOS:
                // on a watch simulator it changed the field and detected nothing.
                if booted.isAppleWatch { throw CommandFailure.unsupported(DigitalCrown.keyboardRefusal) }
                lease = try leases.acquire(device: command.device, operation: "detect-layout")
                leased = command.device
                keyboard = .simulator(command.device)
                let environment = simulator, device = command.device
                setting = { DeviceKeyboardLayout.simulatorSetting(Result { try environment.keyboardPreferences(device) }, sources: KeyboardLayout.available()) }
            }
        } catch let failure as CommandFailure {
            throw failure.noInputSent()
        }
        defer { lease.release() }
        let operations = LayoutDetection.Operations(
            read: { try await self.detectionRead(command) },
            set: { try await self.detectionSet(command, $0) },
            keys: { try await self.detectionKeys($0, keyboard) },
            deviceSetting: setting)
        detectionRoute = nil
        do {
            var result = try await LayoutDetection.run(command, probe: probe, operations: operations)
            // The route of the last accessibility request it made.
            if let detectionRoute { result["route"] = detectionRoute }
            return try json(result)
        } catch {
            // The probe is typed with real key events.
            DeviceQuarantine.note(error, device: leased, operation: "detect-layout", leases: leases)
            throw error
        }
    }

    private func detectionRead(_ command: LayoutDetectionCommand) async throws -> String {
        let tree = try await execute(.input(command.target, "tree", command.pid.map { [String($0)] } ?? []))
        if let route = DirectPhysicalAccessibility.route(of: tree.data) { detectionRoute = route }
        return try LayoutDetection.fieldValue(fromTree: tree.data, by: command.by, text: command.text, index: command.index)
    }

    private func detectionSet(_ command: LayoutDetectionCommand, _ value: String) async throws -> Bool {
        let receipt = try await execute(.input(command.target, command.setValueOperation, command.selectorOperands + [value] + command.indexOperands))
        if let route = DirectPhysicalAccessibility.route(of: receipt.data) { detectionRoute = route }
        let fields = try JSONSerialization.jsonObject(with: receipt.data) as? [String: Any]
        return fields?["valueMatches"] as? Bool == true
    }

    /// The route of the last accessibility request a layout detection made.
    private var detectionRoute: [String: Any]?

    /// On this service's queue, as every blocking device call is.
    private func detectionKeys(_ schedule: LayoutDetection.KeySchedule, _ keyboard: LayoutDetection.Keyboard) throws {
        try LayoutDetection.send(schedule, to: keyboard, simulator: simulator)
    }

    private func executeBuildRun(_ command: BuildRunCommand, dryRun: Bool) throws -> CommandOutput {
            var command = command
            let directory = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
                .appendingPathComponent("tmp/build-run-\(UUID().uuidString)")
            if dryRun { return try json(command.dryRunPlan(directory: directory)) }
            if command.physical { try preflight(command.device, operation: "build and run") }
            if command.requiresDestinationResolution {
                let details = try? readinessQuery(command.device)
                command = try command.resolvingDestination(details: details ?? Data())
            }
            return CommandOutput(data: try command.execute(directory: directory, run: {
                // An interrupt (`CommandRequest.signalContext`) ends the
                // command between its steps: an install under way finishes,
                // and the launch after it is not sent.
                try Task.checkCancellation()
                return try runner.run($0.arguments, executable: $0.executable)
            }, build: { arguments, log in
                try runner.build(arguments, log: log, timeout: command.buildTimeoutSeconds.map(Double.init),
                                 progressInterval: BuildRunCommand.progressSeconds) { data, elapsed in
                    FileHandle.standardError.write(Data((BuildRunCommand.progressLine(log: data, elapsed: elapsed) + "\n").utf8))
                }
            }))
    }

    /// Simulator input and accessibility. The order mirrors the physical path:
    /// handoff pause for mutations, then the device lookup (an unbooted
    /// simulator is refused here), then the lease keyed by the simulator UUID
    /// for anything that can change the simulator, then the operation.
    private func executeSimulator(_ simulator: SimulatorInput) async throws -> CommandOutput {
        try checkHandoffPause(.simulatorInput(simulator))
        let info: SimulatorDeviceInfo
        let lease: DeviceLease?
        do {
            info = try SimulatorDevice.requireBooted(simulator.device, operation: simulator.operation, lookup: self.simulator.lookup)
            lease = simulator.isObservation ? nil : try leases.acquire(device: simulator.device, operation: simulator.operation)
        } catch let failure as CommandFailure {
            throw failure.noInputSent()
        }
        defer { lease?.release() }
        if SimulatorHinge.operations.contains(simulator.operation) {
            return CommandOutput(data: try SimulatorHinge.execute(simulator, info: info, environment: self.simulator))
        }
        if simulator.operation == SimulatorHardwareKeyboard.operation {
            return CommandOutput(data: try SimulatorHardwareKeyboard.execute(simulator, info: info, environment: self.simulator))
        }
        if SimulatorInput.inputOperations.contains(simulator.operation) {
            do {
                return CommandOutput(data: try DirectSimulatorInput.execute(simulator, info: info, environment: self.simulator))
            } catch {
                DeviceQuarantine.note(error, device: simulator.device, operation: simulator.operation, leases: leases)
                throw error
            }
        }
        let data = try await DirectSimulatorAccessibility.execute(simulator, info: info, environment: self.simulator)
        return AccessibilityWait.operations.contains(simulator.operation) ? try AccessibilityWait.output(data) : CommandOutput(data: data)
    }

    /// Native AX reads: no device lease, and not paused by a pending handoff.
    static let nativeObservations = ["tree", HitTest.operation] + AccessibilityWait.operations

    /// Device operations that only read: not paused by a pending handoff.
    static let observationOperations = ["readiness", BatteryCommand.operation, StorageCommand.operation, BatteryDiagnosticsCommand.operation, WebPagesCommand.operation, WebReadCommand.operation, "details", "apps", "processes", "screen", "screenshot", "files", "pull", "reports", "report", ProfileCommand.listOperation, "clipboard", DeviceSettings.readOperation, DeviceSettings.biometricsReadOperation]
        + nativeObservations + AppDiagnosticsCommand.observations + ["displays", SimulatorHinge.angleOperation]
        // It addresses no device (its request's `addressed` is nil), so it
        // is read-only by that rule too; named here as the observation it is.
        + [CrashesCommand.operation]

    /// `logs`, `console` and `last-crash` (docs/guides/app-logs.md). The handoff
    /// pause has already applied to `console`; none of them takes a lease.
    private func executeDiagnostics(_ command: AppDiagnosticsCommand, dryRun: Bool) async throws -> CommandOutput {
        let directory = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        switch command {
        case .logs(let capture):
            if dryRun { return try json(capture.plan()) }
            if capture.physical {
                try preflight(capture.device, operation: "logs")
                let readinessQuery = self.readinessQuery
                return CommandOutput(data: try await PhysicalLogCapture.execute(capture,
                    environment: PhysicalLogCapture.live(device: capture.device, details: { try readinessQuery(capture.device) })))
            }
            let runner = self.runner
            return CommandOutput(data: try await UnifiedLogExecution.execute(capture, environment: simulator,
                run: { try runner.run($0, timeout: 15) }))
        case .console(let capture):
            let target = directory.appendingPathComponent("tmp/console-\(UUID().uuidString)")
            if dryRun { return try json(capture.plan(directory: target)) }
            if capture.physical {
                try preflight(capture.device, operation: "console")
                return CommandOutput(data: try await AppConsole.executePhysical(capture, directory: target))
            }
            let runner = self.runner
            let environment = ConsoleEnvironment(lookup: simulator.lookup, run: { try runner.run($0, timeout: 30, environment: $1) })
            return CommandOutput(data: try await AppConsole.executeSimulator(capture, directory: target, environment: environment))
        case .lastCrash(let query):
            if dryRun { return try json(query.plan()) }
            let data: Data
            if query.physical {
                try preflight(query.device, operation: "last-crash")
                data = try CrashReportSelection.executePhysical(query,
                    directory: directory.appendingPathComponent("tmp/crash-\(UUID().uuidString)"),
                    run: { try self.runner.run($0.arguments, executable: $0.executable, timeout: 90) })
            } else {
                data = try CrashReportSelection.executeSimulator(query, environment: simulator)
            }
            guard let symbols = query.symbols, let summary = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  summary["found"] as? Bool == true, let path = summary["path"] as? String else { return CommandOutput(data: data) }
            let report = try IPSReport(Data(contentsOf: URL(fileURLWithPath: path)))
            return CommandOutput(data: try CrashReportSelection.encode(CrashSymbolication.apply(summary, report: report, symbols: symbols) {
                try self.runner.run($0.arguments, executable: $0.executable, timeout: 120)
            }))
        }
    }

    private func json(_ value: Any) throws -> CommandOutput {
        CommandOutput(data: try ReceiptSeconds.data(value))
    }

    /// A handoff that watches the device for its condition and ends when it
    /// is seen, at its deadline, or (at a terminal) when the person types an
    /// answer. Nobody has to answer. The condition is read first, so a step
    /// that is already done is not asked for. Reads only; the pause on the
    /// device's mutations holds for the whole watch.
    private func watchHandoff(_ handoff: HandoffCommand, until condition: HandoffCondition, terminal: Bool) async throws -> CommandOutput {
        let clock = ContinuousClock(), start = clock.now
        let deadline = start + .seconds(handoff.timeoutSeconds)
        let keyboard = terminal && isatty(STDIN_FILENO) != 0
        var polls = 0, asked = false
        var observation: [String: Any] = [:]
        func extra() -> [String: Any] {
            let elapsed = clock.now - start
            return ["until": condition.json, "observation": observation, "polls": polls, "alreadyMet": !asked,
                    "elapsedSeconds": (Double(elapsed.components.seconds) + Double(elapsed.components.attoseconds) / 1e18).rounded(),
                    "timeoutSeconds": handoff.timeoutSeconds]
        }
        while true {
            try Task.checkCancellation()
            polls += 1
            let (met, seen) = try await observeHandoff(condition, handoff)
            observation = seen
            if met { return try handoff.output(.observed, mechanism: "device-observation", extra: extra()) }
            if !asked {
                asked = true
                if terminal {
                    FileHandle.standardError.write(Data(("\u{7}Human action needed on \(handoff.platform) \(handoff.device):\n\(handoff.message)\n"
                        + "Watching the device for: \(condition.sentence). This ends by itself when that is seen, or after \(handoff.timeoutSeconds) s."
                        + (keyboard ? " You can also type 'done', 'decline' or 'cancel'." : "") + "\n").utf8))
                }
            }
            guard clock.now < deadline else { return try handoff.output(.timedOut, mechanism: "device-observation", extra: extra()) }
            if keyboard {
                // Listening for a typed answer between looks at the device.
                let answer = try TerminalHandoff.confirm(handoff, timeout: handoffWatchPause, prompt: { _ in })
                if answer != .timedOut { return try handoff.output(answer, mechanism: "terminal", extra: extra()) }
            } else {
                try await Task.sleep(for: handoffWatchPause)
            }
        }
    }

    /// One look at the device. A look that fails (asleep, unreachable, not
    /// portrait) is "not seen yet" with the reason, never an error: the
    /// person may be in the middle of the step.
    private func observeHandoff(_ condition: HandoffCondition, _ handoff: HandoffCommand) async throws -> (met: Bool, observation: [String: Any]) {
        do {
            switch condition {
            case .unlocked:
                let details = try readinessQuery(handoff.device)
                let ui = try DeviceUIReadiness.observe(details: details, device: handoff.device, query: uiReadinessQuery)
                return (ui.displayPower == "on" && ui.passcodeRequired == false,
                        ["displayPower": ui.displayPower, "passcodeRequired": ui.passcodeRequired.map { $0 as Any } ?? NSNull()])
            case .paired:
                let report = try readiness(handoff.device)
                return (report.connection == "connected" && report.pairing == "paired", ["connection": report.connection, "pairing": report.pairing])
            case .element(let operation, let operands, _, _, _, _):
                let target = Target(platform: handoff.platform == "physical" ? .physical : .simulator, identifier: handoff.device)
                let output = try await perform(.input(target, operation, operands), dryRun: false, allowInteractive: false, handoffConfirmation: nil)
                let result = try JSONSerialization.jsonObject(with: output.data) as? [String: Any] ?? [:]
                var observation = result["observation"] as? [String: Any] ?? [:]
                // The route of this look, on a physical device.
                if let route = DirectPhysicalAccessibility.route(of: output.data) { observation["route"] = route }
                return (result["conditionMet"] as? Bool == true, observation)
            }
        } catch {
            if error is CancellationError || Task.isCancelled { throw CancellationError() }
            return (false, ["notObserved": String(String(describing: error).prefix(400))])
        }
    }

    private func checkHandoffPause(_ request: CommandRequest) throws {
        guard let (platform, device, operation) = request.addressed,
              pendingHandoffs.contains(where: { $0.platform == platform }) else { return }
        guard !Self.observationOperations.contains(operation) else { return }
        guard let id = DeviceTarget.identifier(device), platform != "physical" || UUID(uuidString: device) == nil else {
            throw CommandFailure.usage("Use an explicit device ID (physical hardware UDID or simulator UUID) while a handoff is pending; aliases cannot be resolved safely for pause coordination.")
        }
        if pendingHandoffs.contains(DeviceTarget(platform: platform, identifier: id)) {
            throw CommandFailure(.handoffPending, "Automation is paused for this device while human handoff is pending. Wait for the person's response.", inputSent: .none)
        }
    }
}
