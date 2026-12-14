import Foundation

/// The display a physical Apple TV is taken to have when it does not report
/// one. An Apple TV on a tvOS older than 27 answers `devicectl device info
/// displays` with CoreDevice error 1001 for the capability
/// `com.apple.coredevice.feature.getdisplayinfo` ("Get Display
/// Information"), which its capability list lacks. An Apple TV's tree uses
/// the display only to take the television as 1920 points wide and as an
/// external display with no backlight state (`AccessibilityDisplay`), so
/// for an Apple TV, and for that refusal only, the read answers one such
/// display instead of failing. Any other failure, and the same refusal from
/// any other kind of device, fails as before.
///
/// `record` and `frames` use it too (`stream`): the media stream is started
/// for a display by its identifier (`ADCStartVideoSession`,
/// `VideoStreamForDisplayID`), which the assumed display gives as 1, the
/// identifier an Apple TV that does report its display gives. Their receipts
/// say so with a second note (`streamNote`).
enum AssumedDisplay {
    /// The receipt field and its value for a command that used the
    /// assumed display.
    static let field = "displayInformation"
    static let value = "assumed"
    static let noteField = "displayInformationNote"
    static let note = "The device does not report display information; an Apple TV's display is taken as 1920 x 1080 points."
    static let streamNoteField = "displayIdentifierNote"
    static let streamNote = "The video stream was requested for display identifier 1, assumed because the device does not report its displays."

    /// The capability CoreDevice names when it refuses the display read.
    static let capability = "com.apple.coredevice.feature.getdisplayinfo"
    static let capabilityName = "Get Display Information"

    /// A key the reply carries so that a kept copy (a batch's) is still
    /// told from the device's own; the display parsers ignore it.
    private static let marker = "manzaneroAssumedDisplay"

    /// Whether `error` is CoreDevice's refusal of the display read for want
    /// of the capability: error 1001 naming the capability's identifier or
    /// name, not the English sentence around them.
    static func isCapabilityRefusal(_ error: any Error) -> Bool {
        let text = String(describing: error)
        return text.contains("com.apple.dt.CoreDeviceError error 1001")
            && (text.contains(capability) || text.contains(capabilityName))
    }

    /// The reply of an Apple TV's own display read, in the shape devicectl
    /// gives it: one primary external display, 1920 x 1080 at scale 1,
    /// upright, display ID 1, with no backlight state of its own.
    static func reply(uuid: String) -> Data {
        let display: [String: Any] = ["primary": true, "type": ["external": [String: Any]()],
            "bounds": [[0, 0], [1920, 1080]], "currentOrientation": "rot0", "nativeOrientation": "rot0",
            "displayId": 1, "name": "TVOut", "pointScale": 1]
        let root: [String: Any] = ["info": ["outcome": "success"],
                                   "result": ["deviceIdentifier": uuid, "displays": [display], marker: true]]
        // A fixed dictionary of plain values always serializes.
        return (try? JSONSerialization.data(withJSONObject: root, options: [.sortedKeys])) ?? Data()
    }

    /// Whether a display reply is this assumption rather than the device's.
    static func isAssumed(_ data: Data) -> Bool {
        guard data.count <= 1_048_576, let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return false }
        return (root["result"] as? [String: Any])?[marker] as? Bool == true
    }

    /// One display read for a physical device: `read`'s reply, or the
    /// assumed display when `read` fails with the capability refusal and
    /// `details` say the device is an Apple TV.
    static func displays(details: Data?, uuid: String, read: () throws -> Data) throws -> Data {
        do {
            return try read()
        } catch where isCapabilityRefusal(error) {
            guard let details, AppleTVRemote.deviceType(details) == "appleTV" else { throw error }
            return reply(uuid: uuid)
        }
    }

    /// The display a physical device's media stream is started for: the one
    /// `read` reports, or for an Apple TV that refuses the read for want of
    /// the capability the assumed display (identifier 1), with `assumed` set.
    static func stream(details: Data, uuid: String, read: () throws -> Data) throws
        -> (display: DirectTouchDisplay, assumed: Bool)
    {
        let data = try displays(details: details, uuid: uuid, read: read)
        return (try DirectTouchDisplay(data, capture: true), isAssumed(data))
    }

    /// Adds the field and both notes to a stream command's receipt (`record`,
    /// `frames`) when its display was assumed.
    static func annotateStream(_ receipt: inout [String: Any], assumed: Bool) {
        guard assumed else { return }
        receipt[field] = value
        receipt[noteField] = note
        receipt[streamNoteField] = streamNote
    }

    /// The device UUID a display plan names (`--device <UUID>`).
    static func device(of plan: DeviceCommand) -> String {
        guard let index = plan.arguments.firstIndex(of: "--device"), plan.arguments.indices.contains(index + 1) else { return "" }
        return plan.arguments[index + 1]
    }

    /// A physical command's display read (`plan`, a `devicectl device info
    /// displays` request): the one a batch kept, else `run`'s reply or the
    /// assumed display (`displays`), kept for the rest of a batch. `use`
    /// learns whether the reply is the assumed one.
    static func read(_ plan: DeviceCommand, details: Data?, reads: BatchReads?, use: Use, run: () throws -> Data) throws -> Data {
        let data: Data
        if let kept = reads?.displays(plan) {
            data = kept
        } else {
            data = try displays(details: details, uuid: device(of: plan), read: run)
            reads?.keep(displays: data, for: plan)
        }
        use.note(data)
        return data
    }

    /// Adds the field and note to a JSON object receipt; anything else is
    /// returned unchanged.
    static func annotate(_ receipt: Data) -> Data {
        guard var root = (try? JSONSerialization.jsonObject(with: receipt)) as? [String: Any] else { return receipt }
        root[field] = value
        root[noteField] = note
        return (try? ReceiptSeconds.data(root)) ?? receipt
    }

    /// Whether a command used the assumed display, set by its display reads.
    final class Use: @unchecked Sendable {
        private let lock = NSLock()
        private var used = false
        func note(_ data: Data) { if isAssumed(data) { lock.withLock { used = true } } }
        var assumed: Bool { lock.withLock { used } }

        func annotate(_ output: CommandOutput) -> CommandOutput {
            guard assumed else { return output }
            return CommandOutput(data: AssumedDisplay.annotate(output.data), exitCode: output.exitCode, note: output.note,
                                 receiptOnStandardError: output.receiptOnStandardError)
        }
    }
}
