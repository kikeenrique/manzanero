import Foundation
import MCP
import Testing
@testable import Manzanero

/// `long-press`, `double-tap`, `multi-tap`, `swipe` and `drag` by element:
/// parsing, the read-only locate step and its guards, the gesture built at
/// the located point, the refusals, the receipt, the plan, MCP and batch.
struct ElementGestureTests {
    typealias Session = TapIfHiddenTests.Session
    static let simulator = TapIfHiddenTests.simulator
    static let device = TapIfHiddenTests.device

    static func gesture(_ arguments: [String]) throws -> ElementGestureCommand {
        guard case .elementGesture(let command) = try CLI.invocation(arguments).request else {
            throw CommandFailure(.internal, "not a gesture by element", inputSent: .none)
        }
        return command
    }

    static func usage(_ arguments: [String]) -> CommandFailure? {
        #expect(throws: CommandFailure.self) { _ = try CLI.invocation(arguments) }
    }

    static func locate(_ operands: [String] = ["fixture.control"]) throws -> DirectAccessibilityAction {
        try DirectAccessibilityAction(CoreDeviceInput(device: "fixture", operation: "press-id", operands: operands + DirectAccessibilityAction.gestureLocateOperands))
    }

    static func run(_ session: Session, display: () throws -> AccessibilityDisplay = { try AccessibilityDisplay(AccessibilityDisplayTests.data()) }) throws -> [String: Any] {
        let data = try locate().execute(session: session, display: display)
        return try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    /// A visible element whose centre answers itself: what a press takes.
    static func pressable() -> Session {
        let session = Session()
        session.visible = true
        session.covered = false
        return session
    }

    // MARK: Parsing

    @Test func aSelectorBuildsAGestureByElementAndCoordinatesStayAsTheyWere() throws {
        let long = try Self.gesture(["long-press", "--id", "probe.touch.summary", "1.5", "--simulator", Self.simulator])
        #expect(long.gesture == .longPress(seconds: "1.5") && long.operation == "long-press")
        #expect(long.locate == .simulatorInput(try SimulatorInput(device: Self.simulator, operation: "press-id",
            operands: ["probe.touch.summary", "--locate-for-gesture", "frame-centre"])))
        let double = try Self.gesture(["double-tap", "--label", "Row", "--match", "contains", "--index", "2", "--pid", "42", "--device", Self.device])
        #expect(double.gesture == .doubleTap && double.pid == 42)
        #expect(double.locate == .physicalInput(CoreDeviceInput(device: Self.device, operation: "press-label",
            operands: ["42", "Row", "--match", "contains", "--index", "2", "--locate-for-gesture", "frame-centre"])))
        #expect(try Self.gesture(["multi-tap", "--handle", "ax:42:00ff", "--contacts", "3", "--simulator", Self.simulator]).gesture == .multiTap(contacts: 3))
        #expect(try Self.gesture(["multi-tap", "--with-value", "Search", "--simulator", Self.simulator]).gesture == .multiTap(contacts: 2))
        #expect(try Self.gesture(["swipe", "--id", "a", "--toward", "up", "--simulator", Self.simulator]).gesture
                == .path(operation: "swipe", toward: .up, travel: 0.25, seconds: "0.5"))
        #expect(try Self.gesture(["drag", "--id", "a", "--toward", "left", "--travel", "0.6", "1.2", "--simulator", Self.simulator]).gesture
                == .path(operation: "drag", toward: .left, travel: 0.6, seconds: "1.2"))
        // The coordinate forms are unchanged.
        #expect(try CLI.invocation(["long-press", "0.5", "0.5", "2", "--simulator", Self.simulator]).request
                == .simulatorInput(try SimulatorInput(device: Self.simulator, operation: "long-press", operands: ["0.5", "0.5", "2"])))
        #expect(try CLI.invocation(["swipe", "0.5", "0.8", "0.5", "0.2", "--device", Self.device]).request
                == .physicalInput(try CoreDeviceInput.validated(device: Self.device, operation: "swipe", operands: ["0.5", "0.8", "0.5", "0.2", "0.5"])))
        #expect(try CLI.invocation(["multi-tap", "0.4", "0.5", "0.6", "0.5", "--device", Self.device]).request
                == .physicalInput(try CoreDeviceInput.validated(device: Self.device, operation: "multi-tap", operands: ["0.4", "0.5", "0.6", "0.5"])))
        let request = try CLI.invocation(["long-press", "--id", "a", "1", "--device", Self.device]).request
        #expect(request.addressed?.operation == "long-press" && !request.isReadOnly && request.signalContext == "physical input")
        #expect(try CLI.invocation(["swipe", "--id", "a", "--toward", "up", "--simulator", Self.simulator]).request.signalContext == "simulator input")
    }

    @Test func bothFormsOrNeitherAndOptionsOfTheOtherFormAreUsageErrors() {
        let cases: [[String]] = [
            ["long-press", "--id", "a", "0.5", "0.5", "1"], ["long-press", "0.5", "0.5"], ["long-press", "--id", "a"],
            ["double-tap", "--id", "a", "0.5", "0.5"], ["double-tap"],
            ["multi-tap", "--id", "a", "0.5", "0.5", "0.6", "0.6"], ["multi-tap"], ["multi-tap", "0.4", "0.5", "0.6", "0.5", "--contacts", "2"],
            ["multi-tap", "--id", "a", "--contacts", "1"], ["multi-tap", "--id", "a", "--contacts", "6"],
            ["swipe", "--id", "a", "0.5", "0.8", "0.5", "0.2"], ["swipe", "--id", "a"], ["swipe", "--id", "a", "--toward", "north"],
            ["swipe", "--id", "a", "--toward", "up", "--travel", "0"], ["swipe", "--id", "a", "--toward", "up", "--travel", "1.5"],
            ["swipe", "0.5", "0.8", "0.5", "0.2", "--toward", "up"], ["drag", "0.5", "0.8"],
            // A selector's options without a selector, and two selectors.
            ["long-press", "0.5", "0.5", "1", "--pid", "42"], ["double-tap", "0.5", "0.5", "--index", "2"], ["double-tap", "--id", "a", "--label", "b"],
            // The gesture's own operands are checked before anything is read.
            ["long-press", "--id", "a", "20"], ["drag", "--id", "a", "--toward", "up", "30"],
        ]
        for arguments in cases {
            let failure = Self.usage(arguments + ["--simulator", Self.simulator])
            #expect(failure?.code == .usage, "\(arguments)")
        }
        // A missing duration is said as such, not as "not both".
        #expect(Self.usage(["long-press", "--id", "a", "--simulator", Self.simulator])?.description
                == "long-press by element needs its hold duration: long-press (--id|--label|--with-value|--handle) <selector> <seconds>, 0.1...10. No input sent.")
        #expect(Self.usage(["double-tap", "--id", "a", "0.5", "0.5", "--simulator", Self.simulator])?.description
                == "double-tap takes coordinates or an element selector, not both; by element: double-tap (--id|--label|--with-value|--handle) <selector>. No input sent.")
        #expect(Self.usage(["long-press", "--simulator", Self.simulator])?.description
                == "long-press needs coordinates, long-press <x> <y> <seconds>, or an element selector, long-press (--id|--label|--with-value|--handle) <selector> <seconds>. No input sent.")
        // The selector commands still need exactly one.
        #expect(Self.usage(["press", "--simulator", Self.simulator])?.description == "Give exactly one of --id, --label, --with-value or --handle.")
    }

    // MARK: The locate step

    @Test func theLocateStepKeepsEveryPressGuardAndGivesTheCentre() throws {
        let session = Self.pressable()
        let result = try Self.run(session)
        #expect(session.actions == 0 && result["sent"] as? Bool == false && result["step"] as? String == "locate-for-gesture")
        let normalized = try #require(result["normalized"] as? [String: Any]), frame = try #require(result["frame"] as? [String: Any])
        #expect(normalized["x"] as? Double == 25.0 / 375 && normalized["y"] as? Double == 40.0 / 812)
        #expect(frame["width"] as? Double == 30 && frame["height"] as? Double == 40)
        #expect(session.hits.contains { $0.x == 25 && $0.y == 40 })
        // Hidden, covered, disabled, off the display: refused as a press is, nothing sent.
        let hidden = Session()
        hidden.covered = false
        let notVisible = try #require(throws: CommandFailure.self) { try Self.run(hidden) }
        #expect(notVisible.description.contains("reports the element not visible") && notVisible.inputSent == .none)
        let covered = Session()
        covered.visible = true
        let hit = try #require(throws: CommandFailure.self) { try Self.run(covered) }
        #expect(hit.description.contains("target centre hit is another native element") && hit.inputSent == .none)
        let disabled = Self.pressable()
        disabled.enabled = false
        #expect(throws: CommandFailure.self) { try Self.run(disabled) }
        let outside = Self.pressable()
        outside.frame = (x: 500, y: 20, width: 30, height: 40)
        let off = try #require(throws: CommandFailure.self) { try Self.run(outside) }
        #expect(off.description.contains("target centre is outside the primary display"))
        for session in [hidden, covered, disabled, outside] { #expect(session.actions == 0) }
        // An Apple TV: refused before any request.
        let tv = Self.pressable()
        let focus = try #require(throws: CommandFailure.self) {
            try Self.run(tv, display: { AccessibilityDisplay(bounds: .init(x: 0, y: 0, width: 1920, height: 1080), displayId: 1, pointScale: 1, orientation: "rot0", focusDriven: true) })
        }
        #expect(focus.code == .unsupportedOperation && tv.hits.isEmpty)
        // The marker belongs to press only, and a selector that spells it is a selector.
        #expect(throws: CommandFailure.self) {
            try DirectAccessibilityAction(CoreDeviceInput(device: "fixture", operation: "scroll-id", operands: ["x"] + DirectAccessibilityAction.gestureLocateOperands))
        }
        let spelled = try DirectAccessibilityAction(CoreDeviceInput(device: "fixture", operation: "press-label", operands: ["42", "--locate-for-gesture"]))
        #expect(!spelled.locatesForGesture && spelled.text == "--locate-for-gesture")
    }

    @Test func aPhysicalIPadsWindowedApplicationIsRefusedAndALetterboxMovesThePoint() throws {
        let windowed = Self.pressable()
        windowed.frame = (x: 100, y: 100, width: 100, height: 50)
        windowed.window = (400, 300)
        let refused = try #require(throws: CommandFailure.self) {
            try Self.run(windowed, display: {
                var display = try AccessibilityDisplay(AccessibilityDisplayTests.data(orientation: "rot90"))
                display.windowedApps = true
                return display
            })
        }
        #expect(refused.code == .targetUnresolved && refused.description.contains("a device's window places are not read"))
        #expect(refused.description.contains("Nothing was sent") && windowed.hits.isEmpty && windowed.actions == 0)
        // A portrait-only window letterboxed in a landscape interface.
        let letterboxed = Self.pressable()
        letterboxed.frame = (x: 100, y: 100, width: 100, height: 50)
        letterboxed.window = (400, 375)
        let moved = try Self.run(letterboxed, display: { try AccessibilityDisplay(AccessibilityDisplayTests.data(orientation: "rot90")) })
        #expect((moved["normalized"] as? [String: Any])?["x"] as? Double == 356.0 / 812)
        #expect((moved["frame"] as? [String: Any])?["x"] as? Double == 306 && (moved["letterboxOffset"] as? [String: Any])?["dx"] as? Double == 206)
    }

    // MARK: The gesture at the located point

    @Test func eachGestureIsItsCoordinateFormAtTheLocatedPoint() throws {
        let place = ElementGestureCommand.Located(x: 0.5, y: 0.25, frameWidth: 300, frameHeight: 60, interfaceWidth: 400, interfaceHeight: 800)
        let long = try Self.gesture(["long-press", "--id", "a", "2", "--simulator", Self.simulator])
        #expect(try long.request(at: place).request == .simulatorInput(try SimulatorInput(device: Self.simulator, operation: "long-press", operands: ["0.500000", "0.250000", "2"])))
        let double = try Self.gesture(["double-tap", "--id", "a", "--simulator", Self.simulator])
        #expect(try double.request(at: place).request == .simulatorInput(try SimulatorInput(device: Self.simulator, operation: "gesture",
            operands: [GesturePresets.doubleTap(x: 0.5, y: 0.25)])))
        // Three contacts, 40 points apart at most, in a row through the centre.
        let multi = try Self.gesture(["multi-tap", "--id", "a", "--contacts", "3", "--device", Self.device])
        #expect(try multi.request(at: place).request == .physicalInput(try CoreDeviceInput.validated(device: Self.device, operation: "multi-tap",
            operands: ["0.400000", "0.250000", "0.500000", "0.250000", "0.600000", "0.250000"])))
        // A small element: the parts of its frame, inside it; a tall one: a column.
        let small = ElementGestureCommand.Located(x: 0.5, y: 0.5, frameWidth: 40, frameHeight: 20, interfaceWidth: 400, interfaceHeight: 800)
        #expect(multi.contactPoints(small, contacts: 2).map(\.x) == [0.475, 0.525])
        let tall = ElementGestureCommand.Located(x: 0.5, y: 0.5, frameWidth: 20, frameHeight: 400, interfaceWidth: 400, interfaceHeight: 800)
        #expect(multi.contactPoints(tall, contacts: 2).map(\.y) == [0.475, 0.525] && multi.contactPoints(tall, contacts: 2).allSatisfy { $0.x == 0.5 })
        // A row that would leave the interface is refused, with nothing sent.
        let edge = ElementGestureCommand.Located(x: 0.01, y: 0.5, frameWidth: 300, frameHeight: 20, interfaceWidth: 400, interfaceHeight: 800)
        let outside = try #require(throws: CommandFailure.self) { _ = try multi.request(at: edge) }
        #expect(outside.inputSent == .none && outside.code == .targetUnresolved)
        // A path from the centre, stopped at the edge and saying so.
        let swipe = try Self.gesture(["swipe", "--id", "a", "--toward", "up", "--travel", "0.5", "0.3", "--simulator", Self.simulator])
        let (request, points) = try swipe.request(at: place)
        #expect(request == .simulatorInput(try SimulatorInput(device: Self.simulator, operation: "swipe", operands: ["0.500000", "0.250000", "0.500000", "0.000000", "0.3"])))
        #expect(points["travelClamped"] as? Bool == true && points["toward"] as? String == "up")
        let drag = try Self.gesture(["drag", "--id", "a", "--toward", "right", "--simulator", Self.simulator])
        let dragged = try drag.request(at: place)
        #expect(dragged.request == .simulatorInput(try SimulatorInput(device: Self.simulator, operation: "drag", operands: ["0.500000", "0.250000", "0.750000", "0.250000", "0.5"])))
        #expect(dragged.points["travelClamped"] as? Bool == false)
    }

    final class Script: @unchecked Sendable {
        var requests: [CommandRequest] = []
        var family: String?
        var located: [String: Any] = [:]
        var gestureFailure: CommandFailure?
        func steps() -> ElementGestureCommand.Steps {
            ElementGestureCommand.Steps(perform: { request in
                self.requests.append(request)
                if self.requests.count == 2 {
                    if let failure = self.gestureFailure { throw failure }
                    return CommandOutput(data: try JSONSerialization.data(withJSONObject: ["operation": request.addressed?.operation ?? "", "status": "dispatched"]))
                }
                return CommandOutput(data: try JSONSerialization.data(withJSONObject: self.located))
            }, family: { self.family })
        }
    }

    @Test func theReceiptIsTheCoordinateFormsWithTheElement() async throws {
        let script = Script()
        script.located = try Self.run(Self.pressable())
        let output = try await Self.gesture(["long-press", "--id", "fixture.control", "1", "--simulator", Self.simulator]).run(script.steps())
        #expect(output.exitCode == 0 && script.requests.count == 2)
        #expect(script.requests[1] == .simulatorInput(try SimulatorInput(device: Self.simulator, operation: "long-press", operands: ["0.066667", "0.049261", "1"])))
        let receipt = TapIfHiddenTests.object(output)
        #expect(receipt["operation"] as? String == "long-press" && receipt["status"] as? String == "dispatched")
        let element = try #require(receipt["element"] as? [String: Any])
        #expect(element["route"] as? String == ElementGestureCommand.route && element["accessibilityPress"] as? Bool == false)
        #expect((element["selector"] as? [String: Any])?["text"] as? String == "fixture.control" && element["locate"] != nil)
        #expect(!String(describing: receipt).contains("nativeAccepted"))
    }

    @Test func refusalsSendNothingAndAFailedGestureKeepsItsOutcome() async throws {
        let command = try Self.gesture(["double-tap", "--id", "a", "--device", Self.device])
        for family in ["appleTV", "appleWatch"] {
            let script = Script()
            script.family = family
            let failure = try await #require(throws: CommandFailure.self) { _ = try await command.run(script.steps()) }
            #expect(failure.code == .unsupportedOperation && failure.inputSent == .none && script.requests.isEmpty)
            #expect(failure.description.contains(family == "appleTV" ? "Apple TV" : "Apple Watch") && failure.description.hasPrefix("double-tap by element"))
        }
        var performed: [CommandRequest] = []
        let refused = ElementGestureCommand.Steps(perform: { request in
            performed.append(request)
            throw TapIfHiddenTests.Script.locateRefusal
        }, family: { nil })
        let failure = try await #require(throws: CommandFailure.self) { _ = try await command.run(refused) }
        #expect(failure.inputSent == .none && failure.description.hasPrefix("double-tap by element: Native AX press:") && performed.count == 1)
        let script = Script()
        script.located = try Self.run(Self.pressable())
        script.gestureFailure = CommandFailure(.inputOutcomeUnknown, "release unconfirmed", inputSent: .possible)
        let unknown = try await #require(throws: CommandFailure.self) { _ = try await command.run(script.steps()) }
        #expect(unknown.code == .inputOutcomeUnknown && unknown.inputSent == .possible)
        #expect(unknown.description.contains("the double-tap at 0.066667, 0.049261 (the element's frame centre) failed: release unconfirmed"))
    }

    @Test func dryRunPlansBothStepsWithoutContactingTheDevice() async throws {
        let service = CommandService(readinessQuery: { _ in Issue.record("Dry run queried a device"); return Data() })
        let forms: [[String]] = [["long-press", "--id", "a", "1"], ["double-tap", "--id", "a"], ["multi-tap", "--id", "a", "--contacts", "4"],
                                 ["swipe", "--id", "a", "--toward", "down"], ["drag", "--label", "b", "--toward", "left", "--travel", "0.5"]]
        for form in forms {
            for target in [["--device", Self.device], ["--simulator", Self.simulator]] {
                let plan = TapIfHiddenTests.object(try await service.run(form + target, dryRun: true))
                let steps = try #require(plan["steps"] as? [String: Any])
                #expect(plan["route"] as? String == ElementGestureCommand.route && plan["operation"] as? String == form[0])
                #expect((steps["locate"] as? [String: Any])?["step"] as? String == "locate-for-gesture")
                #expect((steps["locate"] as? [String: Any])?["sent"] as? Bool == false)
                #expect((steps["gesture"] as? [String: Any])?["operation"] as? String == (form[0] == "double-tap" ? "gesture" : form[0]))
            }
        }
    }

    // MARK: MCP and batch

    @Test func mcpToolsTakePressElementsSelectorInsteadOfCoordinates() throws {
        func tool(_ name: String) throws -> MCPToolDefinition { try #require(MCPTools.definitions.first { $0.name == name }) }
        let device: Value = .string(Self.device)
        #expect(try tool("long_press").command(["device": device, "by": "identifier", "text": "a", "seconds": 1.5, "index": 2])
                == ["long-press", "--device=\(Self.device)", "--id=a", "--index=2", "--", "1.5"])
        #expect(try tool("long_press").command(["device": device, "x": 0.5, "y": 0.25, "seconds": 1])
                == ["long-press", "--device=\(Self.device)", "--", "0.5", "0.25", "1"])
        #expect(try tool("double_tap").command(["platform": "simulator", "device": .string(Self.simulator), "by": "label", "text": "Row", "match": "contains", "pid": 42])
                == ["double-tap", "--simulator=\(Self.simulator)", "--label=Row", "--match=contains", "--pid=42"])
        #expect(try tool("multi_tap").command(["device": device, "by": "handle", "text": "ax:42:ff", "contacts": 3])
                == ["multi-tap", "--device=\(Self.device)", "--handle=ax:42:ff", "--contacts=3"])
        #expect(try tool("drag").command(["platform": "physical", "device": device, "by": "identifier", "text": "a", "toward": "up", "travel": 0.4, "seconds": 1])
                == ["drag", "--device=\(Self.device)", "--id=a", "--toward=up", "--travel=0.4", "--", "1"])
        #expect(try tool("drag").command(["platform": "physical", "device": device, "x1": 0.5, "y1": 0.8, "x2": 0.5, "y2": 0.2])
                == ["drag", "--device=\(Self.device)", "--", "0.5", "0.8", "0.5", "0.2"])
        // Each mapped call parses as the CLI does: a gesture by element.
        for (name, arguments) in [("long_press", ["device": device, "by": "identifier", "text": "a", "seconds": 1] as [String: Value]),
                                  ("drag", ["platform": "physical", "device": device, "by": "identifier", "text": "a", "toward": "up"])] {
            if case .elementGesture = try CLI.invocation(try tool(name).command(arguments)).request {} else { Issue.record("\(name) is not by element") }
        }
        // Both forms in one call are refused by the parser, as on the command line.
        #expect(throws: CommandFailure.self) {
            _ = try CLI.invocation(try tool("long_press").command(["device": device, "by": "identifier", "text": "a", "x": 0.5, "y": 0.5, "seconds": 1]))
        }
    }

    @Test func aBatchTakesItAsAStepButNotWhileAHoldIsDown() throws {
        let target = Target(platform: .simulator, identifier: Self.simulator)
        let batch = try BatchCommand(target: target, steps: [["swipe", "--id", "a", "--toward", "up"], ["long-press", "--label", "b", "1"]])
        if case .elementGesture = batch.requests[0] {} else { Issue.record("batch step is not a gesture by element") }
        let held = try #require(throws: CommandFailure.self) {
            try BatchCommand(target: target, steps: [["hold", "0.5", "0.5"], ["double-tap", "--id", "a"], ["release"]])
        }
        #expect(held.code == .usage && held.description.contains("double-tap by element"))
        // The coordinate form still joins the hold.
        _ = try BatchCommand(target: target, steps: [["hold", "0.5", "0.5"], ["double-tap", "0.3", "0.3"], ["release"]])
    }
}
