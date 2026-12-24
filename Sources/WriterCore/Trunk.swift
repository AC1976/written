import Foundation

/// The "framework" of the PhD: research questions, chapters and themes.
/// Lives in `trunk.yaml`. Sheets point into it by stable ID.
public struct Trunk: Codable, Equatable, Sendable {
    public var researchQuestions: [ResearchQuestion]
    public var chapters: [Chapter]
    public var themes: [Theme]
    /// Path to the `.bib` file: relative to the project folder, or absolute (e.g. a
    /// Better BibTeX auto-export). Nil means "use refs.bib in the project folder".
    public var bibliography: String?

    public init(
        researchQuestions: [ResearchQuestion] = [],
        chapters: [Chapter] = [],
        themes: [Theme] = [],
        bibliography: String? = nil
    ) {
        self.researchQuestions = researchQuestions
        self.chapters = chapters
        self.themes = themes
        self.bibliography = bibliography
    }

    // Tolerate hand-edited files that omit empty sections.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        researchQuestions = try c.decodeIfPresent([ResearchQuestion].self, forKey: .researchQuestions) ?? []
        chapters = try c.decodeIfPresent([Chapter].self, forKey: .chapters) ?? []
        themes = try c.decodeIfPresent([Theme].self, forKey: .themes) ?? []
        bibliography = try c.decodeIfPresent(String.self, forKey: .bibliography)
    }
}

public struct ResearchQuestion: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var text: String
    public var children: [ResearchQuestion]

    public init(id: String, text: String, children: [ResearchQuestion] = []) {
        self.id = id
        self.text = text
        self.children = children
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        text = try c.decode(String.self, forKey: .text)
        children = try c.decodeIfPresent([ResearchQuestion].self, forKey: .children) ?? []
    }
}

public struct Chapter: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var title: String
    /// Ordered IDs of the sheets *placed* in this chapter. Sheets that merely
    /// propose this chapter (but are not listed here) are "loose".
    public var order: [String]

    public init(id: String, title: String, order: [String] = []) {
        self.id = id
        self.title = title
        self.order = order
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        title = try c.decode(String.self, forKey: .title)
        order = try c.decodeIfPresent([String].self, forKey: .order) ?? []
    }
}

public struct Theme: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var name: String

    public init(id: String, name: String) {
        self.id = id
        self.name = name
    }
}

// MARK: - Lookup

extension Trunk {
    public func chapter(id: String) -> Chapter? {
        chapters.first { $0.id == id }
    }

    /// All research questions, flattened depth-first.
    public var allResearchQuestions: [ResearchQuestion] {
        func walk(_ qs: [ResearchQuestion]) -> [ResearchQuestion] {
            qs.flatMap { [$0] + walk($0.children) }
        }
        return walk(researchQuestions)
    }

    /// The question that lists `id` as a sub-question, or `nil` for top-level or unknown IDs.
    public func parentResearchQuestion(of id: String) -> ResearchQuestion? {
        allResearchQuestions.first { $0.children.contains { $0.id == id } }
    }

    public func hasResearchQuestion(id: String) -> Bool {
        allResearchQuestions.contains { $0.id == id }
    }
}

// MARK: - Placement mutation

extension Trunk {
    /// Places a sheet in a chapter's ordered list, removing it from any other
    /// list first. `index == nil` appends. The caller must also set the sheet's
    /// `chapter` field to match (the sheet owns membership).
    /// Returns `false` if the chapter does not exist (nothing changes).
    @discardableResult
    public mutating func place(sheetID: String, inChapter chapterID: String, at index: Int? = nil) -> Bool {
        guard chapters.contains(where: { $0.id == chapterID }) else { return false }
        unplace(sheetID: sheetID)
        let ci = chapters.firstIndex { $0.id == chapterID }!
        let clamped = min(max(index ?? chapters[ci].order.count, 0), chapters[ci].order.count)
        chapters[ci].order.insert(sheetID, at: clamped)
        return true
    }

    /// Removes a sheet from every chapter's ordered list (it becomes loose or inbox).
    public mutating func unplace(sheetID: String) {
        for i in chapters.indices {
            chapters[i].order.removeAll { $0 == sheetID }
        }
    }
}
