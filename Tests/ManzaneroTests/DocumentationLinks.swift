import Foundation
import Testing

/// Every local link and anchor in the documentation resolves: Markdown
/// links in `docs/`, the readme and the repository instructions, and the
/// documentation paths that sources, tests and tasks name in their comments
/// and help. The documentation was split into folders on 2026-11-26, and a
/// page that moves or a heading that is renamed must not leave a pointer
/// behind. Reads files only.
struct DocumentationLinksTests {
    static let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .appendingPathComponent("../..").standardized

    static let markdownLink = try! NSRegularExpression(pattern: #"\]\(([^)\s]+)\)"#)
    /// A documentation path written out in prose, a comment or a help text.
    static let namedPath = try! NSRegularExpression(
        pattern: #"(?<!\]\()(?<![\w/.-])(docs/[A-Za-z0-9_./-]+?\.md)(#[A-Za-z0-9_-]+)?(?![\w-])"#)
    static let heading = try! NSRegularExpression(pattern: #"^(#{1,6})\s+(.*?)\s*#*\s*$"#)
    static let inlineLink = try! NSRegularExpression(pattern: #"\[([^\]]*)\]\([^)]*\)"#)
    static let explicitAnchor = try! NSRegularExpression(pattern: #"<a id="([^"]+)">"#)

    @Test func everyLocalLinkAndAnchorResolves() throws {
        var anchorCache: [String: Set<String>] = [:]
        var broken: [String] = []

        func check(_ path: String, _ anchor: String?, from source: String, line: Int, shown: String) {
            let url = Self.root.appendingPathComponent(path)
            guard FileManager.default.fileExists(atPath: url.path) else {
                broken.append("\(source):\(line): missing file \(shown)")
                return
            }
            guard let anchor, !anchor.isEmpty, path.hasSuffix(".md") else { return }
            if anchorCache[path] == nil {
                anchorCache[path] = (try? String(contentsOf: url, encoding: .utf8)).map(Self.anchors) ?? []
            }
            if anchorCache[path]?.contains(anchor) != true {
                broken.append("\(source):\(line): missing anchor \(shown)")
            }
        }

        for source in Self.markdownFiles() {
            let text = try String(contentsOf: Self.root.appendingPathComponent(source), encoding: .utf8)
            let directory = (source as NSString).deletingLastPathComponent
            // The archive quotes other projects' paths; its own links are still checked.
            let checksNamedPaths = !source.hasPrefix("docs/archive/")
            for (index, line) in text.components(separatedBy: "\n").enumerated() {
                for match in Self.captures(Self.markdownLink, in: line) {
                    let target = match[1]
                    if target.range(of: #"^[a-z][a-z0-9+.-]*:"#, options: .regularExpression) != nil { continue }
                    let parts = target.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false)
                    let file = String(parts[0])
                    let anchor = parts.count > 1 ? String(parts[1]) : nil
                    let path = file.isEmpty
                        ? source
                        : ((directory as NSString).appendingPathComponent(file) as NSString).standardizingPath
                    check(path, anchor, from: source, line: index + 1, shown: target)
                }
                guard checksNamedPaths else { continue }
                for match in Self.captures(Self.namedPath, in: line) {
                    check(match[1], match[2].isEmpty ? nil : String(match[2].dropFirst()),
                          from: source, line: index + 1, shown: match[0])
                }
            }
        }

        for source in Self.codeFiles() {
            guard let text = try? String(contentsOf: Self.root.appendingPathComponent(source), encoding: .utf8) else { continue }
            for (index, line) in text.components(separatedBy: "\n").enumerated() {
                for match in Self.captures(Self.namedPath, in: line) {
                    check(match[1], match[2].isEmpty ? nil : String(match[2].dropFirst()),
                          from: source, line: index + 1, shown: match[0])
                }
            }
        }

        #expect(broken.isEmpty, "\(broken.joined(separator: "\n"))")
    }

    @Test func anchorsFollowTheRenderedHeadings() {
        let text = """
        # Title
        ## Watching the device (`--until`)
        ## A [linked](other.md) heading
        ```sh
        # a comment, not a heading
        ```
        ## Twice
        ## Twice
        - <a id="named"></a>An item with an anchor of its own
        """
        #expect(Self.anchors(in: text) == [
            "title", "watching-the-device---until", "a-linked-heading", "twice", "twice-1", "named",
        ])
    }

    /// The anchors a page offers: one per heading outside a code fence, as
    /// GitHub derives them, and every explicit `<a id>`.
    static func anchors(in text: String) -> Set<String> {
        var found: Set<String> = []
        var seen: [String: Int] = [:]
        var fenced = false
        for line in text.components(separatedBy: "\n") {
            if line.trimmingCharacters(in: .whitespaces).hasPrefix("```") {
                fenced.toggle()
                continue
            }
            if fenced { continue }
            for match in captures(explicitAnchor, in: line) { found.insert(match[1]) }
            guard let match = captures(heading, in: line).first else { continue }
            var title = match[2]
            title = inlineLink.stringByReplacingMatches(
                in: title, range: NSRange(title.startIndex..., in: title), withTemplate: "$1")
            title = title.replacingOccurrences(of: "`", with: "").replacingOccurrences(of: "*", with: "")
            let slug = String(title.trimmingCharacters(in: .whitespaces).lowercased()
                .filter { $0.isLetter || $0.isNumber || $0 == " " || $0 == "-" || $0 == "_" }
                .map { $0 == " " ? "-" : $0 })
            let count = seen[slug, default: 0]
            seen[slug] = count + 1
            found.insert(count == 0 ? slug : "\(slug)-\(count)")
        }
        return found
    }

    static func captures(_ expression: NSRegularExpression, in line: String) -> [[String]] {
        expression.matches(in: line, range: NSRange(line.startIndex..., in: line)).map { match in
            (0..<match.numberOfRanges).map { index in
                Range(match.range(at: index), in: line).map { String(line[$0]) } ?? ""
            }
        }
    }

    static func markdownFiles() -> [String] {
        ["readme.md", "AGENTS.md"] + files(under: "docs") { $0.hasSuffix(".md") }
    }

    static func codeFiles() -> [String] {
        let source: (String) -> Bool = { name in
            [".swift", ".m", ".h", ".c", ".yml", ".yaml", ".toml"].contains { name.hasSuffix($0) }
        }
        return ["mise.toml"]
            + files(under: "Sources", where: source)
            + files(under: "Tests", where: source)
            + files(under: "Fixtures", where: source)
            + files(under: ".github", where: source)
            + files(under: "mise") { _ in true }
    }

    static func files(under directory: String, where wanted: (String) -> Bool) -> [String] {
        let base = root.appendingPathComponent(directory)
        guard let walker = FileManager.default.enumerator(
            at: base, includingPropertiesForKeys: [.isRegularFileKey], options: [.skipsHiddenFiles]) else { return [] }
        var found: [String] = []
        for case let url as URL in walker {
            if ["build", "DerivedData", "tmp"].contains(url.lastPathComponent) {
                walker.skipDescendants()
                continue
            }
            guard (try? url.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true,
                  wanted(url.lastPathComponent) else { continue }
            found.append(directory + "/" + url.standardized.path.dropFirst(base.standardized.path.count + 1))
        }
        return found.sorted()
    }
}
