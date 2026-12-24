#if canImport(AppKit)
import AppKit
import Testing
import WriterCore
@testable import WriterRender

@Suite struct RendererTests {
    let renderer = MarkdownRenderer()

    private func attrs(_ s: NSAttributedString, at needle: String) -> [NSAttributedString.Key: Any]? {
        let r = (s.string as NSString).range(of: needle)
        guard r.location != NSNotFound else { return nil }
        return s.attributes(at: r.location, effectiveRange: nil)
    }

    @Test func firstLineIsTitle() {
        let s = renderer.render("My title\n\nSome text here.")
        #expect((attrs(s, at: "My title")?[.font] as? NSFont)?.pointSize == 38)
        #expect((attrs(s, at: "Some text")?[.font] as? NSFont)?.pointSize == 18)
    }

    @Test func headingFirstIsNotDoubledAsTitle() {
        let s = renderer.render("# Heading\n\ntext")
        #expect(s.string.contains("Heading"))
        #expect(!s.string.contains("#"))
    }

    @Test func emphasisAndSoftBreaks() {
        let s = renderer.render("Title\n\nsome *slanted* and **heavy**\nsecond line")
        let italic = (attrs(s, at: "slanted")?[.font] as? NSFont)?.fontDescriptor.symbolicTraits.contains(.italic)
        let bold = (attrs(s, at: "heavy")?[.font] as? NSFont)?.fontDescriptor.symbolicTraits.contains(.bold)
        #expect(italic == true)
        #expect(bold == true)
        #expect(s.string.contains("heavy second line"))
    }

    @Test func citationsBecomeChips() {
        let s = renderer.render("Title\n\nAs shown [@smith2020, p. 4] and by @doe19 too.")
        #expect(attrs(s, at: "[@smith2020, p. 4]")?[.backgroundColor] != nil)
        #expect(attrs(s, at: "@doe19")?[.backgroundColor] != nil)
        #expect(attrs(s, at: "As shown")?[.backgroundColor] == nil)
    }

    @Test func citationsNotPaintedInCode() {
        let s = renderer.render("Title\n\n`[@x]` is code.")
        let a = attrs(s, at: "[@x]")
        #expect((a?[.backgroundColor] as? NSColor) == renderer.style.codeBackground)
    }

    @Test func listsAndQuotes() {
        let s = renderer.render("Title\n\n- one\n- two\n\n1. first\n2. second\n\n> quoted")
        #expect(s.string.contains("•\tone"))
        #expect(s.string.contains("2.\tsecond"))
        #expect(s.string.contains("quoted"))
    }

    @Test func linksCarryURL() {
        let s = renderer.render("Title\n\nsee [site](https://example.com)")
        #expect(attrs(s, at: "site")?[.link] as? URL == URL(string: "https://example.com"))
    }

    @Test func emptyBodyIsFine() {
        #expect(renderer.render("").length == 0)
    }
}
#endif

#if canImport(AppKit)
@Suite struct RendererBibliographyTests {
    let bib = Bibliography.parse("@book{smith2020, author={Smith, Jane}, title={T}, year={2020}}")

    @Test func citesBecomeNumberedFootnotes() {
        let r = MarkdownRenderer(bibliography: bib)
        let s = r.render("Title\n\nFirst claim [@smith2020, p. 4]. Second^[Vgl. anders @smith2020.] here.\n\nAnd @smith2020 says so.")
        #expect(s.string.contains("First claim.1 Second2 here."))
        #expect(s.string.contains("1\tSmith 2020, p. 4."))
        #expect(s.string.contains("2\tVgl. anders Smith 2020."))
        #expect(s.string.contains("And Smith (2020) says so."))
        #expect(!s.string.contains("@"))
        #expect(!s.string.contains("^"))
    }

    @Test func missingKeysAreFlagged() {
        let r = MarkdownRenderer(bibliography: bib)
        let s = r.render("Title\n\nSee [@nope].")
        let range = (s.string as NSString).range(of: "@nope")
        #expect(range.location != NSNotFound)
        #expect((s.attribute(.foregroundColor, at: range.location, effectiveRange: nil) as? NSColor) == r.style.warning)
    }

    @Test func noBibliographyKeepsRawCites() {
        let s = MarkdownRenderer().render("Title\n\nSee [@smith2020].")
        #expect(s.string.contains("[@smith2020]"))
    }
}
#endif
