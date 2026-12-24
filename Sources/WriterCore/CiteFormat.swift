import Foundation

/// Formats Pandoc-style cites for the preview: bracketed cites as footnote text,
/// bare `@key` cites as running text.
public struct CiteFormatter: Sendable {
    public var bibliography: Bibliography

    public init(bibliography: Bibliography) { self.bibliography = bibliography }

    private static let item = try! NSRegularExpression(pattern: "(-?)@(" + Citations.keyBody + ")")

    /// The text of a footnote for one bracketed group (`[zie @a, p. 4; @b]`), or for a
    /// bare `@key`. Follows `export/leidraad/leidraad.cbx`; an approximation, not Biber.
    public func footnote(_ group: String) -> [CiteRun] {
        var inner = group
        if inner.hasPrefix("[") { inner.removeFirst() }
        if inner.hasSuffix("]") { inner.removeLast() }
        var runs: [CiteRun] = []
        for part in inner.split(separator: ";", omittingEmptySubsequences: true) {
            if !runs.isEmpty { runs.append(CiteRun("; ")) }
            runs += item(String(part))
        }
        return runs
    }

    /// A cite in running text: `@smith2020` becomes `Smith (2020)`.
    public func formatInText(key: String) -> String {
        guard let e = bibliography[key] else { return "@\(key)" }
        guard e.category == .literature else { return e.citeLabel }
        return e.year.isEmpty ? e.authorLabel : "\(e.authorLabel) (\(e.year))"
    }

    private func item(_ text: String) -> [CiteRun] {
        let ns = text as NSString
        guard let m = Self.item.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)) else {
            return [CiteRun(text.trimmingCharacters(in: .whitespaces))]
        }
        let suppress = ns.substring(with: m.range(at: 1)) == "-"
        let key = ns.substring(with: m.range(at: 2))
        let prefix = ns.substring(to: m.range.location).trimmingCharacters(in: .whitespaces)
        var suffix = ns.substring(from: m.range.location + m.range.length).trimmingCharacters(in: .whitespaces)
        if suffix.hasPrefix(",") { suffix.removeFirst(); suffix = suffix.trimmingCharacters(in: .whitespaces) }

        var runs: [CiteRun] = prefix.isEmpty ? [] : [CiteRun(prefix + " ")]
        if let e = bibliography[key] {
            runs += suppress && !e.year.isEmpty ? [CiteRun(e.year)] : reference(e)
        } else {
            runs.append(CiteRun("@\(key)"))
        }
        if !suffix.isEmpty { runs.append(CiteRun(", \(suffix)")) }
        return runs
    }

    private func reference(_ e: BibEntry) -> [CiteRun] {
        func field(_ name: String) -> String? { e.fields[name].flatMap { $0.isEmpty ? nil : $0 } }
        /// "NJ 2020/41" or "PbEU 2016, L 119/1", with the journal in italics.
        func journal(separator: String) -> [CiteRun] {
            guard let name = field("journaltitle") else { return [] }
            let place = [field("volume"), field("pages")].compactMap { $0 }.joined(separator: separator)
            return [CiteRun(name, italic: true), CiteRun(place.isEmpty ? "" : " " + place)]
        }

        switch e.category {
        case .caseLaw:
            let court = [field("institution"), field("date").map(Self.dutchDate)].compactMap { $0 }.joined(separator: " ")
            var runs = [CiteRun([court, field("number"), field("ecli")].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", "))]
            if let name = field("shorttitle") { runs += [CiteRun(" ("), CiteRun(name, italic: true), CiteRun(")")] }
            let published = journal(separator: "/")
            if !published.isEmpty { runs += [CiteRun(", ")] + published }
            if let annotator = field("annotator") { runs.append(CiteRun(", m.nt. \(annotator)")) }
            return runs
        case .legislation:
            var runs = [CiteRun(field("shorttitle") ?? field("title") ?? e.shortLabel)]
            let published = journal(separator: ", ")
            if !published.isEmpty { runs += [CiteRun(" (")] + published + [CiteRun(")")] }
            return runs
        case .parliamentary:
            guard let type = field("type"), let number = field("number") else { return [CiteRun(e.shortLabel)] }
            return [CiteRun(type, italic: true), CiteRun(" " + number)]
        case .euDocument:
            guard let number = field("number") else { return [CiteRun(e.shortLabel)] }
            return [CiteRun(number + (field("shorttitle").map { " (\($0))" } ?? ""))]
        case .literature:
            return [CiteRun(e.shortLabel)]
        }
    }

    /// `2019-12-20` becomes `20 december 2019`; anything else is left as it is.
    private static func dutchDate(_ iso: String) -> String {
        let months = ["januari", "februari", "maart", "april", "mei", "juni",
                      "juli", "augustus", "september", "oktober", "november", "december"]
        let parts = iso.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3, (1...12).contains(parts[1]) else { return iso }
        return "\(parts[2]) \(months[parts[1] - 1]) \(parts[0])"
    }
}

/// A piece of a formatted reference.
public struct CiteRun: Equatable, Sendable {
    public var text: String
    public var italic: Bool

    public init(_ text: String, italic: Bool = false) {
        self.text = text
        self.italic = italic
    }
}
