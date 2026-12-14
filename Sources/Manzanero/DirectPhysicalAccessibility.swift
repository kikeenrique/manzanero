import Foundation

enum DirectPhysicalAccessibility {

    /// Remain on the caller's actor while retaining non-Sendable native owners.
    /// Only local discovery subprocess work suspends; no owner crosses tasks.
    /// Attempts at the read-only connection setup before giving up.
    static let connectionAttempts = 3

    /// A command whose own tunnel ended under it, wrapped so that the caller
    /// can run it once more.
    private struct TunnelEnded: Error { let failure: CommandFailure }

    /// Whether a failed command is run once more on a new connection: only
    /// one that sends the device no input (`tree` and the waits), only when
    /// it was on the tool's own tunnel, which ends when the device's cable
    /// is pulled, and only for a failure of the connection, not of the
    /// command. An action is never repeated.
    static func retriesOnce(sendsInput: Bool, serviceDirectory: String?, error: any Error) -> Bool {
        !sendsInput && serviceDirectory == "own-tunnel" && !(error is CancellationError) && AccessibilityServicePorts.doubts(error)
    }

    /// Thrown by a command run with `ownTunnelOnly` when the tool's own
    /// tunnel could not carry it; nothing was sent to the device.
    struct OwnTunnelRefused: Error, CustomStringConvertible {
        var reason: String
        var description: String { reason }
    }

    /// Why an Apple TV's accessibility command was not run: its only route
    /// is the tool's own tunnel, which needs `manzanero pair`.
    static func appleTVTunnelRefusal(_ reason: String?) -> String {
        "An Apple TV's accessibility commands run only on the tool's own tunnel, and it was not available\(reason.map { ": \($0.hasSuffix(".") ? String($0.dropLast()) : $0)" } ?? ""). The route over Apple's tunnel is not used for an Apple TV: it leaves the Mac's connection to the device stale. Pair the tool with the Apple TV (manzanero pair, with the PIN the television shows) or check that the pairing still holds. remote, key and button still work. Nothing was sent."
    }

    /// `ownTunnelOnly`: run on the tool's own tunnel or not at all, throwing
    /// `OwnTunnelRefused` before any request when that tunnel cannot be had,
    /// so the caller can choose the next route itself.
    static func executeNativeRSD(_ input: CoreDeviceInput, isolation: isolated (any Actor)? = #isolation,
                                 ports: AccessibilityServicePorts = .shared,
                                 staleCheck: (_ udid: String, _ operation: String) throws -> Void = { try StaleDeviceConnection.refuseIfStale(device: $0, operation: $1) },
                                 ownTunnel: OwnTunnelSource = .pooled,
                                 ownTunnelOnly: Bool = false,
                                 overlayProcess: Int32? = nil,
                                 query: (DeviceCommand) throws -> Data) async throws -> Data {
        do {
            return try await attemptNativeRSD(input, isolation: isolation, ports: ports, staleCheck: staleCheck, ownTunnel: ownTunnel,
                                              ownTunnelOnly: ownTunnelOnly, overlayProcess: overlayProcess, retriedAfter: nil, query: query)
        } catch let ended as TunnelEnded {
            // The first attempt has released its tunnel as unhealthy, so
            // this one opens another, over whichever link the device has now.
            return try await attemptNativeRSD(input, isolation: isolation, ports: ports, staleCheck: staleCheck, ownTunnel: ownTunnel,
                                              ownTunnelOnly: ownTunnelOnly, overlayProcess: overlayProcess,
                                              retriedAfter: String(ended.failure.description.prefix(300)), query: query)
        }
    }

    /// One attempt. `retriedAfter` is the first attempt's failure when this
    /// is the second; a second attempt is never followed by a third.
    private static func attemptNativeRSD(_ input: CoreDeviceInput, isolation: isolated (any Actor)?,
                                         ports: AccessibilityServicePorts,
                                         staleCheck: (_ udid: String, _ operation: String) throws -> Void,
                                         ownTunnel: OwnTunnelSource,
                                         ownTunnelOnly: Bool,
                                         overlayProcess: Int32? = nil,
                                         retriedAfter: String?,
                                         query: (DeviceCommand) throws -> Data) async throws -> Data {
        try Task.checkCancellation()
        let action: DirectAccessibilityAction?
        let wait: AccessibilityWait?
        let pid: Int32?
        var maxNodes: Int?
        var setValue: DirectAccessibilitySetValue?
        var hit: HitTest?
        var back: AccessibilityBack?
        var windowControl: WindowControl?
        if input.operation == AccessibilityBack.operation {
            action = nil; wait = nil; pid = nil
            back = try AccessibilityBack(input.operands)
        } else if input.operation == WindowControl.operation {
            action = nil; wait = nil; pid = nil
            windowControl = try WindowControl(input.operands)
        } else if input.operation == HitTest.operation {
            action = nil; wait = nil; pid = nil
            hit = try HitTest(input.operands)
        } else if input.operation == "tree" {
            action = nil; wait = nil
            (pid, maxNodes) = try TreeBound.parse(input.operands, subject: "Direct physical")
        } else if DirectAccessibilitySetValue.operations.contains(input.operation) {
            action = nil; wait = nil; pid = nil
            setValue = try DirectAccessibilitySetValue(input)
        } else if AccessibilityWait.operations.contains(input.operation) {
            action = nil; pid = nil
            wait = try AccessibilityWait(input)
        } else {
            var built = try DirectAccessibilityAction(input)
            built.overlayProcess = overlayProcess
            action = built
            wait = nil; pid = nil
        }
        let details = try query(input.identityPlan())
        let identity = try DirectPhysicalInput.identity(input, query: { _ in details })
        guard let root = try JSONSerialization.jsonObject(with: details) as? [String: Any],
              let result = root["result"] as? [String: Any], let properties = result["properties"] as? [String: Any],
              let hardware = properties["hardware"] as? [String: Any], let udid = hardware["udid"] as? String else {
            throw CommandFailure(.deviceNotReady, "Native physical AX requires fresh hardware identity; no connection started.", inputSent: .none)
        }
        let address = try RSDPortDiscovery.tunnelAddress(details: details, expectedUDID: udid)
        // A stale connection is refused here, before the usage assertion
        // that would keep its tunnel alive.
        do { try staleCheck(udid, input.operation) } catch {
            if ownTunnelOnly { throw OwnTunnelRefused(reason: String("\(error)".prefix(500))) }
            throw error
        }
        let assertion = try NativeTunnelAssertion(device: udid, details: details)
        defer { assertion.close() }
        /// "reused-port" or "reused-saved-port" once a remembered port is in
        /// use, "own-tunnel" on a tunnel of the tool's own.
        var reused: String?
        var openedTunnel: DeviceTunnel?
        var tunnelHealthy = true
        /// Why the tool's own tunnel was asked for and not used.
        var tunnelNote: String?
        var tunnelLink: String?
        /// Whether any accessibility connection was made: a failure before
        /// one (an Apple TV refused for want of its own tunnel) names the
        /// route `none`, not `opened`.
        var madeConnection = false
        defer { if let openedTunnel { ownTunnel.release(openedTunnel, tunnelHealthy) } }
        // Classifies a failure of an action: before it nothing was sent, it
        // classifies its own failures, and after it the input has been sent.
        var actionStage = 0
        do {
            // Port discovery, the RSD directory handshake and opening the AX
            // service occasionally fail on a healthy device ("Connection
            // invalid"). No accessibility request has been made at that point,
            // so the setup is repeated a bounded number of times.
            var connected: (directory: RSDDirectoryConnection?, transport: any AccessibilitySessionTransport)?
            // The directory is read once per tunnel; later commands, in this
            // process or another, connect straight to the port it gave,
            // which spares the Mac's remoted the reset each directory
            // connection causes.
            // First choice when it is offered: a tunnel of the tool's own,
            // on which reading the directory disturbs nobody. Any failure to
            // set it up (a locked device, one usbmuxd does not list, another tunnel open in
            // this process) leaves the route over Apple's tunnel below.
            switch ownTunnel.acquire(udid, address) {
            case .success(let tunnel):
                openedTunnel = tunnel
                do {
                    // The directory is read once per tunnel; a tunnel kept
                    // by the process remembers the port it gave.
                    let servicePort: UInt16
                    if let known = tunnel.accessibilityPort { servicePort = known } else {
                        let directoryPort = try tunnel.relay(to: tunnel.info.serviceDirectoryPort)
                        let directory = try RSDDirectoryConnection(tunnelAddress: "::1", port: directoryPort, expectedUDID: udid, relayed: true)
                        servicePort = directory.accessibilityPort
                        directory.close()
                        tunnel.accessibilityPort = servicePort
                    }
                    let relayed = try tunnel.relay(to: servicePort)
                    connected = (nil, try RSDDirectoryConnection.openAccessibility(tunnelAddress: "::1", port: relayed, relayed: true))
                    reused = "own-tunnel"
                    tunnelLink = tunnel.info.link
                } catch {
                    ownTunnel.release(tunnel, false)
                    openedTunnel = nil
                    tunnelNote = String("\(error)".prefix(500))
                }
            case .failure(let failure):
                tunnelNote = failure.description
            case nil:
                break
            }
            if ownTunnelOnly, connected == nil {
                throw OwnTunnelRefused(reason: tunnelNote ?? "the tool's own tunnel is switched off (\(DeviceTunnel.optOut)=0)")
            }
            // An Apple TV never goes over Apple's tunnel: the second
            // directory connection there makes the device reset the Mac's
            // remoted, which then leaves the connection stale until the
            // services are restarted (2026-11-18 three times, and 2026-11-21).
            // Removed from use by the human owner's decision of 2026-11-21.
            if connected == nil, AppleTVRemote.deviceType(details) == "appleTV" {
                throw CommandFailure(.deviceNotReady, Self.appleTVTunnelRefusal(tunnelNote ?? "it is switched off (\(DeviceTunnel.optOut)=0)"), inputSent: .none)
            }
            if connected == nil, let known = ports.port(device: udid, tunnelAddress: address) {
                if let transport = try? RSDDirectoryConnection.openAccessibility(tunnelAddress: address, port: known.port) {
                    connected = (nil, transport)
                    reused = known.source
                } else { ports.forget(device: udid, tunnelAddress: address) }
            }
            var attempt = 1
            while connected == nil {
                do {
                    let port = try await RSDPortDiscovery.discover(tunnelAddress: address)
                    try Task.checkCancellation()
                    let candidate = try RSDDirectoryConnection(tunnelAddress: address, port: port, expectedUDID: udid)
                    do { connected = (candidate, try candidate.openAccessibility()) }
                    catch { candidate.close(); throw error }
                    ports.remember(candidate.accessibilityPort, device: udid, tunnelAddress: address)
                } catch {
                    guard !(error is CancellationError), !Task.isCancelled, attempt < Self.connectionAttempts else { throw error }
                    attempt += 1
                    try await Task.sleep(for: .milliseconds(300))
                }
            }
            guard let (directory, transport) = connected else { throw CancellationError() }
            madeConnection = true
            defer { directory?.close() }
            let session = AccessibilitySession(transport: transport, limits: wait?.sessionLimits ?? action?.sessionLimits ?? .standard)
            session.windowMemory = (.shared, udid)
            let display = {
                    try Task.checkCancellation()
                    var display = try AccessibilityDisplay(query(AccessibilityDisplay.plan(device: identity.uuid)))
                    // An iPad's application may be in a window, which this
                    // route does not place (`ApplicationWindow.unnoticed`).
                    display.windowedApps = AppleTVRemote.deviceType(details) == "iPad"
                    return display
                }
            let bytes: Data
            if let back {
                actionStage = 1
                bytes = try back.execute(device: input.device, resolved: identity.uuid, session: session, display: display)
                actionStage = 2
            }
            else if let windowControl {
                actionStage = 1
                bytes = try windowControl.execute(device: input.device, resolved: identity.uuid, session: session, display: display)
                actionStage = 2
            }
            else if let action {
                actionStage = 1
                bytes = try action.execute(session: session, display: display)
                actionStage = 2
            }
            else if let setValue {
                actionStage = 1
                bytes = try setValue.execute(session: session, display: display)
                actionStage = 2
            }
            else if let wait {
                bytes = try await wait.execute(device: input.device, resolved: identity.uuid, session: session,
                                               display: display, clock: ContinuousClock())
            }
            else if let hit {
                bytes = try hit.execute(device: input.device, resolved: identity.uuid, session: session, display: display)
            }
            else { bytes = try capture(device: input.device, resolved: identity.uuid, pid: pid, maxNodes: maxNodes, session: session, display: display,
                                       frontOf: TreeBound.frontOf(input.operands)) }
            directory?.close()
            let release = assertion.close()
            if action != nil || setValue != nil || back != nil || windowControl != nil, Task.isCancelled {
                FileHandle.standardError.write(Data("Native AX action completed, but cancellation withheld its receipt. Inspect before retrying. No automatic replay.\n".utf8))
            }
            try Task.checkCancellation()
            return try annotateNativeCleanup(bytes, release: release, serviceDirectory: reused ?? "opened", ownTunnelUnavailable: tunnelNote,
                                             ownTunnelLink: tunnelLink, retriedAfter: retriedAfter)
        } catch let refused as OwnTunnelRefused {
            _ = assertion.close()
            throw refused
        } catch {
            if reused == "own-tunnel", AccessibilityServicePorts.doubts(error) { tunnelHealthy = false }
            if reused != nil, reused != "own-tunnel", AccessibilityServicePorts.doubts(error) { ports.forget(device: udid, tunnelAddress: address) }
            let release = assertion.close()
            if Task.isCancelled || error is CancellationError {
                if !release.confirmed { FileHandle.standardError.write(Data("\(release.diagnostic ?? "Native tunnel release unconfirmed")\n".utf8)) }
                throw CancellationError()
            }
            let route = routeNote(serviceDirectory: reused ?? (madeConnection ? "opened" : "none"), ownTunnelLink: tunnelLink, ownTunnelUnavailable: tunnelNote)
            let again = retriedAfter.map { " This was the second attempt, on a new connection; the first failed: \($0)" } ?? ""
            let failure = CommandFailure("\(error) \(route) Tunnel assertion release: \(release.status); confirmed=\(release.confirmed). \(release.diagnostic ?? "")\(again)", wrapping: error)
            if retriedAfter == nil, retriesOnce(sendsInput: action != nil || setValue != nil || back != nil || windowControl != nil,
                                                serviceDirectory: reused, error: error) {
                throw TunnelEnded(failure: failure.noInputSent())
            }
            switch actionStage {
            case 0: throw failure.noInputSent()
            case 1: throw failure
            default: throw failure.inputPossiblySent()
            }
        }
    }

    /// The route fields of an accessibility result, for a command that is
    /// built from several of them (`detect-layout`, a watching `handoff`) and
    /// reports the last one's. Nil for a result without them, as a
    /// simulator's.
    static func route(of result: Data) -> [String: Any]? {
        guard let root = try? JSONSerialization.jsonObject(with: result) as? [String: Any] else { return nil }
        let fields = root.filter { ["serviceDirectory", "ownTunnelLink", "ownTunnelUnavailable", "retriedAfter"].contains($0.key) }
        return fields.isEmpty ? nil : fields
    }

    /// The route a failed command was on, in the words its result would
    /// have used: a failure has no result to carry `serviceDirectory`.
    static func routeNote(serviceDirectory: String, ownTunnelLink: String?, ownTunnelUnavailable: String?) -> String {
        var note = "Route: serviceDirectory=\(serviceDirectory)"
        if let ownTunnelLink { note += ", ownTunnelLink=\(ownTunnelLink)" }
        note += "."
        if let ownTunnelUnavailable { note += " The tool's own tunnel was asked for and not used: \(ownTunnelUnavailable)" }
        return note
    }

    static func annotateNativeCleanup(_ bytes: Data, release: NativeTunnelAssertion.Release, serviceDirectory: String = "opened",
                                      ownTunnelUnavailable: String? = nil, ownTunnelLink: String? = nil,
                                      retriedAfter: String? = nil) throws -> Data {
        guard var root = try JSONSerialization.jsonObject(with: bytes) as? [String: Any] else {
            throw CommandFailure(.internal, "Invalid internal native AX result.", inputSent: .unknown)
        }
        root["transport"] = "apple-network-rsd"
        // "opened": this command read the device's service directory;
        // "reused-port": it connected to the port an earlier command of this
        // process read; "reused-saved-port": to one another process saved.
        root["serviceDirectory"] = serviceDirectory
        // Present only when the tool's own tunnel was asked for and the
        // command ran on the other route: the reason.
        if let ownTunnelUnavailable { root["ownTunnelUnavailable"] = ownTunnelUnavailable }
        // Present only on the tool's own tunnel: "cable" or "network".
        if let ownTunnelLink { root["ownTunnelLink"] = ownTunnelLink }
        // Present only when this result comes from a second attempt: the
        // first one's failure. Only `tree` and the waits are tried again.
        if let retriedAfter { root["retriedAfter"] = retriedAfter }
        var cleanup: [String: Any] = ["tunnelAssertionRelease": release.status, "confirmed": release.confirmed]
        if let diagnostic = release.diagnostic { cleanup["diagnostic"] = diagnostic }
        root["connectionCleanup"] = cleanup
        return try ReceiptSeconds.data(root)
    }

    /// The tree of one application. With `maxNodes` (`tree --max-nodes`) a
    /// larger tree is returned in part and marked `truncated`; without it,
    /// as the commands that look an element up in it read it, whole or refused.
    /// `frontOf`, `launch --wait-front`'s look: select the foreground process
    /// exactly as a tree without `--pid` does, say whether it is that
    /// launched process, and read nothing more, except the snapshot's root
    /// when the selection may be a process the launched one hosts.
    static func capture(device: String, resolved: String, pid: Int32?, maxNodes: Int? = nil, session: any AccessibilityExchange,
                        display: () throws -> AccessibilityDisplay = { throw NoDisplayQuery() }, readFocus: Bool = false,
                        frontOf: Int32? = nil) throws -> Data {
        defer { session.close() }
        let platform = session.platform
        // The step a failure happened in, named as `press` and `wait` name
        // theirs; nil until the device is first asked anything.
        var stage: String?
        do {
            if let pid, pid <= 0 { throw CommandFailure.usage("Application PID must be positive.") }
            if frontOf != nil, pid != nil { throw CommandFailure.usage("A front check selects the foreground process; it takes no PID.") }
            // Read Apple display geometry before subscribing, then bracket the
            // tree with centre-process and geometry rechecks. No action is sent.
            let selectedDisplay: AccessibilityDisplay?
            // With --pid the display is read once and only reported, for the
            // interface size a tree's reader takes (`slider`): it selects
            // nothing and is not checked again. A display known to be off
            // (its backlight reads `off`) refuses the tree as a foreground
            // tree is refused, before any accessibility request: on the
            // iPhone 13 mini on 2026-11-28 a dark phone's app answered no
            // snapshot at all. A read that fails or cannot tell (a query
            // error, an unreadable answer, an unknown awake state) leaves
            // the tree without `display`, says why in `displayUnavailable`,
            // and goes on. An external display (an Apple TV's) reads awake.
            var reportedDisplay: AccessibilityDisplay?
            var displayUnavailable: String?
            stage = "display"
            if pid == nil {
                do { selectedDisplay = try display() }
                catch is NoDisplayQuery { throw CommandFailure(.internal, "Foreground AX requires an Apple display query.", inputSent: .none) }
                reportedDisplay = selectedDisplay
            } else {
                selectedDisplay = nil
                do { reportedDisplay = try display() }
                catch is NoDisplayQuery {}
                catch let cancelled as CancellationError { throw cancelled }
                catch let failure as CommandFailure where failure.displayKnownOff { throw failure }
                catch { displayUnavailable = String("\(error)".prefix(500)) }
                if let reportedDisplay { session.adoptDisplay(reportedDisplay) }
            }
            stage = "start"
            try session.start()
            stage = "select-process"
            let selectedPID: Int32
            if let pid { selectedPID = pid }
            else if let selectedDisplay {
                selectedPID = try session.foregroundProcess(selectedDisplay).pid
            } else { throw CommandFailure(.internal, "Missing AX selection.", inputSent: .none) }
            let selection = pid != nil ? "explicit-pid" : session.selectionPlatform.selection
            if let launched = frontOf {
                // The front check reads only the root's process reference,
                // never a visibility: a simulator leaves every element's unread.
                session.defersVisibility()
                return try front(launched: launched, selected: selectedPID, selection: selection, session: session, stage: &stage)
            }
            stage = "application"
            let root = try session.application(pid: selectedPID)
            stage = "snapshot"
            let snapshot = try session.snapshot(root)
            stage = "normalize"
            let bounded = try maxNodes.map { try AccessibilitySnapshot.normalize(snapshot, root: root, maxNodes: $0, truncating: true) }
                ?? AccessibilitySnapshot.Bounded(nodes: try AccessibilitySnapshot.normalize(snapshot, root: root), truncation: nil)
            var nodes = bounded.nodes
            // An Apple TV is driven by focus, so its tree marks the focused node.
            if readFocus || selectedDisplay?.external == true {
                stage = "focused-element"
                if let focused = try focusedElement(of: root, session: session),
                   let index = nodes.firstIndex(where: { $0.token.pid == focused.pid && $0.token.objectID == focused.objectID }) {
                    nodes[index].focused = true
                }
            }
            stage = "application-recheck"
            let after = try session.application(pid: selectedPID)
            guard root.pid == after.pid, root.objectID == after.objectID else {
                throw CommandFailure(.preconditionChanged, "Application identity changed during AX observation; no tree returned.", inputSent: .none)
            }
            if let selectedDisplay {
                stage = "selection-recheck"
                let selectedAfter = try session.foregroundProcess(selectedDisplay)
                guard selectedAfter.pid == selectedPID else { throw CommandFailure(.preconditionChanged, "\(platform.capitalizedSelectionSubject) AX process changed during observation; no tree returned.", inputSent: .none) }
                stage = "display-recheck"
                guard try display() == selectedDisplay else { throw CommandFailure(.preconditionChanged, "Display geometry/orientation changed during observation; no tree returned.", inputSent: .none) }
            }
            try Task.checkCancellation()
            let cleanup = Cleanup(session.close())
            try Task.checkCancellation()
            return try JSONEncoder().encode(Observation(platform: platform, device: device, resolvedCoreDeviceUUID: resolved,
                application: Application(pid: selectedPID, selection: selection,
                                         frontmostPid: pid == nil ? (session as? AccessibilitySession)?.lastFrontmostPid : nil,
                                         frontmostFillsDisplay: pid == nil ? (session as? AccessibilitySession)?.lastFrontmostFills : nil,
                                         frontmostRootUnread: pid == nil ? (session as? AccessibilitySession)?.lastFrontmostRootUnread : nil,
                                         frontmostOnDisplay: pid == nil ? (session as? AccessibilitySession)?.lastFrontmostOnDisplay : nil),
                display: reportedDisplay, displayUnavailable: displayUnavailable,
                windowConfirmed: session.windowConfirmed(pid: selectedPID),
                window: (session as? AccessibilitySession)?.window(pid: selectedPID)
                    ?? reportedDisplay.flatMap { ApplicationWindow.unnoticed(root: nodes.first, display: $0) },
                nodes: nodes, maxNodes: maxNodes,
                truncation: bounded.truncation, cleanup: cleanup))
        } catch {
            let cleanup = Cleanup(session.close())
            if error is CancellationError { throw error }
            // A tree only reads, so nothing was sent whatever failed.
            let at = stage.map { " AX tree stage=\($0)." } ?? ""
            throw CommandFailure("\(platform.failurePrefix) tree failed: \(CommandFailure.sentence("\(error)"))\(at) Subscription cleanup: \(cleanup.subscriptionStop); confirmed=\(cleanup.confirmed).", wrapping: error).noInputSent()
        }
    }

    /// What `capture` is given when its caller has no display query (unit
    /// tests): a foreground tree refuses, a `--pid` tree reports no display.
    struct NoDisplayQuery: Error {}

    /// One front check's answer. The selected process is the launched one,
    /// or, where the selection can land on a process another one shows (a
    /// device's display-centre hit, a simulator's centre hit when it reports
    /// no frontmost application), a process whose snapshot is rooted at the
    /// launched process's remote element: the tree's hosted-process rule.
    private static func front(launched: Int32, selected: Int32, selection: String, session: any AccessibilityExchange,
                              stage: inout String?) throws -> Data {
        var hostedBy: Int32?
        let byHit = session.platform.backend == AccessibilityPlatform.physical.backend
            || (session as? SimulatorAccessibilitySession)?.selections.last == "centre-hit"
        if selected != launched, byHit {
            stage = "application"
            let root = try session.application(pid: selected)
            stage = "snapshot"
            let nodes = try AccessibilitySnapshot.normalize(session.snapshot(root), root: root, maxNodes: 1, truncating: true,
                                                            unreadVisibility: true).nodes
            if let host = nodes.first, host.externalProcessReference == true, host.processIdentifier == launched { hostedBy = launched }
        }
        try Task.checkCancellation()
        let cleanup = Cleanup(session.close())
        var front: [String: Any] = ["launchedPid": Int(launched), "inFront": selected == launched || hostedBy != nil]
        if let hostedBy { front["hostedBy"] = Int(hostedBy) }
        let result: [String: Any] = ["backend": session.platform.backend, "operation": "front-check", "readOnly": true,
            "application": ["pid": Int(selected), "selection": selection], "front": front,
            "cleanup": try JSONSerialization.jsonObject(with: JSONEncoder().encode(cleanup))]
        return try ReceiptSeconds.data(result)
    }

    /// The application's focused element (attribute 19), or nil when it
    /// answers with none. One read-only request.
    static func focusedElement(of root: AccessibilityRequest.Token, session: any AccessibilityExchange) throws -> AccessibilityRequest.Token? {
        let attribute = AccessibilityRequest.focusedElementAttribute
        guard case .dictionary(let fields) = try session.attributes([attribute], of: root) else {
            throw CommandFailure(.transportFailed, "The focused-element answer is not a dictionary.", inputSent: .none)
        }
        guard let value = fields[String(attribute)], value != .null else { return nil }
        return try AccessibilityResponse.token(value)
    }

    private struct Application: Encodable {
        let pid: Int32
        let selection: String
        /// Without `--pid` on a phone or iPad: the PID the device named
        /// frontmost (absent when it named none), and whether its root
        /// filled the display when another process answered the centre, with
        /// why its root could not be read when it could not (it then counts
        /// as filling the display), and, when it did not fill it, whether a
        /// hit test on the display reached it (false: the centre process
        /// was selected).
        var frontmostPid: Int32?
        var frontmostFillsDisplay: Bool?
        var frontmostRootUnread: String?
        var frontmostOnDisplay: Bool?
    }

    struct Cleanup: Encodable {
        let subscriptionStop: String
        let confirmed: Bool
        var diagnostic: String?
        init(_ outcome: AccessibilitySession.Cleanup) {
            switch outcome {
            case .notSubscribed: subscriptionStop = "not-subscribed"; confirmed = false
            case .stopAcknowledged: subscriptionStop = "acknowledged"; confirmed = true
            case .unconfirmed(let reason): subscriptionStop = "unconfirmed"; confirmed = false; diagnostic = reason
            case .notApplicable: subscriptionStop = "not-applicable"; confirmed = true
            }
        }
    }

    private struct Observation: Encodable {
        let platform: AccessibilityPlatform
        let format = "accessibility-tree"
        let schemaVersion = 1
        var backend: String { platform.backend }
        let parsedHierarchy = true
        let experimental = true
        let device: String
        let resolvedCoreDeviceUUID: String
        let application: Application
        let display: AccessibilityDisplay?
        /// A `--pid` tree's display read that failed: why. Nil otherwise.
        let displayUnavailable: String?
        /// An application in a window smaller than the display: placed by
        /// the device session's hit tests (`WindowPlace`), or not, and why
        /// (`ApplicationWindow.unnoticed` for a `--pid` tree, which reads no
        /// display before its snapshot); nil otherwise. Written as
        /// `applicationWindows`, the key a simulator's tree uses, so
        /// `slider`'s refusal reads both.
        /// Whether the place is an earlier command's measurement that this
        /// one's hit tests found unchanged (`WindowPlace.confirms`).
        var windowConfirmed = false
        let window: ApplicationWindow?
        var deviceAPIVersion: Int? { platform.deviceAPIVersion }
        let snapshotId = UUID().uuidString
        let nodes: [AccessibilitySnapshot.Node]
        /// The bound `tree` was given; nil for a read that is whole or refused.
        let maxNodes: Int?
        let truncation: AccessibilitySnapshot.Truncation?
        let atomic = false
        let rootStabilityScope = "application-identity"
        let referenceScope = "snapshot-local-paths"
        let coordinateSpace = "device-logical-points"
        let cleanup: Cleanup
        var limitations: [String] { [
            application.selection == "explicit-pid" ? "Explicit PID may identify a background app. Foreground/display selection is not checked." :
                platform.treeSelectionLimitation,
            "Root identity is checked twice; descendants can change. This is not an atomic snapshot or every UIView.",
            "Snapshot-local path IDs are not reusable action handles. Device caps and offscreen completeness are not independently verified.",
            platform.cleanupLimitation
        ] }
        var nodeCount: Int { nodes.count }

        struct Key: CodingKey {
            let stringValue: String
            var intValue: Int? { nil }
            init(_ value: String) { stringValue = value }
            init?(stringValue: String) { self.stringValue = stringValue }
            init?(intValue: Int) { nil }
        }

        func encode(to encoder: any Encoder) throws {
            var container = encoder.container(keyedBy: Key.self)
            try container.encode(format, forKey: Key("format"))
            try container.encode(schemaVersion, forKey: Key("schemaVersion"))
            try container.encode(backend, forKey: Key("backend"))
            try container.encode(parsedHierarchy, forKey: Key("parsedHierarchy"))
            try container.encode(experimental, forKey: Key("experimental"))
            try container.encode(device, forKey: Key("device"))
            try container.encode(resolvedCoreDeviceUUID, forKey: Key(platform.resolvedKey))
            try container.encode(application, forKey: Key("application"))
            try container.encodeIfPresent(display, forKey: Key("display"))
            try container.encodeIfPresent(displayUnavailable, forKey: Key("displayUnavailable"))
            if case .unplaced(let reason)? = window {
                var windows = container.nestedContainer(keyedBy: Key.self, forKey: Key("applicationWindows"))
                var entry = windows.nestedContainer(keyedBy: Key.self, forKey: Key(String(application.pid)))
                try entry.encode(false, forKey: Key("placed"))
                try entry.encode(reason, forKey: Key("reason"))
                try entry.encode("The application is in a window whose place on the screen was not read: its elements' frames are in the window's own coordinates, not on the screen. press, set-value, scroll, slider and press --tap-if-hidden are refused there before any input; make the application full screen first. " + ApplicationWindow.recoveryText, forKey: Key("note"))
            } else if case .placed(let frame)? = window {
                var windows = container.nestedContainer(keyedBy: Key.self, forKey: Key("applicationWindows"))
                var entry = windows.nestedContainer(keyedBy: Key.self, forKey: Key(String(application.pid)))
                try entry.encode(true, forKey: Key("placed"))
                try entry.encode(["x": frame.x, "y": frame.y, "width": frame.width, "height": frame.height], forKey: Key("frame"))
                try entry.encode("hit-tests", forKey: Key("placedBy"))
                if windowConfirmed {
                    try entry.encode(true, forKey: Key("confirmed"))
                    try entry.encode(ApplicationWindow.confirmedNote, forKey: Key("note"))
                }
            }
            try container.encodeIfPresent(deviceAPIVersion, forKey: Key("deviceAPIVersion"))
            try container.encode(snapshotId, forKey: Key("snapshotId"))
            try container.encode(nodes, forKey: Key("nodes"))
            try container.encode(nodeCount, forKey: Key("nodeCount"))
            try container.encodeIfPresent(maxNodes, forKey: Key("maxNodes"))
            try container.encode(truncation != nil, forKey: Key("truncated"))
            try container.encodeIfPresent(truncation, forKey: Key("truncation"))
            try container.encode(atomic, forKey: Key("atomic"))
            try container.encode(rootStabilityScope, forKey: Key("rootStabilityScope"))
            try container.encode(referenceScope, forKey: Key("referenceScope"))
            try container.encode(coordinateSpace, forKey: Key("coordinateSpace"))
            try container.encode(cleanup, forKey: Key("cleanup"))
            try container.encode(limitations, forKey: Key("limitations"))
        }
    }
}
