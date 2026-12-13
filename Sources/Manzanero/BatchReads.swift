import Foundation

/// What a physical `batch` asks Apple's `devicectl` once instead of once per
/// step (the human owner's decision of 2026-12-08, after a step in a split
/// view pane on the iPhone Duo was measured at 10 s over Wi-Fi, half of it
/// five `devicectl` calls of about a second each):
///
/// - the device's details, read by the first step and kept for the rest;
/// - its displays, read by the first step that needs them and kept, then
///   read once more when the batch ends and compared (`displayChanged`);
/// - its lock state, read once after the last step, for the batch's receipt
///   (`passcodeRequired`, `lockNote`) and not for each input's.
///
/// So inside a batch a step does not see a display that turned or went off
/// since the first step: its hit tests and the device's own refusals are
/// what stop it then, and the batch's receipt says the display changed. A
/// command outside a batch reads everything itself, as before.
final class BatchReads: @unchecked Sendable {
    @TaskLocal static var current: BatchReads?

    private let lock = NSLock()
    private var details: [String: Data] = [:]
    private var displays: [[String]: Data] = [:]
    private var firstDisplays: (plan: DeviceCommand, data: Data)?
    private var inputDevice: String?

    static func isDisplays(_ plan: DeviceCommand) -> Bool {
        plan.arguments.starts(with: ["devicectl", "device", "info", "displays"])
    }

    func details(for device: String) -> Data? {
        lock.withLock {
            if details[device] != nil { servedKeptDetails = true }
            return details[device]
        }
    }
    func keep(details data: Data, for device: String) { lock.withLock { details[device] = data } }
    func displays(_ plan: DeviceCommand) -> Data? { lock.withLock { displays[plan.arguments] } }
    func keep(displays data: Data, for plan: DeviceCommand) {
        lock.withLock {
            displays[plan.arguments] = data
            if firstDisplays == nil { firstDisplays = (plan, data) }
        }
    }
    func noteInput(uuid: String) { lock.withLock { inputDevice = uuid } }

    /// Frontmost applications the grid's hit tests did not reach on the
    /// display (`AccessibilitySession.foregroundProcess`), kept while the
    /// batch's steps are input and accessibility steps: a step of another
    /// kind (a launch, a URL) can bring one onto the display, and forgets them.
    private var offDisplay: Set<Int32> = []
    func frontmostOffDisplay(_ pid: Int32) -> Bool { lock.withLock { offDisplay.contains(pid) } }
    func noteFrontmostOffDisplay(_ pid: Int32) { lock.withLock { _ = offDisplay.insert(pid) } }
    func forgetFrontmost() { lock.withLock { offDisplay.removeAll() } }

    /// Whether this step was given the details an earlier step read, and
    /// dropping them: the tunnel's address is in the details, and a tunnel
    /// replaced during the batch makes the kept ones wrong
    /// (`NativeTunnelAssertion.addressChanged`). The batch then runs that
    /// step once more with fresh details; nothing had been sent.
    private var servedKeptDetails = false
    func beginStep() { lock.withLock { servedKeptDetails = false } }
    func dropDetailsIfServed() -> Bool {
        lock.withLock {
            guard servedKeptDetails else { return false }
            servedKeptDetails = false
            details.removeAll()
            return true
        }
    }

    /// The fields the batch's receipt gets when it ends: the lock state
    /// after its inputs, and whether the displays read again differ from
    /// the ones its steps used (null when the second read failed).
    func closing(query: (DeviceCommand) throws -> Data) -> [String: Any] {
        let (first, device) = lock.withLock { (firstDisplays, inputDevice) }
        var fields: [String: Any] = [:]
        if let first {
            let before = Self.displayFacts(first.data)
            let again: NSObject?
            do { again = Self.displayFacts(try query(first.plan)) }
            // An Apple TV that does not report its display (`AssumedDisplay`)
            // refuses the second read as it refused the first: the same
            // assumed display, so nothing changed that could be read.
            catch where AssumedDisplay.isAssumed(first.data) && AssumedDisplay.isCapabilityRefusal(error) { again = before }
            catch { again = nil }
            fields["displayChanged"] = again.flatMap { after in before.map { $0 != after as NSObject } } .map { $0 as Any } ?? NSNull()
            fields["displayNote"] = "The displays were read once, by the first step that needed them, and every step used that read; displayChanged compares it with a read made when the batch ended (orientation, size, power). When it is true, look at the screen before trusting the steps after the change."
        }
        if let device,
           let annotated = (try? JSONSerialization.jsonObject(with: DeviceUIReadiness.annotateInput(Data("{}".utf8), uuid: device, query: query))) as? [String: Any] {
            fields.merge(annotated) { _, new in new }
        }
        return fields
    }

    /// The displays of a reply, without the fields that change between two
    /// reads of an unchanged device.
    private static func displayFacts(_ data: Data) -> NSObject? {
        guard let reply = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let result = reply["result"] as? [String: Any], let displays = result["displays"] as? NSObject else { return nil }
        return displays
    }
}
