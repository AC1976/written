import Testing
import Foundation
@testable import WriterCore

@Suite struct LibraryTests {
    static let file = #"""
    % ===== header @article comment =====
    @jurisdiction{hr_2019_urgenda,
      institution  = {{HR}},
      date         = {2019-12-20},
      shorttitle   = {Urgenda},
      mystery      = {keep \& me},
      options      = {skipbib=true}
    }

    % EU
    @report{join,
      entrysubtype = {eu-com},
      author       = {{Europese Commissie} and {Hoge Vertegenwoordiger}},
      title        = {Een {EU} titel},
      number       = {P9\_TA(2023)0236},
      date         = {2023-06-20}
    }
    """# + "\n"

    @Test func untouchedDraftRoundTripsExactly() throws {
        for key in ["hr_2019_urgenda", "join"] {
            let draft = try #require(SourceDraft(key: key, in: Self.file))
            #expect(!draft.hasChanges)
            let out = try BibFile.saving(draft.entryText(), key: key, replacing: key, expected: draft.originalText, in: Self.file)
            #expect(out == Self.file)
        }
    }

    @Test func keepsWindowsLineEndings() throws {
        let file = Self.file.replacingOccurrences(of: "\n", with: "\r\n")
        let draft = try #require(SourceDraft(key: "join", in: file))
        let out = try BibFile.saving(draft.entryText(), key: "join", replacing: "join", expected: draft.originalText, in: file)
        #expect(out.utf8.elementsEqual(file.utf8))
        let added = try BibFile.saving("@misc{n,\n  title = {x}\n}", key: "n", replacing: nil, in: file)
        #expect(added.utf8.elementsEqual((file + "\r\n@misc{n,\r\n  title = {x}\r\n}\r\n").utf8))
    }

    @Test func editingChangesOnlyThatField() throws {
        var draft = try #require(SourceDraft(key: "join", in: Self.file))
        #expect(draft.kind == .euDocument)
        #expect(draft.values["author"] == "Europese Commissie\nHoge Vertegenwoordiger")
        #expect(draft.organisations.contains("author"))
        #expect(draft.values["number"] == "P9_TA(2023)0236")
        draft.values["date"] = "2023-07-01"
        let out = try BibFile.saving(draft.entryText(), key: "join", replacing: "join", in: Self.file)
        #expect(out == Self.file.replacingOccurrences(of: "2023-06-20", with: "2023-07-01"))
    }

    @Test func unknownFieldsSurviveAndClearedFieldsGo() throws {
        var draft = try #require(SourceDraft(key: "hr_2019_urgenda", in: Self.file))
        #expect(draft.keptFieldNames == ["mystery"])
        draft.values["shorttitle"] = ""
        draft.values["ecli"] = "ECLI:NL:HR:2019:2006"
        let text = draft.entryText()
        #expect(text.contains(#"{keep \& me}"#))
        #expect(!text.contains("Urgenda}"))
        #expect(text.contains("ECLI:NL:HR:2019:2006"))
    }

    @Test func addAndRemove() throws {
        var draft = SourceDraft(new: .parliamentary)
        draft.values = ["type": "Kamerstukken II", "number": "2023/24, 36410, nr. 3", "title": "A & B", "date": "2023-09-12"]
        draft.key = draft.suggestedKey(existing: [])
        #expect(draft.key == "kst_36410_3")
        #expect(draft.problems(existingKeys: []).isEmpty)
        let added = try BibFile.saving(draft.entryText(), key: draft.key, replacing: nil, in: Self.file)
        #expect(added.hasPrefix(Self.file))
        let parsed = Bibliography.parse(added)
        #expect(parsed["kst_36410_3"]?.title == "A & B")
        #expect(parsed["kst_36410_3"]?.fields["entrysubtype"] == "kamerstuk")
        #expect(parsed["kst_36410_3"]?.fields["options"] == "skipbib=true")
        let removed = try BibFile.removing("kst_36410_3", from: added)
        #expect(Bibliography.parse(removed).entries.map(\.key) == ["hr_2019_urgenda", "join"])
        #expect(removed.contains("% EU"))
    }

    @Test func refusesUnsafeEdits() {
        #expect(throws: BibFile.EditError.duplicate("join")) {
            try BibFile.saving("@misc{join,}", key: "join", replacing: nil, in: Self.file)
        }
        #expect(throws: BibFile.EditError.changedOnDisk("join")) {
            try BibFile.saving("@misc{join,}", key: "join", replacing: "join", expected: "old", in: Self.file)
        }
        #expect(throws: BibFile.EditError.unreadable("bad")) {
            try BibFile.removing("bad", from: "@misc{bad, title = {unclosed")
        }
    }

    @Test func validationAndKeys() {
        var d = SourceDraft(new: .caseLaw)
        d.values = ["institution": "Rb. Den Haag", "date": "2021-5-26", "shorttitle": "Milieudefensie/Shell"]
        #expect(d.suggestedKey(existing: []) == "rbdenhaag_2021_milieudefensie")
        d.key = "bad key"
        #expect(d.problems(existingKeys: []).count == 2)
        var book = SourceDraft(new: .book)
        book.values = ["author": "Vries, Jan de", "title": "De zorgplicht", "date": "2020"]
        #expect(book.suggestedKey(existing: ["vries_2020_zorgplicht"]) == "vries_2020_zorgplicht_2")
    }
}
