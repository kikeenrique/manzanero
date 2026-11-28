import Foundation
import Testing
@testable import Manzanero

/// Opt-in check on a physical device, enabled by MANZANERO_LOCKDOWN_DEVICE
/// (the hardware UDID): reads the lockdown domains `com.apple.mobile.battery`
/// and `com.apple.disk_usage` through Apple's MobileDevice framework over the
/// Mac's own remoted (`ADCCopyLockdownValue`) and prints each key, its value
/// type and its value on stderr. Read-only: nothing is sent to an app.
struct LockdownValuesProbeTests {
    @Test(.enabled(if: ProcessInfo.processInfo.environment["MANZANERO_LOCKDOWN_DEVICE"] != nil))
    func theBatteryAndDiskUsageDomainsAreRead() throws {
        let device = try #require(ProcessInfo.processInfo.environment["MANZANERO_LOCKDOWN_DEVICE"])
        var failures: [String] = []
        for domain in [LockdownValues.batteryDomain, LockdownValues.diskUsageDomain] {
            do {
                let value = try LockdownValues.read(device: device, domain: domain)
                FileHandle.standardError.write(Data("== \(domain)\n\(Self.describe(value))".utf8))
            } catch {
                failures.append("\(domain): \(error)")
                FileHandle.standardError.write(Data("== \(domain) refused: \(error)\n".utf8))
            }
        }
        #expect(failures.isEmpty, "\(failures)")
    }

    static func describe(_ value: Any) -> String {
        guard let dictionary = value as? [String: Any] else { return "\(type(of: value)): \(value)\n" }
        return dictionary.keys.sorted().map { key in
            let item = dictionary[key]!
            return "\(key) \(typeName(item)) \(item)\n"
        }.joined()
    }

    /// Property-list types by their CoreFoundation type, so a boolean is not
    /// printed as a number.
    static func typeName(_ value: Any) -> String {
        let id = CFGetTypeID(value as CFTypeRef)
        if id == CFBooleanGetTypeID() { return "boolean" }
        if id == CFNumberGetTypeID() { return CFNumberIsFloatType((value as! CFNumber)) ? "real" : "integer" }
        if id == CFStringGetTypeID() { return "string" }
        if id == CFDataGetTypeID() { return "data" }
        if id == CFDateGetTypeID() { return "date" }
        if id == CFArrayGetTypeID() { return "array" }
        if id == CFDictionaryGetTypeID() { return "dictionary" }
        return "other"
    }
}
