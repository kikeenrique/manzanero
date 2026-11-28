import AppleDeviceBridge
import Darwin
import Foundation

/// The device's diagnostics relay (`com.apple.mobile.diagnostics_relay`,
/// `….shim.remote` in its service directory), reached through Apple's
/// MobileDevice framework over the Mac's own `remoted`
/// (`ADCOpenDiagnosticsRelay`), so this process opens no service directory
/// connection of its own (docs/internals/transport.md#the-cost-of-this-route).
///
/// The same service also accepts `Restart`, `Shutdown` and `Sleep`. This type
/// therefore sends it exactly one request, `powerSourceRequest`, a constant:
/// nothing a caller passes reaches the service, and the only method that
/// writes to it, `readPowerSource()`, takes no argument. The request's form
/// (`Request`, `EntryClass`) and the reply's (`Status`, `Diagnostics`,
/// `IORegistry`) were read from the reference projects named in
/// docs/internals/dependencies.md; the framing, a property list behind a
/// 4-byte big-endian length, is the lockdown framing the log relay uses.
final class DiagnosticsRelay {
    /// The service, as receipts and plans name it. The bridge opens it by
    /// its own constant (`ADCOpenDiagnosticsRelay` takes no service name).
    static let service = "com.apple.mobile.diagnostics_relay"
    /// The one request this tool ever sends the service: the IORegistry entry
    /// of class `IOPMPowerSource`. Do not add another, nor a parameter.
    static let powerSourceRequest: [String: String] = ["Request": "IORegistry", "EntryClass": "IOPMPowerSource"]
    /// Its bytes on the wire, length prefix included.
    static let powerSourceRequestFrame: Data = {
        let body = try! PropertyListSerialization.data(fromPropertyList: powerSourceRequest, format: .xml, options: 0)
        var length = UInt32(body.count).bigEndian
        return Data(bytes: &length, count: 4) + body
    }()
    /// A reply's length comes from the wire; nothing longer is allocated.
    static let maximumReplyBytes = 8 * 1024 * 1024
    static let defaultTimeout: Duration = .seconds(15)

    private var descriptor: Int32
    private var owner: UnsafeMutableRawPointer?
    private let timeout: Duration

    /// Opens the service for the device `remoted` knows by `identifier` (from
    /// `remotectl dumpstate`, which contacts no device).
    convenience init(identifier: String, timeout: Duration = DiagnosticsRelay.defaultTimeout) throws {
        var descriptor: Int32 = -1
        var handle: UnsafeMutableRawPointer?
        var error = [CChar](repeating: 0, count: 1024)
        guard ADCOpenDiagnosticsRelay(identifier, &descriptor, &handle, &error, error.count) == 0, let handle, descriptor >= 0 else {
            throw CommandFailure(.deviceNotReady, String(decoding: error.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self), inputSent: .none)
        }
        self.init(taking: descriptor, owner: handle, timeout: timeout)
    }

    /// Takes ownership of a stream already open to the service (or, in tests,
    /// to a scripted one).
    init(taking descriptor: Int32, owner: UnsafeMutableRawPointer? = nil, timeout: Duration = DiagnosticsRelay.defaultTimeout) {
        self.descriptor = descriptor
        self.owner = owner
        self.timeout = timeout
        var on: Int32 = 1
        setsockopt(descriptor, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
    }

    deinit { close() }

    /// Closes the stream, then the service connection behind it. Idempotent.
    func close() {
        if descriptor >= 0 { Darwin.close(descriptor) }
        descriptor = -1
        if let owner { ADCReleaseDiagnosticsRelay(owner) }
        owner = nil
    }

    /// Sends `powerSourceRequest`, reads its one reply and closes the
    /// connection, on every path. The reply is returned as the device sent
    /// it, a dictionary.
    func readPowerSource() throws -> [String: Any] {
        defer { close() }
        let deadline = ContinuousClock.now + timeout
        try write(Self.powerSourceRequestFrame, deadline: deadline)
        let length = try read(4, deadline: deadline).reduce(0) { $0 << 8 | Int($1) }
        guard (1...Self.maximumReplyBytes).contains(length) else {
            throw CommandFailure(.transportFailed, "The diagnostics relay's reply length \(length) is out of bounds; it was not read.", inputSent: .none)
        }
        let body = try read(length, deadline: deadline)
        guard let reply = try? PropertyListSerialization.propertyList(from: body, format: nil) as? [String: Any] else {
            throw CommandFailure(.transportFailed, "The diagnostics relay's reply is not a property-list dictionary.", inputSent: .none)
        }
        return reply
    }

    private func wait(_ events: Int16, deadline: ContinuousClock.Instant) throws {
        while true {
            let left = deadline - ContinuousClock.now
            guard left > .zero else {
                throw CommandFailure(.timeout, "The diagnostics relay did not answer within \(timeout); the connection was closed.", inputSent: .none)
            }
            var event = pollfd(fd: descriptor, events: events, revents: 0)
            let milliseconds = Int32(min(250, max(1, left.components.seconds * 1000 + left.components.attoseconds / 1_000_000_000_000_000)))
            let ready = poll(&event, 1, milliseconds)
            if ready > 0 { return }
            if ready == 0 || errno == EINTR { continue }
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
    }

    private func write(_ data: Data, deadline: ContinuousClock.Instant) throws {
        guard descriptor >= 0 else { throw closedFailure }
        var sent = 0
        try data.withUnsafeBytes { bytes in
            while sent < data.count {
                try wait(Int16(POLLOUT), deadline: deadline)
                let wrote = Darwin.write(descriptor, bytes.baseAddress! + sent, data.count - sent)
                if wrote < 0, errno == EINTR || errno == EAGAIN { continue }
                guard wrote > 0 else { throw closedFailure }
                sent += wrote
            }
        }
    }

    private func read(_ count: Int, deadline: ContinuousClock.Instant) throws -> Data {
        guard descriptor >= 0 else { throw closedFailure }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: min(max(count, 1), 65536))
        while data.count < count {
            try wait(Int16(POLLIN), deadline: deadline)
            let got = Darwin.read(descriptor, &buffer, min(buffer.count, count - data.count))
            if got < 0, errno == EINTR || errno == EAGAIN { continue }
            guard got > 0 else { throw closedFailure }
            data.append(contentsOf: buffer[0..<got])
        }
        return data
    }

    private var closedFailure: CommandFailure {
        CommandFailure(.transportFailed, "The diagnostics relay closed the connection before its reply was complete.", inputSent: .none)
    }
}
