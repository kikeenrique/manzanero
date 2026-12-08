import Foundation
import Testing
@testable import Manzanero

/// A selector action with `--pid` may run in the process that hosts the
/// display-centre one: the browser around a web page.
struct HostedProcessActionTests {
    typealias Value = AccessibilityArchiveValue

    /// Two processes: `page` holds the display centre, and its snapshot is
    /// rooted at an element of `host` when `hosted` is true.
    final class Session: AccessibilityExchange {
        let page: Int32 = 43, host: Int32 = 42
        var hosted = true
        var remoteClass = "AXRemoteElement"
        var applications: [Int32] = []
        var platform: AccessibilityPlatform { .physical }

        static func token(_ id: UInt64, pid: Int32) -> Value {
            .object(className: "AXPTranslationObject", fields: ["pid": .signed(Int64(pid)), "objectID": .unsigned(id),
                "isApplicationElement": .boolean(id == 1), "didPopuldateAppInfo": .boolean(true),
                "rawElementData": .data(Data([0x91])), "bridgeDelegateToken": .null])
        }
        static func record(_ id: UInt64, pid: Int32, attributes: [String: Value] = [:], children: [Value] = []) -> Value {
            .dictionary(["UIAccessibilitySnapshotKeyElement": token(id, pid: pid),
                "UIAccessibilitySnapshotKeyAttributes": .dictionary(attributes),
                "UIAccessibilitySnapshotKeyChildren": .array(children),
                "UIAccessibilitySnapshotKeyChildrenCount": .unsigned(UInt64(children.count))])
        }

        func start() throws {}
        func application(pid: Int32) throws -> AccessibilityRequest.Token {
            applications.append(pid)
            return try AccessibilityResponse.token(Self.token(1, pid: pid))
        }
        func hit(x: Double, y: Double) throws -> AccessibilityRequest.Token { try AccessibilityResponse.token(Self.token(5, pid: page)) }
        func snapshot(_ token: AccessibilityRequest.Token) throws -> Value {
            let field = Self.record(3, pid: page, attributes: ["2001": .string("Username")])
            guard hosted else { return Self.record(1, pid: page, children: [field]) }
            return Self.record(2, pid: host, attributes: ["5003": .string(remoteClass)], children: [field])
        }
        func attributes(_ attributes: [Int], of token: AccessibilityRequest.Token) throws -> Value { .dictionary([:]) }
        func performAction(_ token: AccessibilityRequest.Token, action: AccessibilityRequest.Action, onSubmission: () -> Void) throws -> Bool { false }
        func close() -> AccessibilitySession.Cleanup { .notSubscribed }
    }

    private func action(pid: Int32?) -> DirectAccessibilityAction {
        DirectAccessibilityAction(guardsFor: "press", by: "label", text: "Address", pid: pid)
    }

    @Test func withoutAPIDOrWithTheCentrePIDTheCentreProcessIsUsedAndNothingIsRead() throws {
        let session = Session()
        #expect(try action(pid: nil).actionProcess(selected: session.page, session: session) == session.page)
        #expect(try action(pid: session.page).actionProcess(selected: session.page, session: session) == session.page)
        #expect(session.applications.isEmpty)
        let json = action(pid: session.page).applicationJSON(session.page, centre: session.page, platform: .physical)
        #expect(json["selection"] as? String == "explicit-pid+centre-hit-test" && json["hostedPid"] == nil)
    }

    @Test func theHostOfTheCentreProcessIsAccepted() throws {
        let session = Session()
        #expect(try action(pid: session.host).actionProcess(selected: session.page, session: session) == session.host)
        #expect(session.applications == [session.page])
        let json = action(pid: session.host).applicationJSON(session.host, centre: session.page, platform: .physical)
        #expect(json["pid"] as? Int32 == session.host && json["hostedPid"] as? Int32 == session.page)
        #expect(json["selection"] as? String == "explicit-pid-hosting-centre-hit-test")
    }

    /// `launch --wait-front`'s look: the tree's foreground selection, the
    /// launched process or one it hosts, and no snapshot when the selection
    /// is the launched process itself.
    @Test func aFrontCheckFindsTheLaunchedProcessOrOneItHosts() throws {
        let display = AccessibilityDisplay(bounds: .init(x: 0, y: 0, width: 375, height: 812), displayId: 1, pointScale: 3, orientation: "rot0")
        func check(_ launched: Int32, _ session: Session) throws -> [String: Any] {
            let data = try DirectPhysicalAccessibility.capture(device: "fixture", resolved: UUID().uuidString, pid: nil, session: session,
                                                               display: { display }, frontOf: launched)
            return try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        }
        let itself = Session()
        let centre = try check(itself.page, itself)
        #expect((centre["front"] as? [String: Any])?["inFront"] as? Bool == true && (centre["front"] as? [String: Any])?["hostedBy"] == nil)
        #expect(centre["nodes"] == nil && itself.applications.isEmpty)
        #expect(try LaunchFront.Look(JSONSerialization.data(withJSONObject: centre)) == LaunchFront.Look(pid: itself.page, selection: "centre-hit-test", inFront: true))
        // The page at the centre is shown by the launched host.
        let hosted = Session()
        let host = try check(hosted.host, hosted)
        #expect((host["front"] as? [String: Any])?["inFront"] as? Bool == true && (host["front"] as? [String: Any])?["hostedBy"] as? Int == Int(hosted.host))
        #expect((host["application"] as? [String: Any])?["pid"] as? Int == Int(hosted.page))
        // Another process is not in front, hosted or not.
        let other = Session()
        other.hosted = false
        #expect((try check(other.host, other)["front"] as? [String: Any])?["inFront"] as? Bool == false)
        #expect((try check(99, Session())["front"] as? [String: Any])?["inFront"] as? Bool == false)
        // A front check is a tree request no command line can make.
        #expect(try TreeBound.frontOf([TreeBound.frontOption, "42"]) == 42 && TreeBound.frontOf(["42"]) == nil)
        #expect(throws: CommandFailure.self) { try TreeBound.frontOf([TreeBound.frontOption, "0"]) }
        #expect(try CoreDeviceInput.validated(device: "00008110-000A11112222801E", operation: "tree", operands: [TreeBound.frontOption, "42"]).operands == [TreeBound.frontOption, "42"])
    }

    /// `remote sleep` names an Apple TV's system UI process, which draws
    /// Control Centre over the frontmost application and hosts nothing. Only
    /// the process set as the overlay passes; the same PID without it, and
    /// another PID with it, are refused as before.
    @Test func onlyTheOverlayProcessSetByTheCommandPassesTheGuard() throws {
        let session = Session()
        session.hosted = false
        var overlay = action(pid: 77)
        overlay.overlayProcess = 77
        #expect(try overlay.actionProcess(selected: session.page, session: session) == 77)
        #expect(session.applications.isEmpty)
        let json = overlay.applicationJSON(77, centre: session.page, platform: .physical)
        #expect(json["selection"] as? String == "overlay-process" && json["frontmostPid"] as? Int32 == session.page)
        var another = action(pid: 78)
        another.overlayProcess = 77
        for refused in [action(pid: 77), another] {
            let failure = try #require(throws: CommandFailure.self) { try refused.actionProcess(selected: session.page, session: session) }
            #expect(failure.code == .targetUnresolved && failure.inputSent == .none)
        }
        // No operand sets it.
        let parsed = try DirectAccessibilityAction(CoreDeviceInput.validated(device: "00008110-000A11112222801E", operation: "press-id", operands: ["77", "sleep"]))
        #expect(parsed.overlayProcess == nil && parsed.pid == 77)
    }

    /// A simulator's Safari: the foreground application (`browser`), whose
    /// tree holds a remote element for the page's process (`page`), as read
    /// on an iOS 27.2 simulator on 2026-11-21 (hidden, with a frame).
    final class Browser: AccessibilityExchange {
        let browser: Int32 = 42, page: Int32 = 43
        var platform: AccessibilityPlatform
        var frame: Value? = .object(className: "NSValue", fields: ["NS.rectval": .string("{{0, 0}, {402, 874}}")])
        init(platform: AccessibilityPlatform) { self.platform = platform }

        func start() throws {}
        func application(pid: Int32) throws -> AccessibilityRequest.Token { try AccessibilityResponse.token(Session.token(1, pid: pid)) }
        func hit(x: Double, y: Double) throws -> AccessibilityRequest.Token { try AccessibilityResponse.token(Session.token(5, pid: page)) }
        func snapshot(_ token: AccessibilityRequest.Token) throws -> Value {
            var attributes: [String: Value] = ["5003": .string("AXRemoteElement"), "2025": .boolean(false)]
            if let frame { attributes["2003"] = frame }
            let remote = Session.record(9, pid: page, attributes: attributes)
            return Session.record(1, pid: browser, attributes: ["2001": .string("Safari")], children: [remote])
        }
        func attributes(_ attributes: [Int], of token: AccessibilityRequest.Token) throws -> Value { .dictionary([:]) }
        func performAction(_ token: AccessibilityRequest.Token, action: AccessibilityRequest.Action, onSubmission: () -> Void) throws -> Bool { false }
        func close() -> AccessibilitySession.Cleanup { .notSubscribed }
    }

    @Test func onASimulatorAProcessTheBrowserShowsIsAccepted() throws {
        let session = Browser(platform: .simulator)
        let chosen = try action(pid: session.page).chooseProcess(selected: session.browser, session: session)
        #expect(chosen.pid == session.page && chosen.shown)
        let json = action(pid: session.page).applicationJSON(session.page, centre: session.browser, platform: .simulator, shown: true)
        #expect(json["selection"] as? String == "explicit-pid-shown-by-frontmost-or-centre-hit" && json["hostPid"] as? Int32 == session.browser)
    }

    /// Since 2026-11-25 a phone accepts it too: an app's web view embedded in
    /// native content shows its page, which is neither the display-centre
    /// process nor its host. An Apple TV (focus-driven) keeps the narrow rule.
    @Test func onAPhoneAShownProcessIsAcceptedAndOnAnAppleTVItIsNot() throws {
        let phone = Browser(platform: .physical)
        let chosen = try action(pid: phone.page).chooseProcess(selected: phone.browser, session: phone)
        #expect(chosen.pid == phone.page && chosen.shown)
        let failure = try #require(throws: CommandFailure.self) {
            try action(pid: phone.page).chooseProcess(selected: phone.browser, session: phone, focusDriven: true)
        }
        #expect(failure.code == .targetUnresolved && !failure.description.contains("no remote element"))
    }

    /// A process that no remote element shows, or one shown with no frame,
    /// is refused, on a simulator and on a phone.
    @Test func aShownProcessIsRefusedWithoutARemoteElementWithAFrame() throws {
        let unframed = Browser(platform: .simulator)
        unframed.frame = nil
        let unframedPhone = Browser(platform: .physical)
        unframedPhone.frame = nil
        for (session, pid) in [(Browser(platform: .physical), Int32(77)), (Browser(platform: .simulator), Int32(77)), (unframed, unframed.page),
                               (unframedPhone, unframedPhone.page)] {
            let failure = try #require(throws: CommandFailure.self) { try action(pid: pid).actionProcess(selected: session.browser, session: session) }
            #expect(failure.code == .targetUnresolved && failure.inputSent == .none)
        }
        let failure = try #require(throws: CommandFailure.self) { try action(pid: 77).actionProcess(selected: 42, session: Browser(platform: .simulator)) }
        #expect(failure.description.contains("no remote element of it shows that process"))
    }

    /// A centre process whose tree is too deep to read whole (another app
    /// beside the requested one in an iPhone Duo's split view, 2026-12-03)
    /// no longer refuses the request: it is read in part for the host and
    /// shown checks, and the requested application's placed window decides.
    final class DeepNeighbour: AccessibilityExchange {
        let centre: Int32 = 37, requested: Int32 = 50
        var placed = true
        var platform: AccessibilityPlatform { .physical }
        var placesWindows: Bool { true }
        func start() throws {}
        func application(pid: Int32) throws -> AccessibilityRequest.Token { try AccessibilityResponse.token(Session.token(1, pid: pid)) }
        func hit(x: Double, y: Double) throws -> AccessibilityRequest.Token { try AccessibilityResponse.token(Session.token(5, pid: centre)) }
        var centreSnapshots = 0
        func snapshot(_ token: AccessibilityRequest.Token) throws -> Value {
            guard token.pid == centre else { return Session.record(1, pid: token.pid) }
            centreSnapshots += 1
            // A chain 40 levels deep under the root.
            var node = Session.record(100, pid: centre)
            for id in (2...40).reversed() { node = Session.record(UInt64(id), pid: centre, children: [node]) }
            return Session.record(1, pid: centre, children: [node])
        }
        func window(pid: Int32) -> ApplicationWindow? {
            guard pid == requested else { return nil }
            return placed ? .placed(AccessibilitySnapshot.Frame(x: 482, y: 0, width: 469, height: 669)) : .unplaced("no hit reached it")
        }
        func attributes(_ attributes: [Int], of token: AccessibilityRequest.Token) throws -> Value { .dictionary([:]) }
        func performAction(_ token: AccessibilityRequest.Token, action: AccessibilityRequest.Action, onSubmission: () -> Void) throws -> Bool { false }
        func close() -> AccessibilitySession.Cleanup { .notSubscribed }
    }

    @Test func aPlacedWindowBesideACentreProcessTooDeepToReadWholeIsAccepted() throws {
        let session = DeepNeighbour()
        // The centre process's tree is refused as a whole read.
        let root = try session.application(pid: session.centre)
        #expect(throws: CommandFailure.self) { try AccessibilitySnapshot.normalize(session.snapshot(root), root: root) }
        let chosen = try action(pid: session.requested).chooseProcess(selected: session.centre, session: session)
        #expect(chosen.pid == session.requested && chosen.placedWindow && !chosen.shown)
        // A placed window is taken from the application's own snapshot,
        // before the centre process's tree is read for evidence: beside a
        // pane on the iPhone Duo that tree was SpringBoard's, 2 s of a press
        // (2026-12-08).
        #expect(session.centreSnapshots == 1)
        session.centreSnapshots = 0
        _ = try action(pid: session.requested).chooseProcess(selected: session.centre, session: session)
        #expect(session.centreSnapshots == 0)
        session.placed = false
        let failure = try #require(throws: CommandFailure.self) {
            try action(pid: session.requested).chooseProcess(selected: session.centre, session: session)
        }
        #expect(failure.description.contains("is not an application whose window is placed") && !failure.description.contains("deeper than"))
    }

    /// Any other process is refused before the action: one that hosts
    /// nothing, and one that is not the host of the centre process.
    @Test func aPIDThatDoesNotHostTheCentreProcessIsRefused() throws {
        let plain = Session()
        plain.hosted = false
        let other = Session()
        for (session, pid) in [(plain, plain.host), (other, Int32(77))] {
            let failure = try #require(throws: CommandFailure.self) { try action(pid: pid).actionProcess(selected: session.page, session: session) }
            #expect(failure.code == .targetUnresolved && failure.inputSent == .none)
            #expect(failure.description.contains("requested PID differs from foreground process and does not host it"))
        }
    }
}
