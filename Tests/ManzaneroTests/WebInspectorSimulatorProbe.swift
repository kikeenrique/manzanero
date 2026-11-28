import Foundation
import MCP
import Testing
@testable import Manzanero

/// Opt-in check of `web pages` and `web read` against a booted simulator's
/// own `webinspectord`, through the MCP tools `list_web_pages` and
/// `read_web_page` in process (their mapping, the command service and the
/// client). Reads only. Enabled by MANZANERO_WEBINSPECTOR_SIMULATOR, the
/// simulator's UUID; MANZANERO_WEBINSPECTOR_BUNDLE names an application with
/// exactly one page to read (none: listing only). Results go to stderr.
/// docs/guides/web-pages.md; the route's research is
/// docs/archive/web-inspection-research.md.
struct WebInspectorSimulatorProbeTests {
    @Test(.enabled(if: ProcessInfo.processInfo.environment["MANZANERO_WEBINSPECTOR_SIMULATOR"] != nil),
          .timeLimit(.minutes(1)))
    func theToolsListAndReadThePages() async throws {
        let environment = ProcessInfo.processInfo.environment
        let simulator = try #require(environment["MANZANERO_WEBINSPECTOR_SIMULATOR"])
        let service = CommandService()
        func call(_ name: String, _ arguments: [String: Value]) async throws -> [String: Any] {
            let result = try await MCPTools.call(name: name, arguments: arguments) { try await service.run($0) }
            let text = result.content.compactMap { if case .text(let text, _, _) = $0 { text } else { nil } }.joined()
            FileHandle.standardError.write(Data("== \(name)\n\(text)\n".utf8))
            #expect(result.isError != true, "\(name): \(text.prefix(300))")
            return try #require(try JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any])
        }
        let listing = try await call("list_web_pages", ["device": .string(simulator)])
        #expect(listing["operation"] as? String == WebPagesCommand.operation)
        guard let bundle = environment["MANZANERO_WEBINSPECTOR_BUNDLE"] else { return }
        let read = try await call("read_web_page", ["device": .string(simulator), "application": .string(bundle)])
        #expect(read["readyState"] as? String != nil && read["text"] as? String != nil)
    }
}
