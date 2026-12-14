import AppleDeviceBridge
import Foundation

/// `remote home --hold <seconds>` on a physical Apple TV: one consumer usage
/// held on a consumer button service that the device's Universal HID service
/// creates for the call (`ADCPerformConsumerButtonHold`), because the device's
/// own button service failed during a 1.5 s hold. The report is
/// UniversalHID.framework's consumer report (docs/guides/apple-tv.md#a-held-home-on-a-device):
/// the usage enters the report's array (down), stays for the hold, and leaves
/// it (up). Whether the system takes such a service's button for Home's long
/// press is the device's answer, read on the screen.
struct ConsumerButtonHold {
    let uuid: String
    let version: String
    let usage: UInt64
    let holdMicroseconds: UInt32

    static let service = "com.apple.coredevice.feature.remote.universalhidservice"

    /// The research switch that chooses the usage: consumer Menu (0x40, the
    /// usage the button service takes for home, and the default) or AC Home
    /// (0x223). Nothing else is accepted.
    static let usageVariable = "MANZANERO_REMOTE_HOME_USAGE"
    static let usages: [String: UInt64] = ["0x40": ADCConsumerUsageMenu, "0x223": ADCConsumerUsageACHome]
    static let usageNames: [UInt64: String] = [ADCConsumerUsageMenu: "Menu", ADCConsumerUsageACHome: "AC Home"]
    static let usageRefusal = "\(usageVariable) takes 0x40 (Menu, the default) or 0x223 (AC Home) for remote home --hold on a physical Apple TV; no input sent."

    static func usage(_ environment: [String: String]) throws -> UInt64 {
        guard let value = environment[usageVariable] else { return ADCConsumerUsageMenu }
        guard let usage = usages[value.lowercased()] else { throw CommandFailure.usage(usageRefusal) }
        return usage
    }

    static func hex(_ usage: UInt64) -> String { "0x" + String(usage, radix: 16) }

    static func describe(_ usage: UInt64) -> [String: Any] {
        ["service": service, "serviceID": hex(ADCConsumerButtonServiceID), "usagePage": 12, "usage": usage,
         "consumerUsage": hex(usage), "consumerUsageName": usageNames[usage] ?? "unknown"]
    }

    static let execution = "create a consumer button service (Consumer page 12, usage 1) on the device's Universal HID service, send one consumer report with the usage down, wait the hold, send the empty report, and close the connection, which takes the service away. No helper executable, no retry."

    /// The reports the bridge sends for a usage: down (the usage in the
    /// first slot) and up (empty), each ADCConsumerReportLength bytes.
    static func reports(_ usage: UInt64) -> (down: [UInt8], up: [UInt8])? {
        var down = [UInt8](repeating: 0, count: Int(ADCConsumerReportLength))
        var up = down
        guard ADCConsumerButtonReport(usage, &down) == 0, ADCConsumerButtonReport(0, &up) == 0 else { return nil }
        return (down, up)
    }

    static func dispatch(_ hold: ConsumerButtonHold) throws {
        var error = [CChar](repeating: 0, count: 1024)
        let status = ADCPerformConsumerButtonHold(hold.uuid, hold.version, hold.usage, hold.holdMicroseconds,
                                                  { Task.isCancelled ? 1 : 0 }, &error, error.count)
        // A status of ADCInputOutcomeUnknown is reported as such (and the
        // device quarantined) before a cancellation is.
        guard status == 0 else {
            throw CommandFailure.inputDispatch(status: status, message: String(decoding: error.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self))
        }
        try Task.checkCancellation()
    }
}
