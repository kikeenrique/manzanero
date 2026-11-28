import AppleDeviceBridge
import Foundation

/// `remote select --at <x> <y>`: a click at a point of the first-generation
/// Siri Remote's touch surface, which clicks as a whole while the app can
/// read where the finger was (docs/guides/apple-tv.md#remote-touch-surface).
///
/// Two services at once, each on its own connection: one contact held at
/// the point on a touch-pad service created for the call, as a swipe's is,
/// by the live stream a batch's `hold` uses (`HoldStream` with one contact,
/// its report sent again every 250 ms), and select pressed on its usual key
/// while the contact is down. In order: the contact down, a short settle,
/// select down, its hold, select up, the contact up. Nothing is retried.
struct RemoteClick: Equatable, Sendable {
    static let option = "--at"
    static let button = "select"
    /// Select is the Return key on both platforms, as a plain `remote select`.
    static let selectUsage: UInt64 = 40
    /// From the contact's first report to the start of the select press.
    static let settleMilliseconds = 150
    /// The longest wait for the contact's first report: the bridge's own
    /// bounds before input (a 15 s socket request, 3 s for the service and
    /// 3 s for the readiness barrier) and a margin.
    static let contactTimeoutSeconds = 25.0
    /// How often that wait looks for cancellation.
    static let pollSeconds = 0.05
    static let usage = "remote select --at <x> <y> takes a point of the remote's touch surface, x and y each in 0...1 from its top-left corner, with select only and without --travel or --seconds; no input sent."
    static let execution = "hold one contact at the point on a touch-pad service created for this call on the Universal HID service (its report sent again every \(HoldStep.refreshMilliseconds) ms), wait \(settleMilliseconds) ms, press select (keyboard usage 40) on the keyboard service on a connection of its own, then lift the contact and confirm it with the touch-pad connection's barrier. A failure after the contact is down lifts it; a release that cannot be confirmed quarantines the device. No helper executable, no retry."

    let x: Double
    let y: Double

    init(x: String, y: String) throws {
        guard let x = Double(x), let y = Double(y), x.isFinite, y.isFinite, (0...1).contains(x), (0...1).contains(y) else {
            throw CommandFailure.usage(Self.usage)
        }
        self.x = x
        self.y = y
    }

    /// The point in the touch pad's 16-bit space, as a swipe's points are.
    var position: [Int] { [x, y].map { Int(($0 * 65535).rounded()) } }

    var json: [String: Any] {
        ["x": x, "y": y, "coordinateSpace": "normalized-touch-surface, origin top-left", "settleMilliseconds": Self.settleMilliseconds,
         "refreshMilliseconds": HoldStep.refreshMilliseconds,
         "sequence": ["contact-down", "settle", "select-down", "select-up", "contact-up"]]
    }

    /// Runs the click and returns the receipt's `click` object. The effects
    /// are injectable for tests: `start` starts the touch-pad stream on a
    /// thread of its own, `press` presses select (down, the hold, up) on its
    /// own service, and `pause` is the settle, which ends early with
    /// CancellationError when cancelled.
    func perform(start: (HoldStream) -> Void, press: () throws -> Void, pause: (Duration) throws -> Void,
                 isCancelled: () -> Bool = { Task.isCancelled }) throws -> [String: Any] {
        let stream = HoldStream(slots: 1, held: position)
        start(stream)
        var waited = 0.0
        contact: while true {
            if isCancelled() {
                // Before the contact is down: stop at once.
                throw Self.beforeContact(stream.end(stopping: true), cancelled: true)
            }
            switch stream.waitUntilHolding(seconds: Self.pollSeconds) {
            case .holding: break contact
            case .ended(let outcome): throw Self.beforeContact(outcome, cancelled: false)
            case .waiting:
                waited += Self.pollSeconds
                if waited >= Self.contactTimeoutSeconds {
                    let outcome = stream.end(stopping: true)
                    throw outcome.status == ADCInputOutcomeUnknown ? Self.unknown(outcome, at: self, pressed: false)
                        : CommandFailure(.timeout, "remote select --at: the touch-pad contact was not down within \(Int(Self.contactTimeoutSeconds)) s; select was not pressed. \(outcome.message)", inputSent: .none)
                }
            }
        }
        // The contact is down: whatever happens next, it is lifted before
        // anything is reported.
        var failure: (any Error)?
        var pressed = false
        do {
            try pause(.milliseconds(Self.settleMilliseconds))
            if isCancelled() { throw CancellationError() }
            pressed = true
            try press()
        } catch { failure = error }
        let outcome = stream.end(stopping: false)
        guard outcome.status == 0 else { throw Self.unknown(outcome, at: self, pressed: pressed) }
        if let failure {
            if failure is CancellationError || isCancelled() { throw CancellationError() }
            let lifted = "The contact at \(x), \(y) went down before it and was lifted, confirmed by the touch-pad service's barrier. No automatic replay."
            guard let command = failure as? CommandFailure else {
                throw CommandFailure(.inputOutcomeUnknown, "remote select --at: select failed: \(failure) \(lifted)", inputSent: .possible)
            }
            if command.code == .inputOutcomeUnknown || command.inputSent != .none {
                throw CommandFailure(.inputOutcomeUnknown, "remote select --at: \(command.description) \(lifted)", inputSent: .possible)
            }
            // Select never went out, but tvOS saw a touch.
            throw CommandFailure(command.code, "remote select --at: select was not sent: \(command.description) \(lifted)", inputSent: .possible)
        }
        let statistics = stream.statistics
        var receipt = json
        receipt["contactReports"] = statistics.reports
        receipt["contactRefreshReports"] = statistics.refreshes
        receipt["contactMilliseconds"] = Int(statistics.heldNanoseconds / 1_000_000)
        receipt["release"] = "confirmed-by-barrier"
        return receipt
    }

    /// The stream ended, or was stopped, before its contact was confirmed down.
    private static func beforeContact(_ outcome: HoldStream.Outcome, cancelled: Bool) -> any Error {
        if outcome.status == ADCInputOutcomeUnknown {
            return CommandFailure(.inputOutcomeUnknown, "remote select --at: the touch-pad stream stopped as its contact was going down; its release is not confirmed and select was not pressed. \(outcome.message) Inspect the device before clearing quarantine; no automatic replay.", inputSent: .possible)
        }
        if cancelled { return CancellationError() }
        return outcome.failure ?? CommandFailure(.internal, "remote select --at: the touch-pad stream ended before its contact went down; nothing was sent.", inputSent: .none)
    }

    private static func unknown(_ outcome: HoldStream.Outcome, at click: RemoteClick, pressed: Bool) -> CommandFailure {
        CommandFailure(.inputOutcomeUnknown, "remote select --at: the contact at \(click.x), \(click.y) went down\(pressed ? " and select was attempted" : "; select was not pressed"), and the contact's release is not confirmed. \(outcome.message) Inspect the device before clearing quarantine; no automatic replay.", inputSent: .possible)
    }
}
