import CoreVideo
import Foundation

/// What the capture loops use of one media session: `NativeMediaFrames`
/// on a device, a scripted stream in the tests.
@MainActor protocol NativeRecordingSession: AnyObject {
    var audioProfile: NativeMediaFrames.AudioProfile? { get }
    var ownedIdentifier: UInt32? { get }
    var ownedAudioIdentifier: UInt32? { get }
    var receiverReportsSent: UInt64 { get }
    var senderReportsObserved: UInt64 { get }
    var negotiatedFeedback: String { get }
    var audioReceiverReportsSent: UInt64 { get }
    var audioFeedbackNote: String? { get }
    func startAudio() throws
    func start(displayID: Int64) throws
    func packetProfile() -> [String: UInt64]?
    func requireActive() throws
    func nextPacket() throws -> Data?
    func nextAudioPacket() throws -> Data?
    @discardableResult func close() -> NativeMediaFrames.Cleanup
}

extension NativeMediaFrames: NativeRecordingSession {}

/// What the capture loops use of a decoder: `NativeHEVCDecoder`, or one
/// that makes a picture of every access unit in the tests.
@MainActor protocol NativeRecordingDecoder: AnyObject {
    func decodePixels(_ unit: MediaHEVCAccessUnit, emit: Bool, crop: (width: Int, height: Int)?, turn: Int) throws -> CVReadOnlyPixelBuffer?
    func decodeFrameJPEG(_ unit: MediaHEVCAccessUnit, emit: Bool, crop: (width: Int, height: Int), turn: Int, quality: Double) throws -> Data?
    func close()
}

extension NativeHEVCDecoder: NativeRecordingDecoder {}

/// Where the recording loop writes: `NativeVideoEncoder`, or a counter in
/// the tests.
protocol NativeRecordingSink: Actor {
    func consume(_ frame: NativeVideoFrame) async throws
    func consumeAudio(_ samples: [Int16], nanoseconds: UInt64) async throws
    func finish(partial: Bool) async throws -> Int
    func cancel()
}

extension NativeVideoEncoder: NativeRecordingSink {}

/// Everything the capture loops do to the device and to time, so that a
/// test can run them, restarts included, against a scripted stream and a
/// clock of its own (docs/internals/recording-recovery.md#how-it-is-tested-before-a-device).
@MainActor struct NativeRecordingLink {
    /// A new media session on the current endpoint, not yet started.
    var open: () throws -> any NativeRecordingSession
    var decoder: (_ width: Int, _ height: Int) throws -> any NativeRecordingDecoder
    /// How many media sessions the device runs (read-only, a fresh connection).
    var sessionCount: () throws -> UInt64
    /// Stops a lost session's streams by the identifiers they were given at
    /// their start: its video, and its sound if it had one.
    var stop: (_ identifiers: [UInt32]) -> NativeMediaFrames.Cleanup
    /// Fresh device details, tunnel assertion and endpoint after a lost link:
    /// the device's address can change when its cable comes back.
    var relink: () throws -> Void
    /// Releases the tunnel assertion.
    var release: () -> NativeTunnelAssertion.Release
    /// Host time in nanoseconds.
    var now: () -> UInt64
    /// The wait when no packet is ready.
    var idle: () async throws -> Void
    /// The wait between two looks for a device that stopped answering.
    var pause: () -> Void
    /// What to add to the failure of a started stream that delivered nothing.
    var firewallHint: () -> String?

    /// The link to a physical device for `record` and `frames`: its
    /// identity, tunnel assertion, media endpoint and display, read once;
    /// a restart after a lost link reads the details, assertion and
    /// endpoint again. `reserved` is the device's CoreDevice UUID, for the
    /// one-stream-per-device reservation. `displayAssumed` says the display
    /// is an Apple TV's assumed one (`AssumedDisplay.stream`), identifier 1.
    static func device(_ device: String, operation: String, runner: ToolRunner) throws
        -> (link: NativeRecordingLink, reserved: String, display: DirectTouchDisplay, displayAssumed: Bool)
    {
        let input = CoreDeviceInput(device: device, operation: operation, operands: [])
        let details = try runner.run(input.identityPlan().arguments, timeout: 20)
        let identity = try DirectPhysicalInput.identity(input, query: { _ in details })
        // The assertion and the endpoint address the device by its hardware
        // UDID, whatever the caller named it by.
        let udid = try CoreDeviceInput.hardwareUDID(details)
        var assertion = try NativeTunnelAssertion(device: udid, details: details)
        do {
            let inventory = try runner.run(["devicectl", "list", "devices", "--timeout", "15", "--json-output", "-", "--quiet"])
            var endpoint = try NativeMediaEndpoint.resolve(details: details, inventory: inventory, requested: udid)
            // The display's own identifier, or for an Apple TV that does not
            // report its displays the assumed display's, 1 (`AssumedDisplay`).
            let (display, displayAssumed) = try AssumedDisplay.stream(details: details, uuid: identity.uuid) {
                try runner.run(AccessibilityDisplay.plan(device: identity.uuid).arguments, timeout: 15)
            }
            let link = NativeRecordingLink(
                open: { try NativeMediaFrames(endpoint: endpoint, version: identity.version, plainOffer: display.external) },
                decoder: { try NativeHEVCDecoder(width: $0, height: $1) },
                sessionCount: { try NativeMediaInspection.sessionCount(uuid: identity.uuid, version: identity.version) },
                stop: { NativeMediaFrames.stop(identifiers: $0, uuid: identity.uuid, version: identity.version) },
                relink: {
                    let fresh = try runner.run(input.identityPlan().arguments, timeout: 20)
                    assertion.close()
                    assertion = try NativeTunnelAssertion(device: udid, details: fresh)
                    endpoint = try NativeMediaEndpoint.resolve(details: fresh, inventory: runner.run([
                        "devicectl", "list", "devices", "--timeout", "15", "--json-output", "-", "--quiet"]), requested: udid)
                },
                release: { assertion.close() },
                now: { DispatchTime.now().uptimeNanoseconds },
                idle: { try await Task.sleep(for: .milliseconds(2)) },
                pause: { Thread.sleep(forTimeInterval: 1) },
                firewallHint: { HostFirewall.check().recordingHint })
            return (link, endpoint.uuid, display, displayAssumed)
        } catch {
            assertion.close()
            throw error
        }
    }
}

/// One media session after another on the same endpoint, for `record` and
/// `frames` (docs/internals/recording-recovery.md): the session, decoder and
/// assembler in use, and a restart after a loss that closes the lost
/// session, confirms its end (waiting for a device that stopped answering
/// and stopping its own lost stream by identifier), and opens the next.
@MainActor final class NativeStreamSessions {
    let link: NativeRecordingLink
    let displayID: Int64
    private(set) var capture: (any NativeRecordingSession)?
    private(set) var decoder: (any NativeRecordingDecoder)?
    var assembler = MediaVideoAssembler()
    /// The negotiated video profile of the first session; a restart must match it.
    private(set) var width: UInt64 = 0
    private(set) var height: UInt64 = 0
    private(set) var payload: UInt64 = 0
    private var earlierReportsSent: UInt64 = 0
    private var earlierReportsObserved: UInt64 = 0
    /// The last lost session's cleanup, for a capture that ends holding its
    /// picture, or is kept after a failure, with no session open.
    private(set) var closedCleanup: NativeMediaFrames.Cleanup?
    /// A lost session's absence read from the device's session count after
    /// its stop could not be confirmed (an unreachable device).
    private(set) var absenceByCount = false
    /// The lost session's stream identifiers, video and then sound, kept
    /// across restart attempts.
    private var lostIdentifiers: [UInt32] = []
    private var stoppedByIdentifier = false
    /// With sound, each session starts its sound stream before its video, as
    /// the first one does, and a restart must agree on the same sound
    /// (its stream identifier aside, which is new each time).
    let audio: Bool
    private var audioProfile: NativeMediaFrames.AudioProfile?
    private var earlierAudioReportsSent: UInt64 = 0
    /// Sessions opened after the first; the sound track starts a new
    /// timeline for each (`NativeAudioTrack.restart`).
    private(set) var generation = 0
    /// Whether a restart found the device running a media session that is
    /// not this capture's: another viewer, such as Device Hub's screen view,
    /// has the screen. The capture ends there with that reason; it does not
    /// wait for the viewer to leave (the human owner's decision of 2026-11-22).
    private(set) var anotherViewer = false

    /// The failure for a screen another viewer holds, once it is known.
    private func anotherViewerFailure(_ detail: String) -> CommandFailure {
        anotherViewer = true
        return CommandFailure(.deviceBusy,
            "Another viewer took the device's screen (such as Device Hub's screen view): \(detail) The capture ends here; it does not take the screen back or wait for the viewer to leave.",
            inputSent: .none)
    }

    init(link: NativeRecordingLink, displayID: Int64, audio: Bool = false) {
        self.link = link
        self.displayID = displayID
        self.audio = audio
    }

    /// Receiver reports sent for the sound streams of every session so far.
    var audioReceiverReportsSent: UInt64 { earlierAudioReportsSent + (capture?.audioReceiverReportsSent ?? 0) }

    /// The sound profile the first session agreed on; restarts must match it.
    func rememberAudio(_ profile: NativeMediaFrames.AudioProfile) { audioProfile = profile }

    private static func sameSound(_ a: NativeMediaFrames.AudioProfile, _ b: NativeMediaFrames.AudioProfile) -> Bool {
        a.payloadType == b.payloadType && a.codecType == b.codecType && a.sampleRate == b.sampleRate
            && a.channels == b.channels && a.packetMilliseconds == b.packetMilliseconds
    }

    /// Opens the first session; the caller starts it (sound first, if any).
    func open() throws -> any NativeRecordingSession {
        let session = try link.open()
        capture = session
        return session
    }

    /// Reads the first session's video profile and makes its decoder.
    func negotiate() throws -> UInt8 {
        guard let profile = capture?.packetProfile(), let width = profile["width"], let height = profile["height"],
              let payload = profile["payloadType"], let payloadType = UInt8(exactly: payload) else {
            throw CommandFailure(.transportFailed, "The native stream has no negotiated video profile.", inputSent: .none)
        }
        (self.width, self.height, self.payload) = (width, height, payload)
        decoder = try link.decoder(Int(width), Int(height))
        return payloadType
    }

    /// Closes the session in use; nil when none is open.
    func close() -> NativeMediaFrames.Cleanup? {
        decoder?.close()
        return capture?.close()
    }

    var receiverReportsSent: UInt64 { earlierReportsSent + (capture?.receiverReportsSent ?? 0) }
    var senderReportsObserved: UInt64 { earlierReportsObserved + (capture?.senderReportsObserved ?? 0) }
    /// RTCP report counts of the sessions already closed.
    var closedReports: (sent: UInt64, observed: UInt64) { (earlierReportsSent, earlierReportsObserved) }

    /// Closes the lost session and opens the next on the same endpoint.
    func restart() throws {
        earlierReportsSent += capture?.receiverReportsSent ?? 0
        earlierReportsObserved += capture?.senderReportsObserved ?? 0
        earlierAudioReportsSent += capture?.audioReceiverReportsSent ?? 0
        decoder?.close(); decoder = nil
        if let identifier = capture?.ownedIdentifier {
            lostIdentifiers = [identifier] + (capture?.ownedAudioIdentifier.map { [$0] } ?? [])
        }
        let cleanup = capture?.close() ?? closedCleanup; capture = nil
        closedCleanup = cleanup
        if cleanup?.stopAcknowledged != true || cleanup?.ownedStreamAbsent != true {
            // The stop could not be confirmed, as when the cable is pulled:
            // the device cannot answer. Wait for it to answer again, then
            // require that it runs no media session at all; a session still
            // running is not stopped.
            let deadline = link.now() + RecordingRecovery.linkWaitNanoseconds
            var count: UInt64?
            while count == nil {
                try Task.checkCancellation()
                count = try? link.sessionCount()
                if count == nil {
                    guard link.now() < deadline else {
                        throw CommandFailure(.timeout, "Native capture lost the device and it did not answer again within \(RecordingRecovery.linkWaitNanoseconds / 1_000_000_000) s, so the lost session's end could not be confirmed and no new one was opened. \(cleanup?.diagnostic ?? "")", inputSent: .none)
                    }
                    link.pause()
                }
            }
            if count != 0 {
                // Seen on the iPhone 13 mini after a pulled cable: the lost
                // session was still running. Stop it by its own identifiers
                // (video, and sound if it had any), the stop that could not
                // be sent before, and require that no session remains.
                guard !lostIdentifiers.isEmpty else {
                    throw CommandFailure(.preconditionChanged, "Native capture's lost session ended unconfirmed and the device still runs \(count!) media session(s) it cannot identify as its own, so no new one was opened; nothing was stopped.", inputSent: .none)
                }
                let stopped = link.stop(lostIdentifiers)
                guard stopped.ownedStreamAbsent else {
                    // Seen twice on the iPhone 13 mini on 2026-11-21: Device
                    // Hub's screen view ended this stream, the stop by
                    // identifier was not acknowledged (the device had ended
                    // it) and Device Hub's session was the one running.
                    throw anotherViewerFailure("this capture's lost session was stopped by identifier (acknowledged: \(stopped.stopAcknowledged)) and the device still runs a media session, so no new one was opened. \(stopped.diagnostic ?? "")")
                }
                stoppedByIdentifier = true
            }
            absenceByCount = true
            closedCleanup = NativeMediaFrames.Cleanup(startAttempted: true, stopAcknowledged: (cleanup?.stopAcknowledged ?? false) || stoppedByIdentifier,
                ownedStreamAbsent: true, diagnostic: stoppedByIdentifier
                    ? "The lost session was stopped by its identifier once the device answered again; no session remained."
                    : "The lost session's absence was read from the device's media session count (0).")
            // The link may have come back on another address.
            try link.relink()
        } else if let count = try? link.sessionCount(), count != 0 {
            // The lost session's end was confirmed, so a session still
            // running is another client's.
            throw anotherViewerFailure("this capture's lost session ended and the device runs \(count) other media session(s), so no new one was opened.")
        }
        capture = try link.open()
        if audio {
            // Sound first, as the first session and Device Hub start it.
            try capture?.startAudio()
            guard let first = audioProfile, let again = capture?.audioProfile, Self.sameSound(first, again) else {
                throw CommandFailure(.preconditionChanged, "A restarted native session negotiated other sound or none; the capture stops.", inputSent: .none)
            }
        }
        try capture?.start(displayID: displayID)
        guard let again = capture?.packetProfile(), again["width"] == width, again["height"] == height, again["payloadType"] == payload else {
            throw CommandFailure(.preconditionChanged, "A restarted native session negotiated another picture size or payload; the capture stops.", inputSent: .none)
        }
        decoder = try link.decoder(Int(width), Int(height))
        assembler = MediaVideoAssembler()
        generation += 1
    }

    /// Restarts after a loss when the bounds allow; false when the picture
    /// is to be held instead. A failure without a restart is thrown as it
    /// always was; with no `recovery`, any failure is.
    func recover(_ reason: RecordingRecovery.Reason, _ error: (any Error)?, _ recovery: inout RecordingRecovery?) throws -> Bool {
        guard var state = recovery else {
            if let error { throw error }
            return false
        }
        defer { recovery = state }
        var lastError = error
        while true {
            switch state.decide(reason, at: link.now()) {
            case .hold: return false
            case .fail: throw lastError ?? CommandFailure(.transportFailed, "Native capture lost its stream (\(reason.rawValue)).", inputSent: .none)
            case .restart:
                do { try restart(); return true }
                catch {
                    if error is CancellationError || Task.isCancelled { throw CancellationError() }
                    // A changed stream, a session still running or a device
                    // that never came back: another attempt would meet the same.
                    // Another viewer's screen is not taken back either.
                    if let failure = error as? CommandFailure, [.preconditionChanged, .timeout, .deviceBusy].contains(failure.code) { throw failure }
                    lastError = error
                }
            }
        }
    }

    /// Whether a new video packet counts as traffic for the stall "packets
    /// and no picture": only one with a new sequence number and timestamp.
    /// An Apple TV with a still screen sends no new picture after about five
    /// seconds and repeats one 48-byte packet, unchanged, once a second (the
    /// Apple TV 4K, 2026-11-21); counted as traffic, the repeats and the
    /// datagrams between them made that a stall and restarted a healthy session.
    private var lastPacketKey: Data?
    func isNewVideoPacket(_ packet: Data) -> Bool {
        let key = packet.subdata(in: 2..<8)
        defer { lastPacketKey = key }
        return key != lastPacketKey
    }
}

@MainActor enum NativeRecording {
    private static var sessions: NativeRecordingSessions { .shared }

    static func execute(_ command: RecordingCommand, staging: URL, runner: ToolRunner) async throws
        -> NativeRecordingReceipt
    {
        let (link, reserved, display, displayAssumed) = try NativeRecordingLink.device(command.device, operation: "record", runner: runner)
        defer { _ = link.release() }
        let encoder = try NativeVideoEncoder(destination: staging, seconds: command.seconds, codec: command.codec, audio: command.audio)
        try await sessions.begin(reserved)
        // An Apple TV's screen fills the stream's width and leaves black
        // rows below it, which `frames` drops too. A phone's movie keeps
        // the whole picture, as it always has.
        let crop: (Int, Int) -> (width: Int, height: Int)? = { width, height in
            display.external ? FramesCommand.visibleSize(display: display, stream: (width, height)) : nil
        }
        do {
            // The panel's picture turned into the interface's orientation, as
            // Apple's screenshot is; read once, when the recording starts.
            var receipt = try await record(seconds: command.seconds, audio: command.audio, displayID: Int64(display.id),
                                           crop: crop, turn: display.pictureTurn, encoder: encoder, link: link)
            receipt.pictureTurn = display.pictureTurn
            receipt.displayAssumed = displayAssumed
            await sessions.end(reserved)
            return receipt
        } catch {
            await sessions.end(reserved)
            throw error
        }
    }

    /// The recording loop: one media session after another on the same
    /// endpoint, as recovery allows, written to `encoder` for `seconds` from
    /// the first picture. Every effect on the device and every reading of
    /// the clock goes through `link`.
    static func record(seconds: Double, audio: Bool, displayID: Int64, crop: (Int, Int) -> (width: Int, height: Int)?, turn: Int = 0,
                       encoder: any NativeRecordingSink, link: NativeRecordingLink) async throws -> NativeRecordingReceipt {
        let media = NativeStreamSessions(link: link, displayID: displayID, audio: audio)
        var packetCount = 0
        var unitCount = 0
        var decodedCount = 0
        let duration = UInt64(seconds * 1_000_000_000)
        // A lost session after the first picture is restarted on the same
        // endpoint (docs/internals/recording-recovery.md), with its sound stream too
        // since 2026-11-22.
        var recovery: RecordingRecovery? = RecordingRecovery(durationNanoseconds: duration)
        /// The session the sound track's timeline belongs to.
        var soundGeneration = 0
        /// The sound track, with --audio; its receipt goes with a kept movie too.
        var sound: NativeAudioTrack?
        do {
            let first = try media.open()
            // The device's sound is a second stream, started before the
            // video as Apple's Device Hub starts it. With --audio a failure
            // to start it fails the recording: there is no silent fallback.
            if audio {
                try first.startAudio()
                guard let agreed = first.audioProfile else {
                    throw CommandFailure(.transportFailed, "Native recording has no negotiated audio profile.", inputSent: .none)
                }
                sound = try NativeAudioTrack(profile: agreed)
                media.rememberAudio(agreed)
            }
            try first.start(displayID: displayID)
            let payloadType = try media.negotiate()
            let cropped = crop(Int(media.width), Int(media.height))
            let startup = link.now() + 12_000_000_000
            var firstPicture: UInt64?
            var last: UInt64 = 0
            var checked = link.now()
            var received = 0
            func recoverable(_ error: any Error) -> Bool {
                recovery?.first != nil && !(error is CancellationError) && !Task.isCancelled
            }
            while true {
                try Task.checkCancellation()
                let now = link.now()
                if let firstPicture, now - firstPicture >= duration { break }
                if firstPicture == nil, now >= startup {
                    throw CommandFailure(.timeout, "Native recording exceeded its twelve-second first-frame budget.", inputSent: .none)
                }
                if let reason = recovery?.stall(at: now) {
                    _ = try media.recover(reason, nil, &recovery)
                    continue
                }
                if now - checked >= 1_000_000_000, recovery?.heldFrom == nil {
                    do { try media.capture?.requireActive() }
                    catch where recoverable(error) {
                        _ = try media.recover(.streamEnded, error, &recovery)
                        checked = link.now()
                        continue
                    }
                    checked = link.now()
                }
                // A restarted session's sound has timestamps of its own: its
                // first packet starts a new timeline where it arrives.
                if sound != nil, media.generation != soundGeneration {
                    try sound?.restart()
                    soundGeneration = media.generation
                }
                // Sound from before the first picture is dropped: the movie
                // starts there. A failed read of the sound is a lost stream.
                var soundLost: (any Error)?
                while sound != nil, recovery?.heldFrom == nil {
                    let datagram: Data?
                    do { datagram = try media.capture?.nextAudioPacket() }
                    catch where recoverable(error) { soundLost = error; break }
                    guard let datagram else { break }
                    guard let firstPicture else { continue }
                    for piece in sound?.accept(datagram, nanoseconds: now - firstPicture) ?? [] where piece.nanoseconds < duration {
                        try await encoder.consumeAudio(piece.samples, nanoseconds: piece.nanoseconds)
                    }
                }
                if let soundLost {
                    _ = try media.recover(.transportFailed, soundLost, &recovery)
                    continue
                }
                let next: Data?
                do { next = recovery?.heldFrom == nil ? try media.capture?.nextPacket() : nil }
                catch where recoverable(error) {
                    _ = try media.recover(.transportFailed, error, &recovery)
                    continue
                }
                guard let packet = next else {
                    try await link.idle()
                    continue
                }
                packetCount += 1
                received += packet.count
                guard received <= 1024 * 1024 * 1024 else {
                    throw CommandFailure(.transportFailed, "Native recording exceeded its one-GiB transport budget.", inputSent: .none)
                }
                guard let video = MediaRTPPacket(packet, payloadType: payloadType) else { continue }
                if media.isNewVideoPacket(packet) { recovery?.packet(at: now) }
                guard let unit = try media.assembler.accept(video) else { continue }
                unitCount += 1
                guard let pixels = try media.decoder?.decodePixels(unit, emit: firstPicture == nil || now - last >= 33_333_333, crop: cropped, turn: turn)
                else { continue }
                decodedCount += 1
                let time = link.now()
                if firstPicture == nil { firstPicture = time }
                recovery?.picture(at: time)
                guard let firstPicture, time - firstPicture < duration else { break }
                try await encoder.consume(NativeVideoFrame(nanoseconds: time - firstPicture, pixels: pixels))
                last = time
            }
            // A held picture means the stream was lost for good; its cleanup is still checked.
            if recovery?.heldFrom == nil { try media.capture?.requireActive() }
            let reportsSent = media.receiverReportsSent, reportsObserved = media.senderReportsObserved
            let feedback = media.capture?.negotiatedFeedback ?? "unknown"
            sound?.reports(sent: media.audioReceiverReportsSent, note: media.capture?.audioFeedbackNote)
            guard let cleanup = media.close() ?? (recovery?.heldFrom != nil ? media.closedCleanup : nil) else {
                throw CommandFailure(.internal, "Native recording lost its media owner.", inputSent: .none)
            }
            let release = link.release()
            guard cleanup.stopAcknowledged || media.absenceByCount, cleanup.ownedStreamAbsent, release.confirmed else {
                throw CommandFailure(.transportFailed,
                        "Native recording cleanup unconfirmed: owned stop=\(cleanup.stopAcknowledged), stream absent=\(cleanup.ownedStreamAbsent), tunnel release=\(release.status). \(cleanup.diagnostic ?? "")",
                        inputSent: .none
                )
            }
            try Task.checkCancellation()
            let frames = try await encoder.finish(partial: false)
            return NativeRecordingReceipt(frames: frames, media: cleanup, assertionRelease: release.status,
                receiverReportsSent: reportsSent,
                senderReportsObserved: reportsObserved,
                negotiatedFeedback: feedback, audio: sound?.receipt, recovery: recovery)
        } catch {
            sound?.reports(sent: media.audioReceiverReportsSent, note: media.capture?.audioFeedbackNote)
            let cleanup = media.close() ?? media.closedCleanup
            let release = link.release()
            // A failure or an interrupt after pictures were captured keeps
            // them: the movie ends after its last picture and the result says
            // it is partial, as `frames` keeps the frames it wrote (the human
            // owner's decision of 2026-11-22). The movie is finished in a task
            // of its own, so an interrupt does not cancel the writing.
            let interrupted = error is CancellationError || Task.isCancelled
            if decodedCount > 0, let frames = try? await Task(operation: { try await encoder.finish(partial: true) }).value {
                return NativeRecordingReceipt(frames: frames,
                    media: cleanup ?? NativeMediaFrames.Cleanup(startAttempted: true, stopAcknowledged: false, ownedStreamAbsent: false, diagnostic: nil),
                    assertionRelease: release.status, receiverReportsSent: media.closedReports.sent, senderReportsObserved: media.closedReports.observed,
                    negotiatedFeedback: "unknown", audio: sound?.receipt, recovery: recovery,
                    partial: interrupted
                        ? "Interrupted. Capture: packets=\(packetCount), access units=\(unitCount), pixel frames=\(decodedCount)."
                        : "\(error) Capture: packets=\(packetCount), access units=\(unitCount), pixel frames=\(decodedCount).",
                    stopCause: interrupted ? "interrupted" : (media.anotherViewer ? "another-viewer" : "failure"))
            }
            await encoder.cancel()
            var detail = "\(error) Capture: packets=\(packetCount), access units=\(unitCount), pixel frames=\(decodedCount). Cleanup: owned stop=\(cleanup?.stopAcknowledged ?? false), stream absent=\(cleanup?.ownedStreamAbsent ?? false), tunnel release=\(release.status). \(cleanup?.diagnostic ?? "")"
            // A started stream that delivers nothing is what a firewall
            // dropping the incoming video looks like.
            var firewallDrops = false
            if packetCount == 0, !(error is CancellationError), !Task.isCancelled, let hint = link.firewallHint() {
                detail += " \(hint)"
                firewallDrops = true
            }
            if error is CancellationError || Task.isCancelled {
                FileHandle.standardError.write(Data("\(detail)\n".utf8))
                throw CancellationError()
            }
            throw CommandFailure.nativeRecording(detail, wrapping: error, firewallDropsVideo: firewallDrops)
        }
    }
}
