import Foundation
import MCP
import Testing
@testable import Manzanero

struct ClipboardWriteTests {
    let simulator = "11111111-2222-3333-4444-555555555555"
    let device = "00008110-000A11112222801E"

    private func write(_ arguments: [String]) throws -> ClipboardWriteCommand {
        guard case .clipboardWrite(let write) = try request(arguments) else {
            throw CommandFailure.usage("not a clipboard write")
        }
        return write
    }

    @Test func withoutOptionsClipboardStillReads() throws {
        guard case .tool(let tool) = try request(["clipboard", "--simulator", simulator]) else {
            Issue.record("clipboard without options is not a read"); return
        }
        #expect(tool.operation == "clipboard")
        #expect(try request(["clipboard", "--simulator", simulator]).isReadOnly)
    }

    /// The text goes on standard input: the command line never carries it.
    @Test func setWritesThroughDevicectlStandardInput() throws {
        let write = try write(["clipboard", "--set", "héllo wörld", "--simulator", simulator])
        #expect(write.text == "héllo wörld")
        #expect(write.command.arguments == ["devicectl", "device", "pasteboard", "copy", "--device", simulator, "--timeout", "30",
                                            "--quiet", "--json-output", "-"])
        #expect(!write.command.arguments.contains { $0.contains("héllo") })
        #expect(try !request(["clipboard", "--set", "x", "--simulator", simulator]).isReadOnly)
        // A device takes the same route.
        #expect(try self.write(["clipboard", "--set=-dash", "--device", device]).text == "-dash")
    }

    @Test func refusesEmptyNulBothAndTooLong() {
        for arguments in [["clipboard", "--set=", "--simulator", simulator],
                          ["clipboard", "--set", "a\u{0}b", "--simulator", simulator],
                          ["clipboard", "--set", "a", "--text-file", "x.txt", "--simulator", simulator]] {
            #expect(throws: CommandFailure.self, "\(arguments)") { try request(arguments) }
        }
        #expect(throws: CommandFailure.self) {
            try ClipboardWriteCommand(Target(platform: .simulator, identifier: simulator), text: String(repeating: "a", count: ClipboardWriteCommand.maximumBytes + 1))
        }
    }

    /// The receipt and the plan give sizes, never the text.
    @Test func receiptAndPlanCarryTheSizeOnly() throws {
        let secret = "s3cret-ñ-✓"
        let write = try ClipboardWriteCommand(Target(platform: .simulator, identifier: simulator), text: secret)
        var sent: (DeviceCommand, Data)?
        let output = try write.execute { command, data in
            sent = (command, data)
            return Data(#"{"info":{"outcome":"success"},"result":{}}"#.utf8)
        }
        #expect(sent?.1 == Data(secret.utf8))
        let receipt = String(decoding: output.data, as: UTF8.self)
        #expect(!receipt.contains("s3cret"))
        let object = try #require(JSONSerialization.jsonObject(with: output.data) as? [String: Any])
        let size = try #require(object["text"] as? [String: Any])
        #expect(size["bytes"] as? Int == secret.utf8.count && size["characters"] as? Int == secret.count)
        #expect(object["status"] as? String == "written")
        let plan = try JSONSerialization.data(withJSONObject: write.plan())
        #expect(!String(decoding: plan, as: UTF8.self).contains("s3cret"))
    }

    @Test func anUnconfirmedWriteSaysTheClipboardMayHaveChanged() throws {
        let write = try ClipboardWriteCommand(Target(platform: .simulator, identifier: simulator), text: "x")
        do {
            _ = try write.execute { _, _ in Data(#"{"info":{"outcome":"failed"}}"#.utf8) }
            Issue.record("An unconfirmed write was accepted")
        } catch let failure as CommandFailure {
            #expect(failure.inputSent == .possible && failure.description.contains("may have changed"))
        }
    }

    @Test func textFromAFileIsReadAndConcealed() throws {
        let file = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("tmp/clipboard-text-\(UUID().uuidString).txt")
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("from a file\n".utf8).write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        let invocation = try CLI.invocation(["clipboard", "--text-file", file.path, "--simulator", simulator])
        guard case .clipboardWrite(let write) = invocation.request else { Issue.record("not a write"); return }
        #expect(write.text == "from a file" && invocation.concealsText)
    }

    @Test func aBatchStepAndADryRun() async throws {
        guard case .batch(let batch) = try request(["batch", #"[["clipboard","--set","abc"],["clipboard"]]"#, "--simulator", simulator]) else {
            Issue.record("not a batch"); return
        }
        #expect(batch.requests.count == 2)
        let service = CommandService(readinessQuery: { _ in Issue.record("Dry run queried a device"); return Data() })
        let plan = try await service.run(["clipboard", "--set", "abc", "--simulator", simulator], dryRun: true)
        let object = try #require(JSONSerialization.jsonObject(with: plan.data) as? [String: Any])
        #expect(object["action"] as? String == "set" && (object["text"] as? [String: Any])?["bytes"] as? Int == 3)
    }

    @Test func mcpWriteToolIsNotReadOnlyAndNeverReads() throws {
        let tool = try #require(MCPTools.definitions.first { $0.name == "write_clipboard" })
        #expect(!tool.readOnly)
        let base: [String: Value] = ["platform": "simulator", "device": .string(simulator)]
        #expect(try tool.command(base.merging(["text": "-x"]) { $1 }) == ["clipboard", "--simulator=\(simulator)", "--set=-x"])
        #expect(try tool.command(base.merging(["text_file": "a.txt"]) { $1 }) == ["clipboard", "--simulator=\(simulator)", "--text-file=a.txt"])
        // With neither field the call is refused, not turned into a read.
        let empty = try tool.command(base)
        #expect(throws: CommandFailure.self) { try CLI.invocation(empty) }
    }
}
