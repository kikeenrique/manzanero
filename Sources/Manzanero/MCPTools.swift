import Foundation
import MCP

struct MCPField: Sendable {
    /// `commandArray` is an array of arrays of strings: a batch's steps.
    enum Kind: String, Sendable { case string, number, integer, boolean, array, stringArray, commandArray }
    let name: String
    var kind: Kind = .string
    var description: String = ""
    var required = true
    var choices: [String] = []

    var schema: Value {
        var value: [String: Value] = ["type": .string(kind == .stringArray || kind == .commandArray ? "array" : kind.rawValue), "description": .string(description)]
        if kind == .commandArray {
            value["items"] = .object(["type": "array", "items": .object(["type": "string"]), "minItems": 1])
            value["minItems"] = 1
            value["maxItems"] = .int(BatchCommand.maximumSteps)
        }
        if !choices.isEmpty { value["enum"] = .array(choices.map(Value.string)) }
        if kind == .array { value["items"] = .object(["type": "number"]) }
        if kind == .stringArray { value["items"] = .object(["type": "string"]) }
        return .object(value)
    }

    func validate(_ value: Value?) throws {
        guard let value else {
            if required { throw MCPError.invalidParams("Missing parameter: \(name)") }
            return
        }
        let valid: Bool
        switch (kind, value) {
        case (.string, .string(let text)): valid = !text.isEmpty && (choices.isEmpty || choices.contains(text))
        case (.number, .int), (.integer, .int), (.boolean, .bool): valid = true
        case (.number, .double(let number)): valid = number.isFinite
        case (.array, .array(let values)):
            valid = values.allSatisfy { if case .int = $0 { return true }; if case .double(let n) = $0 { return n.isFinite }; return false }
        case (.stringArray, .array(let values)):
            valid = values.count <= 64 && values.allSatisfy { if case .string(let text) = $0 { return !text.contains("\0") }; return false }
        case (.commandArray, .array(let steps)):
            valid = (1...BatchCommand.maximumSteps).contains(steps.count) && steps.allSatisfy { step in
                guard case .array(let words) = step, !words.isEmpty, words.count <= 64 else { return false }
                return words.allSatisfy { if case .string(let text) = $0 { return !text.contains("\0") }; return false }
            }
        default: valid = false
        }
        guard valid else { throw MCPError.invalidParams("Invalid parameter type or value: \(name)") }
    }
}

struct MCPToolDefinition: Sendable {
    let name: String
    let description: String
    let fields: [MCPField]
    var readOnly = false
    var imagePath: String? = nil
    var imageFromResult = false
    /// Exit codes that carry an answer rather than a malfunction (such as a
    /// wait's timeout); they do not set `isError`.
    var answerExitCodes: Set<Int32> = [0]
    let route: @Sendable ([String: Value]) -> [String]

    var tool: Tool {
        Tool(name: name, description: description, inputSchema: .object([
            "type": "object", "properties": .object(Dictionary(uniqueKeysWithValues: fields.map { ($0.name, $0.schema) })),
            "required": .array(fields.filter(\.required).map { .string($0.name) }), "additionalProperties": false
        ]), annotations: .init(readOnlyHint: readOnly, destructiveHint: !readOnly))
    }

    func command(_ arguments: [String: Value]) throws -> [String] {
        guard Set(arguments.keys).isSubset(of: Set(fields.map(\.name))) else {
            throw MCPError.invalidParams("Unknown parameters for \(name)")
        }
        for field in fields { try field.validate(arguments[field.name]) }
        return route(arguments)
    }
}

private extension Dictionary where Key == String, Value == MCP.Value {
    func text(_ key: String, default fallback: String = "") -> String { self[key]?.stringValue ?? fallback }
    /// `--text-file=<path>` when the call names a file for its text.
    var textFile: [String] { self["text_file"] == nil ? [] : ["\(TextInput.option)=\(text("text_file"))"] }
    /// The text operand, when the call gives the text itself; with neither
    /// or both, the parser refuses the call as the CLI does.
    func enteredText(_ key: String) -> [String] { self[key] == nil ? [] : [text(key)] }
    func number(_ key: String) -> String {
        if case .int(let value) = self[key] { return String(value) }
        if case .double(let value) = self[key] { return String(value) }
        return ""
    }
    /// A CLI command line for the tool's target: `<command> --device=<id>`
    /// (or `--simulator=<id>`), options, then `--` and the operands. Option
    /// values are attached with `=` and operands follow `--`, so a value that
    /// begins with '-' reaches the operation's own validation unchanged.
    func command(_ name: [String], platform: String? = nil, options: [String] = [], operands: [String] = []) -> [String] {
        name + [((platform ?? text("platform")) == "simulator" ? "--simulator=" : "--device=") + text("device")] + options
            + (operands.isEmpty ? [] : ["--"] + operands)
    }

    /// `--name=value` for each field that is present.
    func options(_ pairs: [(field: String, option: String)], numeric: Bool = false) -> [String] {
        pairs.compactMap { self[$0.field] == nil ? nil : "\($0.option)=\(numeric ? number($0.field) : text($0.field))" }
    }

    /// `--option=<value>` once for each string of an array field.
    func repeated(_ pairs: [(field: String, option: String)]) -> [String] {
        pairs.flatMap { pair in (self[pair.field]?.arrayValue ?? []).compactMap(\.stringValue).map { "\(pair.option)=\($0)" } }
    }

    /// `--id=<text>`, `--label=<text>` or `--with-value=<text>`, then `--pid=<n>` and `--index=<n>` when given.
    var selector: [String] {
        ["\(["identifier": "--id", "value": "--with-value", "handle": "--handle"][text("by")] ?? "--label")=\(text("text"))"]
            + options([("match", "--match")]) + options([("pid", "--pid"), ("index", "--index")], numeric: true)
            + repeated([("traits", AccessibilitySelector.traitOption)])
    }

    var physicalByDefault: String { text("platform", default: "physical") }

    /// A point gesture's selector when the call gives one (`by` or `text`),
    /// else nothing: the coordinates then decide, and the parser refuses
    /// both or neither as the CLI does.
    var optionalSelector: [String] {
        self["by"] == nil && self["text"] == nil ? repeated([("traits", AccessibilitySelector.traitOption)]) : selector
    }

    /// The present numeric fields, in order, as operands.
    func numbers(_ keys: [String]) -> [String] { keys.compactMap { self[$0] == nil ? nil : number($0) } }
}

enum MCPTools {
    private static let platform = MCPField(name: "platform", choices: ["physical", "simulator"])
    private static let device = MCPField(name: "device", description: "Explicit target identifier; use the UDID from list_devices. A simulator also by its exact name when exactly one available simulator has it; a name several share (the same name under two runtimes) is refused with the matches listed, and results then carry the resolved UUID with simulatorName.")
    private static let x = MCPField(name: "x", kind: .number)
    private static let y = MCPField(name: "y", kind: .number)
    /// For tools that predate simulator support: omitted means physical.
    private static let selectorBy = MCPField(name: "by", description: "The field text is compared with: identifier, label, or value (the element's exact current value) for an element that has neither, such as a search field that only shows its placeholder; or handle, a node's handle from an earlier get_ui_tree (ax:<pid>:<hex>), which names that same live element and is refused when it is gone (no match or index with it).", choices: ["identifier", "label", "value", "handle"])
    private static let selectorIndex = MCPField(name: "index", kind: .integer, description: "Optional position, counted from 1, among several elements that match the selector, in the tree's node order (the order an ambiguous-selector failure lists them). Without it the selector must settle on one element. Positional, so read the tree first.", required: false)
    private static let selectorMatch = MCPField(name: "match", description: "How text is compared: exact (default; the whole field, case-sensitive), contains (anywhere in the field, ignoring case and accents) or regex (an ICU regular expression found anywhere in it; anchor with ^...$, (?i) ignores case). With contains or regex several elements often match: add index, or narrow the text.", required: false, choices: AccessibilitySelector.MatchMode.allCases.map(\.rawValue))
    private static let selectorTraits = MCPField(name: "traits", kind: .stringArray, description: "Optional public trait names (\(AccessibilitySelector.traitNames.joined(separator: ", "))) that a matching element's traitNames must all carry; applied before index, so a button and a static text with the same label are told apart by [\"button\"]. An unknown name is refused with the list. Not with by handle.", required: false)
    private static let compactField = MCPField(name: "compact", kind: .boolean, description: "The tree in a smaller form: each node only id, parentId, identifier, label, value, traitNames (when not empty), frame as [x, y, width, height], visible, focused, handle and childrenOmitted, one node per line; the tree's own facts (application, display, nodeCount, maxNodes, truncated, truncation, cleanup) kept, its fixed descriptions left out; view: compact. A view only: selector tools still read the whole tree.", required: false)
    private static let optionalX = MCPField(name: "x", kind: .number, description: "Normalized x, 0...1; not with a selector.", required: false)
    private static let optionalY = MCPField(name: "y", kind: .number, description: "Normalized y, 0...1; not with a selector.", required: false)
    /// press_element's selector fields, all optional: the alternative to a
    /// point gesture's coordinates.
    private static let gestureSelector: [MCPField] = [
        .init(name: "by", description: "By element instead of coordinates: the field text is compared with, as for press_element (identifier, label, value or handle).", required: false, choices: ["identifier", "label", "value", "handle"]),
        .init(name: "text", description: "By element: the selector, 1...4096 UTF-8 bytes.", required: false),
        selectorMatch, selectorIndex, selectorTraits, .init(name: "pid", kind: .integer, description: "By element: as press_element's pid.", required: false)]
    private static let elementGestureNote = "By element (by and text, with match, index and pid as for press_element, instead of the coordinates): the element is chosen and checked with every press_element guard (two fresh unique snapshots, enabled, visible, live frame, its centre on the display and a hit test there that answers it, application and display rechecks), then the gesture is sent at its frame's centre through the coordinate form's route; the result gains an element object (selector, application, target, point, frame, locate). An element a press refuses is refused with nothing sent; refused on an Apple TV and an Apple Watch. Give coordinates or a selector, not both."
    private static let optionalPlatform = MCPField(name: "platform", description: "physical (default) or simulator (a booted simulator, addressed by UUID or exact name).", required: false, choices: ["physical", "simulator"])

    static let definitions: [MCPToolDefinition] = [
        .init(name: "list_devices", description: "List CoreDevice or available simulator inventory. Physical inventory may also include simulators. Each physical device carries ownTunnel (cable, network, paired or unavailable): whether a tunnel of the tool's own can be opened to it now, read from the Mac's usbmuxd, or by a pairing of the tool's own (paired, an Apple TV after manzanero pair); the top-level ownTunnel lists those devices. With platform simulator, booted keeps only booted simulators and name only those with exactly that name (not a search); a filter that matches nothing returns an empty devices object. Both are refused for physical devices.", fields: [platform,
            .init(name: "booted", kind: .boolean, description: "Simulators only: list booted simulators alone.", required: false),
            .init(name: "name", description: "Simulators only: list the simulators with exactly this name, case and spaces included.", required: false)], readOnly: true) {
            ($0.text("platform") == "physical" ? ["devices"] : ["devices", "--simulators"])
                + ($0["booted"]?.boolValue == true ? ["--booted"] : []) + $0.options([("name", "--name")])
        },
        .init(name: "doctor", description: "Check Xcode and discovery services, report host macOS/Xcode/CoreDevice versions, and check on the host only (no device contact) whether each capability's private Apple frameworks, symbols, classes and selectors are present, naming any missing. Private-interface gaps do not set isError; only unavailable Xcode/CoreDevice/CoreSimulator tools do. Does not verify input delivery or device behavior.", fields: [], readOnly: true) { _ in ["doctor"] },
        .init(name: "press_element", description: "Press one AX element by exact identifier or label through Apple's native AX interfaces in process. On a physical Apple TV the press goes first by the tool's own tunnel when the tool is paired with it, then by Apple's Accessibility Inspector cursor (result route: inspector; no frame or hit check); with neither it is refused, because Apple's tunnel is not used for an Apple TV's accessibility; the result says why a route was passed over in ownTunnelUnavailable and inspectorUnavailable. Platform defaults to physical, which selects the process at the awake primary display's centre, or a frontmost application that does not fill the display (an iPad window); a simulator selects its frontmost application (else the screen-centre process) through CoreSimulator. Optional pid must match. Two fresh unique snapshots, live enabled/visible state and frame, exact centre hit, and application/display rechecks precede one native press. No helper, coordinate fallback or replay. Native acceptance does not verify UI effect; inspect afterward.", fields: [device, optionalPlatform, .init(name: "pid", kind: .integer, required: false), selectorBy, .init(name: "text"), selectorMatch, selectorIndex, selectorTraits,
            .init(name: "tap_if_hidden", kind: .boolean, description: "Send a real tap at the centre of the element's frame instead of a press, for an element accessibility reports not visible, or whose centre its hit test answers with another element, while a fresh screenshot shows it in front. Selection, enabled, frame and the centre on the display are checked as for a press; visibility and the hit are read and reported (result route tap-at-frame-centre, accessibility, point, note), not relied on; an element both say a press can take is refused. The tap lands on whatever is drawn there: on an element that is really covered, the covering view gets it. Effect unverified. Refused on an Apple TV and an Apple Watch.", required: false)]) {
            $0.command(["press"], platform: $0.physicalByDefault, options: $0.selector + ($0["tap_if_hidden"]?.boolValue == true ? ["--tap-if-hidden"] : []))
        },
        .init(name: "set_element_value", description: "Replace one AX element's whole value with Unicode text through Apple's native AX set-value request (type 8, attribute 53), without keyboard events or the clipboard. Platform defaults to physical (the same request over the device's AX service); a booted simulator is addressed by UUID or exact name through CoreSimulator. Selection and guards are those of press_element (foreground application, two fresh unique snapshots, live enabled/visible state and frame, exact centre hit, rechecks); the element must also report its value settable, or nothing is sent. Select the text field itself. Optional pid must match. The field becomes first responder. Returns status acknowledged and valueMatches from one read-back; the app may transform the value. Not typing at a caret: for that use type_text (ASCII). No fallback or replay.", fields: [device, optionalPlatform, .init(name: "pid", kind: .integer, required: false), selectorBy, .init(name: "text", description: "Selector, 1...4096 UTF-8 bytes."), selectorMatch, selectorIndex, selectorTraits, .init(name: "value", description: "New value, 1...65536 UTF-8 bytes without NUL; replaces the whole value. Or text_file.", required: false), .init(name: "text_file", description: "Instead of the text: a file on the server's Mac (relative to its working directory) holding it, so a password is not in the call; one trailing line ending is dropped. The text is then never echoed in a refusal or read-back.", required: false)]) {
            $0.command(["set-value"], platform: $0.physicalByDefault, options: $0.selector + $0.textFile, operands: $0.enteredText("value"))
        },
        .init(name: "fill_element", description: "Fill one text field: press it, empty it, enter text and read it back, in one call. Selection is press_element's (by, text, match, index, pid). By default one set_element_value replaces the whole value (any Unicode, no keyboard) and reads it back; an element that does not report its value settable is refused with nothing sent. keys true goes by the keyboard instead, for a field that ignores set-value (a web input) or acts only on key events: press, Command-A, type_text in layout (default us) and keyboard_type (default iso), then a fresh tree read of the pressed element by its handle. Neither route falls back to the other. Returns route (set-value or keys), each step's result and readBack; status filled, mismatch (the field reads otherwise; a web input ignores set-value, so use keys) or unconfirmed (not read). A secure field reads back masked and is compared by length. Refused on an Apple Watch. Platform defaults to physical; a booted simulator by UUID or exact name.", fields: [device, optionalPlatform, .init(name: "pid", kind: .integer, required: false), selectorBy, .init(name: "text", description: "Selector, 1...4096 UTF-8 bytes."), selectorMatch, selectorIndex, selectorTraits,
            .init(name: "value", description: "The text to enter, 1...65536 UTF-8 bytes without NUL (1...512 characters by the keys). Or text_file.", required: false), .init(name: "text_file", description: "Instead of the text: a file on the server's Mac (relative to its working directory) holding it, so a password is not in the call; one trailing line ending is dropped. The text is then never echoed in a refusal or read-back.", required: false),
            .init(name: "keys", kind: .boolean, description: "Press, select all and type instead of set-value.", required: false),
            .init(name: "layout", description: "With keys: the device's keyboard layout (default us); see list_keyboard_layouts.", required: false),
            .init(name: "keyboard_type", description: "With keys: the device's keyboard type (default iso); see type_text.", required: false, choices: KeyboardLayout.KeyboardType.names)],
            answerExitCodes: [0, 1]) {
            $0.command(["fill"], platform: $0.physicalByDefault, options: $0.selector + ($0["keys"]?.boolValue == true ? ["--keys"] : []) + $0.options([("layout", "--layout"), ("keyboard_type", "--keyboard-type")]) + $0.textFile,
                       operands: $0.enteredText("value"))
        },
        .init(name: "set_slider", description: "Drag one slider to a percentage and read its value back. Selection is press_element's (by, text, match, index, pid); the element must carry the adjustable trait, be horizontal and report its value as a percentage, as system sliders do. Drags the thumb from where the current value puts it to the target's point, both computed from the element's frame, reads the value from a fresh tree and corrects at most twice. Returns requestedPercent, startPercent, observedPercent, each drag, and status reached or already-there, not-reached (a stepped slider may have no step within tolerance) or not-moved (the thumb was not caught). Accessibility set-value is not used: system sliders acknowledged it without changing their value. Platform defaults to physical; a booted simulator by UUID or exact name.", fields: [device, optionalPlatform, .init(name: "pid", kind: .integer, required: false), selectorBy, .init(name: "text", description: "Selector, 1...4096 UTF-8 bytes."), selectorMatch, selectorIndex, selectorTraits,
            .init(name: "percent", kind: .number, description: "The target, 0...100."),
            .init(name: "tolerance", kind: .number, description: "How close counts as there, in percentage points, 0.5...50 (default 2), compared with the element's own accessibility value, which an app may round to a whole percentage: the app's own value can then sit up to half a point beyond it.", required: false)],
            answerExitCodes: [0, 1]) {
            $0.command(["slider"], platform: $0.physicalByDefault, options: $0.selector + $0.options([("tolerance", "--tolerance")], numeric: true),
                       operands: [$0.number("percent")])
        },
        .init(name: "device_readiness", description: "Read physical Developer Mode, developer-image services, connection and pairing, plus sequential display-power/passcode observations. UI status is separate from the CoreDevice prerequisite status/exit code. Passcode fields do not prove current UI unlock; UI Automation, HID and capture remain unverified. No wake/unlock is attempted. Returns preparation actions and unknown states when observations are unavailable.", fields: [device], readOnly: true) { $0.command(["readiness"], platform: "physical") },
        .init(name: "read_battery", description: "Read a physical device's battery, read-only: its lockdown domain com.apple.mobile.battery alone, through Apple's MobileDevice framework over the Mac's own remoted; no input is sent. status read returns battery (present, level in percent, charging, fullyCharged, externalPower and the other flags the device returns), with sourceKeys naming each lockdown key and notReturned listing every fact the device did not return, which is never guessed. status no-battery, with note \"This device has no battery.\", is the device's own HasBattery false. status not-available is an answer that cannot tell (the domain refused, or neither HasBattery nor a level), never read as no battery. Storage is read_storage's. The battery's cycle count, capacities, voltage and current are read_battery_diagnostics'; a read result says so in more. A simulator is refused.", fields: [device], readOnly: true) {
            $0.command([BatteryCommand.operation], platform: "physical")
        },
        .init(name: "read_battery_diagnostics", description: "Read a physical device's battery cycle count, capacities, temperature, voltage and current, read-only, through its diagnostics relay, opened by Apple's MobileDevice framework over the Mac's own remoted. The relay is sent one fixed request, the IORegistry entry of class IOPMPowerSource, and nothing a caller chooses: the same service restarts, shuts down and sleeps a device, so there is no field for a request, an entry or a plane. status read returns battery: cycleCount; designCapacityMAh, fullChargeCapacityMAh, currentCapacityMAh; fullChargeOfDesignPercent (FullChargeCapacity over DesignCapacity, only when both were returned; fullChargeOfDesignBasis says so); a read result's note says that Settings' Battery Health maximum capacity is Apple's own figure, not in this reply, and can differ from that ratio; temperatureCelsius with temperatureRaw and the conversion; voltageMV, currentMA; charging, fullyCharged, externalPower, present; sourceKeys names the entry's key for each fact and notReturned lists every fact not returned, which is never guessed. Identifying values such as serial numbers are left out. status no-battery, with note \"This device has no battery.\", is the entry's own BatteryInstalled false; status not-available is an answer that cannot tell. The level and charging state alone are read_battery's. A simulator is refused.", fields: [device], readOnly: true) {
            $0.command(["diagnostics", "battery"], platform: "physical")
        },
        .init(name: "read_storage", description: "Read a physical device's storage, read-only: its lockdown domain com.apple.disk_usage alone, through Apple's MobileDevice framework over the Mac's own remoted; no input is sent. Returns storage in bytes: totalBytes; availableBytes, the device's TotalDataAvailable, the free space Settings shows as available; amountDataAvailableBytes, its AmountDataAvailable, a smaller free-space value; and the other capacity values it returns, with sourceKeys naming each lockdown key and notReturned listing every fact the device did not return, which is never guessed. A domain the device refuses is an error (unsupported-operation). A simulator is refused.", fields: [device], readOnly: true) {
            $0.command([StorageCommand.operation], platform: "physical")
        },
        .init(name: "list_web_pages", description: "List a booted simulator's applications with inspectable web content and their pages, read-only, through the simulator's own webinspectord (the route Safari's Develop menu uses). Returns, for each application, bundleIdentifier, name and pid, and for each page its number (page), type, title, url and readable (whether read_web_page reads it). Opens no session to a page and evaluates nothing. Simulators only: the route to a physical device is not built.", fields: [.init(name: "device", description: "The booted simulator's UUID or exact name, from list_devices with platform simulator.")], readOnly: true) {
            $0.command(["web", "pages"], platform: "simulator")
        },
        .init(name: "read_web_page", description: "Read one web page in a booted simulator, read-only, through its webinspectord: one session to the page, the tool's own fixed reads (document.title, location.href, document.readyState, document.body.innerText and its length) evaluated by value, the session closed. Returns title, url, readyState, text (cut at \(WebReadCommand.textLimit) UTF-16 units; textTruncated and a note say so) and textLength, with the application and the page as listed. There is no field for a script, selector or expression: evaluating a caller's script is not built. Name the application by bundle identifier or pid and the page by the number list_web_pages gives; page may be omitted when the application has one page. An ambiguous or missing page is refused with the pages listed. Complements get_ui_tree, which stays the route for acting on a page. Simulators only.", fields: [
            .init(name: "device", description: "The booted simulator's UUID or exact name, from list_devices with platform simulator."),
            .init(name: "application", description: "The application's bundle identifier or pid, as list_web_pages gives them."),
            .init(name: "page", kind: .integer, description: "The page's number from list_web_pages; optional when the application has exactly one page.", required: false)], readOnly: true) {
            $0.command(["web", "read"], platform: "simulator", operands: [$0.text("application")] + ($0["page"] == nil ? [] : [$0.number("page")]))
        },
        .init(name: "clear_quarantine", description: "Remove this Mac's quarantine mark for one device or simulator. A device is quarantined when a touch, button or key input ended with an unknown outcome, or its owning process exited mid-input, so a contact, key or button may still be held; input tools are then refused with code device-quarantined while observations and captures still work. Inspect the device first (get_ui_tree, screenshot), then call this. It sends nothing to the device and releases nothing on it. status is cleared (with the recorded reason) or not-quarantined.", fields: [platform, device]) {
            $0.command([DeviceQuarantine.operation])
        },
        .init(name: "scroll_to_element", description: "Request one in-process Apple AX scroll-to-visible by exact identifier or label. Target must already exist in the bounded snapshot. Platform defaults to physical; optional pid must match the foreground application on a device (the display-centre process, or a frontmost application that does not fill the display), or the frontmost application (else the screen-centre process) on a simulator. Two fresh snapshots and live target/state/display guards precede one action, followed by read-only visibility/frame/hit and selection checks. No helper, press, swipe fallback or replay. Inspect nativeResult and postconditionVerified separately; native false may mean already visible. A completed native result with failed observation returns postcondition-failed. Cleanup outcomes remain separate. search (1...200) looks forward for a target that is not in the snapshot yet, as in a list that loads its rows while it moves: one scroll step at a time, a fresh snapshot after each, until the target appears, the list stops moving or the steps run out; the list is not moved back, and the result's search.steps says how far it went. Run on an Apple TV simulator.", fields: [device, optionalPlatform, .init(name: "pid", kind: .integer, required: false), selectorBy, .init(name: "text"), selectorMatch, selectorIndex, selectorTraits, .init(name: "search", kind: .integer, description: "Optional number of forward search steps, 1...200, for a target not yet in the snapshot.", required: false),
            .init(name: "toward", description: "The way search moves: down (the default), up, left or right. Needs search.", required: false, choices: DirectAccessibilityAction.SearchDirection.allCases.map(\.rawValue))]) {
            $0.command(["scroll"], platform: $0.physicalByDefault, options: $0.selector + $0.options([("search", "--search")], numeric: true) + $0.options([("toward", "--toward")]))
        },
        .init(name: "request_handoff", description: "Ask a person to complete a step on the device (for example an unlock, a pairing or a permission). Prefer until: the device is then watched, read-only, and the call ends by itself when it shows the condition or at timeout_seconds, with no form and nothing for the person to answer. Without until it requires an MCP host supporting form elicitation.The form has no fields and asks one question, whether the step is finished, answered with the host's own Accept (yes, finished, whatever was chosen on the device) and Decline (not done). Accept acknowledges the request and does not verify device success; decline and cancel do not acknowledge. Write the message as the step alone, an instruction such as 'Answer the notification prompt', without yes/no wording of its own. The result adds formAnswer, what the host's form returned. Do not put secrets in the message. Device mutation calls are paused in this server while the response is pending.", fields: [platform, device, .init(name: "message"),
            .init(name: "until", description: "Optional. Watch the device and end by itself when it shows this, so nobody has to answer a form: unlocked (display on, no passcode required) or paired (connected and paired), physical devices only; or visible, gone, enabled, disabled, value, focused for the element that by and text name, for example until gone, by label, text Allow for a permission prompt. A step already done returns at once. Returns status observed (verified true for that condition) or timedOut.", required: false, choices: HandoffCondition.names),
            .init(name: "by", description: "With an element condition: identifier, label, or value for an element that has neither (its exact current value).", required: false, choices: ["identifier", "label", "value"]),

            .init(name: "text", description: "With an element condition: the exact selector, 1...4096 UTF-8 bytes.", required: false),
            selectorIndex, selectorTraits,
            .init(name: "value", description: "Exact expected value, for until value.", required: false),
            .init(name: "timeout_seconds", kind: .integer, description: "With until: seconds to watch, 1...3600, default 300.", required: false)]) {
            $0.command(["handoff"], options: $0.options([("until", "--until"), ("value", "--value")]) + ($0["text"] == nil ? [] : $0.selector),
                       operands: [$0.text("message")] + ($0["timeout_seconds"] == nil ? [] : [$0.number("timeout_seconds")]))
        },
        .init(name: "inspect_device", description: "List apps on either platform, or physical details/processes/media status. Physical media-status reads native Apple media support flags, running state and session count only; it never starts/stops a stream or exports session identities/keys, and does not prove recording support.", fields: [platform, device, .init(name: "query", choices: ["apps", "details", "processes", "media-status"])], readOnly: true) { $0.command([$0.text("query")]) },
        .init(name: "get_ui_tree", description: "Read a native accessibility tree in process. Platform defaults to physical: Apple's tunnel, Network/RemoteXPC and raw AX DTX; without pid, selects/rechecks the display-centre process, or a frontmost application that does not fill the display (an iPad window) over another process at the centre that it does not show, when a hit on the display reaches it (application.selection says centre-hit-test or frontmost), and Apple display geometry, and the display must be awake. Simulator (a booted simulator by UUID or exact name): the same AX requests through CoreSimulator; without pid, selects/rechecks the frontmost application, or the process under the screen centre when the simulator reports none, on the display the interface is on (an unfolded iPhone Duo's inner display), so system overlays in other processes are not included; on an Apple TV simulator the focused node carries focused true and the result a focus object; a snapshot that comes back empty, such as the Home Screen's, is read again whole without its visibility attribute, each element's visibility then read live (liveVisibility in the result, 20 to 36 seconds; a lookup by label there about 20 seconds), and a hierarchy too large even so is read at depth 10 and reported in shallowSnapshot. Optional positive pid may inspect a background app on either platform; it selects and rechecks nothing, and the display is read once and reported as display; a physical display known to be off refuses the tree (display-off), and a read that fails or cannot tell leaves display out with displayUnavailable saying why while the tree is still read. Returns logical-point frames, non-atomic snapshot-local IDs and separate cleanup outcomes. Each node's traits is Apple's UIAccessibilityTraits bit mask as a decimal string, and traitNames the names of the set bits that Apple's SDK declares publicly (button, link, image, selected, staticText, adjustable, header, tabBar, toggleButton and the others); a set bit without a public name stays in traits only. A tree of more than max_nodes nodes (default \(TreeBound.defaultNodes), at most \(TreeBound.maximumNodes)) or deeper than \(TreeBound.maximumDepth) levels is returned in part: the first nodes in the tree's breadth-first order, with truncated true, a truncation object (maxNodes, nodesKept, totalNodes, depthLimited, valueLimited, note) and childrenOmitted on each listed node that lost children; a tree of more values than one read decodes ends where that budget does (valueLimited true), whatever max_nodes; an element missing from it may be in the part left out. The selector tools never look an element up in part of a tree: they read it whole, up to \(TreeBound.maximumNodes) nodes, or refuse. No selector action or fallback.", fields: [device, .init(name: "platform", required: false, choices: ["physical", "simulator"]), .init(name: "pid", kind: .integer, description: "Optional current application PID; omitted selects the display-centre process, or a frontmost application that does not fill the display (physical), or the frontmost application, else the screen-centre process (simulator).", required: false),
            .init(name: "max_nodes", kind: .integer, description: "At most this many nodes, 1...\(TreeBound.maximumNodes) (default \(TreeBound.defaultNodes)); a larger tree is returned in part and marked truncated.", required: false),
            compactField], readOnly: true) {
            $0.command(["tree"], platform: $0.physicalByDefault, options: $0.options([("pid", "--pid"), ("max_nodes", TreeBound.option)], numeric: true)
                       + ($0["compact"]?.boolValue == true ? [CompactTree.option] : []))
        },
        .init(name: "hit_test", description: "Read-only: what a tap at normalized current-interface x/y (0...1, origin top left, as tap takes them) would reach, by the accessibility hit test press_element relies on, with the display, orientation and interface display read as touch reads them. Returns element (label, identifier, value, frame, enabled, visible, handle, pid; traits and traitNames when it is in the application's tree), inApplicationTree and treeMatch (same-object, same-element as a table row answers, or none) against the foreground application's tree (or pid's), and answeredByApplicationProcess (false for a system overlay, the keyboard or a hosted page). Where no accessibility element is (the device's error 8 to the hit test: an empty area, and on a phone the status bar or the home indicator's strip), element is null, hitRefused says so, and container names the enclosing element and its process from a container hit test (null when that is refused too); not an error. The hit test is the app's own accessibility answer and can be wrong; compare with a screenshot when it matters. Sends no input. Refused on an Apple TV (no pointer). On a physical iPad an application in a window whose place is not read is reported in applicationWindow. Platform defaults to physical; a booted simulator by UUID or exact name.", fields: [device, optionalPlatform, .init(name: "x", kind: .number), .init(name: "y", kind: .number),
            .init(name: "pid", kind: .integer, description: "Optional positive PID of the application to compare with, as get_ui_tree's pid.", required: false)], readOnly: true) {
            $0.command(["hit"], platform: $0.physicalByDefault, options: $0.options([("pid", "--pid")], numeric: true), operands: [$0.number("x"), $0.number("y")])
        },
        .init(name: "go_back", description: "Go back in the foreground application without coordinates or words: the accessibility escape action (VoiceOver's two-finger scrub) sent to the element a container hit test answers at the centre of the application's screen, or of its window when it is in one (an element hit test at the same point when a host process answers the container hit). The app hands it up until something takes it: a navigation stack goes back a level, a sheet that can be dismissed is dismissed, a popover closes. Refused with nothing sent when an alert is in front, because escape answers an alert with its cancel button: press the button meant instead (press_element by label with traits [\"button\"]); refused too when the centre belongs to another process (a system alert or overlay). A false answer is an error: nothing there takes it (a root screen). accepted true says something took it, not that the screen changed: screenChanged compares the application's tree read again after a short pause (a sheet that cannot be dismissed answers true and stays). Takes the input lease. Refused on an Apple TV (use press_remote with menu). Platform defaults to physical; a booted simulator by UUID or exact name.", fields: [device, optionalPlatform,
            .init(name: "pid", kind: .integer, description: "Optional positive PID of the application, with press_element's rules for pid.", required: false)]) {
            $0.command(["back"], platform: $0.physicalByDefault, options: $0.options([("pid", "--pid")], numeric: true))
        },
        .init(name: "window_control", description: "Zoom, minimize, close or tile an iPad application's window by the window's own controls, pressed by accessibility: the pill at the window's top-left, then the named button. zoom makes the window fill the screen; minimize puts it away with its process running (launch brings it back); close closes it. left, right, top and bottom tile the window to that half: Zoom is sent the show-menu action and the item at that place in its menu's Move & Resize row is pressed (the items have no identifiers, so they are chosen by place); with no other window, the Home Screen then shows beside it to choose the app for the other half. fill, halves, thirds and quarters press the items of the menu's Fill & Arrange row the same way: fill makes the window fill the screen, halves puts it at one side with another app beside it, thirds and quarters arrange the windows on the screen in three columns or four quarters (on a narrow screen they overlap, and a window can end with its controls past the edge). slide-over presses the one wide item under the rows, which puts the window into Slide Over or takes a Slide Over window out again; the result gives the pressed item's label. The controls are drawn by the system and are in no tree, so they are found by hit tests down the window's top-left corner, and only an answer with exactly the control's identifier (window-controls:<bundle id>, Zoom-button, Minimize-button, Close-button) is pressed. Refused with nothing sent when the application fills the screen and when no controls answer (an application that hides the status bar or the home indicator shows none). A window whose place was not read (placed false in get_ui_tree) is refused too, except by zoom, which then looks for the application's controls by hit tests, where its own elements put the window's corner and along the top of the screen, and makes it full screen; they answer only for the window in front, and zoom alone takes the pid of an application whose window is not placed. A window so far past the screen's side edge that Zoom's menu would be cut by it is refused for every menu item with nothing sent: zoom it first. The effect is not read: read get_ui_tree afterwards. Takes the input lease. Refused on an Apple TV. Platform defaults to physical; a booted simulator by UUID or exact name.", fields: [device, optionalPlatform,
            .init(name: "button", choices: WindowControl.Button.allCases.map(\.rawValue)),
            .init(name: "pid", kind: .integer, description: "Optional positive PID of the application whose window it is, with press_element's rules for pid.", required: false)]) {
            $0.command(["window"], platform: $0.physicalByDefault, options: $0.options([("pid", "--pid")], numeric: true), operands: [$0.text("button")])
        },
        .init(name: "wait_for_element", description: "Wait, read-only, until one exact identifier/label selector meets a condition, using one in-process Apple AX session for the whole wait. Platform defaults to physical; on a simulator every poll without pid re-selects the frontmost application, else the screen-centre process. until: visible (default; exactly one matching element, visible in the snapshot), gone (no match, or every match explicitly not visible), enabled/disabled (visible plus live enabled state), value (visible plus exact string value; requires value), focused (visible plus the live focused attribute; Apple TV focus), or present (exactly one matching element in the tree, whatever accessibility says of its visibility: for content accessibility misreports as not visible, such as a SwiftUI list in a panel over a map). timeout_seconds 0...600 (default 10; 0 checks once), interval_seconds 0.25...5 (default 0.5). Without pid every poll re-selects the foreground process (the display-centre process, or a frontmost application that does not fill the display), so app launches and sheets are followed; with pid that app is observed even in the background, and its exit ends the wait as an error. Several distinct matches never satisfy a positive condition and are reported as ambiguous. A timeout returns status timed-out with the last observation, and timeoutDetail saying how many elements matched and why none met the condition, with isError false; transport/session failure returns isError true with cleanup outcomes. No input, lease, fallback or reconnection. Each poll is a non-atomic snapshot.", fields: [device, optionalPlatform, .init(name: "pid", kind: .integer, description: "Optional positive application PID; omitted re-selects the display-centre process, or a frontmost application that does not fill the display (physical), or the frontmost application, else the screen-centre process (simulator) each poll.", required: false), selectorBy, .init(name: "text", description: "Selector, 1...4096 UTF-8 bytes; exact and case-sensitive unless match says otherwise."), selectorMatch, selectorIndex, selectorTraits,
            .init(name: "until", required: false, choices: AccessibilityWait.conditionNames),
            .init(name: "value", description: "Exact expected value text for until=value.", required: false),
            .init(name: "timeout_seconds", kind: .number, description: "0...600, default 10.", required: false),
            .init(name: "interval_seconds", kind: .number, description: "0.25...5, default 0.5.", required: false)],
            readOnly: true, answerExitCodes: [0, AccessibilityWait.timeoutExitCode]) {
            $0.command(["wait"], platform: $0.physicalByDefault, options: $0.selector + $0.options([("until", "--until"), ("value", "--value")])
                + $0.options([("timeout_seconds", "--timeout"), ("interval_seconds", "--interval")], numeric: true))
        },
        .init(name: "get_screen", description: "Capture a PNG and inspect it. Auto prefers a useful AX tree (physical: the app at the display centre, or a frontmost app that does not fill the display; simulator: frontmost application, else the screen-centre one), then Vision OCR, then explicitly reports image-only. Method can force tree or ocr. Returns coordinate space, dimensions, diagnostics, and the image. The inline image is a reduced copy by default (longest edge 1568 px, at most 1 MiB; the image_* options change that) and structuredContent.inlineImage gives its size and scale. AX uses logical points, OCR normalized bounds. Capture/analysis are sequential and non-atomic.", fields: [platform, device, .init(name: "method", required: false, choices: ["auto", "tree", "ocr"]), displayField,
            .init(name: "compact", kind: .boolean, description: "Give the hierarchy in get_ui_tree's compact form.", required: false)] + imageFields, imagePath: "imagePath", imageFromResult: true) {
            $0.command(["screen"], options: $0.options([("display", "--display")]) + ($0["compact"]?.boolValue == true ? [CompactTree.option] : []),
                       operands: [$0.text("method", default: "auto")])
        },
        .init(name: "decode_accessibility_archive", description: "Inspect a saved local keyed archive in process through Foundation, without connecting to a device or launching a helper. Bounded data-only structural decoding preserves unknown classes/fields, decodes nested archives, and represents opaque data by byte count. Does not instantiate archived classes, produce a parsed physical hierarchy or establish numeric attribute meanings.", fields: [.init(name: "path")], readOnly: true) { ["decode-ax-archive", "--", $0.text("path")] },
        .init(name: "screenshot", description: "Capture a PNG to a local path and return it as MCP image content. The inline image is a reduced copy by default (longest edge 1568 px, at most 1 MiB; the image_* options change that) and structuredContent.inlineImage gives its size and scale; the saved file is always the full-resolution PNG. May replace an existing local file. A device whose display is off or locked can give a black picture; the receipt says so (blankImage).", fields: [platform, device, .init(name: "path", description: "Local output path ending in .png; prefer ignored tmp/."), displayField] + imageFields, imagePath: "path") { $0.command(["screenshot"], options: $0.options([("display", "--display")]), operands: [$0.text("path")]) },
        .init(name: "record_screen", description: "Record a finite screen video to a new host .mp4 path. Parent must exist; existing paths refused. Duration 1...300 seconds, always given: the CLI's open-ended record (no seconds, ended by SIGINT or SIGTERM) is not offered here, because a tool call cannot send a signal; h264 or hevc. Physical defaults to devicectl, which may lack capability; optional recording_backend coredevice uses in-process Apple negotiation, HEVC RTP decoding with VideoToolbox and AVFoundation encoding. Native publication requires owned stop/absence and tunnel-release acknowledgements. Native RTCP receiver reports are sent to the owned peer. The in-process backend restarts a lost stream up to three times into one movie and keeps what it captured as partial when it cannot recover; pictures are turned into the interface's orientation (pictureTurn). No automatic fallback or inline video; sound only with audio true. Metadata includes decoded duration/dimensions.", fields: [platform, device, .init(name: "path"), .init(name: "seconds", kind: .number), .init(name: "codec", required: false, choices: ["h264", "hevc"]), .init(name: "recording_backend", required: false, choices: ["devicectl", "coredevice"]),
            .init(name: "audio", kind: .boolean, description: "Physical with recording_backend coredevice: record the device's sound too. It captures what the device plays and plays nothing; some apps mute their player while the screen is captured.", required: false), displayField]) {
            $0.command(["record"], options: $0.options([("recording_backend", "--backend"), ("display", "--display")])
                           + ($0["audio"]?.boolValue == true ? ["--audio"] : []),
                       operands: [$0.text("path"), $0.number("seconds"), $0.text("codec", default: "h264")])
        },
        .init(name: "capture_frames", description: "Physical devices only: save the live screen as numbered JPEG files (frame-0001.jpg, …) plus frames.json in a host directory, from one in-process native video stream: Apple tunnel assertion and device lease, one owned AVConference screen-sharing stream, HEVC decoded with VideoToolbox, each saved frame cropped to the display's pixel size and encoded at JPEG quality 0.85. For repeated screenshots: the stream starts once (the first frame about a second or two after the call), then frames follow about every 65 ms; a single image is quicker with screenshot. Stops at count (1...1000, default 10, or 1000 with seconds alone), seconds after the first frame (0.5...300), or 1 GiB written. interval_ms (0...60000) saves one frame per interval from the first; frames are never closer than 33 ms. The directory is created if missing (parent must exist); a non-empty one is refused unless overwrite is true, which replaces same-named frames and the index. Returns per-frame file, offset, pixel size and bytes, first-frame delay, cleanup acknowledgements and lastFrame; the last frame is returned inline (reduced by the image_* options; image_include false leaves it out). Cancellation stops the stream and keeps the frames written so far, with frames.json marked interrupted. Simulators are refused: use screenshot. Sends no input. The screen-sharing indicator appears in the status bar while the stream runs.", fields: [device, .init(name: "directory", description: "Host directory for the frames; prefer tmp/."),
            .init(name: "count", kind: .integer, required: false), .init(name: "seconds", kind: .number, required: false),
            .init(name: "interval_ms", kind: .integer, required: false), .init(name: "overwrite", kind: .boolean, required: false)] + imageFields,
            imagePath: "lastFrame", imageFromResult: true) {
            $0.command(["frames"], platform: "physical", options: $0.options([("count", "--count"), ("seconds", "--seconds"), ("interval_ms", "--interval")], numeric: true)
                + ($0["overwrite"]?.boolValue == true ? ["--overwrite"] : []), operands: [$0.text("directory")])
        },
        .init(name: "double_tap", description: "Tap twice at normalized current-interface coordinates 0...1 (origin top left), or on an element: two 60 ms taps 160 ms apart, sent as one perform_gesture sequence on the same route, physical or simulator. \(elementGestureNote) Dispatch does not verify effect.", fields: [platform, device, optionalX, optionalY] + gestureSelector) {
            $0.command(["double-tap"], options: $0.optionalSelector, operands: $0.numbers(["x", "y"]))
        },
        .init(name: "tap", description: "Tap normalized current-interface coordinates 0...1, origin top left. Physical: in-process Apple CoreDevice; rechecks the awake primary display and maps orientation before input. Simulator (booted, by UUID or exact name): in-process host XPC to the simulator's dtuhidd HID daemon, with the simulator's display orientation read and mapped the same way; on an unfolded iPhone Duo the touch goes to the inner display (LCD-1) through its Universal HID touchscreen. Dispatch does not verify UI effect/release.", fields: [platform, device, x, y]) { $0.command(["tap"], operands: [$0.number("x"), $0.number("y")]) },
        .init(name: "drag", description: "Drag one contact from x1 y1 to x2 y2, or from an element's centre toward a direction (the CLI's drag and swipe). Current-interface normalized coordinates; seconds is the movement's duration, 0.03...10, default \(defaultPathSeconds) (a short one flicks, a long one drags). By element (by and text instead of x1...y2): the contact starts at the element's frame centre and moves toward up, down, left or right by travel, a share of the interface's height or width (0.05...1, default \(ElementGestureCommand.defaultTravel)), stopping at the interface's edge. \(elementGestureNote) Physical: in-process Apple CoreDevice with display geometry/orientation rechecks. Simulator (booted, by UUID or exact name): host XPC to its dtuhidd, orientation mapped as on a device. Sends a complete bounded schedule followed by release/barrier. Dispatch does not prove movement or release.", fields: [platform, device, .init(name: "x1", kind: .number, required: false), .init(name: "y1", kind: .number, required: false), .init(name: "x2", kind: .number, required: false), .init(name: "y2", kind: .number, required: false),
            .init(name: "seconds", kind: .number, description: "Duration of the movement, 0.03...10 seconds, default \(defaultPathSeconds).", required: false),
            .init(name: "toward", description: "By element only: the way the contact moves from the element's centre.", required: false, choices: DirectAccessibilityAction.SearchDirection.allCases.map(\.rawValue)),
            .init(name: "travel", kind: .number, description: "By element only: how far, a share of the interface's height (up, down) or width (left, right), 0.05...1, default \(ElementGestureCommand.defaultTravel).", required: false),
            .init(name: "from_edge", description: "With coordinates only, on a simulator or a physical device: the touch starts at this edge of the screen and says so, so the system's edge gestures (Home, the app switcher) take it instead of the app; the start must lie on that edge of the interface (within \(TouchEdge.band)).", required: false, choices: TouchEdge.allCases.map(\.rawValue))] + gestureSelector) {
            $0.command(["drag"], options: $0.optionalSelector + $0.options([("toward", ElementGestureCommand.towardOption)]) + $0.options([("travel", ElementGestureCommand.travelOption)], numeric: true) + $0.options([("from_edge", TouchEdge.option)]),
                       operands: $0.numbers(["x1", "y1", "x2", "y2", "seconds"]))
        },
        .init(name: "multi_tap", description: "Simultaneous contact and release after 80 ms at two to five normalized coordinate pairs, or on an element with contacts (2...5, default \(ElementGestureCommand.defaultContacts)) in a row through its centre along its longer side, at most \(Int(ElementGestureCommand.maximumSpacing)) points apart and inside its frame (only the centre is hit-tested), through in-process Apple Universal HID. \(elementGestureNote) Platform defaults to physical; a booted simulator (by UUID or exact name) receives the same reports through its dtuhidd Universal HID service. Dispatch does not verify UI effect/release; no helper or replay.", fields: [device, optionalPlatform, .init(name: "coordinates", kind: .array, description: "Flat numeric array [x1,y1,x2,y2,...], 4...10 values; not with a selector.", required: false),
            .init(name: "contacts", kind: .integer, description: "By element only: how many contacts, 2...5 (default \(ElementGestureCommand.defaultContacts)).", required: false)] + gestureSelector) {
            let numbers = ($0["coordinates"]?.arrayValue ?? []).map { value -> String in
                if case .int(let n) = value { return String(n) }; if case .double(let n) = value { return String(n) }; return ""
            }
            return $0.command(["multi-tap"], platform: $0.physicalByDefault, options: $0.optionalSelector + $0.options([("contacts", ElementGestureCommand.contactsOption)], numeric: true),
                              operands: numbers)
        },
        .init(name: "multi_drag", description: "Move two to five physical contacts along straight paths through in-process Apple CoreDevice. Current-interface normalized coordinates; duration 0.03...10 seconds. Contacts start together and release 1 ms after movement. Two-path Indigo input refuses overlapping/crossing paths; three-to-five paths use Universal HID. Platform defaults to physical; a booted simulator (by UUID or exact name) receives the same events through its dtuhidd digitizer and Universal HID services. Dispatch does not verify UI effect/release; no helper or replay.", fields: [device, optionalPlatform, .init(name: "paths", kind: .array, description: "Flat array [startX,startY,endX,endY,...], 8...20 numbers, four per contact."), .init(name: "seconds", kind: .number)]) {
            let paths = ($0["paths"]?.arrayValue ?? []).map { value -> String in
                if case .int(let n) = value { return String(n) }; if case .double(let n) = value { return String(n) }; return ""
            }
            return $0.command(["multi-drag"], platform: $0.physicalByDefault, operands: [$0.number("seconds")] + paths)
        },
        .init(name: "pinch", description: "Horizontal two-contact pinch/spread through in-process Apple CoreDevice. Current-interface normalized center; positive start/end spans are fractions of screen width and all endpoints must fit. Smaller end span pinches inward, larger spreads outward. Duration 0.03...10 seconds. Fresh display checks and complete paired lift apply; dispatch does not prove zoom/release. Platform defaults to physical; a booted simulator (by UUID or exact name) receives both contacts through its dtuhidd digitizer service. No helper or replay.", fields: [device, optionalPlatform, .init(name: "center_x", kind: .number), .init(name: "center_y", kind: .number), .init(name: "start_span", kind: .number), .init(name: "end_span", kind: .number), .init(name: "seconds", kind: .number)]) {
            $0.command(["pinch"], platform: $0.physicalByDefault, operands: ["center_x", "center_y", "start_span", "end_span", "seconds"].map($0.number))
        },
        .init(name: "type_text", description: "Type at current focus as in-process Apple Indigo keyboard events, without a helper or clipboard change. The device maps key codes to characters with its own hardware-keyboard layout, so give layout (default us; names from list_keyboard_layouts, such as spanish-iso, german, french). Accepts 1...512 characters that layout produces with Shift, Option or one dead key, plus tab and LF newline; the first character it cannot produce refuses the whole text before anything is sent. Platform defaults to physical, whose layout cannot be read (receipt deviceLayout not-read); a booted simulator's layout setting is read first, a different explicit layout is refused and hw=Automatic, the default, is reported as deviceLayout automatic (not a fault; detect_keyboard_layout finds what it resolves to). The device's keyboard type (ANSI, ISO or JIS) also changes what some keys type in some layouts (between ANSI and ISO two keys in 13 layouts, such as latin-american; JIS more), so give keyboard_type when it matters (default iso; it cannot be read; detect_keyboard_layout reports it where the layout's tables differ, and list_keyboard_layouts says which layouts they differ in). The receipt names the keyboardType the table was built for. Caps Lock, focus and app behavior can still alter output; verify the field. No automatic replay. For other text use set_element_value, which replaces a named element's whole value, or on a physical device paste_text, which replaces the clipboard. On an Apple Watch type taps the on-screen keys of the text-input sheet (press the field first; with handwriting showing it refuses: choose Keyboard with Change input method). A physical watch sleeps: its display dims within seconds and its link drops between calls, so open an app on it first (Apple's Home app brings the link back), set a long Wake Duration (Settings › Display & Brightness, 70 seconds), and send the launch and the steps after it in one run_batch; pid names the app (or the sheet) when the watch's foreground cannot be read.", fields: [device, .init(name: "platform", required: false, choices: ["physical", "simulator"]), .init(name: "text", description: "The text; or text_file.", required: false), .init(name: "text_file", description: "Instead of the text: a file on the server's Mac (relative to its working directory) holding it, so a password is not in the call; one trailing line ending is dropped. The text is then never echoed in a refusal or read-back.", required: false), .init(name: "layout", description: "Keyboard layout the device uses (default us); see list_keyboard_layouts.", required: false),
                .init(name: "keyboard_type", description: "The device's keyboard type (default iso); matters only in layouts whose tables differ by type.", required: false, choices: KeyboardLayout.KeyboardType.names),
                .init(name: "pid", kind: .integer, description: "Physical Apple Watch only: the app whose text-input sheet to type into, or the sheet's own process, when the watch's foreground cannot be read.", required: false)]) {
            $0.command(["type"], platform: $0.physicalByDefault, options: $0.options([("layout", "--layout"), ("keyboard_type", "--keyboard-type")]) + $0.options([("pid", "--pid")], numeric: true) + $0.textFile, operands: $0.enteredText("text"))
        },
        .init(name: "detect_keyboard_layout", description: "Find out which hardware-keyboard layout, and where it matters which keyboard type, a device applies to typed keys, to pass as type_text's layout and keyboard_type. Types a short probe into one settable text field selected by exact identifier or label (the press_element guards, as for set_element_value) and compares what arrives with what every keyboard layout on this Mac would type under each keyboard type (ANSI, ISO, JIS). The probe is computed from those tables (letter, digit and punctuation keys with and without Shift; never Option, Return, Tab, space or arrows; no dead key left pending). Steps: read the field through the tree, set_element_value it to \"x\", type the probe, read it back, delete what is there with backspaces and, if it does not read as before, set the first value back; the result reports restore.status and restore.confirmed. status is detected (one layout; typeTextFields gives type_text's layout and, when it matters, keyboard_type), ambiguous (several layouts the probe cannot tell apart, all listed) or no-match (with the text that arrived and hints); it never picks one silently. keyboardTypeStatus is determined (keyboardType is the type to pass; keyboardTypes lists the types that type the layout alike), not-needed (the layout types the same under every type) or undetermined (the matching types type it differently on keys the probe does not press). Autocorrection, auto-capitalisation, smart punctuation and input methods change what arrives: use a plain field with them off (the probe app's probe.text.field is the reference). On a simulator the result also reports the simulator's own setting and whether it agrees. Platform defaults to physical. Sends input; changes no setting.", fields: [device, optionalPlatform, .init(name: "pid", kind: .integer, required: false), .init(name: "by", choices: ["identifier", "label"]), .init(name: "text", description: "Exact selector of the text field, 1...4096 UTF-8 bytes."), selectorIndex]) {
            $0.command(["detect-layout"], platform: $0.physicalByDefault, options: $0.selector)
        },
        .init(name: "list_keyboard_layouts", description: "List the keyboard layout names type_text accepts: the layouts this Mac ships, with name, macOS identifier, localized name and keyboardTypes, the keyboard types grouped by the table they give (one group when the type does not matter for that layout). Names match ignoring case, spaces and punctuation. Contacts no device.", fields: [], readOnly: true) { _ in ["keyboard-layouts"] },
        .init(name: "press_button", description: "Press a hardware button in process. Physical (CoreDevice/RemoteXPC): home, lock, volume-up, volume-down, and on an Apple Watch side and action (another device is refused before input). Simulator (booted, by UUID or exact name; dtuhidd): the same four, plus, on an Apple Watch simulator, side (the side button, consumer usage 0x95; opened Control Center on watchOS 27.2) and action (the Apple Watch Ultra's Action button, page 0xFF01 usage 0x200; no effect on a watch without one). No helper executable. UI effect/release is not verified by dispatch; lock toggles the display.", fields: [platform, device, .init(name: "button")]) { $0.command(["button"], operands: [$0.text("button")]) },
        .init(name: "wake_device", description: "Wake a physical device whose display is off. Reads Apple's display and passcode state twice; only if the primary display is off both times, presses the side button once in process and reads the state again. If the display is then on and no passcode is required, presses Home once to leave the lock screen unless dismiss_lock_screen is false. Never presses when the display is on or its state is unknown, never repeats the press, never enters a passcode. Returns status already-awake, awake, awake-locked, not-awake or unknown-display-state with the observed display power; an awake display does not prove the UI is unlocked, so inspect afterward. On an Apple TV, which has no side button, it does what press_remote wake does: a screenshot tells whether it is asleep, Home is pressed once only then (after waiting up to about a minute while the device's HID service is not ready), and screenshots confirm the wake (status already-awake, awake or not-awake); the television may come on.", fields: [device, .init(name: "dismiss_lock_screen", kind: .boolean, required: false)], answerExitCodes: [0, 1]) {
            $0.command([DirectPhysicalWake.operation], platform: "physical", options: $0["dismiss_lock_screen"]?.boolValue == false ? [DirectPhysicalWake.noDismissFlag] : [])
        },
        .init(name: "press_key", description: "Send one named key, alone or with modifiers, as in-process Apple Indigo HID at the current focus. key: return, escape, backspace, tab, space, the arrows up/down/left/right, delete-forward, home, end, page-up, page-down, a...z, 0...9, minus, equal, left-bracket, right-bracket, backslash, semicolon, quote, grave, comma, period, slash, f1...f12; a letter, digit or punctuation name is a key by its place on a US keyboard, and the device's layout says what it types. modifiers holds command, shift, option or control around the key, for example key a with modifiers [command] for Command-A. Platform defaults to physical (CoreDevice); a booted simulator receives it through its dtuhidd keyboard service; an Apple Watch simulator refuses it. Does not focus, type text or paste. The nine original keys alone are one 80 ms press; anything else one keyboard schedule (modifiers down, key, modifiers up) with transport barriers. The result has route single-press or keyboard-schedule. UI effect/release remain unverified by dispatch. No helper executable or automatic replay.", fields: [device, optionalPlatform, .init(name: "key", choices: DirectPhysicalKeyboard.keyNames),
            .init(name: "modifiers", kind: .stringArray, description: "Optional modifiers held around the key: command, shift, option, control, each at most once.", required: false)]) {
            $0.command(["key"], platform: $0.physicalByDefault, options: $0.repeated([("modifiers", "--modifier")]), operands: [$0.text("key")])
        },
        .init(name: "paste_text", description: "Physical Unicode paste using Apple devicectl clipboard copy and in-process CoreDevice Command+V. Replaces the device clipboard, then sends one paste sequence at the focused caret/selection. Does not focus a field, select all, submit, restore the clipboard, or retry. 1...65536 UTF-8 bytes without NUL. A permission prompt may interpose; inspect the field to verify insertion. No third-party helper executable.", fields: [device, .init(name: "text")]) {
            $0.command(["paste"], platform: "physical", operands: [$0.text("text")])
        },
        .init(name: "long_press", description: "Hold one touch at current-interface normalized x/y, or on an element, for 0.1...10 seconds, then release. \(elementGestureNote) Platform defaults to physical (in-process Apple CoreDevice, with primary display geometry/orientation rechecks); a booted simulator receives it through its dtuhidd digitizer service, orientation mapped as on a device. App gesture thresholds vary; receipt does not verify effect/release. No helper executable, replay or AX fallback. Process/transport interruption can prevent release.", fields: [device, optionalPlatform, optionalX, optionalY, .init(name: "seconds", kind: .number)] + gestureSelector) {
            $0.command(["long-press"], platform: $0.physicalByDefault, options: $0.optionalSelector, operands: $0.numbers(["x", "y", "seconds"]))
        },
        .init(name: "perform_gesture", description: "Send one bounded touch sequence through in-process Apple Universal HID; no helper executable. Platform defaults to physical; a booted simulator (by UUID or exact name) receives the same reports through its dtuhidd Universal HID service. sequence is JSON {frames:[{ms:integer,touches:[{id:integer,x:number,y:number}]}]}; 2...512 complete-state frames, first ms=0 with a touch, strictly increasing times through 10000 ms, last touches empty. IDs form 0...N-1, N<=5. Coordinates normalized in the current interface, with fresh display checks. Omitted contacts release at their last position; IDs may touch again. Supports sampled paths, holds, and repeated taps with no automatic interpolation or replay. Dispatch does not verify effect, timing, or release.", fields: [device, optionalPlatform, .init(name: "sequence", description: "JSON sequence, maximum 65536 UTF-8 bytes; each frame lists all active touches."),
            .init(name: "from_edge", description: "One contact only, on a simulator or a physical device: the touch starts at this edge of the screen and says so, so the system takes it (a slow move up from the bottom then aside, held, puts the app in split view on an iPhone Duo's inner display); the first frame must lie on that edge of the interface (within \(TouchEdge.band)). A quick move up from the bottom edge is the Home gesture, which leaves the app.", required: false, choices: TouchEdge.allCases.map(\.rawValue))]) {
            $0.command(["gesture"], platform: $0.physicalByDefault, options: $0.options([("from_edge", TouchEdge.option)]), operands: [$0.text("sequence")])
        },
        .init(name: "app_action", description: "Install, uninstall, launch, terminate an app, or open a URL. Value is a host app path for install, a URL for open-url, otherwise a bundle identifier; physical terminate also takes a PID, and resolves a bundle to its one running process first (none or several: nothing is terminated). Launch only: app_arguments, environment (NAME=VALUE strings), language (such as es) and locale (such as es_ES) for that launch, which change no device setting; relaunch true ends a running copy first, without which a running app is brought to the front and may ignore the arguments. Apple's tool returns once the app has started, before it is in front, and the result says so in a note; wait_front true then looks, read-only, until the foreground application is the launched process (selected as get_ui_tree without pid selects it), at most wait_front_seconds (1...60, default 10): front.inFront and front.elapsedSeconds say whether and when, status timed-out is not an error (exit 124 as wait_for_element's timeout), and front-unknown says why no look could be made (such as an Apple TV the tool is not paired with); the app is launched either way, and nothing is pressed. Uninstall deletes app data.", fields: [
            platform, device, .init(name: "operation", choices: ["install", "uninstall", "launch", "terminate", "open-url"]), .init(name: "value"),
            .init(name: "app_arguments", kind: .stringArray, description: "Launch: arguments passed to the app, at most 64.", required: false),
            .init(name: "environment", kind: .stringArray, description: "Launch: NAME=VALUE variables for the app, at most 64.", required: false),
            .init(name: "language", description: "Launch: the app's language, such as es or pt-BR.", required: false),
            .init(name: "locale", description: "Launch: the app's locale, such as es_ES.", required: false),
            .init(name: "relaunch", kind: .boolean, required: false),
            .init(name: "wait_front", kind: .boolean, description: "Launch: wait, read-only, until the app is the foreground application.", required: false),
            .init(name: "wait_front_seconds", kind: .number, description: "Launch with wait_front: the longest wait, 1...60 seconds (default 10).", required: false)],
            answerExitCodes: [0, LaunchFront.timeoutExitCode]) { arguments in
            guard arguments.text("operation") == "launch" else {
                return arguments.command([arguments.text("operation")], operands: [arguments.text("value")])
            }
            // The bundle precedes `--`, which here starts the app's own arguments.
            let options = arguments.repeated([("environment", "--env")]) + arguments.options([("language", "--language"), ("locale", "--locale")])
                + (arguments["relaunch"]?.boolValue == true ? ["--relaunch"] : [])
                + (arguments["wait_front"]?.boolValue == true ? [LaunchFront.flag] : [])
                + arguments.options([("wait_front_seconds", LaunchFront.secondsOption)], numeric: true)
            return arguments.command(["launch"], options: options + [arguments.text("value")],
                                     operands: (arguments["app_arguments"]?.arrayValue ?? []).compactMap(\.stringValue))
        },
        .init(name: "device_settings", description: "Change a device's or booted simulator's state through Apple's devicectl, which addresses a simulator by UUID (an exact name given in device is resolved to it first). operation rotate: orientation (portrait, portrait-upside-down, landscape-left, landscape-right); an app that supports fewer orientations stays as it is, so read the tree after. settings: any of appearance (light, dark), text_size (extra-small ... extra-extra-extra-large, accessibility-medium ... accessibility-extra-extra-extra-large), increase_contrast and reduce_motion (on, off); or, alone in a call of its own, voiceover (on, off; turn it off again, since it changes how every touch is taken) or standby (show, hide; show only from the lock screen) with standby_seconds (1...600) to keep it up and wait, or biometrics (on, off: Face ID or Touch ID enrolment, so an app's biometric prompt can appear; read it with read_settings biometrics true; match or nomatch, on a simulator only, answers the prompt on its screen with a matching or a non-matching face; a failed match leaves Face ID's alert, whose buttons are in LocalAuthenticationUIService's tree with the identifiers com.apple.localauthentication.ax.authentication.button.cancel and .try-again), or hardware_keyboard (on, off): iOS counts a hardware keyboard as attached, so it shows no software keyboard and an app lays itself out as if none were on screen, while type_text, set_element_value and fill_element still enter text; on a booted simulator it stays until switched off or the simulator shuts down and cannot be read back. On a physical iPhone or iPad it lasts only while something holds it, so this tool refuses it there: put [\"settings\",\"--hardware-keyboard\",\"on\"] and [\"settings\",\"--hardware-keyboard\",\"off\"] around the steps of run_batch instead. location: latitude and longitude in decimal degrees, or clear true. status-bar: any of time, battery_level (0...100), battery_state (draining, charging, charged), wifi_bars (1...3), cellular_bars (1...5), data_network, or clear true. On a physical device these change the owner's device: ask first.", fields: [
            platform, device, .init(name: "operation", choices: ["rotate", "settings", "location", "status-bar"]),
            .init(name: "orientation", required: false, choices: DeviceSettings.orientations.map(\.name)),
            .init(name: "appearance", required: false, choices: ["light", "dark"]),
            .init(name: "text_size", required: false, choices: DeviceSettings.textSizes),
            .init(name: "increase_contrast", required: false, choices: ["on", "off"]),
            .init(name: "reduce_motion", required: false, choices: ["on", "off"]),
            .init(name: "voiceover", required: false, choices: ["on", "off"]),
            .init(name: "standby", required: false, choices: ["show", "hide"]),
            .init(name: "standby_seconds", kind: .integer, required: false),
            .init(name: "biometrics", required: false, choices: ["on", "off", "match", "nomatch"]),
            .init(name: "hardware_keyboard", required: false, choices: SimulatorHardwareKeyboard.states),
            .init(name: "latitude", kind: .number, required: false), .init(name: "longitude", kind: .number, required: false),
            .init(name: "time", required: false), .init(name: "battery_level", kind: .integer, required: false),
            .init(name: "battery_state", required: false, choices: DeviceSettings.batteryStates),
            .init(name: "wifi_bars", kind: .integer, required: false), .init(name: "cellular_bars", kind: .integer, required: false),
            .init(name: "data_network", required: false, choices: DeviceSettings.dataNetworks),
            .init(name: "clear", kind: .boolean, required: false)]) { arguments in
            let clear = arguments["clear"]?.boolValue == true ? ["--clear"] : []
            switch arguments.text("operation") {
            case "rotate":
                return arguments.command(["rotate"], operands: [arguments.text("orientation")])
            case "settings":
                return arguments.command(["settings"], options: arguments.options([("appearance", "--appearance"), ("text_size", "--text-size"),
                    ("increase_contrast", "--increase-contrast"), ("reduce_motion", "--reduce-motion"), ("voiceover", "--voiceover"),
                    ("standby", "--standby"), ("biometrics", "--biometrics"), ("hardware_keyboard", "--hardware-keyboard")]) + arguments.options([("standby_seconds", "--standby-seconds")], numeric: true))
            case "location":
                guard clear.isEmpty else { return arguments.command(["location"], options: clear) }
                return arguments.command(["location"], operands: ["\(arguments.number("latitude")),\(arguments.number("longitude"))"])
            default:
                return arguments.command(["status-bar"], options: clear + arguments.options([("time", "--time"), ("battery_state", "--battery-state"),
                    ("data_network", "--data-network")]) + arguments.options([("battery_level", "--battery-level"), ("wifi_bars", "--wifi-bars"),
                    ("cellular_bars", "--cellular-bars")], numeric: true))
            }
        },
        .init(name: "read_settings", description: "Read a device's or booted simulator's current interface settings through devicectl device info appearance; read-only: userInterfaceStyle, textSize, increaseContrast, reduceMotion, reduceTransparency, largerAccessibilitySizesEnabled and others. Read before device_settings operation settings, to put the values back afterwards. With biometrics true it reads instead the biometric enrolment (devicectl device settings biometrics: each type, Face ID or Touch ID, and whether it is enabled).", fields: [platform, device, .init(name: "biometrics", kind: .boolean, required: false)], readOnly: true) {
            $0.command(["settings"], options: $0["biometrics"]?.boolValue == true ? ["--biometrics=state"] : [])
        },
        .init(name: "read_clipboard", description: "Read the text on a device's or booted simulator's clipboard through devicectl; read-only. Returns text (the first item, at most 1 MiB), contentType and bytes, or empty true.", fields: [platform, device], readOnly: true) {
            $0.command(["clipboard"])
        },
        .init(name: "write_clipboard", description: "Put text on a device's or booted simulator's clipboard through devicectl device pasteboard copy (the text on its standard input), replacing what the clipboard held; nothing is pasted. Give text, or text_file. The result gives the text's bytes and characters, never the text; read it back with read_clipboard.", fields: [platform, device,
            .init(name: "text", description: "The text, 1...1048576 UTF-8 bytes without NUL. Or text_file.", required: false),
            .init(name: "text_file", description: "Instead of the text: a file on the server's Mac (relative to its working directory) holding it, so the text is not in the call; one trailing line ending is dropped.", required: false)]) {
            // With neither field the empty --set= is refused as no text, so the call never becomes a read.
            $0.command(["clipboard"], options: ($0["text"] == nil && $0["text_file"] != nil ? [] : ["\(ClipboardWriteCommand.option)=\($0.text("text"))"]) + $0.textFile)
        },
        .init(name: "app_data", description: "Physical app-container listing or raw pull/push. Remote paths are relative; '.' means root. Listing is nonrecursive. pull and push copy a file or a whole directory with everything under it; pull of '.' saves the whole container as a folder. Copies may overwrite selected destinations and nothing can be deleted; app access is permission-dependent.", fields: [device, .init(name: "operation", choices: ["files", "pull", "push"]), .init(name: "bundle_id"), .init(name: "remote_path"), .init(name: "local_path", required: false)]) {
            let op = $0.text("operation")
            let paths = op == "files" ? [$0.text("remote_path")] : (op == "pull" ? [$0.text("remote_path"), $0.text("local_path")] : [$0.text("local_path"), $0.text("remote_path")])
            return $0.command(["files", op == "files" ? "list" : op], platform: "physical", operands: [$0.text("bundle_id")] + paths)
        },
        .init(name: "list_reports", description: "List saved physical report metadata without recursion. Optional relative directory, default '.'. It does not read the reports' contents.", fields: [device, .init(name: "directory", required: false)], readOnly: true) { $0.command(["reports", "list"], platform: "physical", operands: [$0.text("directory", default: ".")]) },
        .init(name: "download_report", description: "Download a selected saved physical report to a host path. May overwrite that destination. No parsing or symbolication.", fields: [device, .init(name: "remote_path"), .init(name: "local_path")]) { $0.command(["reports", "get"], platform: "physical", operands: [$0.text("remote_path"), $0.text("local_path")]) },
        .init(name: "build_run", description: "Build an iOS Xcode project/workspace, install and restart its app. Executes the project's build scripts. Explicit scheme required; configuration defaults Debug. Physical builds use signing assets already on the Mac unless allow_provisioning_updates is true, which lets Xcode use the developer account signed in to Xcode to create or change certificates, app IDs and profiles on Apple's developer services; physical-only, off by default; ask the user before enabling. It never registers a device with a team: a device the team lacks is added from Xcode first. Requires xcsift. Does not verify UI health.", fields: [platform, device, .init(name: "project"), .init(name: "scheme"), .init(name: "configuration", required: false), .init(name: "app_target", required: false),
            .init(name: "allow_provisioning_updates", kind: .boolean, description: "Physical only. Pass -allowProvisioningUpdates: Xcode contacts Apple's developer services with the user's account and may create or update certificates, app IDs and provisioning profiles.", required: false),
            .init(name: "build_timeout_seconds", kind: .integer, description: "Stop xcodebuild after this many seconds, 30...7200, before anything reaches the device; the failure names the log so far. No deadline when omitted.", required: false)]) {
            $0.command(["build-run"], options: $0.options([("configuration", "--configuration"), ("app_target", "--app-target")])
                + $0.options([("build_timeout_seconds", BuildRunCommand.buildTimeoutOption)], numeric: true)
                + ($0["allow_provisioning_updates"]?.boolValue == true ? [BuildRunCommand.provisioningUpdatesFlag] : []),
                operands: [$0.text("project"), $0.text("scheme")])
        },
        .init(name: "simulator_state", description: "Boot or shut down a selected simulator. Shutdown interrupts running apps; no erase or delete operation is exposed.", fields: [device, .init(name: "operation", choices: ["boot", "shutdown"])]) { $0.command([$0.text("operation")], platform: "simulator") },
        .init(name: "list_profiles", description: "List a physical device's installed configuration and provisioning profiles through devicectl (device profile list), each with its identifier, name and whether its removal is disallowed. Read-only.", fields: [device], readOnly: true) {
            $0.command(["profile", "list"], platform: "physical")
        },
        .init(name: "remove_profile", description: "Remove one installed profile from a physical device by the identifier list_profiles shows (devicectl device profile remove). type (configuration or provisioning) is optional. Removing Apple's watchOS logging profile switches the watch's log streaming off; Apple's instructions then restart the watch (reboot_device). Ask the user before removing a profile.", fields: [device, .init(name: "identifier"), .init(name: "type", required: false, choices: ProfileCommand.types)]) {
            $0.command(["profile", "remove"], platform: "physical", options: $0.options([("type", "--type")]), operands: [$0.text("identifier")])
        },
        .init(name: "reboot_device", description: "Restart a physical device (a full reboot through devicectl) or a simulator (shut down and booted again through simctl). Running apps are interrupted. On a device it returns once the device has accepted the reboot, not when it is back: follow it with device_readiness or list_devices. A device with a passcode is locked afterwards, and most input waits for someone to unlock it. Any call to a sleeping Apple TV may switch on its television. Ask the user before rebooting a device.", fields: [platform, device]) {
            $0.command(["reboot"])
        },
        .init(name: "ocr_image", description: "Recognize text in a local image using Vision. Normalized top-left bounds. Accuracy depends on the picture; read the confidence of each line.", fields: [.init(name: "path")], readOnly: true) { ["ocr", "--", $0.text("path")] }
    ] + appDiagnostics + otherFamilies

    /// A simulator's display for captures (screenshot, get_screen, record_screen).
    static let displayField = MCPField(name: "display", description: "Simulator only: the display to capture, by name (LCD-1), device name (primary-1) or screen ID (3) from list_displays. Default: the display the interface is on (the primary one, or LCD-1 while an iPhone Duo is unfolded). get_screen describes any other display by OCR only.", required: false)

    /// Displays, the Apple TV remote and the Digital Crown (docs/guides/apple-watch.md).
    static let otherFamilies: [MCPToolDefinition] = [
        .init(name: "list_displays", description: "Simulator only: list a booted simulator's displays from its display information (dtdeviceinfod): screen ID, name, device name, type, pixel and point size, backlight state, active flag, current orientation, whether it is primary and whether it can be captured. An iPhone Duo lists two integrated displays (LCD, primary; LCD-1). interfaceDisplay is the one trees, waits, actions, touch and default captures follow: the primary display, or the one awake integrated display when that is another one (LCD-1 while the Duo is unfolded). Captures take display to choose another. On a foldable simulator, hinge gives one angle sample and a posture (closed, partially-open, flat) that manzanero derives from it. Read-only.", fields: [device], readOnly: true) {
            $0.command(["displays"], platform: "simulator")
        },
        .init(name: "run_batch", description: "Run several commands for one device in one call, in the order given, instead of one tool call per step. steps is an array of commands; each command is an array of the words of one manzanero CLI command without its target, for example [[\"press\",\"--id\",\"login\"],[\"type\",\"hello\"],[\"wait\",\"--label\",\"Welcome\",\"--timeout\",\"5\"]]. At most 30 steps. Every step is checked before any runs, so a mistake in a later step sends nothing. Each step then runs exactly as it would alone, with the same guards, lease and quarantine; the batch stops at the first step that fails or exits non-zero (a wait that times out), and returns one result per step that ran, failedStep, and the steps not run. Earlier steps are not undone and nothing is repeated: inspect the device before continuing. On a physical device the details and displays are read once for all steps and the lock state once at the end (displayChanged and passcodeRequired in the result, not in each step's). handoff and another batch cannot be steps. [\"hold\",\"x\",\"y\"] keeps one contact down while the following steps run and [\"release\"] lifts it (the end of the batch, a failed step or a cancellation also release it); touch steps in between join the held contact's stream as extra contacts (at most four), while waits, presses, trees, buttons and keys run as usual, so each later step can act on a fresh look. One hold at a time. [\"settings\",\"--hardware-keyboard\",\"on\"] keeps the software keyboard away while the following steps run and [\"settings\",\"--hardware-keyboard\",\"off\"] brings it back (the end of the batch, a failed step or a cancellation also switch it off); on a physical iPhone or iPad this is the way to have it from MCP, since there it lasts only while the batch holds it. The CLI words are those of `manzanero --help`, not MCP tool names.", fields: [platform, device, .init(name: "steps", kind: .commandArray, description: "The commands, each an array of CLI words without --device or --simulator.")], answerExitCodes: [0, 1]) { arguments in
            let steps = (arguments["steps"]?.arrayValue ?? []).map { ($0.arrayValue ?? []).compactMap(\.stringValue) }
            let json = (try? JSONSerialization.data(withJSONObject: steps)).map { String(decoding: $0, as: UTF8.self) } ?? "[]"
            return arguments.command(["batch"], operands: [json])
        },
        .init(name: "press_remote",description: "Apple TV: press one Siri Remote button in process. platform defaults to simulator (booted, by UUID or exact name; the simulator's dtuhidd); physical sends the same usages over CoreDevice to an Apple TV, after reading from its details that it is one. Any call to a sleeping physical Apple TV may switch it on, and its television with it. up/down/left/right move focus and select clicks the focused item (keyboard usages, which tvOS treats as the remote's arrows and click); menu goes back one level (consumer 0x46), home opens the Home Screen (consumer 0x40) and play-pause toggles playback (consumer 0xCD). swipe-up, swipe-down, swipe-left and swipe-right draw one finger across the remote's touch surface (a touch-pad service created in the HID daemon for the call, on a simulator and on a physical Apple TV): focus moves several items, where an arrow moves one. gesture with sequence draws one contact on the touch surface along a path: sequence is perform_gesture's JSON with every touch's id 0 and points 0...1 from the surface's top-left corner, under the same limits; the contact goes down at the first frame, moves in a straight line from each frame to the next (a report every 20 ms, as a swipe's) and lifts at the frame with no touch. tap touches the surface at its centre and lifts with no click, for 0.08 s or hold_seconds. Neither presses select. A gesture's first point only sets where the path starts on the surface: an app sees the movement, not the point, so there is no field for a point. sleep and wake are for a physical Apple TV only and are whole sequences, not one press: sleep opens Control Centre with the power button and presses Power Off there by accessibility, by its identifier, with no remote select, then checks that screenshots stop; wake presses Home once on a device that gives no screenshot; each sends nothing when the device is already so, and the result's status says what happened. Apple TV has no touch screen: tap and other touch tools are refused there; gesture and tap here draw on the remote's surface instead. Another family is refused before any input. Dispatch does not verify the UI effect; inspect the tree or a screenshot.", fields: [device, .init(name: "platform", description: "simulator (default) or physical.", required: false, choices: ["physical", "simulator"]), .init(name: "button", choices: AppleTVRemote.forms), .init(name: "hold_seconds", kind: .number, description: "Optional long press, 0.08...3 seconds; on a simulator 1.5 on home opens Control Centre. On a physical device select, the arrows, menu and play-pause can be held (a held select is a long press) and home cannot. With tap: how long the contact rests on the touch surface (default 0.08).", required: false),
            .init(name: "travel", kind: .number, description: "For a swipe only: its length as a share of the touch surface, 0.05...0.9 (default 0.5).", required: false),
            .init(name: "swipe_seconds", kind: .number, description: "For a swipe only: its duration, 0.04...2 seconds (default 0.4; on a physical Apple TV a swipe of 0.2 s or less often moves nothing).", required: false),
            .init(name: "report_focus", kind: .boolean, description: "After the press, read a fresh tree and return the focused element (label, identifier, value, frame) as focus, so no screenshot is needed to find it. On a physical Apple TV it needs the tool's own tunnel (manzanero pair); otherwise focusUnavailable says why. Not for sleep or wake.", required: false),
            .init(name: "sequence", description: "With button gesture only, and required there: the path as perform_gesture's JSON, {frames:[{ms:integer,touches:[{id:0,x:number,y:number}]}]}, one contact (id 0), 2...512 frames from ms 0 to at most 10000, the last with touches:[]; points 0...1 from the touch surface's top-left corner.", required: false)]) {
            $0.command(["remote"], platform: $0.text("platform", default: "simulator"),
                       options: $0.options([("hold_seconds", "--hold"), ("travel", "--travel"), ("swipe_seconds", "--seconds")], numeric: true)
                           + ($0["report_focus"]?.boolValue == true ? [RemoteFocusReport.flag] : []),
                       operands: [$0.text("button")] + ($0["sequence"]?.stringValue.map { [$0] } ?? []))
        },
        .init(name: "scrub_video", description: "Apple TV (simulator by default, or physical): move Apple's video player to a time. Reads the player's times from the accessibility tree (AXElapsedTime, AXRemainingTime, the preview marker; any language), presses play-pause once if the controls are hidden (pause, controls shown), swipes the paused preview toward the time reading it after each swipe (at most 12), then presses select, which commits and plays from there. Returns targetSeconds, startSeconds, reachedSeconds, lengthSeconds, the steps and status reached or not-reached. to is seconds (95), mm:ss, h:mm:ss or a share of the length (40%). Works over protected video: the times come from the controls, not the picture. On a physical Apple TV the reads need the tool's own pairing.", fields: [device, .init(name: "platform", description: "simulator (default) or physical.", required: false, choices: ["physical", "simulator"]), .init(name: "to"), .init(name: "tolerance_seconds", kind: .integer, required: false)], answerExitCodes: [0, 1]) {
            $0.command(["scrub"], platform: $0.text("platform", default: "simulator"),
                       options: $0.options([("to", "--to")]) + $0.options([("tolerance_seconds", "--tolerance")], numeric: true))
        },
        .init(name: "rotate_crown", description: "Apple Watch: turn the Digital Crown in process. platform defaults to simulator (booted, by UUID or exact name; the simulator's dtuhidd scroll service); physical sends the same steps to a watch's own hid.scroll service, after reading from its details that it is an Apple Watch. units is a non-zero integer, -10000...10000; positive scrolls toward later content. It is sent as events 1 s apart, slow enough that watchOS does not accelerate them; events (1...20, default the fewest of at most 1000 units) splits it evenly. Measured on a watchOS 27.2 simulator: 200 units moved a SwiftUI digitalCrownRotation value by 1 at low sensitivity; Watch Settings' list moved one row per event of 100 units or more and not at all for smaller events, so scroll lists with events. Another family is refused before any input. Dispatch does not verify the effect; inspect the tree.", fields: [device, .init(name: "units", kind: .integer), .init(name: "events", kind: .integer, required: false), .init(name: "platform", description: "simulator (default) or physical.", required: false, choices: ["physical", "simulator"])]) {
            $0.command(["crown"], platform: $0.text("platform", default: "simulator"), options: $0.options([("events", "--events")], numeric: true), operands: [$0.number("units")])
        },
        .init(name: "fold_device", description: "Foldable simulator only (iPhone Duo, booted, by UUID or exact name): fold closes the hinge (0 degrees) and waits until the outer display LCD is awake and the inner LCD-1 off; unfold opens it (180 degrees) and waits for the inner display, where the interface is in landscape. One vendor-defined HID event (the one Device Hub's hinge control sends) through the simulator's dtuhidd, then display-information reads every 250 ms for at most 20 s. The result names activeDisplay and says whether it was observed (displayObserved). A simulator without two integrated displays, or a physical device, is refused before any input.", fields: [device, .init(name: "state", choices: ["fold", "unfold"])]) {
            $0.command([$0.text("state")], platform: "simulator")
        },
        .init(name: "set_hinge_angle", description: "Foldable simulator only (iPhone Duo, booted, by UUID or exact name): set the hinge to degrees, 0 (closed) ... 180 (fully open); the simulator animates to it. Whether an intermediate angle swaps the active display depends on the path (0 to 110 in one step unfolded, small steps to 110 did not), so the result only reports the display awake right after sending; use fold_device for a confirmed display. Refused on other simulators and physical devices before any input.", fields: [device, .init(name: "degrees", kind: .number)]) {
            $0.command(["hinge"], platform: "simulator", operands: [$0.number("degrees")])
        },
        .init(name: "get_hinge_angle", description: "Foldable simulator only (iPhone Duo, booted, by UUID or exact name): read the hinge angle once from CoreDevice's hinge-angle stream on the simulator's dtdeviceinfod (the first sample, then the stream is closed): angle, mechanicalAngle, minAngle (0), maxAngle (180), velocity and isAngleValid, in degrees, with the integrated display awake (activeDisplay) and a posture derived by manzanero (closed up to 5 degrees, flat from 175, else partially-open; not reported by the simulator). 0 is closed, 180 fully open. Read-only; other simulators and physical devices are refused.", fields: [device], readOnly: true) {
            $0.command(["hinge"], platform: "simulator")
        },
    ]

    /// `logs`, `console` and `last-crash` (docs/guides/app-logs.md).
    static let appDiagnostics: [MCPToolDefinition] = [
        .init(name: "capture_logs", description: "A finite capture of one app's unified-log (os_log/Logger) entries. Simulator (the default platform): Apple's log tool inside a booted simulator (simctl spawn … log stream|show --style ndjson). Physical: the device's log relay, streamed from now, so seconds (up to 600) is the only time selection; entries come at every level, debug included, and are filtered on the Mac; one process (pid, or a single bundle_id or process matching one running process) is streamed until it ends (stopReason processEnded); a group or all streams every process and keeps the selected ones, a bundle by its app's folder, so an app launched meanwhile is included; stopReason can also be closed (the device ended the stream); the result says the route (serviceDirectory own-tunnel or opened). Give exactly one time selection: seconds (1...60, stream from now), last_seconds (1...3600, persisted entries; debug entries are not persisted, so capture debug live) or start [end] (ISO-8601). Give the processes as exactly one of: pid; bundle_id, bundle_ids, process and processes together (a group; a bundle matched by its installed .app path, which survives relaunches); or all true. Optional subsystem/subsystems and category/categories (any of them; a category needs a subsystem), match (text the message contains) and level default|info|debug (default: default). Bounded by max_entries (default 2000, at most 10000) and max_bytes (default 1 MiB, at most 8 MiB); stopReason says duration, complete, entryLimit or byteLimit, and truncated says whether entries were dropped. The tool builds the predicate; no raw predicate is accepted. Optional output writes every kept entry as NDJSON to a new host file and returns only the newest 50 inline. Captured messages can contain private data in clear text.", fields: [
            .init(name: "platform", description: "simulator (default) or physical.", required: false, choices: ["physical", "simulator"]),
            device,
            .init(name: "seconds", kind: .integer, description: "Stream from now for 1...60 seconds (1...600 on a physical device).", required: false),
            .init(name: "last_seconds", kind: .integer, description: "Query the last 1...3600 seconds of persisted entries.", required: false),
            .init(name: "start", description: "ISO-8601 start of a persisted window.", required: false),
            .init(name: "end", description: "ISO-8601 end of the window; needs start.", required: false),
            .init(name: "bundle_id", required: false), .init(name: "pid", kind: .integer, required: false), .init(name: "process", required: false),
            .init(name: "bundle_ids", kind: .stringArray, description: "Several apps, with bundle_id and processes: a group.", required: false),
            .init(name: "processes", kind: .stringArray, description: "Several process names, with process and bundle_ids: a group.", required: false),
            .init(name: "all", kind: .boolean, description: "Every process.", required: false),
            .init(name: "subsystem", required: false), .init(name: "category", required: false),
            .init(name: "subsystems", kind: .stringArray, description: "Any of these subsystems, with subsystem.", required: false),
            .init(name: "categories", kind: .stringArray, description: "Any of these categories, with category; needs a subsystem.", required: false),
            .init(name: "match", description: "Only messages that contain this text.", required: false),
            .init(name: "level", required: false, choices: LogCapture.Level.allCases.map(\.rawValue)),
            .init(name: "max_entries", kind: .integer, required: false), .init(name: "max_bytes", kind: .integer, required: false),
            .init(name: "output", description: "New host .ndjson path; its parent must exist.", required: false)], readOnly: true) { arguments in
            arguments.command(["logs"], platform: arguments.text("platform") == "physical" ? "physical" : "simulator", options: arguments.options([("seconds", "--seconds"), ("last_seconds", "--last"), ("pid", "--pid"),
                                                                                            ("max_entries", "--max-entries"), ("max_bytes", "--max-bytes")], numeric: true)
                + arguments.options([("start", "--start"), ("end", "--end"), ("bundle_id", "--bundle"), ("process", "--process"), ("subsystem", "--subsystem"),
                                     ("category", "--category"), ("match", "--match"), ("level", "--level"), ("output", "--output")])
                + arguments.repeated([("bundle_ids", "--bundle"), ("processes", "--process"), ("subsystems", "--subsystem"), ("categories", "--category")])
                + (arguments["all"]?.boolValue == true ? ["--all"] : []))
        },
        .init(name: "capture_console", description: "Launch (relaunching if running) an app and return byte-bounded tails of its stdout and stderr. seconds 1...60; max_bytes per stream 1024...1048576 (default 65536). os_log true sets OS_ACTIVITY_DT_MODE so the app's own os_log lines at info level and above are mirrored to its stderr (one line each, category but no level or subsystem; debug lines are not mirrored). app_arguments are passed to the app. Simulator: simctl launch with stdout/stderr redirected to host files under tmp/ (paths returned); waits until the app exits or seconds pass; the app keeps running unless terminate is true. Print output that the app never flushes is lost in this mode. exitStatus is null because simctl does not report how the app ended; use latest_crash. Physical (an app that crashes returns its output with appEndedAbnormally and the signal in exitStatus): devicectl launch --console; at seconds the app is always ended by a forwarded SIGINT; output includes devicectl's own status lines, appOutputObserved/captured say whether anything else arrived, and an empty capture does not prove the app printed nothing. Launches an app, so it is not read-only.", fields: [
            platform, device, .init(name: "bundle_id"), .init(name: "seconds", kind: .integer),
            .init(name: "max_bytes", kind: .integer, required: false), .init(name: "os_log", kind: .boolean, required: false),
            .init(name: "terminate", kind: .boolean, required: false),
            .init(name: "app_arguments", kind: .stringArray, description: "Arguments passed to the app, at most 64.", required: false)]) { arguments in
            // The bundle precedes `--`, which here starts the app's own arguments.
            let options = arguments.options([("seconds", "--seconds"), ("max_bytes", "--max-bytes")], numeric: true)
                + (arguments["os_log"]?.boolValue == true ? ["--os-log"] : []) + (arguments["terminate"]?.boolValue == true ? ["--terminate"] : [])
            return arguments.command(["console"], options: options + [arguments.text("bundle_id")],
                                     operands: (arguments["app_arguments"]?.arrayValue ?? []).compactMap(\.stringValue))
        },
        .init(name: "latest_crash", description: "The newest crash report (bug type 309) for one app, as a parsed summary: exception type, signal, termination reason, crash messages, the crashed thread's top 12 frames (image, offset, symbol when the report has one) and the report path. symbols, a .dSYM, .app or binary on the Mac, resolves with atos the frames of the images with its UUID and architecture (symbol, file and line); another build's symbols resolve nothing and say so. Give exactly one of bundle_id or process; since (ISO-8601) excludes older reports. Simulator: reads the reports the simulator left on the Mac (platform 7), excluding ones whose process path names another simulator; a report can take a few seconds to appear after the crash. Physical: lists the device's crash logs, downloads at most the newest 5 candidates into tmp/ until one matches. Optional download copies the report into an existing host directory. Returns found false when nothing matches.", fields: [
            platform, device, .init(name: "bundle_id", required: false), .init(name: "process", required: false),
            .init(name: "since", required: false), .init(name: "download", description: "Existing host directory to copy the report into.", required: false),
            .init(name: "symbols", description: "A .dSYM, .app or Mach-O file on the Mac to resolve the app's frames with.", required: false)], readOnly: true) { arguments in
            arguments.command(["last-crash"], options: arguments.options([("bundle_id", "--bundle"), ("process", "--process"), ("since", "--since"),
                                                                         ("download", "--download"), ("symbols", "--symbols")]))
        },
        .init(name: "list_crashes", description: "The crash reports (bug type 309) of named apps in a window of time, grouped by process and signature (exception type, signal and the crashed thread's top frame), read from the Mac's own report folders (~/Library/Logs/DiagnosticReports and Retired). target mac: the Mac's own processes; target simulator (device: its UUID or exact name, booted or not): that simulator's processes on any simulator platform, without another simulator's reports. Give at least one of bundle_ids or processes (an app and its extensions); no other process is reported. since: a duration (90m, 24h, 7d) or an ISO-8601 date, default 24h. Each group has count, first and last, location and platform, osVersions, and the newest report's file name and top limit frames (default 5, at most 50). totals counts crashes, groups, notRead (.crash text reports and unreadable files), headersRead and whether the read limit was reached. symbols, a .dSYM, .app or binary on the Mac, resolves the matching images' frames with atos. fail_on_crash: exit status 2 when a crash is found, which is not an error. Home folder as ~, a simulator's UUID as <device>, other UUIDs as <id>. A physical device is refused (use latest_crash or list_reports). Contacts no device.", fields: [
            .init(name: "target", description: "mac or simulator.", choices: ["mac", "simulator"]),
            .init(name: "device", description: "With target simulator: the simulator's UUID or exact name.", required: false),
            .init(name: "bundle_ids", kind: .stringArray, description: "Bundle identifiers of the processes to report.", required: false),
            .init(name: "processes", kind: .stringArray, description: "Process names to report.", required: false),
            .init(name: "since", description: "A duration (30s, 90m, 24h, 7d) or an ISO-8601 date; default 24h.", required: false),
            .init(name: "limit", kind: .integer, description: "Frames shown per group, 0...\(CrashesCommand.maximumLimit); default \(CrashesCommand.defaultLimit).", required: false),
            .init(name: "symbols", description: "A .dSYM, .app or Mach-O file on the Mac to resolve the app's frames with.", required: false),
            .init(name: "fail_on_crash", kind: .boolean, description: "Exit status 2 when a crash of a named process is in the window.", required: false)],
            readOnly: true, answerExitCodes: [0, CrashesCommand.crashFoundExitCode]) { arguments in
            // A device with target mac reaches the parser, which refuses two targets.
            let target = arguments.text("target") == "simulator" ? ["--simulator=\(arguments.text("device"))"]
                : ["--mac"] + (arguments["device"] == nil ? [] : ["--simulator=\(arguments.text("device"))"])
            return ["crashes"] + target + arguments.repeated([("bundle_ids", "--bundle"), ("processes", "--process")])
                + arguments.options([("since", "--since"), ("symbols", "--symbols")]) + arguments.options([("limit", "--limit")], numeric: true)
                + (arguments["fail_on_crash"]?.boolValue == true ? ["--fail-on-crash"] : [])
        },
    ]

    /// Per-request control of the inline image on tools that return one. The
    /// saved file is never affected; these only shape what travels in the result.
    static let imageFields: [MCPField] = [
        .init(name: "image_include", kind: .boolean, description: "False leaves the inline image out (the PNG is still saved and its path returned). Default true.", required: false),
        .init(name: "image_max_edge", kind: .integer, description: "Longest edge of the inline image in pixels, \(InlineImage.Options.edgeRange.lowerBound)...\(InlineImage.Options.edgeRange.upperBound), default \(InlineImage.defaultEdge), which keeps interface text readable. Smaller costs less; \(InlineImage.Options.edgeRange.upperBound) asks for the saved resolution.", required: false),
        .init(name: "image_format", description: "auto (default): lossless PNG when it fits image_max_bytes, otherwise JPEG. png: always lossless, shrinking further if needed. jpeg: always lossy and small.", required: false, choices: InlineImage.Format.allCases.map(\.rawValue)),
        .init(name: "image_quality", kind: .number, description: "JPEG quality 0.1...1, default 0.8. Not allowed with image_format png.", required: false),
        .init(name: "image_max_bytes", kind: .integer, description: "Cap on the encoded inline image in bytes, \(InlineImage.Options.byteRange.lowerBound)...\(InlineImage.Options.byteRange.upperBound), default \(InlineImage.defaultByteLimit). The image is converted, then downscaled, until it fits; base64 adds about a third in transit.", required: false)
    ]

    /// Reads and range-checks the image options before anything is captured.
    static func imageOptions(_ arguments: [String: Value]) throws -> InlineImage.Options {
        var options = InlineImage.Options()
        func integer(_ key: String, in range: ClosedRange<Int>) throws -> Int? {
            guard let value = arguments[key] else { return nil }
            guard case .int(let number) = value, range.contains(number) else {
                throw MCPError.invalidParams("\(key) must be an integer in \(range.lowerBound)...\(range.upperBound)")
            }
            return number
        }
        if let include = arguments["image_include"]?.boolValue { options.include = include }
        if let edge = try integer("image_max_edge", in: InlineImage.Options.edgeRange) { options.maximumEdge = edge }
        if let limit = try integer("image_max_bytes", in: InlineImage.Options.byteRange) { options.byteLimit = limit }
        if let format = arguments["image_format"]?.stringValue.flatMap(InlineImage.Format.init(rawValue:)) { options.format = format }
        if let value = arguments["image_quality"] {
            let quality: Double? = if case .double(let number) = value { number } else if case .int(let number) = value { Double(number) } else { nil }
            guard let quality, InlineImage.Options.qualityRange.contains(quality) else {
                throw MCPError.invalidParams("image_quality must be a number in 0.1...1")
            }
            guard options.format != .png else { throw MCPError.invalidParams("image_quality does not apply with image_format png") }
            options.quality = quality
        }
        return options
    }

    static func call(name: String, arguments: [String: Value], execute: @Sendable ([String]) async throws -> CommandOutput) async throws -> CallTool.Result {
        guard let definition = definitions.first(where: { $0.name == name }) else { throw MCPError.invalidParams("Unknown tool: \(name)") }
        let command = try definition.command(arguments)
        let imageOptions = definition.imagePath == nil ? InlineImage.Options() : try imageOptions(arguments)
        do {
            let output = try await execute(command)
            let value = try? JSONDecoder().decode(Value.self, from: output.data)
            var content: [Tool.Content] = [.text(text: String(decoding: output.data, as: UTF8.self), annotations: nil, _meta: nil)]
            var structured: [String: Value] = [:]
            if let value { structured["result"] = value }
            if output.exitCode == 0, let key = definition.imagePath,
               let path = (definition.imageFromResult ? value?.objectValue?[key] : arguments[key])?.stringValue {
                let outcome = try InlineImage.attachment(for: URL(fileURLWithPath: path), options: imageOptions)
                switch outcome {
                case .attached(let attachment):
                    content.append(.image(data: attachment.data.base64EncodedString(), mimeType: attachment.mimeType, annotations: nil, _meta: nil))
                    if let note = attachment.note { content.append(.text(text: note, annotations: nil, _meta: nil)) }
                case .omitted(let reason):
                    content.append(.text(text: reason, annotations: nil, _meta: nil))
                }
                // The same facts as data: an agent that reads pixel positions
                // off the inline image needs its size and scale to compute with.
                structured["inlineImage"] = try JSONDecoder().decode(Value.self,
                    from: JSONSerialization.data(withJSONObject: outcome.description, options: [.sortedKeys]))
            }
            return .init(content: content, structuredContent: structured.isEmpty ? nil : .object(structured),
                         isError: !definition.answerExitCodes.contains(output.exitCode))
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            // The text stays as before; structuredContent adds the same
            // classification the CLI prints with --error-format json.
            return .init(content: [.text(text: String(describing: error), annotations: nil, _meta: nil)],
                         structuredContent: Optional(errorContent(error)), isError: true)
        }
    }

    /// `{"error": {code, message, inputSent, retry, action}}`; see docs/guides/errors.md.
    static func errorContent(_ error: any Error) -> Value {
        let fields = CommandFailure.classify(error).fields.mapValues { $0.map(Value.string) ?? .null }
        return .object(["error": .object(fields)])
    }
}
