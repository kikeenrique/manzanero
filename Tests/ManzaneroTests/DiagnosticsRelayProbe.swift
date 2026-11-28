import Foundation
import Testing
@testable import Manzanero

/// Opt-in check on a physical device, enabled by MANZANERO_DIAGNOSTICS_DEVICE
/// (the hardware UDID): opens the device's diagnostics relay through Apple's
/// MobileDevice framework over the Mac's own remoted (`ADCOpenDiagnosticsRelay`),
/// sends its one fixed request (`DiagnosticsRelay.powerSourceRequest`, the
/// IORegistry read of IOPMPowerSource) and prints the reply's keys, value
/// types and values on stderr, one nested level deep. Read-only.
struct DiagnosticsRelayProbeTests {
    @Test(.enabled(if: ProcessInfo.processInfo.environment["MANZANERO_DIAGNOSTICS_DEVICE"] != nil))
    func thePowerSourceEntryIsRead() throws {
        let device = try #require(ProcessInfo.processInfo.environment["MANZANERO_DIAGNOSTICS_DEVICE"])
        let identifier = try LockdownValues.remoteIdentifier(device: device)
        let relay = try DiagnosticsRelay(identifier: identifier)
        let reply = try relay.readPowerSource()
        FileHandle.standardError.write(Data("== diagnostics relay reply\n\(Self.describe(reply, indent: ""))".utf8))
        #expect(reply["Status"] as? String == "Success")
    }

    static func describe(_ dictionary: [String: Any], indent: String) -> String {
        dictionary.keys.sorted().map { key in
            let item = dictionary[key]!
            let type = LockdownValuesProbeTests.typeName(item)
            if let nested = item as? [String: Any], indent.count < 4 {
                return "\(indent)\(key) \(type)\n" + describe(nested, indent: indent + "  ")
            }
            if let array = item as? [Any] { return "\(indent)\(key) \(type) count \(array.count)\n" }
            if item is Data { return "\(indent)\(key) \(type) \((item as! Data).count) bytes\n" }
            return "\(indent)\(key) \(type) \(item)\n"
        }.joined()
    }
}
