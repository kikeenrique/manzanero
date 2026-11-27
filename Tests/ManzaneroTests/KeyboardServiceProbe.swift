import AppleDeviceBridge
import Foundation
import Testing
@testable import Manzanero

/// Opt-in check on a physical device, enabled by
/// MANZANERO_KEYBOARD_SERVICE_DEVICE (the device's identifier or name):
/// lists its Universal HID services, read-only, on a connection of its own
/// (`ADCListUniversalHIDServices`), and says whether the tool's keyboard
/// service is among them. With MANZANERO_KEYBOARD_SERVICE_CREATE=1 it also
/// opens the keyboard service that `settings --hardware-keyboard` holds
/// (`ADCOpenKeyboardService`, which requires it in the list of its own
/// connection), keeps it for MANZANERO_KEYBOARD_SERVICE_HOLD seconds
/// (default 20, at most 900) so the screen can be looked at, and closes it.
/// A list read on another connection does not show it, even while it is
/// held (the iPhone 13 mini, 2026-11-27): this check records that list
/// while held and after the close, and expects nothing of it. Sends no key.
/// The listing goes to tmp/keyboard-service-probe.txt.
struct KeyboardServiceProbeTests {
    @Test(.enabled(if: ProcessInfo.processInfo.environment["MANZANERO_KEYBOARD_SERVICE_DEVICE"] != nil))
    func theUniversalHIDServiceIsAskedForAKeyboard() async throws {
        let environment = ProcessInfo.processInfo.environment
        let device = try #require(environment["MANZANERO_KEYBOARD_SERVICE_DEVICE"])
        let run: (DeviceCommand) throws -> Data = { try ToolRunner().run($0.arguments, executable: $0.executable, timeout: 20) }
        let identity = try DirectPhysicalInput.identity(CoreDeviceInput(device: device, operation: "key", operands: []), query: run)
        let hold = min(UInt32(environment["MANZANERO_KEYBOARD_SERVICE_HOLD"] ?? "") ?? 20, 900)
        var text = ""
        func list(_ title: String) throws -> Bool {
            var error = [CChar](repeating: 0, count: 1024), listed: Int32 = 0
            var lines: [String] = []
            let status = ADCListUniversalHIDServices(identity.uuid, identity.version, { id, product in
                lines.append("\(id) \(product.map { String(cString: $0) } ?? "")")
            }, &listed, &error, error.count)
            try #require(status == 0, "\(DirectSimulatorInput.message(error))")
            text += "== \(title): \(lines.count) services, tool keyboard listed: \(listed == 1)\n" + lines.joined(separator: "\n") + "\n"
            return listed == 1
        }
        defer {
            try? FileManager.default.createDirectory(atPath: "tmp", withIntermediateDirectories: true)
            try? Data(text.utf8).write(to: URL(fileURLWithPath: "tmp/keyboard-service-probe.txt"))
        }
        let before = try list("before")
        guard environment["MANZANERO_KEYBOARD_SERVICE_CREATE"] == "1" else { return }
        #expect(!before, "The tool's keyboard service was already listed before this check opened one.")
        var error = [CChar](repeating: 0, count: 1024), serviceID: UInt64 = 0
        var owner: UnsafeMutableRawPointer?
        let status = ADCOpenKeyboardService(identity.uuid, identity.version, &serviceID, &owner, &error, error.count)
        try #require(status == 0 && owner != nil, "\(DirectSimulatorInput.message(error))")
        text += "== opened service \(serviceID), listed on its own connection\n"
        _ = try list("while held, from another connection")
        for _ in 0..<hold where ADCKeyboardServiceIsOpen(owner) == 1 { sleep(1) }
        let open = ADCKeyboardServiceIsOpen(owner) == 1
        text += "== connection open at the end of the hold: \(open)\n"
        ADCCloseKeyboardService(owner)
        _ = try list("after close")
        #expect(open, "The keyboard service's connection closed during the hold.")
    }
}
