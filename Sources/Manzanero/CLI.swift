import ArgumentParser
import Foundation

/// The command line: `manzanero <operation> [operands] [--device <UDID> | --simulator <UUID>]`.
///
/// Swift Argument Parser parses the arguments into one `CLICommand`; the
/// library's `main()` is never called, so the exit path, the JSON error format
/// and signal handling stay in `main.swift`. MCP tools build the same argument
/// arrays and parse them here too, so the two front ends cannot drift.
enum CLI {
    /// What a parsed command line asks for.
    enum Parsed {
        /// Help, version or a completion script: print it on stdout and exit 0.
        case output(String)
        /// `manzanero mcp`.
        case serve
        /// An operation for the command service.
        case run(CLIInvocation)
    }

    /// `dryRun` adds to a parsed `--dry-run` (MCP callers that plan).
    /// `standardInput`: whether `--text-file -` may read this process's
    /// standard input (`main.swift` only; never a batch step or an MCP call).
    static func parse(_ arguments: [String], environment: [String: String], dryRun forced: Bool = false, standardInput: Bool = false) throws -> Parsed {
        var command: any ParsableCommand
        do {
            command = try ManzaneroCLI.parseAsRoot(arguments)
        } catch {
            return try outcome(of: error)
        }
        if let serve = command as? ManzaneroCLI.MCPServe {
            guard !serve.common.dryRun else { throw CommandFailure.usage(noPlanMessage) }
            return .serve
        }
        guard let operation = command as? any CLICommand else {
            // The root or a group without a subcommand, or the help command:
            // each one's run() throws the help request.
            do { try command.run() } catch { return try outcome(of: error) }
            return .output("")
        }
        // A simulator named by name is resolved to its UUID while the request
        // is built (`SimulatorTarget`), except in a dry run, which looks
        // nothing up and plans with the name.
        let dryRun = operation.common.dryRun || forced
        // A batch's steps are parsed while it is built, into the same usage.
        let usage = TextInput.usage ?? TextInput.Usage()
        let request = try TextInput.$usage.withValue(usage) {
            try TextInput.$standardInputAllowed.withValue(standardInput) {
                try SimulatorTarget.$planning.withValue(dryRun) { try operation.request(environment: environment) }
            }
        }
        let given = (operation as? any TargetedCommand)?.target.simulatorValue(environment)
            ?? (operation as? ManzaneroCLI.Crashes)?.targets.simulatorValue(environment)
        return .run(CLIInvocation(request: request, dryRun: dryRun, errorFormat: operation.common.errorFormat,
                                  simulatorName: given.flatMap { SimulatorTarget.isName($0) ? $0 : nil }, concealsText: usage.fromFile))
    }

    /// An MCP tool's argument array, parsed exactly as the CLI parses it.
    /// The environment does not supply a target: tools always name one.
    static func invocation(_ arguments: [String], dryRun: Bool = false) throws -> CLIInvocation {
        guard case .run(let invocation) = try parse(arguments, environment: [:], dryRun: dryRun) else {
            throw CommandFailure(.internal, "The tool's arguments did not name an operation.", inputSent: .none)
        }
        return invocation
    }

    /// The library's clean exits (help, version, completion scripts) and its
    /// parse and validation errors, which become `usage` failures.
    private static func outcome(of error: any Error) throws -> Parsed {
        let full = String(ManzaneroCLI.fullMessage(for: error).trimmingSuffix(while: \.isNewline))
        if ManzaneroCLI.exitCode(for: error) == .success { return .output(full) }
        throw CommandFailure.usage(ManzaneroCLI.message(for: error), text: full)
    }

    static let noPlanMessage = "--dry-run requires a physical or simulator command."
}

private extension String {
    func trimmingSuffix(while predicate: (Character) -> Bool) -> Substring {
        var end = endIndex
        while end > startIndex, predicate(self[index(before: end)]) { end = index(before: end) }
        return self[..<end]
    }
}

/// One parsed operation and the options that shape how it runs.
struct CLIInvocation: Sendable, Equatable {
    let request: CommandRequest
    let dryRun: Bool
    let errorFormat: ErrorFormat?
    /// The simulator's name when the target was given by name; the request
    /// carries its UUID (or, in a dry run, `SimulatorTarget.placeholder`).
    var simulatorName: String? = nil
    /// Text came from `--text-file`: run it under `TextInput.concealed`.
    var concealsText = false

    /// The output as the caller sees it: with a simulator given by name, a
    /// JSON object result says so in `simulatorName`, and a dry run's plan
    /// shows the name where the request carried the placeholder, and says
    /// when it is resolved.
    func annotate(_ output: CommandOutput) -> CommandOutput {
        guard let name = simulatorName else { return output }
        var output = output
        guard var object = (try? JSONSerialization.jsonObject(with: output.data)) as? [String: Any] else {
            if dryRun {
                output = CommandOutput(data: Data(String(decoding: output.data, as: UTF8.self)
                    .replacingOccurrences(of: SimulatorTarget.placeholder, with: name).utf8),
                    exitCode: output.exitCode, note: output.note, receiptOnStandardError: output.receiptOnStandardError)
            }
            return output
        }
        if dryRun {
            object = Self.replacing(object, name) as? [String: Any] ?? object
            object["simulatorResolution"] = SimulatorTarget.resolution
        }
        object["simulatorName"] = name
        // A compact tree keeps its one-node-per-line layout.
        guard let data = try? (CompactTree.isCompact(object) ? CompactTree.data(object) : ReceiptSeconds.data(object)) else { return output }
        return CommandOutput(data: data, exitCode: output.exitCode, note: output.note, receiptOnStandardError: output.receiptOnStandardError)
    }

    private static func replacing(_ value: Any, _ name: String) -> Any {
        switch value {
        case let text as String: text.replacingOccurrences(of: SimulatorTarget.placeholder, with: name)
        case let array as [Any]: array.map { replacing($0, name) }
        case let object as [String: Any]: object.mapValues { replacing($0, name) }
        default: value
        }
    }
}

/// `--dry-run` and `--error-format`, accepted by every command in any position.
struct CommonOptions: ParsableArguments {
    @Flag(help: "Print the planned invocation as JSON without contacting a device.")
    var dryRun = false

    @Option(help: ArgumentHelp("How a failure is printed on stderr (default: $\(ErrorFormat.environmentVariable), else text).",
                               valueName: "text|json"))
    var errorFormat: ErrorFormat?
}

extension ErrorFormat: ExpressibleByArgument {}

/// Where a command runs: exactly one physical device or simulator.
struct Target: Sendable, Equatable {
    enum Platform: String, Sendable { case physical, simulator }
    let platform: Platform
    let identifier: String

    static let deviceVariable = "MANZANERO_DEVICE"
    static let simulatorVariable = "MANZANERO_SIMULATOR"
}

struct TargetOptions: ParsableArguments {
    @Option(help: ArgumentHelp("A physical device: CoreDevice UUID, hardware UDID, or exact name when exactly one paired device has it; otherwise refused (default: $\(Target.deviceVariable)).",
                               valueName: "UDID"))
    var device: String?

    @Option(help: ArgumentHelp("A simulator: UUID, or exact name when exactly one available simulator has it; a name several share is refused with the list (default: $\(Target.simulatorVariable)).", valueName: "UUID|name"))
    var simulator: String?

    /// An explicit option wins; otherwise exactly one environment variable.
    /// A simulator's name is resolved to its UUID (`SimulatorTarget`), a
    /// device's name to its CoreDevice identifier (`PhysicalTarget`).
    func resolve(_ environment: [String: String]) throws -> Target {
        let target = try given(environment)
        guard target.platform == .simulator else {
            return Target(platform: .physical, identifier: try PhysicalTarget.identifier(target.identifier))
        }
        return Target(platform: .simulator, identifier: try SimulatorTarget.identifier(target.identifier))
    }

    /// The simulator value as given, by option or environment, before any
    /// resolution; nil for a physical target or none.
    func simulatorValue(_ environment: [String: String]) -> String? {
        guard let target = try? given(environment), target.platform == .simulator else { return nil }
        return target.identifier
    }

    private func given(_ environment: [String: String]) throws -> Target {
        switch (device, simulator) {
        case (let device?, nil): return Target(platform: .physical, identifier: device)
        case (nil, let simulator?): return Target(platform: .simulator, identifier: simulator)
        case (.some, .some): throw CommandFailure.usage("Give exactly one of --device or --simulator.")
        case (nil, nil): break
        }
        let device = environment[Target.deviceVariable].flatMap { $0.isEmpty ? nil : $0 }
        let simulator = environment[Target.simulatorVariable].flatMap { $0.isEmpty ? nil : $0 }
        switch (device, simulator) {
        case (let device?, nil): return Target(platform: .physical, identifier: device)
        case (nil, let simulator?): return Target(platform: .simulator, identifier: simulator)
        case (.some, .some):
            throw CommandFailure.usage("Both \(Target.deviceVariable) and \(Target.simulatorVariable) are set; pass --device or --simulator to choose one.")
        case (nil, nil):
            throw CommandFailure.usage("Name a target: --device <UDID> or --simulator <UUID|name> (or set \(Target.deviceVariable) or \(Target.simulatorVariable)).")
        }
    }
}

/// `crashes`' targets: `--mac` (this command's alone; every other command
/// has no such option, so the parser refuses it there as a usage error),
/// `--simulator` or `--device`, which is refused because a device's window
/// is not built. An explicit option wins over `MANZANERO_DEVICE` and
/// `MANZANERO_SIMULATOR`, which supply the target only when none is given.
struct CrashesTargetOptions: ParsableArguments {
    @Flag(help: "This Mac's own processes.")
    var mac = false

    @Option(help: ArgumentHelp("A physical device: refused, a device's window is not built (default: $\(Target.deviceVariable)).", valueName: "UDID"))
    var device: String?

    @Option(help: ArgumentHelp("A simulator, booted or not: UUID, or exact name when exactly one available simulator has it (default: $\(Target.simulatorVariable)).", valueName: "UUID|name"))
    var simulator: String?

    private enum Given { case mac, device(String), simulator(String) }

    private func given(_ environment: [String: String]) throws -> Given {
        let explicit = (mac ? 1 : 0) + (device == nil ? 0 : 1) + (simulator == nil ? 0 : 1)
        guard explicit <= 1 else { throw CommandFailure.usage("Give exactly one of --mac, --device or --simulator.") }
        if mac { return .mac }
        if let device { return .device(device) }
        if let simulator { return .simulator(simulator) }
        let device = environment[Target.deviceVariable].flatMap { $0.isEmpty ? nil : $0 }
        let simulator = environment[Target.simulatorVariable].flatMap { $0.isEmpty ? nil : $0 }
        switch (device, simulator) {
        case (let device?, nil): return .device(device)
        case (nil, let simulator?): return .simulator(simulator)
        case (.some, .some):
            throw CommandFailure.usage("Both \(Target.deviceVariable) and \(Target.simulatorVariable) are set; pass --mac or --simulator to choose.")
        case (nil, nil):
            throw CommandFailure.usage("Name a target: --mac or --simulator <UUID|name> (or set \(Target.simulatorVariable)).")
        }
    }

    func resolve(_ environment: [String: String]) throws -> CrashesCommand.Source {
        switch try given(environment) {
        case .mac: return .mac
        case .device: throw CommandFailure.usage(CrashesCommand.deviceRefusal)
        case .simulator(let value):
            return .simulator(try SimulatorDevice.requireUUID(try SimulatorTarget.identifier(value), operation: CrashesCommand.operation))
        }
    }

    /// The simulator value as given, before any resolution; nil otherwise.
    func simulatorValue(_ environment: [String: String]) -> String? {
        guard case .simulator(let value)? = try? given(environment) else { return nil }
        return value
    }
}

/// Whether a command needs its selector: every selector command does, and
/// the point gestures (`long-press`, `double-tap`, `multi-tap`, `swipe`,
/// `drag`) take one as an alternative to their coordinates.
protocol SelectorRequirement { static var required: Bool { get } }
enum SelectorRequired: SelectorRequirement { static var required: Bool { true } }
enum SelectorAlternative: SelectorRequirement { static var required: Bool { false } }

/// The selector commands' group: exactly one selector.
typealias SelectorOptions = ElementSelectorOptions<SelectorRequired>
/// The point gestures' group: a selector or none, the coordinates then
/// deciding (`ElementGestureCommand`).
typealias OptionalSelectorOptions = ElementSelectorOptions<SelectorAlternative>

/// An accessibility selector: `--id`, `--label` or `--with-value`, how it
/// matches, and an optional PID.
struct ElementSelectorOptions<Requirement: SelectorRequirement>: ParsableArguments {
    @Option(parsing: .unconditional, help: ArgumentHelp("Current value, for an element with neither identifier nor label (a search field that only shows its placeholder).", valueName: "value"))
    var withValue: String?

    @Option(parsing: .unconditional, help: ArgumentHelp("Accessibility identifier.", valueName: "identifier"))
    var id: String?

    @Option(parsing: .unconditional, help: ArgumentHelp("Accessibility label.", valueName: "label"))
    var label: String?

    @Option(help: ArgumentHelp("A node's handle from an earlier tree (ax:<pid>:<hex>): that same element, or a refusal when it is gone. Not with --match or --index.", valueName: "handle"))
    var handle: String?

    @Option(help: ArgumentHelp("How the text is compared: exact (default; the whole field, case-sensitive), contains (anywhere in it, ignoring case and accents) or regex (an ICU regular expression found anywhere in it; anchor with ^…$, (?i) ignores case).", valueName: "mode"),
            completion: .list(AccessibilitySelector.MatchMode.allCases.map(\.rawValue)))
    var match: String?

    @Option(help: ArgumentHelp("Positive PID of the application to act in (default: the foreground application). It may also be the process that hosts it (a browser around its page on a device) and, on a phone, an iPad or a simulator, a process it shows in a remote element: an app's embedded web view, or on a simulator a web page in Safari, whose PID is WebViewProcessID in Safari's tree. Not on an Apple TV.", valueName: "pid"))
    var pid: String?

    @Option(help: ArgumentHelp("Choose among several matching elements by position, counted from 1 in the tree's node order (the order an ambiguous-selector failure lists them). Positional: check the tree first.", valueName: "position"))
    var index: String?

    @Option(name: .customLong("trait"), help: ArgumentHelp("Keep only elements whose traitNames carry this public trait (button, link, image, staticText, header, adjustable, toggleButton, …); repeat it for several, all required. Applied before --index. Not with --handle.", valueName: "name"),
            completion: .list(AccessibilitySelector.traitNames))
    var traits: [String] = []

    /// Whether a selector was given; only a gesture's group may have none.
    var given: Bool { [id, label, withValue, handle].contains { $0 != nil } }

    func validate() throws {
        let count = [id, label, withValue, handle].compactMap({ $0 }).count
        if !Requirement.required, count == 0 {
            guard pid == nil, match == nil, index == nil, traits.isEmpty else {
                throw ValidationError("--pid, --match, --index and --trait belong to a selector: give --id, --label, --with-value or --handle with them, or coordinates without them.")
            }
            return
        }
        guard count == 1 else {
            throw ValidationError(Requirement.required ? "Give exactly one of --id, --label, --with-value or --handle."
                                  : "Give at most one of --id, --label, --with-value or --handle.")
        }
        if let handle {
            _ = try ElementHandle(handle)
            guard match == nil, index == nil, traits.isEmpty else {
                throw ValidationError("--handle names one element exactly: it takes no --match, --index or --trait.")
            }
        }
        do { _ = try AccessibilitySelector.parseTraits(traits) }
        catch let failure as CommandFailure { throw ValidationError(failure.description) }
    }

    /// The node field the selector compares: identifier, label, value or handle.
    var by: String { id != nil ? "identifier" : withValue != nil ? "value" : handle != nil ? "handle" : "label" }
    /// The selector's text, whichever option gave it.
    var text: String { id ?? label ?? withValue ?? handle ?? "" }
}

/// A parsed operation.
protocol CLICommand: ParsableCommand {
    var common: CommonOptions { get }
    /// The validated request `CommandService.execute` runs.
    func request(environment: [String: String]) throws -> CommandRequest
}

/// An operation on one device or simulator.
protocol TargetedCommand: CLICommand {
    var target: TargetOptions { get }
    func request(_ target: Target) throws -> CommandRequest
}

extension TargetedCommand {
    func request(environment: [String: String]) throws -> CommandRequest {
        try request(target.resolve(environment))
    }
}

extension ElementSelectorOptions {
    /// The internal name of a selector operation: `press-id`, `wait-label`, …
    func operation(_ base: String) -> String { "\(base)-\(AccessibilitySelector.suffix(by: by))" }

    /// `[pid] <text>`, the operands the selector operations validate.
    var operands: [String] { (pid.map { [$0] } ?? []) + [text] }

    /// `--trait <names>`, `--match <mode>` and `--index <n>` when given, in
    /// that order; they follow every positional operand. The traits travel
    /// as one comma-separated operand.
    var trailingOperands: [String] {
        AccessibilitySelector.traitOperands(traits) + (match.map { [AccessibilitySelector.matchOption, $0] } ?? []) + (index.map { [AccessibilitySelector.indexOption, $0] } ?? [])
    }
}

struct ManzaneroCLI: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "manzanero",
        abstract: "Apple device tools for terminals and agents.",
        discussion: """
        Every device command takes exactly one target, --device <UDID> for a physical device or \
        --simulator <UUID|name> for a booted simulator (an exact name that one simulator alone has); \
        MANZANERO_DEVICE or MANZANERO_SIMULATOR supplies \
        it when neither option is given. Coordinates are normalized 0...1 from the top left of the \
        current interface. A receipt reports what was sent, not what the app did: inspect afterward.

        Exit status: 0 success, 1 failure, 2 a crash found by crashes --fail-on-crash, 64 usage error, \
        124 wait timeout, 130/143 interrupted. \
        --error-format json (or MANZANERO_ERROR_FORMAT=json) prints a failure as one JSON object on \
        stderr. See docs/guides/errors.md.
        """,
        version: "manzanero \(manzaneroVersion)",
        groupedSubcommands: [
            CommandGroup(name: "Touch and keys", subcommands: [
                Tap.self, LongPress.self, Swipe.self, Drag.self, Pinch.self, MultiTap.self, MultiDrag.self,
                Gesture.self, DoubleTap.self, Hold.self, Release.self, Button.self, Key.self, TypeText.self, DetectLayout.self, Paste.self, Wake.self, Remote.self, Scrub.self, Crown.self,
                Fold.self, Unfold.self, Hinge.self]),
            CommandGroup(name: "Accessibility", subcommands: [Tree.self, Hit.self, Press.self, Scroll.self, Wait.self, SetValue.self, Fill.self, Slider.self,
                                                                Back.self, Window.self]),
            CommandGroup(name: "Screen", subcommands: [Screenshot.self, Screen.self, Record.self, Frames.self, Displays.self]),
            CommandGroup(name: "Apps and files", subcommands: [
                Apps.self, Launch.self, Terminate.self, Install.self, Uninstall.self, OpenURL.self,
                Files.self, Reports.self, Web.self, BuildRun.self]),
            CommandGroup(name: "Diagnostics", subcommands: [Logs.self, Console.self, LastCrash.self, Crashes.self, Diagnostics.self]),
            CommandGroup(name: "Device state", subcommands: [
                Devices.self, CreateSimulator.self, Details.self, Processes.self, Readiness.self, Battery.self, Storage.self,MediaStatus.self, Boot.self, Shutdown.self, Reboot.self, Profile.self, Handoff.self, ClearQuarantine.self, Pair.self,
                Batch.self]),
            CommandGroup(name: "Settings", subcommands: [Rotate.self, Settings.self, Location.self, StatusBar.self, Clipboard.self]),
            CommandGroup(name: "Host", subcommands: [Doctor.self, KeyboardLayouts.self, OCR.self, DecodeAXArchive.self, MCPServe.self]),
        ])

    @OptionGroup var common: CommonOptions
}
