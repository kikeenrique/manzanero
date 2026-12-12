import Foundation

/// A semantic callback, separate from the DTX acknowledgement for its carrier.
/// One request may be outstanding; a timeout must end the owning session rather
/// than reuse it because AXP does not provide a request sequence identifier.
struct AccessibilityResponse: Sendable {
    enum Expected: Sendable {
        case application(pid: Int32)
        case snapshot(AccessibilityRequest.Token)
        case attributes(AccessibilityRequest.Token)
        case hit
        case action
        /// Simulator route only: the frontmost application translation.
        case frontmost
        /// Simulator route only: whether the value attribute can be set.
        case settable
        /// Simulator route only: the reply to a set-value request.
        case setValue

        var requestType: UInt64 {
            switch self {
            case .application: 1
            case .snapshot: 2
            case .settable: 3
            case .setValue: 8
            case .frontmost: 4
            case .attributes: 5
            case .hit: 6
            case .action: 7
            }
        }
    }

    let requestType: UInt64
    let attribute: UInt64
    let error: Int64
    let notification: UInt64
    let translation: AccessibilityArchiveValue
    let result: AccessibilityArchiveValue

    init(archive: Data) throws {
        try self.init(value: KeyedArchiveInspector.decodeProtocol(archive))
    }

    init(value: AccessibilityArchiveValue) throws {
        guard case .object("AXPTranslatorResponse", let fields) = value,
              let type = fields["associatedRequestType"]?.unsignedInteger,
              let attribute = fields["attribute"]?.unsignedInteger,
              let notification = fields["notification"]?.unsignedInteger,
              let errorValue = fields["error"], let error = Self.signedInteger(errorValue),
              let translation = fields["associatedTranslationObject"], let result = fields["resultData"] else {
            throw Self.invalid("missing response class or typed fields")
        }
        self.requestType = type
        self.attribute = attribute
        self.error = error
        self.notification = notification
        self.translation = translation
        self.result = result
    }

    /// nil means an unrelated response, not a successful empty result.
    /// A matching refusal, target mismatch or nil result terminates the request.
    func matchingResult(for expected: Expected) throws -> AccessibilityArchiveValue? {
        let kind = expected.requestType
        guard requestType == kind else { return nil }
        guard notification == 0, error == 0 else { throw Self.invalid("semantic refusal or notification in request response (error \(error))") }
        switch expected {
        case .settable:
            // Observed: no translation, attribute 0, result 0 or 1.
            guard translation == .null, attribute == 0, Self.booleanResult(result) != nil else {
                throw Self.invalid("settable reply target, attribute or Boolean result shape")
            }
        case .setValue:
            // Observed: no translation, attribute 0 and a nil result. The
            // reply acknowledges the request, not the value; read it back.
            guard translation == .null, attribute == 0, result == .null || Self.booleanResult(result) != nil else {
                throw Self.invalid("set-value reply target, attribute or result shape")
            }
            return result
        case .action:
            // Captured action replies have no translation/sequence identity.
            // Correlation relies on this session's one-outstanding-request rule.
            guard translation == .null, attribute == 0, Self.booleanResult(result) != nil else {
                throw Self.invalid("action reply target, attribute or Boolean result shape")
            }
        case .hit, .frontmost:
            _ = try Self.token(result)
            guard attribute == 0 else { throw Self.invalid("hit attribute mismatch") }
        case .application(let pid):
            let token = try Self.token(result)
            guard pid > 0, token.pid == pid, token.isApplicationElement else {
                throw Self.invalid("application result PID or application flag mismatch")
            }
            guard attribute == 0 else { throw Self.invalid("application attribute mismatch") }
        case .snapshot(let token), .attributes(let token):
            // Captured unit type-5 replies may carry nil translation. They
            // correlate only through the one-outstanding-request discipline.
            // A provided translation must still match; snapshots require one.
            if kind == 2 || translation != .null {
                let actual = try Self.token(translation)
                guard actual.pid == token.pid, actual.objectID == token.objectID else {
                    throw Self.invalid("response translation identity mismatch")
                }
            }
            guard attribute == (kind == 2 ? 52 : 0) else { throw Self.invalid("response attribute mismatch") }
            if kind == 5 {
                guard case .dictionary = result else { throw Self.invalid("attribute response is not a dictionary") }
            }
        }
        guard result != .null else { throw Self.invalid("request returned no data") }
        return result
    }

    /// The device's error code when this is the reply to a hit test that
    /// refused the point (an error and no notification); nil otherwise.
    /// With the default client type a point where no accessibility element
    /// is answers error 8 (docs/guides/direct-accessibility.md#what-a-tap-would-reach-hit).
    func hitRefusal(for expected: Expected) -> Int64? {
        guard case .hit = expected, requestType == expected.requestType, notification == 0, error != 0 else { return nil }
        return error
    }

    /// A frontmost reply that names no application: no result, or a
    /// refusal (an error with no notification). A simulator answers the
    /// first for minutes after a boot, and the second (errors 17 and 18) in
    /// its first seconds; what an iPad answers is unmeasured. Both sessions
    /// read a frontmost reply by this rule.
    func namesNoFrontmost(for expected: Expected) -> Bool {
        guard case .frontmost = expected, requestType == expected.requestType, notification == 0 else { return false }
        return error != 0 || (attribute == 0 && result == .null)
    }

    /// The text a refused request has always failed with, for a caller that
    /// received the refusal as a value and still fails on it.
    static func refusalFailure(_ error: Int64) -> CommandFailure {
        invalid("semantic refusal or notification in request response (error \(error))")
    }

    static func booleanResult(_ value: AccessibilityArchiveValue) -> Bool? {
        if case .boolean(let value) = value { return value }
        if let integer = value.unsignedInteger, integer <= 1 { return integer == 1 }
        return nil
    }

    static func token(_ value: AccessibilityArchiveValue) throws -> AccessibilityRequest.Token {
        guard case .object("AXPTranslationObject", let fields) = value,
              let pidValue = fields["pid"]?.unsignedInteger, let pid = Int32(exactly: pidValue), pid > 0,
              let identity = fields["objectID"],
              case .boolean(let application) = fields["isApplicationElement"],
              case .boolean(let populated) = fields["didPopuldateAppInfo"] else {
            throw invalid("translation class, PID, identity or flags")
        }
        let objectID: UInt64
        switch identity {
        case .unsigned(let value): objectID = value
        case .signed(let value): objectID = UInt64(bitPattern: value)
        default: throw invalid("non-integer translation identity")
        }
        func bytes(_ key: String) throws -> Data? {
            switch fields[key] {
            case .null: return nil
            case .data(let bytes): return bytes
            default: throw invalid("translation \(key) is not data or nil")
            }
        }
        return try AccessibilityRequest.Token(pid: pid, objectID: objectID,
            rawElementData: bytes("rawElementData"), bridgeDelegateToken: bytes("bridgeDelegateToken"),
            isApplicationElement: application, didPopulateAppInfo: populated)
    }

    private static func signedInteger(_ value: AccessibilityArchiveValue) -> Int64? {
        switch value {
        case .signed(let value): return value
        case .unsigned(let value): return Int64(exactly: value)
        default: return nil
        }
    }

    private static func invalid(_ reason: String) -> CommandFailure {
        // A parser cannot know what its caller sent; callers refine inputSent.
        CommandFailure(.transportFailed, "Invalid accessibility response: \(reason).", inputSent: .unknown)
    }
}
