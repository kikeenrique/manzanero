import Foundation
import Testing
@testable import Manzanero

/// What the binary says about itself (help, MCP descriptions, results)
/// describes what a command does and its limits, never which devices it
/// was seen working on: such claims go stale inside a published binary,
/// where they cannot be corrected, while `docs/status.md` and
/// `docs/verification/readme.md` are kept current. On 2026-11-25 an agent read
/// beta.4's built-in claims and reported the iPhone Duo and iPads as
/// untried, a day after both had run.
struct NoEvidenceInBuiltInTextTests {
    static let pattern = #"(?i)liveVerification|verified on (one|hardware|physical)|not yet verified|(un)?verified live|observed once|checked on one|scoped [^.]*verification|iPhone 13 mini|iPhone 17e|iPhone 17 Pro|iPhone Air simulator|Apple TV 4K|iPad mini \(6th generation\)"#
    var evidence: Regex<AnyRegexOutput> { try! Regex(Self.pattern) }

    @Test func noMCPToolClaimsWhereItWasVerified() throws {
        for tool in MCPTools.definitions {
            let fields = tool.fields.map(\.description)
            for text in [tool.description] + fields {
                #expect(text.firstMatch(of: evidence) == nil, "\(tool.name): \(text.prefix(160))")
            }
        }
    }

    /// Help, results and receipts are string literals in the sources;
    /// comments may keep their history.
    @Test func noSourceStringClaimsWhereItWasVerified() throws {
        let sources = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../Sources/Manzanero").standardized
        for file in try FileManager.default.contentsOfDirectory(atPath: sources.path) where file.hasSuffix(".swift") {
            let lines = try String(contentsOf: sources.appendingPathComponent(file), encoding: .utf8).split(separator: "\n", omittingEmptySubsequences: false)
            for (number, line) in lines.enumerated() {
                let code = line.trimmingCharacters(in: .whitespaces)
                guard !code.isEmpty, !code.hasPrefix("//"), !code.hasPrefix("///") else { continue }
                #expect(code.firstMatch(of: evidence) == nil, "\(file):\(number + 1): \(code.prefix(160))")
            }
        }
    }
}
