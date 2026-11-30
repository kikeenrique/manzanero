import Foundation
import Testing
@testable import Manzanero

struct AccessibilitySessionTests {
    final class Transport: AccessibilitySessionTransport {
        var incoming: [AccessibilityDTX]
        var outgoing: [AccessibilityDTX] = []
        var closed = false
        var beforeRead: (() -> Void)?
        var writeObserver: ((AccessibilityDTX) -> Void)?
        init(_ incoming: [AccessibilityDTX]) { self.incoming = incoming }
        func read(until deadline: ContinuousClock.Instant, cancelled: () -> Bool) throws -> AccessibilityDTX {
            beforeRead?()
            if cancelled() { throw CancellationError() }
            guard !closed, !incoming.isEmpty else { throw CommandFailure(description: "fixture EOF") }
            return incoming.removeFirst()
        }
        func write(_ message: AccessibilityDTX, until deadline: ContinuousClock.Instant, cancelled: () -> Bool) throws {
            if cancelled() { throw CancellationError() }
            guard !closed else { throw CommandFailure(description: "fixture closed") }
            outgoing.append(message)
            writeObserver?(message)
        }
        func close() { closed = true }
    }

    func reply(_ id: UInt32, value: NSObject? = nil, kind: AccessibilityDTX.Kind? = nil) throws -> AccessibilityDTX {
        let bytes = try value.map { try NSKeyedArchiver.archivedData(withRootObject: $0, requiringSecureCoding: true) } ?? Data()
        return AccessibilityDTX(identifier: id, conversation: 1, channel: 0, expectsReply: false,
            kind: kind ?? (bytes.isEmpty ? .acknowledgement : .object), auxiliary: Data(), object: bytes)
    }

    func callback(kind: Int, attribute: Int = 0, id: UInt32 = 90, pid: Int32 = 42,
                  rootID: UInt64 = .max, nativeSnapshot: Bool = false, error: Int = 0) throws -> AccessibilityDTX {
        let coder = NSKeyedArchiver(requiringSecureCoding: true)
        coder.setClassName("AXPTranslatorResponse", for: ResponseFixture.self)
        coder.setClassName("AXPTranslationObject", for: TokenFixture.self)
        coder.encode(ResponseFixture(kind: kind, attribute: attribute, pid: pid, rootID: rootID, nativeSnapshot: nativeSnapshot, error: error),
                     forKey: NSKeyedArchiveRootObjectKey)
        coder.finishEncoding()
        if let error = coder.error { throw error }
        return try AccessibilityDTX.invocation("processDataFromRemoteDevice:", argument: coder.encodedData as NSData, identifier: id)
    }

    private func selector(_ message: AccessibilityDTX) throws -> String? {
        guard message.kind == .invocation else { return nil }
        guard case .string(let value) = try KeyedArchiveInspector.decodeProtocol(message.object) else { return nil }
        return value
    }

    @Test func versionCallbacksAndSemanticRepliesWorkBeforeAndAfterAcknowledgements() throws {
        let host = try AccessibilityDTX.invocation("hostAPIVersion", argument: nil, identifier: 77)
        let wire = Transport([host, try reply(1, value: NSNumber(value: 26)), try reply(2),
                              try callback(kind: 1), try reply(3), try reply(4),
                              try callback(kind: 2, attribute: 52), try reply(5), try callback(kind: 5), try reply(6)])
        let session = AccessibilitySession(transport: wire)
        try session.start()
        let token = try session.application(pid: 42)
        #expect(token.pid == 42 && token.objectID == UInt64.max)
        #expect(try session.snapshot(token) == .dictionary(["fixture": .string("result")]))
        #expect(try session.attributes([21], of: token) == .dictionary(["fixture": .string("result")]))
        #expect(session.close() == .stopAcknowledged && wire.closed)
        let hostReply = try #require(wire.outgoing.first { $0.identifier == 77 })
        #expect(hostReply.kind == .object && hostReply.conversation == 1)
        #expect(try KeyedArchiveInspector.decodeProtocol(hostReply.object).unsignedInteger == 7)
        #expect(try wire.outgoing.compactMap(selector) == ["deviceAPIVersion", "clientNeedsAccessibility:",
            "processDataFromHost:", "processDataFromHost:", "processDataFromHost:", "clientNeedsAccessibility:"])
        #expect(wire.outgoing.filter { $0.identifier == 90 && $0.kind == .acknowledgement }.count == 3)
        let count = wire.outgoing.count
        #expect(session.close() == .stopAcknowledged && wire.outgoing.count == count)
        #expect(throws: CommandFailure.self) { try session.application(pid: 42) }
    }

    /// `hit` keeps a refused point (error 8) as a value and asks again with
    /// the container client type on the same session; every other hit test
    /// still fails on it and closes the session.
    @Test func aPointHitsRefusalLeavesTheSessionOpenAndAPlainHitsClosesIt() throws {
        let wire = Transport([try reply(1, value: NSNumber(value: 26)), try reply(2),
                              try callback(kind: 6, error: 8), try reply(3),
                              try callback(kind: 6, rootID: 7), try reply(4),
                              try callback(kind: 6, error: 8), try reply(5), try reply(6)])
        let session = AccessibilitySession(transport: wire)
        try session.start()
        guard case .refused(let code) = try session.pointHit(x: 10, y: 10, container: false) else { Issue.record("not refused"); return }
        #expect(code == 8 && !wire.closed)
        guard case .element(let token) = try session.pointHit(x: 10, y: 10, container: true) else { Issue.record("not answered"); return }
        #expect(token.objectID == 7 && token.pid == 42)
        let failure = try #require(throws: CommandFailure.self) { try session.hit(x: 10, y: 10) }
        #expect(failure.description.contains("(error 8)") && wire.closed && session.cleanup == .stopAcknowledged)
    }

    private func display(iPad: Bool) -> AccessibilityDisplay {
        var display = AccessibilityDisplay(bounds: .init(x: 0, y: 0, width: 744, height: 1133), displayId: 1, pointScale: 2, orientation: "rot0")
        display.windowedApps = iPad
        return display
    }

    /// An iPad asks for the frontmost application first, so a windowed app
    /// that does not cover the display centre is still the foreground one.
    @Test func anIPadSelectsTheFrontmostApplication() throws {
        let wire = Transport([try reply(1, value: NSNumber(value: 26)), try reply(2),
                              try callback(kind: 4, pid: 77, rootID: 5), try reply(3), try reply(4)])
        let session = AccessibilitySession(transport: wire)
        try session.start()
        let token = try session.foregroundProcess(display(iPad: true))
        #expect(token.pid == 77 && token.objectID == 5)
        #expect(session.lastForegroundSelection == "frontmost" && session.selectionPlatform.selection == "frontmost")
        #expect(session.close() == .stopAcknowledged)
        #expect(try wire.outgoing.compactMap(selector).filter { $0 == "processDataFromHost:" }.count == 1)
    }

    /// When the iPad names no frontmost application, with no result or with
    /// a refusal, the same session falls back to the centre hit.
    @Test func anIPadWithNoFrontmostApplicationFallsBackToTheCentreHit() throws {
        for answer in [try callback(kind: 4, rootID: 0), try callback(kind: 4, error: 25)] {
            let wire = Transport([try reply(1, value: NSNumber(value: 26)), try reply(2),
                                  answer, try reply(3), try callback(kind: 6, pid: 88, rootID: 9), try reply(4), try reply(5)])
            let session = AccessibilitySession(transport: wire)
            try session.start()
            let token = try session.foregroundProcess(display(iPad: true))
            #expect(token.pid == 88 && token.objectID == 9 && !wire.closed)
            #expect(session.lastForegroundSelection == "centre-hit-test")
            #expect(session.close() == .stopAcknowledged)
            #expect(try wire.outgoing.compactMap(selector).filter { $0 == "processDataFromHost:" }.count == 2)
        }
    }

    /// A phone keeps the centre hit alone, and an empty frontmost reply
    /// outside an iPad's selection is still a failure.
    @Test func aPhoneSelectsByTheCentreHitAlone() throws {
        let wire = Transport([try reply(1, value: NSNumber(value: 26)), try reply(2),
                              try callback(kind: 6, pid: 88, rootID: 9), try reply(3), try reply(4)])
        let session = AccessibilitySession(transport: wire)
        try session.start()
        #expect(try session.foregroundProcess(display(iPad: false)).pid == 88)
        #expect(session.lastForegroundSelection == "centre-hit-test" && session.selectionPlatform.selection == "centre-hit-test")
        #expect(session.close() == .stopAcknowledged)
        #expect(try wire.outgoing.compactMap(selector).filter { $0 == "processDataFromHost:" }.count == 1)
    }

    @Test func anEmptyCarrierAcknowledgementIsNotAResultAndFailureClosesSession() throws {
        let wire = Transport([try reply(1, value: NSNumber(value: 26)), try reply(2), try reply(3), try reply(4)])
        let session = AccessibilitySession(transport: wire)
        try session.start()
        // The last ack is unrelated to request 3's semantic response, followed
        // by EOF. Cleanup is attempted and cannot claim an acknowledgement.
        #expect(throws: CommandFailure.self) { try session.application(pid: 42) }
        #expect(wire.closed)
        guard case .unconfirmed(let reason) = session.cleanup else { Issue.record("Cleanup incorrectly confirmed"); return }
        // The reason says how long the stop exchange ran and what arrived.
        #expect(reason.contains("(stop exchange: ") && reason.contains(" ms of 3000, ") && reason.hasSuffix(" of 32 cleanup frames read)"))
        #expect(try wire.outgoing.compactMap(selector).last == "clientNeedsAccessibility:")
        let count = wire.outgoing.count
        #expect(throws: CommandFailure.self) { try session.start() }
        #expect(wire.outgoing.count == count)
    }

    @Test func wrongAPIVersionDoesNotSubscribeAndAmbiguousEnableAttemptsDisable() throws {
        let wrong = Transport([try reply(1, value: NSNumber(value: 25))])
        let session = AccessibilitySession(transport: wrong)
        #expect(throws: CommandFailure.self) { try session.start() }
        #expect(session.cleanup == .notSubscribed && wrong.closed)
        #expect(try wrong.outgoing.compactMap(selector) == ["deviceAPIVersion"])
        let ambiguous = Transport([try reply(1, value: NSNumber(value: 26))])
        let other = AccessibilitySession(transport: ambiguous)
        #expect(throws: CommandFailure.self) { try other.start() }
        #expect(try ambiguous.outgoing.compactMap(selector) == ["deviceAPIVersion", "clientNeedsAccessibility:", "clientNeedsAccessibility:"])
        #expect(ambiguous.closed)
    }

    @Test func matchingTargetMismatchAndDTXErrorsNeverProduceResults() throws {
        for failure in [try callback(kind: 1, pid: 43), try reply(3, kind: .error)] {
            let wire = Transport([try reply(1, value: NSNumber(value: 26)), try reply(2), failure, try reply(4)])
            let session = AccessibilitySession(transport: wire)
            try session.start()
            #expect(throws: CommandFailure.self) { try session.application(pid: 42) }
            #expect(wire.closed && session.cleanup == .stopAcknowledged)
        }
    }

    @Test func cancellationStillAttemptsBoundedDisableAndNeverReplaysRead() throws {
        var cancelled = false
        let wire = Transport([try reply(1, value: NSNumber(value: 26)), try reply(2), try reply(4)])
        let session = AccessibilitySession(transport: wire, cancelled: { cancelled })
        try session.start()
        wire.writeObserver = { message in if message.identifier == 3 { cancelled = true } }
        #expect(throws: CancellationError.self) { try session.application(pid: 42) }
        #expect(session.cleanup == .stopAcknowledged && wire.closed)
        #expect(try wire.outgoing.compactMap(selector).filter { $0 == "processDataFromHost:" }.count == 1)
    }

    @Test func expiredDeadlineClosesEvenIfTransportReturnsAFrame() throws {
        var instant = ContinuousClock.now
        let wire = Transport([try reply(1, value: NSNumber(value: 26))])
        let session = AccessibilitySession(transport: wire, now: { instant })
        wire.beforeRead = { instant = instant.advanced(by: .seconds(5)) }
        #expect(throws: CommandFailure.self) { try session.start() }
        #expect(session.cleanup == .notSubscribed && wire.closed)
    }

    @Test func frameExhaustionReservesCleanupAndRefusesAnotherRequest() throws {
        let unrelated = try reply(999)
        let wire = Transport([try reply(1, value: NSNumber(value: 26)), try reply(2)]
            + Array(repeating: unrelated, count: 254) + [try reply(4)])
        let session = AccessibilitySession(transport: wire)
        try session.start()
        #expect(throws: CommandFailure.self) { try session.application(pid: 42) }
        #expect(session.cleanup == .stopAcknowledged && wire.closed)
        #expect(wire.incoming.isEmpty)
        let count = wire.outgoing.count
        #expect(throws: CommandFailure.self) { try session.application(pid: 42) }
        #expect(wire.outgoing.count == count)
    }

    @Test func duplicateMatchingCallbacksCannotProduceAnArbitraryResult() throws {
        let wire = Transport([try reply(1, value: NSNumber(value: 26)), try reply(2),
            try callback(kind: 1), try callback(kind: 1, id: 91), try reply(3), try reply(4)])
        let session = AccessibilitySession(transport: wire)
        try session.start()
        #expect(throws: CommandFailure.self) { try session.application(pid: 42) }
        #expect(session.cleanup == .stopAcknowledged && wire.closed)
    }

    @Test func onlyOneRequestCanBeInFlightAndStartupCallbacksAreDiscarded() throws {
        let wire = Transport([try reply(1, value: NSNumber(value: 26)), try callback(kind: 1, pid: 43), try reply(2),
                              try reply(3), try callback(kind: 1), try reply(4)])
        let session = AccessibilitySession(transport: wire)
        try session.start()
        var attempted = false
        wire.writeObserver = { message in
            if message.identifier == 3 {
                attempted = true
                #expect(throws: CommandFailure.self) { try session.application(pid: 42) }
            }
        }
        #expect(try session.application(pid: 42).pid == 42)
        #expect(attempted)
        #expect(session.close() == .stopAcknowledged)
    }

    @Test func settableQueryAndSetValueTravelAsOrdinaryRequests() throws {
        // Requests 3...6: application, settable (yes), settable (no), set-value.
        let wire = Transport([try reply(1, value: NSNumber(value: 26)), try reply(2),
                              try callback(kind: 1), try reply(3), try callback(kind: 3), try reply(4),
                              try callback(kind: 3, rootID: 0), try reply(5), try reply(6), try callback(kind: 8), try reply(7)])
        let session = AccessibilitySession(transport: wire)
        try session.start()
        let token = try session.application(pid: 42)
        #expect(try session.isSettable(token))
        #expect(try !session.isSettable(token))
        var submitted = 0
        wire.writeObserver = { message in if message.identifier == 6 { #expect(submitted == 1) } }
        try session.setValue(token, text: "mañana 🚀 中", onSubmission: { submitted += 1 })
        #expect(submitted == 1)
        #expect(session.close() == .stopAcknowledged)
        #expect(try wire.outgoing.compactMap(selector).filter { $0 == "processDataFromHost:" }.count == 4)
    }

    @Test func aSetValueWithoutItsReplyClosesTheSessionAsAFailure() throws {
        let wire = Transport([try reply(1, value: NSNumber(value: 26)), try reply(2), try callback(kind: 1), try reply(3), try reply(4)])
        let session = AccessibilitySession(transport: wire)
        try session.start()
        let token = try session.application(pid: 42)
        #expect(throws: CommandFailure.self) { try session.setValue(token, text: "x", onSubmission: {}) }
        #expect(wire.closed)
    }

    @Test func unknownCallbacksAreNotAcknowledgedAsSuccessful() throws {
        let unknown = try AccessibilityDTX.invocation("unrecognized:", argument: nil, identifier: 90)
        let wire = Transport([try reply(1, value: NSNumber(value: 26)), try reply(2), unknown, try reply(4)])
        let session = AccessibilitySession(transport: wire)
        try session.start()
        #expect(throws: CommandFailure.self) { try session.application(pid: 42) }
        #expect(wire.outgoing.contains { $0.identifier == 90 } == false)
        #expect(session.cleanup == .stopAcknowledged)
    }

    @objc(ADCAXSessionTestToken)
    private final class TokenFixture: NSObject, NSSecureCoding {
        static var supportsSecureCoding: Bool { true }
        let pid: Int32
        let objectID: UInt64
        init(pid: Int32, objectID: UInt64 = .max) { self.pid = pid; self.objectID = objectID }
        required init?(coder: NSCoder) { return nil }
        func encode(with coder: NSCoder) {
            coder.encode(pid, forKey: "pid")
            coder.encode(NSNumber(value: objectID), forKey: "objectID")
            coder.encode(nil as NSObject?, forKey: "rawElementData")
            coder.encode(nil as NSObject?, forKey: "bridgeDelegateToken")
            coder.encode(true, forKey: "isApplicationElement")
            coder.encode(true, forKey: "didPopuldateAppInfo")
        }
    }

    @objc(ADCAXSessionTestResponse)
    private final class ResponseFixture: NSObject, NSSecureCoding {
        static var supportsSecureCoding: Bool { true }
        let kind: Int
        let attribute: Int
        let pid: Int32
        let rootID: UInt64
        let nativeSnapshot: Bool
        /// The reply's error, with no result: 8 is a hit test's refusal of a
        /// point where no element is.
        let error: Int
        init(kind: Int, attribute: Int, pid: Int32, rootID: UInt64, nativeSnapshot: Bool, error: Int) {
            self.kind = kind; self.attribute = attribute; self.pid = pid; self.rootID = rootID; self.nativeSnapshot = nativeSnapshot
            self.error = error
        }
        required init?(coder: NSCoder) { return nil }
        func encode(with coder: NSCoder) {
            coder.encode(kind, forKey: "associatedRequestType")
            coder.encode(attribute, forKey: "attribute")
            coder.encode(error, forKey: "error")
            coder.encode(0, forKey: "notification")
            coder.encode([1, 3, 8].contains(kind) ? nil : TokenFixture(pid: pid, objectID: rootID), forKey: "associatedTranslationObject")
            // As observed on a phone: the settable reply (3) is a number and
            // the set-value reply (8) carries no result.
            let result: NSObject?
            if error != 0 { result = nil }
            else if kind == 3 { result = NSNumber(value: rootID == 0 ? 0 : 1) }
            else if kind == 8 { result = nil }
            // A frontmost reply (4) with root 0 names no application.
            else if kind == 4 && rootID == 0 { result = nil }
            else if kind == 1 || kind == 4 || kind == 6 { result = TokenFixture(pid: pid, objectID: rootID) }
            else if nativeSnapshot {
                result = ["UIAccessibilitySnapshotKeyElement": TokenFixture(pid: pid, objectID: rootID),
                    "UIAccessibilitySnapshotKeyAttributes": [NSNumber(value: 2001): "Fixture"],
                    "UIAccessibilitySnapshotKeyChildren": [], "UIAccessibilitySnapshotKeyChildrenCount": 0] as NSDictionary
            } else { result = ["fixture": "result"] as NSDictionary }
            coder.encode(result, forKey: "resultData")
        }
    }
}
