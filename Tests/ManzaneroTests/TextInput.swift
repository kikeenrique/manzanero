import Foundation
import Testing
@testable import Manzanero

/// `--text-file` on `type`, `set-value` and `fill`, and the MCP `text_file`
/// field: the text off the command line, and never echoed once read from a file.
struct TextInputTests {
    static let device = "00008110-000A11112222801E"

    /// A file under ./tmp holding these bytes; removed by the caller.
    static func file(_ bytes: String) throws -> String {
        let directory = URL(fileURLWithPath: "tmp/text-input-tests", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent(UUID().uuidString)
        try Data(bytes.utf8).write(to: url)
        return url.path
    }

    static func usageMessage(_ body: () throws -> Any) -> String? {
        do { _ = try body(); return nil } catch let failure as CommandFailure { return failure.description } catch { return "\(error)" }
    }

    @Test func aFileGivesTheTextWithoutOneTrailingLineEnding() throws {
        for (bytes, expected) in [("hunter2\n", "hunter2"), ("hunter2\r\n", "hunter2"), ("two\n\n", "two\n"), ("plain", "plain")] {
            let path = try Self.file(bytes)
            defer { try? FileManager.default.removeItem(atPath: path) }
            let invocation = try CLI.invocation(["type", "--text-file", path, "--device", Self.device])
            #expect(invocation.request == (try CommandRequest.input(Target(platform: .physical, identifier: Self.device), "type", [expected, "us"])))
            #expect(invocation.concealsText)
        }
    }

    @Test func setValueAndFillTakeTheFileToo() throws {
        let path = try Self.file("s3cret\n")
        defer { try? FileManager.default.removeItem(atPath: path) }
        let fromFile = try CLI.invocation(["set-value", "--id", "f", "--text-file", path, "--device", Self.device])
        let fromArgument = try CLI.invocation(["set-value", "--id", "f", "s3cret", "--device", Self.device])
        #expect(fromFile.request == fromArgument.request && fromFile.concealsText && !fromArgument.concealsText)
        let fill = try CLI.invocation(["fill", "--id", "f", "--text-file", path, "--device", Self.device])
        let plain = try CLI.invocation(["fill", "--id", "f", "s3cret", "--device", Self.device])
        #expect(fill.request == plain.request && fill.concealsText)
    }

    @Test func exactlyOneSourceIsAccepted() throws {
        let path = try Self.file("x")
        defer { try? FileManager.default.removeItem(atPath: path) }
        #expect(Self.usageMessage { try CLI.invocation(["type", "x", "--text-file", path, "--device", Self.device]) }?.contains("not both") == true)
        #expect(Self.usageMessage { try CLI.invocation(["type", "--device", Self.device]) }?.contains("--text-file <path>") == true)
        #expect(Self.usageMessage { try CLI.invocation(["type", "--text-file", "tmp/text-input-tests/missing", "--device", Self.device]) }?
            .contains("cannot read tmp/text-input-tests/missing") == true)
        let empty = try Self.file("\n")
        defer { try? FileManager.default.removeItem(atPath: empty) }
        #expect(Self.usageMessage { try CLI.invocation(["type", "--text-file", empty, "--device", Self.device]) }?.contains("holds no text") == true)
    }

    /// Standard input belongs to a command line on its own: a batch step and
    /// an MCP call (whose standard input is the protocol) are refused.
    @Test func standardInputOnlyOnACommandLineOfItsOwn() throws {
        let refused = Self.usageMessage { try CLI.invocation(["type", "--text-file", "-", "--device", Self.device]) }
        #expect(refused?.contains("only a command run on its own") == true)
        let batch = Self.usageMessage {
            try CLI.parse(["batch", #"[["type","--text-file","-"]]"#, "--device", Self.device], environment: [:], standardInput: true)
        }
        #expect(batch?.contains("only a command run on its own") == true)
    }

    @Test func aRefusalNamesNoCharacterOfTextFromAFile() throws {
        let path = try Self.file("pw😀x")
        defer { try? FileManager.default.removeItem(atPath: path) }
        let concealed = Self.usageMessage { try CLI.invocation(["type", "--text-file", path, "--device", Self.device]) }
        #expect(concealed?.contains("cannot type a character, character 3") == true)
        #expect(concealed?.contains("😀") == false && concealed?.contains("1F600") == false)
        let shown = Self.usageMessage { try CLI.invocation(["type", "pw😀x", "--device", Self.device]) }
        #expect(shown?.contains("U+1F600") == true)
    }

    @Test func fillEchoesNoReadBackOfTextFromAFile() throws {
        let fill = try FillCommandTests.fill(["--keys", "--id", "f", "hullo", "--device", Self.device])
        #expect(fill.compare("hello", handle: "h")["readBackValue"] as? String == "hello")
        let concealed = TextInput.$concealed.withValue(true) { fill.compare("hello", handle: "h") }
        #expect(concealed["readBackValue"] == nil && concealed["valueMatches"] as? Bool == false)
    }

    @Test func mcpToolsTakeAFileInsteadOfTheText() throws {
        let type = try #require(MCPTools.definitions.first { $0.name == "type_text" })
        #expect(try type.command(["device": "fixture", "text_file": "secret.txt"]) == ["type", "--device=fixture", "--text-file=secret.txt"])
        #expect(try type.command(["device": "fixture", "text": "hi"]) == ["type", "--device=fixture", "--", "hi"])
        let setValue = try #require(MCPTools.definitions.first { $0.name == "set_element_value" })
        #expect(try setValue.command(["device": "fixture", "by": "identifier", "text": "f", "text_file": "secret.txt"])
            == ["set-value", "--device=fixture", "--id=f", "--text-file=secret.txt"])
        let fill = try #require(MCPTools.definitions.first { $0.name == "fill_element" })
        #expect(try fill.command(["device": "fixture", "by": "identifier", "text": "f", "text_file": "secret.txt"])
            == ["fill", "--device=fixture", "--id=f", "--text-file=secret.txt"])
        for tool in [type, setValue, fill] {
            let schema = try #require(tool.tool.inputSchema.objectValue)
            let required = Set((schema["required"]?.arrayValue ?? []).compactMap(\.stringValue))
            #expect(!required.contains("value") && !required.contains("text_file") && (tool.name != "type_text" || !required.contains("text")))
        }
    }
}
