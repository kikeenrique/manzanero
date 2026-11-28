import AppleDeviceBridge
import Foundation

/// A physical device's lockdown values, read through Apple's MobileDevice
/// framework over the Mac's own `remoted` (`ADCCopyLockdownValue`): the
/// accessibility shim's open sequence and one `AMDeviceCopyValue` per
/// domain. Read-only; no service directory connection of this process is
/// opened (docs/internals/transport.md#the-cost-of-this-route). `battery`
/// reads the battery domain and `storage` the disk-usage domain, one each.
enum LockdownValues {
    static let batteryDomain = "com.apple.mobile.battery"
    static let diskUsageDomain = "com.apple.disk_usage"
    static let route = "mobiledevice-lockdown"

    /// The device connected and started a session but returned no value for
    /// the domain: the domain refused, not the connection.
    struct DomainRefused: Error {
        let domain: String
        let message: String
        /// As a failure of a command that needs the domain.
        var failure: CommandFailure {
            CommandFailure(.unsupportedOperation,
                "\(message) The device does not give this Mac that domain, or not now; nothing was read and no input was sent.", inputSent: .none)
        }
    }

    /// The identifier `remoted` knows the hardware UDID by.
    /// `dump` is `remotectl dumpstate`, which contacts no device.
    static func remoteIdentifier(device: String, dump: () throws -> Data = StaleDeviceConnection.liveDump) throws -> String {
        guard let state = try? dump(), let identifier = StaleDeviceConnection.remoteIdentifier(in: state, device: device) else {
            throw CommandFailure(.deviceNotReady,
                "The Mac's remoted has no connected CoreDevice connection for the device; nothing was read. "
                    + "The Mac lets that connection go when no command uses it, sooner for a device on the network: a command that goes through devicectl, "
                    + "such as readiness, brings it up, and this command can then be run again (after it in one batch, for instance).", inputSent: .none)
        }
        return identifier
    }

    /// One domain of the device `remoted` knows by `identifier`, as a
    /// property list. Throws `DomainRefused` when the device answered the
    /// session and refused the domain, and a `CommandFailure` otherwise.
    static func read(identifier: String, domain: String) throws -> Any {
        var bytes: UnsafeMutablePointer<UInt8>?
        var length = 0
        var status: Int32 = 0
        var error = [CChar](repeating: 0, count: 1024)
        let result = ADCCopyLockdownValue(identifier, domain, &bytes, &length, &status, &error, error.count)
        guard result == 0, let bytes else {
            let message = String(decoding: error.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
            if result == 2 { throw DomainRefused(domain: domain, message: message) }
            throw CommandFailure(.deviceNotReady, message, inputSent: .none)
        }
        defer { ADCFreeLockdownValue(bytes) }
        return try PropertyListSerialization.propertyList(from: Data(bytes: bytes, count: length), format: nil)
    }

    /// One domain of the device named by its hardware UDID.
    static func read(device: String, domain: String,
                     dump: () throws -> Data = StaleDeviceConnection.liveDump) throws -> Any {
        try read(identifier: try remoteIdentifier(device: device, dump: dump), domain: domain)
    }

    /// How `battery` and `storage` reach the device; tests replace all of it.
    struct Environment {
        /// devicectl's details, for a device named by its name or CoreDevice UUID.
        var details: (String) throws -> Data
        /// The identifier `remoted` knows the hardware UDID by.
        var remoteIdentifier: (String) throws -> String = { try LockdownValues.remoteIdentifier(device: $0) }
        /// One whole domain, by `remoted`'s identifier.
        var read: (_ identifier: String, _ domain: String) throws -> Any = { try LockdownValues.read(identifier: $0, domain: $1) }
    }

    static let hardwareUDIDPattern = "^(?:[0-9A-Fa-f]{8}-[0-9A-Fa-f]{16}|[0-9A-Fa-f]{40})$"

    /// The device a lockdown command addresses: a physical device only, so a
    /// simulator is refused before anything is contacted.
    static func device(_ target: Target, operation: String, what: String) throws -> String {
        guard target.platform == .physical else {
            throw CommandFailure.usage("\(operation) takes a physical device (--device <UDID>): a simulator has no \(what) to read. Nothing was contacted.")
        }
        guard !target.identifier.isEmpty, !target.identifier.hasPrefix("-") else { throw CommandFailure.usage("Provide a valid device identifier.") }
        return target.identifier
    }

    /// The dry-run plan of a command that reads one domain.
    static func plan(operation: String, device: String, domain: String) -> [String: Any] {
        ["backend": route, "operation": operation, "device": device, "readOnly": true, "domain": domain,
         "execution": "Find the device's connection in the Mac's remoted (remotectl dumpstate; a name or CoreDevice UUID is first resolved to the hardware UDID from devicectl's details), then open the device through Apple's MobileDevice framework, start a session, read the whole \(domain) domain (AMDeviceCopyValue), stop the session and disconnect. No input is sent and no service directory connection of the tool's own is opened. Nothing is contacted by this dry run."]
    }

    /// Reads one domain of `device`: a name or CoreDevice UUID is resolved to
    /// the hardware UDID first. A refused domain is thrown as `DomainRefused`;
    /// every other failure is a `CommandFailure` that sent no input.
    static func read(device: String, domain: String, _ environment: Environment) throws -> Any {
        let udid = device.range(of: hardwareUDIDPattern, options: .regularExpression) != nil
            ? device : try CoreDeviceInput.hardwareUDID(environment.details(device))
        let identifier = try environment.remoteIdentifier(udid)
        do { return try environment.read(identifier, domain) } catch let refused as DomainRefused {
            throw refused
        } catch {
            throw CommandFailure.classify(error).noInputSent()
        }
    }

    /// The receipt every lockdown command starts from.
    static func receipt(operation: String, device: String, status: String) -> [String: Any] {
        ["operation": operation, "device": device, "route": route, "readOnly": true, "status": status]
    }

    static func output(_ receipt: [String: Any]) throws -> CommandOutput {
        CommandOutput(data: try JSONSerialization.data(withJSONObject: receipt, options: [.prettyPrinted, .sortedKeys]))
    }
}

/// The typed reading of a lockdown dictionary: a key that is missing is
/// listed in `notReturned` and never guessed; a key of the wrong type
/// refuses the whole answer. Shared by `battery` and `storage`.
enum LockdownFields {
    /// Receipt field, lockdown key and type, in receipt order.
    enum Kind { case flag, percent, bytes }
    typealias Field = (field: String, key: String, kind: Kind)

    static func dictionary(_ value: Any, domain: String) throws -> [String: Any] {
        guard let dictionary = value as? [String: Any] else {
            throw wrong("The device's \(domain) answer is not a dictionary.")
        }
        return dictionary
    }

    static func decode(_ dictionary: [String: Any], domain: String, fields: [Field]) throws -> [String: Any] {
        var section: [String: Any] = [:]
        var missing: [String] = []
        var keys: [String: String] = [:]
        for (field, key, kind) in fields {
            guard let item = dictionary[key] else { missing.append(field); continue }
            keys[field] = key
            section[field] = try value(item, key: key, kind: kind, domain: domain)
        }
        section["notReturned"] = missing
        section["sourceKeys"] = keys
        return section
    }

    /// One value, checked against its kind.
    static func value(_ item: Any, key: String, kind: Kind, domain: String) throws -> Any {
        switch kind {
        case .flag:
            guard CFGetTypeID(item as CFTypeRef) == CFBooleanGetTypeID(), let flag = item as? Bool else {
                throw wrong("\(domain) \(key) is not a boolean.")
            }
            return flag
        case .percent, .bytes:
            guard let number = integer(item) else { throw wrong("\(domain) \(key) is not an integer.") }
            if kind == .percent, !(0...100).contains(number) { throw wrong("\(domain) \(key) is \(number), not a percentage.") }
            if kind == .bytes, number < 0 { throw wrong("\(domain) \(key) is negative.") }
            return number
        }
    }

    /// An integer property-list number: not a boolean, not a real.
    static func integer(_ value: Any) -> Int64? {
        let object = value as CFTypeRef
        guard CFGetTypeID(object) == CFNumberGetTypeID(), !CFNumberIsFloatType((object as! CFNumber)) else { return nil }
        var number: Int64 = 0
        return CFNumberGetValue((object as! CFNumber), .sInt64Type, &number) ? number : nil
    }

    static func wrong(_ message: String) -> CommandFailure {
        CommandFailure(.transportFailed, "\(message) The answer was not used; no input was sent.", inputSent: .none)
    }
}
