import GameController
import os
import SwiftUI

/// Where on the Siri Remote's touch surface the finger was, as GameController
/// reports it, and where it was at the last select
/// (docs/internals/probe-app.md#where-on-the-touch-surface). The remote's
/// touch surface is a micro gamepad's direction pad; with absolute values it
/// gives the finger's position, x from -1 (left) to 1 (right) and y from -1
/// (bottom) to 1 (top), and 0,0 at the centre and after a lift alike, which
/// the event count tells apart.
@MainActor
@Observable
final class SurfaceRecord {
    /// The last position the direction pad reported, `none` before any.
    private(set) var position = "none"
    /// The position at the last select, from a button's action or from the
    /// gamepad's button A, `none` before any.
    private(set) var atSelect = "none"
    private(set) var dpadEvents = 0
    private(set) var buttonPresses = 0
    private(set) var controllers: [String] = []
    private let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "probe.tv", category: "surface")
    private var observer: (any NSObjectProtocol)?

    /// `dpad=<n> buttonA=<n> touches=<n> presses=<types> controllers=<names>`.
    var events: String {
        "dpad=\(dpadEvents) buttonA=\(buttonPresses) touches=\(touches) presses=\(presses.isEmpty ? "none" : presses.joined(separator: "|")) controllers=\(controllers.isEmpty ? "none" : controllers.joined(separator: "|"))"
    }

    func start() {
        guard observer == nil else { return }
        GCController.controllers().forEach(attach)
        observer = NotificationCenter.default.addObserver(forName: .GCControllerDidConnect, object: nil, queue: .main) { [weak self] delivered in
            // Delivered on the main queue, where it is read.
            nonisolated(unsafe) let note = delivered
            MainActor.assumeIsolated {
                guard let controller = note.object as? GCController else { return }
                self?.attach(controller)
            }
        }
    }

    /// Called by the remote record for every select it notes.
    func noteSelect(_ source: String) {
        atSelect = "dpad \(position); touch \(touch)"
        logger.info("surface select \(source, privacy: .public) at \(self.atSelect, privacy: .public)")
    }

    private func attach(_ controller: GCController) {
        let name = controller.vendorName ?? controller.productCategory
        controllers.append(name)
        logger.info("surface controller \(name, privacy: .public) category=\(controller.productCategory, privacy: .public) micro=\(controller.microGamepad != nil, privacy: .public)")
        // Every element's change goes to the log, whatever the profile.
        controller.physicalInputProfile.valueDidChangeHandler = { [weak self] _, element in
            let description = String(describing: element)
            MainActor.assumeIsolated { self?.logger.info("surface element \(description, privacy: .public)") }
        }
        guard let pad = controller.microGamepad else { return }
        pad.reportsAbsoluteDpadValues = true
        pad.allowsRotation = false
        // GameController calls these on its handler queue, the main queue.
        pad.dpad.valueChangedHandler = { [weak self] _, x, y in
            MainActor.assumeIsolated { self?.moved(x, y) }
        }
        pad.buttonA.pressedChangedHandler = { [weak self] _, _, pressed in
            MainActor.assumeIsolated { if pressed { self?.pressedA() } }
        }
    }

    /// The last indirect touch UIKit delivered (the remote's surface):
    /// `none`, or its phase, where it began and where it was last, in the
    /// window's points.
    private(set) var touch = "none"
    private(set) var touches = 0
    private(set) var presses: [String] = []
    private var touchStart = ""

    func noteTouch(_ phase: String, at point: CGPoint) {
        let where_ = String(format: "%.0f,%.0f", point.x, point.y)
        if phase == "began" { touches += 1; touchStart = where_ }
        touch = "\(phase) from \(touchStart) at \(where_)"
        logger.info("surface touch \(self.touch, privacy: .public)")
    }

    func notePress(_ type: String, _ phase: String) {
        if phase == "began" { presses.append(type); if presses.count > 8 { presses.removeFirst() } }
        logger.info("surface press \(type, privacy: .public) \(phase, privacy: .public) touch \(self.touch, privacy: .public)")
    }

    private func moved(_ x: Float, _ y: Float) {
        dpadEvents += 1
        position = String(format: "%.3f,%.3f", x, y)
        logger.info("surface dpad \(self.position, privacy: .public)")
    }

    private func pressedA() {
        buttonPresses += 1
        noteSelect("buttonA")
    }
}

/// Puts a watching recognizer on the window: the remote's surface reaches
/// UIKit as indirect touches, and its buttons as presses, through the
/// focused view's chain, so the window sees them whatever has the focus.
struct SurfaceTouchCatcher: UIViewRepresentable {
    let record: SurfaceRecord

    func makeUIView(context: Context) -> CatcherView { CatcherView(record: record) }
    func updateUIView(_ view: CatcherView, context: Context) {}

    final class CatcherView: UIView {
        let record: SurfaceRecord
        private var installed = false
        init(record: SurfaceRecord) { self.record = record; super.init(frame: .zero) }
        required init?(coder: NSCoder) { nil }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard let window, !installed else { return }
            installed = true
            window.addGestureRecognizer(Watcher(record: record))
        }
    }

    /// Never recognizes: it only reads, and fails at the end of each touch
    /// or press so that nothing else is held back.
    final class Watcher: UIGestureRecognizer {
        let record: SurfaceRecord
        init(record: SurfaceRecord) {
            self.record = record
            super.init(target: nil, action: nil)
            cancelsTouchesInView = false
            delaysTouchesBegan = false
            delaysTouchesEnded = false
            allowedTouchTypes = [NSNumber(value: UITouch.TouchType.indirect.rawValue)]
            allowedPressTypes = [UIPress.PressType.select, .upArrow, .downArrow, .leftArrow, .rightArrow,
                                 .menu, .playPause].map { NSNumber(value: $0.rawValue) }
        }

        // Another recognizer's success (a button's select) must not end this
        // one's watch, nor this one stop another.
        override func canBePrevented(by preventing: UIGestureRecognizer) -> Bool { false }
        override func canPrevent(_ prevented: UIGestureRecognizer) -> Bool { false }

        private func note(_ touches: Set<UITouch>, _ phase: String) {
            guard let touch = touches.first else { return }
            record.noteTouch(phase, at: touch.location(in: view))
        }
        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) { note(touches, "began") }
        override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) { note(touches, "moved") }
        override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) { note(touches, "ended"); state = .failed }
        override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) { note(touches, "cancelled"); state = .failed }

        private static let names: [UIPress.PressType: String] = [.select: "select", .upArrow: "up", .downArrow: "down",
            .leftArrow: "left", .rightArrow: "right", .menu: "menu", .playPause: "play-pause"]
        private func note(_ presses: Set<UIPress>, _ phase: String) {
            for press in presses { record.notePress(Self.names[press.type] ?? "type-\(press.type.rawValue)", phase) }
        }
        override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent) { note(presses, "began") }
        // A press's end leaves the state alone, so a touch still down is
        // followed to its own end.
        override func pressesEnded(_ presses: Set<UIPress>, with event: UIPressesEvent) { note(presses, "ended") }
        override func pressesCancelled(_ presses: Set<UIPress>, with event: UIPressesEvent) { note(presses, "cancelled") }
    }
}
