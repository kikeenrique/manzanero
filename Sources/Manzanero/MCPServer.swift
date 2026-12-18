import MCP

enum AppleMCPServer {
    typealias HandoffConfirmation = @Sendable (HandoffCommand) async throws -> HandoffStatus
    /// Runs one tool's command line; `CommandService.run` outside tests.
    typealias Execute = @Sendable ([String], @escaping HandoffConfirmation) async throws -> CommandOutput

    static func make(service: CommandService) async -> AppleMCPServerSession {
        await make { arguments, confirmation in
            // The tool's command line goes through the CLI's parser.
            try await service.run(arguments, handoffConfirmation: confirmation)
        }
    }

    static func make(execute: @escaping Execute) async -> AppleMCPServerSession {
        let handoff = MCPHandoffChannel()
        let operations = MCPToolOperations()
        let ordering = MCPCallOrdering()
        let server = Server(name: "manzanero", version: manzaneroVersion,
            instructions: MCPServerInstructions.text,
            capabilities: .init(tools: .init(listChanged: false)), configuration: configuration,
            admissionCheck: { context in
                // Runs before the SDK records the session as initialized. It
                // also runs for a request read before then (a ping), which
                // carries no capabilities and must not change the answer.
                guard context.method == Initialize.name else { return }
                await handoff.admit(supportsForm: context.clientCapabilities?.elicitation?.form != nil)
            })
        await server.setHandler(for: ListTools.self) { _, _ in
            .init(tools: MCPTools.definitions.map(\.tool))
        }
        await server.setHandler(for: CallTool.self) { params, context in
            let ticket = params.meta?[MCPCallOrdering.ticketKey]?.intValue
            return try await operations.perform {
                // Waiting for the device's earlier mutations is part of the
                // owned operation, so cancellation and shutdown reach it.
                let slot = try await ordering.admit(ticket)
                defer { slot.release() }
                try Task.checkCancellation()
                let result = try await MCPTools.call(name: params.name, arguments: params.arguments ?? [:]) { arguments in
                    let run = {
                        try await execute(arguments) { command in
                            // The handoff is pending now: later mutations of the
                            // device run and meet the handoff pause.
                            slot.release()
                            return try await handoff.confirm(command, context: context)
                        }
                    }
                    // A simulator named by name was resolved once, when the
                    // call was put in its device's lane; the run resolves the
                    // name against that listing and does not list again.
                    guard let simulators = slot.simulators else { return try await run() }
                    return try await SimulatorTarget.$listing.withValue({ simulators }) { try await run() }
                }
                // What the host's form actually returned, so a result that is
                // not an acknowledgement can be told apart from a host fault.
                if let answer = await handoff.takeAnswer() {
                    // In the structured result too: some hosts show only that.
                    var structured = result.structuredContent?.objectValue ?? [:]
                    structured["formAnswer"] = .string(answer)
                    return .init(content: result.content + [.text(answer)],
                                 structuredContent: .object(structured), isError: result.isError)
                }
                return result
            }
        }
        return AppleMCPServerSession(server: server, handoff: handoff, operations: operations, ordering: ordering)
    }

    /// Strict, and only the revisions negotiated through `initialize`. SDK
    /// 1.0.0 also serves the stateless 2026-07-28 revision by default, where
    /// there is no `initialize` to hold requests behind or to order calls
    /// after, and no server-to-client request, so no handoff form.
    static let configuration = Server.Configuration(isStrict: true, protocolVersions: Version.handshake)

    static func run() async throws {
        let server = await make(service: CommandService())
        let deadline = MCPShutdownDeadline()
        try await withTaskCancellationHandler {
            do {
                try Task.checkCancellation()
                try await server.start(transport: StdioTransport())
                try Task.checkCancellation()
                try await server.server.waitUntilFinished()
            } catch {
                await server.stop()
                throw error
            }
            if !Task.isCancelled { deadline.arm() }
            await server.stop()
            deadline.complete()
        } onCancel: {
            // The CLI signal scope supplies the process deadline on signals.
            Task { await server.stop() }
        }
    }
}

struct AppleMCPServerSession: Sendable {
    let server: Server
    let handoff: MCPHandoffChannel
    let operations: MCPToolOperations
    let ordering: MCPCallOrdering

    /// `initializing` runs inside the `initialize` request, before the SDK
    /// records the session as initialized; tests use it to widen that window.
    func start(transport: any Transport, initializing: (@Sendable () async -> Void)? = nil) async throws {
        try await operations.checkOpen()
        await handoff.setInitializing(initializing)
        try await server.start(transport: MCPSessionTransport(transport, ordering: ordering))
    }
    func stop() async {
        await operations.cancel()
        // Resolve pending SDK elicitation continuations before draining tools.
        await server.stop()
        await operations.drain()
    }
    func waitUntilFinished() async throws {
        do {
            try await server.waitUntilFinished()
        } catch {
            await stop()
            throw error
        }
        await stop()
    }
}

actor MCPHandoffChannel {
    private var supportsForm = false
    /// Run inside the `initialize` admission, after the form support is
    /// recorded; tests use it to widen the window before the SDK records the
    /// session as initialized.
    private var initializing: (@Sendable () async -> Void)?
    func configure(supportsForm: Bool) { self.supportsForm = supportsForm }
    func setInitializing(_ hook: (@Sendable () async -> Void)?) { initializing = hook }

    /// The `initialize` request's admission: what the host's capabilities
    /// say about forms.
    func admit(supportsForm: Bool) async {
        configure(supportsForm: supportsForm)
        await initializing?()
    }

    func confirm(_ command: HandoffCommand, context: Server.HandlerContext) async throws -> HandoffStatus {
        try Task.checkCancellation()
        guard supportsForm else {
            throw CommandFailure(.hostRequirement, "This MCP host does not support form elicitation. Use a host with form support or perform the handoff in an interactive CLI terminal.", inputSent: .none)
        }
        let response = try await context.requestElicitation(message: Self.message(command), requestedSchema: Self.schema)
        lastAnswer = Self.describe(response)
        return Self.status(response)
    }

    /// What the person reads. The host's buttons are fixed, Accept and
    /// Decline, and a prompt on the device often has an accepting and a
    /// refusing answer of its own (Allow / Don't Allow), so the form must not
    /// read as that prompt's answer. It asks its own question, whether the
    /// step is finished, and says what each button means for that question,
    /// including that either choice made on the device counts as finished.
    ///
    /// Three lines and no blank ones: Claude Code shows the first three
    /// lines of a form's message and folds the rest ("+4 more lines"), which
    /// hid the button meanings of a longer text. They come first, so that a
    /// long step cannot push them out of sight, and the step is kept on one
    /// line.
    static func message(_ command: HandoffCommand) -> String {
        let step = command.message.split(whereSeparator: \.isNewline).joined(separator: " ")
        return """
            Accept = step finished (any choice on the device). Decline = not done.
            Step: \(step)
            Device: \(command.platform) \(command.device)
            """
    }

    /// No fields. A host adds its own Accept and Decline to every form, and
    /// those are the answer. A field of the form's own asked the same thing a
    /// second time: a checkbox was submitted unticked four times by a person
    /// who had done the step, and a required done/not-done choice was shown
    /// in an error state beside the host's buttons (docs/verification/readme.md).
    static let schema = Elicitation.RequestedSchema(title: "Device step", properties: [:], requiredProperties: [])

    private var lastAnswer: String?
    /// The description of the last form answer, once.
    func takeAnswer() -> String? {
        defer { lastAnswer = nil }
        return lastAnswer
    }

    /// The shape of a form answer without free text: the action, and the
    /// name and type of any field a host sent back, with the value only for
    /// Booleans and numbers.
    static func describe(_ response: CreateElicitation.Result) -> String {
        let fields = (response.content ?? [:]).sorted { $0.key < $1.key }.prefix(8).map { key, value -> String in
            let name = String(key.prefix(64))
            switch value {
            case .bool(let flag): return "\(name)=\(flag) (boolean)"
            case .int(let number): return "\(name)=\(number) (integer)"
            case .double(let number): return "\(name)=\(number) (number)"
            case .string(let text): return "\(name) (string, \(text.utf8.count) bytes)"
            case .null: return "\(name) (null)"
            default: return "\(name) (other type)"
            }
        }
        let content = response.content == nil ? "no content" : fields.isEmpty ? "empty content" : fields.joined(separator: ", ")
        return "Form answer from the host: action \(response.action); \(content). Accept without fields acknowledges; decline and cancel do not."
    }

    /// Accept acknowledges, decline and cancel do not. The form has no
    /// fields, so an accepted answer that carries any is not what was asked
    /// and is not an acknowledgement, nor is an action this SDK does not know.
    static func status(_ response: CreateElicitation.Result) -> HandoffStatus {
        switch response.action {
        case .decline: return .declined
        case .cancel: return .cancelled
        case .accept: return (response.content ?? [:]).isEmpty ? .acknowledged : .notCompleted
        default: return .notCompleted
        }
    }
}

/// What every connected agent is told: the skill's working rules in short,
/// because an agent with these tools uses them directly and never reads the
/// skill (`skills/manzanero/SKILL.md`). Keep the two in step.
enum MCPServerInstructions {
    static let text = """
    Inspect and drive Apple devices and booted simulators. Every tool names its target: platform physical (a UDID from list_devices) or simulator (a booted simulator's UUID or exact name).
    Work in a loop: look (get_ui_tree with compact true, or get_screen), act once, look again. A result says what was sent, not what the app did; never report a screen without reading it in this turn, and never reuse a coordinate from an earlier look.
    Prefer acting on an element (press_element, fill_element, set_element_value, scroll_to_element, wait_for_element, and long_press, double_tap, multi_tap or drag by element) over coordinates: they check the element is visible and really under its own centre. Narrow ties with traits (["button"]) or index. hit_test shows, without input, what a tap at a point would reach. go_back goes back a screen or dismisses a sheet without coordinates (after a press that opens a screen, wait for an element of it first); on a physical device run_batch is faster than separate calls, and its result, not each step's, carries passcodeRequired and displayChanged; window_control zooms, minimizes or closes an iPad window, tiles it (left, right, top, bottom), arranges it with the others (fill, halves, thirds, quarters) or puts it into Slide Over and out (slide-over). A window the tool cannot place (placed false) is refused by window_control, except zoom, which looks for its controls along the top of the screen when its application is in front and makes it full screen; if that finds none, find its three dots at the window's top-left in a screenshot, confirm window-controls:<bundle id> with hit_test, tap, confirm Zoom-button with hit_test a little to the right, tap. A window whose controls are past the screen's left edge is refused by every window_control action, zoom too: drag it back from a point about 12 points below its top edge, read from a tree, until its top-left corner is on the screen. A drag with its from-edge field set to bottom, starting at the bottom edge, reaches Home (quick) or the app switcher (slow); without it a swipe from the edge goes to the app. perform_gesture takes the same field for one held contact (on an iPhone Duo unfolded: up from the bottom, hold, aside, hold, for split view). A touch from an edge leaves the app: look again before the next step.
    A refusal says why (not visible, another element at its centre, several matches): read it, and do not fall back to a tap at the element's frame without understanding it.
    Never repeat an input automatically after a failure: if the error's inputSent is not none, look first. display-off means wake_device; device-quarantined means inspect, then clear_quarantine.
    On a simulator the Home Screen's tree takes 20 to 36 seconds and a lookup by label there about 20 seconds (liveVisibility in the result): open an app with app_action launch rather than by pressing its icon. On a foldable simulator (iPhone Duo) it lists one display's icons only, so an icon on the other display cannot be found by label.
    A physical Apple Watch sleeps: its display dims within seconds and its link drops between calls. Ask the user to open an app on it (Apple's Home app brings the link back) and to set a long Wake Duration (Settings › Display & Brightness, 70 seconds), then send the launch and the steps after it in one run_batch; type_text takes pid when the watch's foreground cannot be read.
    For a password or other secret, pass text_file (a file on the server's Mac) instead of the text itself.
    paste_text on a device may raise iOS's Allow Paste prompt, which has no timeout and stays until answered or until something else is copied; the text arrives only once it is allowed, which is the user's decision. Once decided, send paste, wait_for_element for the label Allow Paste, and press_element on it in one run_batch; the prompt does not always come, so a timed-out wait only means nothing was asked.
    Act only on the devices and apps the user named, and change no setting unasked: a device shows a person's own apps and data.
    Paths are relative to the server's working directory. There is no built-in approval policy: the MCP host controls approvals.
    """
}
