import Foundation
import AVFoundation
import Synchronization

/// The name the selected Xcode's `devicectl` gives its screen recorder under
/// `device capture`: Xcode 27.3's lists `screenrecording`, Xcode 27.2's
/// `screen-record`. The tool supports Xcode 27, so the name is read from
/// what that `devicectl` lists in its help, never from a version number and
/// never hard-coded (docs/guides/recording.md#rules-for-changing-this).
enum ScreenRecordingSubcommand {
    /// Xcode 27.3's name, chosen first when both are listed.
    static let current = "screenrecording"
    /// The name before Xcode 27.3.
    static let earlier = "screen-record"
    /// The local help read; it contacts no device.
    static let helpArguments = ["devicectl", "device", "capture", "--help"]

    /// Reads the name once per process; only a success is kept.
    typealias Lookup = @Sendable () throws -> String

    private static let cache = Mutex<String?>(nil)

    static let live: Lookup = {
        if let known = cache.withLock({ $0 }) { return known }
        let help = try ToolRunner().run(helpArguments, timeout: 30)
        let name = try choose(help: String(decoding: help, as: UTF8.self))
        cache.withLock { $0 = name }
        return name
    }

    /// The names in the help's SUBCOMMANDS list: each entry's first word,
    /// on lines indented less than a wrapped description, up to the blank
    /// line that ends the list.
    static func listed(help: String) -> [String] {
        var names: [String] = []
        var inList = false
        for line in help.split(separator: "\n", omittingEmptySubsequences: false) {
            if !inList {
                inList = line.trimmingCharacters(in: .whitespaces) == "SUBCOMMANDS:"
                continue
            }
            if line.trimmingCharacters(in: .whitespaces).isEmpty { break }
            let indent = line.prefix(while: { $0 == " " }).count
            guard indent < 4, let word = line.split(separator: " ").first else { continue }
            names.append(String(word))
        }
        return names
    }

    static func choose(help: String) throws -> String {
        let names = listed(help: help)
        if names.contains(current) { return current }
        if names.contains(earlier) { return earlier }
        throw CommandFailure.unsupported("The selected Xcode's devicectl lists neither \(current) nor \(earlier) under 'devicectl device capture', so record's devicectl backend cannot run with it; use --backend coredevice. Nothing was sent to the device.")
    }
}

struct RecordingCommand: Sendable, Equatable {
    let physical: Bool
    let device: String
    let destination: URL
    let seconds: Double
    let codec: String
    let native: Bool
    /// The requested simulator display (`--display`), checked by `SimulatorDisplays.validated`.
    var display: String? = nil
    /// The simulator display chosen at run time; nil keeps the plain recordVideo.
    var selection: SimulatorDisplaySelection? = nil
    /// `--audio`: the device's sound in the movie, with the in-process
    /// backend only (docs/guides/recording.md#sound).
    private(set) var audio = false
    /// The devicectl backend's recorder name, read by `ScreenRecordingSubcommand`
    /// from the selected devicectl before the command is planned.
    var screenRecordingSubcommand: String? = nil

    /// `--audio` is the in-process physical backend's.
    func withAudio(_ requested: Bool) throws -> RecordingCommand {
        guard requested else { return self }
        guard physical, native else {
            throw CommandFailure.usage("--audio records a physical device's sound and needs --backend coredevice.")
        }
        var copy = self
        copy.audio = true
        return copy
    }

    /// Recorded without `<seconds>`: it runs until SIGINT or SIGTERM, which
    /// end it as its normal stop, or until `openLimitSeconds`. `seconds` is
    /// then that limit.
    let openEnded: Bool

    /// Where an open-ended recording ends by itself when nobody stops it: the
    /// fixed form's maximum, which the in-process encoder also takes.
    static let openLimitSeconds: Double = 300

    /// Why an open-ended recording stopped, in its receipt.
    enum StopCause: String, Sendable {
        case interrupted, limit
    }

    static let usageText = "Usage: record <output.mp4> [<seconds: 1...300>] [h264|hevc] [--backend devicectl|coredevice] (--device <UDID> | --simulator <UUID>). Without seconds it records until SIGINT or SIGTERM, or for at most \(Int(openLimitSeconds)) s."

    /// `backend` is devicectl (the default) or coredevice, physical only.
    /// Without `seconds` the recording is open-ended; a codec given in its
    /// place (`record out.mp4 hevc`) is taken as the codec.
    init(physical: Bool, device: String, output: String, seconds: String?, codec: String?, backend: String?) throws {
        if let backend {
            guard ["devicectl", "coredevice"].contains(backend), physical else {
                throw CommandFailure.usage("--backend <devicectl|coredevice> requires a physical recording command.")
            }
        }
        var seconds = seconds
        var codec = codec
        if codec == nil, let word = seconds, ["h264", "hevc"].contains(word) { codec = word; seconds = nil }
        let duration: Double
        if let seconds {
            guard let value = Double(seconds), value.isFinite, (1...300).contains(value) else {
                throw CommandFailure.usage(Self.usageText)
            }
            duration = value
        } else {
            duration = Self.openLimitSeconds
        }
        guard !device.isEmpty, !device.hasPrefix("-"),
              !output.hasPrefix("-"), output.lowercased().hasSuffix(".mp4"),
              ["h264", "hevc"].contains(codec ?? "h264") else {
            throw CommandFailure.usage(Self.usageText)
        }
        guard physical || UUID(uuidString: device) != nil else {
            throw CommandFailure.usage("Simulator recording requires an explicit simulator UUID.")
        }
        // devicectl's recorder takes a fixed --duration and has no stop of
        // its own, so the open form is the simulator's and the in-process route's.
        guard seconds != nil || !physical || backend == "coredevice" else {
            throw CommandFailure.usage("record without seconds needs a simulator or --backend coredevice on a device: devicectl's recorder takes a fixed duration.")
        }
        self.init(physical: physical, device: device, destination: URL(fileURLWithPath: output), seconds: duration,
                  codec: codec ?? "h264", native: backend == "coredevice", openEnded: seconds == nil)
    }

    init(physical: Bool, device: String, destination: URL, seconds: Double, codec: String, native: Bool, openEnded: Bool = false) {
        self.physical = physical; self.device = device; self.destination = destination
        self.seconds = seconds; self.codec = codec; self.native = native; self.openEnded = openEnded
    }

    func command(staging: URL) throws -> DeviceCommand {
        guard !native else { throw CommandFailure(.internal, "Native recording runs in process through Apple media frameworks.", inputSent: .none) }
        if physical {
            guard let subcommand = screenRecordingSubcommand else {
                throw CommandFailure(.internal, "The devicectl recorder's name was not read before planning.", inputSent: .none)
            }
            return DeviceCommand(arguments: ["devicectl", "device", "capture", subcommand, "--device", device,
                "--destination", staging.path, "--duration", String(seconds), "--codec", codec,
                "--timeout", String(Int(ceil(seconds)) + 60), "--json-output", "-"], jsonOutput: true)
        }
        return DeviceCommand(arguments: SimulatorDisplays.arguments(["simctl", "io", device, "recordVideo", "--codec=\(codec)", staging.path],
                                                                    selection: selection), jsonOutput: false)
    }

    func execute(directory: URL, runner: ToolRunner, isolation: isolated (any Actor)? = #isolation) async throws -> Data {
        let parent = destination.deletingLastPathComponent()
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: parent.path, isDirectory: &isDirectory), isDirectory.boolValue else {
            throw CommandFailure.usage("Recording destination's parent directory must exist.")
        }
        guard !FileManager.default.fileExists(atPath: destination.path) else {
            throw CommandFailure.usage("Recording destination already exists; choose a new .mp4 path.")
        }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let staging = directory.appendingPathComponent("capture.mp4")
        do {
            var nativeReceipt: NativeRecordingReceipt?
            /// Set for an open-ended recording: what ended it.
            var stopCause: StopCause?
            if native {
                nativeReceipt = try await NativeRecording.execute(self, staging: staging, runner: runner)
                if openEnded {
                    // The interrupt is the open form's own stop: the movie is
                    // the recording, not a partial one. A failure stays partial.
                    if nativeReceipt?.interrupted == true {
                        stopCause = .interrupted
                        nativeReceipt?.partial = nil
                    } else if nativeReceipt?.partial == nil {
                        stopCause = .limit
                    }
                } else if let kept = nativeReceipt, kept.interrupted {
                    // An interrupted recording keeps its movie, as `frames`
                    // keeps its frames; the command still ends as interrupted
                    // (exit 130/143) and says where the movie is on stderr.
                    // The checks run in a task of their own: this one is cancelled.
                    let destination = destination
                    let video = try await Task { try await VideoArtifact.inspect(staging) }.value
                    try FileManager.default.moveItem(at: staging, to: destination)
                    FileHandle.standardError.write(Data(
                        "Recording interrupted: \(String(format: "%.1f", video.duration)) s movie of \(kept.frames) source pictures kept at \(destination.path) (partial).\n".utf8))
                    throw CancellationError()
                }
            } else if physical {
                let plan = try command(staging: staging)
                let response = try runner.run(plan.arguments)
                _ = try JSONSerialization.jsonObject(with: response)
            } else {
                let plan = try command(staging: staging)
                let stop = try runner.recordSimulator(plan.arguments, timing: .init(seconds: seconds))
                if stop == .interrupted, !openEnded {
                    // A fixed recording stopped early keeps its movie, as the
                    // in-process route does, and still ends as interrupted.
                    let destination = destination
                    let video = try await Task { try await VideoArtifact.inspect(staging) }.value
                    try FileManager.default.moveItem(at: staging, to: destination)
                    FileHandle.standardError.write(Data(
                        "Recording interrupted: \(String(format: "%.1f", video.duration)) s movie kept at \(destination.path) (partial).\n".utf8))
                    throw CancellationError()
                }
                if openEnded { stopCause = stop == .interrupted ? .interrupted : .limit }
            }
            // After the interrupt that ends an open recording this task is
            // cancelled; the checks run in a task of their own.
            let video = try await Task { try await VideoArtifact.inspect(staging) }.value
            if stopCause != .interrupted { try Task.checkCancellation() }
            // moveItem refuses an existing destination, including one created while recording.
            try FileManager.default.moveItem(at: staging, to: destination)
            var result: [String: Any] = ["status": "recorded", "backend": native ? "coredevice-videotoolbox" : (physical ? "devicectl" : "simctl"),
                "path": destination.path, "requestedCodec": codec,
                "artifact": video.json]
            if openEnded {
                result["openEnded"] = true
                result["limitSeconds"] = seconds
                if let stopCause { result["stopCause"] = stopCause.rawValue }
            } else {
                result["requestedSeconds"] = seconds
            }
            if let selection, selection.argument != nil {
                result["display"] = ["id": selection.display.id, "name": selection.display.name, "primary": selection.display.primary]
            }
            if let nativeReceipt {
                result["sourceFrames"] = nativeReceipt.frames
                result["timeline"] = "host-pixel-delivery"
                result["pictureTurn"] = nativeReceipt.pictureTurn
                AssumedDisplay.annotateStream(&result, assumed: nativeReceipt.displayAssumed)
                result["audio"] = nativeReceipt.audio != nil
                if let sound = nativeReceipt.audio {
                    result["audioTrack"] = ["received": "AAC-ELD", "written": "AAC", "sampleRate": Int(NativeAudioDecoder.sampleRate),
                        "channels": NativeAudioDecoder.channels, "packets": sound.packets, "packetsLost": sound.lost,
                        "packetsRefused": sound.refused, "secondsWritten": sound.seconds,
                        "receiverReportsSent": sound.receiverReportsSent, "restarts": sound.restarts] as [String: Any]
                    if let note = sound.reportsNote { (result["audioTrack"] as? [String: Any]).map { var track = $0; track["reportsNote"] = note; result["audioTrack"] = track } }
                }
                if let recovery = nativeReceipt.recovery { result["recovery"] = recovery.json }
                if let partial = nativeReceipt.partial {
                    // What was captured before a failure, kept; the command exits 1.
                    result["status"] = "partial"
                    result["stopReason"] = partial
                    if let cause = nativeReceipt.stopCause { result["stopCause"] = cause }
                }
                result["rtcp"] = ["receiverReportsSent": nativeReceipt.receiverReportsSent,
                    "senderReportsObserved": nativeReceipt.senderReportsObserved,
                    "negotiatedFeedback": nativeReceipt.negotiatedFeedback] as [String: Any]
                result["cleanup"] = ["ownedStopAcknowledged": nativeReceipt.media.stopAcknowledged,
                    "ownedStreamAbsent": nativeReceipt.media.ownedStreamAbsent,
                    "deviceStopConfirmed": nativeReceipt.media.stopAcknowledged && nativeReceipt.media.ownedStreamAbsent,
                    "videoToolboxInvalidationReturned": true, "tunnelAssertionRelease": nativeReceipt.assertionRelease] as [String: Any]
                result["warnings"] = ["Video input is HEVC, or H.264 from an Apple Watch. Synchronous Apple media calls have no independent hard deadline. RTCP send counts are local sends, not remote acknowledgements."]
            }
            return try JSONSerialization.data(withJSONObject: result, options: [.prettyPrinted, .sortedKeys])
        } catch {
            if error is CancellationError || Task.isCancelled {
                FileHandle.standardError.write(Data("Recording cancelled. Investigation artifacts: \(directory.path)\n".utf8))
                throw CancellationError()
            }
            // A recording sends no input, so nothing was sent whatever failed.
            throw CommandFailure("Recording failed: \(CommandFailure.sentence("\(error)")) Investigation artifacts: \(directory.path)", wrapping: error).noInputSent()
        }
    }
}

struct VideoArtifact: Sendable {
    let duration: Double
    let width: Int
    let height: Int
    let codec: String

    /// The receipt's `artifact`: the movie's duration as a decimal of whole
    /// milliseconds (`ReceiptSeconds`), since a movie's `Double` duration
    /// printed as `6.2450000000000001` on the iPhone 13 mini (2026-11-30).
    var json: [String: Any] {
        ["durationSeconds": ReceiptSeconds.value(duration), "width": width, "height": height, "codec": codec, "frameDecoded": true]
    }

    static func inspect(_ url: URL) async throws -> Self {
        let asset = AVURLAsset(url: url)
        let duration = try await asset.load(.duration).seconds
        guard duration.isFinite, duration > 0 else { throw CommandFailure(.toolFailed, "Recording has no finite positive duration.", inputSent: .none) }
        let generator = AVAssetImageGenerator(asset: asset)
        let frame = try await generator.image(at: .zero)
        guard frame.image.width > 0, frame.image.height > 0 else { throw CommandFailure(.toolFailed, "Recording has no decodable video frame.", inputSent: .none) }
        guard let track = try await asset.loadTracks(withMediaType: .video).first,
              let format = try await track.load(.formatDescriptions).first else {
            throw CommandFailure(.toolFailed, "Recording has no video format description.", inputSent: .none)
        }
        let subtype = CMFormatDescriptionGetMediaSubType(format)
        let codec = String(decoding: [24, 16, 8, 0].map { UInt8(truncatingIfNeeded: subtype >> $0) }, as: UTF8.self)
        return Self(duration: duration, width: frame.image.width, height: frame.image.height, codec: codec)
    }
}
