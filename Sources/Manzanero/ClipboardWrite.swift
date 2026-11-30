import Foundation

/// `clipboard --set <text>` or `clipboard --text-file <path>`: the text put
/// on a device's or a booted simulator's general pasteboard through Apple's
/// `devicectl device pasteboard copy`, the route `clipboard` reads by and
/// `paste` writes by on a device. The text goes on the tool's standard input,
/// never on its command line, and no receipt, plan or message carries it:
/// they give its size only.
struct ClipboardWriteCommand: Equatable, Sendable {
    static let operation = "clipboard-set"
    static let option = "--set"
    /// What `clipboard` reads back at most.
    static let maximumBytes = DeviceSettings.clipboardLimit

    let target: Target
    let text: String

    init(_ target: Target, text: String) throws {
        guard (1...Self.maximumBytes).contains(text.utf8.count), !text.contains("\0") else {
            throw CommandFailure.usage("clipboard \(Self.option) takes 1...\(Self.maximumBytes) UTF-8 bytes without NUL. Nothing was written.")
        }
        self.target = target
        self.text = text
    }

    var device: String { target.identifier }

    /// `devicectl device pasteboard copy`: plain text, written under its
    /// text types, replacing the general pasteboard's items.
    var command: DeviceCommand {
        DeviceCommand(arguments: ["devicectl", "device", "pasteboard", "copy", "--device", device, "--timeout", "30",
                                  "--quiet", "--json-output", "-"], jsonOutput: true)
    }

    /// The text's size, never the text.
    var size: [String: Any] { ["bytes": text.utf8.count, "characters": text.count] }

    func plan() -> [String: Any] {
        ["operation": "clipboard", "action": "set", "platform": target.platform.rawValue, "device": device,
         "executable": command.executable, "arguments": command.arguments,
         "standardInput": "the text, \(text.utf8.count) UTF-8 bytes (not shown)", "text": size,
         "effect": "Replaces the clipboard's items with the text; the earlier contents are not kept."]
    }

    func execute(_ run: (DeviceCommand, Data) throws -> Data) throws -> CommandOutput {
        let output: Data
        do {
            output = try run(command, Data(text.utf8))
        } catch let failure as CommandFailure {
            // devicectl may have replaced the clipboard before failing.
            throw CommandFailure(failure.code, "Clipboard write failed; the clipboard may have changed. \(failure.description)", inputSent: .possible)
        }
        guard let value = try? JSONSerialization.jsonObject(with: output) as? [String: Any],
              (value["info"] as? [String: Any])?["outcome"] as? String == "success" else {
            throw CommandFailure(.toolFailed, "devicectl did not confirm the clipboard write; the clipboard may have changed.", inputSent: .possible)
        }
        let receipt: [String: Any] = ["operation": "clipboard", "action": "set", "status": "written",
            "platform": target.platform.rawValue, "device": device, "text": size,
            "note": "The text is not shown here. Read it back with clipboard; it replaced what the clipboard held."]
        return CommandOutput(data: try JSONSerialization.data(withJSONObject: receipt, options: [.prettyPrinted, .sortedKeys]))
    }
}
