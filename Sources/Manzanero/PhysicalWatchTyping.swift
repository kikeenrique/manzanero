import Foundation

/// `type` on a physical Apple Watch: keyboard events do not reach watchOS,
/// so, as on a simulator (`WatchKeyboard`), the keys of the on-screen
/// keyboard are tapped one by one, read from a fresh accessibility tree
/// before each key. On a watch the keyboard is the frontmost process itself
/// (`QuickboardViewService`, 2026-11-24), so the plain tree shows its keys;
/// screens without keys of the keyboard's own class are not taken for one.
enum PhysicalWatchTyping {
    static func execute(_ input: CoreDeviceInput, query: @escaping (DeviceCommand) throws -> Data,
                        readTree: ((CoreDeviceInput) async throws -> Data)? = nil,
                        tap: ((CoreDeviceInput) throws -> Data)? = nil,
                        pause: (Duration) async throws -> Void = { try await Task.sleep(for: $0) },
                        isolation: isolated (any Actor)? = #isolation) async throws -> Data {
        // The operands are the text and a layout; the watch's own keyboard is
        // tapped, so no layout applies.
        let (operands, pid) = try WatchTypingTarget.split(input.operands)
        guard let text = operands.first else {
            throw CommandFailure.usage("type takes the text to enter. No input sent.")
        }
        try WatchKeyboard.validate(text)
        let read: (CoreDeviceInput) async throws -> Data = readTree ?? { try await DirectPhysicalAccessibility.executeNativeRSD($0, query: query) }
        // With --pid, the sheet's own process, found once and read by PID
        // each time; without it, the foreground, which on a watch is the sheet.
        var tree = CoreDeviceInput(device: input.device, operation: "tree", operands: [])
        if let pid {
            let named = CoreDeviceInput(device: input.device, operation: "tree", operands: TreeBound.operands(pid: pid, maxNodes: nil))
            let sheet = try WatchTypingTarget.sheetPID(tree: await read(named), pid: pid)
            tree = CoreDeviceInput(device: input.device, operation: "tree", operands: TreeBound.operands(pid: sheet, maxNodes: nil))
        }
        let send: (CoreDeviceInput) throws -> Data = tap ?? { try DirectPhysicalTouch.execute($0, query: query) }
        var taps = 0
        func snapshot() async throws -> (entries: [WatchKeyboard.Entry], bounds: AccessibilityDisplay.Bounds) {
            do { return try WatchKeyboard.entries(tree: await read(tree)) }
            catch let failure as CommandFailure where taps > 0 { throw failure.inputPossiblySent() }
        }
        // The keyboard takes a moment to open after the field is pressed.
        var first = try await snapshot()
        for _ in 0..<WatchKeyboard.openingReads where !WatchKeyboard.showsKeyboard(first.entries) {
            try await pause(WatchKeyboard.openingInterval)
            first = try await snapshot()
        }
        guard WatchKeyboard.showsKeyboard(first.entries) else {
            if WatchKeyboard.showsInputSheetWithoutKeys(first.entries) {
                throw CommandFailure(.targetUnresolved, WatchKeyboard.noKeysText, inputSent: .none)
            }
            throw CommandFailure(.targetUnresolved, "No watch keyboard is open: press the text field first, so watchOS shows its keyboard, then type. No input sent.", inputSent: .none)
        }
        var pending: [String: WatchKeyboard.Key]? = WatchKeyboard.keys(first.entries, bounds: first.bounds)
        let typed = try await WatchKeyboard.type(text, read: {
            if let keys = pending { pending = nil; return keys }
            let now = try await snapshot()
            guard WatchKeyboard.showsKeyboard(now.entries) else {
                throw CommandFailure(.targetUnresolved, "The watch keyboard closed after \(taps) tap(s): inspect the field before retrying.", inputSent: .possible)
            }
            return WatchKeyboard.keys(now.entries, bounds: now.bounds)
        }, tap: { key in
            let point = try CoreDeviceInput.validated(device: input.device, operation: "tap", operands: [String(key.x), String(key.y)])
            do { _ = try send(point) }
            catch let failure as CommandFailure where taps > 0 { throw failure.inputPossiblySent() }
            taps += 1
        })
        return try JSONSerialization.data(withJSONObject: [
            "backend": "coredevice-direct", "operation": "type", "device": input.device, "status": "dispatched",
            "route": "watch-on-screen-keyboard", "keyTaps": typed.taps, "doneTapped": typed.submitted,
            "textUTF8Bytes": text.utf8.count, "insertionVerified": false,
            "pid": pid.map { NSNumber(value: $0) } ?? NSNull(),
        ] as [String: Any], options: [.prettyPrinted, .sortedKeys])
    }
}

/// `type --pid <n>`: on a physical Apple Watch, the process to type into,
/// carried as a trailing `--pid <n>` pair in `type`'s operands. The watch's
/// foreground can be unreadable (its display state read unknown, or the
/// foreground request refused, on 2026-11-30) while a process named by PID
/// still answers. Applies to a physical Apple Watch only.
enum WatchTypingTarget {
    static let option = "--pid"

    /// The operands without a trailing `--pid <n>`, and the PID.
    static func split(_ operands: [String]) throws -> (rest: [String], pid: Int32?) {
        guard operands.count >= 3, operands[operands.count - 2] == option else { return (operands, nil) }
        guard let pid = Int32(operands[operands.count - 1]), pid > 0 else {
            throw CommandFailure.usage("type --pid takes one PID in 1...2147483647. No input sent.")
        }
        return (Array(operands.dropLast(2)), pid)
    }

    static let notAWatch = "type --pid applies to a physical Apple Watch, whose foreground can be unreadable; elsewhere type goes to the current focus without a PID. No input sent."

    /// The text-input sheet's process for a PID: the PID itself when its tree
    /// is the sheet, else the process the app's remote element names.
    static func sheetPID(tree: Data, pid: Int32) throws -> Int32 {
        guard let root = try JSONSerialization.jsonObject(with: tree) as? [String: Any],
              let nodes = root["nodes"] as? [[String: Any]] else {
            throw CommandFailure(.transportFailed, "The watch's accessibility tree for process \(pid) could not be read. No input sent.", inputSent: .none)
        }
        if nodes.contains(where: { $0["label"] as? String == WatchKeyboard.inputSheetLabel }) { return pid }
        let remote = nodes.compactMap { node -> Int32? in
            guard node["externalProcessReference"] as? Bool == true, let value = (node["processIdentifier"] as? NSNumber)?.int32Value, value > 0, value != pid else { return nil }
            return value
        }
        guard let sheet = Set(remote).count == 1 ? remote.first : nil else {
            throw CommandFailure(.targetUnresolved, remote.isEmpty
                ? "Process \(pid) shows no text-input sheet: press its text field first, so watchOS opens the keyboard, then type. No input sent."
                : "Process \(pid) shows several remote processes, so the text-input sheet is not one; give the sheet's own PID. No input sent.", inputSent: .none)
        }
        return sheet
    }
}
