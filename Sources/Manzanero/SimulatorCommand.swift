import AppleDeviceBridge
import Foundation

/// Simulator input and accessibility in process: argument validation, dry-run
/// plans and routing. Execution lives in `DirectSimulator*`, and the
/// connections in `AppleSimulatorBridge.m`. The operands, coordinate space,
/// receipts and error categories are those of the physical commands.
struct SimulatorInput: Sendable, Equatable {
    let device: String
    let operation: String
    let operands: [String]

    static let selectorActions = DirectAccessibilityAction.operations
    static let accessibilityOperations = ["tree", HitTest.operation, AccessibilityBack.operation, WindowControl.operation] + selectorActions
        + DirectAccessibilitySetValue.operations + AccessibilityWait.operations
    /// Indigo digitizer schedules: one contact, or two for pinch and a
    /// two-path multi-drag (pointOne and pointTwo), as on physical devices.
    static let touchOperations = ["tap", "long-press", "swipe", "drag", "pinch", "multi-drag"]
    /// Universal HID complete-state reports: multi-tap, gesture, and
    /// multi-drag with three to five paths (`DirectPhysicalGesture.handles`).
    static let gestureOperations = ["multi-tap", "gesture"]
    static let inputOperations = touchOperations + gestureOperations + ["button", "key", "type"] + familyOperations
    /// Apple TV, Apple Watch and iPhone Duo controls (docs/guides/apple-watch.md).
    static let familyOperations = ["remote", "crown"] + SimulatorHinge.operations
    static let operations = accessibilityOperations + inputOperations + stateOperations
    /// Simulator states that stay until changed back (`settings --hardware-keyboard`).
    static let stateOperations = [SimulatorHardwareKeyboard.operation]
    /// Operations that exist for physical devices but not yet for simulators.
    static let unimplemented = ["paste", "wake"]

    /// Whether the input travels as Universal HID reports rather than Indigo
    /// digitizer events; the same rule as physical routing.
    var usesUniversalHID: Bool { DirectPhysicalGesture.handles(coreDeviceInput) }
    /// The physical consumer-page usages; volume shows the system HUD on a simulator.
    static let buttons: [String: UInt64] = ["home": 64, "lock": 48, "volume-up": 233, "volume-down": 234]

    /// Same rule as physical: trees and waits only read, take no lease and are
    /// not paused by a pending handoff.
    static let observations = ["tree", HitTest.operation] + AccessibilityWait.operations + [SimulatorHinge.angleOperation]

    var isObservation: Bool { Self.observations.contains(operation) }
    var coreDeviceInput: CoreDeviceInput { CoreDeviceInput(device: device, operation: operation, operands: operands) }

    /// One simulator input or accessibility operation with its operands
    /// checked, before any simulator lookup. Paste and wake are refused, and
    /// an operation the simulator route lacks is unsupported.
    init(device: String, operation: String, operands: [String]) throws {
        if operation == "paste" {
            // simctl pbcopy did not reach the pasteboard the simulator pastes
            // from (docs/guides/simulator-input.md), so Command+V could insert text
            // the caller never supplied.
            throw CommandFailure.unsupported("Simulator paste is refused: simctl pbcopy did not change the simulator's pasteboard in testing, so a paste could insert other text. For Unicode text use set-value with --id or --label, which replaces a named element's value without the clipboard. No input sent.")
        }
        if Self.unimplemented.contains(operation) {
            throw CommandFailure.unsupported("Simulator \(operation) is not implemented yet; simulator input covers touch with one to five contacts, gesture sequences, button, key and type. Wake remains physical-only. No input sent.")
        }
        guard Self.operations.contains(operation) else {
            throw CommandFailure.unsupported("Unsupported simulator operation: \(operation).")
        }
        let device = try SimulatorDevice.requireUUID(device, operation: operation)
        var operands = operands
        let probe = CoreDeviceInput(device: device, operation: operation, operands: operands)
        switch operation {
        case "tree":
            let tree = try TreeBound.parse(operands, subject: "Simulator")
            if try TreeBound.frontOf(operands) == nil { operands = TreeBound.operands(pid: tree.pid, maxNodes: tree.maxNodes) }
        case HitTest.operation:
            _ = try HitTest(operands)
        case AccessibilityBack.operation:
            _ = try AccessibilityBack(operands)
        case WindowControl.operation:
            _ = try WindowControl(operands)
        case let value where Self.selectorActions.contains(value):
            _ = try DirectAccessibilityAction(probe)
        case let value where DirectAccessibilitySetValue.operations.contains(value):
            _ = try DirectAccessibilitySetValue(probe)
        case let value where AccessibilityWait.operations.contains(value):
            _ = try AccessibilityWait(probe)
        case "long-press":
            guard operands.count == 3, let x = Double(operands[0]), let y = Double(operands[1]),
                  let seconds = Double(operands[2]), x.isFinite, y.isFinite, seconds.isFinite,
                  (0...1).contains(x), (0...1).contains(y), (0.1...10).contains(seconds) else {
                throw CommandFailure.usage("Simulator long-press requires normalized x/y in 0...1 and duration 0.1...10 seconds.")
            }
            operands = [x, y, seconds].map { String($0) }
        case "tap", "swipe", "drag":
            try PhysicalInputOperands.validate(operation, operands, subject: "Simulator")
        case "key":
            try PhysicalInputOperands.validate(operation, operands, subject: "Simulator")
            operands = try DirectPhysicalKeyboard.Combination(operands, subject: "Simulator").operands
        case "pinch", "multi-drag", "multi-tap":
            try PhysicalInputOperands.validate(operation, operands, subject: "Simulator")
            if DirectPhysicalGesture.handles(probe) {
                _ = try DirectPhysicalGesture.sequence(for: probe)
            } else {
                // Overlapping or crossing paths are refused here, before any lookup.
                _ = try DirectPhysicalTouch.plan(probe, display: DirectTouchDisplay(portraitPoints: 1, height: 1, scale: 1))
            }
        case "gesture":
            guard operands.count == 1 || operands.count == 3 else { throw CommandFailure.usage("Simulator gesture requires one JSON sequence argument.") }
            let sequence = try NativeGestureSequence(json: operands[0])
            try TouchEdge.parseGesture(operands)?.checkGesture(sequence)
        case "button":
            guard operands.count == 1, Self.buttons[operands[0]] != nil || DigitalCrown.watchButtons[operands[0]] != nil else {
                throw CommandFailure.usage("Supported simulator buttons: home, lock, volume-up, volume-down, and side and action on an Apple Watch; no input sent.")
            }
        case "remote":
            _ = try AppleTVRemote.parse(operands)
        case "crown":
            guard (1...2).contains(operands.count) else { throw CommandFailure.usage(DigitalCrown.usage) }
            let units = try DigitalCrown.units(operands[0])
            operands = [String(units), String(try DigitalCrown.events(operands.count == 2 ? operands[1] : nil, units: units))]
        case "fold", "unfold":
            guard operands.isEmpty else { throw CommandFailure.usage("\(operation) takes no operands; no input sent.") }
        case "hinge":
            guard operands.count == 1 else { throw CommandFailure.usage(SimulatorHinge.usage) }
            operands = [String(try SimulatorHinge.degrees(operands[0]))]
        case SimulatorHinge.angleOperation:
            guard operands.isEmpty else { throw CommandFailure.usage(SimulatorHinge.usage) }
        case SimulatorHardwareKeyboard.operation:
            operands = try SimulatorHardwareKeyboard.validated(operands)
        case "type":
            operands = try DirectPhysicalTyping.operands(operands, subject: "Simulator")
        default:
            throw CommandFailure.unsupported("Unsupported simulator operation: \(operation).")
        }
        self.device = device
        self.operation = operation
        self.operands = operands
    }

    /// The dry-run plan: what would run, without looking the simulator up.
    func plan() throws -> [String: Any] {
        var plan: [String: Any] = ["platform": "simulator", "device": device, "operation": operation, "liveVerified": false,
                                   "bootRequirement": "Refused unless CoreSimulator reports the simulator Booted; never booted implicitly."]
        let route = "In-process CoreSimulator: archived AXPTranslatorRequest objects through -[SimDevice sendAccessibilityRequestAsync:], one request at a time, no subscription."
        if operation == "tree" {
            plan["backend"] = AccessibilityPlatform.simulator.backend
            let tree = try TreeBound.parse(operands, subject: "Simulator")
            plan["pid"] = tree.pid.map { Int($0) as Any } ?? NSNull()
            plan["maxNodes"] = tree.maxNodes.map { $0 as Any } ?? NSNull()
            plan["deviceLease"] = "not taken (observation)"
            plan["execution"] = "\(route) Omitted PID selects and rechecks the foreground application: the frontmost application (request type 4), or the element under the screen centre (client type 2) when the simulator reports none; application, snapshot and application identity recheck as on physical devices. On an Apple TV simulator one more read-only request (attribute 19, the application's focused element) marks that node focused. No helper or fallback."
                + (tree.pid == nil ? "" : " With a PID: no selection or recheck; the simulator's screen is read once and only reported as display (displayUnavailable says why when that read fails).")
        } else if operation == HitTest.operation {
            plan.merge(HitTest.plan(try HitTest(operands), backend: AccessibilityPlatform.simulator.backend)) { $1 }
            plan["execution"] = "\(route) \(HitTest.execution) The foreground application is the frontmost one (request type 4), else the screen-centre process."
        } else if operation == AccessibilityBack.operation {
            plan.merge(AccessibilityBack.plan(try AccessibilityBack(operands), backend: AccessibilityPlatform.simulator.backend)) { $1 }
            plan["deviceLease"] = "simulator UUID"
            plan["execution"] = "\(route) \(AccessibilityBack.execution)"
        } else if operation == WindowControl.operation {
            let window = try WindowControl(operands)
            plan.merge(WindowControl.plan(window, backend: AccessibilityPlatform.simulator.backend)) { $1 }
            plan["deviceLease"] = "simulator UUID"
            plan["execution"] = "\(route) \(window.button.menuPlace == nil ? WindowControl.execution : WindowControl.tileExecution)"
        } else if Self.selectorActions.contains(operation) {
            let action = try DirectAccessibilityAction(coreDeviceInput)
            plan["backend"] = AccessibilityPlatform.simulator.backend
            plan["operation"] = action.operation
            plan["selector"] = action.selector.json
            plan["pid"] = action.pid.map { Int($0) as Any } ?? NSNull()
            plan["deviceLease"] = "simulator UUID"
            if action.locatesForTap {
                plan["step"] = "locate-for-tap"
                plan["sent"] = false
                plan["execution"] = "\(route) \(DirectAccessibilityAction.locatePlan)"
                return plan
            }
            if action.locatesForGesture {
                plan["step"] = "locate-for-gesture"
                plan["sent"] = false
                plan["execution"] = "\(route) \(DirectAccessibilityAction.gestureLocatePlan)"
                return plan
            }
            plan["execution"] = "\(route) Foreground selection (frontmost application, else the screen-centre process), two unique snapshots and live state/frame guards before one action, as on physical devices. Press checks an exact hit (client type 2) at the target centre; scroll follows with fresh visibility/frame/hit and selection checks. No fallback or replay."
        } else if DirectAccessibilitySetValue.operations.contains(operation) {
            let action = try DirectAccessibilitySetValue(coreDeviceInput)
            plan["backend"] = AccessibilityPlatform.simulator.backend
            plan["operation"] = action.operation
            plan["selector"] = action.guards.selector.json
            plan["pid"] = action.guards.pid.map { Int($0) as Any } ?? NSNull()
            plan["requestedUTF8Bytes"] = action.value.utf8.count
            plan["deviceLease"] = "simulator UUID"
            plan["execution"] = "\(route) Foreground selection, two unique snapshots, live state/frame guards and an exact centre hit as for press; then a settable query (request type 3, attribute 53) that must answer true, one set-value request (type 8, attribute 53) replacing the element's whole value, and one read-back of the value. No keyboard, clipboard, fallback or replay."
        } else if AccessibilityWait.operations.contains(operation) {
            let wait = try AccessibilityWait(coreDeviceInput)
            plan.merge(wait.plan(identityArguments: [])) { _, shared in shared }
            plan.removeValue(forKey: "identityArguments")
            plan["backend"] = AccessibilityPlatform.simulator.backend
            plan["execution"] = "\(route) Omitted PID re-selects the foreground application (frontmost, else the screen-centre process) on every poll; an explicit PID is observed even in the background. Each poll reads application identity and one bounded snapshot, evaluates the exact selector, and rechecks the selection before reporting a met condition. No input, fallback or reconnection."
        } else if usesUniversalHID {
            let sequence = try DirectPhysicalGesture.sequence(for: coreDeviceInput)
            plan["backend"] = DirectSimulatorInput.backend
            plan["operands"] = operands
            plan["deviceLease"] = "simulator UUID"
            plan["frameCount"] = sequence.times.count
            plan["contactSlots"] = sequence.contactCount
            plan["durationMilliseconds"] = sequence.times.last ?? 0
            plan["coordinateSpace"] = "normalized-current-interface"
            plan["execution"] = "Read the simulator's display information (dtdeviceinfod) twice: awake primary display, orientation, unique identifier (on an unfolded iPhone Duo, the one awake integrated display instead). Then in-process host XPC to the simulator's dtuhidd Universal HID service (com.apple.coredevice.feature.remote.universalhidservice): readiness barrier, connectedServices must list exactly one touchscreen for that display, the physical complete-state report schedule, all-up report on stop, completion barrier and a short drain before disconnect. No helper executable or automatic replay."
            if operation == "gesture", let edge = try TouchEdge.parseGesture(operands) {
                plan["fromEdge"] = edge.rawValue
                plan["execution"] = (plan["execution"] as? String ?? "") + " With \(TouchEdge.option), every report carries contact 0's swipe flags for the native edge the first frame lies on, locked and the direction away from it, as Device Hub's digitizer filter writes them for an edge touch."
            }
        } else if Self.touchOperations.contains(operation) {
            let samples = try DirectPhysicalTouch.plan(coreDeviceInput, display: DirectTouchDisplay(portraitPoints: 1, height: 1, scale: 1))
            plan["backend"] = DirectSimulatorInput.backend
            plan["operands"] = operands
            plan["deviceLease"] = "simulator UUID"
            plan["sampleCount"] = samples.count
            plan["contactCount"] = samples.first?.second == nil ? 1 : 2
            plan["coordinateSpace"] = "normalized-current-interface"
            plan["awakeCheck"] = SimulatorLockState.plan
            plan["execution"] = "Read the simulator's display information (dtdeviceinfod) twice around planning: awake primary display and its orientation, which rotates the coordinates into the portrait-native digitizer as on a phone. Then in-process host XPC to the simulator's dtuhidd (com.apple.coredevice.feature.remote.hid.digitizer): readiness barrier, the physical Indigo digitizer schedule\(samples.first?.second == nil ? "" : " with both contacts in each event (pointOne, pointTwo)"), release on stop, completion barrier and a short drain before disconnect. When the interface is on another display than the primary one (an unfolded iPhone Duo's LCD-1, which Indigo digitizer events do not reach), the same samples go as Universal HID complete-state reports to that display's touchscreen instead. No helper executable or automatic replay."
            if let edge = try TouchEdge.parse(operands) {
                plan["fromEdge"] = edge.rawValue
                plan["execution"] = "Read the simulator's display information (dtdeviceinfod) twice around planning: awake primary display and its orientation, which rotates the coordinates into the portrait-native digitizer as on a phone. When the interface is on another display than the primary one (an unfolded iPhone Duo's LCD-1), the samples go as Universal HID complete-state reports to that display's touchscreen, each carrying contact 0's swipe flags for the native edge the first sample lies on (locked and the direction away from it), as Device Hub's digitizer filter writes them. Otherwise in-process host XPC to the simulator's dtuhidd (com.apple.coredevice.feature.remote.hid.digitizer): readiness barrier, the physical Indigo digitizer schedule with every event's edge field set to the native edge the first sample lies on (CoreDevice's DigitizerEdge: top 1, left 2, bottom 3, right 4), release on stop, completion barrier and a short drain before disconnect. No helper executable or automatic replay."
            }
        } else if SimulatorHinge.operations.contains(operation) {
            plan.merge(SimulatorHinge.plan(self)) { $1 }
        } else if operation == SimulatorHardwareKeyboard.operation {
            plan.merge(SimulatorHardwareKeyboard.plan(self)) { $1 }
        } else if Self.inputOperations.contains(operation) {
            plan["backend"] = DirectSimulatorInput.backend
            plan["operands"] = operands
            plan["deviceLease"] = "simulator UUID"
            let service: String
            switch operation {
            case "crown":
                plan.merge(DigitalCrown.describe(Int(operands[0]) ?? 0, events: Int(operands[1]))) { $1 }
                plan["family"] = "Refused unless CoreSimulator reports the Apple Watch product family."
                service = "com.apple.coredevice.feature.remote.hid.scroll"
            case "remote":
                let (_, route, hold) = try AppleTVRemote.parse(operands)
                plan.merge(AppleTVRemote.describe(route)) { $1 }
                plan["family"] = "Refused unless CoreSimulator reports the Apple TV product family."
                if case .path = route {} else { plan["holdMilliseconds"] = hold / 1000 }
                service = AppleTVRemote.describe(route)["service"] as! String
            case "button":
                service = "com.apple.coredevice.feature.remote.hid.button"
                plan["usage"] = Self.buttons[operands[0]] ?? DigitalCrown.watchButtons[operands[0]]?.usage
                plan["usagePage"] = DigitalCrown.watchButtons[operands[0]]?.page ?? 12
                plan["holdMilliseconds"] = operands[0] == "lock" ? 400 : 80
            case "key":
                service = "com.apple.coredevice.feature.remote.hid.keyboard"
                plan.merge(try DirectPhysicalKeyboard.Combination(operands, subject: "Simulator").fields) { $1 }
            default:
                service = "com.apple.coredevice.feature.remote.hid.keyboard"
                let (text, layout) = try DirectPhysicalTyping.request(operands, subject: "Simulator")
                plan.merge(DirectPhysicalTyping.fields(text, layout: layout, samples: try layout.samples(text))) { _, new in new }
                plan["deviceLayoutCheck"] = DeviceKeyboardLayout.simulatorPlan(layout)
            }
            plan["execution"] = "In-process host XPC to the simulator's dtuhidd (\(service)): readiness barrier, the physical Indigo \(service.hasSuffix(".button") ? "button press" : service.hasSuffix(".scroll") ? "scroll events" : service.hasSuffix("universalhidservice") ? "touch reports to a touch-pad service created for this call" : "keyboard schedule") with release on stop, completion barrier and a short drain before disconnect. No clipboard, helper executable or automatic replay."
            if operation == "remote", case .path = try AppleTVRemote.parse(operands).route {
                plan["execution"] = "In-process host XPC to the simulator's dtuhidd: " + RemoteTouchPath.execution
            }
        }
        return plan
    }
}

/// The simulator connections, injectable for tests. Production values call
/// the bridge; every closure runs on the command service's own thread.
struct SimulatorEnvironment: Sendable {
    var lookup: @Sendable (String) throws -> SimulatorDeviceInfo
    /// Opens an accessibility session whose whole life is bounded by the duration.
    var accessibility: @Sendable (String, Duration) throws -> any AccessibilityExchange
    /// Sends one single-contact schedule; throws `CommandFailure.inputDispatch` failures.
    var touch: @Sendable (String, [ADCTouchSample]) throws -> Void = DirectSimulatorInput.touch
    /// Sends one single-contact schedule whose events carry a digitizer edge (`--from-edge`).
    var edgeTouch: @Sendable (String, [ADCTouchSample], UInt64) throws -> Void = DirectSimulatorInput.edgeTouch
    /// Sends one two-contact digitizer schedule (pinch, two-path multi-drag).
    var twoContactTouch: @Sendable (String, [ADCTouchSample], [ADCTouchPoint]) throws -> Void = DirectSimulatorInput.twoContactTouch
    /// Universal HID complete-state reports for the primary display's
    /// touchscreen: device, display unique identifier, nanosecond offsets and
    /// 58-byte reports. Returns the touchscreen's service identifier.
    var digitizerReports: @Sendable (String, String, [UInt64], [UInt8]) throws -> UInt64 = DirectSimulatorInput.digitizerReports
    /// The Apple TV remote's touch surface: report times and 58-byte reports.
    var remoteTouch: @Sendable (String, [UInt64], [UInt8]) throws -> Void = DirectSimulatorInput.remoteTouch
    /// The simulator's display information as devicectl-shaped JSON.
    var displayInfo: @Sendable (String) throws -> Data = DirectSimulatorInput.displayInfo
    /// The Universal HID service's touchscreen listing (`connectedServices`)
    /// as a JSON array of descriptors, read-only.
    var hidServices: @Sendable (String) throws -> Data = DirectSimulatorInput.hidServices
    /// The simulator's readable runtime (`iOS 26.5`) from simctl's list,
    /// read only when its display information names no display identifier.
    var runtime: @Sendable (String) throws -> String? = { try SimulatorListing.runtime(of: $0) }
    /// What `notifyutil -g com.apple.springboard.lockstate` prints inside the
    /// simulator, read for touch only when its display information gives no
    /// awake state (`SimulatorLockState`).
    var lockState: @Sendable (String) throws -> Data = { uuid in
        try ToolRunner().run(SimulatorLockState.arguments(uuid), timeout: 10)
    }
    /// A complete keyboard schedule (`type`).
    var keyboard: @Sendable (String, [ADCKeyboardSample]) throws -> Void = DirectSimulatorInput.keyboard
    /// The simulator's `com.apple.keyboard.preferences` as an XML plist, read
    /// before typing to compare its hardware layout with the requested one.
    var keyboardPreferences: @Sendable (String) throws -> Data = { uuid in
        try ToolRunner().run(DeviceKeyboardLayout.simulatorRead(uuid), timeout: 15)
    }
    /// One named key (`key`).
    var key: @Sendable (String, UInt64) throws -> Void = DirectSimulatorInput.key
    /// One button press: usage and hold in microseconds.
    var button: @Sendable (String, UInt64, UInt32) throws -> Void = DirectSimulatorInput.button
    /// One Apple TV remote or Apple Watch button: usage page, usage and hold in microseconds.
    var remoteButton: @Sendable (String, UInt64, UInt64, UInt32) throws -> Void = DirectSimulatorInput.remoteButton
    /// Digital Crown steps: per-event deltas and the interval in nanoseconds.
    var crown: @Sendable (String, [Double], UInt64) throws -> Void = DigitalCrown.rotate
    /// The iPhone Duo hinge: one angle in degrees, 0...180.
    var hinge: @Sendable (String, Double) throws -> Void = SimulatorHinge.set
    /// One hinge-angle sample as JSON (read-only).
    var hingeAngle: @Sendable (String) throws -> Data = SimulatorHinge.readAngle
    /// Whether the simulator counts a hardware keyboard as attached.
    var hardwareKeyboard: @Sendable (String, Bool) throws -> Void = SimulatorHardwareKeyboard.set
    /// Waits between display reads (fold and unfold); cancellation ends it.
    /// It blocks the command service's own thread, as timed input does, so no
    /// other command of this service runs between the event and the check.
    var pause: @Sendable (Duration) throws -> Void = SimulatorHinge.sleep
    /// The clock that bounds those waits.
    var now: @Sendable () -> ContinuousClock.Instant = { .now }

    static let live = SimulatorEnvironment(
        lookup: { try SimulatorDevice.lookup($0) },
        accessibility: { uuid, lifetime in
            try SimulatorAccessibilitySession.bridge(device: uuid, developerDirectory: SimulatorDevice.developerDirectory(), lifetime: lifetime)
        })
}

/// SpringBoard's Home Screen on a foldable simulator (iPhone Duo) lists the
/// icons of one display only (docs/guides/iphone-duo.md#the-inner-display-unfolded).
enum FoldableHomeScreen {
    static let sentence = "On a foldable simulator SpringBoard's Home Screen lists the icons of one display only, "
        + "so an icon on the other display cannot be found by label (an icon listed for the display that is off reads not visible); "
        + "open an app with launch instead."

    /// Whether the simulator has a foldable's two integrated displays.
    static func isFoldable(_ device: String, _ environment: SimulatorEnvironment) -> Bool {
        (try? SimulatorDisplays.read(device, environment: environment)).flatMap(SimulatorDisplays.foldable) != nil
    }

    /// A tree's note, and a wait that timed out on an element not visible,
    /// with the sentence added.
    static func annotate(_ bytes: Data, operation: String) throws -> Data {
        guard var root = try JSONSerialization.jsonObject(with: bytes) as? [String: Any] else {
            throw CommandFailure(.internal, "Invalid internal simulator AX result.", inputSent: .unknown)
        }
        func adding(to text: String?) -> String { text.map { $0 + " " + sentence } ?? sentence }
        if operation == "tree" {
            root["note"] = adding(to: root["note"] as? String)
        } else if root["status"] as? String == "timed-out", (root["observation"] as? [String: Any])?["reason"] as? String == "not-visible" {
            root["timeoutDetail"] = adding(to: root["timeoutDetail"] as? String)
        } else {
            return bytes
        }
        return try ReceiptSeconds.data(root)
    }
}

enum DirectSimulatorAccessibility {
    /// Trees, selector actions and waits over CoreSimulator. Same guards,
    /// selectors, waits and JSON shape as physical; see `AccessibilityPlatform.simulator`.
    static func execute(_ input: SimulatorInput, info: SimulatorDeviceInfo, environment: SimulatorEnvironment,
                        isolation: isolated (any Actor)? = #isolation) async throws -> Data {
        try Task.checkCancellation()
        // The current interface: frames, hit points and the centre are in
        // interface points, which a rotation swaps (docs/guides/simulator-input.md).
        let mapping = SimulatorHitMapping()
        let display = {
            try Task.checkCancellation()
            let booted = try SimulatorDevice.requireBooted(input.device, operation: input.operation, lookup: environment.lookup)
            let current = try SimulatorDisplay.read(input.device, environment: environment)
            mapping.update(current, booted)
            return current.accessibility(booted)
        }
        let action = SimulatorInput.selectorActions.contains(input.operation) ? try DirectAccessibilityAction(input.coreDeviceInput) : nil
        let setValue = DirectAccessibilitySetValue.operations.contains(input.operation) ? try DirectAccessibilitySetValue(input.coreDeviceInput) : nil
        let wait = AccessibilityWait.operations.contains(input.operation) ? try AccessibilityWait(input.coreDeviceInput) : nil
        let hit = input.operation == HitTest.operation ? try HitTest(input.operands) : nil
        let back = input.operation == AccessibilityBack.operation ? try AccessibilityBack(input.operands) : nil
        let windowControl = input.operation == WindowControl.operation ? try WindowControl(input.operands) : nil
        // An Apple TV has no pointer: refused before a session is opened.
        if hit != nil, info.isAppleTV { throw CommandFailure.usage(HitTest.focusRefusal) }
        if back != nil, info.isAppleTV { throw CommandFailure.usage(AccessibilityBack.focusRefusal) }
        if windowControl != nil, info.isAppleTV { throw CommandFailure.usage(WindowControl.focusRefusal) }
        let session: any AccessibilityExchange
        // The same limits as the physical session: a wait's or a search's own
        // allowance. Without the search's, a simulator search stopped at the
        // standard 30 s whatever its steps.
        let lifetime = (wait?.sessionLimits ?? action?.sessionLimits ?? .standard).lifetime
        do { session = try environment.accessibility(input.device, lifetime) }
        catch let failure as CommandFailure { throw failure.noInputSent() }
        (session as? SimulatorAccessibilitySession)?.hitMapping = mapping
        // Applications in windows smaller than the screen are placed on an
        // iPad simulator from SpringBoard's card, and by hit tests when the
        // card does not give the place
        // (`SimulatorAccessibilitySession.placingWindow`). An iPhone
        // simulator measures them by hits alone, as a device does: an iPhone
        // Duo's split view panes, where the card route is refused (error 8,
        // 2026-12-03). An application that fills the display is read as
        // before on all of them. MANZANERO_WINDOW_PLACE=hits measures by
        // hits on any simulator.
        let byHits = ProcessInfo.processInfo.environment["MANZANERO_WINDOW_PLACE"] == "hits"
        (session as? SimulatorAccessibilitySession)?.readsWindowPlaces = info.family == "iPad" || info.family == "iPhone" || byHits
        (session as? SimulatorAccessibilitySession)?.readsCards = info.family == "iPad"
        // With --pid a wait reads no display (a tree reads it first, for its
        // `display` field), so the session reads it itself before placing a
        // window when nothing has.
        (session as? SimulatorAccessibilitySession)?.readsDisplay = { _ = try display() }
        // A bounded tree may be a part and says so; a whole read (an internal
        // tree without a bound) and every lookup refuse a cut snapshot.
        let bound = action == nil && setValue == nil && wait == nil && hit == nil && back == nil && windowControl == nil
            ? try TreeBound.parse(input.operands, subject: "Simulator") : nil
        (session as? SimulatorAccessibilitySession)?.returnsCutSnapshots = bound?.maxNodes != nil
        let bytes: Data
        // On a foldable simulator's Home Screen, a refusal as not visible
        // says that SpringBoard lists one display's icons.
        let homeScreen = { (session as? SimulatorAccessibilitySession)?.readHomeScreen == true && FoldableHomeScreen.isFoldable(input.device, environment) }
        do {
        if let setValue {
            guard let setter = session as? any AccessibilityValueSetting else {
                session.close()
                throw CommandFailure(.internal, "The simulator accessibility session cannot set values; nothing was sent.", inputSent: .none)
            }
            bytes = try setValue.execute(session: setter, display: display)
            if Task.isCancelled {
                FileHandle.standardError.write(Data("Simulator AX set-value completed, but cancellation withheld its receipt. Inspect before retrying. No automatic replay.\n".utf8))
            }
            try Task.checkCancellation()
        } else if let action {
            // The action classifies its own failures by submission state.
            bytes = try action.execute(session: session, display: display)
            if Task.isCancelled {
                FileHandle.standardError.write(Data("Simulator AX action completed, but cancellation withheld its receipt. Inspect before retrying. No automatic replay.\n".utf8))
            }
            try Task.checkCancellation()
        } else if let wait {
            bytes = try await wait.execute(device: input.device, resolved: info.uuid, session: session, display: display, clock: ContinuousClock())
        } else if let hit {
            bytes = try hit.execute(device: input.device, resolved: info.uuid, session: session, display: display)
        } else if let back {
            bytes = try back.execute(device: input.device, resolved: info.uuid, session: session, display: display)
            try Task.checkCancellation()
        } else if let windowControl {
            bytes = try windowControl.execute(device: input.device, resolved: info.uuid, session: session, display: display)
            try Task.checkCancellation()
        } else {
            guard let tree = bound else { throw CommandFailure(.internal, "Simulator tree without a parsed bound.", inputSent: .none) }
            bytes = try DirectPhysicalAccessibility.capture(device: input.device, resolved: info.uuid, pid: tree.pid, maxNodes: tree.maxNodes,
                                                            session: session, display: display, readFocus: info.isAppleTV,
                                                            frontOf: TreeBound.frontOf(input.operands))
        }
        } catch let failure as CommandFailure where failure.description.contains("not visible") && homeScreen() {
            throw failure.adding(FoldableHomeScreen.sentence)
        }
        let screen = (try? SimulatorDisplay.read(input.device, environment: environment))?.screenJSON(info)
        let simulatorSession = session as? SimulatorAccessibilitySession
        var annotated = try annotate(bytes, info: info, screen: screen, selections: simulatorSession?.selections ?? [],
                                     shallowPIDs: simulatorSession?.shallowPIDs ?? [], shallowWait: simulatorSession?.shallowWait ?? .zero,
                                     truncatedRecords: simulatorSession?.truncatedRecords ?? 0, windows: simulatorSession?.windowsJSON ?? [:],
                                     liveVisibilityPIDs: simulatorSession?.liveVisibilityPIDs ?? [],
                                     liveVisibilityReads: simulatorSession?.liveVisibilityReads ?? 0,
                                     liveVisibilityMatchesOnly: simulatorSession?.deferredVisibility ?? false)
        if homeScreen() { annotated = try FoldableHomeScreen.annotate(annotated, operation: input.operation) }
        let frontCheck = try TreeBound.frontOf(input.operands) != nil
        return input.operation == "tree" && info.isAppleTV && !frontCheck ? try annotateFocus(annotated) : annotated
    }

    /// `focus` on an Apple TV tree: the snapshot node marked `focused`, or
    /// null when the focused element is not among the snapshot's nodes.
    static func annotateFocus(_ bytes: Data) throws -> Data {
        guard var root = try JSONSerialization.jsonObject(with: bytes) as? [String: Any] else {
            throw CommandFailure(.internal, "Invalid internal simulator AX result.", inputSent: .unknown)
        }
        let focused = (root["nodes"] as? [[String: Any]] ?? []).first { $0["focused"] as? Bool == true }
        root["focus"] = ["read": true, "attribute": AccessibilityRequest.focusedElementAttribute,
                         "nodeId": focused?["id"] ?? NSNull(), "label": focused?["label"] ?? NSNull(), "identifier": focused?["identifier"] ?? NSNull()]
        return try ReceiptSeconds.data(root)
    }

    static func annotate(_ bytes: Data, info: SimulatorDeviceInfo, screen: [String: Any]? = nil, selections: [String] = [],
                         shallowPIDs: Set<Int32> = [], shallowWait: Duration = .zero, truncatedRecords: Int = 0,
                         windows: [String: Any] = [:], liveVisibilityPIDs: Set<Int32> = [], liveVisibilityReads: Int = 0,
                         liveVisibilityMatchesOnly: Bool = false) throws -> Data {
        guard var root = try JSONSerialization.jsonObject(with: bytes) as? [String: Any] else {
            throw CommandFailure(.internal, "Invalid internal simulator AX result.", inputSent: .unknown)
        }
        root["platform"] = "simulator"
        root["transport"] = "coresimulator"
        root["screen"] = screen ?? info.screenJSON
        // A process whose full-depth snapshot came back empty was read at a
        // shallower depth: deeper elements are missing, not absent.
        if !shallowPIDs.isEmpty {
            root["shallowSnapshot"] = ["maxDepth": SimulatorAccessibilitySession.shallowDepth, "pids": shallowPIDs.sorted().map(Int.init),
                                       "truncatedRecords": truncatedRecords,
                                       "waitedMilliseconds": shallowWait.components.seconds * 1000 + shallowWait.components.attoseconds / 1_000_000_000_000_000,
                                       "reason": "The full-depth snapshot (\(AccessibilityRequest.snapshotDepth)) came back empty, as SpringBoard's Home Screen does; elements deeper than \(SimulatorAccessibilitySession.shallowDepth) levels are not listed."]
        }
        // A process whose snapshot answered only without the visibility
        // attribute: the tree is whole, and each `visible` is a live read.
        if !liveVisibilityPIDs.isEmpty {
            root["liveVisibility"] = ["pids": liveVisibilityPIDs.sorted().map(Int.init), "reads": liveVisibilityReads,
                                      "waitedMilliseconds": shallowWait.components.seconds * 1000 + shallowWait.components.attoseconds / 1_000_000_000_000_000,
                                      "matchesOnly": liveVisibilityMatchesOnly,
                                      "reason": liveVisibilityMatchesOnly
                                        ? "The snapshot came back empty with the visibility attribute, in this command or an earlier one, and whole without it, so the live visibility attribute was read one element at a time, for the elements the selector matched only: no other element's visibility is used by this command."
                                        : "The snapshot came back empty with the visibility attribute, in this command or an earlier one, and whole without it, so each element's visible is its live visibility attribute, read one element at a time. The tree is whole; reading it takes longer."]
        }
        // Applications found in a window smaller than the screen, by PID:
        // where the window is, or why its place was not read.
        if !windows.isEmpty { root["applicationWindows"] = windows }
        // How many foreground selections and rechecks used the frontmost
        // request (type 4) and how many the centre hit, when it reported none.
        if !selections.isEmpty {
            root["foregroundSelection"] = ["frontmost": selections.filter { $0 == "frontmost" }.count,
                                           "centre-hit": selections.filter { $0 == "centre-hit" }.count]
        }
        return try ReceiptSeconds.data(root)
    }
}
