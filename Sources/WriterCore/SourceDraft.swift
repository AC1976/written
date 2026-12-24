import Foundation

/// The kinds of source the library offers, each with its own form.
public enum SourceKind: String, CaseIterable, Identifiable, Sendable {
    case caseLaw, legislation, euDocument, parliamentary, article, book, report, other

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .caseLaw: "Case law"
        case .legislation: "Legislation"
        case .euDocument: "EU document"
        case .parliamentary: "Parliamentary paper"
        case .article: "Article"
        case .book: "Book"
        case .report: "Report"
        case .other: "Other"
        }
    }

    var entryType: String {
        switch self {
        case .caseLaw: "jurisdiction"
        case .legislation: "legislation"
        case .euDocument, .parliamentary, .report: "report"
        case .article: "article"
        case .book: "book"
        case .other: "misc"
        }
    }

    /// Legal sources are cited in footnotes only and stay out of the literature list.
    var skipsBibliography: Bool {
        switch self {
        case .caseLaw, .legislation, .euDocument, .parliamentary: true
        case .article, .book, .report, .other: false
        }
    }

    public static func of(type: String, subtype: String?) -> SourceKind {
        switch (type.lowercased(), subtype?.lowercased()) {
        case ("jurisdiction", _): .caseLaw
        case ("legislation", _): .legislation
        case ("report", "eu-com"): .euDocument
        case ("report", "kamerstuk"): .parliamentary
        case ("report", _): .report
        case ("article", _): .article
        case ("book", _): .book
        default: .other
        }
    }

    public var fields: [SourceField] {
        typealias F = SourceField
        let date = F("date", "Date", "YYYY-MM-DD or YYYY", required: true)
        let title = F("title", "Title", required: true)
        let short = F("shorttitle", "Short title")
        let journal = F("journaltitle", "Published in")
        let volume = F("volume", "Volume / year")
        let pages = F("pages", "Page / number")
        return switch self {
        case .caseLaw: [
            F("institution", "Court", "HR, ABRvS, HvJ EU", required: true), date,
            F("ecli", "ECLI", "ECLI:NL:HR:2019:2006"), F("number", "Case number", "C-311/18"),
            F("shorttitle", "Case name", "Urgenda"), F("journaltitle", "Published in", "NJ, AB, JOR"), volume, pages,
            F("annotator", "Annotator", "J. Spier"),
        ]
        case .legislation: [title, short, F("number", "Number", "2016/679"), date,
            F("journaltitle", "Published in", "PbEU, Stb."), volume, pages]
        case .euDocument: [F("author", "Institution", "Europese Commissie", names: true), title, short,
            F("number", "Document number", "COM(2021) 206 final"), date]
        case .parliamentary: [F("type", "Series", "Kamerstukken II", required: true),
            F("number", "Number", "2023/24, 36410, nr. 3", required: true), title, date]
        case .article: [F("author", "Authors", "One per line: Vries, Jan de", required: true, names: true), title,
            F("journaltitle", "Journal", required: true), F("shortjournal", "Journal, short", "NJB"), date,
            volume, F("number", "Issue"), F("pages", "Pages")]
        case .book: [F("author", "Authors", "One per line: Vries, Jan de", names: true),
            F("editor", "Editors", "One per line", names: true), title,
            F("location", "Place"), F("publisher", "Publisher"), date]
        case .report: [F("author", "Authors", "One per line", names: true), title,
            F("type", "Kind", "Joint Opinion"), F("number", "Number"), F("location", "Place"),
            F("institution", "Institution"), date]
        case .other: [F("author", "Authors", "One per line", names: true), title, date]
        }
    }
}

public struct SourceField: Identifiable, Equatable, Sendable {
    public var name: String
    public var label: String
    public var hint: String
    public var required: Bool
    public var isNames: Bool

    public var id: String { name }

    init(_ name: String, _ label: String, _ hint: String = "", required: Bool = false, names: Bool = false) {
        self.name = name
        self.label = label
        self.hint = hint
        self.required = required
        self.isNames = names
    }
}

/// An entry being edited. Fields that are not touched are written back exactly as they were.
public struct SourceDraft: Equatable, Sendable {
    public static let legislationSubtypes = ["eu-richtlijn", "eu-verordening", "nl-wet"]

    public var kind: SourceKind
    public var key: String
    /// Text of each form field. Names are one per line.
    public var values: [String: String] = [:]
    /// Name fields whose names are organisations, not people.
    public var organisations: Set<String> = []
    public var subtype: String

    public private(set) var originalKey: String?
    /// The entry's text in the file when editing began.
    public private(set) var originalText: String?
    private var original: [Stored] = []
    private var type: String
    private var loadedValues: [String: String] = [:]
    private var loadedOrganisations: Set<String> = []
    private var loadedSubtype = ""

    private struct Stored: Equatable, Sendable { var name: String; var source: String }

    public var isNew: Bool { originalKey == nil }

    public init(new kind: SourceKind) {
        self.kind = kind
        self.key = ""
        self.type = kind.entryType
        self.subtype = kind == .legislation ? Self.legislationSubtypes[0] : ""
        if kind == .euDocument { organisations = ["author"] }
    }

    public init?(key: String, in text: String) {
        var parser = BibParser(Array(text.unicodeScalars))
        _ = parser.run()
        guard let raw = parser.raws.first(where: { $0.key == key }) else { return nil }
        original = raw.fields.map { Stored(name: $0.name, source: $0.source) }
        type = raw.type
        self.key = key
        originalKey = key
        originalText = BibFile.entryText(key, in: text)
        let subtypeSource = original.first { $0.name == "entrysubtype" }?.source
        subtype = subtypeSource.map(Self.inner) ?? ""
        kind = SourceKind.of(type: raw.type, subtype: subtype)
        for field in kind.fields {
            guard let source = original.first(where: { $0.name == field.name })?.source else { continue }
            let inner = Self.inner(source)
            if field.isNames {
                let parts = Self.splitNames(inner)
                if parts.allSatisfy(Self.isBraced) { organisations.insert(field.name) }
                values[field.name] = parts.map { Self.unescape(Self.isBraced($0) ? Self.inner($0) : $0) }.joined(separator: "\n")
            } else {
                values[field.name] = Self.unescape(Self.isBraced(inner) ? Self.inner(inner) : inner)
            }
        }
        loadedValues = values
        loadedOrganisations = organisations
        loadedSubtype = subtype
    }

    /// Fields in the file that the form does not show. They are kept.
    public var keptFieldNames: [String] {
        let shown = Set(kind.fields.map(\.name) + ["entrysubtype", "options"])
        return original.map(\.name).filter { !shown.contains($0) }
    }

    public var hasChanges: Bool {
        isNew || key != originalKey || values != loadedValues || organisations != loadedOrganisations || subtype != loadedSubtype
    }

    // MARK: Writing

    public func entryText() -> String {
        var fields: [(String, String)] = []
        var written = Set<String>()
        func emit(_ name: String, _ source: String) {
            fields.append((name, source)); written.insert(name)
        }
        let shown = Dictionary(uniqueKeysWithValues: kind.fields.map { ($0.name, $0) })

        for stored in original {
            if let field = shown[stored.name] {
                let changed = values[field.name] != loadedValues[field.name]
                    || organisations.contains(field.name) != loadedOrganisations.contains(field.name)
                if !changed { emit(stored.name, stored.source) }
                else if let source = source(for: field) { emit(stored.name, source) }
                written.insert(stored.name)
            } else if stored.name == "entrysubtype", subtype != loadedSubtype {
                if !subtype.isEmpty { emit(stored.name, "{\(subtype)}") }
            } else {
                emit(stored.name, stored.source)
            }
        }
        if isNew {
            let implied = kind == .euDocument ? "eu-com" : kind == .parliamentary ? "kamerstuk" : subtype
            if !implied.isEmpty { emit("entrysubtype", "{\(implied)}") }
        }
        for field in kind.fields where !written.contains(field.name) {
            if let source = source(for: field) { emit(field.name, source) }
        }
        if isNew, kind.skipsBibliography { emit("options", "{skipbib=true}") }

        let body = fields.map { "  \($0.0.padding(toLength: max(12, $0.0.count), withPad: " ", startingAt: 0)) = \($0.1)" }
        return "@\(type){\(key),\n\(body.joined(separator: ",\n"))\n}"
    }

    private func source(for field: SourceField) -> String? {
        let value = (values[field.name] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return nil }
        if field.isNames {
            let braced = organisations.contains(field.name)
            let names = value.split(whereSeparator: \.isNewline)
                .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
                .map { braced ? "{\(Self.escape($0))}" : Self.escape($0) }
            return "{\(names.joined(separator: " and "))}"
        }
        // The court is an organisation: keep BibTeX from reading it as anything else.
        if field.name == "institution" { return "{{\(Self.escape(value))}}" }
        return "{\(Self.escape(value))}"
    }

    // MARK: Checking

    /// Reasons this cannot be saved yet. Untouched fields of an existing entry are not judged.
    public func problems(existingKeys: Set<String>) -> [String] {
        var problems: [String] = []
        if key.range(of: #"^[\p{L}\p{N}_]([\p{L}\p{N}_:.\-]*[\p{L}\p{N}_])?$"#, options: .regularExpression) == nil {
            problems.append("The citekey needs letters or digits, with _ - . : only in between.")
        } else if key != originalKey, existingKeys.contains(key) {
            problems.append("Another source already uses the citekey “\(key)”.")
        }
        for field in kind.fields {
            let value = (values[field.name] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let touched = isNew || values[field.name] != loadedValues[field.name]
            if !touched { continue }
            if value.isEmpty { if field.required { problems.append("\(field.label) is missing.") }; continue }
            if !Self.isBalanced(value) { problems.append("\(field.label) has an unmatched { or } or ends in a backslash.") }
            if field.name == "date",
               value.range(of: #"^\d{4}(-\d{2}(-\d{2})?)?(/(\d{4}(-\d{2}(-\d{2})?)?)?)?$"#, options: .regularExpression) == nil {
                problems.append("Date should look like 2019-12-20, 2019-12 or 2019.")
            }
        }
        return problems
    }

    // MARK: Citekeys

    /// A key in the pattern of the existing ones: `hr_2019_urgenda`, `kst_36410_3`, `vries_2020_titel`.
    public func suggestedKey(existing: Set<String>) -> String {
        func value(_ name: String) -> String { values[name] ?? "" }
        let year = String(value("date").prefix(4).filter(\.isNumber))
        func words(_ text: String) -> [String] {
            text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
                .split { !($0.isASCII && ($0.isLetter || $0.isNumber)) }.map(String.init)
        }
        func firstWord(_ text: String) -> String {
            let skip: Set = ["de", "het", "een", "the", "a", "an", "of", "van"]
            return words(text).first { !skip.contains($0) } ?? ""
        }
        var parts: [String]
        switch kind {
        case .caseLaw:
            let name = firstWord(value("shorttitle"))
            parts = [words(value("institution")).joined(), year, name.isEmpty ? words(value("ecli")).last ?? "" : name]
        case .legislation:
            let prefix = subtype == "eu-richtlijn" ? "dir" : subtype == "eu-verordening" ? "ver" : "wet"
            let number = words(value("number"))
            parts = [prefix] + (number.isEmpty ? [year, firstWord(value("shorttitle"))] : number)
        case .parliamentary:
            // "2023/24, 36410, nr. 3" -> kst_36410_3
            let segments = value("number").split(separator: ",").map { words(String($0)) }
            let chamber = value("type").hasSuffix(" I") ? "ek" : ""
            let prefix = value("type").lowercased().hasPrefix("handelingen") ? "handelingen" : "kst"
            parts = segments.count >= 3 ? [prefix, chamber, segments[1].joined(), segments[2].last ?? ""] : [prefix, chamber] + words(value("number"))
        case .euDocument:
            let number = words(value("number")).filter { $0 != "final" }
            parts = number.isEmpty ? ["eu", year, firstWord(value("shorttitle"))] : number
        case .article, .book, .report, .other:
            let names = value("author").isEmpty ? value("editor") : value("author")
            let first = names.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
            let family = first.contains(",") ? String(first.prefix { $0 != "," })
                : organisations.contains("author") ? first : String(first.split(separator: " ").last ?? "")
            parts = [words(family).joined(), year, firstWord(value("title"))]
        }
        let base = parts.filter { !$0.isEmpty }.joined(separator: "_")
        guard !base.isEmpty else { return "" }
        var key = base
        var n = 2
        while existing.contains(key) { key = "\(base)_\(n)"; n += 1 }
        return key
    }

    // MARK: Text helpers

    private static func isBraced(_ text: String) -> Bool {
        guard text.hasPrefix("{"), text.hasSuffix("}") else { return false }
        var depth = 0
        for (i, c) in text.enumerated() {
            if c == "{" { depth += 1 } else if c == "}" { depth -= 1 }
            if depth == 0, i < text.count - 1 { return false }   // "{a} and {b}"
        }
        return depth == 0
    }

    /// Removes one pair of `{}` or `""` around a value.
    private static func inner(_ source: String) -> String {
        if isBraced(source) || (source.count > 1 && source.hasPrefix("\"") && source.hasSuffix("\"")) {
            return String(source.dropFirst().dropLast())
        }
        return source
    }

    private static func splitNames(_ text: String) -> [String] {
        var parts: [String] = [""]
        var depth = 0
        for token in text.split(separator: " ", omittingEmptySubsequences: true).map(String.init) {
            if token == "and", depth == 0 { parts.append(""); continue }
            depth += token.filter { $0 == "{" }.count - token.filter { $0 == "}" }.count
            parts[parts.count - 1] += (parts[parts.count - 1].isEmpty ? "" : " ") + token
        }
        return parts.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
    }

    private static let special = ["&", "%", "_", "#"]

    private static func unescape(_ text: String) -> String {
        special.reduce(text) { $0.replacingOccurrences(of: "\\" + $1, with: $1) }
    }

    private static func escape(_ text: String) -> String {
        special.reduce(unescape(text)) { $0.replacingOccurrences(of: $1, with: "\\" + $1) }
    }

    private static func isBalanced(_ text: String) -> Bool {
        var depth = 0
        var escaped = false
        for c in text {
            if escaped { escaped = false; continue }
            if c == "\\" { escaped = true } else if c == "{" { depth += 1 } else if c == "}" { depth -= 1 }
            if depth < 0 { return false }
        }
        return depth == 0 && !escaped
    }
}
