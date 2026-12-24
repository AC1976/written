import Foundation

/// Changes one entry of a `.bib` file and leaves every other character as it was.
public enum BibFile {
    public enum EditError: Error, Equatable, LocalizedError {
        case missing(String)
        case duplicate(String)
        case changedOnDisk(String)
        case unreadable(String)

        public var errorDescription: String? {
            switch self {
            case .missing(let key): "“\(key)” is no longer in the .bib file."
            case .duplicate(let key): "The .bib file already has an entry called “\(key)”."
            case .changedOnDisk(let key): "“\(key)” was changed outside Writer since you opened it. Reopen it and make your change again."
            case .unreadable(let key): "“\(key)” has something in it Writer cannot read, so it was left alone. Fix it in a text editor."
            }
        }
    }

    private static func raws(_ text: String) -> [RawBibEntry] {
        var parser = BibParser(Array(text.unicodeScalars))
        _ = parser.run()
        return parser.raws
    }

    /// The exact text of one entry.
    public static func entryText(_ key: String, in text: String) -> String? {
        guard let raw = raws(text).first(where: { $0.key == key }) else { return nil }
        return slice(Array(text.unicodeScalars), raw.range)
    }

    /// Writes `entry` over the one called `originalKey`, or appends it when `originalKey` is nil.
    /// `expected` is the entry's text when editing began; a mismatch means someone else changed it.
    public static func saving(_ entry: String, key: String, replacing originalKey: String?,
                              expected: String? = nil, in text: String) throws -> String {
        // Keep the file's own line endings (Windows files use CR LF).
        let newline = text.unicodeScalars.contains("\r") ? "\r\n" : "\n"
        let entry = entry.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\n", with: newline)
        let all = raws(text)
        if key != originalKey, all.contains(where: { $0.key == key }) { throw EditError.duplicate(key) }
        guard let originalKey else {
            if text.isEmpty { return entry + newline }
            // One blank line between the last entry and the new one.
            let ends = text.unicodeScalars.reversed().prefix { $0 == "\n" || $0 == "\r" }.filter { $0 == "\n" }.count
            return text + String(repeating: newline, count: max(0, 2 - ends)) + entry + newline
        }
        let target = try editable(originalKey, among: all, expected: expected, in: text)
        return replace(target.range, with: entry, in: text)
    }

    public static func removing(_ key: String, expected: String? = nil, from text: String) throws -> String {
        let target = try editable(key, among: raws(text), expected: expected, in: text)
        let scalars = Array(text.unicodeScalars)
        var end = target.range.upperBound
        while end < scalars.count, scalars[end] == "\n" || scalars[end] == "\r" { end += 1 }
        return replace(target.range.lowerBound..<end, with: "", in: text)
    }

    private static func editable(_ key: String, among all: [RawBibEntry], expected: String?, in text: String) throws -> RawBibEntry {
        guard let target = all.first(where: { $0.key == key }) else { throw EditError.missing(key) }
        guard target.isWellFormed else { throw EditError.unreadable(key) }
        if let expected, slice(Array(text.unicodeScalars), target.range) != expected { throw EditError.changedOnDisk(key) }
        return target
    }

    private static func slice(_ scalars: [Unicode.Scalar], _ range: Range<Int>) -> String {
        var out = ""
        out.unicodeScalars.append(contentsOf: scalars[range])
        return out
    }

    private static func replace(_ range: Range<Int>, with new: String, in text: String) -> String {
        let scalars = Array(text.unicodeScalars)
        return slice(scalars, 0..<range.lowerBound) + new + slice(scalars, range.upperBound..<scalars.count)
    }
}
