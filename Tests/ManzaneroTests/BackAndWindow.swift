import Foundation
import MCP
import Testing
@testable import Manzanero

/// `back` and `window`: parsing, what each sends and to what, the refusals
/// before anything is sent, the plans, and the MCP tools.
@Suite(.cleansLeaseDirectories)
struct BackAndWindowTests {
    typealias Value = AccessibilityArchiveValue
    typealias Fixture = TapIfHiddenTests.Session
    static let simulator = TapIfHiddenTests.simulator
    static let device = TapIfHiddenTests.device
    static let bundle = "com.example.fixture"

    /// One application (pid 42, bundle `bundle`) on a 375 x 812 phone
    /// display. Its tree is `screen` until an action is taken, then `after`.
    /// Element hit tests answer by the point's height (`elements`), a
    /// container hit `container`.
    final class Session: AccessibilityExchange {
        var screen: [Value] = [Fixture.record(3, pid: 42, attributes: ["2001": .string("Detail"), "2025": .boolean(true),
                                                                         "2003": Fixture.rect(0, 100, 375, 600)])]
        var after: [Value]? = []
        var placedWindow: ApplicationWindow?
        var container: (id: UInt64, pid: Int32)? = (3, 42)
        /// Element hits: an identifier and a pid for a point's rounded y.
        var elements: [Int: (id: UInt64, pid: Int32, identifier: String)] = [:]
        /// Element hits at the button's place before it answers.
        var buttonLate = 0
        var accepts = true
        var hits: [(x: Double, y: Double, container: Bool)] = []
        var actions: [(id: UInt64, action: AccessibilityRequest.Action)] = []
        var platform: AccessibilityPlatform { .physical }

        func start() throws {}
        func application(pid: Int32) throws -> AccessibilityRequest.Token { try AccessibilityResponse.token(Fixture.token(1, pid: pid)) }
        func foregroundProcess(_ display: AccessibilityDisplay) throws -> AccessibilityRequest.Token {
            try AccessibilityResponse.token(Fixture.token(5, pid: 42))
        }
        func hit(x: Double, y: Double) throws -> AccessibilityRequest.Token { throw CommandFailure(.internal, "unused", inputSent: .none) }
        func pointHit(x: Double, y: Double, container wanted: Bool) throws -> PointHit {
            hits.append((x, y, wanted))
            if wanted {
                guard let container else { return .refused(code: 8) }
                return .element(try AccessibilityResponse.token(Fixture.token(container.id, pid: container.pid)))
            }
            guard let answer = elements[Int(y.rounded())] else { return .refused(code: 8) }
            if answer.identifier.hasSuffix("-button"), buttonLate > 0 {
                buttonLate -= 1
                return .refused(code: 8)
            }
            return .element(try AccessibilityResponse.token(Fixture.token(answer.id, pid: answer.pid)))
        }
        func snapshot(_ token: AccessibilityRequest.Token) throws -> Value {
            let children = actions.isEmpty ? screen : (after ?? screen)
            return Fixture.record(1, pid: token.pid, attributes: ["2001": .string("App"), "2025": .boolean(true), "3003": .string(BackAndWindowTests.bundle)],
                                  children: children)
        }
        func attributes(_ attributes: [Int], of token: AccessibilityRequest.Token) throws -> Value {
            let identifier = elements.values.first { $0.id == token.objectID }?.identifier
            return .dictionary(identifier.map { ["25": .string($0)] } ?? [:])
        }
        func performAction(_ token: AccessibilityRequest.Token, action: AccessibilityRequest.Action, onSubmission: () -> Void) throws -> Bool {
            actions.append((token.objectID, action))
            return accepts
        }
        func window(pid: Int32) -> ApplicationWindow? { placedWindow }
        func close() -> AccessibilitySession.Cleanup { .notSubscribed }
    }

    static func phone() throws -> AccessibilityDisplay { try AccessibilityDisplay(AccessibilityDisplayTests.data()) }

    static func back(_ session: Session, _ operands: [String] = [],
                     display: () throws -> AccessibilityDisplay = phone) throws -> [String: Any] {
        let data = try AccessibilityBack(operands).execute(device: "fixture", resolved: "uuid", session: session, display: display, settle: {})
        return try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    static func window(_ session: Session, _ operands: [String] = ["zoom"], pauses: Box = Box()) throws -> [String: Any] {
        let data = try WindowControl(operands).execute(device: "fixture", resolved: "uuid", session: session, display: phone,
                                                        pause: { pauses.values.append($0) })
        return try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    final class Box { var values: [Double] = [] }

    static func alert(title: String) -> Value {
        Fixture.record(7, pid: 42, attributes: ["2001": .string(title), "2025": .boolean(true), "5003": .string("_UIAlertControllerPhoneTVMacView"),
                                                "2003": Fixture.rect(41, 388, 320, 126)],
                       children: [Fixture.record(8, pid: 42, attributes: ["2001": .string("OK"), "2025": .boolean(true), "2004": .unsigned(1)])])
    }

    // MARK: back

    @Test func backParsesAnOptionalPidAndTakesTheLease() throws {
        #expect(try AccessibilityBack([]).pid == nil && AccessibilityBack(["42"]).pid == 42)
        for bad in [["0"], ["x"], ["1", "2"]] {
            #expect((#expect(throws: CommandFailure.self) { _ = try AccessibilityBack(bad) })?.code == .usage, "\(bad)")
        }
        let physical = try CLI.invocation(["back", "--pid", "42", "--device", Self.device]).request
        #expect(physical == .physicalInput(try CoreDeviceInput.validated(device: Self.device, operation: "back", operands: ["42"])))
        let simulated = try CLI.invocation(["back", "--simulator", Self.simulator]).request
        for request in [physical, simulated] {
            #expect(!request.isReadOnly && request.signalContext != nil && request.addressed?.operation == "back")
        }
        #expect(!CommandService.nativeObservations.contains("back") && !CommandService.observationOperations.contains("back"))
    }

    @Test func backSendsEscapeToWhatIsOnTopAtTheCentreAndSaysTheScreenChanged() throws {
        let session = Session()
        let result = try Self.back(session)
        // One container hit at the display's centre (375 x 812), then escape there.
        #expect(session.hits.count == 1 && session.hits[0].container && session.hits[0].x == 187.5 && session.hits[0].y == 406)
        #expect(session.actions.count == 1 && session.actions[0].id == 3 && session.actions[0].action == .escape)
        #expect(AccessibilityRequest.Action.escape.rawValue == 2)
        #expect(result["status"] as? String == "went-back" && result["screenChanged"] as? Bool == true && result["accepted"] as? Bool == true)
        #expect((result["target"] as? [String: Any])?["handle"] as? String == "ax:42:3")
        #expect((result["application"] as? [String: Any])?["pid"] as? Int == 42)
    }

    @Test func backAcceptedWithoutAChangeSaysSo() throws {
        let session = Session()
        session.after = nil
        let result = try Self.back(session)
        #expect(result["status"] as? String == "accepted-no-change" && result["screenChanged"] as? Bool == false)
        #expect((result["note"] as? String)?.contains("did not change") == true)
    }

    @Test func backRefusesAnAlertInFrontBeforeAnythingIsSent() throws {
        let session = Session()
        session.screen.append(Self.alert(title: "Delete it?"))
        let failure = try #require(throws: CommandFailure.self) { try Self.back(session) }
        #expect(failure.code == .targetUnresolved && failure.inputSent == .none)
        #expect(failure.description.contains("An alert is in front (\"Delete it?\")") && failure.description.contains("press --label"))
        #expect(session.actions.isEmpty && session.hits.isEmpty)
        // A hidden alert view does not count.
        let hidden = Session()
        hidden.screen.append(Fixture.record(7, pid: 42, attributes: ["2025": .boolean(false), "5004": .string("_UIAlertControllerView")]))
        #expect(try Self.back(hidden)["status"] as? String == "went-back")
    }

    @Test func backFailsWhenNothingTakesTheEscape() throws {
        let session = Session()
        session.accepts = false
        let failure = try #require(throws: CommandFailure.self) { try Self.back(session) }
        #expect(failure.code == .targetUnresolved && failure.description.hasPrefix("Nothing went back") && session.actions.count == 1)
    }

    @Test func backRefusesAnotherProcessOrNothingAtTheCentre() throws {
        let overlay = Session()
        overlay.container = (9, 77)
        let other = try #require(throws: CommandFailure.self) { try Self.back(overlay) }
        #expect(other.inputSent == .none && other.description.contains("another process (pid 77)") && overlay.actions.isEmpty)
        let empty = Session()
        empty.container = nil
        let refused = try #require(throws: CommandFailure.self) { try Self.back(empty) }
        #expect(refused.inputSent == .none && refused.description.contains("was refused") && empty.actions.isEmpty)
        // A host answering the container hit while the element hit names
        // another process too is still refused, after both hits.
        overlay.elements[406] = (10, 77, "x")
        _ = try #require(throws: CommandFailure.self) { try Self.back(overlay) }
        #expect(overlay.actions.isEmpty && overlay.hits.suffix(2).map(\.container) == [true, false])
    }

    @Test func backTakesTheApplicationsElementWhenAHostAnswersTheContainerHit() throws {
        // watchOS's Carousel answers the container hit over the app it shows.
        let session = Session()
        session.container = (9, 77)
        session.elements[406] = (5, 42, "row")
        let result = try Self.back(session)
        #expect(session.hits.map(\.container) == [true, false] && session.hits[1].x == 187.5 && session.hits[1].y == 406)
        #expect(session.actions.count == 1 && session.actions[0].id == 5 && session.actions[0].action == .escape)
        let target = try #require(result["target"] as? [String: Any])
        #expect(target["found"] as? String == "element hit test at the centre" && target["handle"] as? String == "ax:42:5")
    }

    @Test func backUsesAPlacedWindowsCentreAndRefusesAnUnplacedOne() throws {
        let windowed = Session()
        windowed.placedWindow = .placed(.init(x: 100, y: 200, width: 300, height: 400))
        let result = try Self.back(windowed)
        #expect(windowed.hits[0].x == 250 && windowed.hits[0].y == 400 && result["applicationWindow"] != nil)
        let unplaced = Session()
        unplaced.placedWindow = .unplaced(ApplicationWindow.deviceReason)
        let failure = try #require(throws: CommandFailure.self) { try Self.back(unplaced) }
        #expect(failure.inputSent == .none && unplaced.hits.isEmpty && unplaced.actions.isEmpty)
    }

    @Test func backAndWindowAreRefusedOnAFocusDrivenDisplay() throws {
        let tv = { AccessibilityDisplay(bounds: .init(x: 0, y: 0, width: 1920, height: 1080), displayId: 1, pointScale: 1, orientation: "rot0", focusDriven: true) }
        let session = Session()
        let back = try #require(throws: CommandFailure.self) { try Self.back(session, display: tv) }
        #expect(back.code == .usage && back.description.contains("remote menu"))
        let window = try #require(throws: CommandFailure.self) {
            try WindowControl(["zoom"]).execute(device: "f", resolved: "u", session: session, display: tv, pause: { _ in })
        }
        #expect(window.code == .usage && session.hits.isEmpty && session.actions.isEmpty)
    }

    // MARK: window

    /// A window at (100, 200) whose pill answers 43 points below its top
    /// (under the status bar) and whose Zoom button answers beside it.
    static func windowed(pillDrop: Double = 43, pillIdentifier: String = WindowControl.pillIdentifier(bundle)) -> Session {
        let session = Session()
        session.placedWindow = .placed(.init(x: 100, y: 200, width: 375, height: 486))
        let y = Int((200 + pillDrop).rounded())
        session.elements[232] = (20, 42, "probe.title")
        session.elements[y] = (21, 9, pillIdentifier)
        return session
    }

    @Test func windowParsesTheButtonAndAnOptionalPid() throws {
        #expect(try WindowControl(["close", "42"]).button == .close && WindowControl(["minimize"]).pid == nil)
        for bad in [[], ["up"], ["zoom", "0"], ["zoom", "1", "2"]] {
            #expect((#expect(throws: CommandFailure.self) { _ = try WindowControl(bad) })?.code == .usage, "\(bad)")
        }
        let request = try CLI.invocation(["window", "zoom", "--simulator", Self.simulator]).request
        #expect(!request.isReadOnly && request.signalContext != nil && request.addressed?.operation == "window")
        #expect(WindowControl.Button.allCases.map(\.identifier) == ["Zoom-button", "Minimize-button", "Close-button"] + Array(repeating: "Zoom-button", count: 9))
    }

    @Test func windowPressesThePillAndThenTheNamedButtonFoundByHits() throws {
        let session = Self.windowed()
        let pauses = Box()
        // The pill and the button share a row (y 243), so this session tells
        // them apart by x, and the button answers only once the pill is pressed.
        final class Sequenced: AccessibilityExchange {
            let base: Session
            var opened = false
            init(_ base: Session) { self.base = base }
            var platform: AccessibilityPlatform { .physical }
            func start() throws {}
            func application(pid: Int32) throws -> AccessibilityRequest.Token { try base.application(pid: pid) }
            func foregroundProcess(_ display: AccessibilityDisplay) throws -> AccessibilityRequest.Token { try base.foregroundProcess(display) }
            func hit(x: Double, y: Double) throws -> AccessibilityRequest.Token { try base.hit(x: x, y: y) }
            func pointHit(x: Double, y: Double, container: Bool) throws -> PointHit {
                base.hits.append((x, y, container))
                if Int(y.rounded()) == 232 { return .element(try AccessibilityResponse.token(Fixture.token(20, pid: 42))) }
                guard Int(y.rounded()) == 243 else { return .refused(code: 8) }
                if x == 141.5 { return .element(try AccessibilityResponse.token(Fixture.token(21, pid: 9))) }
                if opened, x == 203.5 { return .element(try AccessibilityResponse.token(Fixture.token(22, pid: 9))) }
                return .refused(code: 8)
            }
            func snapshot(_ token: AccessibilityRequest.Token) throws -> Value { try base.snapshot(token) }
            func attributes(_ attributes: [Int], of token: AccessibilityRequest.Token) throws -> Value {
                let names: [UInt64: String] = [20: "probe.title", 21: WindowControl.pillIdentifier(BackAndWindowTests.bundle), 22: "Zoom-button"]
                return .dictionary(names[token.objectID].map { ["25": .string($0)] } ?? [:])
            }
            func performAction(_ token: AccessibilityRequest.Token, action: AccessibilityRequest.Action, onSubmission: () -> Void) throws -> Bool {
                base.actions.append((token.objectID, action))
                if token.objectID == 21 { opened = true }
                return true
            }
            func window(pid: Int32) -> ApplicationWindow? { base.placedWindow }
            func close() -> AccessibilitySession.Cleanup { .notSubscribed }
        }
        let sequenced = Sequenced(session)
        let data = try WindowControl(["zoom"]).execute(device: "fixture", resolved: "uuid", session: sequenced, display: Self.phone,
                                                        pause: { pauses.values.append($0) })
        let result = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        // The column 41.5 points in: 232 answered the app's own title, 243 the pill.
        #expect(session.hits.prefix(2).map(\.y) == [232, 243] && session.hits.prefix(2).allSatisfy { $0.x == 141.5 && !$0.container })
        // The pill, then Zoom (103.5 in) at the pill's height, both pressed.
        #expect(session.actions.map(\.id) == [21, 22] && session.actions.allSatisfy { $0.action == .press })
        #expect(session.hits.last?.x == 203.5 && session.hits.last?.y == 243)
        #expect(pauses.values.first == WindowControl.openPause)
        #expect(result["status"] as? String == "accepted" && result["effectVerified"] as? Bool == false && result["button"] as? String == "zoom")
        let pressed = try #require(result["pressed"] as? [[String: Any]])
        #expect(pressed.map { $0["identifier"] as? String } == ["window-controls:\(Self.bundle)", "Zoom-button"])
        #expect((result["application"] as? [String: Any])?["bundleIdentifier"] as? String == Self.bundle)
    }

    @Test func windowRefusesAFullScreenOrUnplacedApplicationBeforeAnyHit() throws {
        let full = Session()
        let failure = try #require(throws: CommandFailure.self) { try Self.window(full) }
        #expect(failure.inputSent == .none && failure.description.contains("fills the screen") && full.hits.isEmpty)
        // Every button but zoom is refused on an unplaced window before any hit.
        for button in WindowControl.Button.allCases where button != .zoom {
            let unplaced = Session()
            unplaced.placedWindow = .unplaced(ApplicationWindow.deviceReason)
            let refusal = try #require(throws: CommandFailure.self) { try Self.window(unplaced, [button.rawValue]) }
            #expect(refusal.inputSent == .none && refusal.description.contains("window zoom, which looks for the window's controls"), "\(button)")
            #expect(unplaced.hits.isEmpty && unplaced.actions.isEmpty, "\(button)")
        }
    }

    /// An application whose window was not placed, with its pill 41 x 22
    /// points at (20, 43) as a left tile's is on an iPad mini simulator
    /// (2026-12-04), and Zoom beside it once the pill is pressed.
    final class Unplaced: AccessibilityExchange {
        let base = Session()
        var pill: (x: Double, y: Double, width: Double, height: Double)? = (20, 43, 41, 22)
        var pillIdentifier = WindowControl.pillIdentifier(BackAndWindowTests.bundle)
        var opened = false
        /// An element of the application (pid 42) and where it is drawn on the screen.
        var element: (id: UInt64, x: Double, y: Double, width: Double, height: Double)?
        init() {
            base.placedWindow = .unplaced("hit tests found no region of the application with the size of one of its windows")
            // No element of pid 42 under the root, so the tree reads for any --pid.
            base.screen = []
        }
        var platform: AccessibilityPlatform { .physical }
        var placesWindows: Bool { true }
        func start() throws {}
        func application(pid: Int32) throws -> AccessibilityRequest.Token { try base.application(pid: pid) }
        func foregroundProcess(_ display: AccessibilityDisplay) throws -> AccessibilityRequest.Token { try base.foregroundProcess(display) }
        func hit(x: Double, y: Double) throws -> AccessibilityRequest.Token { try base.hit(x: x, y: y) }
        func pointHit(x: Double, y: Double, container: Bool) throws -> PointHit {
            base.hits.append((x, y, container))
            if let element, !container, x >= element.x, x < element.x + element.width, y >= element.y, y < element.y + element.height {
                return .element(try AccessibilityResponse.token(Fixture.token(element.id, pid: 42)))
            }
            guard let pill else { return .refused(code: 8) }
            if x >= pill.x, x < pill.x + pill.width, y >= pill.y, y < pill.y + pill.height {
                return .element(try AccessibilityResponse.token(Fixture.token(21, pid: 9)))
            }
            // Zoom, 62 points right of the pill's centre, once the pill is open.
            if opened, abs(x - (pill.x + pill.width / 2 + 62)) < 10, abs(y - (pill.y + pill.height / 2)) < 10 {
                return .element(try AccessibilityResponse.token(Fixture.token(22, pid: 9)))
            }
            return .refused(code: 8)
        }
        func snapshot(_ token: AccessibilityRequest.Token) throws -> Value { try base.snapshot(token) }
        func attributes(_ attributes: [Int], of token: AccessibilityRequest.Token) throws -> Value {
            let names: [UInt64: String] = [21: pillIdentifier, 22: "Zoom-button"]
            return .dictionary(names[token.objectID].map { ["25": .string($0)] } ?? [:])
        }
        func performAction(_ token: AccessibilityRequest.Token, action: AccessibilityRequest.Action, onSubmission: () -> Void) throws -> Bool {
            base.actions.append((token.objectID, action))
            if token.objectID == 21 { opened = true }
            return true
        }
        func window(pid: Int32) -> ApplicationWindow? { base.placedWindow }
        func close() -> AccessibilitySession.Cleanup { .notSubscribed }
    }

    /// `window zoom` on a window whose place was not read finds its pill
    /// along the screen's top band, measures the pill's centre by hit tests
    /// and presses it and Zoom (the human owner's decision of 2026-12-04; an
    /// iPad simulator the same day, a Files window the card did not place).
    @Test func zoomFindsAnUnplacedWindowsPillAlongTheScreensTop() throws {
        let session = Unplaced()
        let data = try WindowControl(["zoom"]).execute(device: "fixture", resolved: "uuid", session: session, display: Self.phone, pause: { _ in })
        let result = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(session.base.actions.map(\.id) == [21, 22] && session.base.actions.allSatisfy { $0.action == .press })
        #expect(session.base.hits.allSatisfy { !$0.container })
        let pressed = try #require(result["pressed"] as? [[String: Any]])
        #expect(pressed.map { $0["identifier"] as? String } == ["window-controls:\(Self.bundle)", "Zoom-button"])
        // The pill's centre, (40.5, 54), to half a point, and Zoom 62 points right of it.
        let points = pressed.compactMap { $0["point"] as? [String: Double] }
        #expect(abs((points.first?["x"] ?? 0) - 40.5) <= 0.5 && abs((points.first?["y"] ?? 0) - 54) <= 0.5)
        #expect(abs((points.last?["x"] ?? 0) - 102.5) <= 0.5)
        let window = try #require(result["applicationWindow"] as? [String: Any])
        #expect(window["placed"] as? Bool == false && window["controlsFoundBy"] as? String == "top-band-search")
        // The first row is searched first, so a tiled window's pill takes a few hits.
        #expect(session.base.hits.count < 45, "\(session.base.hits.count) hits")
    }

    /// An unplaced window whose pill is not in the screen's top band (a
    /// window in the middle of the screen over another of the same
    /// application) is found from the application's own elements: one that
    /// answers a hit test at its place gives the window's top-left corner,
    /// and the pill is looked for where a placed window's is (the human
    /// owner's decision of 2026-12-05).
    @Test func zoomFindsAnUnplacedWindowsPillFromItsOwnElementsBelowTheTopBand() throws {
        let session = Unplaced()
        // The window is at (120, 300): its element at (30, 100) is drawn at (150, 400).
        session.base.screen = [Fixture.record(7, pid: 42, attributes: ["2001": .string("Row"), "2025": .boolean(true),
                                                                         "2003": Fixture.rect(30, 100, 200, 60)])]
        session.element = (7, 150, 400, 200, 60)
        session.pill = (141, 321, 41, 22)
        let data = try WindowControl(["zoom"]).execute(device: "fixture", resolved: "uuid", session: session, display: Self.phone, pause: { _ in })
        let result = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(session.base.actions.map(\.id) == [21, 22] && session.base.actions.allSatisfy { $0.action == .press })
        let window = try #require(result["applicationWindow"] as? [String: Any])
        #expect(window["placed"] as? Bool == false && window["controlsFoundBy"] as? String == "element-origin")
        let points = (try #require(result["pressed"] as? [[String: Any]])).compactMap { $0["point"] as? [String: Double] }
        #expect(points.first?["x"] == 161.5 && points.last?["x"] == 223.5)
        // An element whose drawn size is not its frame's gives no corner: the top band is searched.
        let cut = Unplaced()
        cut.base.screen = session.base.screen
        cut.element = (7, 150, 400, 120, 60)
        let other = try WindowControl(["zoom"]).execute(device: "fixture", resolved: "uuid", session: cut, display: Self.phone, pause: { _ in })
        let found = try #require((JSONSerialization.jsonObject(with: other) as? [String: Any])?["applicationWindow"] as? [String: Any])
        #expect(found["controlsFoundBy"] as? String == "top-band-search")
    }

    /// `window zoom --pid` names an application whose window is not placed
    /// and that is not the foreground one (the human owner's word of
    /// 2026-12-05); every other button keeps `--pid`'s rule and is refused
    /// before any hit test.
    @Test func zoomAloneTakesThePidOfAnUnplacedWindowsApplication() throws {
        let session = Unplaced()
        let data = try WindowControl(["zoom", "77"]).execute(device: "fixture", resolved: "uuid", session: session, display: Self.phone, pause: { _ in })
        let result = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let application = try #require(result["application"] as? [String: Any])
        #expect(application["pid"] as? Int == 77 && application["selection"] as? String == "explicit-pid-unplaced-window")
        #expect(application["foregroundPid"] as? Int == 42 && application["hostedPid"] == nil)
        #expect(session.base.actions.map(\.id) == [21, 22])
        for button in ["minimize", "close", "left"] {
            let other = Unplaced()
            let refusal = try #require(throws: CommandFailure.self) {
                try WindowControl([button, "77"]).execute(device: "fixture", resolved: "uuid", session: other, display: Self.phone, pause: { _ in })
            }
            #expect(refusal.inputSent == .none && refusal.description.contains("not an application whose window is placed"), "\(button)")
            #expect(other.base.hits.isEmpty && other.base.actions.isEmpty, "\(button)")
        }
    }

    @Test func zoomOnAnUnplacedWindowPressesNothingWithoutItsOwnPill() throws {
        // No pill in the top band: every row is searched and nothing is pressed.
        let none = Unplaced()
        none.pill = nil
        let failure = try #require(throws: CommandFailure.self) {
            try WindowControl(["zoom"]).execute(device: "fixture", resolved: "uuid", session: none, display: Self.phone, pause: { _ in })
        }
        #expect(failure.code == .targetUnresolved && failure.inputSent == .none && failure.description.contains("top band"))
        #expect(none.base.actions.isEmpty && Set(none.base.hits.map(\.y)) == Set(WindowControl.bandRows))
        // Another application's pill there is not pressed.
        let other = Unplaced()
        other.pillIdentifier = "window-controls:com.example.other"
        _ = try #require(throws: CommandFailure.self) {
            try WindowControl(["zoom"]).execute(device: "fixture", resolved: "uuid", session: other, display: Self.phone, pause: { _ in })
        }
        #expect(other.base.actions.isEmpty)
    }

    @Test func windowPressesNothingWhenNoPillOrAnotherApplicationsPillAnswers() throws {
        let none = Session()
        none.placedWindow = .placed(.init(x: 100, y: 200, width: 375, height: 486))
        let failure = try #require(throws: CommandFailure.self) { try Self.window(none) }
        #expect(failure.code == .targetUnresolved && failure.inputSent == .none && failure.description.contains("hides the status bar"))
        #expect(none.hits.map(\.y) == WindowControl.pillDrops.map { 200 + $0 } && none.actions.isEmpty)
        let other = Self.windowed(pillIdentifier: "window-controls:com.example.other")
        _ = try #require(throws: CommandFailure.self) { try Self.window(other) }
        #expect(other.actions.isEmpty)
    }

    @Test func aButtonThatNeverAnswersAfterThePillIsAnUnknownOutcome() throws {
        let session = Self.windowed(pillDrop: 32)
        let pauses = Box()
        let failure = try #require(throws: CommandFailure.self) { try Self.window(session, ["close"], pauses: pauses) }
        #expect(failure.code == .inputOutcomeUnknown && failure.inputSent == .possible && failure.description.contains("Close-button did not answer"))
        #expect(session.actions.count == 1 && pauses.values == [WindowControl.openPause] + Array(repeating: WindowControl.buttonGap, count: WindowControl.buttonLooks - 1))
    }

    // MARK: tiling

    /// A window at (100, 200) on the phone display: its pill (id 21) answers
    /// at (141.5, 243), its Zoom button (22) at (203.5, 243) once the pill is
    /// pressed, and the tiling menu's items once Zoom has been sent the
    /// show-menu action. Items are elements of `menuPid`, 53.5 x 51.5, four
    /// to a row from x 113, each row's top in `rowTops` (ids 100 + 10 x row
    /// + column, labels in English for the receipt only). A section title
    /// (184 x 14.5) answers between the button and the first row.
    final class TileSession: AccessibilityExchange {
        let base = Session()
        var rowTops: [Double] = [299.5, 378.5]
        var menuPid: Int32 = 9
        var titleY: ClosedRange<Double>? = 283...297
        /// The wide item under the lower row (id 95, 224 x 38 from x 108).
        var wideTop: Double? = 439
        /// Live frames in the panel's portrait points, as a landscape
        /// interface gives them: width and height changed over.
        var turned = false
        /// The window's left edge: the pill answers 41.5 points in from it.
        var originX = 100.0
        /// Whether Zoom answers at its place for a window moved by `originX`.
        var zoomAnswers = false
        var pillOpen = false
        var menuOpen = false
        static let labels = [["Left", "Right", "Top", "Bottom"], ["Fill", "Left and Right", "Arrange thirds", "Quarters"]]
        init() { base.placedWindow = .placed(.init(x: 100, y: 200, width: 375, height: 486)) }
        var platform: AccessibilityPlatform { .physical }
        func start() throws {}
        func application(pid: Int32) throws -> AccessibilityRequest.Token { try base.application(pid: pid) }
        func foregroundProcess(_ display: AccessibilityDisplay) throws -> AccessibilityRequest.Token { try base.foregroundProcess(display) }
        func hit(x: Double, y: Double) throws -> AccessibilityRequest.Token { try base.hit(x: x, y: y) }
        func item(x: Double, y: Double) -> (id: UInt64, frame: (Double, Double, Double, Double))? {
            guard menuOpen else { return nil }
            for (row, top) in rowTops.enumerated() where y >= top && y <= top + 51.5 {
                let column = Int(((x - 113) / 53.5).rounded(.down))
                guard x >= 113, (0..<4).contains(column) else { return nil }
                return (UInt64(100 + 10 * row + column), (113 + Double(column) * 53.5, top, 53.5, 51.5))
            }
            return nil
        }
        func pointHit(x: Double, y: Double, container: Bool) throws -> PointHit {
            base.hits.append((x, y, container))
            if Int(y.rounded()) == 243, x == originX + 41.5 { return .element(try AccessibilityResponse.token(Fixture.token(21, pid: 9))) }
            if Int(y.rounded()) == 243, x == originX + 103.5, pillOpen, originX == 100 || zoomAnswers {
                return .element(try AccessibilityResponse.token(Fixture.token(22, pid: 9)))
            }
            if let found = item(x: x, y: y) { return .element(try AccessibilityResponse.token(Fixture.token(found.id, pid: menuPid))) }
            if menuOpen, let wideTop, y >= wideTop, y <= wideTop + 38, x >= 108, x <= 332 {
                return .element(try AccessibilityResponse.token(Fixture.token(95, pid: menuPid)))
            }
            if menuOpen, let titleY, titleY.contains(y) { return .element(try AccessibilityResponse.token(Fixture.token(90, pid: menuPid))) }
            return .refused(code: 8)
        }
        func snapshot(_ token: AccessibilityRequest.Token) throws -> Value { try base.snapshot(token) }
        func attributes(_ attributes: [Int], of token: AccessibilityRequest.Token) throws -> Value {
            switch token.objectID {
            case 21: return .dictionary(["25": .string(WindowControl.pillIdentifier(BackAndWindowTests.bundle))])
            case 22: return .dictionary(["25": .string("Zoom-button")])
            case 90: return .dictionary(["3": .string("Move & Resize"), "21": Fixture.rect(113, 283, 184, 14.5)])
            case 95: return .dictionary(["3": .string("Enter Slide Over"),
                                         "21": turned ? Fixture.rect(wideTop ?? 0, 108, 38, 224) : Fixture.rect(108, wideTop ?? 0, 224, 38)])
            case let id where id >= 100:
                let row = Int(id - 100) / 10, column = Int(id - 100) % 10
                return .dictionary(["3": .string(Self.labels[row][column]),
                                    "21": turned ? Fixture.rect(rowTops[row], 113 + Double(column) * 53.5, 51.5, 53.5)
                                        : Fixture.rect(113 + Double(column) * 53.5, rowTops[row], 53.5, 51.5)])
            default: return .dictionary([:])
            }
        }
        func performAction(_ token: AccessibilityRequest.Token, action: AccessibilityRequest.Action, onSubmission: () -> Void) throws -> Bool {
            base.actions.append((token.objectID, action))
            if token.objectID == 21 { pillOpen = true }
            if token.objectID == 22, action == .showContextMenu { menuOpen = true }
            return true
        }
        func window(pid: Int32) -> ApplicationWindow? { base.placedWindow }
        func close() -> AccessibilitySession.Cleanup { .notSubscribed }
    }

    static func tile(_ session: TileSession, _ side: String) throws -> [String: Any] {
        let data = try WindowControl([side]).execute(device: "fixture", resolved: "uuid", session: session, display: phone, pause: { _ in })
        return try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    @Test func tilesParseToZoomAndAPlaceInTheMoveAndResizeRow() throws {
        #expect(try ["left", "right", "top", "bottom"].map { try WindowControl([$0]).button.tileIndex } == [0, 1, 2, 3])
        #expect(try WindowControl(["top", "42"]).button.identifier == "Zoom-button" && WindowControl(["zoom"]).button.tileIndex == nil)
        // The rest of Zoom's menu (the human owner's "do all tiles", 2026-12-05).
        #expect(try ["fill", "halves", "thirds", "quarters"].map { try WindowControl([$0]).button.menuPlace }
                == (0..<4).map { .item(row: 1, index: $0) })
        #expect(try WindowControl(["slide-over"]).button.menuPlace == .slideOver && WindowControl(["fill"]).button.tileIndex == nil)
        let failure = try #require(throws: CommandFailure.self) { try WindowControl(["fifths"]) }
        #expect(failure.code == .usage && failure.description.contains("quarters or slide-over"))
    }

    @Test func theFillAndArrangeRowIsTheLowerOneAndItsItemIsPressedByPlace() throws {
        for (name, index) in [("fill", 0), ("halves", 1), ("thirds", 2), ("quarters", 3)] {
            let session = TileSession()
            let result = try Self.tile(session, name)
            #expect(session.base.actions.map(\.id) == [21, 22, UInt64(110 + index)], "\(name)")
            #expect(session.base.actions.map(\.action) == [.press, .showContextMenu, .press], "\(name)")
            let pressed = try #require(result["pressed"] as? [[String: Any]])
            #expect(pressed[2]["indexFromLeft"] as? Int == index && pressed[2]["section"] as? String == "Fill & Arrange")
            #expect(pressed[2]["label"] as? String == TileSession.labels[1][index] && result["button"] as? String == name)
        }
        // Without the lower row nothing in the menu is pressed.
        let oneRow = TileSession()
        oneRow.rowTops = [299.5]
        let failure = try #require(throws: CommandFailure.self) { try Self.tile(oneRow, "fill") }
        #expect(failure.code == .inputOutcomeUnknown && failure.description.contains("Fill & Arrange row was not found"))
        #expect(oneRow.base.actions.map(\.id) == [21, 22])
    }

    @Test func slideOverPressesTheOneWideItemUnderTheRows() throws {
        let session = TileSession()
        let result = try Self.tile(session, "slide-over")
        #expect(session.base.actions.map(\.id) == [21, 22, 95])
        let pressed = try #require(result["pressed"] as? [[String: Any]])
        #expect(pressed[2]["section"] as? String == "Slide Over" && pressed[2]["label"] as? String == "Enter Slide Over")
        // In landscape the menu's live frames are in the panel's portrait
        // points: the wide item answers 38 x 224 and is still the one pressed.
        let turned = TileSession()
        turned.turned = true
        _ = try Self.tile(turned, "slide-over")
        #expect(turned.base.actions.map(\.id) == [21, 22, 95])
        // No wide item: an item of a row is never taken for it.
        let none = TileSession()
        none.wideTop = nil
        let failure = try #require(throws: CommandFailure.self) { try Self.tile(none, "slide-over") }
        #expect(failure.code == .inputOutcomeUnknown && failure.inputSent == .possible && failure.description.contains("wide item"))
        #expect(none.base.actions.map(\.id) == [21, 22])
    }

    /// A window so far past the screen's side edge that the menu's rows
    /// would be cut is refused before the pill is pressed (the human owner's
    /// decision of 2026-12-05): on an iPad simulator a tile from a window at
    /// x 558 of 756 had opened the menu, found three of four items and left
    /// it open.
    @Test func aMenuItemIsRefusedBeforeAnythingIsSentWhenTheMenuWouldBeCutByTheScreensEdge() throws {
        for name in ["left", "quarters", "slide-over"] {
            let session = TileSession()
            session.originX = 200
            session.base.placedWindow = .placed(.init(x: 200, y: 200, width: 375, height: 486))
            let failure = try #require(throws: CommandFailure.self) { try Self.tile(session, name) }
            #expect(failure.code == .targetUnresolved && failure.inputSent == .none, "\(name)")
            #expect(failure.description.contains("window zoom") && failure.description.contains("Nothing was sent"))
            #expect(session.base.actions.isEmpty)
        }
        #expect(WindowControl.cutMenuRefusal(windowX: 148, bounds: .init(x: 0, y: 0, width: 375, height: 812)) == nil)
        #expect(WindowControl.cutMenuRefusal(windowX: 149, bounds: .init(x: 0, y: 0, width: 375, height: 812)) != nil)
        #expect(WindowControl.cutMenuRefusal(windowX: -14, bounds: .init(x: 0, y: 0, width: 375, height: 812)) != nil)
        // Zoom itself needs no menu and is not refused there.
        let zoom = TileSession()
        zoom.originX = 200
        zoom.base.placedWindow = .placed(.init(x: 200, y: 200, width: 375, height: 486))
        zoom.zoomAnswers = true
        _ = try Self.tile(zoom, "zoom")
        #expect(zoom.base.actions.map(\.id) == [21, 22] && zoom.base.actions.allSatisfy { $0.action == .press })
    }

    @Test func aTileOpensZoomsMenuByAccessibilityAndPressesTheItemAtItsPlace() throws {
        for (side, index) in [("left", 0), ("right", 1), ("top", 2), ("bottom", 3)] {
            let session = TileSession()
            let result = try Self.tile(session, side)
            // The pill pressed, Zoom sent show-menu (never pressed), the row's item pressed.
            #expect(session.base.actions.map(\.id) == [21, 22, UInt64(100 + index)], "\(side)")
            #expect(session.base.actions.map(\.action) == [.press, .showContextMenu, .press], "\(side)")
            let pressed = try #require(result["pressed"] as? [[String: Any]])
            #expect(pressed[1]["action"] as? String == "show-context-menu")
            #expect(pressed[2]["indexFromLeft"] as? Int == index && pressed[2]["section"] as? String == "Move & Resize")
            #expect(pressed[2]["label"] as? String == TileSession.labels[0][index] && result["button"] as? String == side)
            // The section title and the lower row were passed over: no other item was pressed.
            #expect(session.base.actions.count == 3)
        }
    }

    @Test func aMenuThatOpensAboveTheButtonIsFoundUpward() throws {
        let session = TileSession()
        session.rowTops = [100, 179]
        session.titleY = nil
        _ = try Self.tile(session, "left")
        #expect(session.base.actions.map(\.id) == [21, 22, 100])
        // Down the column first, up to the reach, then upward.
        let column = session.base.hits.filter { $0.x == 203.5 && $0.y != 243 }.map(\.y)
        #expect(column.first == 267 && column.contains(219) && column.allSatisfy { $0 >= 243 - WindowControl.menuReach })
    }

    @Test func aMenuWhoseRowIsNotFoundIsAnUnknownOutcomeAndPressesNoItem() throws {
        let oneRow = TileSession()
        oneRow.rowTops = [299.5]
        let failure = try #require(throws: CommandFailure.self) { try Self.tile(oneRow, "right") }
        #expect(failure.code == .inputOutcomeUnknown && failure.inputSent == .possible && failure.description.contains("Move & Resize row was not found"))
        #expect(oneRow.base.actions.map(\.id) == [21, 22])
        // Items of another process than the controls' are not the menu's.
        let other = TileSession()
        other.menuPid = 77
        _ = try #require(throws: CommandFailure.self) { try Self.tile(other, "left") }
        #expect(other.base.actions.map(\.id) == [21, 22])
    }

    // MARK: plans and MCP

    @Test func dryRunsPlanWithoutContactingTheDeviceAndMCPCarriesThem() async throws {
        let service = CommandService(readinessQuery: { _ in Issue.record("Dry run queried a device"); return Data() })
        for target in [["--device", Self.device], ["--simulator", Self.simulator]] {
            let back = TapIfHiddenTests.object(try await service.run(["back"] + target, dryRun: true))
            #expect(back["operation"] as? String == "back" && (back["execution"] as? String)?.contains("alert") == true)
            let window = TapIfHiddenTests.object(try await service.run(["window", "minimize"] + target, dryRun: true))
            #expect(window["operation"] as? String == "window" && window["buttonIdentifier"] as? String == "Minimize-button")
            let tile = TapIfHiddenTests.object(try await service.run(["window", "bottom"] + target, dryRun: true))
            #expect((tile["menuItem"] as? [String: Any])?["indexFromLeft"] as? Int == 3 && (tile["execution"] as? String)?.contains("show-context-menu") == true)
        }
        let back = try #require(MCPTools.definitions.first { $0.name == "go_back" })
        #expect(!back.readOnly)
        #expect(try back.command(["device": .string(Self.device), "pid": 42]) == ["back", "--device=\(Self.device)", "--pid=42"])
        let window = try #require(MCPTools.definitions.first { $0.name == "window_control" })
        #expect(try window.command(["platform": "simulator", "device": .string(Self.simulator), "button": "close"])
                == ["window", "--simulator=\(Self.simulator)", "--", "close"])
        let batch = try BatchCommand(target: Target(platform: .simulator, identifier: Self.simulator), steps: [["window", "zoom"], ["back"]])
        #expect(batch.requests.count == 2 && !CommandRequest.batch(batch).isReadOnly)
    }
}
