import Foundation

// Creating trunk items from the UI ("select, or create if missing").

extension Trunk {
    /// Lowercase, dash-separated, ASCII-ish slug. Empty if nothing usable.
    public static func slug(_ text: String) -> String {
        let folded = text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).lowercased()
        var out = ""
        for ch in folded {
            if ch.isLetter || ch.isNumber {
                out.append(ch)
            } else if !out.isEmpty && out.last != "-" {
                out.append("-")
            }
        }
        var trimmed = String(out.prefix(32))
        while trimmed.hasSuffix("-") { trimmed.removeLast() }
        return trimmed
    }

    var allIDs: Set<String> {
        Set(chapters.map(\.id) + allResearchQuestions.map(\.id) + themes.map(\.id))
    }

    func uniqueID(prefix: String, from title: String) -> String {
        let s = Trunk.slug(title)
        let base = "\(prefix)-\(s.isEmpty ? "item" : s)"
        let taken = allIDs
        if !taken.contains(base) { return base }
        var n = 2
        while taken.contains("\(base)-\(n)") { n += 1 }
        return "\(base)-\(n)"
    }

    /// Adds a chapter at the end and returns its ID.
    @discardableResult
    public mutating func addChapter(title: String) -> String {
        let id = uniqueID(prefix: "ch", from: title)
        chapters.append(Chapter(id: id, title: title))
        return id
    }

    @discardableResult
    public mutating func addTheme(name: String) -> String {
        let id = uniqueID(prefix: "th", from: name)
        themes.append(Theme(id: id, name: name))
        return id
    }

    /// Adds a research question (top level, or under `parent`) and returns its ID.
    /// Returns `nil`, changing nothing, if `parent` does not exist.
    /// IDs are short and numbered (`rq-1`, `rq-2`, …), never derived from the long text.
    @discardableResult
    public mutating func addResearchQuestion(text: String, parent: String? = nil) -> String? {
        var n = 1
        let taken = allIDs
        while taken.contains("rq-\(n)") { n += 1 }
        let new = ResearchQuestion(id: "rq-\(n)", text: text)

        guard let parent else {
            researchQuestions.append(new)
            return new.id
        }
        func insert(into list: inout [ResearchQuestion]) -> Bool {
            for i in list.indices {
                if list[i].id == parent { list[i].children.append(new); return true }
                if insert(into: &list[i].children) { return true }
            }
            return false
        }
        return insert(into: &researchQuestions) ? new.id : nil
    }
}
