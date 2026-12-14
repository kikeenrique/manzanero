import Foundation
import Testing
@testable import Manzanero

/// The device session places an application's window by hit tests and
/// moves its frames onto the screen (`AccessibilitySession.placingWindow`,
/// `WindowPlace`): a scripted device with a 756 x 1158 display, the
/// application (pid 42) in a 375 x 486 window at (191, 279) whose 32-point
/// top bar refuses container hits, SpringBoard (pid 7) everywhere else, and
/// a button at (20, 30, 80, 40) of the window's own coordinates.
@Suite(.cleansLeaseDirectories)
struct DeviceWindowPlaceTests {
    static let window = (x: 191.0, y: 279.0, width: 375.0, height: 486.0)

    final class Device: AccessibilitySessionTransport {
        var incoming: [AccessibilityDTX] = []
        var kinds: [UInt64] = []
        var containerHits = 0
        /// The application the device names frontmost.
        var frontmost: Int32 = 42
        /// Where the window is; nil puts it nowhere on the screen.
        var place: (x: Double, y: Double)? = (DeviceWindowPlaceTests.window.x, DeviceWindowPlaceTests.window.y)
        /// A system process the device may name frontmost (as the iPhone
        /// Duo's inner display did, 2026-12-02): a 466 x 678 root that no
        /// hit on the display reaches.
        static let offDisplay: Int32 = 99
        /// Frontmost requests answered so far, and the processes the
        /// frontmost request and the display-centre container hit answer
        /// from the second frontmost request on (a recheck), when set.
        var frontmostRequests = 0
        var frontmostOnRecheck: Int32?
        var centreOnRecheck: Int32?
        /// The processes whose snapshots were asked for, in order.
        var snapshotted: [Int32] = []
        func read(until deadline: ContinuousClock.Instant, cancelled: () -> Bool) throws -> AccessibilityDTX {
            guard !incoming.isEmpty else { throw CommandFailure(description: "Fixture EOF") }
            return incoming.removeFirst()
        }
        func close() {}
        func write(_ message: AccessibilityDTX, until deadline: ContinuousClock.Instant, cancelled: () -> Bool) throws {
            guard message.kind == .invocation else { return }
            let fixture = AccessibilitySessionTests()
            let selector = try KeyedArchiveInspector.decodeProtocol(message.object)
            if selector == .string("deviceAPIVersion") { incoming.append(try fixture.reply(message.identifier, value: NSNumber(value: 26))); return }
            if selector == .string("clientNeedsAccessibility:") { incoming.append(try fixture.reply(message.identifier)); return }
            guard case .object("AXPTranslatorRequest", let fields) = try KeyedArchiveInspector.decodeProtocol(message.archiveArgument()),
                  let kind = fields["requestType"]?.unsignedInteger else { throw CommandFailure(description: "Bad fixture request") }
            kinds.append(kind)
            let response: Response
            switch kind {
            case 1:
                guard case .dictionary(let parameters)? = fields["parameters"], let requested = parameters["pid"]?.unsignedInteger,
                      let pid = Int32(exactly: requested) else { throw CommandFailure(description: "Bad fixture application request") }
                response = Response(kind: 1, result: Token(1, pid: pid))
            case 4:
                frontmostRequests += 1
                let named = frontmostRequests > 1 ? frontmostOnRecheck ?? frontmost : frontmost
                response = Response(kind: 4, result: Token(1, pid: named))
            case 2:
                // The process asked for: the application, or SpringBoard (7),
                // whose snapshot is rooted at its own full-screen element.
                guard case .object(_, let token)? = fields["translation"], let asked = token["pid"]?.unsignedInteger,
                      let pid = Int32(exactly: asked) else { throw CommandFailure(description: "Bad fixture snapshot request") }
                snapshotted.append(pid)
                response = Response(kind: 2, translation: Token(1, pid: pid),
                                    result: pid == 42 ? snapshot() : pid == Self.offDisplay ? offDisplayRoot() : springBoard())
            case 5: response = Response(kind: 5, result: [21: NSValue(rect: NSRect(x: 20, y: 30, width: 80, height: 40)), 25: "fixture.button",
                                                          27: NSNumber(value: true), 32: NSNumber(value: true)] as NSDictionary)
            case 6:
                let point = try Self.point(fields)
                let container = fields["clientType"]?.unsignedInteger == 2
                if container { containerHits += 1 }
                response = answer(at: point, container: container)
            case 7: response = Response(kind: 7, result: NSNumber(value: true))
            default: throw CommandFailure(description: "Unexpected fixture request \(kind)")
            }
            incoming.append(try callback(response))
            incoming.append(try fixture.reply(message.identifier))
        }

        func answer(at point: (x: Double, y: Double), container: Bool) -> Response {
            if container, frontmostRequests > 1, let centreOnRecheck, abs(point.x - 378) < 0.5, abs(point.y - 579) < 0.5 {
                return Response(kind: 6, result: Token(1, pid: centreOnRecheck))
            }
            let window = DeviceWindowPlaceTests.window
            guard let place, point.x >= place.x, point.x < place.x + window.width, point.y >= place.y, point.y < place.y + window.height else {
                return Response(kind: 6, result: Token(1, pid: 7))
            }
            if point.y < place.y + 32 { return Response(kind: 6, error: 8) }
            // The button, at its screen place inside the window.
            let local = (x: point.x - place.x, y: point.y - place.y)
            if !container, local.x >= 20, local.x < 100, local.y >= 30, local.y < 70 { return Response(kind: 6, result: Token(3)) }
            return Response(kind: 6, result: Token(container ? 1 : 2))
        }

        func snapshot() -> NSDictionary {
            func record(_ id: Int, _ frame: NSRect, label: String, identifier: String? = nil, children: [NSDictionary] = []) -> NSDictionary {
                var attributes: [Int: Any] = [2001: label, 2003: NSValue(rect: frame), 2025: true]
                if let identifier { attributes[5019] = identifier }
                return ["UIAccessibilitySnapshotKeyElement": Token(id), "UIAccessibilitySnapshotKeyChildren": children,
                        "UIAccessibilitySnapshotKeyChildrenCount": children.count,
                        "UIAccessibilitySnapshotKeyAttributes": attributes as NSDictionary] as NSDictionary
            }
            let button = record(3, NSRect(x: 20, y: 30, width: 80, height: 40), label: "Button", identifier: "fixture.button")
            let window = record(2, NSRect(x: 0, y: 0, width: 375, height: 486), label: "", children: [button])
            return record(1, NSRect(x: 0, y: 0, width: 486, height: 375), label: "App", children: [window])
        }

        func offDisplayRoot() -> NSDictionary {
            ["UIAccessibilitySnapshotKeyElement": Token(1, pid: Self.offDisplay), "UIAccessibilitySnapshotKeyChildren": [],
             "UIAccessibilitySnapshotKeyChildrenCount": 0,
             "UIAccessibilitySnapshotKeyAttributes": [2001: "System", 2003: NSValue(rect: NSRect(x: 0, y: 0, width: 466, height: 678))] as NSDictionary] as NSDictionary
        }

        func springBoard() -> NSDictionary {
            ["UIAccessibilitySnapshotKeyElement": Token(1, pid: 7), "UIAccessibilitySnapshotKeyChildren": [],
             "UIAccessibilitySnapshotKeyChildrenCount": 0,
             "UIAccessibilitySnapshotKeyAttributes": [2001: "SpringBoard", 2003: NSValue(rect: NSRect(x: 0, y: 0, width: 756, height: 1158))] as NSDictionary] as NSDictionary
        }

        static func point(_ fields: [String: AccessibilityArchiveValue]) throws -> (x: Double, y: Double) {
            guard case .dictionary(let parameters)? = fields["parameters"], let value = parameters["point"] else {
                throw CommandFailure(description: "hit without a point")
            }
            func text(_ value: AccessibilityArchiveValue) -> String? {
                switch value {
                case .string(let text): text
                case .object(_, let fields): fields.values.lazy.compactMap(text).first
                case .dictionary(let fields): fields.values.lazy.compactMap(text).first
                default: nil
                }
            }
            guard let spelled = text(value) else { throw CommandFailure(description: "unreadable point") }
            let numbers = spelled.split(whereSeparator: { !"0123456789.-".contains($0) }).compactMap { Double($0) }
            guard numbers.count == 2 else { throw CommandFailure(description: "unreadable point \(spelled)") }
            return (numbers[0], numbers[1])
        }

        func callback(_ response: Response) throws -> AccessibilityDTX {
            let coder = NSKeyedArchiver(requiringSecureCoding: true)
            coder.setClassName("AXPTranslatorResponse", for: Response.self)
            coder.setClassName("AXPTranslationObject", for: Token.self)
            coder.encode(response, forKey: NSKeyedArchiveRootObjectKey); coder.finishEncoding()
            if let error = coder.error { throw error }
            return try AccessibilityDTX.invocation("processDataFromRemoteDevice:", argument: coder.encodedData as NSData, identifier: 90)
        }
    }

    @objc(ADCAXWindowPlaceTestToken)
    final class Token: NSObject, NSSecureCoding {
        static var supportsSecureCoding: Bool { true }
        let id: Int
        let pid: Int32
        init(_ id: Int, pid: Int32 = 42) { self.id = id; self.pid = pid }
        required init?(coder: NSCoder) { return nil }
        func encode(with coder: NSCoder) {
            coder.encode(pid, forKey: "pid"); coder.encode(NSNumber(value: id), forKey: "objectID")
            coder.encode(id == 1, forKey: "isApplicationElement"); coder.encode(true, forKey: "didPopuldateAppInfo")
            coder.encode(nil as NSObject?, forKey: "rawElementData"); coder.encode(nil as NSObject?, forKey: "bridgeDelegateToken")
        }
    }

    @objc(ADCAXWindowPlaceTestResponse)
    final class Response: NSObject, NSSecureCoding {
        static var supportsSecureCoding: Bool { true }
        let kind: UInt64
        let translation: Token?
        let result: NSObject?
        let error: Int
        init(kind: UInt64, translation: Token? = nil, result: NSObject? = nil, error: Int = 0) {
            self.kind = kind; self.translation = translation; self.result = result; self.error = error
        }
        required init?(coder: NSCoder) { return nil }
        func encode(with coder: NSCoder) {
            coder.encode(Int(kind), forKey: "associatedRequestType"); coder.encode(kind == 2 ? 52 : 0, forKey: "attribute")
            coder.encode(error, forKey: "error"); coder.encode(0, forKey: "notification")
            coder.encode(translation, forKey: "associatedTranslationObject"); coder.encode(result, forKey: "resultData")
        }
    }

    static func display(windowedApps: Bool = true) throws -> AccessibilityDisplay {
        var display = try AccessibilityDisplay(AccessibilityDisplayTests.data(scale: 2, bounds: [[0, 0], [1512, 2316]]))
        display.windowedApps = windowedApps
        return display
    }

    @Test func aTreePlacesTheWindowAndGivesItsFramesOnTheScreen() throws {
        let device = Device()
        let data = try DirectPhysicalAccessibility.capture(device: "fixture", resolved: UUID().uuidString, pid: nil,
            session: AccessibilitySession(transport: device), display: { try Self.display() })
        let tree = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let window = try #require((tree["applicationWindows"] as? [String: Any])?["42"] as? [String: Any])
        #expect(window["placed"] as? Bool == true && window["placedBy"] as? String == "hit-tests")
        let frame = try #require(window["frame"] as? [String: Any])
        #expect(frame["x"] as? Double == 191 && frame["y"] as? Double == 279 && frame["width"] as? Double == 375 && frame["height"] as? Double == 486)
        let nodes = try #require(tree["nodes"] as? [[String: Any]])
        let button = try #require(nodes.first { $0["identifier"] as? String == "fixture.button" })
        let buttonFrame = try #require(button["frame"] as? [String: Any])
        #expect(buttonFrame["x"] as? Double == 211 && buttonFrame["y"] as? Double == 309)
        // The place is measured once per command, not per snapshot.
        let measured = device.containerHits
        #expect(measured > 0 && measured < 120)
    }

    /// A `--pid` tree selects nothing, but the display it reads places the
    /// window as a foreground tree's is placed; before 2026-12-01 it marked
    /// the window unplaced.
    @Test func aPIDTreePlacesTheWindowToo() throws {
        let device = Device()
        let data = try DirectPhysicalAccessibility.capture(device: "fixture", resolved: UUID().uuidString, pid: 42,
            session: AccessibilitySession(transport: device), display: { try Self.display() })
        let tree = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect((tree["application"] as? [String: Any])?["selection"] as? String == "explicit-pid")
        let window = try #require((tree["applicationWindows"] as? [String: Any])?["42"] as? [String: Any])
        #expect(window["placed"] as? Bool == true && window["placedBy"] as? String == "hit-tests")
        let nodes = try #require(tree["nodes"] as? [[String: Any]])
        let button = try #require(nodes.first { $0["identifier"] as? String == "fixture.button" })
        let buttonFrame = try #require(button["frame"] as? [String: Any])
        #expect(buttonFrame["x"] as? Double == 211 && buttonFrame["y"] as? Double == 309)
    }

    /// A `--pid` wait places the window the same way, so its element is
    /// found at its place on the screen.
    @Test func aPIDWaitPlacesTheWindowToo() async throws {
        let device = Device()
        let wait = try AccessibilityWait(CoreDeviceInput(device: "fixture", operation: "wait-id",
                                                         operands: ["42", "fixture.button", "--until", "visible", "--timeout", "1"]))
        let data = try await wait.execute(device: "fixture", resolved: UUID().uuidString, session: AccessibilitySession(transport: device),
                                          display: { try Self.display() }, clock: ContinuousClock())
        let result = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(result["status"] as? String == "condition-met")
        #expect(device.containerHits > 0)
    }

    /// A window far from the display's centre takes many hit tests to find
    /// (in split view on the iPhone Duo, 2026-12-01, a tree failed with
    /// "frame budget exceeded" before each measuring hit added its own
    /// allowance): the session still answers the tree.
    @Test func aLongMeasurementStaysWithinTheSessionsBudget() throws {
        let device = Device()
        device.place = (381, 672)
        // A budget far below what the measurement reads (two frames a hit).
        var limits = AccessibilitySession.Limits.standard
        limits.frames = 60
        let data = try DirectPhysicalAccessibility.capture(device: "fixture", resolved: UUID().uuidString, pid: nil,
            session: AccessibilitySession(transport: device, limits: limits), display: { try Self.display() })
        let tree = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let frame = try #require(((tree["applicationWindows"] as? [String: Any])?["42"] as? [String: Any])?["frame"] as? [String: Any])
        #expect(frame["x"] as? Double == 381 && frame["y"] as? Double == 672)
        #expect(device.containerHits * 2 > limits.frames)
    }

    /// A press on the placed window's button hit-tests the button's place on
    /// the screen, its live frame moved as its snapshot frame was.
    @Test func aPressInAPlacedWindowReachesItsElement() throws {
        let device = Device()
        let press = try DirectAccessibilityAction(.init(device: "fixture", operation: "press-id", operands: ["42", "fixture.button"]))
        let data = try press.execute(session: AccessibilitySession(transport: device), display: { try Self.display() })
        let result = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(result["status"] as? String == "accepted")
        #expect(device.kinds.contains(7))
    }

    /// With another application in front (the device names it frontmost and
    /// it answers the display's centre), `--pid` names the application whose
    /// window is placed, and the press reaches its button (the human owner's
    /// word of 2026-12-01, "--pid on any window"); before, it was refused at
    /// `stage=select-process`. A window that is not placed is still refused.
    @Test func aPIDPressReachesAPlacedWindowBehindTheForegroundApplication() throws {
        let device = Device()
        device.frontmost = 7
        device.place = (381, 672)
        let press = try DirectAccessibilityAction(.init(device: "fixture", operation: "press-id", operands: ["42", "fixture.button"]))
        let data = try press.execute(session: AccessibilitySession(transport: device), display: { try Self.display() })
        let result = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(result["status"] as? String == "accepted")
        let application = try #require(result["application"] as? [String: Any])
        #expect(application["selection"] as? String == "explicit-pid-placed-window" && application["foregroundPid"] as? Int == 7)
        #expect(device.kinds.contains(7))

        let nowhere = Device()
        nowhere.frontmost = 7
        nowhere.place = nil
        let failure = try #require(throws: CommandFailure.self) {
            try press.execute(session: AccessibilitySession(transport: nowhere), display: { try Self.display() })
        }
        #expect(failure.description.contains("is not an application whose window is placed on the screen") && !nowhere.kinds.contains(7))
    }

    /// A window nowhere the hit tests find is not placed, and a press there
    /// is refused before its hit test with the window's sentence, on any
    /// device: the iPhone Duo's app beside the centre was refused with the
    /// bare error 8 before.
    @Test func anUnplacedWindowIsRefusedWithItsSentenceOnAnyDevice() throws {
        for windowedApps in [true, false] {
            let device = Device()
            device.place = nil
            let press = try DirectAccessibilityAction(.init(device: "fixture", operation: "press-id", operands: ["42", "fixture.button"]))
            let failure = try #require(throws: CommandFailure.self) {
                try press.execute(session: AccessibilitySession(transport: device), display: { try Self.display(windowedApps: windowedApps) })
            }
            #expect(failure.description.contains("The application is in a window whose place on the screen was not read"))
            #expect(!failure.description.contains("error 8") && !device.kinds.contains(7))
        }
    }

    /// A device whose frontmost application is off the display (a system
    /// process no hit reaches) beside the application's window at (381, 672),
    /// SpringBoard at the display's centre.
    static func offDisplayFrontmost() -> Device {
        let device = Device()
        device.frontmost = Device.offDisplay
        device.place = (381, 672)
        return device
    }

    /// A `--pid` press in a placed window skips the grid that asks whether
    /// the frontmost application off the centre is on the display (48 hits
    /// on the iPhone Duo, 2026-12-14), before the action and in its
    /// recheck: the recheck reads no root, and the grid's question is never
    /// answered.
    @Test func aPIDPressInAPlacedWindowSkipsTheOffDisplayGrid() throws {
        let full = Self.offDisplayFrontmost()
        let plain = AccessibilitySession(transport: full)
        try plain.start()
        _ = try plain.foregroundProcess(Self.display())
        plain.close()

        let device = Self.offDisplayFrontmost()
        let session = AccessibilitySession(transport: device)
        let press = try DirectAccessibilityAction(.init(device: "fixture", operation: "press-id", operands: ["42", "fixture.button"]))
        let data = try press.execute(session: session, display: { try Self.display() })
        let result = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(result["status"] as? String == "accepted")
        let application = try #require(result["application"] as? [String: Any])
        #expect(application["selection"] as? String == "explicit-pid-placed-window" && application["foregroundPid"] as? Int == 7)
        #expect(device.frontmostRequests == 2 && session.besidePlacedWindow == 42)
        #expect(session.lastFrontmostOnDisplay == nil)
        // The frontmost root and the centre's are read once, by the first
        // selection; the application's tree is read for its place there and
        // not again by the process choice.
        #expect(device.snapshotted.filter { $0 == Device.offDisplay }.count == 1)
        #expect(device.snapshotted.prefix(4) == [Device.offDisplay, 7, 42, 42] && device.snapshotted.dropFirst(4).allSatisfy { $0 == 42 })
        // The press's container hits are the window's place (what a `--pid`
        // tree sends for it, which selects nothing) and the centre hit of
        // each selection: none of the grid's 47 or so of a plain selection.
        let placing = Self.offDisplayFrontmost()
        _ = try DirectPhysicalAccessibility.capture(device: "fixture", resolved: UUID().uuidString, pid: 42,
            session: AccessibilitySession(transport: placing), display: { try Self.display() })
        #expect(full.containerHits >= 40)
        #expect(device.containerHits == placing.containerHits + 2)
    }

    /// Without `--pid`, and with a `--pid` whose window is not placed, the
    /// selection still asks the grid.
    @Test func theGridIsStillAskedWithoutAPlacedPIDWindow() throws {
        let device = Self.offDisplayFrontmost()
        let session = AccessibilitySession(transport: device)
        try session.start()
        #expect(try session.foregroundProcess(Self.display()).pid == 7)
        #expect(session.lastFrontmostOnDisplay == false && device.snapshotted.contains(Device.offDisplay))
        #expect(device.containerHits >= 40 && session.besidePlacedWindow == nil && !device.snapshotted.contains(42))
        session.close()

        let nowhere = Self.offDisplayFrontmost()
        nowhere.place = nil
        let unplaced = AccessibilitySession(transport: nowhere)
        let press = try DirectAccessibilityAction(.init(device: "fixture", operation: "press-id", operands: ["42", "fixture.button"]))
        let failure = try #require(throws: CommandFailure.self) {
            try press.execute(session: unplaced, display: { try Self.display() })
        }
        #expect(failure.description.contains("is not an application whose window is placed on the screen") && !nowhere.kinds.contains(7))
        #expect(unplaced.lastFrontmostOnDisplay == false && unplaced.besidePlacedWindow == nil)
    }

    /// The recheck beside a placed window compares answers of one kind, and
    /// refuses before the press when the display-centre process changed, or
    /// the application the device names frontmost did.
    @Test func theRecheckBesideAPlacedWindowRefusesAChangedSelection() throws {
        let press = try DirectAccessibilityAction(.init(device: "fixture", operation: "press-id", operands: ["42", "fixture.button"]))
        let centre = Self.offDisplayFrontmost()
        centre.centreOnRecheck = 55
        let moved = try #require(throws: CommandFailure.self) {
            try press.execute(session: AccessibilitySession(transport: centre), display: { try Self.display() })
        }
        #expect(moved.code == .preconditionChanged && moved.inputSent == .none)
        #expect(moved.description.contains("foreground process changed") && moved.description.contains("stage=application/display-recheck"))
        #expect(!centre.kinds.contains(7))

        let frontmost = Self.offDisplayFrontmost()
        frontmost.frontmostOnRecheck = 55
        let named = try #require(throws: CommandFailure.self) {
            try press.execute(session: AccessibilitySession(transport: frontmost), display: { try Self.display() })
        }
        #expect(named.code == .preconditionChanged && named.inputSent == .none)
        #expect(named.description.contains("the application the device names frontmost changed (pid 99, now 55)"))
        #expect(named.description.contains("stage=application/display-recheck") && !frontmost.kinds.contains(7))
    }

    /// A tree refused at its last recheck ends its reason with one period,
    /// not two (a simulator's tree printed "no tree returned.." before).
    @Test func aTreeRefusalEndsItsReasonWithOnePeriod() throws {
        final class Reads: @unchecked Sendable { var count = 0 }
        let reads = Reads()
        let failure = try #require(throws: CommandFailure.self) {
            try DirectPhysicalAccessibility.capture(device: "fixture", resolved: UUID().uuidString, pid: nil,
                session: AccessibilitySession(transport: Device()), display: {
                    reads.count += 1
                    guard reads.count > 1 else { return try Self.display() }
                    return try AccessibilityDisplay(AccessibilityDisplayTests.data(scale: 2, bounds: [[0, 0], [2316, 1512]]))
                })
        }
        #expect(failure.description.contains("Display geometry/orientation changed during observation; no tree returned. "))
        #expect(!failure.description.contains(".."))
    }
}
