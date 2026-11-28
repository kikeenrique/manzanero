import Foundation

/// `battery`: a physical device's battery, read from its lockdown domain
/// `com.apple.mobile.battery` alone through Apple's MobileDevice framework
/// over the Mac's own `remoted` (`LockdownValues`, docs/guides/battery.md).
/// Read-only: no input, no lease, no quarantine, and no service directory
/// connection of the tool's own. Storage is `storage`'s.
struct BatteryCommand: Equatable, Sendable {
    static let operation = "battery"
    static let route = LockdownValues.route
    typealias Environment = LockdownValues.Environment
    let device: String

    /// A simulator has no lockdown values to read: refused before anything
    /// is contacted.
    init(_ target: Target) throws {
        device = try LockdownValues.device(target, operation: Self.operation, what: "battery or lockdown values")
    }

    func plan() -> [String: Any] {
        LockdownValues.plan(operation: Self.operation, device: device, domain: LockdownValues.batteryDomain)
    }

    func execute(_ environment: Environment) throws -> CommandOutput {
        let outcome: BatteryReport.Outcome
        do {
            outcome = try BatteryReport.outcome(LockdownValues.read(device: device, domain: LockdownValues.batteryDomain, environment))
        } catch let refused as LockdownValues.DomainRefused {
            outcome = .notAvailable(reason: refused.message)
        }
        var receipt = LockdownValues.receipt(operation: Self.operation, device: device, status: outcome.status)
        switch outcome {
        case .read(let battery):
            receipt["battery"] = battery
            receipt["more"] = BatteryReport.moreNote
        case .noBattery:
            receipt["note"] = BatteryReport.noBatteryNote
            receipt["sourceKeys"] = ["status": "HasBattery"]
        case .notAvailable(let reason):
            receipt["note"] = BatteryReport.notAvailableNote
            receipt["reason"] = reason
        }
        return try LockdownValues.output(receipt)
    }
}

/// The typed reading of the battery domain.
enum BatteryReport {
    static let fields: [LockdownFields.Field] = [
        ("present", "HasBattery", .flag),
        ("level", "BatteryCurrentCapacity", .percent),
        ("charging", "BatteryIsCharging", .flag),
        ("fullyCharged", "FullyCharged", .flag),
        ("externalPower", "ExternalConnected", .flag),
        ("externalChargeCapable", "ExternalChargeCapable", .flag),
        ("gasGauge", "GasGaugeCapability", .flag),
    ]
    static let noBatteryNote = "This device has no battery."
    static let notAvailableNote = "The battery state is not available from this device."
    /// The pointer a read receipt carries to the health command.
    static let moreNote = "The battery's health (cycle count, capacities, temperature, voltage) is read with diagnostics battery."

    /// What the domain says: a battery read, no battery (the device says
    /// `HasBattery` false), or an answer that cannot tell.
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

    /// Only the device's own `HasBattery` false is "no battery"; an answer
    /// with neither `HasBattery` nor a level cannot tell, and is not read as
    /// one. A key of the wrong type refuses the answer.
    static func outcome(_ value: Any) throws -> Outcome {
        let domain = LockdownValues.batteryDomain
        let dictionary = try LockdownFields.dictionary(value, domain: domain)
        if let item = dictionary["HasBattery"],
           try LockdownFields.value(item, key: "HasBattery", kind: .flag, domain: domain) as? Bool == false {
            return .noBattery
        }
        guard dictionary["HasBattery"] != nil || dictionary["BatteryCurrentCapacity"] != nil else {
            return .notAvailable(reason: "The device's \(domain) answer has neither HasBattery nor BatteryCurrentCapacity.")
        }
        return .read(try LockdownFields.decode(dictionary, domain: domain, fields: fields))
    }
}
