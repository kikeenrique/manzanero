import AppleDeviceBridge
import Foundation

/// `settings --hardware-keyboard on|off` on a simulator: whether the
/// simulator counts a hardware keyboard as attached, as Device Hub's
/// "Simulate Hardware Keyboard" switch does. While it is on, iOS shows no
/// software keyboard: a focused field keeps focus and takes `type`,
/// `set-value` and `fill`, but the app lays itself out as if no keyboard
/// were on screen. The state lasts until it is switched off or the
/// simulator shuts down (docs/guides/device-settings.md).
///
/// CoreSimulator's `-[SimDevice setHardwareKeyboardEnabled:keyboardType:error:]`
/// reaches the simulator's CoreSimulatorBridge, which calls GraphicsServices'
/// attach call with the byte as the HID standard keyboard type (0 ANSI, 1 ISO,
/// 2 JIS). CoreSimulator has no matching getter, so the state is not read
/// back. A physical device has no known route and is refused before contact.
enum SimulatorHardwareKeyboard {
    static let operation = "hardware-keyboard"
    static let option = "--hardware-keyboard"
    static let states = ["on", "off"]
    /// The keyboard type sent: ANSI. The arrangement of the keys, not the
    /// layout, which stays the simulator's own (`hw=` in its input mode).
    /// It does not change what the tool's keys type: the simulator applied
    /// the ISO table with 0, 1 and 2 alike, so it is not an option of its own.
    static let keyboardType: UInt8 = 0
    static let call = "-[SimDevice setHardwareKeyboardEnabled:keyboardType:error:]"
    static let usage = "settings --hardware-keyboard takes on or off, alone in a call of its own; no input sent."

    /// The request: refused on a physical device before any contact.
    static func request(_ target: Target, _ state: String) throws -> CommandRequest {
        guard target.platform == .simulator else {
            throw CommandFailure.unsupported("settings --hardware-keyboard is for a simulator: no known interface makes a physical device count a keyboard as attached. No device was contacted.")
        }
        return try .input(target, operation, [state])
    }

    static func validated(_ operands: [String]) throws -> [String] {
        guard operands.count == 1, states.contains(operands[0]) else { throw CommandFailure.usage(usage) }
        return operands
    }

    static let effect = "While on, the simulator counts a hardware keyboard as attached and iOS shows no software keyboard: a focused field keeps focus and takes type, set-value and fill, and the app lays itself out as if no keyboard were on screen, so a check of keyboard avoidance sees other behaviour. It stays on until switched off or the simulator shuts down."
    static let stateNote = "CoreSimulator has no call that reads this state. With it on, a focused field's keyboard elements in a tree are below the screen and not visible, and Settings › General › Keyboard lists Hardware Keyboard."

    static func plan(_ input: SimulatorInput) -> [String: Any] {
        ["operation": "settings", "hardwareKeyboard": input.operands.first ?? "", "backend": "coresimulator", "deviceLease": "simulator UUID",
         "call": call, "keyboardType": "ANSI (\(keyboardType))", "effect": effect, "stateReadable": false,
         "execution": "One in-process CoreSimulator call, \(call), with the simulator's UUID; CoreSimulatorBridge in the simulator applies it. No HID event, helper executable or automatic replay."]
    }

    static func execute(_ input: SimulatorInput, info: SimulatorDeviceInfo, environment: SimulatorEnvironment) throws -> Data {
        try Task.checkCancellation()
        let on = input.operands.first == "on"
        try environment.hardwareKeyboard(input.device, on)
        let result: [String: Any] = ["operation": "settings", "platform": "simulator", "device": input.device, "resolvedSimulatorUUID": info.uuid,
                                     "hardwareKeyboard": on ? "on" : "off", "status": "set", "call": call, "keyboardType": "ANSI (\(keyboardType))",
                                     "effect": effect, "stateReadable": false, "note": stateNote]
        return try JSONSerialization.data(withJSONObject: result, options: [.prettyPrinted, .sortedKeys])
    }

    static func set(_ uuid: String, _ on: Bool) throws {
        try DirectSimulatorInput.dispatch(uuid) { owner, error in
            ADCSimulatorSetHardwareKeyboard(owner, on ? 1 : 0, keyboardType, &error, error.count)
        }
    }
}
