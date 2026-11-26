import AppleDeviceBridge
import Foundation
import Testing
@testable import Manzanero

/// Opt-in experiment on a physical device: does its Universal HID service
/// create a keyboard service on request, as it creates a touch-pad service
/// for the Apple TV remote's swipes, and does the device then count a
/// keyboard as attached? Lists the services; with
/// MANZANERO_KEYBOARD_SERVICE_CREATE=1 also asks for the service and keeps
/// the connection open for MANZANERO_KEYBOARD_SERVICE_HOLD seconds (default
/// 20) so that the screen can be looked at meanwhile. Sends no key. Enabled
/// by MANZANERO_KEYBOARD_SERVICE_DEVICE, the device's identifier.
struct KeyboardServiceProbeTests {
    @Test(.enabled(if: ProcessInfo.processInfo.environment["MANZANERO_KEYBOARD_SERVICE_DEVICE"] != nil))
    func theUniversalHIDServiceIsAskedForAKeyboard() async throws {
        let environment = ProcessInfo.processInfo.environment
        let device = try #require(environment["MANZANERO_KEYBOARD_SERVICE_DEVICE"])
        let run: (DeviceCommand) throws -> Data = { try ToolRunner().run($0.arguments, executable: $0.executable, timeout: 20) }
        let identity = try DirectPhysicalInput.identity(CoreDeviceInput(device: device, operation: "key", operands: []), query: run)
        let create: Int32 = environment["MANZANERO_KEYBOARD_SERVICE_CREATE"] == "1" ? 1 : 0
        let hold = UInt32(environment["MANZANERO_KEYBOARD_SERVICE_HOLD"] ?? "") ?? 20
        var report = [CChar](repeating: 0, count: 65536)
        var failure = [CChar](repeating: 0, count: 1024)
        let status = ADCProbeKeyboardService(identity.uuid, identity.version, create, hold, &report, report.count, &failure, failure.count)
        let text = String(decoding: report.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
        let message = String(decoding: failure.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
        try FileManager.default.createDirectory(atPath: "tmp", withIntermediateDirectories: true)
        try Data(text.utf8).write(to: URL(fileURLWithPath: "tmp/keyboard-service-probe.txt"))
        #expect(status == 0, "\(message)")
    }
}
