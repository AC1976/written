import Foundation
import Testing
@testable import WriterCore

@Suite struct EditingTests {
    @Test func slugs() {
        #expect(Trunk.slug("Research Design & Methods") == "research-design-methods")
        #expect(Trunk.slug("  Café  Society!! ") == "cafe-society")
        #expect(Trunk.slug("???") == "")
        #expect(!Trunk.slug(String(repeating: "word ", count: 20)).hasSuffix("-"))
    }

    @Test func chapterIDsAreReadableAndUnique() {
        var t = Trunk()
        let a = t.addChapter(title: "Method")
        let b = t.addChapter(title: "Method")
        let c = t.addChapter(title: "???")
        #expect(a == "ch-method")
        #expect(b == "ch-method-2")
        #expect(c == "ch-item")
        #expect(t.chapters.map(\.title) == ["Method", "Method", "???"])
    }

    @Test func researchQuestionsAreNumberedAndNestable() {
        var t = Trunk()
        let q1 = t.addResearchQuestion(text: "How does X shape Y in long-form practice?")
        let q2 = t.addResearchQuestion(text: "Sub", parent: q1)
        let orphan = t.addResearchQuestion(text: "Nope", parent: "rq-99")
        #expect(q1 == "rq-1")
        #expect(q2 == "rq-2")
        #expect(orphan == nil)
        #expect(t.researchQuestions[0].children.map(\.id) == ["rq-2"])
        #expect(t.allResearchQuestions.count == 2)
    }

    @Test func themesDoNotCollideWithOtherIDs() {
        var t = Trunk()
        _ = t.addTheme(name: "Mediation")
        #expect(t.addTheme(name: "mediation") == "th-mediation-2")
    }

    @Test func citationKeys() {
        #expect(Citations.keys(in: "See [@patton2015, p. 264; @smith:2020a].") == ["patton2015", "smith:2020a"])
        #expect(Citations.keys(in: "Doe says -@doe99 and again @doe99.") == ["doe99"])
        #expect(Citations.keys(in: "mail a@b.com, or cite @key.") == ["key"])
        #expect(Citations.keys(in: "@a @b @a") == ["a", "b"])
        #expect(Citations.keys(in: "no cites here @ all").isEmpty)
    }

    @Test func citationRangesCoverAtAndKey() {
        let text = "see @a and [@b, p. 3] é @c"
        let ns = text as NSString
        #expect(Citations.ranges(in: text).map { ns.substring(with: $0) } == ["@a", "@b", "@c"])
    }

    @Test func parentOfSubQuestion() {
        var t = Trunk()
        let q1 = t.addResearchQuestion(text: "Top")!
        let q2 = t.addResearchQuestion(text: "Sub", parent: q1)!
        #expect(t.parentResearchQuestion(of: q2)?.id == q1)
        #expect(t.parentResearchQuestion(of: q1) == nil)
        #expect(t.parentResearchQuestion(of: "nope") == nil)
    }

    @Test func frontMatterYAMLMatchesMarkdown() throws {
        let s = Sheet(id: "sheet-z", chapter: "ch1", body: "Body\n")
        let md = try s.markdown()
        #expect(md == "---\n\(try s.frontMatterYAML())---\nBody\n")
        #expect(try Sheet(markdown: md) == s)
    }
}
