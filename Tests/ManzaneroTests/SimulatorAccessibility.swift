import Foundation
import Testing
@testable import Manzanero

/// A scripted simulator AX peer behind the CoreSimulator carrier: it reads the
/// project's request archives and answers with AXPTranslatorResponse archives,
/// as the bridge does after archiving the framework's reply. No simulator.
/// A clock that only the code under test advances, by sleeping.
final class VirtualClock: @unchecked Sendable {
    private(set) var instant = ContinuousClock.now
    private(set) var slept: Duration = .zero
    var now: () -> ContinuousClock.Instant { { [unowned self] in instant } }
    var sleep: (Duration) -> Void { { [unowned self] in instant = instant.advanced(by: $0); slept += $0 } }
    /// Time a request took, which is not a sleep of the code under test.
    func elapse(_ duration: Duration) { instant = instant.advanced(by: duration) }
}

final class SimulatorAXFixture: @unchecked Sendable {
    typealias Token = AccessibilityWaitTests.Token

    /// As the wait fixture's response, but resultData may be nil.
    @objc(ADCAXSimulatorTestResponse)
    final class Response: NSObject, NSSecureCoding {
        static var supportsSecureCoding: Bool { true }
        let kind: UInt64
        let translation: Token?
        let result: NSObject?
        /// The reply's error: 8 is the simulator's refusal of a point over no element.
        let error: Int
        init(kind: UInt64, translation: Token? = nil, result: NSObject?, error: Int = 0) {
            self.kind = kind; self.translation = translation; self.result = result; self.error = error
        }
        required init?(coder: NSCoder) { return nil }
        func encode(with coder: NSCoder) {
            coder.encode(Int(kind), forKey: "associatedRequestType"); coder.encode(kind == 2 ? 52 : 0, forKey: "attribute")
            coder.encode(error, forKey: "error"); coder.encode(0, forKey: "notification")
            coder.encode(translation, forKey: "associatedTranslationObject"); coder.encode(result, forKey: "resultData")
        }
    }

    struct Element {
        var id = 2
        var identifier: String? = "fixture.target"
        var label: String? = "Target"
        var value: String?
        var visible: Bool? = true
        var enabled: Bool? = true
        var frame = NSRect(x: 100, y: 200, width: 80, height: 40)
        /// The live focused attribute (28); nil leaves it out.
        var focused: Bool?
    }
    /// The element the application's focused-element attribute (19) names; nil answers none.
    var focusedElement: Int?
    /// A hit on an element answers this other object for it, as UIKit does
    /// for a plain table row; its identifier and label are the element's
    /// unless these say otherwise.
    var hitHandle: Int?
    var hitHandleIdentifier: String?
    var hitHandleLabel: String?
    /// The element whose live attributes (type 5) every query answers; nil
    /// answers the first element's.
    var liveElement: Int?
    /// Attribute lists of live-attribute requests (type 5), in order.
    private(set) var attributeQueries: [[UInt64]] = []

    var pid: Int32 = 42
    var elements: [Element] = []
    /// Requests seen, as (type, action).
    private(set) var requests: [(kind: UInt64, action: UInt64)] = []
    var timeouts: [Duration] = []
    /// Answer to a press or scroll; nil throws a carrier failure after sending.
    var actionResult: Bool? = true
    var onAction: (() -> Void)?
    var emptySnapshot = false
    /// Full-depth (48) snapshots come back empty, as SpringBoard's do.
    var emptyAtFullDepth = false
    /// Full-depth snapshots that come back empty before one answers.
    var emptyFullDepthAnswers = 0
    /// Shallow snapshots still empty before one answers.
    var emptyShallowAnswers = 0
    /// A shallow snapshot has a record cut at the depth limit, as the Home
    /// Screen's has; false makes it the whole tree.
    var cutAtShallowDepth = true
    /// Depths requested by snapshots, in order.
    private(set) var snapshotDepths: [UInt64] = []
    /// Whether each of those snapshots asked for the visibility attribute.
    private(set) var snapshotVisibility: [Bool] = []
    /// A snapshot that asks for the visibility attribute runs into the
    /// simulator's time budget at any depth, and one without it answers
    /// whole: the iPhone Duo simulator's SpringBoard.
    var visibilityOverBudget = false
    /// Snapshots answered empty at once after the first one, while the
    /// application is still building the snapshot it abandoned.
    var busyAnswers = 0
    /// Snapshots without the visibility attribute that, once the busy
    /// answers are over, wait behind the abandoned snapshot and come back
    /// empty after the budget (the iPhone Duo simulator folded, 2026-12-11).
    var staleAnswers = 0
    /// The application is SpringBoard, its elements under its Home Screen window.
    var homeScreen = false
    /// The frontmost request answers without an application.
    var noFrontmost = false
    /// The frontmost request is refused with this error, as the iPhone Duo
    /// simulator's was in the first seconds after a boot (17 and 18).
    var refusedFrontmost: Int?
    var frontmostPIDs: [Int32] = []
    var failKind: UInt64?
    /// Answer to the settable query (type 3).
    var settable = true
    /// Values received by set-value requests (type 8), in order.
    private(set) var setValues: [String] = []
    /// The value attribute (53) a read-back returns; set-value replaces it
    /// unless `transform` changes it first.
    var currentValue: String?
    var transform: (String) -> String = { $0 }
    /// The display information every read returns.
    var displayInfo = SimulatorInputTests.displayJSON()
    /// The application root's frame: the window, in the window's own points.
    var rootFrame = NSRect(x: 0, y: 0, width: 390, height: 844)
    /// With a host PID, snapshots are a page's: rooted at that host's remote element.
    var hostPID: Int32?
    /// Where the host's web view starts on the screen: the first page
    /// snapshot has its frames relative to it, later ones on the screen, as a
    /// simulator answers (2026-11-22).
    var hostOffset = NSPoint.zero
    private var hostedReads = 0
    /// An application in a window smaller than the screen, as an iPad's
    /// Windowed Apps show it (2026-11-28): the elements sit in a `UIWindow`
    /// record of this size at (0, 0), their frames in the window's own
    /// coordinates, while hits land on them at `windowOrigin` (interface points).
    var window: NSSize?
    var windowOrigin = NSPoint.zero
    /// A second, empty window of the process at (0, 0), beside `window`.
    var extraWindow: NSSize?
    /// One element in a screen-sized window of the same process, framed in
    /// screen points, as the software keyboard's window is.
    var screenElement: Element?
    /// SpringBoard: container hits outside the window answer it, and its
    /// snapshot holds these cards (identifier, frame in native points).
    var springBoardPID: Int32?
    var cards: [(identifier: String, frame: NSRect)] = []
    /// Cards that read not visible, as the front window's does under Stage Manager.
    var hiddenCards: Set<String> = []
    /// Another application's window over part of the screen (interface
    /// points): container hits there answer its process, as a window in
    /// front of the application's does.
    var coveredBy: NSRect?
    /// SpringBoard refuses its snapshot with error 8, as an iPad simulator's
    /// did once three windows were arranged side by side (2026-12-05).
    var springBoardRefuses = false
    /// Element hits that answer no element are refused with a reply whose
    /// error is 8, as the simulator refuses a point over no element.
    var refuseMissedElementHits = false
    /// Every container hit (client type 2) is refused with this error, as
    /// the iPhone Duo simulator's centre hit was in the first seconds after
    /// a boot (error 8, 2026-12-12).
    var refusedContainerHit: Int?
    /// Hit points as sent (after the interface-to-native mapping).
    private(set) var hitPoints: [NSPoint] = []
    /// The client type of each hit test as archived (the bridge keeps it).
    private(set) var hitClientTypes: [UInt64] = []

    var kinds: [UInt64] { requests.map(\.kind) }

    func carrier() -> SimulatorAccessibilitySession.Carrier {
        { [self] request, timeout in try answer(request, timeout: timeout) }
    }

    /// Advanced only by the session's pauses, so tests never wait.
    let clock = VirtualClock()

    func session(lifetime: Duration = .seconds(30)) -> SimulatorAccessibilitySession {
        SimulatorAccessibilitySession(carrier: carrier(), lifetime: lifetime, now: clock.now, cancelled: { false }, sleep: clock.sleep)
    }

    private func answer(_ request: Data, timeout: Duration) throws -> Data {
        guard case .object("AXPTranslatorRequest", let fields) = try KeyedArchiveInspector.decodeProtocol(request),
              let kind = fields["requestType"]?.unsignedInteger, let action = fields["actionType"]?.unsignedInteger else {
            throw CommandFailure(description: "Bad fixture request")
        }
        requests.append((kind, action))
        timeouts.append(timeout)
        if kind == failKind { throw CommandFailure(.transportFailed, "Simulator accessibility request failed: fixture", inputSent: .unknown) }
        let response: Response
        switch kind {
        case 1:
            var asked = pid
            if let springBoardPID, case .dictionary(let parameters) = fields["parameters"],
               parameters["pid"]?.unsignedInteger == UInt64(springBoardPID) { asked = springBoardPID }
            response = Response(kind: 1, result: Token(1, pid: asked, application: true))
        case 2:
            guard case .dictionary(let parameters) = fields["parameters"], case .dictionary(let parameter) = parameters["parameter"] ?? .null,
                  let depth = parameter["maxDepth"]?.unsignedInteger else { throw CommandFailure(description: "Bad fixture snapshot") }
            if let springBoardPID, case .object(_, let translation) = fields["translation"] ?? .null,
               translation["pid"]?.unsignedInteger == UInt64(springBoardPID) {
                let root = Token(1, pid: springBoardPID, application: true)
                if springBoardRefuses {
                    response = Response(kind: 2, translation: root, result: nil, error: 8)
                    break
                }
                let children = cards.enumerated().map { index, card in
                    record(Token(71 + index, pid: springBoardPID), label: "Probe", identifier: card.identifier,
                           visible: !hiddenCards.contains(card.identifier), frame: card.frame,
                           bundle: "com.apple.springboard")
                }
                response = Response(kind: 2, translation: root, result: record(root, label: " ", identifier: nil, visible: true,
                    frame: NSRect(x: 0, y: 0, width: 390, height: 844), children: children, bundle: "com.apple.springboard"))
                break
            }
            let root = Token(1, pid: pid, application: true)
            snapshotDepths.append(depth)
            var empty = emptySnapshot || (emptyAtFullDepth && depth == 48)
            if depth < 48, emptyShallowAnswers > 0 { emptyShallowAnswers -= 1; empty = true }
            if depth == 48, emptyFullDepthAnswers > 0 { emptyFullDepthAnswers -= 1; empty = true }
            var asksVisibility = false
            if case .array(let asked) = parameter["attributes"] ?? .null { asksVisibility = asked.contains { $0.unsignedInteger == 2025 } }
            snapshotVisibility.append(asksVisibility)
            if snapshotDepths.count > 1, busyAnswers > 0 {
                // Still building the abandoned snapshot: empty, at once.
                busyAnswers -= 1
                response = Response(kind: 2, translation: root, result: nil)
                break
            }
            if !asksVisibility, staleAnswers > 0 {
                staleAnswers -= 1
                clock.elapse(.seconds(3))
                response = Response(kind: 2, translation: root, result: nil)
                break
            }
            if visibilityOverBudget, asksVisibility { empty = true }
            // A snapshot past the budget comes back empty after the budget's
            // three seconds, not at once.
            if (emptyAtFullDepth && depth == 48) || (visibilityOverBudget && asksVisibility) { clock.elapse(.seconds(3)) }
            let shift = hostPID != nil && hostedReads > 0 ? hostOffset : .zero
            if hostPID != nil { hostedReads += 1 }
            var children = elements.map { record(Token($0.id, pid: pid), label: $0.label, identifier: $0.identifier,
                                                 value: $0.value, visible: asksVisibility ? $0.visible : nil,
                                                 frame: $0.frame.offsetBy(dx: shift.x, dy: shift.y)) }
            if let hostPID {
                // A page: rooted at the host's remote element.
                response = Response(kind: 2, translation: root, result: record(Token(77, pid: hostPID), label: nil, identifier: nil, visible: true,
                    frame: rootFrame, children: children, remote: true))
                break
            }
            // A depth-limited snapshot cuts records: their count stays, their children go.
            if depth < 48, cutAtShallowDepth {
                children.append(record(Token(99, pid: pid), label: "Cut", identifier: nil, visible: true,
                                       frame: NSRect(x: 0, y: 0, width: 10, height: 10), reportedChildren: 3))
            }
            if let window {
                children = [record(Token(50, pid: pid), label: nil, identifier: nil, visible: true,
                                   frame: NSRect(origin: .zero, size: window), children: children)]
                if let screenElement {
                    let element = record(Token(screenElement.id, pid: pid), label: screenElement.label, identifier: screenElement.identifier,
                                         visible: screenElement.visible, frame: screenElement.frame)
                    children.append(record(Token(60, pid: pid), label: nil, identifier: nil, visible: true,
                                           frame: NSRect(x: 0, y: 0, width: 390, height: 844), children: [element]))
                }
                if let extraWindow {
                    children.append(record(Token(61, pid: pid), label: nil, identifier: nil, visible: true,
                                           frame: NSRect(origin: .zero, size: extraWindow)))
                }
            }
            if homeScreen {
                children = [record(Token(51, pid: pid), label: nil, identifier: nil, visible: true, frame: NSRect(x: 0, y: 0, width: 390, height: 844),
                                   children: children, bundle: "com.apple.springboard", className: "SBHomeScreenWindow")]
            }
            response = Response(kind: 2, translation: root, result: empty ? nil :
                record(root, label: "App", identifier: nil, visible: true, frame: rootFrame,
                       children: children, bundle: homeScreen ? "com.apple.springboard" : "com.example.fixture"))
        case 4:
            let current = frontmostPIDs.isEmpty ? pid : frontmostPIDs.removeFirst()
            if let refusedFrontmost {
                response = Response(kind: 4, result: nil, error: refusedFrontmost)
            } else {
                response = Response(kind: 4, result: noFrontmost ? nil : Token(1, pid: current, application: true))
            }
        case 5:
            var queried: [UInt64] = []
            if case .dictionary(let parameters) = fields["parameters"], case .array(let list) = parameters["attributes"] ?? .null {
                queried = list.compactMap(\.unsignedInteger)
            }
            attributeQueries.append(queried)
            if queried == [19] {
                response = Response(kind: 5, result: (focusedElement.map { [19: Token($0, pid: pid)] } ?? [:]) as NSDictionary)
                break
            }
            if queried == [32], case .object(_, let translation) = fields["translation"] ?? .null,
               let asked = translation["objectID"]?.unsignedInteger {
                // The read that completes a snapshot taken without the
                // visibility attribute: each element's own answer.
                let visible = elements.first { UInt64($0.id) == asked }.map(\.visible) ?? true
                response = Response(kind: 5, result: (visible.map { [32: NSNumber(value: $0)] } ?? [:]) as NSDictionary)
                break
            }
            let element = liveElement.map { elements[$0] } ?? elements.first ?? Element()
            var live: [Int: Any] = [21: NSValue(rect: element.frame)]
            if queried.contains(28), let focused = element.focused { live[28] = NSNumber(value: focused) }
            if let enabled = element.enabled { live[27] = NSNumber(value: enabled) }
            if let visible = element.visible { live[32] = NSNumber(value: visible) }
            if let identifier = element.identifier { live[25] = identifier }
            if queried == [3, 21, 25] {
                live[25] = hitHandleIdentifier ?? element.identifier
                live[3] = hitHandleLabel ?? element.label
            }
            if let currentValue { live[53] = currentValue }
            response = Response(kind: 5, result: live as NSDictionary)
        case 3:
            #expect(fields["attributeType"]?.unsignedInteger == 53)
            response = Response(kind: 3, result: NSNumber(value: settable))
        case 8:
            guard fields["attributeType"]?.unsignedInteger == 53, case .dictionary(let parameters) = fields["parameters"],
                  case .string(let value) = parameters["value"] ?? .null else { throw CommandFailure(description: "Bad fixture set-value") }
            onAction?()
            setValues.append(value)
            guard actionResult != nil else { throw CommandFailure(.transportFailed, "Simulator accessibility request failed: no reply", inputSent: .unknown) }
            currentValue = transform(value)
            response = Response(kind: 8, result: nil)
        case 6:
            guard case .dictionary(let parameters) = fields["parameters"], case .object(_, let point) = parameters["point"] ?? .null,
                  case .string(let text) = point["NS.pointval"] ?? .null else { throw CommandFailure(description: "Bad fixture hit") }
            hitPoints.append(NSPointFromString(text))
            hitClientTypes.append(fields["clientType"]?.unsignedInteger ?? 99)
            // Elements are hit in native portrait points, as the simulator
            // does, and a windowed application's at the window's place.
            let asked = NSPointFromString(text)
            let hit = elements.first { element in
                NSPointInRect(asked, nativeFrame(window == nil ? element.frame : element.frame.offsetBy(dx: windowOrigin.x, dy: windowOrigin.y)))
            } ?? screenElement.flatMap { NSPointInRect(asked, nativeFrame($0.frame)) ? $0 : nil }
            let container = fields["clientType"]?.unsignedInteger == 2
            if container, let refusedContainerHit {
                response = Response(kind: 6, result: nil, error: refusedContainerHit)
                break
            }
            if let coveredBy, NSPointInRect(asked, nativeFrame(coveredBy)) {
                response = container ? Response(kind: 6, result: Token(80, pid: 55)) : Response(kind: 6, result: nil, error: 8)
                break
            }
            if hit == nil, container, let springBoardPID, let window,
               !NSPointInRect(asked, nativeFrame(NSRect(origin: windowOrigin, size: window))) {
                response = Response(kind: 6, result: Token(70, pid: springBoardPID))
                break
            }
            if hit == nil, !container, refuseMissedElementHits {
                response = Response(kind: 6, result: nil, error: 8)
                break
            }
            response = Response(kind: 6, result: Token(hit.map { hitHandle ?? $0.id } ?? 1, pid: pid, application: hit == nil))
        case 7:
            onAction?()
            guard let actionResult else { throw CommandFailure(.transportFailed, "Simulator accessibility request failed: no reply", inputSent: .unknown) }
            response = Response(kind: 7, result: NSNumber(value: actionResult))
        default:
            throw CommandFailure(description: "Unexpected fixture request type \(kind)")
        }
        let coder = NSKeyedArchiver(requiringSecureCoding: true)
        coder.setClassName("AXPTranslatorResponse", for: Response.self)
        coder.setClassName("AXPTranslationObject", for: Token.self)
        coder.encode(response, forKey: NSKeyedArchiveRootObjectKey)
        coder.finishEncoding()
        return coder.encodedData
    }

    /// An interface frame (the tree's) in native portrait points of a 390 × 844
    /// screen, for the fixture's display rotation.
    private func nativeFrame(_ frame: NSRect) -> NSRect {
        guard let display = try? SimulatorDisplay(displayInfo), display.rotation != 0 else { return frame }
        let mapping = SimulatorHitMapping()
        mapping.update(display, SimulatorDeviceTests.info())
        let a = mapping.native(frame.minX, frame.minY), b = mapping.native(frame.maxX, frame.maxY)
        return NSRect(x: min(a.0, b.0), y: min(a.1, b.1), width: abs(a.0 - b.0), height: abs(a.1 - b.1))
    }

    private func record(_ token: Token, label: String?, identifier: String?, value: String? = nil, visible: Bool?,
                        frame: NSRect, children: [NSDictionary] = [], reportedChildren: Int? = nil, remote: Bool = false,
                        bundle: String = "com.example.fixture", className: String? = nil) -> NSDictionary {
        var attributes: [Int: Any] = [3003: bundle]
        if remote { attributes[5003] = "AXRemoteElement" }
        if let className { attributes[5003] = className }
        attributes[2001] = label
        attributes[5019] = identifier
        attributes[2006] = value
        attributes[2025] = visible.map { NSNumber(value: $0) }
        attributes[2003] = NSValue(rect: frame)
        return ["UIAccessibilitySnapshotKeyElement": token, "UIAccessibilitySnapshotKeyChildren": children,
                "UIAccessibilitySnapshotKeyChildrenCount": reportedChildren ?? children.count,
                "UIAccessibilitySnapshotKeyAttributes": attributes as NSDictionary] as NSDictionary
    }
}

@Suite(.cleansLeaseDirectories)
struct SimulatorAccessibilityTests {
    static let uuid = SimulatorDeviceTests.uuid
    static let screen = SimulatorDeviceTests.info()

    /// Responses captured from an iPhone 17e simulator (iOS 27.2) while the
    /// Home Screen was frontmost: the frontmost request's answer, and the empty
    /// answer to its full-depth snapshot.
    static let capturedFrontmost = Data(base64Encoded: "YnBsaXN0MDDUAQIDBAUGBwpYJHZlcnNpb25ZJGFyY2hpdmVyVCR0b3BYJG9iamVjdHMSAAGGoF8QD05TS2V5ZWRBcmNoaXZlctEICVRyb290gAGmCwwbKSoxVSRudWxs2A0ODxAREhMUFRYXGBYYGBpWJGNsYXNzXxAcYXNzb2NpYXRlZE5vdGlmaWNhdGlvbk9iamVjdFpyZXN1bHREYXRhWWF0dHJpYnV0ZV8QG2Fzc29jaWF0ZWRUcmFuc2xhdGlvbk9iamVjdFxub3RpZmljYXRpb25VZXJyb3JfEBVhc3NvY2lhdGVkUmVxdWVzdFR5cGWABYAAgAIQAIAAEATXDRwdHh8gISIjFiUlFihTcGlkXnJhd0VsZW1lbnREYXRhXxAUaXNBcHBsaWNhdGlvbkVsZW1lbnRfEBNkaWRQb3B1bGRhdGVBcHBJbmZvXxATYnJpZGdlRGVsZWdhdGVUb2tlblhvYmplY3RJRIAEEgABPr+AAAkJgACAAxQAAAAAAAAAAJqw33WR8WuP0issLS5aJGNsYXNzbmFtZVgkY2xhc3Nlc18QFEFYUFRyYW5zbGF0aW9uT2JqZWN0oi8wXxAUQVhQVHJhbnNsYXRpb25PYmplY3RYTlNPYmplY3TSKywyM18QFUFYUFRyYW5zbGF0b3JSZXNwb25zZaI0MF8QFUFYUFRyYW5zbGF0b3JSZXNwb25zZQAIABEAGgAkACkAMgA3AEkATABRAFMAWgBgAHEAeACXAKIArADKANcA3QD1APcA+QD7AP0A/wEBARABFAEjAToBUAFmAW8BcQF2AXgBeQF6AXwBfgGPAZQBnwGoAb8BwgHZAeIB5wH/AgIAAAAAAAACAQAAAAAAAAA1AAAAAAAAAAAAAAAAAAACGg==")!
    static let capturedEmptySnapshot = Data(base64Encoded: "YnBsaXN0MDDUAQIDBAUGBwpYJHZlcnNpb25ZJGFyY2hpdmVyVCR0b3BYJG9iamVjdHMSAAGGoF8QD05TS2V5ZWRBcmNoaXZlctEICVRyb290gAGmCwwcKisyVSRudWxs2A0ODxAREhMUFRYWGBkaGhtWJGNsYXNzXxAcYXNzb2NpYXRlZE5vdGlmaWNhdGlvbk9iamVjdFpyZXN1bHREYXRhWWF0dHJpYnV0ZV8QG2Fzc29jaWF0ZWRUcmFuc2xhdGlvbk9iamVjdFxub3RpZmljYXRpb25VZXJyb3JfEBVhc3NvY2lhdGVkUmVxdWVzdFR5cGWABYAAgAAQNIACEAAQAtcNHR4fICEiIyQWJiYWKVNwaWRecmF3RWxlbWVudERhdGFfEBRpc0FwcGxpY2F0aW9uRWxlbWVudF8QE2RpZFBvcHVsZGF0ZUFwcEluZm9fEBNicmlkZ2VEZWxlZ2F0ZVRva2VuWG9iamVjdElEgAQSAAE+v4AACQmAAIADFAAAAAAAAAAAmrDfdZHxa4/SLC0uL1okY2xhc3NuYW1lWCRjbGFzc2VzXxAUQVhQVHJhbnNsYXRpb25PYmplY3SiMDFfEBRBWFBUcmFuc2xhdGlvbk9iamVjdFhOU09iamVjdNIsLTM0XxAVQVhQVHJhbnNsYXRvclJlc3BvbnNlojUxXxAVQVhQVHJhbnNsYXRvclJlc3BvbnNlAAgAEQAaACQAKQAyADcASQBMAFEAUwBaAGAAcQB4AJcAogCsAMoA1wDdAPUA9wD5APsA/QD/AQEBAwESARYBJQE8AVIBaAFxAXMBeAF6AXsBfAF+AYABkQGWAaEBqgHBAcQB2wHkAekCAQIEAAAAAAAAAgEAAAAAAAAANgAAAAAAAAAAAAAAAAAAAhw=")!

    static func environment(_ fixture: SimulatorAXFixture, state: String = "Booted",
                            sessions: SessionCounter = SessionCounter(), family: String = "") -> SimulatorEnvironment {
        var environment = SimulatorEnvironment(lookup: { _ in
            var info = SimulatorDeviceTests.info(state)
            info.family = family
            return info
        },
                             accessibility: { _, lifetime in sessions.count += 1; sessions.lifetimes.append(lifetime); return fixture.session(lifetime: lifetime) })
        environment.displayInfo = { _ in fixture.displayInfo }
        return environment
    }

    final class SessionCounter: @unchecked Sendable { var count = 0; var lifetimes: [Duration] = [] }

    /// A registry in a fresh directory of its own, for tests that take leases.
    /// Without a directory, the new one is removed after the test by
    /// `.cleansLeaseDirectories`, which the calling suite must carry; a caller
    /// that passes a directory removes it itself.
    static func usableLeases(_ directory: URL? = nil) -> DeviceLeaseRegistry {
        guard let directory else {
            return DeviceLeaseRegistry(directory: LeaseDirectories.register("tmp/simulator-leases-\(UUID().uuidString)"))
        }
        return DeviceLeaseRegistry(directory: directory)
    }

    /// The holder note of the simulator's lease file, while it is held.
    static func leaseHolder(_ directory: URL) -> String {
        (try? String(contentsOf: directory.appendingPathComponent("\(uuid).lock"), encoding: .utf8)) ?? ""
    }

    /// A registry that cannot create its directory: taking a lease fails, so a
    /// successful command proves no lease was taken.
    static func unusableLeases() throws -> DeviceLeaseRegistry {
        let blocker = LeaseDirectories.register("tmp/simulator-lease-blocker-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: blocker.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data().write(to: blocker)
        return DeviceLeaseRegistry(directory: blocker.appendingPathComponent("leases"))
    }

    static func service(_ fixture: SimulatorAXFixture, state: String = "Booted", leases: DeviceLeaseRegistry? = nil,
                        sessions: SessionCounter = SessionCounter(), family: String = "") throws -> CommandService {
        CommandService(leases: try leases ?? unusableLeases(), simulator: environment(fixture, state: state, sessions: sessions, family: family),
                       readinessQuery: { _ in Issue.record("Simulator command queried CoreDevice"); return Data() })
    }

    static func json(_ output: CommandOutput) throws -> [String: Any] {
        try #require(try JSONSerialization.jsonObject(with: output.data) as? [String: Any])
    }

    // MARK: - Parsing and plans

    @Test func treeParsesWithAnOptionalPIDAndRequiresAUUID() throws {
        #expect(try SimulatorInput(device: Self.uuid.lowercased(), operation: "tree", operands: []).device == Self.uuid)
        #expect(try SimulatorInput(device: Self.uuid, operation: "tree", operands: ["0042"]).operands == ["42"])
        #expect(try simulatorInput(["tree", "--pid", "0042", "--simulator", Self.uuid])?.operands == ["42", "--max-nodes", "512"])
        #expect(try simulatorInput(["tree", "--max-nodes", "2048", "--simulator", Self.uuid])?.operands == ["--max-nodes", "2048"])
        for invalid in [["0"], ["x"], ["1", "2"], ["--max-nodes", "0"], ["--max-nodes", "2049"]] {
            #expect(throws: CommandFailure.self) { try SimulatorInput(device: Self.uuid, operation: "tree", operands: invalid) }
        }
        let alias = try #require(throws: CommandFailure.self) { try SimulatorInput(device: "booted", operation: "tree", operands: []) }
        #expect(alias.code == .usage)
        // apps is a simctl wrapper, and a device tree is physical input.
        #expect(try simulatorInput(["apps", "--simulator", Self.uuid]) == nil)
        #expect(try simulatorInput(["tree", "--device", Self.uuid]) == nil)
    }

    @Test(arguments: ["paste", "wake"])
    func multiContactAndPhysicalOnlyOperationsAreRefusedPlainly(operation: String) async throws {
        let failure = try #require(throws: CommandFailure.self) { try SimulatorInput(device: Self.uuid, operation: operation, operands: ["0.5"]) }
        #expect(failure.code == .unsupportedOperation && failure.inputSent == .none && failure.retry == .no)
        #expect(failure.description.contains(operation == "paste" ? "set-value with --id or --label" : "not implemented yet"))
        let fixture = SimulatorAXFixture()
        let command = (operation == "paste" ? ["paste", "0.5"] : ["wake"]) + ["--simulator", Self.uuid]
        for dryRun in [false, true] {
            let refused = try #require(await #expect(throws: CommandFailure.self) { _ = try await Self.service(fixture).run(command, dryRun: dryRun) })
            #expect(refused.code == .unsupportedOperation)
        }
        #expect(fixture.requests.isEmpty)
    }

    @Test func treeDryRunDescribesTheSimulatorRouteWithoutLookingItUp() async throws {
        let fixture = SimulatorAXFixture()
        let service = CommandService(leases: try Self.unusableLeases(), simulator: SimulatorEnvironment(
            lookup: { _ in Issue.record("Dry run looked the simulator up"); return Self.screen },
            accessibility: { _, _ in Issue.record("Dry run opened AX"); return fixture.session() }),
            readinessQuery: { _ in Issue.record("Dry run queried CoreDevice"); return Data() })
        let plan = try Self.json(await service.run(["tree", "--simulator", Self.uuid], dryRun: true))
        #expect(plan["backend"] as? String == "coresimulator-ax" && plan["platform"] as? String == "simulator")
        #expect(plan["operation"] as? String == "tree" && plan["pid"] is NSNull && plan["liveVerified"] as? Bool == false)
        #expect((plan["execution"] as? String)?.contains("frontmost application") == true)
        #expect((plan["deviceLease"] as? String)?.hasPrefix("not taken") == true)
    }

    // MARK: - Tree

    @Test func treeSelectsTheFrontmostApplicationAndKeepsThePhysicalShape() async throws {
        let fixture = SimulatorAXFixture()
        fixture.elements = [.init(identifier: "probe.touch.summary", label: "Probe summary", value: "{\"v\":1}")]
        let sessions = SessionCounter()
        let tree = try Self.json(await Self.service(fixture, sessions: sessions).run(["tree", "--simulator", Self.uuid]))
        // frontmost, application, snapshot, application recheck, frontmost recheck.
        #expect(fixture.kinds == [4, 1, 2, 1, 4] && sessions.count == 1)
        #expect(tree["format"] as? String == "accessibility-tree" && tree["parsedHierarchy"] as? Bool == true)
        #expect(tree["backend"] as? String == "coresimulator-ax" && tree["platform"] as? String == "simulator")
        #expect(tree["transport"] as? String == "coresimulator" && tree["resolvedSimulatorUUID"] as? String == Self.uuid)
        #expect(tree["resolvedCoreDeviceUUID"] == nil && tree["deviceAPIVersion"] == nil && tree["connectionCleanup"] == nil)
        #expect((tree["application"] as? [String: Any])?["selection"] as? String == "frontmost-or-centre-hit")
        #expect((tree["application"] as? [String: Any])?["pid"] as? Int == 42)
        #expect((tree["cleanup"] as? [String: Any])?["subscriptionStop"] as? String == "not-applicable")
        #expect((tree["display"] as? [String: Any])?["orientation"] as? String == "rot0")
        #expect((tree["screen"] as? [String: Any])?["widthPoints"] as? Int == 390)
        #expect((tree["screen"] as? [String: Any])?["orientation"] as? String == "rot0")
        let nodes = try #require(tree["nodes"] as? [[String: Any]])
        #expect(nodes.count == 2 && tree["nodeCount"] as? Int == 2)
        #expect(nodes[1]["identifier"] as? String == "probe.touch.summary" && nodes[1]["value"] as? String == "{\"v\":1}")
        #expect((nodes[1]["nativeAttributes"] as? [String: String])?["3003"] == "com.example.fixture")
        #expect((nodes[1]["frame"] as? [String: Any])?["width"] as? Int == 80)
        #expect(fixture.timeouts.allSatisfy { $0 <= .seconds(5) })
    }

    @Test(arguments: [("rot90", "landscapeRight"), ("rot270", "landscapeLeft")])
    func landscapeUsesTheInterfaceForFramesAndNativePointsForHits(_ current: String, _ sensor: String) async throws {
        let fixture = SimulatorAXFixture()
        fixture.displayInfo = SimulatorInputTests.displayJSON(current: current, sensor: sensor)
        fixture.rootFrame = NSRect(x: 0, y: 0, width: 844, height: 390)
        // A landscape-only position: wholly outside the 390-point native width.
        fixture.elements = [.init(identifier: "fixture.target", label: "Target", frame: NSRect(x: 600, y: 200, width: 80, height: 40))]
        let tree = try Self.json(await Self.service(fixture).run(["tree", "--simulator", Self.uuid]))
        let display = try #require(tree["display"] as? [String: Any])
        #expect(display["orientation"] as? String == current)
        #expect((display["bounds"] as? [String: Any])?["width"] as? Int == 844 && (display["bounds"] as? [String: Any])?["height"] as? Int == 390)
        #expect((tree["screen"] as? [String: Any])?["interfaceWidthPoints"] as? Int == 844)
        // The press guard accepts the frame and hits its centre in native points.
        let press = try Self.json(await Self.service(fixture, leases: Self.usableLeases()).run(["press", "--id", "fixture.target", "--simulator", Self.uuid]))
        #expect(press["status"] as? String == "accepted")
        let hit = try #require(fixture.hitPoints.last)
        let expected = current == "rot90" ? NSPoint(x: 220, y: 204) : NSPoint(x: 170, y: 640)
        #expect(abs(hit.x - expected.x) < 1e-9 && abs(hit.y - expected.y) < 1e-9)
    }

    /// A portrait-only window letterboxed in a landscape interface (an
    /// iPhone Duo's inner display): frames are the window's, so the hit moves
    /// by the window's centred offset before the native mapping.
    @Test func aLetterboxedWindowMovesTheHitByItsCentredOffset() async throws {
        let fixture = SimulatorAXFixture()
        fixture.displayInfo = SimulatorInputTests.displayJSON(current: "rot90", sensor: "landscapeRight")
        fixture.rootFrame = NSRect(x: 0, y: 0, width: 300, height: 390)
        fixture.elements = [.init(identifier: "fixture.target", label: "Target", frame: NSRect(x: 100, y: 200, width: 80, height: 40))]
        let press = try Self.json(await Self.service(fixture, leases: Self.usableLeases()).run(["press", "--id", "fixture.target", "--simulator", Self.uuid]))
        #expect(press["status"] as? String == "accepted")
        // Interface (140 + 272, 220); rot90 maps (x, y) to native (y, 844 - x).
        let hit = try #require(fixture.hitPoints.last)
        #expect(abs(hit.x - 220) < 1e-9 && abs(hit.y - 432) < 1e-9)
    }

    /// A full-screen app whose root reports its frame unrotated (Settings on
    /// the Duo's inner display) is not letterboxed: the hit is not moved.
    @Test func anUnrotatedFullScreenRootDoesNotMoveTheHit() async throws {
        let fixture = SimulatorAXFixture()
        fixture.displayInfo = SimulatorInputTests.displayJSON(current: "rot90", sensor: "landscapeRight")
        fixture.rootFrame = NSRect(x: 0, y: 0, width: 390, height: 844)
        fixture.elements = [.init(identifier: "fixture.target", label: "Target", frame: NSRect(x: 100, y: 200, width: 80, height: 40))]
        let press = try Self.json(await Self.service(fixture, leases: Self.usableLeases()).run(["press", "--id", "fixture.target", "--simulator", Self.uuid]))
        #expect(press["status"] as? String == "accepted")
        // Interface (140, 220) unmoved; rot90 maps (x, y) to native (y, 844 - x).
        let hit = try #require(fixture.hitPoints.last)
        #expect(abs(hit.x - 220) < 1e-9 && abs(hit.y - 704) < 1e-9)
    }

    // MARK: - Applications in windows (an iPad's Windowed Apps)

    static let cardIdentifier = "card:com.example.fixture:sceneID:com.example.fixture-default"

    /// The probe as a 200 x 300 window at (100, 400) of a portrait screen,
    /// with SpringBoard's card for it and one key of a screen-sized window.
    static func windowed() -> SimulatorAXFixture {
        let fixture = SimulatorAXFixture()
        fixture.rootFrame = NSRect(x: 0, y: 0, width: 200, height: 300)
        fixture.window = NSSize(width: 200, height: 300)
        fixture.windowOrigin = NSPoint(x: 100, y: 400)
        fixture.elements = [.init(identifier: "fixture.target", label: "Target", frame: NSRect(x: 20, y: 30, width: 80, height: 40))]
        fixture.screenElement = .init(id: 9, identifier: nil, label: "q", frame: NSRect(x: 4, y: 700, width: 30, height: 40))
        fixture.springBoardPID = 30
        fixture.cards = [(cardIdentifier, NSRect(x: 100, y: 400, width: 200, height: 300))]
        return fixture
    }

    static func node(_ tree: [String: Any], label: String) throws -> [String: Any] {
        try #require((tree["nodes"] as? [[String: Any]])?.first { $0["label"] as? String == label })
    }

    static func frame(_ node: [String: Any]) -> [Double] {
        let frame = node["frame"] as? [String: Any] ?? [:]
        return ["x", "y", "width", "height"].map { (frame[$0] as? NSNumber)?.doubleValue ?? .nan }
    }

    /// The window's elements are reported on the screen, the screen-sized
    /// window's are left as they are, and a press hits the target where it is drawn.
    @Test func aWindowedApplicationOnAnIPadIsReportedAndHitOnTheScreen() async throws {
        let fixture = Self.windowed()
        let tree = try Self.json(await Self.service(fixture, family: "iPad").run(["tree", "--simulator", Self.uuid]))
        #expect(Self.frame(try Self.node(tree, label: "Target")) == [120, 430, 80, 40])
        #expect(Self.frame(try Self.node(tree, label: "q")) == [4, 700, 30, 40])
        #expect(Self.frame(try Self.node(tree, label: "App")) == [100, 400, 200, 300])
        let window = try #require((tree["applicationWindows"] as? [String: Any])?["42"] as? [String: Any])
        #expect(window["placed"] as? Bool == true && window["source"] as? String == "springboard-card")
        let press = try Self.json(await Self.service(fixture, leases: Self.usableLeases(), family: "iPad")
            .run(["press", "--id", "fixture.target", "--simulator", Self.uuid]))
        #expect(press["status"] as? String == "accepted")
        let hit = try #require(fixture.hitPoints.last)
        #expect(hit == NSPoint(x: 160, y: 450))
    }

    /// In landscape the root reports the window's size in the display's
    /// native orientation and SpringBoard its card in native points; the
    /// window is placed in interface points and is never taken as letterboxed.
    @Test func aWindowedApplicationInLandscapeIsPlacedInInterfacePoints() async throws {
        let fixture = Self.windowed()
        fixture.displayInfo = SimulatorInputTests.displayJSON(current: "rot270", sensor: "landscapeLeft")
        fixture.rootFrame = NSRect(x: 0, y: 0, width: 300, height: 200)
        fixture.windowOrigin = NSPoint(x: 400, y: 50)
        fixture.screenElement = nil
        // Interface (400, 50, 200, 300); rot270 maps (x, y) to native (390 - y, x).
        fixture.cards = [(Self.cardIdentifier, NSRect(x: 40, y: 400, width: 300, height: 200))]
        let tree = try Self.json(await Self.service(fixture, family: "iPad").run(["tree", "--simulator", Self.uuid]))
        #expect(Self.frame(try Self.node(tree, label: "Target")) == [420, 80, 80, 40])
        let press = try Self.json(await Self.service(fixture, leases: Self.usableLeases(), family: "iPad")
            .run(["press", "--id", "fixture.target", "--simulator", Self.uuid]))
        #expect(press["status"] as? String == "accepted")
        // Centre (460, 100) in native points, with no letterbox offset added.
        let hit = try #require(fixture.hitPoints.last)
        #expect(abs(hit.x - 290) < 1e-9 && abs(hit.y - 460) < 1e-9)
    }

    /// A card that matches no window (a window behind another is drawn
    /// scaled) leaves the frames as they are, says why, and the refused hit
    /// says that the window's place was not read.
    @Test func aWindowWhosePlaceIsNotReadIsLeftAsItIsAndTheRefusalSaysSo() async throws {
        let fixture = Self.windowed()
        fixture.cards = [(Self.cardIdentifier, NSRect(x: 100, y: 400, width: 198, height: 297))]
        fixture.coveredBy = Self.cover
        fixture.refuseMissedElementHits = true
        let tree = try Self.json(await Self.service(fixture, family: "iPad").run(["tree", "--simulator", Self.uuid]))
        #expect(Self.frame(try Self.node(tree, label: "Target")) == [20, 30, 80, 40])
        let window = try #require((tree["applicationWindows"] as? [String: Any])?["42"] as? [String: Any])
        #expect(window["placed"] as? Bool == false)
        // The card's reason, then the hit measurement's (since 2026-12-05).
        #expect((window["reason"] as? String)?.contains("no window of the application has that size; a window behind another is drawn scaled; by hit tests: ") == true)
        let failure = try #require(await #expect(throws: CommandFailure.self) {
            _ = try await Self.service(fixture, leases: Self.usableLeases(), family: "iPad").run(["press", "--id", "fixture.target", "--simulator", Self.uuid])
        })
        #expect(failure.inputSent == .none && fixture.kinds.filter { $0 == 7 }.isEmpty)
        // Refused before the hit test since 2026-12-01, as a device's is:
        // the guard reads the session's unplaced window first.
        #expect(failure.description.contains("The application is in a window whose place on the screen was not read"))
        #expect(!failure.description.contains("error 8") && failure.description.contains("stage=target-hit"))
    }

    /// The right half of the fixture's window under another application's.
    static let cover = NSRect(x: 200, y: 350, width: 175, height: 400)

    /// Where the card does not give the place, the window is measured by hit
    /// tests as a device's is (the human owner's decision of 2026-12-05): two
    /// cards for the application do not say which is this window, and the
    /// hits do when the window is whole on the screen; covered, it stays
    /// unplaced with both reasons.
    @Test func twoCardsForTheApplicationHaveItsWindowMeasuredByHitTests() async throws {
        let fixture = Self.windowed()
        fixture.cards.append(("card:com.example.fixture:sceneID:com.example.fixture-second", NSRect(x: 0, y: 0, width: 200, height: 300)))
        let tree = try Self.json(await Self.service(fixture, family: "iPad").run(["tree", "--simulator", Self.uuid]))
        #expect(Self.frame(try Self.node(tree, label: "Target")) == [120, 430, 80, 40])
        let window = try #require((tree["applicationWindows"] as? [String: Any])?["42"] as? [String: Any])
        #expect(window["placed"] as? Bool == true && window["source"] as? String == "hit-tests")
        #expect((window["note"] as? String)?.contains("measured by hit tests") == true)
        let covered = Self.windowed()
        covered.cards = fixture.cards
        covered.coveredBy = Self.cover
        let other = try Self.json(await Self.service(covered, family: "iPad").run(["tree", "--simulator", Self.uuid]))
        #expect(Self.frame(try Self.node(other, label: "Target")) == [20, 30, 80, 40])
        let unplaced = try #require((other["applicationWindows"] as? [String: Any])?["42"] as? [String: Any])
        #expect(unplaced["placed"] as? Bool == false && (unplaced["reason"] as? String)?.contains("2 cards") == true)
        #expect((unplaced["reason"] as? String)?.contains("; by hit tests: ") == true)
    }

    /// A snapshot SpringBoard refuses is a reason, not a failure: the
    /// session stays open, the window is measured by hit tests, and a press
    /// lands where the target is drawn.
    @Test func aRefusedSpringBoardSnapshotLeavesTheSessionOpenForTheHitMeasurement() async throws {
        let fixture = Self.windowed()
        fixture.springBoardRefuses = true
        let tree = try Self.json(await Self.service(fixture, family: "iPad").run(["tree", "--simulator", Self.uuid]))
        #expect(Self.frame(try Self.node(tree, label: "Target")) == [120, 430, 80, 40])
        let window = try #require((tree["applicationWindows"] as? [String: Any])?["42"] as? [String: Any])
        #expect(window["placed"] as? Bool == true && window["source"] as? String == "hit-tests")
        let press = try Self.json(await Self.service(fixture, leases: Self.usableLeases(), family: "iPad")
            .run(["press", "--id", "fixture.target", "--simulator", Self.uuid]))
        #expect(press["status"] as? String == "accepted" && fixture.hitPoints.last == NSPoint(x: 160, y: 450))
        let covered = Self.windowed()
        covered.springBoardRefuses = true
        covered.coveredBy = Self.cover
        let other = try Self.json(await Self.service(covered, family: "iPad").run(["tree", "--simulator", Self.uuid]))
        let unplaced = try #require((other["applicationWindows"] as? [String: Any])?["42"] as? [String: Any])
        #expect(unplaced["placed"] as? Bool == false && (unplaced["reason"] as? String)?.contains("was refused (error 8)") == true)
    }

    /// An iPhone simulator's application smaller than the display (a split
    /// view pane on an iPhone Duo's inner display) is measured by hit tests
    /// alone, with no request to SpringBoard, without
    /// MANZANERO_WINDOW_PLACE=hits (the human owner's decision of 2026-12-05).
    @Test func anIPhoneSimulatorsWindowIsMeasuredByHitTestsWithoutAskingSpringBoard() async throws {
        let fixture = Self.windowed()
        let tree = try Self.json(await Self.service(fixture, family: "iPhone").run(["tree", "--simulator", Self.uuid]))
        #expect(Self.frame(try Self.node(tree, label: "Target")) == [120, 430, 80, 40])
        let window = try #require((tree["applicationWindows"] as? [String: Any])?["42"] as? [String: Any])
        #expect(window["placed"] as? Bool == true && window["source"] as? String == "hit-tests")
        // One snapshot only, the application's: SpringBoard's tree was not read.
        #expect(fixture.kinds.filter { $0 == 2 }.count == 1)
    }

    /// A root of the display's size does not make an application full
    /// screen: Settings and Safari in a split view pane of an iPhone Duo
    /// simulator report the display with pane-sized windows under it
    /// (2026-12-05), and were read as full screen with the pane's own frames.
    /// The window is told from the application's windows and placed.
    @Test func aPaneUnderARootOfTheDisplaysSizeIsPlaced() async throws {
        let fixture = Self.windowed()
        fixture.rootFrame = NSRect(x: 0, y: 0, width: 390, height: 844)
        let tree = try Self.json(await Self.service(fixture, family: "iPhone").run(["tree", "--simulator", Self.uuid]))
        #expect(Self.frame(try Self.node(tree, label: "Target")) == [120, 430, 80, 40])
        #expect(Self.frame(try Self.node(tree, label: "q")) == [4, 700, 30, 40])
        #expect(Self.frame(try Self.node(tree, label: "App")) == [100, 400, 200, 300])
        let window = try #require((tree["applicationWindows"] as? [String: Any])?["42"] as? [String: Any])
        #expect(window["placed"] as? Bool == true && window["source"] as? String == "hit-tests")
        let press = try Self.json(await Self.service(fixture, leases: Self.usableLeases(), family: "iPhone")
            .run(["press", "--id", "fixture.target", "--simulator", Self.uuid]))
        #expect(press["status"] as? String == "accepted" && fixture.hitPoints.last == NSPoint(x: 160, y: 450))
    }

    /// A full-screen application stays one: with windows of the display's
    /// size nothing is measured, and with a smaller window of its own at the
    /// origin beside them the place read is the display's, so no window is
    /// reported and no frame moves.
    @Test func aFullScreenApplicationWithASmallerWindowOfItsOwnIsNotAWindow() async throws {
        let fixture = SimulatorAXFixture()
        fixture.rootFrame = NSRect(x: 0, y: 0, width: 390, height: 844)
        fixture.window = NSSize(width: 390, height: 844)
        fixture.springBoardPID = 30
        fixture.elements = [.init(identifier: "fixture.target", label: "Target", frame: NSRect(x: 20, y: 30, width: 80, height: 40))]
        let plain = try Self.json(await Self.service(fixture, family: "iPhone").run(["tree", "--simulator", Self.uuid]))
        #expect(plain["applicationWindows"] == nil && fixture.hitPoints.isEmpty)
        fixture.extraWindow = NSSize(width: 100, height: 50)
        let tree = try Self.json(await Self.service(fixture, family: "iPhone").run(["tree", "--simulator", Self.uuid]))
        #expect(tree["applicationWindows"] == nil && !fixture.hitPoints.isEmpty)
        #expect(Self.frame(try Self.node(tree, label: "Target")) == [20, 30, 80, 40])
        #expect(Self.frame(try Self.node(tree, label: "App")) == [0, 0, 390, 844])
    }

    /// Under Stage Manager the card of the window in front reads not visible
    /// and another application's card behind it visible and scaled: the
    /// window is placed by its own card all the same.
    @Test func aStageManagerCardThatReadsNotVisibleStillPlacesTheWindow() async throws {
        let fixture = Self.windowed()
        fixture.hiddenCards = [Self.cardIdentifier]
        fixture.cards.append(("card:com.example.other:sceneID:com.example.other-default", NSRect(x: 18, y: 434, width: 64, height: 175)))
        let tree = try Self.json(await Self.service(fixture, family: "iPad").run(["tree", "--simulator", Self.uuid]))
        #expect(Self.frame(try Self.node(tree, label: "Target")) == [120, 430, 80, 40])
        let window = try #require((tree["applicationWindows"] as? [String: Any])?["42"] as? [String: Any])
        #expect(window["placed"] as? Bool == true)
        let press = try Self.json(await Self.service(fixture, leases: Self.usableLeases(), family: "iPad")
            .run(["press", "--id", "fixture.target", "--simulator", Self.uuid]))
        #expect(press["status"] as? String == "accepted")
        #expect(fixture.hitPoints.last == NSPoint(x: 160, y: 450))
    }

    /// A card that reads not visible is held to the same size check: a
    /// scaled one places nothing.
    @Test func aScaledCardThatReadsNotVisibleLeavesTheWindowUnplaced() async throws {
        let fixture = Self.windowed()
        fixture.cards = [(Self.cardIdentifier, NSRect(x: 100, y: 400, width: 198, height: 297))]
        fixture.hiddenCards = [Self.cardIdentifier]
        fixture.coveredBy = Self.cover
        let tree = try Self.json(await Self.service(fixture, family: "iPad").run(["tree", "--simulator", Self.uuid]))
        #expect(Self.frame(try Self.node(tree, label: "Target")) == [20, 30, 80, 40])
        let window = try #require((tree["applicationWindows"] as? [String: Any])?["42"] as? [String: Any])
        #expect((window["reason"] as? String)?.contains("no window of the application has that size") == true)
    }

    /// Only an iPad or iPhone simulator reads window places: elsewhere the
    /// same snapshot is read as before, with no request to SpringBoard; and
    /// a full-screen iPad or iPhone application costs no extra request either.
    @Test(arguments: [("", true), ("Apple Watch", true), ("iPad", false), ("iPhone", false)])
    func windowPlacesAreReadOnlyForAWindowedIPadApplication(_ family: String, _ windowed: Bool) async throws {
        let fixture = windowed ? Self.windowed() : SimulatorAXFixture()
        if !windowed { fixture.springBoardPID = 30 }
        let tree = try Self.json(await Self.service(fixture, family: family).run(["tree", "--simulator", Self.uuid]))
        #expect(fixture.kinds == [4, 1, 2, 1, 4])
        #expect(tree["applicationWindows"] == nil)
        if windowed { #expect(Self.frame(try Self.node(tree, label: "Target")) == [20, 30, 80, 40]) }
    }

    /// With --pid a tree and a wait read no display of their own, so the
    /// session reads it before placing the window: the frames are on the
    /// screen and applicationWindows is reported, as without --pid; landscape
    /// shows that the mapping is the current display's.
    @Test(arguments: [false, true])
    func treeAndWaitWithAPIDPlaceAWindowedApplication(_ landscape: Bool) async throws {
        let fixture = Self.windowed()
        if landscape {
            fixture.displayInfo = SimulatorInputTests.displayJSON(current: "rot270", sensor: "landscapeLeft")
            fixture.rootFrame = NSRect(x: 0, y: 0, width: 300, height: 200)
            fixture.windowOrigin = NSPoint(x: 400, y: 50)
            fixture.screenElement = nil
            fixture.cards = [(Self.cardIdentifier, NSRect(x: 40, y: 400, width: 300, height: 200))]
        }
        let expected: [Double] = landscape ? [420, 80, 80, 40] : [120, 430, 80, 40]
        let tree = try Self.json(await Self.service(fixture, family: "iPad").run(["tree", "--pid", "42", "--simulator", Self.uuid]))
        #expect((tree["application"] as? [String: Any])?["selection"] as? String == "explicit-pid")
        #expect(Self.frame(try Self.node(tree, label: "Target")) == expected)
        let window = try #require((tree["applicationWindows"] as? [String: Any])?["42"] as? [String: Any])
        #expect(window["placed"] as? Bool == true)
        let wait = try Self.json(await Self.service(fixture, family: "iPad")
            .run(["wait", "--pid", "42", "--id", "fixture.target", "--timeout", "1", "--simulator", Self.uuid]))
        #expect(wait["status"] as? String == "condition-met")
        #expect(((wait["applicationWindows"] as? [String: Any])?["42"] as? [String: Any])?["placed"] as? Bool == true)
        let element = try #require((wait["observation"] as? [String: Any])?["element"] as? [String: Any])
        #expect(Self.frame(element) == expected)
    }

    /// With --pid an unplaced window says so, and the selector commands with
    /// --pid place and refuse as they do without it.
    @Test func selectorCommandsWithAPIDPlaceAndRefuseAsWithoutIt() async throws {
        let fixture = Self.windowed()
        let press = try Self.json(await Self.service(fixture, leases: Self.usableLeases(), family: "iPad")
            .run(["press", "--id", "fixture.target", "--pid", "42", "--simulator", Self.uuid]))
        #expect(press["status"] as? String == "accepted" && fixture.hitPoints.last == NSPoint(x: 160, y: 450))
        let unplaced = Self.windowed()
        unplaced.cards = [(Self.cardIdentifier, NSRect(x: 100, y: 400, width: 198, height: 297))]
        unplaced.coveredBy = Self.cover
        unplaced.refuseMissedElementHits = true
        let tree = try Self.json(await Self.service(unplaced, family: "iPad").run(["tree", "--pid", "42", "--simulator", Self.uuid]))
        #expect(Self.frame(try Self.node(tree, label: "Target")) == [20, 30, 80, 40])
        let window = try #require((tree["applicationWindows"] as? [String: Any])?["42"] as? [String: Any])
        #expect(window["placed"] as? Bool == false && (window["reason"] as? String)?.contains("no window of the application has that size") == true)
        let failure = try #require(await #expect(throws: CommandFailure.self) {
            _ = try await Self.service(unplaced, leases: Self.usableLeases(), family: "iPad")
                .run(["press", "--id", "fixture.target", "--pid", "42", "--simulator", Self.uuid])
        })
        #expect(failure.inputSent == .none && unplaced.kinds.filter { $0 == 7 }.isEmpty)
        #expect(failure.description.contains("The application is in a window whose place on the screen was not read"))
    }

    /// A full-screen application with --pid on an iPad: no applicationWindows,
    /// no request to SpringBoard, the same requests as before; the display,
    /// read outside the accessibility requests, is reported.
    @Test func aFullScreenApplicationWithAPIDOnAnIPadIsReadAsBefore() async throws {
        let fixture = SimulatorAXFixture()
        fixture.springBoardPID = 30
        let tree = try Self.json(await Self.service(fixture, family: "iPad").run(["tree", "--pid", "42", "--simulator", Self.uuid]))
        #expect(fixture.kinds == [1, 2, 1] && tree["applicationWindows"] == nil && tree["display"] is [String: Any])
    }

    /// press --tap-if-hidden on an unplaced window: the frame's centre is a
    /// window point, so the locate step refuses before its hit and no tap is sent.
    @Test func tapIfHiddenRefusesAnUnplacedWindow() async throws {
        let fixture = Self.windowed()
        fixture.cards = [(Self.cardIdentifier, NSRect(x: 100, y: 400, width: 198, height: 297))]
        fixture.coveredBy = Self.cover
        fixture.elements[0].visible = false
        let failure = try #require(await #expect(throws: CommandFailure.self) {
            _ = try await Self.service(fixture, leases: Self.usableLeases(), family: "iPad")
                .run(["press", "--id", "fixture.target", "--tap-if-hidden", "--simulator", Self.uuid])
        })
        #expect(failure.inputSent == .none && failure.code == .targetUnresolved)
        #expect(failure.description.contains("The application is in a window whose place on the screen was not read"))
        #expect(failure.description.contains("a tap there would land elsewhere"))
        // Container hits (the corners' that looked for SpringBoard, the
        // window's measurement), and the measurement's element hits just
        // outside the region it read, which ask whether a split view's
        // divider is beside it: none at the target, in the window's
        // coordinates or on the screen.
        let target = [NSRect(x: 20, y: 30, width: 80, height: 40), NSRect(x: 120, y: 430, width: 80, height: 40)]
        let elementHits = zip(fixture.hitClientTypes, fixture.hitPoints).filter { $0.0 != 2 }.map(\.1)
        #expect(elementHits.count <= 2 * WindowPlace.maximumRegions && !elementHits.contains { point in target.contains { $0.contains(point) } })
    }

    @Test(arguments: [0, 90, 180, 270])
    func theHitMappingsInverseTurnsNativePointsBackIntoInterfacePoints(_ rotation: Int) {
        let mapping = SimulatorHitMapping()
        #expect(mapping.interfaceSize == nil)
        let quarter = rotation == 90 || rotation == 270
        mapping.update(rotation: rotation, interface: quarter ? (844, 390) : (390, 844), native: (390, 844))
        for point in [(10.0, 20.0), (300.0, 100.0), (0.0, 0.0)] {
            let native = mapping.native(point.0, point.1)
            let back = mapping.interface(native.0, native.1)
            #expect(abs(back.0 - point.0) < 1e-9 && abs(back.1 - point.1) < 1e-9)
        }
    }

    /// With --pid no foreground selection and no recheck (no frontmost
    /// request, kind 4), but the display is reported as without --pid, so
    /// `slider --pid` has the interface's size.
    @Test func treeWithAPIDSkipsForegroundSelection() async throws {
        let fixture = SimulatorAXFixture()
        let tree = try Self.json(await Self.service(fixture).run(["tree", "--pid", "42", "--simulator", Self.uuid]))
        #expect(fixture.kinds == [1, 2, 1])
        #expect((tree["application"] as? [String: Any])?["selection"] as? String == "explicit-pid")
        let withPID = try #require(tree["display"] as? [String: Any])
        let foreground = try Self.json(await Self.service(SimulatorAXFixture()).run(["tree", "--simulator", Self.uuid]))
        #expect(NSDictionary(dictionary: withPID).isEqual(to: try #require(foreground["display"] as? [String: Any])))
        #expect(tree["displayUnavailable"] == nil && foreground["displayUnavailable"] == nil)
        #expect((tree["limitations"] as? [String])?.first?.hasPrefix("Explicit PID may identify a background app.") == true)
    }

    @Test func frontmostChangeDuringTheTreeReturnsNoTree() async throws {
        let fixture = SimulatorAXFixture()
        fixture.frontmostPIDs = [42, 77]
        let failure = try #require(await #expect(throws: CommandFailure.self) {
            _ = try await Self.service(fixture).run(["tree", "--simulator", Self.uuid])
        })
        #expect(failure.code == .preconditionChanged && failure.inputSent == .none)
        #expect(failure.description.hasPrefix("Simulator tree failed: Foreground application AX process changed"))
        #expect(failure.description.contains(" AX tree stage=selection-recheck. Subscription cleanup: "))
    }

    /// A failed simulator tree names the request it failed in.
    @Test(arguments: [(UInt64(4), "select-process"), (1, "application"), (2, "snapshot")])
    func aFailedSimulatorTreeNamesItsStage(kind: UInt64, stage: String) async throws {
        let fixture = SimulatorAXFixture()
        fixture.failKind = kind
        let failure = try #require(await #expect(throws: CommandFailure.self) {
            _ = try await Self.service(fixture).run(["tree", "--simulator", Self.uuid])
        })
        #expect(failure.inputSent == .none)
        #expect(failure.description.hasPrefix("Simulator tree failed: Simulator accessibility request failed: fixture"))
        #expect(failure.description.contains(" AX tree stage=\(stage). Subscription cleanup: "))
    }

    @Test(arguments: ["Shutdown", "Booting"])
    func unbootedSimulatorRefusesTheTreeBeforeOpeningAccessibility(state: String) async throws {
        let fixture = SimulatorAXFixture()
        let sessions = SessionCounter()
        let failure = try #require(await #expect(throws: CommandFailure.self) {
            _ = try await Self.service(fixture, state: state, sessions: sessions).run(["tree", "--simulator", Self.uuid])
        })
        #expect(failure.code == .deviceNotReady && failure.inputSent == .none && sessions.count == 0 && fixture.requests.isEmpty)
    }

    @Test func emptySnapshotIsReportedAsTheSimulatorBudgetNotAPartialTree() async throws {
        let fixture = SimulatorAXFixture()
        fixture.emptySnapshot = true
        let failure = try #require(await #expect(throws: CommandFailure.self) {
            _ = try await Self.service(fixture).run(["tree", "--simulator", Self.uuid])
        })
        #expect(failure.code == .transportFailed && failure.inputSent == .none)
        #expect(failure.description.contains("no snapshot data"))
    }

    @Test func anEmptyFullDepthSnapshotIsReadAgainShallowerAndSaysSo() async throws {
        let fixture = SimulatorAXFixture()
        fixture.elements = [.init(identifier: "fixture.target", label: "Settings")]
        fixture.emptyAtFullDepth = true
        fixture.emptyShallowAnswers = 2
        let tree = try Self.json(await Self.service(fixture).run(["tree", "--simulator", Self.uuid]))
        // Full depth empty, full depth without the visibility attribute empty
        // after the budget twice (the first is asked again), then depth 10
        // once a second until it answers.
        #expect(fixture.snapshotDepths == [48, 48, 48, 10, 10, 10] && fixture.snapshotVisibility == [true, false, false, true, true, true])
        #expect(fixture.clock.slept == .seconds(3) && tree["liveVisibility"] == nil)
        let shallow = try #require(tree["shallowSnapshot"] as? [String: Any])
        #expect(shallow["maxDepth"] as? Int == 10 && shallow["pids"] as? [Int] == [42] && shallow["truncatedRecords"] as? Int == 1)
        // Six seconds of the two requests without visibility, three of pauses.
        #expect(shallow["waitedMilliseconds"] as? Int == 9000)
        let nodes = try #require(tree["nodes"] as? [[String: Any]])
        #expect(nodes.contains { $0["label"] as? String == "Settings" } && nodes.contains { $0["label"] as? String == "Cut" })
        // Later snapshots of the same process in the session go shallow at once.
        let press = SimulatorAXFixture()
        press.elements = [.init(identifier: "fixture.target", label: "Settings")]
        press.emptyAtFullDepth = true
        press.cutAtShallowDepth = false
        let receipt = try Self.json(await Self.service(press, leases: Self.usableLeases()).run(["press", "--label", "Settings", "--simulator", Self.uuid]))
        #expect(receipt["status"] as? String == "accepted" && press.snapshotDepths == [48, 48, 48, 10, 10])
        // A process with a full answer is never read shallower.
        let normal = SimulatorAXFixture()
        let plain = try Self.json(await Self.service(normal).run(["tree", "--simulator", Self.uuid]))
        #expect(normal.snapshotDepths == [48] && plain["shallowSnapshot"] == nil && normal.clock.slept == .zero)
    }

    /// A shallow snapshot with records cut is a tree in part: an element
    /// deeper than the cut would read as absent, and a match as unique. Only
    /// a bounded `tree` returns it; every lookup refuses it, with nothing sent.
    @Test(arguments: [["press", "--label", "Settings"], ["press", "--label", "Absent"], ["scroll", "--id", "fixture.target"],
                      ["set-value", "--id", "fixture.target", "text"], ["wait", "--label", "Settings", "--timeout", "5"],
                      ["wait", "--label", "Absent", "--until", "gone", "--timeout", "5"]])
    func aLookupRefusesAShallowSnapshotWithRecordsCut(_ command: [String]) async throws {
        let fixture = SimulatorAXFixture()
        fixture.elements = [.init(identifier: "fixture.target", label: "Settings")]
        fixture.emptyAtFullDepth = true
        let failure = try #require(await #expect(throws: CommandFailure.self) {
            _ = try await Self.service(fixture, leases: Self.usableLeases()).run(command + ["--simulator", Self.uuid])
        })
        #expect(failure.code == .targetUnresolved && failure.inputSent == .none)
        #expect(failure.description.contains("only to depth 10") && failure.description.contains("never looked for in part of a tree"))
        // Full depth, full depth without visibility twice, the shallow read,
        // full depth once more, and no action or value.
        #expect(fixture.snapshotDepths == [48, 48, 48, 10, 48] && fixture.setValues.isEmpty)
        #expect(!fixture.requests.contains { $0.action != 0 })
    }

    /// A full-depth snapshot that comes back empty once answers on the next
    /// read, which is the one without the visibility attribute: the lookup
    /// runs in that whole tree and the result names no shallow snapshot.
    @Test func aLookupAsksAtFullDepthAgainBeforeRefusing() async throws {
        let fixture = SimulatorAXFixture()
        fixture.elements = [.init(identifier: "fixture.target", label: "Settings")]
        fixture.emptyFullDepthAnswers = 1
        let met = try Self.json(await Self.service(fixture).run(["wait", "--label", "Settings", "--timeout", "5", "--simulator", Self.uuid]))
        #expect(met["status"] as? String == "condition-met" && fixture.snapshotDepths == [48, 48] && met["shallowSnapshot"] == nil)
    }

    /// The iPhone Duo simulator's Home Screen, 2026-12-10: SpringBoard's
    /// snapshot ran past the budget with the visibility attribute at any
    /// depth and answered whole without it. The tree is read without it,
    /// after the application has finished the snapshot it abandoned, and
    /// each element's visibility is its live attribute.
    @Test func aSnapshotOverBudgetForItsVisibilityIsReadWithoutItAndCompletedLive() async throws {
        let fixture = SimulatorAXFixture()
        fixture.elements = [.init(identifier: "fixture.target", label: "Settings"),
                            .init(id: 3, identifier: "fixture.hidden", label: "Hidden", visible: false)]
        fixture.visibilityOverBudget = true
        fixture.busyAnswers = 2
        let tree = try Self.json(await Self.service(fixture).run(["tree", "--simulator", Self.uuid]))
        // With visibility (three seconds, empty), twice empty at once, then whole.
        #expect(fixture.snapshotDepths == [48, 48, 48, 48] && fixture.snapshotVisibility == [true, false, false, false])
        #expect(fixture.clock.slept == .seconds(2) && tree["shallowSnapshot"] == nil && tree["truncated"] as? Bool == false)
        let live = try #require(tree["liveVisibility"] as? [String: Any])
        #expect(live["pids"] as? [Int] == [42] && live["reads"] as? Int == 3 && live["waitedMilliseconds"] as? Int == 2000)
        let nodes = try #require(tree["nodes"] as? [[String: Any]])
        #expect(nodes.first { $0["label"] as? String == "Settings" }?["visible"] as? Bool == true)
        #expect(nodes.first { $0["label"] as? String == "Hidden" }?["visible"] as? Bool == false)
        // A lookup runs in that tree, and its later reads ask without the
        // attribute at once: the press guards compare like with like.
        let press = SimulatorAXFixture()
        press.elements = [.init(identifier: "fixture.target", label: "Settings")]
        press.visibilityOverBudget = true
        let receipt = try Self.json(await Self.service(press, leases: Self.usableLeases()).run(["press", "--label", "Settings", "--simulator", Self.uuid]))
        #expect(receipt["status"] as? String == "accepted" && press.snapshotVisibility == [true, false, false])
        // An element accessibility reports hidden is still refused.
        let hidden = SimulatorAXFixture()
        hidden.elements = [.init(identifier: "fixture.hidden", label: "Hidden", visible: false)]
        hidden.visibilityOverBudget = true
        let failure = try #require(await #expect(throws: CommandFailure.self) {
            _ = try await Self.service(hidden, leases: Self.usableLeases()).run(["press", "--label", "Hidden", "--simulator", Self.uuid])
        })
        #expect(failure.description.contains("not visible") && failure.inputSent == .none)
    }

    // MARK: Visibility read for the matches only (2026-12-12)

    /// The matches given, then eight elements that match no selector below,
    /// half of them hidden. `deferred` makes the snapshot answer only
    /// without the visibility attribute, as the iPhone Duo simulator's Home
    /// Screen does; otherwise the snapshot carries every visibility, the
    /// reference a full read must equal.
    static func manyElements(_ matches: [SimulatorAXFixture.Element], deferred: Bool) -> SimulatorAXFixture {
        let fixture = SimulatorAXFixture()
        let others = (0..<8).map { SimulatorAXFixture.Element(id: 20 + $0, identifier: "other.\($0)", label: "Other \($0)",
                                                               visible: $0 % 2 == 0, frame: NSRect(x: 10, y: 500 + Double($0) * 30, width: 50, height: 20)) }
        fixture.elements = matches + others
        fixture.visibilityOverBudget = deferred
        return fixture
    }

    /// Live visibility reads (attribute 32 alone), as the session sends them.
    static func visibilityReads(_ fixture: SimulatorAXFixture) -> Int { fixture.attributeQueries.filter { $0 == [32] }.count }

    /// A receipt without what only the route or the clock changes.
    static func comparable(_ json: [String: Any]) -> NSDictionary {
        var json = json
        for key in ["liveVisibility", "elapsedSeconds"] { json.removeValue(forKey: key) }
        return json as NSDictionary
    }

    static let shownSettings = SimulatorAXFixture.Element(id: 2, identifier: "app.settings", label: "Settings", visible: true)
    static let hiddenSettings = SimulatorAXFixture.Element(id: 3, identifier: "app.settings.text", label: "Settings", visible: false,
                                                           frame: NSRect(x: 100, y: 300, width: 80, height: 40))

    /// A press reads the live visibility of its matches only, once per
    /// snapshot, and its receipt is a full read's.
    @Test(arguments: [[shownSettings], [shownSettings, hiddenSettings]])
    func aPressReadsOnlyItsMatchesVisibility(matches: [SimulatorAXFixture.Element]) async throws {
        let full = Self.manyElements(matches, deferred: false)
        let reference = try Self.json(await Self.service(full, leases: Self.usableLeases()).run(["press", "--label", "Settings", "--simulator", Self.uuid]))
        let fixture = Self.manyElements(matches, deferred: true)
        let receipt = try Self.json(await Self.service(fixture, leases: Self.usableLeases()).run(["press", "--label", "Settings", "--simulator", Self.uuid]))
        #expect(receipt["status"] as? String == "accepted" && Self.comparable(receipt) == Self.comparable(reference))
        // Two snapshots, each read for every match and nothing else.
        #expect(Self.visibilityReads(fixture) == 2 * matches.count && Self.visibilityReads(full) == 0)
        let live = try #require(receipt["liveVisibility"] as? [String: Any])
        #expect(live["reads"] as? Int == 2 * matches.count && live["matchesOnly"] as? Bool == true)
    }

    /// Refusals are a full read's, word for word: a tie of two visible
    /// matches, an index on a hidden one, a match whose visibility read is
    /// refused (no visibility, so a tie stays ambiguous), and no match.
    @Test(arguments: [
        ([shownSettings, SimulatorAXFixture.Element(id: 3, identifier: "app.settings.text", label: "Settings", visible: true,
                                                    frame: NSRect(x: 100, y: 300, width: 80, height: 40))], ["--label", "Settings"], 2),
        ([shownSettings, hiddenSettings], ["--label", "Settings", "--index", "2"], 4),
        ([shownSettings, SimulatorAXFixture.Element(id: 3, identifier: "app.settings.text", label: "Settings", visible: nil,
                                                    frame: NSRect(x: 100, y: 300, width: 80, height: 40))], ["--label", "Settings"], 2),
        ([shownSettings], ["--label", "Absent"], 0),
    ])
    func aPressRefusalIsAFullReadsRefusal(matches: [SimulatorAXFixture.Element], selector: [String], reads: Int) async throws {
        func refusal(_ fixture: SimulatorAXFixture) async throws -> CommandFailure {
            try #require(await #expect(throws: CommandFailure.self) {
                _ = try await Self.service(fixture, leases: Self.usableLeases()).run(["press"] + selector + ["--simulator", Self.uuid])
            })
        }
        let reference = try await refusal(Self.manyElements(matches, deferred: false))
        let fixture = Self.manyElements(matches, deferred: true)
        let failure = try await refusal(fixture)
        #expect(failure.description == reference.description && failure.code == reference.code && failure.inputSent == .none)
        #expect(Self.visibilityReads(fixture) == reads)
    }

    /// A wait evaluates its condition on the matches alone: met, gone and a
    /// timeout give a full read's observation, with only the matches read.
    @Test(arguments: [
        (["--label", "Settings"], "condition-met"),
        (["--id", "app.settings.text", "--until", "gone"], "condition-met"),
        (["--id", "app.settings.text", "--timeout", "0"], "timed-out"),
    ])
    func aWaitReadsOnlyItsMatchesVisibility(selector: [String], status: String) async throws {
        let matches = [Self.shownSettings, Self.hiddenSettings]
        func receipt(_ fixture: SimulatorAXFixture) async throws -> [String: Any] {
            var arguments = ["wait"] + selector
            if !selector.contains("--timeout") { arguments += ["--timeout", "5"] }
            return try Self.json(await Self.service(fixture).run(arguments + ["--simulator", Self.uuid]))
        }
        let reference = try await receipt(Self.manyElements(matches, deferred: false))
        let fixture = Self.manyElements(matches, deferred: true)
        let result = try await receipt(fixture)
        #expect(result["status"] as? String == status && Self.comparable(result) == Self.comparable(reference))
        let selected = selector.contains("--label") ? 2 : 1
        #expect(Self.visibilityReads(fixture) == selected * (result["polls"] as? Int ?? 0))
    }

    /// A set-value reads its matches' visibility only, as a press does.
    @Test func aSetValueReadsOnlyItsMatchesVisibility() async throws {
        let field = SimulatorAXFixture.Element(id: 2, identifier: "app.field", label: "Field", visible: true)
        let full = Self.manyElements([field], deferred: false)
        let reference = try Self.json(await Self.service(full, leases: Self.usableLeases()).run(["set-value", "--id", "app.field", "x", "--simulator", Self.uuid]))
        let fixture = Self.manyElements([field], deferred: true)
        let receipt = try Self.json(await Self.service(fixture, leases: Self.usableLeases()).run(["set-value", "--id", "app.field", "x", "--simulator", Self.uuid]))
        #expect(receipt["status"] as? String == "acknowledged" && Self.comparable(receipt) == Self.comparable(reference))
        #expect(Self.visibilityReads(fixture) == 2 && fixture.setValues == ["x"])
    }

    /// No other element's visibility changes what a selector command does:
    /// every element that matches nothing turned the other way gives the
    /// same receipt and the same reads.
    @Test func anotherElementsVisibilityChangesNothing() async throws {
        let first = Self.manyElements([Self.shownSettings, Self.hiddenSettings], deferred: true)
        let flipped = Self.manyElements([Self.shownSettings, Self.hiddenSettings], deferred: true)
        for index in 2..<flipped.elements.count { flipped.elements[index].visible = !(flipped.elements[index].visible ?? false) }
        let a = try Self.json(await Self.service(first, leases: Self.usableLeases()).run(["press", "--label", "Settings", "--simulator", Self.uuid]))
        let b = try Self.json(await Self.service(flipped, leases: Self.usableLeases()).run(["press", "--label", "Settings", "--simulator", Self.uuid]))
        #expect(Self.comparable(a) == Self.comparable(b) && Self.visibilityReads(first) == 4 && Self.visibilityReads(flipped) == 4)
    }

    /// `hit` reads the answering element's visibility live with its other
    /// attributes and no element's from the tree: none is read for the
    /// tree, and the receipt is a full read's.
    @Test(arguments: [["0.359", "0.26"], ["0.5", "0.5"]])
    func aHitReadsNoElementsVisibility(point: [String]) async throws {
        let matches = [Self.shownSettings, Self.hiddenSettings]
        let full = Self.manyElements(matches, deferred: false)
        let reference = try Self.json(await Self.service(full).run(["hit"] + point + ["--simulator", Self.uuid]))
        let fixture = Self.manyElements(matches, deferred: true)
        let receipt = try Self.json(await Self.service(fixture).run(["hit"] + point + ["--simulator", Self.uuid]))
        #expect(Self.comparable(receipt) == Self.comparable(reference))
        #expect(Self.visibilityReads(fixture) == 0 && (receipt["liveVisibility"] as? [String: Any])?["reads"] as? Int == 0)
    }

    /// `launch --wait-front`'s look reads the root's process reference only:
    /// no element's visibility is read.
    @Test func aFrontCheckReadsNoElementsVisibility() throws {
        let fixture = Self.manyElements([Self.shownSettings], deferred: true)
        fixture.noFrontmost = true
        let session = fixture.session()
        let display = AccessibilityDisplay(bounds: .init(x: 0, y: 0, width: 390, height: 844), displayId: 1, pointScale: 3, orientation: "rot0")
        let data = try DirectPhysicalAccessibility.capture(device: "fixture", resolved: UUID().uuidString, pid: nil, session: session,
                                                           display: { display }, frontOf: 99)
        let json = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect((json["front"] as? [String: Any])?["inFront"] as? Bool == false)
        // The selected process's snapshot was read, without its visibility.
        #expect(fixture.snapshotVisibility.contains(false) && session.deferredVisibility && Self.visibilityReads(fixture) == 0)
    }

    /// A tree still reads every element's visibility, and is not deferred.
    @Test func aTreeStillReadsEveryElementsVisibility() async throws {
        let fixture = Self.manyElements([Self.shownSettings, Self.hiddenSettings], deferred: true)
        let tree = try Self.json(await Self.service(fixture).run(["tree", "--simulator", Self.uuid]))
        // The application's root and its ten elements.
        let live = try #require(tree["liveVisibility"] as? [String: Any])
        #expect(Self.visibilityReads(fixture) == 11 && live["reads"] as? Int == 11 && live["matchesOnly"] as? Bool == false)
        let nodes = try #require(tree["nodes"] as? [[String: Any]])
        #expect(nodes.allSatisfy { $0["visible"] is Bool })
    }

    /// An unread visibility cannot be taken for known or unknown: a reader
    /// that did not ask for it refuses the snapshot, a node that holds one
    /// cannot be written, and only the elements named are read, a refused
    /// read leaving no visibility.
    @Test func anUnreadVisibilityIsNeverConsumed() throws {
        let fixture = SimulatorAXFixture()
        fixture.elements = [Self.shownSettings, .init(id: 4, identifier: "refuses", label: "Refuses", visible: nil)]
        fixture.visibilityOverBudget = true
        let session = fixture.session()
        session.defersVisibility()
        try session.start()
        let root = try session.application(pid: fixture.pid)
        let snapshot = try session.snapshot(root)
        #expect(Self.visibilityReads(fixture) == 0 && session.deferredVisibility && AccessibilitySnapshot.holdsUnreadVisibility(snapshot))
        #expect(throws: CommandFailure.self) { try AccessibilitySnapshot.normalize(snapshot, root: root) }
        let unread = try AccessibilitySnapshot.normalize(snapshot, root: root, unreadVisibility: true)
        #expect(throws: EncodingError.self) { try JSONEncoder().encode(unread[1]) }
        let tokens = unread.filter { $0.identifier == .string("refuses") || $0.identifier == .string("app.settings") }.map(\.token)
        let read = try session.readingVisibility(of: tokens, in: snapshot)
        #expect(Self.visibilityReads(fixture) == 2)
        let nodes = try AccessibilitySnapshot.normalize(read, root: root, unreadVisibility: true)
        let settings = try #require(nodes.first { $0.identifier == .string("app.settings") })
        let refuses = try #require(nodes.first { $0.identifier == .string("refuses") })
        #expect(settings.visible == true && refuses.visible == nil)
        // The root was not named: still unread, so a whole read still refuses.
        #expect(throws: CommandFailure.self) { try AccessibilitySnapshot.normalize(read, root: root) }
        session.close()
    }

    /// The iPhone Duo simulator folded, 2026-12-11: once the answers at once
    /// stopped, the first request without the attribute waited behind the
    /// abandoned snapshot and came back empty after the budget, and the next
    /// one answered whole. That first answer is asked again, not read as the
    /// budget: the tree is whole, not shallow.
    @Test func theFirstBudgetAnswerWithoutVisibilityIsAskedAgain() async throws {
        let fixture = SimulatorAXFixture()
        fixture.elements = [.init(identifier: "fixture.target", label: "Settings")]
        fixture.visibilityOverBudget = true
        fixture.busyAnswers = 2
        fixture.staleAnswers = 1
        let tree = try Self.json(await Self.service(fixture).run(["tree", "--simulator", Self.uuid]))
        // With visibility (the budget), twice at once, once after the budget,
        // then whole: never shallower.
        #expect(fixture.snapshotDepths == [48, 48, 48, 48, 48] && fixture.snapshotVisibility == [true, false, false, false, false])
        #expect(fixture.clock.slept == .seconds(3) && tree["shallowSnapshot"] == nil && tree["truncated"] as? Bool == false)
        let live = try #require(tree["liveVisibility"] as? [String: Any])
        // Two pauses, the request that took the budget and the pause after it.
        #expect(live["pids"] as? [Int] == [42] && live["waitedMilliseconds"] as? Int == 6000)
        // Busy answers after the second budget answer start the window again.
        let again = SimulatorAXFixture()
        again.elements = [.init(identifier: "fixture.target", label: "Settings")]
        again.visibilityOverBudget = true
        again.staleAnswers = 1
        let met = try Self.json(await Self.service(again).run(["wait", "--label", "Settings", "--timeout", "5", "--simulator", Self.uuid]))
        #expect(met["status"] as? String == "condition-met" && again.snapshotVisibility == [true, false, false])
    }

    /// Only one such answer is asked again: a second is the budget, and the
    /// tree is read shallower as before.
    @Test func aSecondBudgetAnswerWithoutVisibilityReadsShallower() async throws {
        let fixture = SimulatorAXFixture()
        fixture.elements = [.init(identifier: "fixture.target", label: "Settings")]
        // Full depth past the budget with the attribute or without it.
        fixture.emptyAtFullDepth = true
        fixture.cutAtShallowDepth = false
        let tree = try Self.json(await Self.service(fixture).run(["tree", "--simulator", Self.uuid]))
        #expect(SimulatorAccessibilitySession.staleBudgetAnswers == 1)
        #expect(fixture.snapshotDepths == [48, 48, 48, 10] && fixture.snapshotVisibility == [true, false, false, true])
        #expect(tree["shallowSnapshot"] != nil && tree["liveVisibility"] == nil)
    }

    /// A foldable simulator's Home Screen: the tree's note, a wait that
    /// timed out on an element not visible, and a press refused as not
    /// visible say that SpringBoard lists one display's icons.
    @Test func aFoldableHomeScreenSaysItListsOneDisplay() async throws {
        func fixture(foldable: Bool = true, homeScreen: Bool = true) -> SimulatorAXFixture {
            let fixture = SimulatorAXFixture()
            fixture.elements = [.init(identifier: "Settings", label: "Settings", visible: false)]
            fixture.homeScreen = homeScreen
            fixture.displayInfo = foldable ? SimulatorActiveDisplayTests.duo(unfolded: false) : SimulatorInputTests.displayJSON()
            return fixture
        }
        let tree = try Self.json(await Self.service(fixture()).run(["tree", "--simulator", Self.uuid]))
        #expect(tree["note"] as? String == FoldableHomeScreen.sentence)
        let wait = try Self.json(await Self.service(fixture()).run(["wait", "--label", "Settings", "--timeout", "1", "--simulator", Self.uuid]))
        #expect(wait["status"] as? String == "timed-out")
        #expect((wait["timeoutDetail"] as? String)?.hasSuffix(" " + FoldableHomeScreen.sentence) == true)
        let failure = try #require(await #expect(throws: CommandFailure.self) {
            _ = try await Self.service(fixture(), leases: Self.usableLeases()).run(["press", "--label", "Settings", "--simulator", Self.uuid])
        })
        #expect(failure.description.contains("not visible") && failure.description.hasSuffix(FoldableHomeScreen.sentence) && failure.inputSent == .none)
        // Not on a simulator with one display, nor in an application's tree.
        for other in [fixture(foldable: false), fixture(homeScreen: false)] {
            let plain = try Self.json(await Self.service(other).run(["tree", "--simulator", Self.uuid]))
            #expect(plain["note"] == nil)
        }
        let unfoldable = try #require(await #expect(throws: CommandFailure.self) {
            _ = try await Self.service(fixture(foldable: false), leases: Self.usableLeases()).run(["press", "--label", "Settings", "--simulator", Self.uuid])
        })
        #expect(!unfoldable.description.contains(FoldableHomeScreen.sentence))
    }

    @Test func theSentenceIsAddedOnlyWhereItApplies() throws {
        let failure = CommandFailure(.targetUnresolved, "Refused: not visible", inputSent: .none).adding("Sentence.")
        #expect(failure.description == "Refused: not visible. Sentence." && failure.code == .targetUnresolved && failure.inputSent == .none)
        let met = try JSONSerialization.data(withJSONObject: ["status": "condition-met"])
        #expect(try FoldableHomeScreen.annotate(met, operation: "wait") == met)
        let other = try JSONSerialization.data(withJSONObject: ["status": "timed-out", "observation": ["reason": "absent"], "timeoutDetail": "x"])
        #expect(try FoldableHomeScreen.annotate(other, operation: "wait") == other)
    }

    /// The attribute is asked for by every other snapshot: only an empty
    /// answer leaves it out.
    @Test func aSnapshotThatAnswersKeepsItsVisibilityAttribute() async throws {
        let fixture = SimulatorAXFixture()
        let tree = try Self.json(await Self.service(fixture).run(["tree", "--simulator", Self.uuid]))
        #expect(fixture.snapshotVisibility == [true] && tree["liveVisibility"] == nil)
        #expect(AccessibilityRequest.snapshotAttributes == [2001, 2002, 2003, 2004, 5019, 2006, 2025, 5003, 5004, 3003])
    }

    /// A shallow snapshot with nothing cut is the whole tree, and a lookup runs in it.
    @Test func aLookupRunsInAShallowSnapshotWithNothingCut() async throws {
        let fixture = SimulatorAXFixture()
        fixture.elements = [.init(identifier: "fixture.target", label: "Settings")]
        fixture.emptyAtFullDepth = true
        fixture.cutAtShallowDepth = false
        let met = try Self.json(await Self.service(fixture).run(["wait", "--label", "Settings", "--timeout", "5", "--simulator", Self.uuid]))
        #expect(met["status"] as? String == "condition-met" && fixture.snapshotDepths == [48, 48, 48, 10])
    }

    /// The probe's inset web view on an iOS 27.2 simulator, 2026-11-22: the
    /// first snapshot of a page has frames relative to its web view, the
    /// next on the screen. The first one of a page in a session is read again.
    @Test func aPagesFirstSnapshotIsReadAgainForScreenFrames() async throws {
        let fixture = SimulatorAXFixture()
        fixture.hostPID = 7
        fixture.hostOffset = NSPoint(x: 40, y: 154)
        fixture.elements = [.init(identifier: nil, label: "Top button", frame: NSRect(x: 12, y: 95, width: 298, height: 49))]
        let tree = try Self.json(await Self.service(fixture).run(["tree", "--pid", "42", "--simulator", Self.uuid]))
        #expect(fixture.snapshotDepths == [48, 48])
        let nodes = try #require(tree["nodes"] as? [[String: Any]])
        let button = try #require(nodes.first { $0["label"] as? String == "Top button" })
        let frame = try #require(button["frame"] as? [String: Any])
        #expect(frame["x"] as? Double == 52 && frame["y"] as? Double == 249)
    }

    @Test func truncatedRecordsAreClosedAndCounted() {
        let leaf: AccessibilityArchiveValue = .dictionary(["UIAccessibilitySnapshotKeyChildren": .array([]), "UIAccessibilitySnapshotKeyChildrenCount": .unsigned(4)])
        let whole: AccessibilityArchiveValue = .dictionary(["UIAccessibilitySnapshotKeyChildren": .array([]), "UIAccessibilitySnapshotKeyChildrenCount": .unsigned(0)])
        let root: AccessibilityArchiveValue = .dictionary(["UIAccessibilitySnapshotKeyChildren": .array([leaf, whole]), "UIAccessibilitySnapshotKeyChildrenCount": .unsigned(2)])
        var count = 0
        guard case .dictionary(let closed) = SimulatorAccessibilitySession.closingTruncatedRecords(root, count: &count),
              case .array(let children) = closed["UIAccessibilitySnapshotKeyChildren"] else { Issue.record("shape"); return }
        #expect(count == 1 && closed["UIAccessibilitySnapshotKeyChildrenCount"] == .unsigned(2))
        #expect(children == [.dictionary(["UIAccessibilitySnapshotKeyChildren": .array([]), "UIAccessibilitySnapshotKeyChildrenCount": .unsigned(0)]), whole])
    }

    @Test func withoutAFrontmostApplicationTheScreenCentreProcessIsSelected() async throws {
        let fixture = SimulatorAXFixture()
        fixture.noFrontmost = true
        let tree = try Self.json(await Self.service(fixture).run(["tree", "--simulator", Self.uuid]))
        // frontmost (none), centre hit, application, snapshot, application,
        // frontmost (none) and centre hit again for the recheck.
        #expect(fixture.kinds == [4, 6, 1, 2, 1, 4, 6])
        #expect((tree["application"] as? [String: Any])?["selection"] as? String == "frontmost-or-centre-hit")
        #expect(tree["foregroundSelection"] as? [String: Int] == ["frontmost": 0, "centre-hit": 2])
        // A frontmost application is used when there is one.
        let normal = SimulatorAXFixture()
        let selected = try Self.json(await Self.service(normal).run(["tree", "--simulator", Self.uuid]))
        #expect(selected["foregroundSelection"] as? [String: Int] == ["frontmost": 2, "centre-hit": 0])
        // An explicit PID needs neither.
        let explicit = SimulatorAXFixture()
        explicit.noFrontmost = true
        let pid = try Self.json(await Self.service(explicit).run(["tree", "--pid", "42", "--simulator", Self.uuid]))
        #expect(explicit.kinds == [1, 2, 1] && pid["foregroundSelection"] == nil)
    }

    /// Right after a boot the simulator names no frontmost application and
    /// refuses the centre hit (the iPhone Duo simulator, 2026-12-12): the
    /// tree and the wait say the accessibility is not answering yet, at
    /// `select-process`, with nothing sent and nothing asked again.
    @Test func aRefusedCentreHitWithoutAFrontmostApplicationSaysAccessibilityIsNotUpYet() async throws {
        for arguments in [["tree"], ["wait", "--label", "Settings", "--timeout", "5"], ["hit", "0.5", "0.5"]] {
            let fixture = SimulatorAXFixture()
            fixture.noFrontmost = true
            fixture.refusedContainerHit = 8
            let error = await #expect(throws: CommandFailure.self) {
                _ = try await Self.service(fixture).run(arguments + ["--simulator", Self.uuid])
            }
            let text = error?.description ?? ""
            #expect(text.contains("named no frontmost application and refused the hit test at the screen centre (error 8)"), "\(arguments[0])")
            #expect(text.contains("a later read may answer") && text.contains("stage=select-process"), "\(arguments[0])")
            #expect(error?.inputSent == CommandFailure.InputSent.none, "\(arguments[0])")
            #expect(fixture.kinds == [4, 6], "\(arguments[0])")
        }
        // With a frontmost application the centre is not asked.
        let named = SimulatorAXFixture()
        named.refusedContainerHit = 8
        _ = try await Self.service(named).run(["tree", "--simulator", Self.uuid])
        #expect(named.kinds.prefix(3) == [4, 1, 2])
    }

    /// A refused frontmost request (errors 17 and 18 in the first seconds
    /// after a boot of the iPhone Duo simulator) names no application, as on
    /// a phone: the process under the screen centre is selected.
    @Test func aRefusedFrontmostRequestFallsBackToTheCentreHit() async throws {
        let fixture = SimulatorAXFixture()
        fixture.refusedFrontmost = 17
        let tree = try Self.json(await Self.service(fixture).run(["tree", "--simulator", Self.uuid]))
        // frontmost (refused), centre hit, application, snapshot, application,
        // frontmost (refused) and centre hit again for the recheck.
        #expect(fixture.kinds == [4, 6, 1, 2, 1, 4, 6])
        #expect(tree["foregroundSelection"] as? [String: Int] == ["frontmost": 0, "centre-hit": 2])
        #expect((tree["application"] as? [String: Any])?["pid"] as? Int == 42)
        // The session stays usable after the refusal.
        let direct = SimulatorAXFixture()
        direct.refusedFrontmost = 18
        let session = direct.session()
        try session.start()
        #expect(try session.frontmost() == nil)
        #expect(try session.frontmost() == nil)
        #expect(direct.kinds == [4, 4])
    }

    /// A refused frontmost request and a refused centre hit: the
    /// accessibility is not up yet, with nothing sent.
    @Test func aRefusedFrontmostRequestAndARefusedCentreHitSayAccessibilityIsNotUpYet() async throws {
        let fixture = SimulatorAXFixture()
        fixture.refusedFrontmost = 18
        fixture.refusedContainerHit = 8
        let error = await #expect(throws: CommandFailure.self) {
            _ = try await Self.service(fixture).run(["tree", "--simulator", Self.uuid])
        }
        let text = error?.description ?? ""
        #expect(text.contains("named no frontmost application and refused the hit test at the screen centre (error 8)"))
        #expect(text.contains("stage=select-process"))
        #expect(error?.inputSent == CommandFailure.InputSent.none)
        #expect(fixture.kinds == [4, 6])
    }

    @Test func capturedSimulatorResponsesDecodeWithThePhysicalDecoder() throws {
        let frontmost = try AccessibilityResponse(archive: Self.capturedFrontmost)
        #expect(frontmost.requestType == 4 && frontmost.error == 0 && frontmost.attribute == 0)
        let token = try AccessibilityResponse.token(#require(try frontmost.matchingResult(for: .frontmost)))
        #expect(token.pid == 81599 && token.isApplicationElement && token.didPopulateAppInfo && token.bridgeDelegateToken == nil)
        // The empty Home Screen snapshot through the simulator session: full
        // depth, then the shallow depth once a second for the retry window.
        var replies = [Self.capturedFrontmost]
        let clock = VirtualClock()
        let session = SimulatorAccessibilitySession(carrier: { _, _ in replies.isEmpty ? Self.capturedEmptySnapshot : replies.removeFirst() },
                                                    now: clock.now, cancelled: { false }, sleep: clock.sleep)
        try session.start()
        let root = try #require(try session.frontmost())
        let failure = try #require(throws: CommandFailure.self) { try session.snapshot(root) }
        // Every answer comes back empty at once: the application never
        // finishes the snapshot it abandoned.
        #expect(failure.description.contains("with or without the visibility attribute"))
        #expect(session.requests == 1 + 1 + 13 && clock.slept == .seconds(12))
        // Any failure closes the session.
        #expect(throws: CommandFailure.self) { try session.frontmost() }
    }

    @Test func sessionRefusesMismatchedRepliesDeadlinesAndUseAfterClose() throws {
        let fixture = SimulatorAXFixture()
        // A frontmost reply to an application request does not satisfy it.
        let mismatched = SimulatorAccessibilitySession(carrier: { _, _ in Self.capturedFrontmost }, cancelled: { false })
        try mismatched.start()
        #expect(throws: CommandFailure.self) { try mismatched.application(pid: 81599) }
        // The whole-session lifetime bounds every request.
        let expired = SimulatorAccessibilitySession(carrier: fixture.carrier(), lifetime: .zero, cancelled: { false })
        try expired.start()
        #expect(throws: CommandFailure.self) { try expired.frontmost() }
        #expect(fixture.requests.isEmpty)
        let session = fixture.session()
        #expect(throws: CommandFailure.self) { try session.frontmost() }   // not started
        try session.start()
        #expect(throws: CommandFailure.self) { try session.start() }
        #expect(session.close() == .notApplicable && session.close() == .notApplicable)
        #expect(throws: CommandFailure.self) { try session.frontmost() }
        let cancelled = SimulatorAccessibilitySession(carrier: fixture.carrier(), cancelled: { true })
        #expect(throws: CancellationError.self) { try cancelled.start() }
    }

    // MARK: - Selector actions and waits

    static func pressable() -> SimulatorAXFixture {
        let fixture = SimulatorAXFixture()
        fixture.elements = [.init(identifier: "probe.touch.reset", label: "Reset probe")]
        return fixture
    }

    @Test func selectorActionsAndWaitsParseLikePhysical() throws {
        for args in [["press-id", "probe.touch.reset"], ["press-label", "42", "Reset probe"], ["scroll-id", "row"],
                     ["wait-id", "x", "--until", "gone", "--timeout", "0"], ["wait-label", "42", "Done", "--value", "v"]] {
            let input = try SimulatorInput(device: Self.uuid, operation: args[0], operands: Array(args.dropFirst()))
            #expect(input.operation == args[0] && input.operands == Array(args.dropFirst()))
        }
        for invalid in [["press-id"], ["press-id", "0", "x"], ["scroll-label", ""], ["wait-id", "x", "--timeout", "601"], ["wait-id", "x", "--bogus", "1"]] {
            let failure = try #require(throws: CommandFailure.self) {
                try SimulatorInput(device: Self.uuid, operation: invalid[0], operands: Array(invalid.dropFirst()))
            }
            #expect(failure.code == .usage && failure.inputSent == .none)
        }
    }

    @Test func pressSendsOneActionAfterTheSharedGuardsAndTakesTheLease() async throws {
        let fixture = Self.pressable()
        let directory = URL(fileURLWithPath: "tmp/simulator-leases-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let leases = Self.usableLeases(directory)
        var holder = ""
        fixture.onAction = { holder = Self.leaseHolder(directory) }
        let output = try await Self.service(fixture, leases: leases).run(["press", "--id", "probe.touch.reset", "--simulator", Self.uuid])
        #expect(holder.contains("press-id") && holder.contains("pid \(getpid())"))
        #expect(Self.leaseHolder(directory).isEmpty)
        let receipt = try Self.json(output)
        // frontmost, application, two snapshots, live attributes, hit at the
        // target centre, application and frontmost rechecks, then one press.
        #expect(fixture.kinds == [4, 1, 2, 2, 5, 6, 1, 4, 7])
        #expect(fixture.requests.last?.action == 5)
        #expect(receipt["status"] as? String == "accepted" && receipt["nativeAccepted"] as? Bool == true)
        #expect(receipt["backend"] as? String == "coresimulator-ax" && receipt["platform"] as? String == "simulator")
        #expect(receipt["verified"] as? Bool == false && receipt["effectVerified"] as? Bool == false)
        #expect((receipt["application"] as? [String: Any])?["selection"] as? String == "frontmost-or-centre-hit")
        #expect(receipt["foregroundSelection"] as? [String: Int] == ["frontmost": 2, "centre-hit": 0])
        #expect((receipt["target"] as? [String: Any])?["identifier"] as? String == "probe.touch.reset")
        // The lease was released afterwards: another holder can take it.
        let after = try leases.acquire(device: Self.uuid, operation: "check")
        after.release()
    }

    /// Element hits ask with client type 0, as on a phone: with type 2 an
    /// iPhone Duo and an Apple TV answered a row's centre with an outer
    /// container, so press refused the row as "another native element". Only
    /// the centre hit that selects the process asks for a container (type 2).
    @Test func elementHitsUseClientTypeZeroAndProcessSelectionTwo() async throws {
        let fixture = Self.pressable()
        fixture.noFrontmost = true
        _ = try await Self.service(fixture, leases: Self.usableLeases()).run(["press", "--id", "probe.touch.reset", "--simulator", Self.uuid])
        // centre hit (selection), element hit at the target, centre hit (recheck).
        #expect(fixture.hitClientTypes == [2, 0, 2])
        let framed = Self.pressable()
        _ = try await Self.service(framed, leases: Self.usableLeases()).run(["press", "--id", "probe.touch.reset", "--simulator", Self.uuid])
        #expect(framed.hitClientTypes == [0])
    }

    /// A plain table row answers a hit by another object than the one the
    /// tree holds. It is accepted when it has the row's frame and its
    /// identifier, or its label for a row with no identifier, and refused
    /// when it has another's.
    @Test func aHitThatAnswersTheSameElementByAnotherObjectIsAccepted() async throws {
        func press(_ selector: [String], identifier: String? = "probe.list.row.31", handleIdentifier: String? = nil,
                   handleLabel: String? = nil) async throws -> [String: Any] {
            let fixture = SimulatorAXFixture()
            fixture.elements = [.init(identifier: identifier, label: "Row 31")]
            fixture.hitHandle = 77
            fixture.hitHandleIdentifier = handleIdentifier
            fixture.hitHandleLabel = handleLabel
            return try Self.json(await Self.service(fixture, leases: Self.usableLeases()).run(["press"] + selector + ["--simulator", Self.uuid]))
        }
        #expect(try await press(["--id", "probe.list.row.31"])["status"] as? String == "accepted")
        #expect(try await press(["--label", "Row 31"], identifier: nil)["status"] as? String == "accepted")
        await #expect { _ = try await press(["--id", "probe.list.row.31"], handleIdentifier: "probe.list.row.32") }
            throws: { "\($0)".contains("another native element") }
        await #expect { _ = try await press(["--label", "Row 31"], identifier: nil, handleLabel: "Cover") }
            throws: { "\($0)".contains("another native element") }
    }

    /// A SwiftUI list in a panel over a map: accessibility reports the row not
    /// visible and answers its centre with the map (the sheet probe with
    /// -ProbeSheetOverlay and -ProbeSheetMap, iOS 27.2 simulator). The press
    /// is still refused with nothing sent, and the refusal says how many
    /// elements matched and what accessibility puts at the centre.
    @Test func aHiddenTargetIsRefusedWithWhatItsCentreAnswers() async throws {
        let fixture = SimulatorAXFixture()
        fixture.elements = [.init(identifier: "probe.sheet.advance", label: "Advance", visible: false)]
        fixture.hitHandle = 77
        fixture.hitHandleIdentifier = ""
        fixture.hitHandleLabel = "Map"
        let failure = try #require(await #expect(throws: CommandFailure.self) {
            _ = try await Self.service(fixture, leases: Self.usableLeases()).run(["press", "--id", "probe.sheet.advance", "--simulator", Self.uuid])
        })
        #expect(failure.code == .preconditionChanged && failure.inputSent == .none && !fixture.kinds.contains(7))
        #expect(failure.description.contains("accessibility reports the element not visible"))
        #expect(failure.description.contains("1 element matched the selector"))
        #expect(failure.description.contains("answers another element (label 'Map'"))
        #expect(failure.description.contains("a tap at its centre sends a real touch"))
        // The hit test answering the element itself is said as such, and the
        // element is still refused: visibility is not overruled by the hit.
        let itself = SimulatorAXFixture()
        itself.elements = [.init(identifier: "probe.sheet.advance", label: "Advance", visible: false)]
        let refused = try #require(await #expect(throws: CommandFailure.self) {
            _ = try await Self.service(itself, leases: Self.usableLeases()).run(["press", "--id", "probe.sheet.advance", "--simulator", Self.uuid])
        })
        #expect(refused.description.contains("answers the element itself") && !itself.kinds.contains(7))
    }

    @Test(arguments: [
        (Bool?.some(true), Bool?.some(true), Bool?.some(true), true, String?.none),
        (true, true, false, true, "not enabled"),
        (true, true, nil, true, "enabled attribute is unavailable"),
        (true, nil, true, true, "visibility attribute is unavailable"),
        (false, true, true, true, "changed between the snapshot (false) and the live read (true)"),
        (false, false, true, true, "reports the element not visible"),
        (false, false, true, false, nil),
    ])
    func liveStateRefusalsSayWhichCheckFailed(_ snapshot: Bool?, _ live: Bool?, _ enabled: Bool?, _ requireVisible: Bool, _ expected: String?) {
        let reason = DirectAccessibilityAction.stateRefusal(snapshotVisible: snapshot, liveVisible: live, enabled: enabled, requireVisible: requireVisible)
        if let expected { #expect(reason?.contains(expected) == true) } else { #expect(reason == nil) }
    }

    @Test func archivedAttributedLabelsReadAsPlainText() {
        let attributed = AccessibilityArchiveValue.object(className: "NSMutableAttributedString",
            fields: ["NSString": .object(className: "NSMutableString", fields: ["NS.string": .string("Map")])])
        #expect(AccessibilityArchiveValue.plainText(attributed) == "Map")
        #expect(AccessibilityArchiveValue.plainText(.string("Row")) == "Row" && AccessibilityArchiveValue.plainText(.signed(1)) == nil)
        let described = DirectAccessibilityAction.describeHit(.dictionary(["3": attributed, "25": .string("map.view"),
            "21": .object(className: "NSValue", fields: ["NS.rectval": .string("{{0, 0}, {402, 874}}")])]), pid: 9, targetPid: 8)
        #expect(described == "label 'Map', identifier 'map.view', frame 0,0 402x874, process 9")
    }

    /// An element may reach past an edge of the display (a field on a zoomed
    /// web page: 392 points on a 375-point display). Its centre must be on
    /// the display and hit the element itself.
    @Test func pressAcceptsAnElementPartlyOffTheDisplayWhenItsCentreIsOnIt() async throws {
        let fixture = SimulatorAXFixture()
        fixture.elements = [.init(identifier: "wide", label: "Wide", frame: NSRect(x: -20, y: 200, width: 420, height: 40))]
        let press = try Self.json(await Self.service(fixture, leases: Self.usableLeases()).run(["press", "--id", "wide", "--simulator", Self.uuid]))
        #expect(press["status"] as? String == "accepted")
        let hit = try #require(fixture.hitPoints.last)
        #expect(abs(hit.x - 190) < 1e-9 && abs(hit.y - 220) < 1e-9)
        // Centre beyond the right edge (390 points): refused, nothing sent.
        let off = SimulatorAXFixture()
        off.elements = [.init(identifier: "wide", label: "Wide", frame: NSRect(x: 380, y: 200, width: 80, height: 40))]
        let failure = try #require(await #expect(throws: CommandFailure.self) {
            _ = try await Self.service(off, leases: Self.usableLeases()).run(["press", "--id", "wide", "--simulator", Self.uuid])
        })
        #expect(failure.code == .targetUnresolved && failure.inputSent == .none)
        #expect(failure.description.contains("target centre is outside the primary display") && !off.kinds.contains(7))
    }

    /// An element with neither identifier nor label is selected by its value.
    @Test func pressSelectsAnElementByItsValue() async throws {
        let fixture = SimulatorAXFixture()
        fixture.elements = [.init(id: 2, identifier: nil, label: nil, value: "Buscar"),
                            .init(id: 3, identifier: "other", label: "Other", value: "x", frame: NSRect(x: 100, y: 300, width: 80, height: 40))]
        let press = try Self.json(await Self.service(fixture, leases: Self.usableLeases()).run(["press", "--with-value", "Buscar", "--simulator", Self.uuid]))
        #expect(press["status"] as? String == "accepted" && (press["selector"] as? [String: String]) == ["by": "value", "text": "Buscar"])
        #expect((press["target"] as? [String: Any])?["value"] as? String == "Buscar")
        let missing = try #require(await #expect(throws: CommandFailure.self) {
            _ = try await Self.service(fixture, leases: Self.usableLeases()).run(["press", "--with-value", "Other", "--simulator", Self.uuid])
        })
        #expect(missing.code == .targetUnresolved && missing.inputSent == .none)
    }

    @Test func pressIsRefusedWhenTheSimulatorIsBusyOrUnbooted() async throws {
        let fixture = Self.pressable()
        let unusable = try #require(await #expect(throws: CommandFailure.self) {
            _ = try await Self.service(fixture).run(["press", "--id", "probe.touch.reset", "--simulator", Self.uuid])
        })
        #expect(unusable.code == .hostRequirement && unusable.inputSent == .none)
        let unbooted = try #require(await #expect(throws: CommandFailure.self) {
            _ = try await Self.service(fixture, state: "Shutdown", leases: Self.usableLeases()).run(["press", "--label", "Reset probe", "--simulator", Self.uuid])
        })
        #expect(unbooted.code == .deviceNotReady && unbooted.inputSent == .none)
        #expect(fixture.requests.isEmpty)
    }

    @Test func pressWithAnotherPIDOrAMissingTargetSendsNoAction() async throws {
        let fixture = Self.pressable()
        let foreign = try #require(await #expect(throws: CommandFailure.self) {
            _ = try await Self.service(fixture, leases: Self.usableLeases()).run(["press", "--id", "probe.touch.reset", "--pid", "7", "--simulator", Self.uuid])
        })
        #expect(foreign.code == .targetUnresolved && foreign.inputSent == .none)
        #expect(foreign.description.contains("requested PID differs from foreground application process"))
        let missing = try #require(await #expect(throws: CommandFailure.self) {
            _ = try await Self.service(fixture, leases: Self.usableLeases()).run(["press", "--id", "absent", "--simulator", Self.uuid])
        })
        #expect(missing.code == .targetUnresolved && missing.inputSent == .none)
        #expect(!fixture.kinds.contains(7))
    }

    @Test func actionWithoutAUsableReplyIsAnUnknownOutcome() async throws {
        let fixture = Self.pressable()
        fixture.actionResult = nil
        let failure = try #require(await #expect(throws: CommandFailure.self) {
            _ = try await Self.service(fixture, leases: Self.usableLeases()).run(["press", "--id", "probe.touch.reset", "--simulator", Self.uuid])
        })
        #expect(failure.code == .inputOutcomeUnknown && failure.inputSent == .possible && failure.retry == .afterInspection)
        #expect(failure.description.contains("state=submitted"))
        let refused = Self.pressable()
        refused.actionResult = false
        let refusal = try #require(await #expect(throws: CommandFailure.self) {
            _ = try await Self.service(refused, leases: Self.usableLeases()).run(["press", "--id", "probe.touch.reset", "--simulator", Self.uuid])
        })
        #expect(refusal.code == .inputOutcomeUnknown && refusal.description.contains("state=refused"))
    }

    /// A simulator search gets the search's allowance, as a physical one does:
    /// with the standard 30 s a staggered list's search of 40 steps ran out.
    @Test func searchSessionLifetimeScalesWithItsSteps() async throws {
        let sessions = SessionCounter()
        _ = try await Self.service(Self.pressable(), leases: Self.usableLeases(), sessions: sessions)
            .run(["scroll", "--label", "Reset probe", "--search", "40", "--simulator", Self.uuid])
        _ = try await Self.service(Self.pressable(), leases: Self.usableLeases(), sessions: sessions)
            .run(["scroll", "--label", "Reset probe", "--simulator", Self.uuid])
        #expect(sessions.lifetimes == [.seconds(120 + 3 * 40), .seconds(120)])
    }

    @Test func scrollReportsItsPostcondition() async throws {
        let fixture = Self.pressable()
        let receipt = try Self.json(await Self.service(fixture, leases: Self.usableLeases()).run(["scroll", "--label", "Reset probe", "--simulator", Self.uuid]))
        #expect(fixture.requests.filter { $0.kind == 7 }.map(\.action) == [11])
        #expect(receipt["status"] as? String == "postcondition-verified" && receipt["nativeResult"] as? Bool == true)
        #expect(receipt["operation"] as? String == "scroll-to-visible")
    }

    @Test func waitIsReadOnlyTakesNoLeaseAndAnswersATimeoutWith124() async throws {
        let present = Self.pressable()
        let sessions = SessionCounter()
        let met = try await Self.service(present, sessions: sessions).run(["wait", "--id", "probe.touch.reset", "--simulator", Self.uuid])
        #expect(met.exitCode == 0)
        let json = try Self.json(met)
        #expect(json["status"] as? String == "condition-met" && json["readOnly"] as? Bool == true)
        #expect((json["application"] as? [String: Any])?["selection"] as? String == "frontmost-or-centre-hit-per-poll")
        #expect(json["resolvedSimulatorUUID"] as? String == Self.uuid && json["displayRecheck"] as? String == "unchanged")
        #expect(present.kinds == [4, 1, 2, 5, 1, 4] && !present.kinds.contains(7))
        // The session's whole life scales with the wait, as for physical.
        #expect(sessions.lifetimes == [.seconds(40)])
        let absent = SimulatorAXFixture()
        let timedOut = try await Self.service(absent).run(["wait", "--id", "probe.touch.reset", "--timeout", "0", "--simulator", Self.uuid])
        #expect(timedOut.exitCode == AccessibilityWait.timeoutExitCode)
        #expect(try Self.json(timedOut)["status"] as? String == "timed-out")
    }

    @Test func waitTreatsAFrontmostChangeWithinAPollAsNotMet() async throws {
        let fixture = Self.pressable()
        // Selected 42, but the recheck finds another app frontmost.
        fixture.frontmostPIDs = [42, 77]
        let output = try await Self.service(fixture).run(["wait", "--id", "probe.touch.reset", "--timeout", "0", "--simulator", Self.uuid])
        let json = try Self.json(output)
        #expect(output.exitCode == AccessibilityWait.timeoutExitCode && json["status"] as? String == "timed-out")
        let observation = try #require(json["observation"] as? [String: Any])
        #expect(observation["reason"] as? String == "selection-changed")
        #expect((observation["detail"] as? String)?.contains("foreground application process changed") == true)
    }

    @Test func actionAndWaitDryRunsDescribeTheSimulatorRoute() async throws {
        let fixture = SimulatorAXFixture()
        let service = try Self.service(fixture, state: "Shutdown")
        let press = try Self.json(await service.run(["press", "--label", "Reset probe", "--pid", "42", "--simulator", Self.uuid], dryRun: true))
        #expect(press["backend"] as? String == "coresimulator-ax" && press["operation"] as? String == "press")
        #expect(press["pid"] as? Int == 42 && (press["selector"] as? [String: String]) == ["by": "label", "text": "Reset probe"])
        #expect(press["deviceLease"] as? String == "simulator UUID" && press["identityArguments"] == nil)
        let wait = try Self.json(await service.run(["wait", "--id", "x", "--timeout", "3", "--simulator", Self.uuid], dryRun: true))
        #expect(wait["backend"] as? String == "coresimulator-ax" && wait["operation"] as? String == "wait" && wait["readOnly"] as? Bool == true)
        #expect(wait["maximumPolls"] as? Int == 8 && wait["identityArguments"] == nil && wait["platform"] as? String == "simulator")
        #expect((wait["execution"] as? String)?.contains("foreground application") == true)
        #expect(fixture.requests.isEmpty)
    }
}
