import Foundation

/// `remote sleep` and `remote wake` on a physical Apple TV
/// (docs/guides/apple-tv.md#sleep-and-wake).
///
/// Sleep is Control Centre's Power Off. `button lock` opens Control Centre,
/// which the system UI process draws over whatever is in front, and Power
/// Off is an element of that process's accessibility tree with the
/// identifier `sleep`, in any language. The command presses that element by
/// accessibility: found, seen visible and activated in one session, so no
/// remote select is sent and nothing depends on where the focus is.
///
/// A device that takes no screenshots (a tvOS older than 27) differs in two
/// ways. Its power button does not open Control Centre, and a held Home
/// does (`remote home --hold 1.5` through the consumer-control route), so
/// there Control Centre is opened by one hold instead of the power button;
/// each hold toggles Control Centre, so one command sends one. And its grid
/// has no identifiers, so when the tree has no `sleep` element Power Off is
/// chosen by place (`powerOffByPlace`): the first cell of Control Centre's
/// collection, the one square cell larger than every other, never by its
/// localised label. It is then pressed by its handle, by the same action and
/// rechecks as by identifier.
///
/// It was first built on a remote select, which is how a person does it,
/// and that is not safe: with an app in front the select, a keyboard usage,
/// goes to the app although Control Centre is on the screen. On 2026-11-20
/// it pressed a button of the tvOS probe twice, once a second after a
/// picture that showed Power Off in focus.
///
/// A sleeping Apple TV is told from an awake one by its screenshot, which
/// fails with a zero-sized display; one Home press wakes it. A device that
/// does not take screenshots at all (CoreDevice error 1001 for "Capture
/// Screenshot", an Apple TV on a tvOS older than 27) is told by its
/// accessibility tree instead (`asleepInTree`), and only then.
enum AppleTVPower {
    static let names = ["sleep", "wake"]
    static let usage = "remote sleep and remote wake take no option; no input sent."
    static let simulatorRefusal = "remote sleep and remote wake work on a physical Apple TV only: Power Off puts an Apple TV simulator to sleep and nothing sent to it wakes it (shutdown and boot do). No input sent."
    /// Control Centre belongs to this process, not to the application in
    /// front, and its tree is there only while Control Centre is open: 44
    /// nodes then and 9 without it, on an Apple TV 4K with tvOS 27.2.
    static let systemUIExecutable = "/TVSystemUIService.app/TVSystemUIService"
    /// Power Off's accessibility identifier there, whatever the language.
    static let powerOffIdentifier = "sleep"

    static func handles(_ operands: [String]) -> Bool { operands.first.map(names.contains) ?? false }

    static func validate(_ operands: [String]) throws {
        guard operands.count == 1, handles(operands) else { throw CommandFailure.usage(usage) }
    }

    static func plan(_ input: CoreDeviceInput) throws -> [String: Any] {
        try validate(input.operands)
        let sleep = input.operands[0] == "sleep"
        return ["backend": "coredevice-direct", "operation": "remote", "remote": input.operands[0],
            "identityArguments": try input.identityPlan().arguments,
            "maximumPresses": sleep ? ["lock": 1, "home-hold": 1, "power-off": 1] : ["home": 1],
            "execution": sleep
                ? "Read the device's details; only if they say it is an Apple TV, take a screenshot. If it fails with a zero-sized display the device is asleep already and nothing is sent. (When the device does not take screenshots at all, CoreDevice error 1001 for Capture Screenshot, asleep is read from its accessibility tree instead, here and below: PineBoard frontmost with a PBHotBlackWindow element; when the tree cannot be read nothing is sent.) Otherwise open Control Centre with one press: the power button (button lock), or on a device that takes no screenshots one held Home of \(Double(controlCentreHoldMicroseconds) / 1_000_000) s on a consumer button service (home-hold), never both and never a second hold. Find the system UI process among the device's processes, and press Power Off there by accessibility, by its identifier sleep; when that process's tree has no element with that identifier, by place: the first cell of the one collection of at least \(placeMinimumCells) cells, when it is visible, square and strictly the largest cell, pressed by its handle. The element must be in that process's tree and visible, and it is activated once (a connection to the device's service directory, as every accessibility command on an Apple TV). No remote select is sent. Then take screenshots (or read the tree) until the device is asleep. No press is repeated."
                : "Read the device's details; only if they say it is an Apple TV, take a screenshot. If it succeeds the device is awake already and nothing is sent. (When the device does not take screenshots at all, CoreDevice error 1001 for Capture Screenshot, asleep is read from its accessibility tree instead, here and below: PineBoard frontmost with a PBHotBlackWindow element; when the tree cannot be read nothing is sent.) Otherwise (a zero-sized display, or a capture refused with error 25004) press Home once, then take screenshots until one succeeds. While the device's HID service refuses the press before any input (\"did not become ready\"), wait \(hidWaitInterval.components.seconds) s and ask again, at most \(hidWaits) times. The television connected to the device may come on. No press is repeated."]
    }

    /// The system UI process among a device's running processes.
    static func systemUIProcess(_ processes: Data) -> Int32? {
        guard let root = (try? JSONSerialization.jsonObject(with: processes)) as? [String: Any],
              let running = (root["result"] as? [String: Any])?["runningProcesses"] as? [[String: Any]],
              let pid = running.first(where: { ($0["executable"] as? String)?.hasSuffix(systemUIExecutable) == true })?["processIdentifier"] as? Int
        else { return nil }
        return Int32(exactly: pid)
    }

    /// What pressing Power Off came to.
    enum PowerOffPress: Equatable {
        /// Pressed once, chosen by `identifier` or by `place`.
        case pressed(chosenBy: String)
        /// Not found, or refused by the press before anything was sent:
        /// why, as a sentence. Nothing was pressed.
        case notFound(String)
    }

    /// The fewest cells Control Centre's collection must have for a place to
    /// mean Power Off: nine on tvOS 26.6.1.
    static let placeMinimumCells = 5
    /// How far two sides may differ for a cell to count as square, in points.
    static let squareTolerance = 0.5
    /// The native class names (attribute 5004, the nearest UIKit class) of
    /// Control Centre's grid and of its tiles.
    static let collectionClass = "UICollectionView"
    static let cellClass = "UICollectionViewCell"

    /// Power Off by place in the system UI process's tree (`tree`'s
    /// receipt, read whole): the first child, in node order, of a
    /// `UICollectionView` with at least `placeMinimumCells`
    /// `UICollectionViewCell` children, when that first child is such a
    /// cell, visible, square and strictly larger by area than every other
    /// cell of the collection. Exactly one collection may have that many
    /// cells. No label, value or identifier is compared. Its `handle`, or
    /// why there is none.
    static func powerOffByPlace(_ tree: Data) -> Result<String, PlaceRefusal> {
        guard tree.count <= 16_777_216, let root = (try? JSONSerialization.jsonObject(with: tree)) as? [String: Any],
              let nodes = root["nodes"] as? [[String: Any]] else { return .failure(.init("the system UI's tree could not be read")) }
        guard root["truncation"] == nil else { return .failure(.init("the system UI's tree was not read whole")) }
        func nativeClass(_ node: [String: Any]) -> String? { (node["nativeAttributes"] as? [String: Any])?["5004"] as? String }
        var byID: [String: [String: Any]] = [:]
        for node in nodes { if let id = node["id"] as? String { byID[id] = node } }
        let grids = nodes.filter { nativeClass($0) == collectionClass }.compactMap { grid -> [[String: Any]]? in
            let children = ((grid["children"] as? [String]) ?? []).compactMap { byID[$0] }
            return children.filter { nativeClass($0) == cellClass }.count >= placeMinimumCells ? children : nil
        }
        guard grids.count == 1, let children = grids.first else {
            return .failure(.init(grids.isEmpty
                ? "no collection with at least \(placeMinimumCells) cells is in the system UI's tree"
                : "\(grids.count) collections with at least \(placeMinimumCells) cells are in the system UI's tree"))
        }
        func area(_ node: [String: Any]) -> (width: Double, height: Double)? {
            guard let frame = node["frame"] as? [String: Any], let width = (frame["width"] as? NSNumber)?.doubleValue,
                  let height = (frame["height"] as? NSNumber)?.doubleValue, width > 0, height > 0 else { return nil }
            return (width, height)
        }
        guard let first = children.first, nativeClass(first) == cellClass else {
            return .failure(.init("the collection's first child is not a cell"))
        }
        guard first["visible"] as? Bool == true else { return .failure(.init("the collection's first cell is not visible")) }
        let cells = children.filter { nativeClass($0) == cellClass }
        let sizes = cells.map(area)
        guard let size = sizes[0], !sizes.contains(where: { $0 == nil }) else {
            return .failure(.init("a cell of the collection has no frame"))
        }
        guard abs(size.width - size.height) <= squareTolerance else {
            return .failure(.init("the collection's first cell is not square (\(size.width) x \(size.height))"))
        }
        let largest = size.width * size.height
        guard sizes.dropFirst().allSatisfy({ $0!.width * $0!.height < largest }) else {
            return .failure(.init("the collection's first cell is not strictly the largest of its cells"))
        }
        guard let handle = first["handle"] as? String else { return .failure(.init("the collection's first cell has no handle")) }
        return .success(handle)
    }

    struct PlaceRefusal: Error, Equatable {
        let reason: String
        init(_ reason: String) { self.reason = reason }
    }

    /// The sentence of a Power Off found neither way.
    static func notFoundText(_ reason: String) -> String {
        "Power Off was found neither by its identifier \(powerOffIdentifier) nor by place in the system UI's accessibility tree: \(reason)."
    }

    /// Presses Power Off in the system UI process `pid`: by its identifier
    /// first, exactly as before; when that press finds no element and sends
    /// nothing, the process's tree is read, and only when it has no element
    /// with the identifier is Power Off chosen by place and pressed by its
    /// handle. A press that sends nothing because its target is missing or
    /// refused gives `notFound`; any other failure is thrown.
    static func pressPowerOff(systemUI pid: Int32?,
                              pressByIdentifier: () async throws -> Void,
                              readTree: () async throws -> Data,
                              pressByHandle: (String) async throws -> Void) async throws -> PowerOffPress {
        guard pid != nil else { return .notFound(notFoundText("the system UI process is not running")) }
        func unresolved(_ error: any Error) -> CommandFailure? {
            guard let failure = error as? CommandFailure, failure.code == .targetUnresolved,
                  failure.inputSent == CommandFailure.InputSent.none else { return nil }
            return failure
        }
        do {
            try await pressByIdentifier()
            return .pressed(chosenBy: "identifier")
        } catch where unresolved(error) != nil {
            let refusal = unresolved(error)!
            let tree = try await readTree()
            guard let root = (try? JSONSerialization.jsonObject(with: tree)) as? [String: Any],
                  let nodes = root["nodes"] as? [[String: Any]] else {
                return .notFound(notFoundText("the system UI's tree could not be read"))
            }
            // The identifier is there and its press refused it: that
            // refusal stands, and no place is chosen in its stead.
            if nodes.contains(where: { $0["identifier"] as? String == powerOffIdentifier }) {
                return .notFound("Power Off's identifier \(powerOffIdentifier) is in the system UI's tree and its press was refused with nothing sent: \(refusal.description)")
            }
            switch powerOffByPlace(tree) {
            case .failure(let place): return .notFound(notFoundText(place.reason))
            case .success(let handle):
                do {
                    try await pressByHandle(handle)
                    return .pressed(chosenBy: "place")
                } catch where unresolved(error) != nil {
                    return .notFound("Power Off was chosen by place and its press was refused with nothing sent: \(unresolved(error)!.description)")
                }
            }
        }
    }

    /// The hold that opens Control Centre on a device that takes no
    /// screenshots: Home, 1.5 s, on the consumer button service.
    static let controlCentreHoldMicroseconds: UInt32 = 1_500_000

    /// How the command reaches the device; tests replace all of it.
    struct Environment {
        /// A screenshot's file, or nil when the device refuses one with a
        /// zero-sized display: asleep.
        var capture: () throws -> URL?
        /// Presses Power Off in Control Centre by accessibility, by its
        /// identifier or by place, or says why it was not found, with
        /// nothing pressed.
        var pressPowerOff: () async throws -> PowerOffPress
        /// One press: `lock`, `home`, or `home-hold` (Home held 1.5 s on a
        /// consumer button service, which opens Control Centre).
        var press: (String) throws -> Void
        var settle: (Duration) async throws -> Void = { try await Task.sleep(for: $0) }
        /// Whether the accessibility tree shows the device asleep
        /// (`asleepInTree`); asked only when `capture` is refused for want of
        /// the screenshot capability. Throws when the tree cannot be read.
        var treeShowsSleep: () async throws -> Bool = {
            throw CommandFailure(.unsupportedOperation, "No accessibility tree route was given.", inputSent: .none)
        }
    }

    /// The process an Apple TV's Home Screen, and its sleep, belong to.
    static let pineBoardExecutable = "/PineBoard.app/PineBoard"
    /// The element PineBoard's tree has while the device sleeps, and an
    /// awake tree does not.
    static let sleepWindow = "PBHotBlackWindow"

    /// CoreDevice's refusal of a screenshot for want of the capability
    /// (error 1001 naming "Capture Screenshot"), as from an Apple TV on a
    /// tvOS older than 27; the sentence around the name is not compared.
    static func captureCapabilityRefusal(_ error: any Error) -> Bool {
        let text = String(describing: error)
        return text.contains("com.apple.dt.CoreDeviceError error 1001") && text.contains("Capture Screenshot")
    }

    /// Whether a frontmost-application tree (`tree`'s receipt) shows the
    /// device asleep: the application it read is PineBoard, by its PID in
    /// `processes` (`devicectl device info processes`), and one of its
    /// elements names `PBHotBlackWindow`. Throws when either answer cannot
    /// be read, so that a sleep state is never guessed.
    static func asleepInTree(_ tree: Data, processes: Data) throws -> Bool {
        func unreadable(_ what: String) -> CommandFailure {
            CommandFailure(.transportFailed, "The \(what) could not be read for the Apple TV's sleep state.", inputSent: .none)
        }
        guard tree.count <= 16_777_216, let root = (try? JSONSerialization.jsonObject(with: tree)) as? [String: Any],
              let pid = (root["application"] as? [String: Any])?["pid"] as? Int,
              let nodes = root["nodes"] as? [[String: Any]] else { throw unreadable("accessibility tree") }
        guard let list = (try? JSONSerialization.jsonObject(with: processes)) as? [String: Any],
              let running = (list["result"] as? [String: Any])?["runningProcesses"] as? [[String: Any]] else {
            throw unreadable("process list")
        }
        let pineBoard = running.contains {
            ($0["processIdentifier"] as? Int) == pid && ($0["executable"] as? String)?.hasSuffix(pineBoardExecutable) == true
        }
        func names(_ value: Any?) -> Bool {
            switch value {
            case let text as String: text.contains(sleepWindow)
            case let fields as [String: Any]: fields.values.contains(where: names)
            default: false
            }
        }
        let window = nodes.contains { node in
            ["label", "identifier", "value", "nativeAttributes"].contains { names(node[$0]) }
        }
        return pineBoard && window
    }

    /// The live environment: screenshots through `query` into `directory`,
    /// button presses over the routes `button` and `remote` use, and Power
    /// Off over the physical accessibility route.
    static func live(_ input: CoreDeviceInput, details: Data, directory: URL, query: @escaping (DeviceCommand) throws -> Data) -> Environment {
        var number = 0
        return Environment(
            capture: {
                number += 1
                return try screenshot(device: input.device, to: directory.appendingPathComponent("power-\(number).png"), query: query)
            },
            pressPowerOff: {
                var plan = try DeviceCommand.plan(physical: true, device: input.device, operation: "processes", operands: [])
                plan.arguments.append("--quiet")
                let pid = systemUIProcess(try query(plan))
                let process = String(pid ?? 0)
                // The one use of `overlayProcess`: Control Centre is on the
                // screen and its process is not the frontmost one. Both
                // presses go through it, and nothing a caller gives names
                // the process, the identifier or the handle.
                return try await pressPowerOff(systemUI: pid, pressByIdentifier: {
                    let press = try CoreDeviceInput.validated(device: input.device, operation: "press-id", operands: [process, powerOffIdentifier])
                    _ = try await DirectPhysicalAccessibility.executeNativeRSD(press, overlayProcess: pid, query: query)
                }, readTree: {
                    // A whole read of the system UI process's tree.
                    try await DirectPhysicalAccessibility.executeNativeRSD(
                        CoreDeviceInput(device: input.device, operation: "tree", operands: [process]), query: query)
                }, pressByHandle: { handle in
                    let press = try CoreDeviceInput.validated(device: input.device, operation: "press-handle", operands: [process, handle])
                    _ = try await DirectPhysicalAccessibility.executeNativeRSD(press, overlayProcess: pid, query: query)
                })
            },
            press: { name in
                if name == "lock" {
                    _ = try DirectPhysicalInput.execute(CoreDeviceInput(device: input.device, operation: "button", operands: [name]), query: { _ in details })
                } else if name == "home-hold" {
                    // The consumer-control route of `remote home --hold`, with
                    // its default usage whatever the research switch says.
                    let seconds = String(Double(controlCentreHoldMicroseconds) / 1_000_000)
                    _ = try AppleTVRemote.execute(CoreDeviceInput(device: input.device, operation: "remote", operands: ["home", AppleTVRemote.holdOption, seconds]),
                                                  query: { _ in details }, environment: [:])
                } else {
                    _ = try AppleTVRemote.execute(CoreDeviceInput(device: input.device, operation: "remote", operands: [name]), query: { _ in details })
                }
            },
            treeShowsSleep: {
                // A whole read of the frontmost application's tree, on the
                // routes every Apple TV tree takes (the tool's own tunnel).
                var plan = try DeviceCommand.plan(physical: true, device: input.device, operation: "processes", operands: [])
                plan.arguments.append("--quiet")
                let processes = try query(plan)
                let tree = try await DirectPhysicalAccessibility.executeNativeRSD(
                    CoreDeviceInput(device: input.device, operation: "tree", operands: []), query: query)
                return try asleepInTree(tree, processes: processes)
            })
    }

    /// A sleeping Apple TV refuses a screenshot with "Display reports
    /// zero-sized native size" (CoreDevice error 25005), the one sign of
    /// sleep found.
    static func isAsleep(_ error: any Error) -> Bool {
        let text = String(describing: error)
        return text.contains("zero-sized") || text.contains("25005")
    }

    /// A screenshot refused with "The screen capture operation failed"
    /// (CoreDevice error 25004). Seen once, ten minutes after a `remote
    /// sleep` (2026-11-24): the device was asleep and one Home press woke it.
    /// It is not proof of sleep, so only `wake` acts on it, by the human
    /// owner's decision of 2026-11-24: one Home press, as on a sleeping
    /// device; `sleep` and `readiness` still read it as unknown.
    static func captureRefused(_ error: any Error) -> Bool {
        let text = String(describing: error)
        return text.contains("25004") || text.contains("screen capture operation failed")
    }

    /// One screenshot into `image`: its file, or nil when the device refuses
    /// it as asleep. Any other failure is thrown.
    static func screenshot(device: String, to image: URL, query: (DeviceCommand) throws -> Data) throws -> URL? {
        try FileManager.default.createDirectory(at: image.deletingLastPathComponent(), withIntermediateDirectories: true)
        do {
            _ = try query(DeviceCommand.plan(physical: true, device: device, operation: "screenshot", operands: [image.path]))
        } catch where isAsleep(error) { return nil }
        return image
    }

    /// An Apple TV asleep for hours can refuse input before any is sent:
    /// "Apple HID service did not become ready; no input sent." (2026-11-20,
    /// and again on 2026-11-23 for an agent's `remote wake`). Nothing went
    /// out, so the wake waits and asks again; it is not a repeated press.
    static func hidNotReady(_ failure: CommandFailure) -> Bool {
        failure.inputSent == .none && failure.description.contains("HID service did not become ready")
    }

    /// How long a wake waits between two refusals, and how many it takes:
    /// about a minute, plus the bridge's own three seconds each time.
    static let hidWaitInterval = Duration.seconds(5)
    static let hidWaits = 12

    /// How many screenshots are taken, and how far apart, while waiting for
    /// the device to fall asleep or to wake.
    static let checks = 4
    static let checkInterval = Duration.seconds(3)
    static let controlCentreSettle = Duration.milliseconds(1500)

    /// `operation` is the command's name in the receipt: `remote`, or `wake`,
    /// which on an Apple TV does what `remote wake` does.
    static func execute(_ input: CoreDeviceInput, details: Data, environment: Environment, operation: String = "remote",
                        isolation: isolated (any Actor)? = #isolation) async throws -> Data {
        try validate(input.operands)
        let name = input.operands[0]
        _ = try DirectPhysicalInput.identity(input, query: { _ in details })
        guard AppleTVRemote.deviceType(details) == "appleTV" else {
            throw CommandFailure.unsupported("remote drives an Apple TV; this device reports the type \(AppleTVRemote.deviceType(details) ?? "unknown"). No input sent.")
        }
        var result: [String: Any] = ["backend": "coredevice-direct", "operation": operation, "device": input.device,
            "limitations": ["Asleep and awake are read from whether the device gives a screenshot, before and after, or on a device that takes no screenshots from its accessibility tree (sleepStateFrom); nothing else says so.",
                            "Any command to a sleeping Apple TV may switch it on, and its television with it."]]
        if operation == "remote" { result["remote"] = name }
        var pressed: [String] = []
        // Once a press went out, a later failure leaves the device changed.
        func guarded<T>(_ body: () async throws -> T) async throws -> T {
            do {
                try Task.checkCancellation()
                return try await body()
            } catch let failure as CommandFailure where !pressed.isEmpty {
                throw failure.inputPossiblySent()
            }
        }
        func press(_ button: String) async throws {
            try await guarded { try environment.press(button) }
            pressed.append(button)
        }
        func finish(_ status: String, action: String? = nil, exitCode: Int32 = 0) throws -> Data {
            result["status"] = status
            result["pressed"] = pressed
            result["verified"] = ["asleep", "awake", "already-asleep", "already-awake"].contains(status)
            if let action { result["action"] = action }
            result["exitCode"] = Int(exitCode)
            return try JSONSerialization.data(withJSONObject: result, options: [.prettyPrinted, .sortedKeys])
        }
        // How sleep was read: from screenshots, or, on a device that takes
        // none, from its accessibility tree.
        result["sleepStateFrom"] = "screenshot"
        /// Whether the device is awake: it gives a screenshot, or, when
        /// screenshots are refused for want of the capability, its tree does
        /// not show PineBoard's sleep window. A tree that cannot be read
        /// leaves the state unknown, and the command fails.
        func awake() async throws -> Bool {
            do {
                return try environment.capture() != nil
            } catch where captureCapabilityRefusal(error) {
                result["sleepStateFrom"] = "tree"
                do {
                    return try await !environment.treeShowsSleep()
                } catch {
                    let code = (error as? CommandFailure)?.code ?? .transportFailed
                    throw CommandFailure(code, "The device takes no screenshots and its accessibility tree could not be read, so whether it is asleep is unknown: \(error)", inputSent: .none)
                }
            }
        }
        /// Whether the device shows itself awake. For a wake, a screenshot
        /// refused with 25004 counts as not awake yet.
        func givesPicture() async throws -> Bool {
            try await guarded {
                do {
                    return try await awake()
                } catch where name == "wake" && captureRefused(error) {
                    return false
                }
            }
        }
        /// Screenshots until one says `asleep`, a few seconds apart.
        func becomes(asleep: Bool) async throws -> Bool {
            for _ in 0..<checks {
                try await guarded { try await environment.settle(checkInterval) }
                if try await givesPicture() != asleep { return true }
            }
            return false
        }

        if name == "wake" {
            let before: Bool
            do {
                before = try await awake()
            } catch where captureRefused(error) {
                before = false
                result["screenshotRefused"] = "The screenshot before the press was refused with CoreDevice error 25004, not the zero-sized display of a sleeping device; Home is pressed once all the same, as for a sleeping one."
            }
            guard !before else { return try finish("already-awake") }
            var waits = 0
            while true {
                do {
                    try await press("home")
                    break
                } catch let failure as CommandFailure where hidNotReady(failure) {
                    guard waits < hidWaits else {
                        throw CommandFailure(.deviceNotReady, "The Apple TV is asleep and its HID service did not become ready after \(waits) waits of \(hidWaitInterval.components.seconds) s; no input sent. A device asleep for hours can take longer to answer: try again in a few minutes.", inputSent: .none)
                    }
                    waits += 1
                    try await environment.settle(hidWaitInterval)
                }
            }
            result["hidWaits"] = waits
            return try await becomes(asleep: false)
                ? finish("awake")
                : finish("not-awake", action: "Home was pressed once and the device still gives no screenshot. It is not pressed again automatically; an Apple TV asleep for hours can take a minute to answer.", exitCode: 1)
        }
        guard try await awake() else { return try finish("already-asleep") }
        // A device that takes no screenshots (a tvOS older than 27) does not
        // open Control Centre with the power button, and does with a held
        // Home. Each hold toggles Control Centre, so exactly one is sent.
        let opener = result["sleepStateFrom"] as? String == "tree" ? "home-hold" : "lock"
        result["controlCentreOpenedBy"] = opener
        try await press(opener)
        try await guarded { try await environment.settle(controlCentreSettle) }
        switch try await guarded({ try await environment.pressPowerOff() }) {
        case .notFound(let reason):
            let what = opener == "lock" ? "The power button was pressed once" : "Home was held once"
            let hint = opener == "lock"
                ? "Control Centre may not have opened (from a screen saver the button only wakes the device). Look at the screen; if Control Centre is open it closes by itself."
                : "Control Centre may not have opened (from a screen saver a press may only wake the device). Look at the screen; another held Home would close Control Centre if it is open, so it is not sent again."
            return try finish("power-off-not-found", action: "\(what) and nothing more was pressed. \(reason) \(hint)", exitCode: 1)
        case .pressed(let chosenBy):
            result["powerOffChosenBy"] = chosenBy
        }
        pressed.append("power-off")
        return try await becomes(asleep: true)
            ? finish("asleep")
            : finish("not-asleep", action: "Power Off was pressed once by accessibility and the device still shows itself awake (sleepStateFrom says how that was read). Nothing is pressed again automatically; look at the screen.", exitCode: 1)
    }
}
