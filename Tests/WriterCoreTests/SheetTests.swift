import Foundation
import Testing
@preconcurrency import Yams
@testable import WriterCore

@Suite struct SheetTests {
    static let sample = """
    ---
    id: sheet-a
    rq: [rq-1a, rq-2]
    chapter: ch-method
    status: draft
    created: 2026-03-12T09:14:00Z
    modified: 2026-03-14T16:02:00Z
    supervisor_note: check Patton again
    ---
    Purposive sampling is chosen [@patton2015, p. 264].

    Second paragraph.
    """

    @Test func parsesKnownFields() throws {
        let s = try Sheet(markdown: Self.sample)
        #expect(s.id == "sheet-a")
        #expect(s.researchQuestions == ["rq-1a", "rq-2"])
        #expect(s.chapter == "ch-method")
        #expect(s.status == .draft)
        #expect(s.body.hasPrefix("Purposive sampling"))
        #expect(s.created < s.modified)
    }

    @Test func roundTripPreservesEverythingIncludingUnknownKeys() throws {
        let s = try Sheet(markdown: Self.sample)
        #expect(s.extraFrontMatter.map(\.key) == ["supervisor_note"])
        let again = try Sheet(markdown: s.markdown())
        #expect(again == s)
        #expect(again.body == s.body)
    }

    @Test func bodyIsPreservedByteForByte() throws {
        var s = Sheet(id: "sheet-b", body: "  indented\n\n---\nnot front matter\n\ntrailing\n\n")
        s.created = Date(timeIntervalSince1970: 1_700_000_000)
        s.modified = s.created
        let again = try Sheet(markdown: s.markdown())
        #expect(again.body == s.body)
    }

    @Test func absentChapterMeansInbox() throws {
        let s = try Sheet(markdown: "---\nid: x\n---\nhi")
        #expect(s.chapter == nil)
        #expect(!(try s.markdown()).contains("chapter:"))
    }

    @Test func rejectsBadInput() {
        #expect(throws: SheetParseError.missingFrontMatter) { try Sheet(markdown: "no front matter") }
        #expect(throws: SheetParseError.unterminatedFrontMatter) { try Sheet(markdown: "---\nid: x\nbody") }
        #expect(throws: SheetParseError.missingID) { try Sheet(markdown: "---\nstatus: draft\n---\n") }
        #expect(throws: SheetParseError.invalidStatus("bogus")) { try Sheet(markdown: "---\nid: x\nstatus: bogus\n---\n") }
    }

    @Test func toleratesScalarRQ() throws {
        let s = try Sheet(markdown: "---\nid: x\nrq: rq-1\n---\n")
        #expect(s.researchQuestions == ["rq-1"])
    }
}

@Suite struct OutlineTests {
    static let trunk = Trunk(
        researchQuestions: [ResearchQuestion(id: "rq-1", text: "Q", children: [ResearchQuestion(id: "rq-1a", text: "q")])],
        chapters: [Chapter(id: "ch1", title: "Intro"), Chapter(id: "ch2", title: "Method")]
    )

    func sheet(_ id: String, chapter: String? = nil, at t: TimeInterval = 0, rq: [String] = []) -> Sheet {
        Sheet(id: id, researchQuestions: rq, chapter: chapter, created: Date(timeIntervalSince1970: t))
    }

    @Test func threeLevelsOfPlacement() {
        var trunk = Self.trunk
        trunk.chapters[1].order = ["placed"]
        let sheets = [
            sheet("inbox"),
            sheet("loose", chapter: "ch2", at: 1),
            sheet("placed", chapter: "ch2", at: 2),
        ]
        let o = Outline.reconcile(trunk: trunk, sheets: sheets)
        #expect(o.placement(of: "inbox") == .inbox)
        #expect(o.placement(of: "loose") == .proposed(chapter: "ch2"))
        #expect(o.placement(of: "placed") == .placed(chapter: "ch2", index: 0))
        #expect(o.issues.isEmpty)
    }

    @Test func orderIsHonouredAndLooseIsOldestFirst() {
        var trunk = Self.trunk
        trunk.chapters[0].order = ["c", "a"]
        let sheets = [
            sheet("a", chapter: "ch1", at: 1), sheet("b", chapter: "ch1", at: 3),
            sheet("c", chapter: "ch1", at: 2), sheet("d", chapter: "ch1", at: 4),
        ]
        let o = Outline.reconcile(trunk: trunk, sheets: sheets)
        #expect(o.chapters[0].placed == ["c", "a"])
        #expect(o.chapters[0].loose == ["b", "d"])
    }

    @Test func sheetWinsWhenItsChapterDisagreesWithTheOrderList() {
        var trunk = Self.trunk
        trunk.chapters[0].order = ["s"]
        let o = Outline.reconcile(trunk: trunk, sheets: [sheet("s", chapter: "ch2")])
        #expect(o.issues == [.orderedSheetElsewhere(chapter: "ch1", sheet: "s")])
        #expect(o.placement(of: "s") == .proposed(chapter: "ch2"))
        #expect(o.normalizedTrunk.chapters[0].order.isEmpty)
    }

    @Test func danglingReferencesAreReportedNotFatal() {
        var trunk = Self.trunk
        trunk.chapters[0].order = ["ghost", "s", "s"]
        let sheets = [
            sheet("s", chapter: "ch1"),
            sheet("lost", chapter: "ch-deleted", rq: ["rq-nope", "rq-1a"]),
        ]
        let o = Outline.reconcile(trunk: trunk, sheets: sheets)
        #expect(o.issues.contains(.orderedSheetMissing(chapter: "ch1", sheet: "ghost")))
        #expect(o.issues.contains(.duplicateOrderEntry(chapter: "ch1", sheet: "s")))
        #expect(o.issues.contains(.unknownChapter(sheet: "lost", chapter: "ch-deleted")))
        #expect(o.issues.contains(.unknownResearchQuestion(sheet: "lost", rq: "rq-nope")))
        #expect(!o.issues.contains(.unknownResearchQuestion(sheet: "lost", rq: "rq-1a")))
        #expect(o.inbox == ["lost"])
        #expect(o.normalizedTrunk.chapters[0].order == ["s"])
    }

    @Test func duplicateSheetIDsAreFlagged() {
        let o = Outline.reconcile(trunk: Self.trunk, sheets: [sheet("x"), sheet("x")])
        #expect(o.issues == [.duplicateSheetID("x")])
        #expect(o.inbox == ["x"])
    }

    @Test func placeMovesBetweenChaptersAndClampsIndex() {
        var t = Self.trunk
        let r1 = t.place(sheetID: "a", inChapter: "ch1")
        let r2 = t.place(sheetID: "b", inChapter: "ch1", at: 0)
        #expect(r1 && r2)
        #expect(t.chapters[0].order == ["b", "a"])
        let r3 = t.place(sheetID: "a", inChapter: "ch2", at: 99)
        #expect(r3)
        #expect(t.chapters[0].order == ["b"])
        #expect(t.chapters[1].order == ["a"])
        let r4 = t.place(sheetID: "a", inChapter: "nope")
        #expect(!r4)
        #expect(t.chapters[1].order == ["a"])   // unchanged on failure
        t.unplace(sheetID: "a")
        #expect(t.chapters[1].order.isEmpty)
    }
}

@Suite struct ProjectTests {
    func tempDir() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("writer-\(UUID().uuidString).writer")
        return url
    }

    @Test func trunkYAMLRoundTripsAndToleratesOmittedSections() throws {
        var trunk = OutlineTests.trunk
        trunk.chapters[0].order = ["a", "b"]
        trunk.themes = [Theme(id: "th-1", name: "Mediation")]
        let yaml = try YAMLEncoder().encode(trunk)
        #expect(try YAMLDecoder().decode(Trunk.self, from: yaml) == trunk)

        let minimal = try YAMLDecoder().decode(Trunk.self, from: "chapters:\n  - id: c\n    title: C\n")
        #expect(minimal.chapters == [Chapter(id: "c", title: "C")])
        #expect(minimal.researchQuestions.isEmpty)
    }

    @Test func createSaveLoadRoundTrip() throws {
        let root = try tempDir()
        defer { try? FileManager.default.removeItem(at: root) }

        var project = try Project.create(at: root)
        project.trunk.chapters = [Chapter(id: "ch1", title: "Intro")]
        let sheet = Sheet(chapter: "ch1", body: "Hello [@key].\n")
        project.trunk.place(sheetID: sheet.id, inChapter: "ch1")
        try project.save(sheet)
        try project.saveTrunk()

        let loaded = try Project.load(from: root)
        #expect(loaded.loadIssues.isEmpty)
        #expect(loaded.sheets.count == 1)
        #expect(loaded.sheets[0].body == "Hello [@key].\n")
        #expect(loaded.outline.chapters[0].placed == [sheet.id])
        #expect(loaded.fileNames[sheet.id] == project.fileNames[sheet.id])
    }

    @Test func badFilesBecomeIssuesAndAreNotOverwritten() throws {
        let root = try tempDir()
        defer { try? FileManager.default.removeItem(at: root) }
        let project = try Project.create(at: root)
        let bad = project.sheetsURL.appendingPathComponent("broken.md")
        try "---\nstatus: draft\n---\nno id".write(to: bad, atomically: true, encoding: .utf8)

        let loaded = try Project.load(from: root)
        #expect(loaded.sheets.isEmpty)
        #expect(loaded.loadIssues.map(\.file) == ["broken.md"])
        #expect(try String(contentsOf: bad, encoding: .utf8).hasSuffix("no id"))
    }

    @Test func savedSheetKeepsItsFileNameOnResave() throws {
        let root = try tempDir()
        defer { try? FileManager.default.removeItem(at: root) }
        var project = try Project.create(at: root)
        try "---\nid: hand-made\n---\nBody".write(
            to: project.sheetsURL.appendingPathComponent("my-own-name.md"), atomically: true, encoding: .utf8)

        var loaded = try Project.load(from: root)
        var s = loaded.sheets[0]
        s.body = "Edited"
        let name = try loaded.save(s)
        #expect(name == "my-own-name.md")
        #expect(try Project.load(from: root).sheets[0].body == "Edited")
        _ = project
        project = loaded
    }
}
