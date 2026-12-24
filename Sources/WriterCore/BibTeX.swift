import Foundation

/// A person's name from a BibTeX `author` field.
public struct BibPerson: Equatable, Sendable {
    public var family: String
    public var given: String

    public var display: String { given.isEmpty ? family : "\(given) \(family)" }
}

/// One bibliography entry, as exported by Better BibTeX (or any BibTeX tool).
public struct BibEntry: Equatable, Identifiable, Sendable {
    public var key: String
    public var type: String
    /// Cleaned field values (LaTeX turned into plain Unicode text), keyed by lower-case name.
    public var fields: [String: String]
    public var authors: [BibPerson]
    public var editors: [BibPerson]

    public var id: String { key }
    public var title: String { fields["title"] ?? "" }
    public var year: String {
        if let y = fields["year"], !y.isEmpty { return String(y.prefix { $0.isNumber }) }
        if let d = fields["date"] { return String(d.prefix { $0.isNumber }.prefix(4)) }
        return ""
    }
    /// Journal, book title or publisher: where the work appeared.
    public var container: String {
        fields["journaltitle"] ?? fields["journal"] ?? fields["booktitle"] ?? fields["publisher"] ?? ""
    }

    /// Who the work is "by": authors, else editors, else an organisation.
    private var credited: [BibPerson] {
        if !authors.isEmpty { return authors }
        if !editors.isEmpty { return editors }
        if let org = fields["organization"] ?? fields["institution"] { return [BibPerson(family: org, given: "")] }
        return []
    }

    /// "Smith", "Smith & Doe", "Smith et al."
    public var authorLabel: String {
        let people = credited
        switch people.count {
        case 0: return title.isEmpty ? key : String(title.prefix(30))
        case 1: return people[0].family
        case 2: return "\(people[0].family) & \(people[1].family)"
        default: return "\(people[0].family) et al."
        }
    }

    /// What sort of source this is, from the entry type and `entrysubtype`.
    public var category: SourceCategory {
        switch (type, fields["entrysubtype"]?.lowercased()) {
        case ("jurisdiction", _): .caseLaw
        case ("legislation", _): .legislation
        case (_, "kamerstuk"): .parliamentary
        case (_, "eu-com"): .euDocument
        default: .literature
        }
    }

    private var authorYear: String { year.isEmpty ? authorLabel : "\(authorLabel) \(year)" }

    private func field(_ name: String) -> String? {
        guard let value = fields[name], !value.isEmpty else { return nil }
        return value
    }

    /// The name a source is known by, used in the inspector and the autocomplete:
    /// "Smith 2020", "Urgenda (HR 2019)", "Kamerstukken II 2023/24, 36410, nr. 3".
    public var shortLabel: String {
        switch category {
        case .caseLaw:
            if let name = field("shorttitle") { return "\(name) (\(authorYear))" }
            return field("ecli") ?? authorYear
        case .legislation:
            return field("shorttitle") ?? field("title") ?? authorYear
        case .parliamentary:
            guard let number = field("number") else { return field("shorttitle") ?? field("title") ?? authorYear }
            return [field("type"), number].compactMap { $0 }.joined(separator: " ")
        case .euDocument:
            return field("shorttitle") ?? field("number") ?? authorYear
        case .literature:
            return authorYear
        }
    }

    /// `shortLabel` without brackets of its own, for use inside a cite's brackets.
    public var citeLabel: String {
        if category == .caseLaw, let name = field("shorttitle") { return "\(name), \(authorYear)" }
        return shortLabel
    }

    /// The second line under the label: what tells this source apart.
    public var detail: String {
        switch category {
        case .caseLaw:
            // Without a case name the ECLI already is the label; do not say it twice.
            var parts = [field("ecli") ?? field("number")].compactMap { $0 }.filter { $0 != shortLabel }
            if let journal = field("journaltitle") {
                let place = [field("volume"), field("pages")].compactMap { $0 }.joined(separator: "/")
                parts.append(place.isEmpty ? journal : "\(journal) \(place)")
            }
            return parts.joined(separator: " · ")
        case .euDocument:
            return [field("number"), field("title")].compactMap { $0 }.joined(separator: " · ")
        case .legislation, .parliamentary, .literature:
            return title
        }
    }
}

public enum SourceCategory: Sendable {
    case caseLaw, legislation, parliamentary, euDocument, literature
}

/// A parsed `.bib` file.
public struct Bibliography: Equatable, Sendable {
    public var entries: [BibEntry]
    /// Keys that appeared more than once. The first entry wins.
    public var duplicateKeys: [String]
    private var index: [String: Int]

    public static let empty = Bibliography(entries: [], duplicateKeys: [])

    public init(entries: [BibEntry], duplicateKeys: [String]) {
        self.entries = entries
        self.duplicateKeys = duplicateKeys
        var index: [String: Int] = [:]
        for (i, e) in entries.enumerated() { index[e.key] = i }
        self.index = index
    }

    public subscript(key: String) -> BibEntry? { index[key].map { entries[$0] } }
    public var isEmpty: Bool { entries.isEmpty }

    /// Entries matching what the user has typed after `@`, best first.
    public func search(_ query: String, limit: Int = 8) -> [BibEntry] {
        let q = query.lowercased()
        if q.isEmpty { return Array(entries.sorted { $0.key < $1.key }.prefix(limit)) }
        var scored: [(Int, BibEntry)] = []
        for e in entries {
            let key = e.key.lowercased()
            let author = e.authorLabel.lowercased()
            let title = e.title.lowercased()
            let name = (e.fields["shorttitle"] ?? "").lowercased()
            let numbers = [e.fields["ecli"], e.fields["number"]].compactMap { $0?.lowercased() }
            var score = 0
            if key.hasPrefix(q) { score = 100 }
            else if author.hasPrefix(q) { score = 90 }
            else if name.hasPrefix(q) { score = 80 }
            else if key.contains(q) { score = 60 }
            else if author.contains(q) { score = 50 }
            else if name.contains(q) || numbers.contains(where: { $0.contains(q) }) { score = 40 }
            else if title.contains(q) { score = 30 }
            else if e.year == q { score = 20 }
            if score > 0 { scored.append((score, e)) }
        }
        return scored.sorted { $0.0 != $1.0 ? $0.0 > $1.0 : $0.1.key < $1.1.key }.prefix(limit).map(\.1)
    }
}

// MARK: - Parsing

extension Bibliography {
    /// Parses BibTeX/BibLaTeX text. Forgiving: broken entries are skipped, the rest still load.
    public static func parse(_ text: String) -> Bibliography {
        var parser = BibParser(Array(text.unicodeScalars))
        return parser.run()
    }

    public static func load(from url: URL) throws -> Bibliography {
        parse(try String(contentsOf: url, encoding: .utf8))
    }
}

/// An entry as it stands in the file, for editing without disturbing anything else.
struct RawBibEntry {
    var type: String
    var key: String
    /// Field names in file order with the exact source text of each value.
    var fields: [(name: String, source: String)]
    /// Unicode-scalar offsets from the `@` to just past the closing delimiter.
    var range: Range<Int>
    /// False when something in it could not be read; rewriting it would lose text.
    var isWellFormed: Bool
}

struct BibParser {
    let s: [Unicode.Scalar]
    var i = 0
    var macros: [String: String] = [
        "jan": "January", "feb": "February", "mar": "March", "apr": "April", "may": "May", "jun": "June",
        "jul": "July", "aug": "August", "sep": "September", "oct": "October", "nov": "November", "dec": "December",
    ]
    var raws: [RawBibEntry] = []
    private var lastFields: [(name: String, source: String)] = []
    private var lastWellFormed = true

    init(_ scalars: [Unicode.Scalar]) { s = scalars }

    mutating func run() -> Bibliography {
        var entries: [BibEntry] = []
        var seen = Set<String>()
        var duplicates: [String] = []
        while let at = nextAt() {
            i = at + 1
            let type = readWord().lowercased()
            skipSpace()
            guard i < s.count, s[i] == "{" || s[i] == "(" else { continue }
            let close: Unicode.Scalar = s[i] == "{" ? "}" : ")"
            i += 1
            switch type {
            case "comment", "preamble":
                skipBalanced(close)
            case "string":
                skipSpace()
                let name = readWord().lowercased()
                skipSpace()
                if i < s.count, s[i] == "=" { i += 1; macros[name] = clean(readValue(close)) }
                skipBalanced(close)
            default:
                guard let entry = readEntry(type: type, close: close) else { continue }
                raws.append(RawBibEntry(type: type, key: entry.key, fields: lastFields, range: at..<min(i, s.count), isWellFormed: lastWellFormed))
                if seen.insert(entry.key).inserted { entries.append(entry) } else { duplicates.append(entry.key) }
            }
        }
        return Bibliography(entries: entries, duplicateKeys: duplicates)
    }

    // MARK: Entries

    private mutating func readEntry(type: String, close: Unicode.Scalar) -> BibEntry? {
        skipSpace()
        var key = ""
        while i < s.count, s[i] != ",", s[i] != close, s[i] != "}" { key.unicodeScalars.append(s[i]); i += 1 }
        key = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { skipBalanced(close); return nil }

        var raw: [String: String] = [:]
        lastFields = []
        lastWellFormed = false
        var damaged = false
        while i < s.count {
            skipSpace()
            if i < s.count, s[i] == "," { i += 1; continue }
            if i >= s.count { break }
            if s[i] == close || s[i] == "}" { i += 1; lastWellFormed = !damaged; break }
            let name = readWord().lowercased()
            skipSpace()
            guard !name.isEmpty, i < s.count, s[i] == "=" else {
                damaged = true
                // Malformed field: skip to the next comma at this level.
                while i < s.count, s[i] != ",", s[i] != close { i += 1 }
                continue
            }
            i += 1
            skipSpace()
            let start = i
            raw[name] = readValue(close)
            var end = min(i, s.count)
            while end > start, isSpace(s[end - 1]) { end -= 1 }
            var source = ""
            source.unicodeScalars.append(contentsOf: s[start..<end])
            if lastFields.contains(where: { $0.name == name }) { damaged = true }
            lastFields.append((name, source))
        }

        var fields: [String: String] = [:]
        for (name, value) in raw where name != "author" && name != "editor" { fields[name] = clean(value) }
        return BibEntry(
            key: key, type: type, fields: fields,
            authors: raw["author"].map(people) ?? [], editors: raw["editor"].map(people) ?? []
        )
    }

    /// A field value: pieces joined by `#`, each a {braced}, "quoted", number or macro name.
    private mutating func readValue(_ close: Unicode.Scalar) -> String {
        var out = ""
        while i < s.count {
            skipSpace()
            guard i < s.count else { break }
            switch s[i] {
            case "{":
                out += readBraced()
            case "\"":
                out += readQuoted()
            case ",", close, "}":
                return out
            default:
                var word = ""
                while i < s.count, !isSpace(s[i]), s[i] != ",", s[i] != "#", s[i] != close, s[i] != "}" { word.unicodeScalars.append(s[i]); i += 1 }
                out += macros[word.lowercased()] ?? word
            }
            skipSpace()
            if i < s.count, s[i] == "#" { i += 1 } else { break }
        }
        return out
    }

    /// Contents of a balanced `{...}`, braces inside kept (they protect capitalisation and names).
    private mutating func readBraced() -> String {
        var depth = 0
        var out = ""
        while i < s.count {
            let c = s[i]
            if c == "\\", i + 1 < s.count { out.unicodeScalars.append(c); out.unicodeScalars.append(s[i + 1]); i += 2; continue }
            if c == "{" { depth += 1; if depth > 1 { out.unicodeScalars.append(c) } }
            else if c == "}" { depth -= 1; if depth == 0 { i += 1; return out }; out.unicodeScalars.append(c) }
            else { out.unicodeScalars.append(c) }
            i += 1
        }
        return out
    }

    private mutating func readQuoted() -> String {
        i += 1
        var depth = 0
        var out = ""
        while i < s.count {
            let c = s[i]
            if c == "\\", i + 1 < s.count { out.unicodeScalars.append(c); out.unicodeScalars.append(s[i + 1]); i += 2; continue }
            if c == "{" { depth += 1 } else if c == "}" { depth -= 1 }
            else if c == "\"", depth == 0 { i += 1; return out }
            out.unicodeScalars.append(c)
            i += 1
        }
        return out
    }

    // MARK: Scanning helpers

    private func isSpace(_ c: Unicode.Scalar) -> Bool { c == " " || c == "\n" || c == "\t" || c == "\r" }
    private mutating func skipSpace() { while i < s.count, isSpace(s[i]) { i += 1 } }

    private func nextAt() -> Int? {
        var j = i
        var commented = false
        while j < s.count {
            if s[j] == "\n" { commented = false }
            else if s[j] == "%" { commented = true }
            else if s[j] == "@", !commented { return j }
            j += 1
        }
        return nil
    }

    private mutating func readWord() -> String {
        var w = ""
        while i < s.count, s[i].properties.isAlphabetic || s[i].properties.numericType != nil || "-_:.+/".unicodeScalars.contains(s[i]) {
            w.unicodeScalars.append(s[i]); i += 1
        }
        return w
    }

    /// Skips to just past the closing delimiter of the current entry, respecting nesting.
    private mutating func skipBalanced(_ close: Unicode.Scalar) {
        var depth = 1
        while i < s.count {
            let c = s[i]
            if c == "\\" { i += 2; continue }
            if c == "{" || c == "(" && close == ")" { depth += 1 }
            else if c == "}" || c == close { depth -= 1; if depth == 0 { i += 1; return } }
            i += 1
        }
    }

    // MARK: Names

    private func people(_ raw: String) -> [BibPerson] {
        splitTopLevel(raw, on: " and ").compactMap { part in
            let name = part.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { return nil }
            // A fully braced name is an organisation: {World Health Organization}
            if name.hasPrefix("{"), name.hasSuffix("}"), splitTopLevel(String(name.dropFirst().dropLast()), on: "{").count == 1 {
                return BibPerson(family: clean(name), given: "")
            }
            let commaParts = splitTopLevel(name, on: ",")
            if commaParts.count >= 2 {
                // "Family, Given" or "Family, Jr, Given"
                return BibPerson(family: clean(commaParts[0]), given: clean(commaParts.last ?? ""))
            }
            // "Given Family": the family name starts at the last word, extended left over lower-case particles.
            let words = splitTopLevel(name, on: " ").filter { !$0.isEmpty }
            guard words.count > 1 else { return BibPerson(family: clean(name), given: "") }
            var start = words.count - 1
            while start > 1, let first = words[start - 1].first, first.isLowercase { start -= 1 }
            return BibPerson(family: clean(words[start...].joined(separator: " ")), given: clean(words[..<start].joined(separator: " ")))
        }
    }

    /// Splits on a separator that is outside braces.
    private func splitTopLevel(_ text: String, on separator: String) -> [String] {
        var parts: [String] = []
        var current = ""
        var depth = 0
        let chars = Array(text)
        let sep = Array(separator)
        var k = 0
        while k < chars.count {
            let c = chars[k]
            if c == "{" { depth += 1 } else if c == "}" { depth -= 1 }
            if depth == 0, separator != "{", k + sep.count <= chars.count, Array(chars[k..<(k + sep.count)]) == sep {
                parts.append(current); current = ""; k += sep.count; continue
            }
            if separator == "{", c == "{" { parts.append(current); current = ""; k += 1; continue }
            current.append(c)
            k += 1
        }
        parts.append(current)
        return parts
    }

    // MARK: LaTeX → text

    private func clean(_ raw: String) -> String { LaTeXText.plain(raw) }
}

/// Turns the LaTeX that BibTeX files carry (accents, braces, dashes) into plain Unicode text.
enum LaTeXText {
    private static let accents: [Character: String] = [
        "'": "\u{0301}", "`": "\u{0300}", "^": "\u{0302}", "\"": "\u{0308}", "~": "\u{0303}", "=": "\u{0304}", ".": "\u{0307}",
    ]
    private static let letterAccents: [Character: String] = [
        "c": "\u{0327}", "v": "\u{030C}", "u": "\u{0306}", "H": "\u{030B}", "k": "\u{0328}", "r": "\u{030A}",
    ]
    private static let special: [(String, String)] = [
        ("\\ss", "ß"), ("\\ae", "æ"), ("\\AE", "Æ"), ("\\oe", "œ"), ("\\OE", "Œ"), ("\\aa", "å"), ("\\AA", "Å"),
        ("\\o", "ø"), ("\\O", "Ø"), ("\\l", "ł"), ("\\L", "Ł"), ("\\i", "ı"), ("\\j", "ȷ"),
        ("\\&", "&"), ("\\%", "%"), ("\\$", "$"), ("\\_", "_"), ("\\#", "#"), ("---", "—"), ("--", "–"),
    ]

    static func plain(_ raw: String) -> String {
        var t = raw
        // Accent commands: \'e  \'{e}  {\'e}  \c{c}  \v s
        t = replace(#"\\([\'`^\"~=.])\s*\{?\s*\\?([A-Za-z])\s*\}?"#, in: t) { m in
            guard let mark = accents[Character(m[1])] else { return m[0] }
            return (m[2] == "i" && m[0].contains("\\i") ? "i" : m[2]) + mark
        }
        t = replace(#"\\([cvuHkr])(?:\s*\{\s*([A-Za-z])\s*\}|\s+([A-Za-z]))"#, in: t) { m in
            guard let mark = letterAccents[Character(m[1])] else { return m[0] }
            return (m[2].isEmpty ? m[3] : m[2]) + mark
        }
        for (from, to) in special { t = t.replacingOccurrences(of: from, with: to) }
        // Remaining commands (\textit, \emph, \url ...) lose their name, keep their argument.
        t = replace(#"\\[A-Za-z]+\*?\s*"#, in: t) { _ in "" }
        t = t.replacingOccurrences(of: "{", with: "").replacingOccurrences(of: "}", with: "")
        t = t.replacingOccurrences(of: "~", with: " ")
        t = t.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        return t.precomposedStringWithCanonicalMapping
    }

    private static func replace(_ pattern: String, in text: String, _ transform: ([String]) -> String) -> String {
        guard let re = try? NSRegularExpression(pattern: pattern) else { return text }
        let ns = text as NSString
        var out = ""
        var last = 0
        for match in re.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            out += ns.substring(with: NSRange(location: last, length: match.range.location - last))
            let groups = (0..<match.numberOfRanges).map { g -> String in
                let r = match.range(at: g)
                return r.location == NSNotFound ? "" : ns.substring(with: r)
            }
            out += transform(groups)
            last = match.range.location + match.range.length
        }
        out += ns.substring(from: last)
        return out
    }
}
