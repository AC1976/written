import Foundation

/// How a sheet currently relates to the manuscript.
public enum Placement: Equatable, Sendable {
    /// No (valid) chapter set.
    case inbox
    /// Chapter proposed, but not yet in the chapter's ordered list.
    case proposed(chapter: String)
    /// In the chapter's ordered list at `index`.
    case placed(chapter: String, index: Int)
}

public struct ChapterOutline: Equatable, Sendable {
    public var chapterID: String
    /// Sheet IDs in manuscript order.
    public var placed: [String]
    /// Sheets proposing this chapter but not yet ordered, oldest first.
    public var loose: [String]
}

public enum OutlineIssue: Equatable, Sendable {
    /// A sheet names a chapter that is not in the trunk (treated as inbox).
    case unknownChapter(sheet: String, chapter: String)
    case unknownResearchQuestion(sheet: String, rq: String)
    /// A chapter's order lists a sheet that does not exist.
    case orderedSheetMissing(chapter: String, sheet: String)
    /// A chapter's order lists a sheet whose own `chapter` says otherwise (sheet wins).
    case orderedSheetElsewhere(chapter: String, sheet: String)
    case duplicateOrderEntry(chapter: String, sheet: String)
    case duplicateSheetID(String)
}

/// The result of reconciling the trunk (structure + order) with the sheets (membership).
///
/// Rules: a sheet owns *which chapter* it proposes; the trunk owns the *order*
/// of placed sheets. Where they disagree the sheet wins, and the disagreement is
/// reported rather than treated as fatal.
public struct Outline: Equatable, Sendable {
    public var chapters: [ChapterOutline]
    public var inbox: [String]
    public var issues: [OutlineIssue]
    /// The trunk with stale order entries pruned. Persist this to heal the file.
    public var normalizedTrunk: Trunk

    public func placement(of sheetID: String) -> Placement {
        for c in chapters {
            if let i = c.placed.firstIndex(of: sheetID) { return .placed(chapter: c.chapterID, index: i) }
            if c.loose.contains(sheetID) { return .proposed(chapter: c.chapterID) }
        }
        return .inbox
    }

    public static func reconcile(trunk: Trunk, sheets: [Sheet]) -> Outline {
        var issues: [OutlineIssue] = []

        // Index sheets; first occurrence of an ID wins.
        var byID: [String: Sheet] = [:]
        var unique: [Sheet] = []
        for s in sheets {
            if byID[s.id] == nil {
                byID[s.id] = s
                unique.append(s)
            } else {
                issues.append(.duplicateSheetID(s.id))
            }
        }
        let ordered = unique.sorted { ($0.created, $0.id) < ($1.created, $1.id) }

        let chapterIDs = Set(trunk.chapters.map(\.id))

        // Which chapter does each sheet validly claim?
        var claimed: [String: String] = [:]   // sheetID -> chapterID
        var inbox: [String] = []
        for s in ordered {
            for rq in s.researchQuestions where !trunk.hasResearchQuestion(id: rq) {
                issues.append(.unknownResearchQuestion(sheet: s.id, rq: rq))
            }
            if let ch = s.chapter {
                if chapterIDs.contains(ch) { claimed[s.id] = ch } else {
                    issues.append(.unknownChapter(sheet: s.id, chapter: ch))
                    inbox.append(s.id)
                }
            } else {
                inbox.append(s.id)
            }
        }

        var normalized = trunk
        var outlines: [ChapterOutline] = []
        var placedAnywhere = Set<String>()

        for (ci, chapter) in trunk.chapters.enumerated() {
            var placed: [String] = []
            var inThisChapter = Set<String>()
            for sid in chapter.order {
                guard byID[sid] != nil else {
                    issues.append(.orderedSheetMissing(chapter: chapter.id, sheet: sid)); continue
                }
                guard claimed[sid] == chapter.id else {
                    issues.append(.orderedSheetElsewhere(chapter: chapter.id, sheet: sid)); continue
                }
                guard inThisChapter.insert(sid).inserted else {
                    issues.append(.duplicateOrderEntry(chapter: chapter.id, sheet: sid)); continue
                }
                placed.append(sid)
                placedAnywhere.insert(sid)
            }
            let loose = ordered.map(\.id).filter { claimed[$0] == chapter.id && !inThisChapter.contains($0) }
            normalized.chapters[ci].order = placed
            outlines.append(ChapterOutline(chapterID: chapter.id, placed: placed, loose: loose))
        }

        return Outline(chapters: outlines, inbox: inbox, issues: issues, normalizedTrunk: normalized)
    }
}
