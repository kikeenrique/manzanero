import Foundation
import Testing
@testable import Manzanero

/// The MCP server's instructions name tools; each must be one the server offers.
struct MCPServerInstructionsTests {
    @Test func everyToolNamedIsOffered() throws {
        let offered = Set(MCPTools.definitions.map(\.name))
        let named = try NSRegularExpression(pattern: #"\b[a-z]+(?:_[a-z]+)+\b"#)
        let text = MCPServerInstructions.text
        let words = named.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap { Range($0.range, in: text).map { String(text[$0]) } }
        let fields: Set<String> = ["text_file", "inputSent"]
        let tools = Set(words).subtracting(fields)
        #expect(!tools.isEmpty)
        #expect(tools.subtracting(offered).isEmpty, "named but not offered: \(tools.subtracting(offered).sorted())")
    }
}
