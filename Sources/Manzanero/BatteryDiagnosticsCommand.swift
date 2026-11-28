import Foundation

/// `diagnostics battery`: a physical device's battery facts, read from the
/// power-source entry its diagnostics relay returns for the one fixed request
/// `DiagnosticsRelay` can send (docs/guides/diagnostics.md). Read-only: no
/// input, no lease, no quarantine, and no service directory connection of the
/// tool's own. The level and charging state alone are `battery`'s.
struct BatteryDiagnosticsCommand: Equatable, Sendable {
    static let operation = "diagnostics-battery"
    static let route = "mobiledevice-diagnostics-relay"
    let device: String

    /// How the command reaches the device; tests replace all of it.
    struct Environment {
        /// devicectl's details, for a device named by its name or CoreDevice UUID.
        var details: (String) throws -> Data
        /// The identifier `remoted` knows the hardware UDID by.
        var remoteIdentifier: (String) throws -> String = { try LockdownValues.remoteIdentifier(device: $0) }
        /// The relay's reply to its one request, by `remoted`'s identifier.
        /// Nothing but the identifier is passed: the request is fixed.
        var readPowerSource: (_ identifier: String) throws -> [String: Any] = {
            try DiagnosticsRelay(identifier: $0).readPowerSource()
        }
    }

    /// A simulator has no diagnostics relay: refused before anything is contacted.
    init(_ target: Target) throws {
        guard target.platform == .physical else {
            throw CommandFailure.usage("diagnostics battery takes a physical device (--device <UDID>): a simulator has no battery or diagnostics relay to read. Nothing was contacted.")
        }
        guard !target.identifier.isEmpty, !target.identifier.hasPrefix("-") else { throw CommandFailure.usage("Provide a valid device identifier.") }
        device = target.identifier
    }

    func plan() -> [String: Any] {
        ["backend": Self.route, "operation": Self.operation, "device": device, "readOnly": true,
         "service": DiagnosticsRelay.service, "request": DiagnosticsRelay.powerSourceRequest,
         "execution": "Find the device's connection in the Mac's remoted (remotectl dumpstate; a name or CoreDevice UUID is first resolved to the hardware UDID from devicectl's details), open the device's diagnostics relay through Apple's MobileDevice framework, send it the one fixed request shown here (the IORegistry entry of class IOPMPowerSource), read its one reply and close the connection. No other request can be sent: the same service restarts, shuts down and sleeps a device. No input is sent and no service directory connection of the tool's own is opened. Nothing is contacted by this dry run."]
    }

    func execute(_ environment: Environment) throws -> CommandOutput {
        let udid = device.range(of: LockdownValues.hardwareUDIDPattern, options: .regularExpression) != nil
            ? device : try CoreDeviceInput.hardwareUDID(environment.details(device))
        let identifier = try environment.remoteIdentifier(udid)
        let reply: [String: Any]
        do { reply = try environment.readPowerSource(identifier) } catch {
            throw CommandFailure.classify(error).noInputSent()
        }
        let outcome = try BatteryDiagnosticsReport.outcome(reply)
        var receipt: [String: Any] = ["operation": Self.operation, "device": device, "route": Self.route, "readOnly": true,
                                      "status": outcome.status, "request": DiagnosticsRelay.powerSourceRequest]
        switch outcome {
        case .read(let battery):
            receipt["battery"] = battery
            receipt["note"] = BatteryDiagnosticsReport.settingsNote
        case .noBattery:
            receipt["note"] = BatteryReport.noBatteryNote
            receipt["sourceKeys"] = ["status": "BatteryInstalled"]
        case .notAvailable(let reason):
            receipt["note"] = BatteryDiagnosticsReport.notAvailableNote
            receipt["reason"] = reason
        }
        return try LockdownValues.output(receipt)
    }
}

/// The typed reading of the relay's reply: the battery facts only,
/// each with the device's own key beside it. A fact the entry does not hold
/// is listed in `notReturned` and never guessed; a fact of the wrong type
/// refuses the answer. Everything else in the entry (identifying values such
/// as serial numbers among it) is left out.
enum BatteryDiagnosticsReport {
    enum Kind { case flag, count, signed }
    /// Receipt field, the entry's key and its type, in receipt order. A key
    /// is looked up on the entry first and then in its `BatteryData`, where
    /// some iOS versions keep the capacities.
    static let fields: [(field: String, key: String, kind: Kind)] = [
        ("present", "BatteryInstalled", .flag),
        ("cycleCount", "CycleCount", .count),
        ("designCapacityMAh", "DesignCapacity", .count),
        ("fullChargeCapacityMAh", "FullChargeCapacity", .count),
        ("currentCapacityMAh", "AppleRawCurrentCapacity", .count),
        ("temperatureRaw", "Temperature", .signed),
        ("voltageMV", "Voltage", .count),
        ("currentMA", "InstantAmperage", .signed),
        ("charging", "IsCharging", .flag),
        ("fullyCharged", "FullyCharged", .flag),
        ("externalPower", "ExternalConnected", .flag),
    ]
    static let fullChargeOfDesignBasis = "fullChargeCapacityMAh / designCapacityMAh (FullChargeCapacity / DesignCapacity), as a percentage to one decimal"
    /// Carried by every read receipt: Settings' Battery Health figure is
    /// computed by Apple from something this reply does not hold, so the
    /// ratio above is no stand-in for it (docs/guides/diagnostics.md#limits).
    static let settingsNote = "Settings' Battery Health maximum capacity is Apple's own figure: it is not in this reply and can differ from fullChargeOfDesignPercent, which is only FullChargeCapacity over DesignCapacity."
    static let temperatureConversion = "temperatureCelsius = Temperature / 100 (the entry gives hundredths of a degree Celsius)"
    static let notAvailableNote = "The battery's diagnostics are not available from this device."

    enum Outcome {
        case read([String: Any])
        case noBattery
        case notAvailable(reason: String)

        var status: String {
            switch self {
            case .read: "read"
            case .noBattery: "no-battery"
            case .notAvailable: "not-available"
            }
        }
    }

    /// Only the entry's own `BatteryInstalled` false is "no battery". A reply
    /// that is not `Success`, or one with no power-source entry, cannot tell.
    static func outcome(_ reply: [String: Any]) throws -> Outcome {
        guard let status = reply["Status"] else {
            return .notAvailable(reason: "The diagnostics relay's reply has no Status.")
        }
        guard let text = status as? String else { throw LockdownFields.wrong("The diagnostics relay's Status is not a string.") }
        guard text == "Success" else {
            return .notAvailable(reason: "The diagnostics relay answered Status \(text).")
        }
        var found: [String: Any]?
        if let diagnostics = reply["Diagnostics"] {
            guard let dictionary = diagnostics as? [String: Any] else { throw LockdownFields.wrong("The diagnostics relay's Diagnostics is not a dictionary.") }
            if let registry = dictionary["IORegistry"] {
                guard let entry = registry as? [String: Any] else { throw LockdownFields.wrong("The diagnostics relay's IORegistry is not a dictionary.") }
                found = entry
            }
        }
        guard let entry = found, !entry.isEmpty else {
            return .notAvailable(reason: "The device returned no IOPMPowerSource entry.")
        }
        if let installed = entry["BatteryInstalled"], try value(installed, key: "BatteryInstalled", kind: .flag) as? Bool == false {
            return .noBattery
        }
        return .read(try decode(entry))
    }

    static func decode(_ entry: [String: Any]) throws -> [String: Any] {
        let nested = entry["BatteryData"]
        if let nested, !(nested is [String: Any]) { throw LockdownFields.wrong("IOPMPowerSource BatteryData is not a dictionary.") }
        let batteryData = nested as? [String: Any] ?? [:]
        var section: [String: Any] = [:]
        var missing: [String] = []
        var keys: [String: String] = [:]
        for (field, key, kind) in fields {
            let found: (Any, String)? = entry[key].map { ($0, key) } ?? batteryData[key].map { ($0, "BatteryData.\(key)") }
            guard let (item, source) = found else { missing.append(field); continue }
            section[field] = try value(item, key: source, kind: kind)
            keys[field] = source
        }
        if let raw = section["temperatureRaw"] as? Int64 {
            section["temperatureCelsius"] = NSDecimalNumber(mantissa: UInt64(raw.magnitude), exponent: -2, isNegative: raw < 0)
            section["temperatureConversion"] = temperatureConversion
        } else {
            missing.append("temperatureCelsius")
        }
        if let design = section["designCapacityMAh"] as? Int64, let maximum = section["fullChargeCapacityMAh"] as? Int64, design > 0 {
            // Tenths, as a decimal, so JSON prints 88.3 and not 88.299999999999997.
            let tenths = (Double(maximum) * 1000 / Double(design)).rounded()
            section["fullChargeOfDesignPercent"] = NSDecimalNumber(mantissa: UInt64(tenths), exponent: -1, isNegative: false)
            section["fullChargeOfDesignBasis"] = fullChargeOfDesignBasis
        } else {
            missing.append("fullChargeOfDesignPercent")
        }
        section["notReturned"] = missing
        section["sourceKeys"] = keys
        return section
    }

    static func value(_ item: Any, key: String, kind: Kind) throws -> Any {
        switch kind {
        case .flag:
            guard CFGetTypeID(item as CFTypeRef) == CFBooleanGetTypeID(), let flag = item as? Bool else {
                throw LockdownFields.wrong("IOPMPowerSource \(key) is not a boolean.")
            }
            return flag
        case .count, .signed:
            guard let number = LockdownFields.integer(item) else { throw LockdownFields.wrong("IOPMPowerSource \(key) is not an integer.") }
            if kind == .count, number < 0 { throw LockdownFields.wrong("IOPMPowerSource \(key) is negative.") }
            return number
        }
    }
}
