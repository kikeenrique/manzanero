import Foundation

/// A physical device named by its name is resolved once, in the parser, to
/// its CoreDevice identifier, and never guessed, as a simulator's name is
/// (`SimulatorTarget`). CoreDevice can list two devices with one name for a
/// while (an Apple TV showing Settings › Remotes and Devices › Remote App and
/// Devices adds a second, unpaired entry), and `devicectl --device <name>`
/// then fails with error 1000 ("Could not uniquely identify a device"). So a
/// value that is neither a UUID nor a hardware UDID is looked up in
/// `devicectl list devices`: exactly one entry with that exact name must be
/// paired, and its identifier is what every request below the parser
/// carries; none or several paired are refused with nothing sent. A batch
/// resolves its target once and gives its steps the identifier. A dry run
/// looks nothing up and plans with the name as given.
enum PhysicalTarget {
    /// The device listing names are resolved against. Only the production
    /// entry points set it (`main.swift`, for the command line and the MCP
    /// server), with `live`; without it a name is passed on as given, so a
    /// test that parses a fixture name never reads the Mac's devices.
    @TaskLocal static var listing: (@Sendable () throws -> Data)? = nil

    static let live: @Sendable () throws -> Data = {
        try ToolRunner().run(["devicectl", "list", "devices", "--timeout", "15", "--json-output", "-", "--quiet"], timeout: 30)
    }

    /// Whether a `--device` value is a name rather than a CoreDevice UUID
    /// or a hardware UDID.
    static func isName(_ value: String) -> Bool {
        UUID(uuidString: value) == nil && !BuildRunCommand.isHardwareUDID(value) && !value.isEmpty && !value.hasPrefix("-")
    }

    /// The identifier a physical target carries: the value itself when it
    /// is a UUID or hardware UDID, or in a dry run; else the CoreDevice
    /// identifier of the one paired device with that exact name.
    static func identifier(_ value: String) throws -> String {
        guard isName(value), !SimulatorTarget.planning, let listing else { return value }
        return try resolve(value, in: listing())
    }

    static func resolve(_ name: String, in listing: Data) throws -> String {
        guard listing.count <= 16_777_216, let root = (try? JSONSerialization.jsonObject(with: listing)) as? [String: Any],
              let devices = (root["result"] as? [String: Any])?["devices"] as? [[String: Any]] else {
            throw CommandFailure(.transportFailed, "devicectl list devices did not answer a device list, so the device named \"\(name)\" was not resolved; nothing was sent.", inputSent: .none)
        }
        let named = devices.filter { ($0["deviceProperties"] as? [String: Any])?["name"] as? String == name }
        let paired = named.filter { ($0["connectionProperties"] as? [String: Any])?["pairingState"] as? String == "paired" }
        let identifiers = paired.compactMap { $0["identifier"] as? String }.filter { UUID(uuidString: $0) != nil }
        if paired.count == 1, identifiers.count == 1 { return identifiers[0] }
        let found = named.count == 1 ? "1 device is" : "\(named.count) devices are"
        let detail = named.isEmpty
            ? "No device is named \"\(name)\" (names are compared exactly, case and spaces included)."
            : "\(found) named \"\(name)\" and \(paired.count) of them paired; exactly one paired device must have the name."
        throw CommandFailure(.targetUnresolved, "\(detail) See devices, and pass the device's identifier (CoreDevice UUID or hardware UDID) instead of its name; nothing was sent.", inputSent: .none, retry: .no)
    }
}
