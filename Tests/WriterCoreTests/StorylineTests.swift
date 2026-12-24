import Testing
@testable import WriterCore

@Suite struct StorylineTests {
    let base = Storyline(outline: Outline.reconcile(
        trunk: Trunk(chapters: [Chapter(id: "ch-a", title: "A", order: ["1", "2"]), Chapter(id: "ch-b", title: "B")]),
        sheets: [Sheet(id: "1", chapter: "ch-a"), Sheet(id: "2", chapter: "ch-a"),
                 Sheet(id: "3", chapter: "ch-a"), Sheet(id: "4")]))

    @Test func startsAsTheModelIs() {
        #expect(base.sections.map(\.sheetIDs) == [["1", "2", "3"], [], ["4"]])
        #expect(base.order(ofChapter: "ch-a") == ["1", "2"])   // 3 is loose
        #expect(base.changes(from: base).isEmpty)
    }

    @Test func reorderWithinChapter() {
        let c = base.applying([.init("2", to: "ch-a", before: "1")]).changes(from: base)
        #expect(c.orders == ["ch-a": ["2", "1"]])
        #expect(c.chapters.isEmpty)
    }

    @Test func moveToAnotherChapterAndFromInbox() {
        let line = base.applying([.init("1", to: "ch-b"), .init("4", to: "ch-b", before: "1")])
        let c = line.changes(from: base)
        #expect(c.orders == ["ch-a": ["2"], "ch-b": ["4", "1"]])
        #expect(c.chapters == ["1": "ch-b", "4": "ch-b"])
    }

    @Test func backToInbox() {
        let c = base.applying([.init("1", to: nil)]).changes(from: base)
        #expect(c.chapters["1"] == .some(nil))
        #expect(c.orders == ["ch-a": ["2"]])
    }

    @Test func untouchedLooseSheetsStayLooseAndMovedOnesArePlaced() {
        #expect(base.applying([.init("3", to: "ch-a", before: "1")]).order(ofChapter: "ch-a") == ["3", "1", "2"])
        #expect(base.applying([.init("2", to: "ch-a", before: "1")]).order(ofChapter: "ch-a") == ["2", "1"])
    }

    @Test func unknownMovesAreIgnored() {
        #expect(base.applying([.init("gone", to: "ch-a"), .init("1", to: "ch-zzz"), .init("1", to: "ch-a", before: "1")]) == base)
    }
}
