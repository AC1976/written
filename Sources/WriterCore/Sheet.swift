import Foundation
// Yams.Node is an immutable value type but not yet annotated Sendable.
@preconcurrency import Yams

public enum SheetStatus: String, Codable, CaseIterable, Sendable {
    case stub, draft, review, final
}

/// One unit of writing: YAML front matter plus a markdown body.
public struct Sheet: Equatable, Identifiable, Sendable {
    public var id: String
    /// IDs of research questions this sheet serves (into the trunk).
    public var researchQuestions: [String]
    /// Proposed chapter (into the trunk). `nil` = inbox.
    public var chapter: String?
    public var themes: [String]
    public var status: SheetStatus
    public var created: Date
    public var modified: Date
    /// Sources consulted but not cited in the body (cited keys come from the body).
    public var consulted: [String]
    public var body: String
    /// Front-matter keys this library does not know about, preserved in order
    /// so hand-added or future fields survive a round trip.
    public var extraFrontMatter: [(key: String, value: Node)]

    public init(
        id: String = Sheet.newID(),
        researchQuestions: [String] = [],
        chapter: String? = nil,
        themes: [String] = [],
        status: SheetStatus = .draft,
        created: Date = Date(),
        modified: Date? = nil,
        consulted: [String] = [],
        body: String = "",
        extraFrontMatter: [(key: String, value: Node)] = []
    ) {
        self.id = id
        self.researchQuestions = researchQuestions
        self.chapter = chapter
        self.themes = themes
        self.status = status
        // Files store whole seconds; normalise so memory and disk always agree.
        self.created = Sheet.wholeSeconds(created)
        self.modified = Sheet.wholeSeconds(modified ?? created)
        self.consulted = consulted
        self.body = body
        self.extraFrontMatter = extraFrontMatter
    }

    /// `Date` truncated to whole seconds, the precision stored in files.
    public static func wholeSeconds(_ d: Date) -> Date {
        Date(timeIntervalSince1970: d.timeIntervalSince1970.rounded(.down))
    }

    public static func newID() -> String {
        "sheet-" + UUID().uuidString.lowercased()
    }

    public static func == (a: Sheet, b: Sheet) -> Bool {
        a.id == b.id && a.researchQuestions == b.researchQuestions && a.chapter == b.chapter
            && a.themes == b.themes && a.status == b.status && a.created == b.created
            && a.modified == b.modified && a.consulted == b.consulted && a.body == b.body
            && a.extraFrontMatter.count == b.extraFrontMatter.count
            && zip(a.extraFrontMatter, b.extraFrontMatter).allSatisfy { $0.key == $1.key && $0.value == $1.value }
    }
}

public enum SheetParseError: Error, Equatable {
    case missingFrontMatter
    case unterminatedFrontMatter
    case invalidYAML(String)
    case frontMatterNotAMapping
    case missingID
    case invalidDate(key: String, value: String)
    case invalidStatus(String)
}

// MARK: - Parse

extension Sheet {
    private static let knownKeys: Set<String> = [
        "id", "rq", "chapter", "themes", "status", "created", "modified", "consulted",
    ]

    public init(markdown text: String) throws {
        let (yaml, body) = try Sheet.splitFrontMatter(text)

        let root: Node?
        do { root = try Yams.compose(yaml: yaml) } catch {
            throw SheetParseError.invalidYAML(String(describing: error))
        }
        guard let mapping = root?.mapping else { throw SheetParseError.frontMatterNotAMapping }

        var dict: [String: Node] = [:]
        var extras: [(key: String, value: Node)] = []
        for (k, v) in mapping {
            guard let key = k.string else { continue }
            if Sheet.knownKeys.contains(key) { dict[key] = v } else { extras.append((key, v)) }
        }

        guard let id = dict["id"]?.string, !id.isEmpty else { throw SheetParseError.missingID }

        let status: SheetStatus
        if let raw = dict["status"]?.string {
            guard let s = SheetStatus(rawValue: raw) else { throw SheetParseError.invalidStatus(raw) }
            status = s
        } else {
            status = .draft
        }

        let created = try Sheet.date(dict["created"], key: "created") ?? Date(timeIntervalSince1970: 0)
        let modified = try Sheet.date(dict["modified"], key: "modified") ?? created

        let chapter = dict["chapter"]?.string.flatMap { $0.isEmpty ? nil : $0 }

        self.init(
            id: id,
            researchQuestions: Sheet.strings(dict["rq"]),
            chapter: chapter,
            themes: Sheet.strings(dict["themes"]),
            status: status,
            created: created,
            modified: modified,
            consulted: Sheet.strings(dict["consulted"]),
            body: body,
            extraFrontMatter: extras
        )
    }

    /// Splits `---\n<yaml>\n---\n<body>`. The body is returned untouched.
    static func splitFrontMatter(_ text: String) throws -> (yaml: String, body: String) {
        var text = Substring(text)
        if text.hasPrefix("\u{FEFF}") { text = text.dropFirst() }

        let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
        guard let first = lines.first, first.trimmingCharacters(in: .whitespaces) == "---" else {
            throw SheetParseError.missingFrontMatter
        }
        var yamlLines: [Substring] = []
        var i = 1
        while i < lines.count {
            let line = lines[i]
            if line.trimmingCharacters(in: .whitespaces) == "---" {
                let body = lines[(i + 1)...].joined(separator: "\n")
                return (yamlLines.joined(separator: "\n"), body)
            }
            yamlLines.append(line)
            i += 1
        }
        throw SheetParseError.unterminatedFrontMatter
    }

    private static func strings(_ node: Node?) -> [String] {
        guard let node else { return [] }
        if let seq = node.sequence { return seq.compactMap { $0.string } }
        if let s = node.string, !s.isEmpty { return [s] }
        return []
    }

    private static func date(_ node: Node?, key: String) throws -> Date? {
        guard let raw = node?.string else { return nil }
        guard let d = DateCoding.parse(raw) else { throw SheetParseError.invalidDate(key: key, value: raw) }
        return d
    }
}

// MARK: - Render

extension Sheet {
    public func markdown() throws -> String {
        "---\n\(try frontMatterYAML())---\n\(body)"
    }

    /// The YAML block only (no `---` fences), ending in a newline.
    public func frontMatterYAML() throws -> String {
        var pairs: [(Node, Node)] = []
        func add(_ k: String, _ v: Node) { pairs.append((Node(k), v)) }
        func flow(_ items: [String]) -> Node {
            Node.sequence(Node.Sequence(items.map { Node($0) }, .implicit, .flow))
        }

        add("id", Node(id))
        if !researchQuestions.isEmpty { add("rq", flow(researchQuestions)) }
        if let chapter { add("chapter", Node(chapter)) }
        if !themes.isEmpty { add("themes", flow(themes)) }
        add("status", Node(status.rawValue))
        add("created", Node(DateCoding.format(created)))
        add("modified", Node(DateCoding.format(modified)))
        if !consulted.isEmpty { add("consulted", flow(consulted)) }
        for (k, v) in extraFrontMatter { add(k, v) }

        return try Yams.serialize(
            node: Node.mapping(Node.Mapping(pairs)),
            allowUnicode: true,
            sortKeys: false
        )
    }
}

enum DateCoding {
    static func format(_ date: Date) -> String {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f.string(from: date)
    }

    static func parse(_ string: String) -> Date? {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        if let d = f.date(from: string) { return d }
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = f.date(from: string) { return d }
        f.formatOptions = [.withFullDate]
        return f.date(from: string)
    }
}
