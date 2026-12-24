import Foundation

/// The manuscript as one string of sheets, with re-ordering that is tried out before it is applied.
///
/// Moves are kept as a list and replayed on the current model, so sheets added or removed
/// elsewhere in the meantime are taken into account, and undo is just dropping the last move.
public struct Storyline: Equatable, Sendable {
    /// A chapter, or the inbox when `chapterID` is nil.
    public struct Section: Equatable, Sendable {
        public var chapterID: String?
        public var sheetIDs: [String]
        /// Sheets of this chapter without a position in it. Always empty for the inbox.
        public var loose: Set<String>
    }

    public struct Move: Equatable, Sendable {
        public var sheetID: String
        public var toChapter: String?
        /// Insert ahead of this sheet; nil means at the end of the section.
        public var before: String?

        public init(_ sheetID: String, to chapter: String?, before: String? = nil) {
            self.sheetID = sheetID
            self.toChapter = chapter
            self.before = before
        }
    }

    /// Chapters in trunk order, then the inbox.
    public var sections: [Section]

    public init(outline: Outline) {
        sections = outline.chapters.map {
            Section(chapterID: $0.chapterID, sheetIDs: $0.placed + $0.loose, loose: Set($0.loose))
        }
        sections.append(Section(chapterID: nil, sheetIDs: outline.inbox, loose: []))
    }

    public func applying(_ moves: [Move]) -> Storyline {
        var copy = self
        moves.forEach { copy.apply($0) }
        return copy
    }

    private mutating func apply(_ move: Move) {
        guard move.sheetID != move.before,
              let from = sections.firstIndex(where: { $0.sheetIDs.contains(move.sheetID) }),
              let to = sections.firstIndex(where: { $0.chapterID == move.toChapter }) else { return }
        sections[from].sheetIDs.removeAll { $0 == move.sheetID }
        sections[from].loose.remove(move.sheetID)
        let index = move.before.flatMap { sections[to].sheetIDs.firstIndex(of: $0) }
        sections[to].sheetIDs.insert(move.sheetID, at: index ?? sections[to].sheetIDs.count)
        // Dropped somewhere on purpose, so it now has a place (the inbox has no order).
    }

    /// The order a chapter would get in the manuscript.
    public func order(ofChapter chapterID: String) -> [String] {
        guard let section = sections.first(where: { $0.chapterID == chapterID }) else { return [] }
        return section.sheetIDs.filter { !section.loose.contains($0) }
    }

    public struct Changes: Equatable, Sendable {
        /// New manuscript order, only for chapters whose order differs.
        public var orders: [String: [String]]
        /// Sheets that move to another chapter (nil = inbox).
        public var chapters: [String: String?]
        public var isEmpty: Bool { orders.isEmpty && chapters.isEmpty }
    }

    public func changes(from base: Storyline) -> Changes {
        func membership(_ line: Storyline) -> [String: String?] {
            var result: [String: String?] = [:]
            for section in line.sections { for id in section.sheetIDs { result[id] = .some(section.chapterID) } }
            return result
        }
        let before = membership(base)
        var changes = Changes(orders: [:], chapters: [:])
        for (id, chapter) in membership(self) where before[id] != .some(chapter) { changes.chapters[id] = .some(chapter) }
        for case let chapter? in sections.map(\.chapterID) where order(ofChapter: chapter) != base.order(ofChapter: chapter) {
            changes.orders[chapter] = order(ofChapter: chapter)
        }
        return changes
    }
}
