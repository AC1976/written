import Testing
import Foundation
@testable import WriterCore

@Suite struct BibliographyTests {
    static let sample = #"""
    @comment{ignored @article{nope, title={x}}}
    @string{mit = "MIT Press"}

    @book{smith2020,
      author = {Smith, Jane and Doe, John},
      title = {Memory and {Place}: A Study},
      year = {2020},
      publisher = mit,
    }

    @article{mueller_2019,
      author = "M{\"u}ller, Hans and van der Berg, Anna and Jos{\'e} Garc{\'\i}a",
      title = {Na{\"i}ve \textit{theories} of {R\&D}},
      journal = {Journal of Things},
      date = {2019-05-01},
    }

    @report{who2021,
      author = {{World Health Organization}},
      title = {Report},
      year = 2021,
    }

    @misc{trio,
      author = {A, Alpha and B, Beta and C, Gamma},
      title = {Three},
      year = {2018}
    }

    @misc{smith2020, title = {Duplicate}}
    """#

    let bib = Bibliography.parse(sample)

    @Test func parsesEntriesSkippingCommentsAndDuplicates() {
        #expect(bib.entries.map(\.key) == ["smith2020", "mueller_2019", "who2021", "trio"])
        #expect(bib.duplicateKeys == ["smith2020"])
        #expect(bib["smith2020"]?.title == "Memory and Place: A Study")
    }

    @Test func macrosAndNumbers() {
        #expect(bib["smith2020"]?.fields["publisher"] == "MIT Press")
        #expect(bib["who2021"]?.year == "2021")
    }

    @Test func authorsAndLabels() {
        #expect(bib["smith2020"]?.shortLabel == "Smith & Doe 2020")
        #expect(bib["trio"]?.shortLabel == "A et al. 2018")
        #expect(bib["who2021"]?.authorLabel == "World Health Organization")
        let m = bib["mueller_2019"]!
        #expect(m.authors.map(\.family) == ["Müller", "van der Berg", "García"])
        #expect(m.authors[2].given == "José")
        #expect(m.year == "2019")
    }

    @Test func latexCleanup() {
        #expect(bib["mueller_2019"]?.title == "Naïve theories of R&D")
    }

    @Test func searchRanksKeyThenAuthorThenTitle() {
        #expect(bib.search("smi").first?.key == "smith2020")
        #expect(bib.search("mül").first?.key == "mueller_2019")
        #expect(bib.search("naïve").first?.key == "mueller_2019")
        #expect(bib.search("").count == 4)
        #expect(bib.search("zzz").isEmpty)
    }

    @Test func garbageDoesNotCrash() {
        #expect(Bibliography.parse("").isEmpty)
        #expect(Bibliography.parse("@article{").isEmpty)
        #expect(Bibliography.parse("@article{k, title = {unclosed").entries.count <= 1)
        #expect(Bibliography.parse("random text @ here").isEmpty)
    }

    @Test func formatsCites() {
        let f = CiteFormatter(bibliography: bib)
        func note(_ group: String) -> String { f.footnote(group).map(\.text).joined() }
        #expect(note("[@smith2020, p. 4]") == "Smith & Doe 2020, p. 4")
        #expect(note("[see @smith2020; @trio, chap. 1]") == "see Smith & Doe 2020; A et al. 2018, chap. 1")
        #expect(note("[-@smith2020]") == "2020")
        #expect(note("[@missing]") == "@missing")
        #expect(f.formatInText(key: "smith2020") == "Smith & Doe (2020)")
        #expect(f.formatInText(key: "nope") == "@nope")
    }
}

@Suite struct ActiveTokenTests {
    @Test func findsTokenAtCaret() {
        let t = "As [see @smi"
        let r = Citations.activeToken(in: t, caret: (t as NSString).length)
        #expect(r?.query == "smi")
        #expect(r?.range == NSRange(location: 9, length: 3))
    }
    @Test func emptyQueryRightAfterAt() {
        #expect(Citations.activeToken(in: "see @", caret: 5)?.query == "")
    }
    @Test func notInEmailOrPlainText() {
        #expect(Citations.activeToken(in: "mail a@b", caret: 8) == nil)
        #expect(Citations.activeToken(in: "no cite here", caret: 12) == nil)
        #expect(Citations.activeToken(in: "@smith and", caret: 10) == nil)
    }
    @Test func worksAfterBracketAndSemicolon() {
        #expect(Citations.activeToken(in: "[@a; @b", caret: 7)?.query == "b")
        #expect(Citations.activeToken(in: "[-@x", caret: 4)?.query == "x")
    }
}

@Suite struct LegalSourceTests {
    let bib = Bibliography.parse(#"""
    @jurisdiction{hr_2019_urgenda, institution = {{HR}}, date = {2019-12-20}, ecli = {ECLI:NL:HR:2019:2006},
      shorttitle = {Urgenda}, journaltitle = {NJ}, volume = {2020}, pages = {41}}
    @jurisdiction{hr_2023_1234, institution = {{HR}}, date = {2023-06-16}, ecli = {ECLI:NL:HR:2023:913}}
    @jurisdiction{abrvs_2022_pas, institution = {{ABRvS}}, date = {2022-11-02}, shorttitle = {Porthos}}
    @report{kst_36410_3, entrysubtype = {kamerstuk}, title = {Wijziging van de Auteurswet},
      type = {Kamerstukken II}, number = {2023/24, 36410, nr. 3}, date = {2023-09-12}}
    @report{com_2021, entrysubtype = {eu-com}, author = {{Europese Commissie}}, title = {Voorstel},
      shorttitle = {Voorstel AI-verordening}, number = {COM(2021) 206 final}, date = {2021-04-21}}
    @legislation{avg, entrysubtype = {eu-verordening}, title = {Verordening (EU) 2016/679},
      shorttitle = {AVG}, date = {2016-04-27}}
    @report{edpb, author = {{EDPB} and {EDPS}}, title = {Joint Opinion}, date = {2021-06-18}}
    """#)

    @Test func labelsFollowTheKindOfSource() {
        #expect(bib["hr_2019_urgenda"]?.shortLabel == "Urgenda (HR 2019)")
        #expect(bib["hr_2023_1234"]?.shortLabel == "ECLI:NL:HR:2023:913")
        #expect(bib["kst_36410_3"]?.shortLabel == "Kamerstukken II 2023/24, 36410, nr. 3")
        #expect(bib["com_2021"]?.shortLabel == "Voorstel AI-verordening")
        #expect(bib["avg"]?.shortLabel == "AVG")
        #expect(bib["edpb"]?.shortLabel == "EDPB & EDPS 2021")
        #expect(bib["hr_2019_urgenda"]?.detail == "ECLI:NL:HR:2019:2006 · NJ 2020/41")
    }

    @Test func searchFindsNamesAndNumbers() {
        #expect(bib.search("Porthos").first?.key == "abrvs_2022_pas")
        #expect(bib.search("ECLI:NL:HR:2023").first?.key == "hr_2023_1234")
        #expect(bib.search("36410").first?.key == "kst_36410_3")
    }

    @Test func footnotesFollowTheStyleFile() {
        let f = CiteFormatter(bibliography: bib)
        #expect(f.footnote("[@hr_2019_urgenda, r.o. 5]").map(\.text).joined()
            == "HR 20 december 2019, ECLI:NL:HR:2019:2006 (Urgenda), NJ 2020/41, r.o. 5")
        #expect(f.formatInText(key: "avg") == "AVG")
    }
}
