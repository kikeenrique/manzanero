import Foundation

/// `battery`: a physical device's battery and storage, read from its
/// lockdown domains `com.apple.mobile.battery` and `com.apple.disk_usage`
/// through Apple's MobileDevice framework over the Mac's own `remoted`
/// (`LockdownValues`, docs/guides/battery.md). Read-only: no input, no lease,
/// no quarantine, and no service directory connection of the tool's own.
struct BatteryCommand: Equatable, Sendable {
    static let operation = "battery"
    static let route = "mobiledevice-lockdown"
    let device: String

    /// A simulator has no lockdown values to read: refused before anything
    /// is contacted.
    init(_ target: Target) throws {
        guard target.platform == .physical else {
            throw CommandFailure.usage("battery takes a physical device (--device <UDID>): a simulator has no battery or lockdown values to read. Nothing was contacted.")
        }
        guard !target.identifier.isEmpty, !target.identifier.hasPrefix("-") else { throw CommandFailure.usage("Provide a valid device identifier.") }
        device = target.identifier
    }

    func plan() -> [String: Any] {
        ["backend": Self.route, "operation": Self.operation, "device": device, "readOnly": true,
         "domains": [LockdownValues.batteryDomain, LockdownValues.diskUsageDomain],
         "execution": "Find the device's connection in the Mac's remoted (remotectl dumpstate; a name or CoreDevice UUID is first resolved to the hardware UDID from devicectl's details), then for each domain open the device through Apple's MobileDevice framework, start a session, read the whole domain (AMDeviceCopyValue), stop the session and disconnect. No input is sent and no service directory connection of the tool's own is opened. Nothing is contacted by this dry run."]
    }

    /// How the command reaches the device; tests replace all of it.
    struct Environment {
        /// devicectl's details, for a device named by its name or CoreDevice UUID.
        var details: (String) throws -> Data
        /// The identifier `remoted` knows the hardware UDID by.
        var remoteIdentifier: (String) throws -> String = { try LockdownValues.remoteIdentifier(device: $0) }
        /// One whole domain, by `remoted`'s identifier.
        var read: (_ identifier: String, _ domain: String) throws -> Any = { try LockdownValues.read(identifier: $0, domain: $1) }
    }

    static let hardwareUDIDPattern = "^(?:[0-9A-Fa-f]{8}-[0-9A-Fa-f]{16}|[0-9A-Fa-f]{40})$"

    func execute(_ environment: Environment) throws -> CommandOutput {
        let udid = device.range(of: Self.hardwareUDIDPattern, options: .regularExpression) != nil
            ? device : try CoreDeviceInput.hardwareUDID(environment.details(device))
        let identifier = try environment.remoteIdentifier(udid)
        var sections: [String: [String: Any]] = [:]
        var refusals: [CommandFailure] = []
        for (name, domain, decode) in [("battery", LockdownValues.batteryDomain, BatteryReport.battery),
                                       ("storage", LockdownValues.diskUsageDomain, BatteryReport.storage)] {
            let value: Any
            do { value = try environment.read(identifier, domain) } catch {
                let failure = CommandFailure.classify(error).noInputSent()
                refusals.append(failure)
                sections[name] = BatteryReport.unavailable(name, reason: failure.description)
                continue
            }
            sections[name] = try decode(value)
        }
        // Neither domain answered: a failure, not a receipt of absences.
        if refusals.count == 2 { throw refusals[0] }
        var receipt: [String: Any] = ["operation": Self.operation, "device": device, "route": Self.route, "readOnly": true,
                                      "status": refusals.isEmpty ? "read" : "partial"]
        for (name, section) in sections { receipt[name] = section }
        return CommandOutput(data: try JSONSerialization.data(withJSONObject: receipt, options: [.prettyPrinted, .sortedKeys]))
    }
}

/// The typed reading of the two lockdown dictionaries: a key that is missing
/// is listed in `notReturned` and never guessed; a key of the wrong type
/// refuses the whole answer.
enum BatteryReport {
    /// Receipt field, lockdown key and type, in receipt order.
    enum Kind { case flag, percent, bytes }
    static let batteryFields: [(field: String, key: String, kind: Kind)] = [
        ("present", "HasBattery", .flag),
        ("level", "BatteryCurrentCapacity", .percent),
        ("charging", "BatteryIsCharging", .flag),
        ("fullyCharged", "FullyCharged", .flag),
        ("externalPower", "ExternalConnected", .flag),
        ("externalChargeCapable", "ExternalChargeCapable", .flag),
        ("gasGauge", "GasGaugeCapability", .flag),
    ]
    /// `availableBytes` is `AmountDataAvailable`, the smaller of the two
    /// free-space values the device returns (docs/guides/battery.md).
    static let storageFields: [(field: String, key: String, kind: Kind)] = [
        ("totalBytes", "TotalDiskCapacity", .bytes),
        ("availableBytes", "AmountDataAvailable", .bytes),
        ("totalDataAvailableBytes", "TotalDataAvailable", .bytes),
        ("dataCapacityBytes", "TotalDataCapacity", .bytes),
        ("reservedBytes", "AmountDataReserved", .bytes),
        ("restoreAvailableBytes", "AmountRestoreAvailable", .bytes),
        ("systemCapacityBytes", "TotalSystemCapacity", .bytes),
        ("systemAvailableBytes", "TotalSystemAvailable", .bytes),
    ]

    static func battery(_ value: Any) throws -> [String: Any] {
        try decode(value, domain: LockdownValues.batteryDomain, fields: batteryFields)
    }

    static func storage(_ value: Any) throws -> [String: Any] {
        try decode(value, domain: LockdownValues.diskUsageDomain, fields: storageFields)
    }

    /// A section for a domain the device did not answer: every fact absent.
    static func unavailable(_ section: String, reason: String) -> [String: Any] {
        let fields = section == "battery" ? batteryFields : storageFields
        return ["notReturned": fields.map(\.field), "unavailable": reason]
    }

    static func decode(_ value: Any, domain: String, fields: [(field: String, key: String, kind: Kind)]) throws -> [String: Any] {
        guard let dictionary = value as? [String: Any] else {
            throw wrong("The device's \(domain) answer is not a dictionary.")
        }
        var section: [String: Any] = [:]
        var missing: [String] = []
        var keys: [String: String] = [:]
        for (field, key, kind) in fields {
            guard let item = dictionary[key] else { missing.append(field); continue }
            keys[field] = key
            switch kind {
            case .flag:
                guard CFGetTypeID(item as CFTypeRef) == CFBooleanGetTypeID(), let flag = item as? Bool else {
                    throw wrong("\(domain) \(key) is not a boolean.")
                }
                section[field] = flag
            case .percent, .bytes:
                guard let number = integer(item) else { throw wrong("\(domain) \(key) is not an integer.") }
                if kind == .percent, !(0...100).contains(number) { throw wrong("\(domain) \(key) is \(number), not a percentage.") }
                if kind == .bytes, number < 0 { throw wrong("\(domain) \(key) is negative.") }
                section[field] = number
            }
        }
        section["notReturned"] = missing
        section["sourceKeys"] = keys
        return section
    }

    /// An integer property-list number: not a boolean, not a real.
    static func integer(_ value: Any) -> Int64? {
        let object = value as CFTypeRef
        guard CFGetTypeID(object) == CFNumberGetTypeID(), !CFNumberIsFloatType((object as! CFNumber)) else { return nil }
        var number: Int64 = 0
        return CFNumberGetValue((object as! CFNumber), .sInt64Type, &number) ? number : nil
    }

    static func wrong(_ message: String) -> CommandFailure {
        CommandFailure(.transportFailed, "\(message) The answer was not used; no input was sent.", inputSent: .none)
    }
}
