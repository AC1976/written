import Foundation

/// Pandoc-style citation keys in running text: `[@key, p. 3; @other]`, `-@key`, `@key`.
public enum Citations {
    // A key starts with a letter, digit or underscore, may contain internal
    // punctuation, and never ends in punctuation ("@key." cites `key`).
    // The lookbehind rejects e-mail addresses like a@b.com.
    static let keyBody = #"[\p{L}\p{N}_](?:[\p{L}\p{N}_:.#$%&\-+?<>~/]*[\p{L}\p{N}_])?"#
    private static let pattern = #"(?<![\p{L}\p{N}_])@("# + keyBody + ")"

    /// Ranges (UTF-16, as `NSRange`) of every `@key` in the text, including the `@`.
    /// For syntax highlighting.
    public static func ranges(in text: String) -> [NSRange] {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        return regex.matches(in: text, range: NSRange(location: 0, length: (text as NSString).length)).map(\.range)
    }

    /// Unique keys in order of first appearance.
    public static func keys(in text: String) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        let ns = text as NSString
        var seen = Set<String>()
        var result: [String] = []
        regex.enumerateMatches(in: text, range: NSRange(location: 0, length: ns.length)) { match, _, _ in
            guard let r = match?.range(at: 1), r.location != NSNotFound else { return }
            let key = ns.substring(with: r)
            if seen.insert(key).inserted { result.append(key) }
        }
        return result
    }

    /// The `@key` being typed at the caret, if any: where the key text starts and what is typed so far.
    /// Used for autocomplete. Returns nil inside a word or an e-mail address.
    public static func activeToken(in text: String, caret: Int) -> (range: NSRange, query: String)? {
        let ns = text as NSString
        guard caret >= 0, caret <= ns.length else { return nil }
        let allowed = CharacterSet.letters.union(.decimalDigits).union(CharacterSet(charactersIn: "_:.-+/#"))
        var start = caret
        while start > 0, let u = Unicode.Scalar(ns.character(at: start - 1)), allowed.contains(u) { start -= 1 }
        guard start > 0, ns.character(at: start - 1) == 0x40 else { return nil }   // "@"
        if start >= 2, let before = Unicode.Scalar(ns.character(at: start - 2)),
           CharacterSet.letters.union(.decimalDigits).union(CharacterSet(charactersIn: "_")).contains(before) { return nil }
        let range = NSRange(location: start, length: caret - start)
        return (range, ns.substring(with: range))
    }
}
