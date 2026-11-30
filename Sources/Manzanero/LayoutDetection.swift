import AppleDeviceBridge
import Foundation
import Synchronization

/// The keystrokes `detect-layout` types and what every layout on this Mac
/// would make of them under each keyboard type. The probe is computed from
/// the layout tables: a short greedy sequence of keys, with and without
/// Shift, whose outputs split the tables into as many groups as possible.
/// A layout whose keyboard types give different tables is one candidate per
/// table, so the probe tells the types apart where they differ. Option,
/// Return, Tab, Escape, space, arrows and any key that produces a control
/// character in some table are never used, and no table may be left with a
/// pending dead key at the end.
struct LayoutProbe: Sendable, Equatable {
    typealias KeyboardType = KeyboardLayout.KeyboardType

    /// What one layout types for the probe under some keyboard types, those
    /// that give it the same table.
    struct Expectation: Sendable, Equatable {
        let layout: KeyboardLayout.Source
        var keyboardTypes: [KeyboardType] = KeyboardType.allCases
        let text: String
    }

    /// Layouts that type the same text for the probe.
    struct Group: Sendable, Equatable {
        let text: String
        let layouts: [KeyboardLayout.Source]
    }

    /// One table to design for: a layout under the keyboard types that give it.
    typealias Candidate = (source: KeyboardLayout.Source, keyboardTypes: [KeyboardType], translate: KeyboardLayout.Translate)

    static let maximumStrokes = 12
    /// Keys a probe may use: letters, digits and the punctuation keys of the
    /// main block, plus the key left of Z (100). Space (44) is left out, as it
    /// ends a word and can start autocorrection or text replacement.
    static let usages: [UInt64] = KeyboardLayout.keyCodes.map(\.usage).filter { $0 != 44 }

    let strokes: [KeyboardLayout.Stroke]
    let expectations: [Expectation]

    var groups: [Group] {
        Dictionary(grouping: expectations, by: \.text)
            .map { Group(text: $0.key, layouts: Self.distinct($0.value.map(\.layout))) }
            .sorted { ($0.layouts.count, $0.layouts[0].name) > ($1.layouts.count, $1.layouts[0].name) }
    }

    /// The layouts compared, each once.
    var layouts: [KeyboardLayout.Source] { Self.distinct(expectations.map(\.layout)) }

    /// Layouts whose keyboard types give more than one table.
    var typeDependentLayouts: [KeyboardLayout.Source] {
        Self.distinct(expectations.filter { $0.keyboardTypes.count < KeyboardType.allCases.count }.map(\.layout))
    }

    private static func distinct(_ sources: [KeyboardLayout.Source]) -> [KeyboardLayout.Source] {
        var seen = Set<String>()
        return sources.filter { seen.insert($0.identifier).inserted }.sorted { $0.name < $1.name }
    }

    /// The probe for this Mac's installed layouts under every keyboard type,
    /// designed once per process (a few seconds); the layout list is read
    /// once per process anyway.
    static func installed() throws -> Self {
        if let probe = cache.withLock({ $0 }) { return probe }
        let probe = try KeyboardLayout.withInstalledVariants { variants in
            design(candidates: variants.map { ($0.source, $0.keyboardTypes, $0.translate) })
        }
        cache.withLock { $0 = probe }
        return probe
    }

    private static let cache = Mutex<LayoutProbe?>(nil)

    /// One layout's progress through a sequence: the text so far and the
    /// dead-key state; nil once a key cannot be translated.
    private struct Progress {
        var text = ""
        var dead: UInt32 = 0
    }

    private static func apply(_ stroke: KeyboardLayout.Stroke, to progress: Progress?, _ translate: KeyboardLayout.Translate) -> Progress? {
        guard var progress, let code = KeyboardLayout.keyCodes.first(where: { $0.usage == stroke.usage })?.code,
              let output = translate(code, stroke.shift ? 2 : 0, &progress.dead),
              !output.unicodeScalars.contains(where: { $0.properties.generalCategory == .control }) else { return nil }
        progress.text += output
        return progress
    }

    /// Sums of squared group sizes (the expected number left when the
    /// device's is drawn from these), lower splitting better: first over the
    /// layouts, each by its table for the default keyboard type, then over
    /// every table. A key is chosen for how well it tells the layouts apart,
    /// and among equals for how well it tells a layout's keyboard types apart.
    private struct Score: Comparable {
        var layouts: Int
        var tables: Int
        static func < (a: Self, b: Self) -> Bool { (a.layouts, a.tables) < (b.layouts, b.tables) }
        static let worst = Self(layouts: .max, tables: .max)
    }

    private static func score(_ states: [Progress?], primary: [Bool]) -> Score {
        var layouts: [String: Int] = [:], tables: [String: Int] = [:]
        for (state, isPrimary) in zip(states, primary) {
            let key = state.map { "\($0.text)\u{0}\($0.dead)" } ?? "\u{1}"
            tables[key, default: 0] += 1
            if isPrimary { layouts[key, default: 0] += 1 }
        }
        return Score(layouts: layouts.values.reduce(0) { $0 + $1 * $1 }, tables: tables.values.reduce(0) { $0 + $1 * $1 })
    }

    /// Greedy design. Ties prefer keys that are not letters (no autocorrection
    /// or capitalisation), then no Shift, then the lower usage, so the result
    /// is deterministic for a given set of layouts.
    static func design(_ translators: [(source: KeyboardLayout.Source, translate: KeyboardLayout.Translate)]) -> Self {
        design(candidates: translators.map { ($0.source, KeyboardType.allCases, $0.translate) })
    }

    /// Greedy design over tables: a layout may appear once per group of
    /// keyboard types that give it the same table.
    static func design(candidates translators: [Candidate]) -> Self {
        let candidates = [false, true].flatMap { shift in usages.map { KeyboardLayout.Stroke(usage: $0, shift: shift) } }
            .sorted { rank($0) < rank($1) }
        // A key that fails or types a control character in any layout is never used.
        let usable = candidates.filter { stroke in translators.allSatisfy { apply(stroke, to: Progress(), $0.translate) != nil } }
        var states: [Progress?] = translators.map { _ in Progress() }
        var strokes: [KeyboardLayout.Stroke] = []
        func step(_ stroke: KeyboardLayout.Stroke, from states: [Progress?]) -> [Progress?] {
            zip(states, translators).map { apply(stroke, to: $0, $1.translate) }
        }
        // Each layout counts once among the layouts: by its default type's table.
        let primary = translators.map { $0.keyboardTypes.contains(.default) }
        func score(_ states: [Progress?]) -> Score { Self.score(states, primary: primary) }
        var current = score(states)
        while strokes.count < maximumStrokes - 1 {
            // The key that best tells the layouts apart; only when none does
            // any more, the one that best tells keyboard types apart.
            var best: (stroke: KeyboardLayout.Stroke, states: [Progress?], score: Score)?
            var tables: (stroke: KeyboardLayout.Stroke, states: [Progress?], score: Score)?
            for stroke in usable {
                let next = step(stroke, from: states)
                let value = score(next)
                if value.layouts < (best?.score.layouts ?? current.layouts) { best = (stroke, next, value) }
                if value.tables < (tables?.score.tables ?? current.tables) { tables = (stroke, next, value) }
            }
            if best == nil { best = tables }
            guard let best else { break }
            strokes.append(best.stroke); states = best.states; current = best.score
        }
        // Resolve any pending dead key with the key that splits best among
        // those leaving every layout without one; if none can, drop the last key.
        while states.contains(where: { ($0?.dead ?? 0) != 0 }) {
            var best: (stroke: KeyboardLayout.Stroke, states: [Progress?], score: Score)?
            for stroke in usable {
                let next = step(stroke, from: states)
                guard next.allSatisfy({ ($0?.dead ?? 0) == 0 }) else { continue }
                let value = score(next)
                if value < (best?.score ?? .worst) { best = (stroke, next, value) }
            }
            if let best {
                strokes.append(best.stroke); states = best.states
            } else {
                strokes.removeLast()
                states = strokes.reduce(translators.map { _ in Progress() }) { step($1, from: $0) }
            }
        }
        let expectations = zip(translators, states).compactMap { entry, state in
            state.map { Expectation(layout: entry.source, keyboardTypes: entry.keyboardTypes, text: $0.text) }
        }
        return Self(strokes: strokes, expectations: expectations)
    }

    private static func rank(_ stroke: KeyboardLayout.Stroke) -> (Int, Int, UInt64) {
        ((4...29).contains(stroke.usage) ? 1 : 0, stroke.shift ? 1 : 0, stroke.usage)
    }

    /// The layouts whose expected text equals what arrived under some keyboard
    /// type (Unicode canonical equivalence), each once.
    func matches(_ typed: String) -> [KeyboardLayout.Source] {
        Self.distinct(expectations.filter { $0.text == typed }.map(\.layout))
    }

    /// One matching layout and what the arrival says about the keyboard type.
    struct LayoutMatch: Sendable, Equatable {
        /// `determined`: the matching types give this layout one table, and
        /// `keyboardType` is the one to pass. `not-needed`: the layout types
        /// the same under every type. `undetermined`: the matching types give
        /// it different tables, which differ on keys the probe does not press.
        enum TypeStatus: String, Sendable { case determined, notNeeded = "not-needed", undetermined }

        let layout: KeyboardLayout.Source
        /// The types under which the layout types what arrived.
        let keyboardTypes: [KeyboardType]
        let typeStatus: TypeStatus
        /// The type to pass to `type`: set when `determined`.
        let keyboardType: KeyboardType?

        /// `--layout <name>`, plus `--keyboard-type <type>` when the type matters and is known.
        var typeOptions: String {
            "--layout \(layout.name)" + (keyboardType.map { " \(KeyboardType.option) \($0.rawValue)" } ?? "")
        }

        var fields: [String: Any] {
            var value: [String: Any] = ["name": layout.name, "identifier": layout.identifier, "localizedName": layout.localizedName,
                                        "keyboardTypes": keyboardTypes.map(\.rawValue), "keyboardTypeStatus": typeStatus.rawValue,
                                        "typeOptions": typeOptions]
            value["keyboardType"] = keyboardType?.rawValue ?? NSNull()
            return value
        }
    }

    /// The matching layouts, by name, each with the keyboard types under
    /// which it types what arrived.
    func layoutMatches(_ typed: String) -> [LayoutMatch] {
        matches(typed).map { layout in
            let all = expectations.filter { $0.layout.identifier == layout.identifier }
            let matched = all.filter { $0.text == typed }
            let types = KeyboardType.allCases.filter { type in matched.contains { $0.keyboardTypes.contains(type) } }
            if all.count == 1 {
                return LayoutMatch(layout: layout, keyboardTypes: types, typeStatus: .notNeeded, keyboardType: nil)
            }
            if matched.count == 1 {
                return LayoutMatch(layout: layout, keyboardTypes: types, typeStatus: .determined, keyboardType: KeyboardType.representative(types))
            }
            return LayoutMatch(layout: layout, keyboardTypes: types, typeStatus: .undetermined, keyboardType: nil)
        }
    }

    /// Layouts that match only after undoing one kind of transformation a
    /// field can apply, with its name. Reported as a hint, never as the result.
    func transformedMatches(_ typed: String) -> [(transformation: String, layouts: [String])] {
        let folds: [(String, (String) -> String)] = [
            ("letter case (auto-capitalisation or Caps Lock)", { $0.lowercased() }),
            ("smart quotes or dashes", { text in
                String(text.map { character -> Character in
                    switch character {
                    case "\u{201C}", "\u{201D}", "\u{201E}": "\""
                    case "\u{2018}", "\u{2019}", "\u{201A}": "'"
                    case "\u{2013}", "\u{2014}": "-"
                    default: character
                    }
                })
            }),
        ]
        return folds.compactMap { name, fold in
            let layouts = Self.distinct(expectations.filter { fold($0.text) == fold(typed) }.map(\.layout)).map(\.name)
            return layouts.isEmpty ? nil : (name, layouts)
        }
    }

    /// The strokes as plain data for plans and receipts: HID usage and Shift.
    var strokeDescriptions: [[String: Any]] {
        strokes.map { ["usage": $0.usage, "shift": $0.shift] }
    }
}

/// `detect-layout`: which hardware-keyboard layout a device applies, found by
/// typing the probe into a named settable text field and reading it back.
struct LayoutDetectionCommand: Sendable, Equatable {
    let platform: Target.Platform
    let device: String
    /// `identifier` or `label`.
    let by: String
    let text: String
    let pid: Int32?
    /// `--index`: the position among several fields that match, counted from 1.
    let index: Int?
    /// The value set before typing, so the probe never starts a sentence and
    /// the typed part can be cut from what is read back.
    static let prefix = "x"

    init(_ target: Target, selector: SelectorOptions) throws {
        guard !target.identifier.isEmpty, !target.identifier.hasPrefix("-") else {
            throw CommandFailure.usage("Provide a valid device identifier.")
        }
        guard selector.withValue == nil else {
            throw CommandFailure.usage("detect-layout does not take --with-value: the probe changes the field's value, so the selector would stop matching. Use --id or --label, with --index among several.")
        }
        guard selector.handle == nil else {
            throw CommandFailure.usage("detect-layout does not take --handle: it reads its field by identifier or label across several steps. Use --id or --label, with --index among several.")
        }
        guard selector.match == nil || selector.match == AccessibilitySelector.MatchMode.exact.rawValue else {
            throw CommandFailure.usage("detect-layout does not take --match: it names its field exactly, by --id or --label, with --index among several.")
        }
        guard selector.traits.isEmpty else {
            throw CommandFailure.usage("detect-layout does not take --trait: it names its field exactly, by --id or --label, with --index among several, and a text field has no public trait of its own to filter by.")
        }
        let text = selector.text
        guard (1...4096).contains(text.utf8.count), !text.contains("\0") else {
            throw CommandFailure.usage("detect-layout requires an exact selector of 1...4096 UTF-8 bytes without NUL.")
        }
        var pid: Int32?
        if let value = selector.pid {
            guard let number = Int32(value), number > 0 else { throw CommandFailure.usage("Native AX selector PID must be positive.") }
            pid = number
        }
        if target.platform == .simulator, UUID(uuidString: target.identifier) == nil {
            throw CommandFailure.usage("Simulator layout detection requires an explicit simulator UUID.")
        }
        self.platform = target.platform
        self.device = target.identifier
        self.by = selector.by
        self.text = text
        self.pid = pid
        self.index = try selector.index.map(AccessibilitySelector.parseIndex)
    }

    var target: Target { Target(platform: platform, identifier: device) }
    /// `[pid] <selector>`, the operands the selector operations take.
    var selectorOperands: [String] { (pid.map { [String($0)] } ?? []) + [text] }
    var setValueOperation: String { by == "identifier" ? "set-value-id" : "set-value-label" }
    /// `--index <n>`, which follows every positional operand of set-value.
    var indexOperands: [String] { index.map { [AccessibilitySelector.indexOption, String($0)] } ?? [] }
    var selector: AccessibilitySelector { AccessibilitySelector(by: by, text: text, index: index) }

    func plan(_ probe: LayoutProbe) -> [String: Any] {
        let groups = probe.groups
        return ["operation": "detect-layout", "platform": platform.rawValue, "device": device,
                "selector": selector.json, "pid": pid.map { $0 as Any } ?? NSNull(),
                "probe": ["strokes": probe.strokeDescriptions, "keyCount": probe.strokes.count,
                          "layouts": probe.layouts.count, "keyboardTypes": KeyboardLayout.KeyboardType.names,
                          "tablesCompared": probe.expectations.count, "typeDependentLayouts": probe.typeDependentLayouts.count,
                          "distinguishableGroups": groups.count,
                          "largestGroup": groups.first.map { $0.layouts.map(\.name) } ?? []] as [String: Any],
                "steps": ["Read the field's value through accessibility (tree).",
                          "set-value the field to '\(Self.prefix)' (the press guards and the settable check apply; focuses it, caret at the end).",
                          "Type the probe's \(probe.strokes.count) keys as HID keyboard events (no Option, Return, Tab, space or arrows).",
                          "Read the field back; the text after '\(Self.prefix)' is compared with what each of \(probe.layouts.count) macOS layouts types under the ANSI, ISO and JIS keyboard types (\(probe.expectations.count) distinct tables).",
                          "Delete what is in the field with that many backspaces and read it again: back to the first value means it was empty; otherwise set-value the first value back and read it once more."],
                "settingsChanged": false, "readOnly": false]
    }
}

/// The detection itself, over injected device operations, so tests can run
/// it without a device. Each closure is one existing operation: a tree read,
/// a guarded set-value and a keyboard schedule at the current focus.
struct LayoutDetection {
    struct Operations: Sendable {
        /// The field's current accessibility value ("" when it has none).
        var read: @Sendable () async throws -> String
        /// Guarded set-value; true when the value read back matched.
        var set: @Sendable (String) async throws -> Bool
        /// Sends keyboard samples at the current focus.
        var keys: @Sendable (KeySchedule) async throws -> Void
        /// The simulator's own setting, when there is one to compare with.
        var deviceSetting: @Sendable () -> [String: Any]? = { nil }
    }

    /// How the field was put back.
    struct Restore: Sendable, Equatable {
        /// unchanged, cleared-to-original, set-value, not-cleared, cleared or failed.
        let status: String
        let confirmed: Bool
        var backspaces: Int? = nil
        var detail: String? = nil

        var fields: [String: Any] {
            var value: [String: Any] = ["status": status, "confirmed": confirmed]
            if let backspaces { value["backspaces"] = backspaces }
            if let detail { value["detail"] = detail }
            return value
        }
    }

    static let backspaceUsage: UInt64 = 42

    /// The value of the one node a tree holds for the selector: "" when it
    /// has no string value. None, or several without an index, is refused
    /// before any input; an index chooses by position in node order, as
    /// `--index` does for set-value.
    static func fieldValue(fromTree data: Data, by: String, text: String, index: Int? = nil) throws -> String {
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let nodes = root["nodes"] as? [[String: Any]] else {
            throw CommandFailure(.transportFailed, "The accessibility tree has no node list; no input sent.", inputSent: .none)
        }
        let key = by == "identifier" ? "identifier" : "label"
        let found = nodes.filter { $0[key] as? String == text }
        if let index {
            guard index <= found.count else {
                throw CommandFailure(.targetUnresolved, "The tree has \(found.count) elements with \(key) '\(text)'; --index \(index) is beyond them. No input sent.", inputSent: .none)
            }
            return found[index - 1]["value"] as? String ?? ""
        }
        guard found.count == 1, let node = found.first else {
            throw CommandFailure(.targetUnresolved, "The tree has \(found.count) elements with \(key) '\(text)'; detect-layout needs exactly one, or --index to choose. No input sent.", inputSent: .none)
        }
        return node["value"] as? String ?? ""
    }

    /// A keyboard schedule, kept opaque to callers that only pass it on.
    struct KeySchedule: Sendable {
        let samples: [ADCKeyboardSample]
        /// Key-down usages in order, for tests and receipts.
        var usages: [UInt64] { samples.filter { $0.state == 1 }.map(\.usage) }
    }

    /// Where the keys go: a physical device's Indigo keyboard or a simulator's dtuhidd.
    enum Keyboard: Sendable {
        case physical(uuid: String, version: String)
        case simulator(String)
    }

    /// Sends a schedule; blocking, so callers run it off the cooperative pool.
    static func send(_ schedule: KeySchedule, to keyboard: Keyboard, simulator: SimulatorEnvironment) throws {
        try Task.checkCancellation()
        switch keyboard {
        case .physical(let uuid, let version):
            try DirectPhysicalKeyboard.dispatchSequence(.init(uuid: uuid, version: version, samples: schedule.samples))
        case .simulator(let uuid):
            try simulator.keyboard(uuid, schedule.samples)
        }
    }

    static func backspaces(_ count: Int) -> KeySchedule {
        KeySchedule(samples: (0..<count).flatMap { index in
            [ADCKeyboardSample(nanoseconds: UInt64(index * 2) * 10_000_000, usage: backspaceUsage, state: 1),
             ADCKeyboardSample(nanoseconds: UInt64(index * 2 + 1) * 10_000_000, usage: backspaceUsage, state: 2)]
        })
    }

    /// Runs the detection and returns the receipt. Restores the field whatever
    /// happens after the first input, and reports whether that was confirmed.
    static func run(_ command: LayoutDetectionCommand, probe: LayoutProbe, operations: Operations) async throws -> [String: Any] {
        guard !probe.strokes.isEmpty, !probe.expectations.isEmpty else {
            throw CommandFailure(.hostRequirement, "This Mac's keyboard layouts gave no usable probe; no input sent.", inputSent: .none)
        }
        let original = try await operations.read()
        var result: [String: Any] = ["operation": "detect-layout", "platform": command.platform.rawValue, "device": command.device,
                                     "selector": command.selector.json, "settingsChanged": false,
                                     "probe": ["strokes": probe.strokeDescriptions, "layoutsCompared": probe.layouts.count,
                                               "tablesCompared": probe.expectations.count,
                                               "distinguishableGroups": probe.groups.count] as [String: Any]]
        var arrived: String?
        var failure: (any Error)?
        do {
            guard try await operations.set(LayoutDetectionCommand.prefix) else {
                throw CommandFailure(.preconditionChanged, "The field did not keep the value '\(LayoutDetectionCommand.prefix)' set through accessibility, so what it shows after typing cannot be compared. Use a plain text field without formatting (the probe app's probe.text.field is the reference).", inputSent: .possible)
            }
            try await operations.keys(KeySchedule(samples: KeyboardLayout.samples(probe.strokes)))
            arrived = try await operations.read()
        } catch {
            failure = error
        }
        // Restore before reporting, whatever happened after the first input.
        // A cancelled caller still gets its field back: the restore runs in a
        // task of its own, which the cancellation does not reach.
        let current = arrived
        let restore = await Task { await restoreField(original: original, current: current, operations: operations) }.value
        result["restore"] = restore.fields
        if let failure {
            if failure is CancellationError || Task.isCancelled {
                FileHandle.standardError.write(Data("Layout detection cancelled; field restore: \(restore.status), confirmed=\(restore.confirmed).\n".utf8))
                throw CancellationError()
            }
            let base = failure as? CommandFailure ?? CommandFailure("\(failure)", wrapping: failure)
            throw CommandFailure(base.code, "\(base.description) Field restore: \(restore.status), confirmed=\(restore.confirmed).",
                                 inputSent: base.inputSent)
        }
        let field = arrived ?? ""
        let typed: String
        if field.hasPrefix(LayoutDetectionCommand.prefix) {
            typed = String(field.dropFirst(LayoutDetectionCommand.prefix.count))
        } else {
            typed = field
            result["prefixMissing"] = true
        }
        result["arrived"] = typed
        let matches = probe.layoutMatches(typed)
        switch matches.count {
        case 0:
            result["status"] = "no-match"
            var notes = ["No layout on this Mac types this text for the probe. Autocorrection, auto-capitalisation, smart punctuation, an input method or a field that filters input can change what arrives; use a plain field with those off (the probe app's probe.text.field is the reference)."]
            let hints = probe.transformedMatches(typed)
            if !hints.isEmpty {
                result["matchesAfterUndoing"] = hints.map { ["transformation": $0.transformation, "layouts": $0.layouts] as [String: Any] }
                notes.append("Some layouts match once a field transformation is undone (matchesAfterUndoing); this is a hint, not a result. Repeat in a field without that behaviour.")
            }
            if result["prefixMissing"] != nil { notes.append("The field did not start with '\(LayoutDetectionCommand.prefix)' after typing: the caret was not at the end, or the field rewrote its text.") }
            result["notes"] = notes
        case 1:
            result["status"] = "detected"
            result["layoutOption"] = "--layout \(matches[0].layout.name)"
        default:
            result["status"] = "ambiguous"
            result["notes"] = ["These layouts type the same text for this probe; they may still differ on other keys. Any of them types the probe's characters correctly; pick the one the device is known to use, or test typing a text that differs among them."]
        }
        if !matches.isEmpty {
            result.merge(keyboardTypeFields(matches)) { _, new in new }
        }
        result["layouts"] = matches.map(\.fields)
        if let setting = operations.deviceSetting() {
            var compared = setting
            if let name = setting["deviceLayout"] as? String {
                compared["agrees"] = matches.contains { $0.layout.name == name }
            }
            result["deviceSetting"] = compared
        }
        return result
    }

    /// The keyboard type over every matching layout: what to pass to `type`
    /// (`typeOptions`, and `typeTextFields` in MCP `type_text`'s fields) and why.
    static func keyboardTypeFields(_ matches: [LayoutProbe.LayoutMatch]) -> [String: Any] {
        let first = matches[0]
        let types = KeyboardLayout.KeyboardType.allCases.filter { type in matches.contains { $0.keyboardTypes.contains(type) } }
        guard matches.allSatisfy({ $0.typeStatus == first.typeStatus && $0.keyboardTypes == first.keyboardTypes }) else {
            return ["keyboardTypeStatus": "per-layout", "keyboardTypes": types.map(\.rawValue), "keyboardType": NSNull(),
                    "keyboardTypeNote": "What the arrival says about the keyboard type differs among the matching layouts; each layout's keyboardTypeStatus and typeOptions say it for that layout."]
        }
        let type = first.keyboardType
        let names = first.keyboardTypes.map(\.title).joined(separator: ", ")
        var fields: [String: Any] = ["keyboardTypeStatus": first.typeStatus.rawValue, "keyboardTypes": types.map(\.rawValue),
                                     "keyboardType": type?.rawValue ?? NSNull()]
        switch first.typeStatus {
        case .determined:
            let alike = first.keyboardTypes.count > 1
                ? "The device's keyboard type is one of \(names), which type \(matches.count == 1 ? "this layout" : "these layouts") alike, so pass \(type?.rawValue ?? "")."
                : "The device's keyboard type is \(type?.title ?? "")."
            fields["keyboardTypeNote"] = "\(alike) The other keyboard types type \(matches.count == 1 ? "it" : "them") differently."
        case .notNeeded:
            fields["keyboardTypeNote"] = "The keyboard type is not determined and does not matter: \(matches.count == 1 ? "the layout types" : "these layouts type") the same under ANSI, ISO and JIS."
        case .undetermined:
            fields["keyboardTypeNote"] = "The keyboard type is not determined: \(names) all type the probe this way, and they type keys the probe does not press differently. Check the device's setting (Settings › General › Keyboard › Hardware Keyboard) and pass it."
        }
        if matches.count == 1 {
            fields["typeOptions"] = first.typeOptions
            var typeText: [String: Any] = ["layout": first.layout.name]
            if let type = first.keyboardType { typeText["keyboard_type"] = type.rawValue }
            fields["typeTextFields"] = typeText
        }
        return fields
    }

    /// Deletes what the field holds, then compares with the value read first:
    /// equal means the field was empty (an empty field reads as its
    /// placeholder) and is restored. Otherwise the first value is set back.
    static func restoreField(original: String, current: String?, operations: Operations) async -> Restore {
        do {
            let present: String
            if let current { present = current } else { present = try await operations.read() }
            if present == original { return Restore(status: "unchanged", confirmed: true) }
            if !present.isEmpty {
                try await operations.keys(backspaces(present.count))
            }
            let cleared = try await operations.read()
            if cleared == original {
                return Restore(status: "cleared-to-original", confirmed: true, backspaces: present.count)
            }
            // Text the backspaces left behind means they did not all arrive;
            // setting the first value then could write a placeholder as text.
            if !cleared.isEmpty, present.hasPrefix(cleared) || cleared.hasPrefix(LayoutDetectionCommand.prefix) {
                return Restore(status: "not-cleared", confirmed: false, backspaces: present.count,
                               detail: "The field still holds \(cleared.utf8.count) bytes of what was there; restore it by hand (set-value or key backspace).")
            }
            guard !original.isEmpty else {
                return Restore(status: "cleared", confirmed: false, backspaces: present.count,
                               detail: "The field was emptied but reads differently from before; the first value was empty, so nothing was set back.")
            }
            let matched = try await operations.set(original)
            return Restore(status: "set-value", confirmed: matched, backspaces: present.count)
        } catch {
            return Restore(status: "failed", confirmed: false, detail: String(String(describing: error).prefix(2000)))
        }
    }
}
