import AppleDeviceBridge
import Foundation
import Synchronization

/// `settings --hardware-keyboard` in the forms that hold the state for a
/// while: on a physical iPhone or iPad always, and on a simulator for the
/// timed form and inside a batch (docs/guides/device-settings.md#a-hardware-keyboard-on-a-device).
///
/// A device has no setting to flip. Its Universal HID service creates a
/// keyboard service on request (`ADCOpenKeyboardService`), and iOS counts a
/// hardware keyboard as attached for as long as the connection that created
/// it stays open: the software keyboard leaves and an app lays itself out as
/// if none were on screen. So the state lasts exactly as long as something
/// holds that connection:
///
/// - `--hardware-keyboard on --hardware-keyboard-seconds <n>`: a foreground
///   command that holds it for n seconds or until SIGINT/SIGTERM.
/// - In a batch, `settings --hardware-keyboard on` ... `off`: held while the
///   steps between run, and let go at `off`, the end of the batch, a failed
///   step or a cancellation.
///
/// A bare `on` or `off` on a device outside a batch is refused: the state
/// would end with the command that set it, and no other process holds one to
/// switch off. On a simulator a bare `on` and `off` keep their meaning
/// (`SimulatorHardwareKeyboard`, a state that lasts until changed), and the
/// held forms map onto those two calls.
///
/// No key is sent through the created service, and it takes no input lease:
/// `type`, `press` and the rest go on from this and other processes while it
/// is held. A lock of its own (`DeviceLeaseRegistry.exclusive`) keeps a
/// second holder away.
struct HardwareKeyboardCommand: Sendable, Equatable {
    static let operation = SimulatorHardwareKeyboard.operation
    static let secondsOption = "--hardware-keyboard-seconds"
    static let seconds = 1...600
    /// The lock beside the lease (`DeviceLeaseRegistry.exclusive`).
    static let lockPurpose = "hardware-keyboard"

    let target: Target
    let on: Bool
    /// The foreground form: how long to hold. Nil for a batch step.
    let seconds: Int?

    static let batchOnly = "On a physical device the hardware keyboard lasts only while something holds it: use settings --hardware-keyboard on --hardware-keyboard-seconds <1...600> --device <UDID> (held in the foreground until the time is up or an interrupt), or put settings --hardware-keyboard on and off around the steps of a batch. Nothing was sent."
    static let nothingToSwitchOff = "On a physical device settings --hardware-keyboard off is a batch step that ends the on before it: a hardware keyboard held by another command ends when that command or batch ends (or is interrupted), and no other process can switch it off. Nothing was sent."
    static let secondsUsage = "\(secondsOption) takes \(seconds.lowerBound)...\(seconds.upperBound) with --hardware-keyboard on."
    static let notInBatch = "\(secondsOption) holds the hardware keyboard in the foreground and cannot be a batch step: put settings --hardware-keyboard on and off around the steps instead."

    static let effect = "While on, iOS counts a hardware keyboard as attached and shows no software keyboard: a focused field keeps its focus and takes type, set-value and fill, and an app lays itself out as if no keyboard were on screen. Settings shows a Hardware Keyboard page meanwhile; its keyboard type and layouts are the device's own settings and are not touched."
    static let deviceLifetime = "On a device it lasts only while this command or batch holds the keyboard service's connection; the device takes the service away when the connection closes, also if the process exits. No key is sent through the service, and no input lease is taken."

    /// The request for `settings --hardware-keyboard <state>` with or without
    /// `--hardware-keyboard-seconds`. A simulator's bare on and off stay its
    /// existing setting; everything else is this command.
    static func request(_ target: Target, _ state: String, seconds text: String?) throws -> CommandRequest {
        let state = try SimulatorHardwareKeyboard.validated([state])[0]
        if let text {
            guard state == "on", let count = Int(text), seconds.contains(count) else { throw CommandFailure.usage(secondsUsage) }
            return .hardwareKeyboard(Self(target: target, on: true, seconds: count))
        }
        if target.platform == .simulator { return try .input(target, operation, [state]) }
        return .hardwareKeyboard(Self(target: target, on: state == "on", seconds: nil))
    }

    var service: [String: Any] {
        ["usagePage": 1, "usage": 6, "serviceID": Int(ADCKeyboardServiceID), "product": ADCKeyboardServiceProduct,
         "listedAs": "CD-" + ADCKeyboardServiceProduct]
    }

    /// The dry-run plan of the foreground form, or of a batch step.
    func plan(identity: [String]?) -> [String: Any] {
        var plan: [String: Any] = ["operation": "settings", "hardwareKeyboard": on ? "on" : "off", "platform": target.platform.rawValue,
                                   "device": target.identifier, "effect": Self.effect]
        if let seconds { plan["seconds"] = seconds }
        if target.platform == .simulator {
            plan["backend"] = "coresimulator"
            plan["call"] = SimulatorHardwareKeyboard.call
            plan["execution"] = seconds != nil
                ? "Handoff pause, the booted simulator, then \(SimulatorHardwareKeyboard.call) on, a wait of \(seconds!) s (SIGINT or SIGTERM ends it sooner), and the same call off. The simulator's lease is taken only for each call. Nothing is queried by this dry run."
                : "The simulator's own setting: \(SimulatorHardwareKeyboard.call) \(on ? "on" : "off"), as outside a batch; the batch switches it off again at its off step, its end, a failed step or a cancellation. Nothing is queried by this dry run."
            return plan
        }
        plan["backend"] = "coredevice-direct"
        plan["service"] = service
        plan["lifetime"] = Self.deviceLifetime
        if let identity { plan["identityArguments"] = identity }
        plan["execution"] = on
            ? "Handoff pause, devicectl details (identity, Developer Mode, an iPhone or iPad), the device's hardware-keyboard lock (not the input lease), then ADCOpenKeyboardService: a Universal HID connection, createService for a keyboard service (Generic Desktop 1, Keyboard 6), a barrier, and the device's own list must show it. "
                + (seconds != nil ? "Held for \(seconds!) s or until SIGINT or SIGTERM, then the connection is closed, which ends the service on the device. Nothing is queried by this dry run."
                                  : "Held until the batch's off step, its end, a failed step or a cancellation; then the connection is closed, which ends the service on the device. Nothing is queried by this dry run.")
            : "Ends the on before it: the keyboard service's connection is closed, which ends the service on the device. Nothing is queried by this dry run."
        return plan
    }
}

/// One `on` ... `off` of a batch as it was built.
struct HardwareKeyboardSpan: Sendable, Equatable {
    /// 1-based step numbers.
    let step: Int
    var offStep: Int?
    var stepsWhileOn: [Int] = []

    var plan: [String: Any] {
        ["onStep": step, "offStep": offStep.map { $0 as Any } ?? NSNull(), "offAtEndOfBatch": offStep == nil, "stepsWhileOn": stepsWhileOn,
         "lifetime": "On from step \(step) to \(offStep.map { "step \($0)" } ?? "the end of the batch"); a failed step or a cancellation also switches it off."]
    }
}

/// The keyboard service as the command service reaches it. `live` is the
/// bridge; tests pass their own.
struct KeyboardServiceTransport: Sendable {
    /// Opens the service on a device and returns its owner, or throws with
    /// nothing held. There is no read of it from another connection: the
    /// device lists a created service only on the connection that created it.
    let open: @Sendable (_ uuid: String, _ version: String) throws -> KeyboardServiceOwner

    static let live = KeyboardServiceTransport(open: { uuid, version in
        var error = [CChar](repeating: 0, count: 1024), serviceID: UInt64 = 0
        var owner: UnsafeMutableRawPointer?
        let status = ADCOpenKeyboardService(uuid, version, &serviceID, &owner, &error, error.count)
        guard status == 0, let owner else {
            throw CommandFailure(.transportFailed, DirectSimulatorInput.message(error), inputSent: .none)
        }
        let handle = KeyboardServiceHandle(owner)
        return KeyboardServiceOwner(serviceID: serviceID, isOpen: { handle.isOpen }, close: { handle.close() })
    })
}

/// The bridge's owner pointer, closed once.
private final class KeyboardServiceHandle: Sendable {
    // The pointer's bit pattern; zero once closed.
    private let state: Mutex<UInt>
    init(_ owner: UnsafeMutableRawPointer) { state = Mutex(UInt(bitPattern: owner)) }
    var isOpen: Bool {
        state.withLock { bits in UnsafeMutableRawPointer(bitPattern: bits).map { ADCKeyboardServiceIsOpen($0) == 1 } ?? false }
    }
    func close() {
        let bits = state.withLock { value -> UInt in defer { value = 0 }; return value }
        if let owner = UnsafeMutableRawPointer(bitPattern: bits) { ADCCloseKeyboardService(owner) }
    }
    deinit { close() }
}

/// An open keyboard service: whether its connection still holds, and how to
/// let it go (once; later calls do nothing).
final class KeyboardServiceOwner: Sendable {
    let serviceID: UInt64
    private let isOpenCheck: @Sendable () -> Bool
    private let closeOnce: Mutex<(@Sendable () -> Void)?>

    init(serviceID: UInt64, isOpen: @escaping @Sendable () -> Bool, close: @escaping @Sendable () -> Void) {
        self.serviceID = serviceID
        isOpenCheck = isOpen
        closeOnce = Mutex(close)
    }

    var isOpen: Bool { isOpenCheck() }

    func close() {
        let close = closeOnce.withLock { value -> (@Sendable () -> Void)? in defer { value = nil }; return value }
        close?()
    }
}

/// The hardware keyboard while it is on: a device's open service with its
/// lock, or a simulator whose setting was switched on.
final class HardwareKeyboardSession: @unchecked Sendable {
    enum Holder {
        case device(owner: KeyboardServiceOwner, lock: DeviceLease, uuid: String, version: String)
        case simulator(uuid: String)
    }

    let holder: Holder
    let target: Target
    /// The step that switched it on, in a batch.
    let step: Int?
    let started: DispatchTime
    // Touched by the batch or the foreground command only.
    var stepsWhileOn: [Int] = []
    private let lock = NSLock()
    // Guarded by `lock`.
    private var ended: [String: Any]?

    init(holder: Holder, target: Target, step: Int?, started: DispatchTime = .now()) {
        self.holder = holder
        self.target = target
        self.step = step
        self.started = started
    }

    var isOpen: Bool {
        if case .device(let owner, _, _, _) = holder { return owner.isOpen }
        return true
    }

    /// The fields of the step or command that switched it on.
    func onReceipt() -> [String: Any] {
        var receipt: [String: Any] = ["operation": "settings", "hardwareKeyboard": "on", "status": "on", "platform": target.platform.rawValue,
                                      "device": target.identifier, "effect": HardwareKeyboardCommand.effect, "verified": false]
        switch holder {
        case .device(let owner, _, let uuid, _):
            receipt.merge(["backend": "coredevice-direct", "resolvedCoreDeviceUUID": uuid, "serviceID": Int(owner.serviceID),
                           "listedOnItsConnection": true, "lifetime": HardwareKeyboardCommand.deviceLifetime]) { _, new in new }
        case .simulator(let uuid):
            receipt.merge(["backend": "coresimulator", "resolvedSimulatorUUID": uuid, "call": SimulatorHardwareKeyboard.call,
                           "stateReadable": false]) { _, new in new }
        }
        return receipt
    }

    static let releaseNote = "The device ends the keyboard service when the connection that created it closes. Nothing on the Mac can read that back: a list read on another connection does not show a service created on this one. Look at the screen (a focused field's software keyboard comes back by itself) if it matters."

    /// Lets it go once and returns the summary; later calls return the
    /// first summary. `switchOff` is a simulator's call.
    func finish(releasedBy reason: String, offStep: Int? = nil, switchOff: @Sendable (_ uuid: String) throws -> Void) -> [String: Any] {
        lock.lock()
        defer { lock.unlock() }
        if let ended { return ended }
        var summary: [String: Any] = ["releasedBy": reason, "offStep": offStep.map { $0 as Any } ?? NSNull(), "releaseVerified": false,
            "heldMilliseconds": Int((DispatchTime.now().uptimeNanoseconds - started.uptimeNanoseconds) / 1_000_000)]
        if let step { summary["onStep"] = step; summary["stepsWhileOn"] = stepsWhileOn }
        switch holder {
        case .device(let owner, let lock, _, _):
            let lost = !owner.isOpen
            owner.close()
            lock.release()
            summary["connection"] = lost ? "lost-before-release" : "closed"
            summary["release"] = "connection-closed"
            summary["status"] = "released"
            summary["releaseNote"] = Self.releaseNote
        case .simulator(let uuid):
            do {
                try switchOff(uuid)
                summary["release"] = "switched-off"
                summary["status"] = "released"
            } catch {
                summary["release"] = "not-switched-off"
                summary["status"] = "not-released"
                summary["error"] = CommandFailure.classify(error).fields.compactMapValues { $0 }
                summary["releaseNote"] = "The simulator's hardware keyboard may still be on: run settings --hardware-keyboard off --simulator <UUID>."
            }
        }
        ended = summary
        return summary
    }
}
