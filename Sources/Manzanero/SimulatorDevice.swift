import AppleDeviceBridge
import Foundation

/// One simulator as CoreSimulator reports it: state and portrait main-screen
/// geometry. Reading it sends nothing to the simulator.
struct SimulatorDeviceInfo: Sendable, Equatable {
    let uuid: String
    var name = ""
    let state: String
    let widthPoints: Double
    let heightPoints: Double
    let scale: Double
    /// CoreSimulator's product family ("iPhone", "iPad", "Apple TV", "Apple Watch"); empty when unknown.
    var family = ""

    var booted: Bool { state == "Booted" }
    var isAppleTV: Bool { family == "Apple TV" }
    var isAppleWatch: Bool { family == "Apple Watch" }

    /// The native (portrait) screen. Commands that read the display
    /// information replace it with `SimulatorDisplay.screenJSON`.
    var screenJSON: [String: Any] {
        ["widthPoints": widthPoints, "heightPoints": heightPoints, "scale": scale, "orientation": SimulatorDevice.orientation]
    }
}

/// One simulator as `simctl list devices available --json` lists it: what a
/// name given to `--simulator` is resolved against, and what
/// `devices --simulators --booted --name` filters. Reading it sends nothing to
/// any simulator.
struct SimulatorListing: Sendable, Equatable {
    let name: String
    let udid: String
    let state: String
    /// The runtime, readable: `iOS 27.2` for `com.apple.CoreSimulator.SimRuntime.iOS-27-2`.
    let runtime: String

    var booted: Bool { state == "Booted" }

    static let arguments = ["simctl", "list", "devices", "available", "--json"]

    /// Every simulator in simctl's JSON, in runtime order and then as listed.
    static func parse(_ data: Data) throws -> [SimulatorListing] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let devices = root["devices"] as? [String: Any] else {
            throw CommandFailure(.toolFailed, "simctl list devices did not return its JSON device list; nothing was sent.", inputSent: .none)
        }
        return devices.keys.sorted().flatMap { runtime in
            (devices[runtime] as? [[String: Any]] ?? []).compactMap { entry -> SimulatorListing? in
                guard let name = entry["name"] as? String, let udid = entry["udid"] as? String else { return nil }
                return SimulatorListing(name: name, udid: udid, state: entry["state"] as? String ?? "", runtime: runtimeName(runtime))
            }
        }
    }

    /// `iOS 27.2` for `com.apple.CoreSimulator.SimRuntime.iOS-27-2`; an
    /// identifier of another shape is returned as it is.
    static func runtimeName(_ identifier: String) -> String {
        let prefix = "com.apple.CoreSimulator.SimRuntime."
        guard identifier.hasPrefix(prefix) else { return identifier }
        let parts = identifier.dropFirst(prefix.count).split(separator: "-")
        guard let platform = parts.first, parts.count > 1 else { return String(identifier.dropFirst(prefix.count)) }
        return "\(platform) \(parts.dropFirst().joined(separator: "."))"
    }

    static func live() throws -> [SimulatorListing] {
        try parse(ToolRunner().run(arguments, timeout: 30))
    }

    /// The major version of a readable runtime (`26` for `iOS 26.5`); nil
    /// for any other shape, which is never guessed at.
    static func majorVersion(_ runtime: String) -> Int? {
        let words = runtime.split(separator: " ")
        guard words.count == 2, let major = words[1].split(separator: ".").first, let value = Int(major) else { return nil }
        return value
    }

    /// The readable runtime simctl's list names for one simulator, from the
    /// listing simulator names are resolved against; nil when the list does
    /// not have it.
    static func runtime(of uuid: String) throws -> String? {
        guard let wanted = UUID(uuidString: uuid) else { return nil }
        return try SimulatorTarget.listing().first { UUID(uuidString: $0.udid) == wanted }?.runtime
    }
}

/// `devices --simulators --booted --name <name>`: which simulators the list
/// keeps. Without either it keeps simctl's JSON exactly as printed.
struct SimulatorFilter: Sendable, Equatable {
    var booted = false
    /// Exact, as a target's name is compared: not a search.
    var name: String?

    var isEmpty: Bool { !booted && name == nil }

    func accepts(name entryName: String?, state: String?) -> Bool {
        (!booted || state == "Booted") && (name == nil || entryName == name)
    }

    /// simctl's `{"devices": {runtime: [simulator]}}`, keeping only the
    /// simulators the filter accepts and the runtimes that still list one;
    /// nothing kept is `{"devices": {}}`. Unfiltered, the data unchanged.
    func apply(_ data: Data) throws -> Data {
        guard !isEmpty else { return data }
        guard var root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let devices = root["devices"] as? [String: Any] else {
            throw CommandFailure(.toolFailed, "simctl list devices did not return its JSON device list.", inputSent: .none)
        }
        var kept: [String: Any] = [:]
        for (runtime, value) in devices {
            let entries = (value as? [[String: Any]] ?? []).filter { accepts(name: $0["name"] as? String, state: $0["state"] as? String) }
            if !entries.isEmpty { kept[runtime] = entries }
        }
        root["devices"] = kept
        return try JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys])
    }
}

/// What `--simulator` (and `MANZANERO_SIMULATOR`, and an MCP tool's simulator
/// device) names: a UUID, taken as it is, or a simulator's exact name,
/// resolved here to the one available simulator that has it. The resolution
/// never guesses: a name that several simulators share (the same name under
/// two runtimes is common) and a name that none has are refused, and the
/// comparison is exact, case and spaces included. It runs once, where the
/// command line is parsed, so every request, the lease, the quarantine mark,
/// a batch's steps and a handoff see the UUID.
enum SimulatorTarget {
    /// The listing names are resolved against; tests replace it.
    @TaskLocal static var listing: @Sendable () throws -> [SimulatorListing] = { try SimulatorListing.live() }
    /// Set while a `--dry-run` is parsed: a name is then not looked up, and
    /// the request is built for `placeholder`, which the plan shows as the name.
    @TaskLocal static var planning = false

    /// Stands for a name in a dry run's request; never a real simulator's UUID.
    static let placeholder = "00000000-0000-0000-0000-00000000A3E5"

    static let resolution = "A name is resolved when the command runs: exactly one available simulator must have this exact name (see devices --simulators); none, or several (the same name under two runtimes), is refused and nothing is sent. Not looked up by this dry run."

    /// Whether a `--simulator` value is a name rather than a UUID.
    static func isName(_ value: String) -> Bool {
        UUID(uuidString: value) == nil && !value.isEmpty && !value.hasPrefix("-")
    }

    /// The identifier a simulator target carries: the value itself when it
    /// is a UUID (or not a usable name, which later validation refuses),
    /// the placeholder in a dry run, else the resolved UUID.
    static func identifier(_ value: String) throws -> String {
        guard isName(value) else { return value }
        if planning { return placeholder }
        return try resolve(value, in: listing())
    }

    static func resolve(_ name: String, in simulators: [SimulatorListing]) throws -> String {
        let matches = simulators.filter { $0.name == name }
        switch matches.count {
        case 1:
            return matches[0].udid
        case 0:
            throw CommandFailure(.targetUnresolved, "No available simulator is named \"\(name)\" (names are compared exactly, case and spaces included). See devices --simulators, or give the simulator's UUID; nothing was sent.", inputSent: .none, retry: .no)
        default:
            let list = matches.map { "\($0.name) (\($0.runtime), \($0.state), \($0.udid))" }.joined(separator: "; ")
            throw CommandFailure(.targetUnresolved, "\(matches.count) available simulators are named \"\(name)\": \(list). Give the UUID of the one meant; nothing was sent.", inputSent: .none, retry: .no)
        }
    }
}

/// Simulator lookup through CoreSimulator in process. Below the parser a
/// simulator is addressed by its UUID only: CoreSimulator's device set is
/// keyed by UUID, and the parser resolves a name to one (`SimulatorTarget`).
enum SimulatorDevice {
    /// Buttons, keys and typing do not depend on orientation and do not read it.
    static let orientation = "not-read"

    static func requireUUID(_ device: String, operation: String) throws -> String {
        guard let uuid = UUID(uuidString: device) else {
            throw CommandFailure.usage("Simulator \(operation) requires the simulator's UUID or exact name (see devices --simulators); 'booted' is not accepted.")
        }
        return uuid.uuidString
    }

    /// `DEVELOPER_DIR` when set, else the active developer directory.
    static func developerDirectory(environment: [String: String] = ProcessInfo.processInfo.environment,
                                   run: ([String], String) throws -> Data = { try ToolRunner().run($0, executable: $1, timeout: 10) }) throws -> String {
        if let value = environment["DEVELOPER_DIR"], !value.isEmpty { return value }
        let output = try run(["-p"], "/usr/bin/xcode-select")
        let path = String(decoding: output, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        guard path.hasPrefix("/") else {
            throw CommandFailure(.hostRequirement, "Cannot determine the active Xcode developer directory; nothing was sent to the simulator.", inputSent: .none)
        }
        return path
    }

    /// Reads one simulator's state and geometry; any state is returned.
    static func lookup(_ uuid: String) throws -> SimulatorDeviceInfo {
        let developer = try developerDirectory()
        var info = ADCSimulatorInfo()
        var owner: UnsafeMutableRawPointer?
        var error = [CChar](repeating: 0, count: 1024)
        let status = ADCOpenSimulatorDevice(developer, uuid, &info, &owner, &error, error.count)
        defer { ADCCloseSimulatorDevice(owner) }
        let message = String(decoding: error.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
        if status == ADCSimulatorNotFound {
            throw CommandFailure(.targetUnresolved, "\(message) Use the UUID from devices --simulators; nothing was sent.", inputSent: .none)
        }
        guard status == 0 else { throw CommandFailure(.hostRequirement, message, inputSent: .none) }
        return info.swift(uuid: uuid)
    }

    /// The lookup every simulator operation runs first: an unbooted simulator
    /// is refused before any connection, and is never booted implicitly.
    static func requireBooted(_ uuid: String, operation: String,
                              lookup: (String) throws -> SimulatorDeviceInfo = lookup) throws -> SimulatorDeviceInfo {
        let info = try lookup(uuid)
        guard info.booted else {
            throw CommandFailure(.deviceNotReady, "Simulator \(uuid) is \(info.state.isEmpty ? "not booted" : info.state), not Booted; \(operation) needs a booted simulator. Boot it first (manzanero boot --simulator \(uuid)); nothing was sent.", inputSent: .none)
        }
        return info
    }
}

/// The simulator's primary display as its dtdeviceinfod reports it, in the
/// devicectl JSON shape: orientation, awake state and the unique identifier
/// that names its Universal HID touchscreen. Reading it sends no input.
///
/// Measured on iPhone and iPad simulators (docs/guides/simulator-input.md): the
/// digitizer and Universal HID take portrait-native coordinates, as on a
/// phone, while accessibility frames and the app's touches are in the current
/// interface. So touch maps current-interface coordinates with the physical
/// `DirectTouchDisplay.portrait`, and accessibility uses the interface size.
struct SimulatorDisplay: Equatable {
    /// Clockwise rotation of the interface from the native orientation, as
    /// the physical parser computes it: (native + current) mod 360.
    let rotation: Int
    /// The unique identifier of the display the interface is on; it names
    /// that display's Universal HID touchscreen. Nil when the answer has
    /// none, which is accepted only on a runtime older than 27 (simctl's
    /// list names it): an iOS 26.5 simulator's dtdeviceinfod (Xcode 27.3)
    /// gives no `uniqueId`, which trees, hit tests and Indigo touch do not
    /// need; a Universal HID touch asks `touchscreen()` for the name.
    let displayUUID: String?
    let backlight: String
    /// The interface display, when it is not the primary one: an unfolded
    /// iPhone Duo keeps the primary flag on its outer display (LCD) while the
    /// interface is on the inner one (LCD-1). Nil means the primary display,
    /// whose geometry comes from CoreSimulator as before.
    let secondary: Secondary?
    private let data: Data

    struct Secondary: Equatable {
        let id: Int
        let name: String
        let deviceName: String
        /// Native (unrotated) size in points.
        let widthPoints: Double
        let heightPoints: Double
        let scale: Double
    }

    /// Whether the interface is on the display marked primary.
    var isPrimary: Bool { secondary == nil }

    /// The sentence a primary display without a usable answer is refused with.
    static let noPrimary = "The simulator's display information has no single primary display with a known orientation and identifier; nothing was sent."

    /// `runtime` gives the simulator's readable runtime (`iOS 26.5`) as
    /// simctl's list names it; it is asked only when the display has no
    /// `uniqueId`, which is accepted on a runtime older than 27 and refused
    /// on 27 or later, or when the runtime is unknown (the default: a
    /// display without an identifier is then refused).
    init(_ data: Data, runtime: () throws -> String? = { nil }) throws {
        let rotations = ["rot0": 0, "rot90": 90, "rot180": 180, "rot270": 270]
        guard data.count <= 1_048_576, let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              (root["info"] as? [String: Any])?["outcome"] as? String == "success",
              let displays = (root["result"] as? [String: Any])?["displays"] as? [[String: Any]] else {
            throw CommandFailure(.transportFailed, "Cannot read the simulator's display information; nothing was sent.", inputSent: .none)
        }
        let primaries = displays.filter { ($0["primary"] as? Bool) == true }
        guard primaries.count == 1, let primary = primaries.first else {
            throw CommandFailure(.transportFailed, Self.noPrimary, inputSent: .none)
        }
        // Another display only when the primary one is not awake and exactly
        // one other integrated display with a framebuffer is: an unfolded
        // Duo's LCD-1. A display without a framebuffer (Resizable) never is.
        func framebuffer(_ display: [String: Any]) -> Bool {
            let size = (display["nativeSize"] as? [Any])?.compactMap { ($0 as? NSNumber)?.doubleValue } ?? []
            return size.count == 2 && size.allSatisfy { $0.isFinite && $0 > 0 }
        }
        let others = primary["backlightState"] as? String == "activeOn" ? [] : displays.filter {
            ($0["primary"] as? Bool) != true && ($0["type"] as? [String: Any])?["integrated"] != nil
                && $0["backlightState"] as? String == "activeOn" && framebuffer($0)
        }
        let active = others.count == 1 ? others[0] : nil
        let chosen = active ?? primary
        guard let native = rotations[chosen["nativeOrientation"] as? String ?? ""],
              let current = rotations[chosen["currentOrientation"] as? String ?? ""] else {
            throw CommandFailure(.transportFailed, "The simulator's display information has no single \(active == nil ? "primary" : "active") display with a known orientation; nothing was sent.", inputSent: .none)
        }
        // An identifier that is there must be one. A missing one is accepted
        // only on a runtime older than 27 (left for `touchscreen()` to
        // refuse); on 27 or later, or a runtime not known, it is refused.
        let identifier: UUID?
        if let unique = chosen["uniqueId"] {
            guard let text = unique as? String, let parsed = UUID(uuidString: text) else {
                throw CommandFailure(.transportFailed, "The simulator's display information names its \(active == nil ? "primary" : "active") display with an identifier that is not a UUID; nothing was sent.", inputSent: .none)
            }
            identifier = parsed
        } else {
            guard let named = try runtime() else {
                throw CommandFailure(.transportFailed, "The simulator's display information names no identifier for its display, and simctl's list of simulators names no runtime for this one, so it is not taken for one older than iOS 27 (whose display information gives none); nothing was sent.", inputSent: .none)
            }
            guard let major = SimulatorListing.majorVersion(named), major < 27 else {
                throw CommandFailure(.transportFailed, Self.noPrimary, inputSent: .none)
            }
            identifier = nil
        }
        if let active {
            func number(_ value: Any?) -> Double? { (value as? NSNumber).map(\.doubleValue).flatMap { $0.isFinite && $0 > 0 ? $0 : nil } }
            let size = (active["nativeSize"] as? [Any])?.compactMap(number) ?? []
            guard let id = (active["displayId"] as? NSNumber)?.intValue, size.count == 2,
                  let scale = number(active["pointScale"]), (0.1...10).contains(scale) else {
                throw CommandFailure(.transportFailed, "The simulator's active display has no valid ID or size; nothing was sent.", inputSent: .none)
            }
            secondary = Secondary(id: id, name: active["name"] as? String ?? "", deviceName: active["deviceName"] as? String ?? "",
                                  widthPoints: size[0] / scale, heightPoints: size[1] / scale, scale: scale)
        } else {
            secondary = nil
        }
        rotation = (native + current) % 360
        displayUUID = identifier?.uuidString
        // Without an identifier (a runtime older than 27), the unnamed
        // touchscreen is the primary display's only when that display is the
        // interface's and the only one with a framebuffer.
        soleUnnamedDisplay = identifier == nil && active == nil && displays.filter(framebuffer).count == 1 && framebuffer(primary)
        backlight = chosen["backlightState"] as? String ?? "unknown"
        self.data = data
    }

    /// Whether the display information gives no identifier, the interface is
    /// on the primary display, and that display is the only one with a
    /// framebuffer: an iOS 26 simulator's single screen.
    private let soleUnnamedDisplay: Bool

    /// The name of the interface display's Universal HID touchscreen, for a
    /// touch sent as reports to it (`gesture`, `multi-tap`, a `hold`, every
    /// touch on an unfolded iPhone Duo's inner display): the display's unique
    /// identifier, which the touchscreen's Product names. Where the display
    /// information gives none (accepted only on a runtime older than 27), an
    /// iOS 26.5 simulator's universalhidservice names its one touchscreen
    /// with the same missing identifier, `CoreDevice touchscreen(nil)`; that
    /// name (`ADCUnnamedTouchscreen`) is used only when the primary display
    /// is the interface's and the only one with a framebuffer, and the bridge
    /// still requires exactly one service of that name. Otherwise refused,
    /// with nothing sent.
    func touchscreen() throws -> String {
        if let displayUUID { return displayUUID }
        guard soleUnnamedDisplay else {
            throw CommandFailure.unsupported("The simulator's display information names no identifier for its display, and the display is not its only one with a framebuffer, so the touchscreen this touch is sent to cannot be chosen; nothing was sent.")
        }
        return ADCUnnamedTouchscreen
    }

    /// SpringBoard's lock state, read for touch only when the display
    /// information gives no awake state (`backlight == "unknown"`, as an iOS
    /// 26 simulator's does); nil when it was not read.
    private(set) var lockState: SimulatorLockState?

    /// Where touch's awake state comes from, for the receipt:
    /// `springboard-lockstate` when the lock state stood in for it.
    var awakeSource: String { lockState == nil ? "display-backlight" : SimulatorLockState.source }

    /// This display with SpringBoard's lock state read, only when the display
    /// information gives no awake state; otherwise unchanged, nothing read.
    func readingLockState(_ uuid: String, environment: SimulatorEnvironment) throws -> Self {
        guard backlight == "unknown" else { return self }
        var copy = self
        copy.lockState = try SimulatorLockState.read(uuid, environment: environment)
        return copy
    }

    /// The same display carrying a lock state read before (the second read
    /// around planning, which does not read it again).
    func carryingLockState(of other: Self) -> Self {
        var copy = self
        copy.lockState = backlight == "unknown" ? other.lockState : nil
        return copy
    }

    /// The physical touch display: requires an awake display and agreeing
    /// orientation metadata, exactly as for a phone. When the display
    /// information gives no awake state, an unlocked SpringBoard (read with
    /// `readingLockState`) is taken as awake: it locks before the backlight
    /// turns inactive on iOS 27.3, so it is at least as early as the source
    /// trusted there. Locked, unreadable or not read: refused, nothing sent.
    func touch() throws -> DirectTouchDisplay {
        if backlight == "unknown", isPrimary {
            switch lockState {
            case .unlocked?:
                return try DirectTouchDisplay(data, displayId: secondary?.id, unknownBacklightAwake: true)
            case .locked?:
                throw CommandFailure(.displayOff, SimulatorLockState.lockedSentence, inputSent: .none)
            case .unreadable(let reason)?:
                throw CommandFailure(.displayOff, "The simulator's display information gives no awake state for its display (an iOS 26 simulator's gives none, awake or not), and SpringBoard's lock state, which stands in for it, could not be read (\(reason)), so touch is refused; trees, keys, buttons, typing and the accessibility actions (press, set-value, fill, scroll, back) do not need it. No input sent.", inputSent: .none)
            case nil:
                break
            }
        }
        do {
            return try DirectTouchDisplay(data, displayId: secondary?.id)
        } catch let failure as CommandFailure where failure.code == .displayOff {
            if backlight == "unknown" {
                throw CommandFailure(.displayOff, "The simulator's display information gives no awake state for its display (an iOS 26 simulator's gives none, awake or not), so touch is refused there; trees, keys, buttons, typing and the accessibility actions (press, set-value, fill, scroll, back) do not need it. No input sent.", inputSent: .none)
            }
            throw CommandFailure(.displayOff, "The simulator's display is off or its state is unknown (locked with button lock?). Press button home and unlock it, then try again; no input sent.", inputSent: .none)
        }
    }

    /// Whether the interface is turned a quarter, so its width is the
    /// native height.
    var quarterTurned: Bool { rotation == 90 || rotation == 270 }

    /// The interface display's native (portrait) size in points and scale.
    func native(_ info: SimulatorDeviceInfo) -> (width: Double, height: Double, scale: Double) {
        secondary.map { ($0.widthPoints, $0.heightPoints, $0.scale) } ?? (info.widthPoints, info.heightPoints, info.scale)
    }

    /// The current interface for accessibility: logical points with origin at
    /// the interface's top left, as the tree's frames are.
    func accessibility(_ info: SimulatorDeviceInfo) -> AccessibilityDisplay {
        let native = native(info)
        return AccessibilityDisplay(bounds: .init(x: 0, y: 0, width: quarterTurned ? native.height : native.width,
                                                  height: quarterTurned ? native.width : native.height),
                                    displayId: 0, pointScale: native.scale, orientation: "rot\(rotation)",
                                    focusDriven: info.isAppleTV)
    }

    /// The `screen` object of simulator results. A non-primary interface
    /// display adds its screen ID and name; the primary one keeps the shape.
    func screenJSON(_ info: SimulatorDeviceInfo) -> [String: Any] {
        let interface = accessibility(info).bounds, native = native(info)
        var screen: [String: Any] = ["widthPoints": native.width, "heightPoints": native.height, "scale": native.scale,
                                     "orientation": "rot\(rotation)", "interfaceWidthPoints": interface.width, "interfaceHeightPoints": interface.height]
        if let secondary { screen["display"] = ["id": secondary.id, "name": secondary.name, "deviceName": secondary.deviceName, "primary": false] }
        return screen
    }

    static func read(_ uuid: String, environment: SimulatorEnvironment) throws -> Self {
        try Self(environment.displayInfo(uuid), runtime: { try environment.runtime(uuid) })
    }

    /// The display itself; the lock state read beside it is not compared
    /// (the second read around planning carries the first one's).
    static func == (a: Self, b: Self) -> Bool {
        a.rotation == b.rotation && a.displayUUID == b.displayUUID && a.backlight == b.backlight && a.secondary == b.secondary
    }
}

/// SpringBoard's lock state (`com.apple.springboard.lockstate`), read inside
/// the simulator with Apple's `notifyutil -g` through `simctl spawn`. It
/// stands in for the awake state only where the display information gives
/// none (an iOS 26 simulator's): 0, unlocked, is taken as awake; 1, locked,
/// refuses touch. Measured on 2026-12-14 (docs/verification/simulators.md):
/// on iOS 27.3 it turns 1 about 0.08 to 0.16 s before `backlightState` turns
/// inactive, and both lag the visible dimming by a fraction of a second.
enum SimulatorLockState: Equatable, Sendable {
    case unlocked
    case locked
    case unreadable(String)

    static let key = "com.apple.springboard.lockstate"
    static let source = "springboard-lockstate"

    /// The read, for the tool runner: `xcrun simctl spawn <UUID> notifyutil -g <key>`.
    static func arguments(_ uuid: String) -> [String] {
        ["simctl", "spawn", uuid, "notifyutil", "-g", key]
    }

    static let lockedSentence = "The simulator is locked or its display is off (SpringBoard's lock state reads locked, and stands in for the awake state its display information does not give, as on an iOS 26 simulator). Press button home twice, the first press wakes it to the Lock Screen and the second unlocks it, then try again; no input sent."

    static let plan = "When the display information gives no awake state (an iOS 26 simulator's), read SpringBoard's lock state once (xcrun simctl spawn <UUID> notifyutil -g \(key)): 0, unlocked, is taken as awake; 1, locked, or any other answer refuses the touch with nothing sent. Touches sent as Universal HID reports still need the display's identifier."

    /// `notifyutil -g` prints `<key> <value>`; only 0 and 1 are taken.
    static func parse(_ output: Data) -> Self {
        let words = String(decoding: output.prefix(256), as: UTF8.self).split(whereSeparator: \.isWhitespace)
        guard words.count == 2, words[0] == key else { return .unreadable("an answer of another shape") }
        switch words[1] {
        case "0": return .unlocked
        case "1": return .locked
        default: return .unreadable("the value \(words[1].prefix(20))")
        }
    }

    /// One read; a failed read is `unreadable`, a cancellation is thrown.
    static func read(_ uuid: String, environment: SimulatorEnvironment) throws -> Self {
        do {
            return parse(try environment.lockState(uuid))
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            return .unreadable("notifyutil failed")
        }
    }
}

extension DirectTouchDisplay {
    /// Only a rotation, for mapping points with `portrait` (simulator hit
    /// tests); the geometry fields are placeholders.
    init(rotation: Int) {
        id = 0; width = 1; height = 1; scale = 1; native = 0; self.rotation = rotation
    }
}

extension ADCSimulatorInfo {
    func swift(uuid: String) -> SimulatorDeviceInfo {
        var copy = self
        func text<T>(_ value: inout T) -> String {
            withUnsafeBytes(of: &value) { bytes in
                String(decoding: bytes.prefix { $0 != 0 }, as: UTF8.self)
            }
        }
        return SimulatorDeviceInfo(uuid: uuid, name: text(&copy.name), state: text(&copy.state),
                                   widthPoints: widthPoints, heightPoints: heightPoints, scale: scale, family: text(&copy.family))
    }
}
