import Foundation

/// The text `type`, `set-value` and `fill` enter: their argument, or a file
/// named by `--text-file` (`-` for standard input), so that a password need
/// not be on a command line, where the process list and a transcript show it.
///
/// Text read from a file is concealed: a refusal names a character by its
/// position only, and a read-back never echoes the field's value.
enum TextInput {
    static let option = "--text-file"
    /// More than any command takes (`set-value` takes 65536 UTF-8 bytes); the
    /// command's own limit then refuses what is too long.
    static let maximumBytes = 1 << 20

    /// Whether `--text-file -` may read standard input: only a command line
    /// parsed for this process on its own, never a batch step or an MCP call,
    /// whose standard input is the protocol.
    @TaskLocal static var standardInputAllowed = false
    /// Set while a request whose text came from a file runs.
    @TaskLocal static var concealed = false
    /// Whether any text was read from a file during one parse, a batch's
    /// steps included.
    @TaskLocal static var usage: Usage?

    final class Usage: @unchecked Sendable {
        private let lock = NSLock()
        private var read = false
        func mark() { lock.withLock { read = true } }
        var fromFile: Bool { lock.withLock { read } }
    }

    /// True while a request with text from a file is built or run.
    static var concealing: Bool { concealed || usage?.fromFile == true }

    /// The command's text: exactly one of the argument and `--text-file`.
    static func resolve(_ argument: String?, file: String?) throws -> String {
        switch (argument, file) {
        case (let text?, nil): return text
        case (nil, let path?):
            usage?.mark()
            return try read(path)
        case (nil, nil): throw CommandFailure.usage("Give the text as an argument, or with \(option) <path> (- for standard input).")
        case (.some, .some): throw CommandFailure.usage("Give the text as an argument or with \(option), not both.")
        }
    }

    /// The file's UTF-8 text without one trailing line ending, which `echo`
    /// and `security find-generic-password -w` add and which would otherwise
    /// be typed as Return. Messages name the path, never the contents.
    static func read(_ path: String) throws -> String {
        let data: Data
        if path == "-" {
            guard standardInputAllowed else {
                throw CommandFailure.usage("\(option) - reads standard input, which only a command run on its own has: in a batch step or an MCP call, name a file.")
            }
            data = try bounded(FileHandle.standardInput, path: "standard input")
        } else {
            guard let handle = FileHandle(forReadingAtPath: path) else {
                throw CommandFailure.usage("\(option): cannot read \(path).")
            }
            defer { try? handle.close() }
            data = try bounded(handle, path: path)
        }
        let source = path == "-" ? "standard input" : path
        guard var text = String(data: data, encoding: .utf8) else {
            throw CommandFailure.usage("\(option): \(source) is not UTF-8 text.")
        }
        // "\r\n" is one Character in Swift, so each ending is one removal.
        if text.hasSuffix("\r\n") || text.hasSuffix("\n") { text.removeLast() }
        guard !text.isEmpty else { throw CommandFailure.usage("\(option): \(source) holds no text.") }
        return text
    }

    private static func bounded(_ handle: FileHandle, path: String) throws -> Data {
        var data = Data()
        do {
            while data.count <= maximumBytes, let chunk = try handle.read(upToCount: maximumBytes + 1 - data.count), !chunk.isEmpty {
                data.append(chunk)
            }
        } catch {
            throw CommandFailure.usage("\(option): cannot read \(path).")
        }
        guard data.count <= maximumBytes else {
            throw CommandFailure.usage("\(option): \(path) holds more than \(maximumBytes) bytes.")
        }
        return data
    }
}
