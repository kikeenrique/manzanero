import AppleDeviceBridge
import Foundation

enum DirectPhysicalKeyboard {
    /// The keys one press sends on its own (`ADCPressKeyboardKey`), held 80 ms.
    static let usages: [String: UInt64] = ["return": 40, "escape": 41, "backspace": 42, "tab": 43, "space": 44,
        "right": 79, "left": 80, "down": 81, "up": 82]

    /// Every key `key` names: the nine above, letters and digits by their
    /// position on a US keyboard (HID Keyboard/Keypad usages 4...39), the
    /// punctuation keys of the main block, F1...F12 and the navigation
    /// block. A letter names a key, not a character: the device's own layout
    /// says what it types.
    static let keyUsages: [String: UInt64] = {
        var table = usages
        for (offset, letter) in "abcdefghijklmnopqrstuvwxyz".enumerated() { table[String(letter)] = UInt64(4 + offset) }
        for digit in 1...9 { table[String(digit)] = UInt64(29 + digit) }
        table["0"] = 39
        let punctuation: [(String, UInt64)] = [("minus", 45), ("equal", 46), ("left-bracket", 47), ("right-bracket", 48),
            ("backslash", 49), ("semicolon", 51), ("quote", 52), ("grave", 53), ("comma", 54), ("period", 55), ("slash", 56)]
        for (name, usage) in punctuation { table[name] = usage }
        for number in 1...12 { table["f\(number)"] = UInt64(57 + number) }
        for (name, usage) in [("home", 74), ("page-up", 75), ("delete-forward", 76), ("end", 77), ("page-down", 78)] as [(String, UInt64)] {
            table[name] = usage
        }
        return table
    }()

    /// The left-hand modifier keys, in the order they go down.
    static let modifiers: [(name: String, usage: UInt64)] = [("control", 224), ("option", 226), ("shift", 225), ("command", 227)]
    static var modifierNames: [String] { modifiers.map(\.name) }
    /// Key names in a stable order, for help, completion and MCP choices.
    static var keyNames: [String] {
        let named = ["return", "escape", "backspace", "tab", "space", "up", "down", "left", "right",
                     "delete-forward", "home", "end", "page-up", "page-down"]
        let letters = "abcdefghijklmnopqrstuvwxyz".map(String.init)
        let digits = (0...9).map(String.init)
        let punctuation = ["minus", "equal", "left-bracket", "right-bracket", "backslash", "semicolon", "quote", "grave", "comma", "period", "slash"]
        return named + letters + digits + punctuation + (1...12).map { "f\($0)" }
    }
    /// The hold of the key itself in a combination, as a single press holds it.
    static let holdNanoseconds: UInt64 = 80_000_000
    static let stepNanoseconds: UInt64 = 10_000_000

    /// One key with its modifiers, from `key`'s operands: `[name, modifier…]`.
    struct Combination: Equatable {
        let name: String
        let usage: UInt64
        /// Canonical order: control, option, shift, command.
        let modifiers: [String]

        init(_ operands: [String], subject: String = "Physical") throws {
            guard let name = operands.first, let usage = DirectPhysicalKeyboard.keyUsages[name] else {
                throw CommandFailure.usage("Unknown \(subject.lowercased()) keyboard key. See --help.")
            }
            let requested = Array(operands.dropFirst())
            guard requested.allSatisfy({ DirectPhysicalKeyboard.modifierNames.contains($0) }), Set(requested).count == requested.count else {
                throw CommandFailure.usage("--modifier is command, shift, option or control, each at most once; no input sent.")
            }
            self.name = name
            self.usage = usage
            modifiers = DirectPhysicalKeyboard.modifierNames.filter(requested.contains)
        }

        /// The operands in canonical form.
        var operands: [String] { [name] + modifiers }
        /// One of the nine keys without modifiers keeps the single press it has always had.
        var isSinglePress: Bool { modifiers.isEmpty && DirectPhysicalKeyboard.usages[name] != nil }

        /// Modifiers down 10 ms apart, the key down and up 80 ms later, the
        /// modifiers up in reverse order 10 ms apart.
        var samples: [ADCKeyboardSample] {
            let held = modifiers.compactMap { name in DirectPhysicalKeyboard.modifiers.first { $0.name == name }?.usage }
            var result: [ADCKeyboardSample] = []
            var time: UInt64 = 0
            for usage in held {
                result.append(ADCKeyboardSample(nanoseconds: time, usage: usage, state: 1))
                time += DirectPhysicalKeyboard.stepNanoseconds
            }
            result.append(ADCKeyboardSample(nanoseconds: time, usage: usage, state: 1))
            time += DirectPhysicalKeyboard.holdNanoseconds
            result.append(ADCKeyboardSample(nanoseconds: time, usage: usage, state: 2))
            for usage in held.reversed() {
                time += DirectPhysicalKeyboard.stepNanoseconds
                result.append(ADCKeyboardSample(nanoseconds: time, usage: usage, state: 2))
            }
            return result
        }

        /// The fields plans and receipts share.
        var fields: [String: Any] {
            ["key": name, "usage": usage, "modifiers": modifiers,
             "route": isSinglePress ? "single-press" : "keyboard-schedule",
             "sampleCount": isSinglePress ? 2 : samples.count]
        }
    }

    struct Key: Equatable {
        let uuid: String
        let version: String
        let name: String
        let usage: UInt64
    }

    struct Sequence {
        let uuid: String
        let version: String
        let samples: [ADCKeyboardSample]
    }

    static func dispatchSequence(_ value: Sequence) throws {
        var error = [CChar](repeating: 0, count: 1024)
        let status = value.samples.withUnsafeBufferPointer {
            ADCPerformKeyboard(value.uuid, value.version, $0.baseAddress, $0.count, { Task.isCancelled ? 1 : 0 }, &error, error.count)
        }
        try Task.checkCancellation()
        guard status == 0 else {
            throw CommandFailure.inputDispatch(status: status, message: String(decoding: error.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self))
        }
    }

    static func execute(_ input: CoreDeviceInput, query: (DeviceCommand) throws -> Data,
                        send: (Key) throws -> Void = dispatch,
                        sendSequence: (Sequence) throws -> Void = dispatchSequence) throws -> Data {
        guard input.operation == "key" else {
            throw CommandFailure.usage("Unsupported direct keyboard key; no input sent.")
        }
        let combination: Combination
        do { combination = try Combination(input.operands) }
        catch { throw CommandFailure.usage("Unsupported direct keyboard key; no input sent.") }
        let identity = try DirectPhysicalInput.identity(input, query: query)
        try Task.checkCancellation()
        if combination.isSinglePress {
            try send(Key(uuid: identity.uuid, version: identity.version, name: combination.name, usage: combination.usage))
        } else {
            try sendSequence(Sequence(uuid: identity.uuid, version: identity.version, samples: combination.samples))
        }
        var receipt = combination.fields
        receipt.merge(["backend": "coredevice-direct", "operation": "key", "status": "dispatched", "verified": false, "releaseVerified": false,
                       "device": input.device, "resolvedCoreDeviceUUID": identity.uuid]) { _, new in new }
        return try JSONSerialization.data(withJSONObject: receipt, options: [.prettyPrinted, .sortedKeys])
    }

    static func dispatch(_ key: Key) throws {
        var error = [CChar](repeating: 0, count: 1024)
        let status = ADCPressKeyboardKey(key.uuid, key.version, key.usage, { Task.isCancelled ? 1 : 0 }, &error, error.count)
        try Task.checkCancellation()
        guard status == 0 else {
            throw CommandFailure.inputDispatch(status: status, message: String(decoding: error.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self))
        }
    }
}
