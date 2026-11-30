import Foundation
import MCP
import Testing
@testable import Manzanero

/// `--trait`: public trait names that narrow a selector's matches by the
/// node's `traitNames`, before ambiguity and `--index` are considered.
struct SelectorTraitsTests {
    typealias Value = AccessibilityArchiveValue
    private let device = "00008110-000A11112222801E"

    private func token(_ id: UInt64) -> Value {
        .object(className: "AXPTranslationObject", fields: ["pid": .signed(42), "objectID": .unsigned(id),
            "isApplicationElement": .boolean(id == 1), "didPopuldateAppInfo": .boolean(true),
            "rawElementData": .data(Data([0x91])), "bridgeDelegateToken": .null])
    }

    /// One element: its label, its trait mask (attribute 2004) and visibility.
    private func record(_ id: UInt64, label: String? = nil, traits: UInt64? = nil, visible: Bool? = nil, children: [Value] = []) -> Value {
        var attributes: [String: Value] = [:]
        if let label { attributes["2001"] = .string(label) }
        if let traits { attributes["2004"] = .unsigned(traits) }
        if let visible { attributes["2025"] = .boolean(visible) }
        return .dictionary(["UIAccessibilitySnapshotKeyElement": token(id),
            "UIAccessibilitySnapshotKeyAttributes": .dictionary(attributes),
            "UIAccessibilitySnapshotKeyChildren": .array(children),
            "UIAccessibilitySnapshotKeyChildrenCount": .unsigned(UInt64(children.count))])
    }

    /// A screen with a static text and two buttons that share the label
    /// "Save", all visible, and a header "Save" with bit 33 set, which has
    /// no public name.
    private var snapshot: Value {
        record(1, children: [
            record(5, label: "Save", traits: 64, visible: true),                     // staticText
            record(7, label: "Save", traits: 1, visible: true),                      // button
            record(9, label: "Save", traits: 1 | (1 << 33), visible: true),          // button, bit 33
            record(11, label: "Save", traits: 65536 | 64, visible: true),            // header, staticText
        ])
    }

    private func found(_ traits: [String], match: AccessibilitySelector.MatchMode = .exact) throws -> [UInt64] {
        try AccessibilitySelector(by: "label", text: "Save", match: match, traits: traits)
            .matches(snapshot, root: AccessibilityResponse.token(token(1))) { CommandFailure(description: $0) }
            .map(\.node.token.objectID)
    }

    private func resolve(_ traits: [String], index: Int? = nil) throws -> UInt64 {
        let action = DirectAccessibilityAction(guardsFor: "press", by: "label", text: "Save", pid: nil, index: index, traits: traits)
        return try action.resolve(snapshot, root: AccessibilityResponse.token(token(1))).token.objectID
    }

    @Test func traitsNarrowTheMatchesAndAllMustBeCarried() throws {
        #expect(try found([]) == [5, 7, 9, 11])
        #expect(try found(["button"]) == [7, 9])
        #expect(try found(["staticText"]) == [5, 11])
        #expect(try found(["staticText", "header"]) == [11])
        #expect(try found(["header", "button"]).isEmpty)
        #expect(try found(["link"]).isEmpty)
        // The filter is applied whatever the match mode.
        #expect(try AccessibilitySelector(by: "label", text: "sav", match: .contains, traits: ["header"])
            .matches(snapshot, root: AccessibilityResponse.token(token(1))) { CommandFailure(description: $0) }
            .map(\.node.token.objectID) == [11])
    }

    /// A tie of a button and a text is settled by the trait alone; ties that
    /// remain take `--index`, counted among what the filter kept.
    @Test func aTraitSettlesATieAndTheIndexCountsAfterTheFilter() throws {
        #expect(try resolve(["header"]) == 11)
        #expect(try resolve(["button"], index: 2) == 9)
        #expect(try resolve(["staticText"], index: 1) == 5)
        // Without the trait the same screen is ambiguous.
        #expect(throws: CommandFailure.self) { try resolve([]) }
        // Two buttons remain: still ambiguous without --index.
        do { _ = try resolve(["button"]); Issue.record("Two buttons resolved to one") }
        catch { #expect(String(describing: error).contains("multiple distinct or inconsistent matches: 2 elements")) }
        // Beyond what the filter kept: refused with the list of the kept ones.
        do { _ = try resolve(["button"], index: 3); Issue.record("Index past the filtered matches") }
        catch { #expect(String(describing: error).contains("selector index 3 is beyond the 2 matching element(s)")) }
        // A trait no match carries: no match, and the refusal names the traits.
        do { _ = try resolve(["link"]); Issue.record("A missing trait matched") }
        catch { #expect(String(describing: error).contains("selector has no match in the fresh bounded snapshot that carries every trait asked for (link)")) }
    }

    @Test func traitOperandsParseOnTheSelectorOperations() throws {
        func action(_ operands: [String]) throws -> DirectAccessibilityAction { try .init(.init(device: "fixture", operation: "press-label", operands: operands)) }
        let all = try action(["7", "Save", "--trait", "button,toggleButton", "--match", "contains", "--index", "2"])
        #expect(all.traits == ["button", "toggleButton"] && all.match == .contains && all.index == 2 && all.pid == 7 && all.text == "Save")
        #expect(all.selector.json["traits"] as? [String] == ["button", "toggleButton"])
        #expect(try action(["Save"]).traits.isEmpty && action(["Save"]).selector.json["traits"] == nil)
        // Two operands are always PID and selector.
        #expect(try action(["7", "--trait"]).text == "--trait")
        // A repeated name is kept once.
        #expect(try action(["Save", "--trait", "button,button"]).traits == ["button"])
        for operands in [["Save", "--trait", "textField"], ["Save", "--trait", "button,"], ["Save", "--trait", "Button"]] {
            #expect(throws: CommandFailure.self) { try action(operands) }
        }
        #expect(throws: CommandFailure.self) {
            try DirectAccessibilityAction(.init(device: "fixture", operation: "press-handle", operands: ["ax:42:9", "--trait", "button"]))
        }
        let set = try DirectAccessibilitySetValue(.init(device: "fixture", operation: "set-value-label", operands: ["Field", "text", "--trait", "searchField", "--index", "1"]))
        #expect(set.guards.traits == ["searchField"] && set.value == "text" && set.guards.index == 1)
        // Three operands are PID, selector and value: a value "--trait" stays a value.
        let literal = try DirectAccessibilitySetValue(.init(device: "fixture", operation: "set-value-label", operands: ["7", "--trait", "button"]))
        #expect(literal.guards.text == "--trait" && literal.value == "button" && literal.guards.traits.isEmpty)
        let wait = try AccessibilityWait(.init(device: "fixture", operation: "wait-label", operands: ["Row", "--trait", "staticText", "--until", "gone"]))
        #expect(wait.selector.traits == ["staticText"] && wait.condition == .gone)
        #expect(throws: CommandFailure.self) { try AccessibilityWait(.init(device: "fixture", operation: "wait-label", operands: ["Row", "--trait", "nope"])) }
    }

    @Test func theCommandLineTakesTraitsWhereverTheSelectorGroupGoes() throws {
        let press = try #require(try physicalInput(["press", "--label", "Save", "--trait", "button", "--trait", "selected", "--index", "1", "--device", device]))
        #expect(press.operation == "press-label" && press.operands == ["Save", "--trait", "button,selected", "--index", "1"])
        #expect(try physicalInput(["wait", "--label", "Save", "--trait", "staticText", "--until", "gone", "--device", device])?.operands
                == ["Save", "--trait", "staticText", "--until", "gone"])
        #expect(try physicalInput(["scroll", "--id", "row", "--trait", "button", "--device", device])?.operands == ["row", "--trait", "button"])
        #expect(try physicalInput(["set-value", "--label", "Field", "--trait", "searchField", "x", "--device", device])?.operands
                == ["Field", "x", "--trait", "searchField"])
        for accepted in [["fill", "--label", "Name", "--trait", "staticText", "x"], ["slider", "--label", "Volume", "--trait", "adjustable", "40"],
                         ["press", "--label", "Save", "--trait", "button", "--tap-if-hidden"], ["long-press", "--label", "Save", "--trait", "button", "1"],
                         ["drag", "--label", "Save", "--trait", "button", "--toward", "up"],
                         ["handoff", "Tap Allow", "--until", "gone", "--label", "Allow", "--trait", "button"]] {
            #expect(throws: Never.self) { _ = try request(accepted + ["--device", device]) }
        }
        for refused in [["press", "--label", "Save", "--trait", "textField"], ["press", "--handle", "ax:42:9", "--trait", "button"],
                        ["detect-layout", "--label", "Field", "--trait", "staticText"], ["long-press", "0.5", "0.5", "1", "--trait", "button"],
                        ["handoff", "Tap", "--trait", "button"], ["handoff", "Tap", "--until", "gone", "--label", "Allow", "--trait", "nope"]] {
            #expect(throws: (any Error).self) { try request(refused + ["--device", device]) }
        }
    }

    @Test func receiptsAndPlansCarryTheTraits() async throws {
        let fill = try request(["fill", "--label", "Name", "--trait", "staticText", "x", "--device", device])
        guard case .fill(let command) = fill else { Issue.record("not a fill"); return }
        #expect(command.selectorJSON["traits"] as? [String] == ["staticText"])
        let slider = try request(["slider", "--label", "Volume", "--trait", "adjustable", "40", "--device", device])
        guard case .slider(let drag) = slider else { Issue.record("not a slider"); return }
        #expect(drag.selector.traits == ["adjustable"])
        let handoff = try request(["handoff", "Tap Allow", "--until", "gone", "--label", "Allow", "--trait", "button", "--device", device])
        guard case .handoff(let watch) = handoff else { Issue.record("not a handoff"); return }
        #expect(((watch.condition?.json["selector"]) as? [String: Any])?["traits"] as? [String] == ["button"])
        let plan = try await CommandService().run(["press", "--label", "Save", "--trait", "button", "--device", device, "--dry-run"])
        let object = try #require(JSONSerialization.jsonObject(with: plan.data) as? [String: Any])
        #expect((object["selector"] as? [String: Any])?["traits"] as? [String] == ["button"])
    }

    @Test func mcpSelectorToolsTakeATraitsArray() throws {
        for name in ["press_element", "set_element_value", "fill_element", "set_slider", "scroll_to_element", "wait_for_element",
                     "long_press", "double_tap", "multi_tap", "drag", "request_handoff"] {
            let tool = try #require(MCPTools.definitions.first { $0.name == name })
            #expect(tool.fields.contains { $0.name == "traits" && $0.kind == .stringArray && !$0.required }, "\(name) lacks traits")
        }
        let press = try #require(MCPTools.definitions.first { $0.name == "press_element" })
        let args = try press.command(["device": .string(device), "by": "label", "text": "Save", "traits": .array(["button", "selected"])])
        #expect(args.contains("--trait=button") && args.contains("--trait=selected"))
        #expect(try request(args).addressed?.operation == "press-label")
        guard case .physicalInput(let input) = try request(args) else { Issue.record("not physical input"); return }
        #expect(input.operands == ["Save", "--trait", "button,selected"])
        let plain = try press.command(["device": .string(device), "by": "label", "text": "Save"])
        #expect(!plain.contains { $0.hasPrefix("--trait") })
        let unknown = try press.command(["device": .string(device), "by": "label", "text": "Save", "traits": .array(["textField"])])
        #expect(throws: (any Error).self) { try request(unknown) }
        let handoff = try #require(MCPTools.definitions.first { $0.name == "request_handoff" })
        let watch = try handoff.command(["device": .string(device), "platform": "physical", "message": "Tap Allow", "until": "gone",
                                         "by": "label", "text": "Allow", "traits": .array(["button"])])
        #expect(watch.contains("--trait=button"))
        // Traits without a selector on a point gesture are refused, not dropped.
        let tap = try #require(MCPTools.definitions.first { $0.name == "double_tap" })
        let bare = try tap.command(["device": .string(device), "platform": "physical", "x": 0.5, "y": 0.5, "traits": .array(["button"])])
        #expect(throws: (any Error).self) { try request(bare) }
    }

    /// The Inspector's cursor on an Apple TV reads no traits: it does not take
    /// a selector with traits, so another route or a refusal does.
    @Test func theInspectorsCursorDoesNotTakeTraits() throws {
        #expect(throws: InspectorPress.Unavailable.self) {
            try InspectorPress(selector: AccessibilitySelector(by: "label", text: "Save", traits: ["button"])).checkSelector()
        }
        #expect(throws: Never.self) { try InspectorPress(selector: AccessibilitySelector(by: "label", text: "Save")).checkSelector() }
    }

    @Test func onlyPublicTraitNamesAreAccepted() throws {
        #expect(AccessibilitySelector.traitNames == AccessibilitySnapshot.Node.documentedTraits.map(\.name))
        do { _ = try AccessibilitySelector.parseTraits(["bit33"]); Issue.record("A private bit was accepted") }
        catch { #expect(String(describing: error).contains("one of: button, link, image")) }
    }
}
