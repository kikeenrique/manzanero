import Foundation

/// `press --tap-if-hidden`: a real tap at the centre of an element's frame,
/// for content that accessibility reports hidden although it is drawn in
/// front (docs/guides/direct-accessibility.md#when-accessibility-says-not-visible).
///
/// Accessibility can misplace a SwiftUI list in a panel drawn over a MapKit
/// map: it reports the rows not visible and answers a hit test at their
/// centres with the map, while they are drawn in front and take real touches
/// (docs/verification/simulators.md#a-swiftui-panel-over-a-map-2026-11-26).
/// A plain press refuses such an element, and keeps refusing it: its guards
/// cannot tell it from a covered one. The flag is the caller saying that the
/// element is in front. Two steps, each run as it would alone:
///
/// 1. The press's own selection and guards, read only, up to the hit
///    (`DirectAccessibilityAction.locateForTap`): one match, two snapshots,
///    enabled, the live identifier and frame, the centre on the display, and
///    the application and display rechecked. Accessibility's visibility and
///    its hit test at the centre are read and reported, not relied on. When
///    both say the element can be pressed, the flag refuses: a plain press
///    takes it, with its checks. So the flag acts only where a press refuses
///    at the visibility or the hit guard, and is no way around a press.
/// 2. The `tap` request at that point, normalized to the current interface,
///    with its own lease, guards and quarantine; the tap route maps it to
///    the display's orientation as it maps any tap.
///
/// The tap lands on whatever is drawn at that point: on an element that is
/// truly covered it goes to the covering view. That is the caller's stated
/// risk, and the receipt says the effect is unverified.
struct TapIfHiddenCommand: Sendable, Equatable {
    static let option = "--tap-if-hidden"
    static let route = "tap-at-frame-centre"

    let target: Target
    let selector: AccessibilitySelector
    let pid: Int32?
    /// The read-only first step: the press request with the locate operands.
    let locate: CommandRequest

    init(_ target: Target, selector options: SelectorOptions) throws {
        guard !target.identifier.isEmpty, !target.identifier.hasPrefix("-") else { throw CommandFailure.usage("Provide a valid device identifier.") }
        let operation = options.operation("press")
        let operands = options.operands + options.trailingOperands + DirectAccessibilityAction.tapLocateOperands
        locate = try .input(target, operation, operands)
        let parsed = try DirectAccessibilityAction(CoreDeviceInput(device: target.identifier, operation: operation, operands: operands))
        self.target = target
        selector = parsed.selector
        pid = parsed.pid
    }

    static let focusRefusal = "press \(option) is refused on an Apple TV: it is driven by focus and has no touch to tap with; nothing was sent"
    static let watchRefusal = "press \(option) is refused on an Apple Watch: it is for iPhone and iPad screens; on a watch, tap a point read from a fresh screenshot. Nothing was sent."
    static let pressableRefusal = "accessibility reports the element visible and its hit test at the element's centre answers it, so a plain press takes it with its checks; \(option) acts only on an element that press refuses as not visible or covered. Nothing was sent"

    struct Steps {
        /// Runs one step's request (with its own lease, guards and quarantine).
        let perform: (CommandRequest) async throws -> CommandOutput
        /// `appleTV`, `appleWatch` or nil, read before anything is sent.
        let family: () async throws -> String?
    }

    /// The tap request for a locate step's result, and the normalized point.
    func tapRequest(_ located: [String: Any]) throws -> (request: CommandRequest, x: Double, y: Double) {
        guard let normalized = located["normalized"] as? [String: Any],
              let x = (normalized["x"] as? NSNumber)?.doubleValue, let y = (normalized["y"] as? NSNumber)?.doubleValue,
              x.isFinite, y.isFinite, (0...1).contains(x), (0...1).contains(y) else {
            throw CommandFailure(.internal, "press \(Self.option): the locate step gave no point to tap. Nothing was sent.", inputSent: .none)
        }
        return (try .input(target, "tap", [Self.format(x), Self.format(y)]), x, y)
    }

    /// Six decimals: finer than a point on any display, within tap's 16-bit resolution.
    static func format(_ value: Double) -> String { String(format: "%.6f", value) }

    func run(_ steps: Steps, isolation: isolated (any Actor)? = #isolation) async throws -> CommandOutput {
        switch try await steps.family() {
        case "appleTV": throw CommandFailure.unsupported("\(Self.focusRefusal).")
        case "appleWatch": throw CommandFailure.unsupported(Self.watchRefusal)
        default: break
        }
        let located: [String: Any]
        do {
            located = FillCommand.object(try await steps.perform(locate).data)
        } catch let failure as CommandFailure {
            throw CommandFailure(failure.code, "press \(Self.option): \(failure.description)", inputSent: failure.inputSent)
        }
        let (tap, x, y) = try tapRequest(located)
        let tapped: [String: Any]
        do {
            tapped = FillCommand.object(try await steps.perform(tap).data)
        } catch let failure as CommandFailure {
            throw CommandFailure(failure.code, "press \(Self.option): the tap at \(Self.format(x)), \(Self.format(y)) (the element's frame centre) failed: \(failure.description)",
                                 inputSent: failure.inputSent)
        }
        let data = try JSONSerialization.data(withJSONObject: Self.receipt(located: located, tap: tapped, target: target, x: x, y: y),
                                              options: [.prettyPrinted, .sortedKeys])
        return CommandOutput(data: data)
    }

    /// What was read, what was not relied on, where the tap went, and that
    /// its effect is unverified.
    static func receipt(located: [String: Any], tap: [String: Any], target: Target, x: Double, y: Double) -> [String: Any] {
        let accessibility = located["accessibility"] as? [String: Any] ?? [:]
        let visible = accessibility["visible"] as? Bool
        let answeredItself = accessibility["hitAtCentre"] as? String == "the-element"
        let hitElement = accessibility["hitElement"] as? String
        let hit = answeredItself ? "the element itself" : "another element (\(hitElement ?? "attributes unavailable"))"
        let note = "A tap at the centre of the element's frame, not an accessibility press. Accessibility reported the element "
            + "\(visible == false ? "not visible" : "visible"), and its hit test at the element's centre answered \(hit); neither was relied on. "
            + "The tap went to whatever is drawn at that point: the element if it is in front, otherwise the view that covers it. "
            + "Its effect is unverified: look at the screen or read the tree."
        var receipt: [String: Any] = ["operation": "press", "route": route, "platform": target.platform.rawValue, "device": target.identifier,
            "status": "tapped", "accessibilityPress": false, "verified": false, "effectVerified": false,
            "checksNotReliedOn": ["visibility", "centre-hit"], "accessibility": accessibility,
            "point": located["point"] ?? NSNull(), "normalized": ["x": x, "y": y], "coordinateSpace": "device-logical-points",
            "interface": located["interface"] ?? NSNull(), "note": note, "locate": located, "tap": tap]
        for key in ["selector", "application", "target", "letterboxOffset"] { if let value = located[key] { receipt[key] = value } }
        return receipt
    }

    /// The `--dry-run` plan, with the plans of its steps.
    func plan(locate locatePlan: [String: Any], tap tapPlan: [String: Any]) -> [String: Any] {
        ["operation": "press", "route": Self.route, "platform": target.platform.rawValue, "device": target.identifier,
         "selector": selector.json, "pid": pid.map { Int($0) as Any } ?? NSNull(), "accessibilityPress": false,
         "steps": ["locate": locatePlan, "tap": tapPlan],
         "tapPoint": "The element's frame centre, normalized to the current interface, from the locate step; the tap plan shows 0.5, 0.5 in its place.",
         "execution": "Refused on an Apple TV or an Apple Watch. Read only: the press's selection (one match, two snapshots), enabled, live identifier and frame, the centre on the display, one hit test at it and the application and display rechecked; accessibility's visibility and that hit test are reported and not relied on, and an element that both say a press can take is refused. Then one tap at that point through the tap route, with its own lease and guards. No accessibility press; the effect is not verified; nothing is retried. Nothing is queried by this dry run."]
    }
}
