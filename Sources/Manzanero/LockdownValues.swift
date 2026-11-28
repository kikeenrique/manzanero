import AppleDeviceBridge
import Foundation

/// A physical device's lockdown values, read through Apple's MobileDevice
/// framework over the Mac's own `remoted` (`ADCCopyLockdownValue`): the
/// accessibility shim's open sequence and one `AMDeviceCopyValue` per
/// domain. Read-only; no service directory connection of this process is
/// opened (docs/internals/transport.md#the-cost-of-this-route).
enum LockdownValues {
    static let batteryDomain = "com.apple.mobile.battery"
    static let diskUsageDomain = "com.apple.disk_usage"

    /// One domain of the device named by its hardware UDID, as a property
    /// list. `dump` is `remotectl dumpstate`, which contacts no device and
    /// gives the identifier `remoted` knows it by.
    static func read(device: String, domain: String,
                     dump: () throws -> Data = StaleDeviceConnection.liveDump) throws -> Any {
        guard let state = try? dump(), let identifier = StaleDeviceConnection.remoteIdentifier(in: state, device: device) else {
            throw CommandFailure(.deviceNotReady,
                "The Mac's remoted has no connected CoreDevice connection for the device; nothing was read.", inputSent: .none)
        }
        var bytes: UnsafeMutablePointer<UInt8>?
        var length = 0
        var status: Int32 = 0
        var error = [CChar](repeating: 0, count: 1024)
        guard ADCCopyLockdownValue(identifier, domain, &bytes, &length, &status, &error, error.count) == 0, let bytes else {
            let message = String(decoding: error.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
            throw CommandFailure(.deviceNotReady, message, inputSent: .none)
        }
        defer { ADCFreeLockdownValue(bytes) }
        let data = Data(bytes: bytes, count: length)
        return try PropertyListSerialization.propertyList(from: data, format: nil)
    }
}
