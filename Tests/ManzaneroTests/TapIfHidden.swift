import Foundation
import MCP
import Testing
@testable import Manzanero

/// `press --tap-if-hidden`: its parsing, the read-only locate step, the
/// refusals, the point it computes, the receipt and the plan.
struct TapIfHiddenTests {
    typealias Value = AccessibilityArchiveValue
    static let simulator = "11111111-2222-3333-4444-555555555555"
    static let device = "00008110-000A11112222801E"

    /// One application (pid 42) with one target element. The hit test at
    /// the display's centre answers the application's process; at the
    /// target's centre it answers the target or, when `covered`, a map.
    final class Session: AccessibilityExchange {
        let pid: Int32 = 42
        var visible = false
        var covered = true
        var enabled = true
        var frame = (x: 10.0, y: 20.0, width: 30.0, height: 40.0)
        /// The application's root frame; nil gives it none.
        var window: (width: Double, height: Double)?
        var hits: [(x: Double, y: Double)] = []
        var actions = 0
        var platform: AccessibilityPlatform { .physical }

        static func token(_ id: UInt64, pid: Int32) -> Value {
            .object(className: "AXPTranslationObject", fields: ["pid": .signed(Int64(pid)), "objectID": .unsigned(id),
                "isApplicationElement": .boolean(id == 1), "didPopuldateAppInfo": .boolean(true),
                "rawElementData": .data(Data([0x91])), "bridgeDelegateToken": .null])
        }
        static func rect(_ x: Double, _ y: Double, _ width: Double, _ height: Double) -> Value {
            .object(className: "NSValue", fields: ["NS.rectval": .string("{{\(x), \(y)}, {\(width), \(height)}}")])
        }
        static func record(_ id: UInt64, pid: Int32, attributes: [String: Value], children: [Value] = []) -> Value {
            .dictionary(["UIAccessibilitySnapshotKeyElement": token(id, pid: pid),
                "UIAccessibilitySnapshotKeyAttributes": .dictionary(attributes),
                "UIAccessibilitySnapshotKeyChildren": .array(children),
                "UIAccessibilitySnapshotKeyChildrenCount": .unsigned(UInt64(children.count))])
        }
        var targetFrame: Value { Self.rect(frame.x, frame.y, frame.width, frame.height) }

        func start() throws {}
        func application(pid: Int32) throws -> AccessibilityRequest.Token { try AccessibilityResponse.token(Self.token(1, pid: pid)) }
        func foregroundProcess(_ display: AccessibilityDisplay) throws -> AccessibilityRequest.Token {
            try AccessibilityResponse.token(Self.token(5, pid: pid))
        }
        func hit(x: Double, y: Double) throws -> AccessibilityRequest.Token {
            hits.append((x, y))
            return try AccessibilityResponse.token(Self.token(covered ? 7 : 2, pid: pid))
        }
        func snapshot(_ token: AccessibilityRequest.Token) throws -> Value {
            let target = Self.record(2, pid: pid, attributes: ["2001": .string("Advance"), "5019": .string("fixture.control"),
                                                               "2003": targetFrame, "2025": .boolean(visible)])
            var root: [String: Value] = ["2001": .string("App"), "2025": .boolean(true)]
            if let window { root["2003"] = Self.rect(0, 0, window.width, window.height) }
            return Self.record(1, pid: pid, attributes: root, children: [target])
        }
        func attributes(_ attributes: [Int], of token: AccessibilityRequest.Token) throws -> Value {
            if attributes == [3, 21, 25] {
                return token.objectID == 7 ? .dictionary(["3": .string("Map"), "21": Self.rect(0, 0, 375, 812)])
                    : .dictionary(["3": .string("Advance"), "25": .string("fixture.control"), "21": targetFrame])
            }
            return .dictionary(["21": targetFrame, "25": .string("fixture.control"), "27": .boolean(enabled), "32": .boolean(visible)])
        }
        func performAction(_ token: AccessibilityRequest.Token, action: AccessibilityRequest.Action, onSubmission: () -> Void) throws -> Bool {
            actions += 1
            return true
        }
        func close() -> AccessibilitySession.Cleanup { .notSubscribed }
    }

    static func locate(_ operands: [String] = ["fixture.control"]) throws -> DirectAccessibilityAction {
        try DirectAccessibilityAction(CoreDeviceInput(device: "fixture", operation: "press-id", operands: operands + DirectAccessibilityAction.tapLocateOperands))
    }

    static func run(_ session: Session, orientation: String = "rot0") throws -> [String: Any] {
        let data = try locate().execute(session: session, display: { try AccessibilityDisplay(AccessibilityDisplayTests.data(orientation: orientation)) })
        return try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    static func object(_ output: CommandOutput) -> [String: Any] {
        (try? JSONSerialization.jsonObject(with: output.data)) as? [String: Any] ?? [:]
    }

    // MARK: Parsing

    @Test func theFlagBuildsATapRequestAndAPlainPressIsUnchanged() throws {
        let plain = try CLI.invocation(["press", "--id", "probe.sheet.advance", "--simulator", Self.simulator]).request
        #expect(plain == .simulatorInput(try SimulatorInput(device: Self.simulator, operation: "press-id", operands: ["probe.sheet.advance"])))
        let request = try CLI.invocation(["press", "--label", "Advance", "--match", "contains", "--index", "2", "--pid", "42",
                                          "--tap-if-hidden", "--device", Self.device]).request
        guard case .tapIfHidden(let command) = request else { Issue.record("Not a tap-if-hidden request"); return }
        #expect(command.locate == .physicalInput(CoreDeviceInput(device: Self.device, operation: "press-label",
            operands: ["42", "Advance", "--match", "contains", "--index", "2", "--locate-for-tap", "frame-centre"])))
        #expect(command.selector.json["index"] as? Int == 2 && command.selector.json["match"] as? String == "contains" && command.pid == 42)
        #expect(request.addressed?.operation == "press" && request.addressed?.device == Self.device && !request.isReadOnly)
        #expect(request.signalContext == "physical input")
        let simulated = try CLI.invocation(["press", "--id", "x", "--tap-if-hidden", "--simulator", Self.simulator]).request
        #expect(simulated.signalContext == "simulator input" && simulated.addressed?.platform == "simulator")
        // A handle selects as for press.
        let handle = try CLI.invocation(["press", "--handle", "ax:42:00ff", "--tap-if-hidden", "--device", Self.device]).request
        if case .tapIfHidden(let command) = handle { #expect(command.locate.addressed?.operation == "press-handle") } else { Issue.record("handle") }
    }

    @Test func theLocateMarkerIsReadOnlyWhereNoSelectorCanBeIt() throws {
        #expect(try Self.locate().locatesForTap)
        #expect(try Self.locate(["42", "fixture.control"]).pid == 42)
        // A selector or PID that spells the marker's first word is not the marker.
        let selector = try DirectAccessibilityAction(CoreDeviceInput(device: "fixture", operation: "press-label", operands: ["42", "--locate-for-tap"]))
        #expect(!selector.locatesForTap && selector.text == "--locate-for-tap")
        #expect(try !DirectAccessibilityAction(CoreDeviceInput(device: "fixture", operation: "press-id", operands: ["x"])).locatesForTap)
        let scroll = try #require(throws: CommandFailure.self) {
            try DirectAccessibilityAction(CoreDeviceInput(device: "fixture", operation: "scroll-id", operands: ["x"] + DirectAccessibilityAction.tapLocateOperands))
        }
        #expect(scroll.code == .usage)
    }

    @Test func mcpAndBatchCarryTheFlag() throws {
        let tool = try #require(MCPTools.definitions.first { $0.name == "press_element" })
        #expect(try tool.command(["device": .string(Self.device), "by": "identifier", "text": "a", "tap_if_hidden": true])
                == ["press", "--device=\(Self.device)", "--id=a", "--tap-if-hidden"])
        #expect(try tool.command(["device": .string(Self.device), "by": "identifier", "text": "a", "tap_if_hidden": false])
                == ["press", "--device=\(Self.device)", "--id=a"])
        let target = Target(platform: .simulator, identifier: Self.simulator)
        let batch = try BatchCommand(target: target, steps: [["press", "--id", "a", "--tap-if-hidden"]])
        if case .tapIfHidden = batch.requests[0] {} else { Issue.record("batch step is not a tap-if-hidden request") }
        // Not inside a hold: its tap is a contact of its own.
        let held = try #require(throws: CommandFailure.self) {
            try BatchCommand(target: target, steps: [["hold", "0.5", "0.5"], ["press", "--id", "a", "--tap-if-hidden"], ["release"]])
        }
        #expect(held.code == .usage && held.description.contains("--tap-if-hidden"))
    }

    // MARK: The locate step

    @Test func aHiddenElementUnderAnotherInTheHitTestGivesItsCentre() throws {
        let session = Session()
        let result = try Self.run(session)
        #expect(session.actions == 0 && result["sent"] as? Bool == false)
        let accessibility = try #require(result["accessibility"] as? [String: Any])
        #expect(accessibility["visible"] as? Bool == false && accessibility["hitAtCentre"] as? String == "another-element")
        #expect(accessibility["hitElement"] as? String == "label 'Map', frame 0,0 375x812")
        let point = try #require(result["point"] as? [String: Any]), normalized = try #require(result["normalized"] as? [String: Any])
        #expect(point["x"] as? Double == 25 && point["y"] as? Double == 40)
        #expect(normalized["x"] as? Double == 25.0 / 375 && normalized["y"] as? Double == 40.0 / 812)
        #expect(session.hits.contains { $0.x == 25 && $0.y == 40 })
    }

    @Test func eitherAccessibilityAnswerAloneIsEnoughToAct() throws {
        // Reported hidden, centre answers itself.
        let hidden = Session()
        hidden.covered = false
        #expect((try Self.run(hidden)["accessibility"] as? [String: Any])?["hitAtCentre"] as? String == "the-element")
        // Reported visible, centre answers another element.
        let covered = Session()
        covered.visible = true
        #expect((try Self.run(covered)["accessibility"] as? [String: Any])?["visible"] as? Bool == true)
    }

    @Test func refusesWhatAPlainPressTakesAndKeepsThePressGuards() throws {
        let pressable = Session()
        pressable.visible = true
        pressable.covered = false
        let refused = try #require(throws: CommandFailure.self) { try Self.run(pressable) }
        #expect(refused.inputSent == .none && refused.description.contains("a plain press takes it with its checks"))
        #expect(refused.description.contains("state=not-sent"))
        let disabled = Session()
        disabled.enabled = false
        let notEnabled = try #require(throws: CommandFailure.self) { try Self.run(disabled) }
        #expect(notEnabled.description.contains("the element is not enabled") && notEnabled.inputSent == .none)
        let offscreen = Session()
        offscreen.frame = (x: 500, y: 20, width: 30, height: 40)
        let outside = try #require(throws: CommandFailure.self) { try Self.run(offscreen) }
        #expect(outside.description.contains("target centre is outside the primary display"))
        for session in [pressable, disabled, offscreen] { #expect(session.actions == 0) }
        // An Apple TV is driven by focus: refused before any request.
        let tv = Session()
        let focus = try #require(throws: CommandFailure.self) {
            try Self.locate().execute(session: tv, display: {
                AccessibilityDisplay(bounds: .init(x: 0, y: 0, width: 1920, height: 1080), displayId: 1, pointScale: 1, orientation: "rot0", focusDriven: true)
            })
        }
        #expect(focus.code == .unsupportedOperation && tv.hits.isEmpty)
    }

    @Test func aLandscapeInterfaceIsNormalizedByItsOwnSizeAndALetterboxMovesThePoint() throws {
        let landscape = Session()
        landscape.frame = (x: 100, y: 100, width: 100, height: 50)
        let turned = try Self.run(landscape, orientation: "rot90")
        let interface = try #require(turned["interface"] as? [String: Any])
        #expect(interface["width"] as? Double == 812 && interface["height"] as? Double == 375 && interface["orientation"] as? String == "rot90")
        let normalized = try #require(turned["normalized"] as? [String: Any])
        #expect(normalized["x"] as? Double == 150.0 / 812 && normalized["y"] as? Double == 125.0 / 375)
        #expect(turned["letterboxOffset"] == nil)
        // A portrait-only window centred in the landscape interface.
        let letterboxed = Session()
        letterboxed.frame = (x: 100, y: 100, width: 100, height: 50)
        letterboxed.window = (400, 375)
        let moved = try Self.run(letterboxed, orientation: "rot90")
        #expect((moved["point"] as? [String: Any])?["x"] as? Double == 356)
        #expect((moved["normalized"] as? [String: Any])?["x"] as? Double == 356.0 / 812)
        #expect((moved["letterboxOffset"] as? [String: Any])?["dx"] as? Double == 206)
        #expect(letterboxed.hits.contains { $0.x == 356 && $0.y == 125 })
    }

    /// A physical iPad's application in a window is told from its own root
    /// and refused before any hit test, tap point or action; the same root
    /// on a phone is the letterbox it was, and a root the display's size,
    /// either way round, is no window.
    @Test func aPhysicalIPadsWindowedApplicationIsRefusedBeforeAnyHitOrInput() throws {
        func iPad(_ orientation: String = "rot90") throws -> AccessibilityDisplay {
            var display = try AccessibilityDisplay(AccessibilityDisplayTests.data(orientation: orientation))
            display.windowedApps = true
            return display
        }
        func session(_ window: (Double, Double)?) -> Session {
            let session = Session()
            session.frame = (x: 100, y: 100, width: 100, height: 50)
            session.window = window.map { (width: $0.0, height: $0.1) }
            return session
        }
        // A window, with the root's sides the other way round from the
        // window's as the iPad mini's were: the tap's locate step.
        let windowed = session((400, 300))
        let locate = #expect(throws: CommandFailure.self) { try Self.locate().execute(session: windowed, display: { try iPad() }) }
        #expect(locate?.code == .targetUnresolved && locate?.description.contains("a device's window places are not read") == true)
        #expect(locate?.description.contains("Nothing was sent") == true && windowed.hits.isEmpty && windowed.actions == 0)
        // A plain press: refused before the hit it relies on, nothing pressed.
        let pressed = session((400, 300))
        pressed.visible = true
        pressed.covered = false
        let press = try DirectAccessibilityAction(CoreDeviceInput(device: "fixture", operation: "press-id", operands: ["fixture.control"]))
        let refused = #expect(throws: CommandFailure.self) { try press.execute(session: pressed, display: { try iPad() }) }
        #expect(refused?.code == .targetUnresolved && refused?.description.contains("Make the application full screen first") == true)
        #expect(pressed.actions == 0 && !pressed.hits.contains { $0.x == 150 && $0.y == 125 } && !pressed.hits.contains { $0.x > 300 })
        // Full screen, the root reported either way round: pressed as ever,
        // at the frame's own centre, with no letterbox guessed.
        for root in [(812.0, 375.0), (375.0, 812.0)] {
            let full = session(root)
            full.visible = true
            full.covered = false
            _ = try press.execute(session: full, display: { try iPad() })
            #expect(full.actions == 1 && full.hits.contains { $0.x == 150 && $0.y == 125 })
        }
        // The same smaller root on a phone in landscape stays a letterbox.
        let letterboxed = session((400, 375))
        let moved = try Self.run(letterboxed, orientation: "rot90")
        #expect((moved["letterboxOffset"] as? [String: Any])?["dx"] as? Double == 206)
        // The rule itself: an application's root only, and only where set.
        let display = try iPad()
        var root = try #require(try AccessibilitySnapshot.normalize(windowed.snapshot(windowed.application(pid: 42)), root: windowed.application(pid: 42)).first)
        #expect(ApplicationWindow.unnoticed(root: root, display: display) == .unplaced(ApplicationWindow.deviceReason))
        #expect(ApplicationWindow.unnoticed(root: root, display: try AccessibilityDisplay(AccessibilityDisplayTests.data(orientation: "rot90"))) == nil)
        root.externalProcessReference = true
        #expect(ApplicationWindow.unnoticed(root: root, display: display) == nil)
        // A tree says so, under the key a simulator's tree uses and that
        // `slider` refuses by; a full-screen application's tree has none.
        func tree(_ session: Session) throws -> [String: Any] {
            let bytes = try DirectPhysicalAccessibility.capture(device: "fixture", resolved: UUID().uuidString, pid: 42, session: session, display: { try iPad() })
            return try #require(JSONSerialization.jsonObject(with: bytes) as? [String: Any])
        }
        let marked = try #require((try tree(session((400, 300)))["applicationWindows"] as? [String: Any])?["42"] as? [String: Any])
        #expect(marked["placed"] as? Bool == false && marked["reason"] as? String == ApplicationWindow.deviceReason)
        #expect(try tree(session((375, 812)))["applicationWindows"] == nil)
    }

    // MARK: The command

    final class Script: @unchecked Sendable {
        var requests: [CommandRequest] = []
        var family: String?
        var located: [String: Any] = [:]
        var tapFailure: CommandFailure?
        func steps() -> TapIfHiddenCommand.Steps {
            TapIfHiddenCommand.Steps(perform: { request in
                self.requests.append(request)
                if request.addressed?.operation == "tap" {
                    if let failure = self.tapFailure { throw failure }
                    return CommandOutput(data: try JSONSerialization.data(withJSONObject: ["operation": "tap", "status": "dispatched"]))
                }
                return CommandOutput(data: try JSONSerialization.data(withJSONObject: self.located))
            }, family: { self.family })
        }
    }

    static func command(_ platform: String = "--simulator", _ id: String = simulator) throws -> TapIfHiddenCommand {
        guard case .tapIfHidden(let command) = try CLI.invocation(["press", "--id", "probe.sheet.advance", "--tap-if-hidden", platform, id]).request else {
            throw CommandFailure(.internal, "not a tap-if-hidden request", inputSent: .none)
        }
        return command
    }

    @Test func theReceiptSaysItWasATapAndWhatAccessibilitySaid() async throws {
        let script = Script()
        script.located = try Self.run(Session())
        let output = try await Self.command().run(script.steps())
        #expect(output.exitCode == 0 && script.requests.count == 2)
        #expect(script.requests[1] == .simulatorInput(try SimulatorInput(device: Self.simulator, operation: "tap", operands: ["0.066667", "0.049261"])))
        let receipt = Self.object(output)
        #expect(receipt["operation"] as? String == "press" && receipt["route"] as? String == "tap-at-frame-centre")
        #expect(receipt["status"] as? String == "tapped" && receipt["accessibilityPress"] as? Bool == false)
        #expect(receipt["effectVerified"] as? Bool == false && receipt["verified"] as? Bool == false && receipt["nativeAccepted"] == nil)
        #expect(receipt["checksNotReliedOn"] as? [String] == ["visibility", "centre-hit"])
        #expect(receipt["note"] as? String == "A tap at the centre of the element's frame, not an accessibility press. Accessibility reported the element not visible, and its hit test at the element's centre answered another element (label 'Map', frame 0,0 375x812); neither was relied on. The tap went to whatever is drawn at that point: the element if it is in front, otherwise the view that covers it. Its effect is unverified: look at the screen or read the tree.")
        #expect((receipt["tap"] as? [String: Any])?["status"] as? String == "dispatched")
        #expect((receipt["point"] as? [String: Any])?["x"] as? Double == 25)
        #expect(!String(describing: receipt).contains("postcondition"))
    }

    @Test func anAppleTVOrAnAppleWatchIsRefusedBeforeAnythingIsSent() async throws {
        for family in ["appleTV", "appleWatch"] {
            let script = Script()
            script.family = family
            let failure = try await #require(throws: CommandFailure.self) { _ = try await Self.command("--device", Self.device).run(script.steps()) }
            #expect(failure.code == .unsupportedOperation && failure.inputSent == .none && script.requests.isEmpty)
            #expect(failure.description.contains(family == "appleTV" ? "Apple TV" : "Apple Watch"))
        }
    }

    @Test func aRefusedLocateSendsNoTapAndAFailedTapKeepsItsOutcome() async throws {
        let refused = Script()
        let locateFailure = Script.locateRefusal
        let steps = TapIfHiddenCommand.Steps(perform: { request in
            refused.requests.append(request)
            throw locateFailure
        }, family: { nil })
        let failure = try await #require(throws: CommandFailure.self) { _ = try await Self.command().run(steps) }
        #expect(failure.inputSent == .none && failure.description.hasPrefix("press --tap-if-hidden: Native AX press:") && refused.requests.count == 1)

        let tapped = Script()
        tapped.located = try Self.run(Session())
        tapped.tapFailure = CommandFailure(.inputOutcomeUnknown, "release unconfirmed", inputSent: .possible)
        let unknown = try await #require(throws: CommandFailure.self) { _ = try await Self.command().run(tapped.steps()) }
        #expect(unknown.code == .inputOutcomeUnknown && unknown.inputSent == .possible)
        #expect(unknown.description.contains("the tap at 0.066667, 0.049261 (the element's frame centre) failed: release unconfirmed"))
    }

    @Test func dryRunPlansBothStepsWithoutContactingTheDevice() async throws {
        let service = CommandService(readinessQuery: { _ in Issue.record("Dry run queried a device"); return Data() })
        for target in [["--device", Self.device], ["--simulator", Self.simulator]] {
            let plan = Self.object(try await service.run(["press", "--id", "a", "--tap-if-hidden"] + target, dryRun: true))
            let steps = try #require(plan["steps"] as? [String: Any])
            #expect(plan["route"] as? String == "tap-at-frame-centre" && plan["accessibilityPress"] as? Bool == false)
            #expect((steps["locate"] as? [String: Any])?["step"] as? String == "locate-for-tap")
            #expect((steps["locate"] as? [String: Any])?["sent"] as? Bool == false)
            #expect((steps["tap"] as? [String: Any])?["operation"] as? String == "tap")
        }
    }
}

extension TapIfHiddenTests.Script {
    static let locateRefusal = CommandFailure(.preconditionChanged, "Native AX press: refused.", inputSent: .none)
}
