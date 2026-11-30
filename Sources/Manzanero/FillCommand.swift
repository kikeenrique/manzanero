import Foundation

/// `fill`: one text field pressed, emptied, given new text and read back,
/// built from existing operations (docs/guides/direct-accessibility.md#filling-a-field-fill).
///
/// Two routes. `set-value` replaces the element's whole value through
/// accessibility: any Unicode text, no keyboard layout, no autocorrection,
/// the press guards, and its own read-back. It is the default because it
/// is exact and atomic from the field's side, and it reaches a SwiftUI
/// field's binding on iOS. `keys` presses the field (focus), selects all
/// with Command-A and types the text in a named layout, so the app receives
/// real key events (some fields act only on them), then reads the field
/// from a fresh tree by the pressed element's handle. The caller chooses
/// the keys with `--keys`; nothing falls back from one route to the other,
/// because a press and typing on an element that is not a field would type
/// into whatever has the focus, and a route is never tried again after input.
struct FillCommand: Sendable, Equatable {
    static let operation = "fill"
    /// The pause between typing and the read-back, for the field to settle.
    static let settle: Duration = .milliseconds(300)

    let target: Target
    let selector: [String: String]
    /// `--trait`: the public trait names the element must carry.
    let traits: [String]
    /// The selector as the receipt and the plan print it.
    var selectorJSON: [String: Any] {
        var json: [String: Any] = selector
        if !traits.isEmpty { json["traits"] = traits }
        return json
    }
    let text: String
    let keysOnly: Bool
    let layout: String
    /// `--keyboard-type`, with `--keys` only; nil leaves `type` at its default.
    let keyboardType: String?
    /// The `set-value` step, nil with `--keys`.
    let setValue: CommandRequest?
    let press: CommandRequest
    let selectAll: CommandRequest
    /// The `type` step, with `--keys` only.
    let type: CommandRequest?

    init(_ target: Target, selector: SelectorOptions, text: String, keys: Bool, layout: String?, keyboardType: String? = nil) throws {
        guard !target.identifier.isEmpty, !target.identifier.hasPrefix("-") else { throw CommandFailure.usage("Provide a valid device identifier.") }
        guard keys || (layout == nil && keyboardType == nil) else {
            throw CommandFailure.usage("fill takes --layout and --keyboard-type only with --keys: the set-value route uses no keyboard. Nothing was sent.")
        }
        self.target = target
        self.text = text
        keysOnly = keys
        self.layout = layout ?? KeyboardLayout.defaultName
        self.keyboardType = keyboardType
        var described = ["by": selector.by, "text": selector.text]
        if let match = selector.match { described["match"] = match }
        if let index = selector.index { described["index"] = index }
        if let pid = selector.pid { described["pid"] = pid }
        self.selector = described
        traits = try AccessibilitySelector.parseTraits(selector.traits)
        let trailing = selector.trailingOperands
        setValue = keys ? nil : try .input(target, selector.operation("set-value"), selector.operands + [text] + trailing)
        press = try .input(target, selector.operation("press"), selector.operands + trailing)
        selectAll = try .input(target, "key", ["a", "command"])
        type = keys ? try .input(target, "type", [text, self.layout] + (keyboardType.map { [$0] } ?? [])) : nil
    }

    /// The keyboard type the `type` step's table is built for.
    var resolvedKeyboardType: String {
        keyboardType.flatMap { try? KeyboardLayout.KeyboardType.parse($0).rawValue } ?? KeyboardLayout.KeyboardType.default.rawValue
    }

    /// Steps run through the command service, each as it would alone.
    struct Steps {
        /// Runs one step's request (with its own lease, guards and quarantine).
        let perform: (CommandRequest) async throws -> CommandOutput
        /// The pause before the read-back.
        let settle: () async throws -> Void
        /// Whether the target is an Apple Watch, read before anything is sent.
        let isAppleWatch: () async throws -> Bool
    }

    static let watchRefusal = "fill is refused on an Apple Watch: keyboard events do not reach watchOS and set-value there changes a field's text without the app's bound value. Press the field and use type, which taps the watch's on-screen keys. No input sent."

    func run(_ steps: Steps, isolation: isolated (any Actor)? = #isolation) async throws -> CommandOutput {
        if try await steps.isAppleWatch() { throw CommandFailure.unsupported(Self.watchRefusal) }
        var receipt: [String: Any] = ["operation": Self.operation, "platform": target.platform.rawValue, "device": target.identifier,
                                      "selector": selectorJSON, "requestedCharacters": text.count, "requestedUTF8Bytes": text.utf8.count]
        var record: [[String: Any]] = []
        if let setValue {
            do {
                let output = try await steps.perform(setValue)
                let fields = Self.object(output.data)
                record.append(["step": "set-value", "output": fields])
                receipt["route"] = "set-value"
                receipt["steps"] = record
                return finish(receipt, readBack: Self.setValueReadBack(fields))
            } catch let failure as CommandFailure where failure.inputSent == .none && failure.description.contains("settable value") {
                // Not a fallback: a press and typing on an element that is not
                // a field would type into whatever has the focus.
                throw CommandFailure(failure.code, "fill: \(failure.description) If the element is a text field that takes key events, run fill --keys, which presses it, selects all and types.",
                                     inputSent: .none)
            }
        }
        guard let type else { throw CommandFailure(.internal, "fill lost its keyboard step; nothing was sent.", inputSent: .none) }
        receipt["route"] = "keys"
        receipt["layout"] = layout
        receipt["keyboardType"] = resolvedKeyboardType
        let pressed = Self.object(try await steps.perform(press).data)
        record.append(["step": "press", "output": pressed])
        receipt["steps"] = record
        do {
            record.append(["step": "select-all", "output": Self.object(try await steps.perform(selectAll).data)])
            receipt["steps"] = record
            record.append(["step": "type", "output": Self.object(try await steps.perform(type).data)])
            receipt["steps"] = record
        } catch let failure as CommandFailure {
            // The field was pressed: what follows was input.
            throw CommandFailure(failure.code, "fill (keys) stopped after the field was pressed: \(failure.description) Inspect the field before retrying.",
                                 inputSent: failure.inputSent == .none ? .possible : failure.inputSent)
        }
        try await steps.settle()
        let handle = (pressed["target"] as? [String: Any])?["handle"] as? String
        let pid = (pressed["application"] as? [String: Any])?["pid"] as? Int
        guard let handle else {
            return finish(receipt, readBack: ["valueMatches": NSNull(), "readBack": "not-read",
                                              "readBackNote": "The press's receipt named no element handle (a press by Apple's Accessibility Inspector cursor gives none), so the field was not read back; read the tree."])
        }
        let readBack: [String: Any]
        do {
            let tree = try await steps.perform(try .input(target, "tree", pid.map { [String($0)] } ?? []))
            readBack = compare(Self.value(in: tree.data, handle: handle), handle: handle)
        } catch let failure as CommandFailure {
            readBack = ["valueMatches": NSNull(), "readBack": "not-read", "readBackFailure": String(failure.description.prefix(1000))]
        }
        return finish(receipt, readBack: readBack)
    }

    /// The comparison of a value read from the tree with the text sent.
    func compare(_ found: String??, handle: String) -> [String: Any] {
        guard let found else {
            return ["valueMatches": NSNull(), "readBack": "not-found", "handle": handle,
                    "readBackNote": "The pressed element is not in a fresh tree of its application; read the tree."]
        }
        guard let value = found else { return ["valueMatches": false, "readBack": "no-value", "handle": handle] }
        if DirectAccessibilitySetValue.isMasked(value, for: text) {
            return ["valueMatches": NSNull(), "readBack": "masked", "maskedLengthMatches": true, "handle": handle]
        }
        if value.allSatisfy({ $0 == "\u{2022}" }), !value.isEmpty, value != text {
            return ["valueMatches": false, "readBack": "masked", "maskedLengthMatches": false, "readBackCharacters": value.count, "handle": handle]
        }
        var result: [String: Any] = ["valueMatches": value == text, "handle": handle]
        // Text from --text-file may be a password: its read-back is never echoed.
        if value != text, !TextInput.concealing { result["readBackValue"] = value }
        return result
    }

    /// The node with this handle's value: nil when no node has the handle,
    /// `.some(nil)` when it has no value.
    static func value(in tree: Data, handle: String) -> String?? {
        guard let root = try? JSONSerialization.jsonObject(with: tree) as? [String: Any],
              let node = (root["nodes"] as? [[String: Any]])?.first(where: { $0["handle"] as? String == handle }) else { return nil }
        return .some(node["value"] as? String)
    }

    /// set-value's own read-back, as fill reports it.
    static func setValueReadBack(_ fields: [String: Any]) -> [String: Any] {
        var result: [String: Any] = ["valueMatches": fields["valueMatches"] ?? NSNull()]
        for key in ["readBack", "maskedLengthMatches", "readBackFailure"] { if let value = fields[key] { result[key] = value } }
        if fields["valueMatches"] as? Bool == false {
            result["note"] = "set-value was acknowledged and the field reads otherwise: the app transformed or ignored the value (a web input ignores it). fill --keys types it instead; nothing was retried."
        }
        return result
    }

    /// Status filled when the read-back matches (or matches in length behind
    /// a mask), mismatch when it differs (exit 1), unconfirmed when it could
    /// not be read.
    private func finish(_ receipt: [String: Any], readBack: [String: Any]) -> CommandOutput {
        var receipt = receipt
        receipt["readBack"] = readBack
        let matches = readBack["valueMatches"] as? Bool
        let masked = readBack["maskedLengthMatches"] as? Bool
        let status = matches == true || (matches == nil && masked == true) ? "filled" : matches == false || masked == false ? "mismatch" : "unconfirmed"
        receipt["status"] = status
        let data = (try? JSONSerialization.data(withJSONObject: receipt, options: [.prettyPrinted, .sortedKeys])) ?? Data()
        return CommandOutput(data: data, exitCode: status == "filled" ? 0 : 1)
    }

    static func object(_ data: Data) -> [String: Any] {
        (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
    }

    /// The `--dry-run` plan, with the plans of the steps it would run.
    func plan(_ plans: [String: Any]) -> [String: Any] {
        ["operation": Self.operation, "platform": target.platform.rawValue, "device": target.identifier, "selector": selectorJSON,
         "requestedCharacters": text.count, "route": keysOnly ? "keys" : "set-value",
         "layout": keysOnly ? layout as Any : NSNull(), "keyboardType": keysOnly ? resolvedKeyboardType as Any : NSNull(), "steps": plans,
         "execution": keysOnly
            ? "press the element (focus), key a --modifier command (select all), type the text in the layout, wait \(Self.settle.components.attoseconds / 1_000_000_000_000_000) ms, then read the element back by its handle from a fresh tree. Each step runs as it would alone, with its own lease and guards. Nothing is queried by this dry run."
            : "set-value on the element (the press guards, a settable check that sends nothing when it fails, one read-back). Nothing is retried, by this route or another. Nothing is queried by this dry run."]
    }
}
