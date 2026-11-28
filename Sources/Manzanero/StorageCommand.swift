import Foundation

/// `storage`: a physical device's storage, read from its lockdown domain
/// `com.apple.disk_usage` alone through Apple's MobileDevice framework over
/// the Mac's own `remoted` (`LockdownValues`, docs/guides/storage.md).
/// Read-only: no input, no lease, no quarantine, and no service directory
/// connection of the tool's own.
struct StorageCommand: Equatable, Sendable {
    static let operation = "storage"
    static let route = LockdownValues.route
    typealias Environment = LockdownValues.Environment
    let device: String

    /// A simulator has no lockdown values to read: refused before anything
    /// is contacted.
    init(_ target: Target) throws {
        device = try LockdownValues.device(target, operation: Self.operation, what: "lockdown values")
    }

    func plan() -> [String: Any] {
        LockdownValues.plan(operation: Self.operation, device: device, domain: LockdownValues.diskUsageDomain)
    }

    /// A refused domain is a failure (`unsupported-operation`), not a
    /// receipt of absences.
    func execute(_ environment: Environment) throws -> CommandOutput {
        let value: Any
        do { value = try LockdownValues.read(device: device, domain: LockdownValues.diskUsageDomain, environment) } catch let refused as LockdownValues.DomainRefused {
            throw refused.failure
        }
        var receipt = LockdownValues.receipt(operation: Self.operation, device: device, status: "read")
        receipt["storage"] = try StorageReport.storage(value)
        return try LockdownValues.output(receipt)
    }
}

/// The typed reading of the disk-usage domain.
enum StorageReport {
    /// `availableBytes` is `TotalDataAvailable`, the free space Settings ›
    /// General › Storage shows as available; the smaller `AmountDataAvailable`
    /// is reported beside it under its own key's name
    /// (docs/guides/storage.md#free-space).
    static let fields: [LockdownFields.Field] = [
        ("totalBytes", "TotalDiskCapacity", .bytes),
        ("availableBytes", "TotalDataAvailable", .bytes),
        ("amountDataAvailableBytes", "AmountDataAvailable", .bytes),
        ("dataCapacityBytes", "TotalDataCapacity", .bytes),
        ("reservedBytes", "AmountDataReserved", .bytes),
        ("restoreAvailableBytes", "AmountRestoreAvailable", .bytes),
        ("systemCapacityBytes", "TotalSystemCapacity", .bytes),
        ("systemAvailableBytes", "TotalSystemAvailable", .bytes),
    ]

    static func storage(_ value: Any) throws -> [String: Any] {
        let domain = LockdownValues.diskUsageDomain
        return try LockdownFields.decode(LockdownFields.dictionary(value, domain: domain), domain: domain, fields: fields)
    }
}
