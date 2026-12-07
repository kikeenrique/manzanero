import Foundation

/// Native physical input and AX: argument validation, CoreDevice identity
/// resolution and the Apple clipboard plan. Execution lives in `DirectPhysical*`.
struct CoreDeviceInput: Sendable, Equatable {
    let device: String
    let operation: String
    let operands: [String]

    /// The operations that run in process on a physical device.
    static let operations = ["button", "key", "remote", "type", "paste", "gesture", "multi-tap", "tree", HitTest.operation, "crown", DirectPhysicalWake.operation,
                             AccessibilityBack.operation, WindowControl.operation]
                             + DirectAccessibilityAction.operations + DirectAccessibilitySetValue.operations
                             + AccessibilityWait.operations + DirectPhysicalTouch.operations

    /// One native physical operation with its operands checked, before any
    /// device query. Long-press operands are normalized to their numbers.
    static func validated(device: String, operation: String, operands: [String]) throws -> Self {
        guard operations.contains(operation) else {
            throw CommandFailure.unsupported("Unsupported native physical operation: \(operation).")
        }
        var operands = operands
        guard !device.isEmpty, !device.hasPrefix("-") else {
            throw CommandFailure.usage("Invalid native physical input target or operands.")
        }
        if DirectAccessibilityAction.operations.contains(operation) {
            _ = try DirectAccessibilityAction(Self(device: device, operation: operation, operands: operands))
        } else if DirectAccessibilitySetValue.operations.contains(operation) {
            _ = try DirectAccessibilitySetValue(Self(device: device, operation: operation, operands: operands))
        } else if AccessibilityWait.operations.contains(operation) {
            _ = try AccessibilityWait(Self(device: device, operation: operation, operands: operands))
        } else if operation == DirectPhysicalWake.operation {
            try DirectPhysicalWake.validate(operands)
        } else if operation == "remote" {
            try AppleTVRemote.validatePhysical(operands)
        } else if operation == "crown" {
            guard (1...2).contains(operands.count) else { throw CommandFailure.usage(DigitalCrown.usage) }
            _ = try DigitalCrown.events(operands.count == 2 ? operands[1] : nil, units: try DigitalCrown.units(operands[0]))
        } else if operation == HitTest.operation {
            _ = try HitTest(operands)
        } else if operation == AccessibilityBack.operation {
            _ = try AccessibilityBack(operands)
        } else if operation == WindowControl.operation {
            _ = try WindowControl(operands)
        } else if operation == "tree" {
            let tree = try TreeBound.parse(operands, subject: "Direct physical")
            if try TreeBound.frontOf(operands) == nil { operands = TreeBound.operands(pid: tree.pid, maxNodes: tree.maxNodes) }
        } else if operation == "type" {
            let (rest, pid) = try WatchTypingTarget.split(operands)
            operands = try DirectPhysicalTyping.operands(rest, subject: "Physical") + (pid.map { [WatchTypingTarget.option, String($0)] } ?? [])
        } else if operation == "paste" {
            guard operands.count == 1, (1...65536).contains(operands[0].utf8.count), !operands[0].contains("\0") else {
                throw CommandFailure.usage("Native paste requires 1...65536 UTF-8 bytes without NUL. It replaces the device clipboard and pastes at the focused caret/selection.")
            }
        } else if operation == "gesture" {
            if operands.count == 3, operands[1] == TouchEdge.option {
                // A device's gesture goes as Universal HID reports, which carry
                // the edge as contact 0's swipe flags, as a simulator's do.
                guard let edge = try TouchEdge.parseGesture(operands) else { throw CommandFailure.usage("Native gesture requires one JSON sequence argument.") }
                try edge.checkGesture(try NativeGestureSequence(json: operands[0]))
                return Self(device: device, operation: operation, operands: operands)
            }
            guard operands.count == 1 else { throw CommandFailure.usage("Native gesture requires one JSON sequence argument.") }
            _ = try NativeGestureSequence(json: operands[0])
        } else if operation == "long-press" {
            guard operands.count == 3, let x = Double(operands[0]), let y = Double(operands[1]),
                  let seconds = Double(operands[2]), x.isFinite, y.isFinite, seconds.isFinite,
                  (0...1).contains(x), (0...1).contains(y), (0.1...10).contains(seconds) else {
                throw CommandFailure.usage("Native long-press requires normalized x/y in 0...1 and duration 0.1...10 seconds.")
            }
            operands = [x, y, seconds].map { String($0) }
        } else {
            try PhysicalInputOperands.validate(operation, operands)
            // Modifiers in one order, whichever order they were given in.
            if operation == "key" { operands = try DirectPhysicalKeyboard.Combination(operands).operands }
        }
        return Self(device: device, operation: operation, operands: operands)
    }

    func identityPlan() throws -> DeviceCommand {
        var plan = try DeviceCommand.plan(physical: true, device: device, operation: "details")
        plan.arguments.append("--quiet")
        return plan
    }

    static func resolve(_ data: Data, requested: String) throws -> String {
        guard let value = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              (value["info"] as? [String: Any])?["outcome"] as? String == "success",
              let result = value["result"] as? [String: Any], let identifier = result["identifier"] as? String,
              let uuid = UUID(uuidString: identifier) else {
            throw CommandFailure(.deviceNotReady, "CoreDevice details did not identify one successful device UUID.", inputSent: .none)
        }
        if let requestedUUID = UUID(uuidString: requested), requestedUUID != uuid {
            throw CommandFailure(.targetUnresolved, "CoreDevice resolved a different UUID; refusing input.", inputSent: .none)
        }
        if requested.range(of: "^(?:[0-9A-Fa-f]{8}-[0-9A-Fa-f]{16}|[0-9A-Fa-f]{40})$", options: .regularExpression) != nil {
            let hardware = ((result["properties"] as? [String: Any])?["hardware"] as? [String: Any])
            guard let udid = hardware?["udid"] as? String, udid.caseInsensitiveCompare(requested) == .orderedSame else {
                throw CommandFailure(.targetUnresolved, "CoreDevice resolved a different hardware UDID; refusing input.", inputSent: .none)
            }
        }
        return uuid.uuidString
    }

    /// The hardware UDID in fresh CoreDevice details, for the routes that
    /// address a device by it (the tunnel assertion, the media endpoint)
    /// when the caller named the device by its name or CoreDevice UUID.
    static func hardwareUDID(_ details: Data) throws -> String {
        guard let root = try JSONSerialization.jsonObject(with: details) as? [String: Any],
              let properties = (root["result"] as? [String: Any])?["properties"] as? [String: Any],
              let udid = (properties["hardware"] as? [String: Any])?["udid"] as? String,
              udid.range(of: "^(?:[0-9A-Fa-f]{8}-[0-9A-Fa-f]{16}|[0-9A-Fa-f]{40})$", options: .regularExpression) != nil else {
            throw CommandFailure(.deviceNotReady, "CoreDevice details did not give the device's hardware UDID; no connection started.", inputSent: .none)
        }
        return udid
    }

    func clipboardPlan(_ resolved: String) -> DeviceCommand {
        DeviceCommand(arguments: ["devicectl", "device", "pasteboard", "copy", "--device", resolved, "--timeout", "30", "--quiet", "--json-output", "-"], jsonOutput: true)
    }
}
