# Bibliography: how Writer reads and uses the `.bib` file

State of the code on 24 December 2026. Paths are relative to `WriterCore/`.

## In one paragraph

Writer reads one `.bib` file per project, and owns it: the library window writes to it. It parses the file
itself (no external library) into a list of entries held in memory. Those entries drive
four things: the `@` autocomplete, the Sources list in the inspector, the footnotes in
the preview, and the "missing key" warnings. Sheets only store citekeys, such as
`[@smith2020, p. 4]`. No bibliographic data is copied into sheets or `trunk.yaml`.

**Turn off any Zotero / Better BibTeX auto-export to this file**, or it will overwrite what
you enter in Writer.

**Export will not depend on this parser.** Pandoc reads the `.bib` file itself. The gaps
listed below affect what you see in the app, not what a future export can produce.

## Which file is read

| Situation | File |
|---|---|
| `trunk.yaml` has no `bibliography:` entry | `refs.bib` in the project folder |
| `bibliography:` is a relative path | that path inside the project folder |
| `bibliography:` is absolute or starts with `~` | that file |

`File → Link Bibliography…` sets the entry. A file inside the project is stored as a
relative path; anything else as an absolute path, which will not resolve on another Mac
with a different folder layout.

The file is read when the project opens, on `⌘R`, after linking, and when the app
becomes active if the file's modification date changed. It is **not** watched: an export
written while Writer is in front is picked up only after switching away and back, or `⌘R`.

The file must be UTF-8.

## The pipeline

```
.bib file
  └─ Bibliography.parse          Sources/WriterCore/BibTeX.swift
       └─ BibParser              entries, @string macros, names
            └─ LaTeXText.plain   accents, braces, dashes → Unicode
  └─ Bibliography [BibEntry]     held by ProjectStore.bibliography
       ├─ search()               autocomplete   Sources/Writer/Editor.swift, CitePopup.swift
       ├─ subscript[key]         inspector      Sources/Writer/InspectorView.swift (SourceRow)
       └─ CiteFormatter          preview        Sources/WriterCore/CiteFormat.swift,
                                                Sources/WriterRender/MarkdownRenderer.swift
```

| Concern | Where |
|---|---|
| Path resolution | `Project.bibliographyURL`, `Project.storedBibliographyPath(for:)` |
| Stored setting | `Trunk.bibliography` |
| Loading and reloading | `ProjectStore.reloadBibliography`, `chooseAndLinkBibliography` |
| Finding cites in text | `Citations` (`Sources/WriterCore/Citations.swift`) |
| Tests | `Tests/WriterCoreTests/BibliographyTests.swift`, `Tests/WriterRenderTests/` |

## What the parser understands

- Entries of any type, delimited by `{}` or `()`.
- Values in braces, quotes, bare numbers or macros, joined with `#`; `@string` macros.
- `@comment` and `@preamble` are skipped. A malformed entry does not stop the others.
- Duplicate keys: the first wins. They are recorded in `duplicateKeys`, but the app
  does not show them yet.
- Names as `Family, Given`, `Given Family`, lower-case particles (`van der Berg`), and
  organisations in double braces (`{{Autoriteit Consument en Markt}}`).
- LaTeX accents, special letters, `--` and `---`, and formatting commands such as `\textit`.

## The library window: writing to the file

Open it with `⇧⌘B`, the sidebar's bibliography row, or a source in the inspector.

| Concern | Where |
|---|---|
| Replace, append or remove one entry | `BibFile` (`Sources/WriterCore/BibFile.swift`) |
| Form fields per kind, citekey suggestions, checks | `SourceKind`, `SourceDraft` (`SourceDraft.swift`) |
| Window | `Sources/Writer/LibraryView.swift`, `LibraryModel.swift` |
| Disk writes and renaming cites | `ProjectStore.changeBibliography`, `renameCites` |

Rules the code keeps (see `LibraryTests`):

- Only the edited entry changes. Comments, other entries and line endings stay.
- Within that entry, unchanged fields are written as they were, and fields the form does
  not show are kept.
- The file is re-read before every save. If the entry changed outside Writer, the save is
  refused. An entry Writer cannot fully read is never rewritten.
- `<name>.bib.original` holds the file as it was before the first save from Writer;
  `<name>.bib.bak` holds it as it was before the latest save.

New legal sources get `options = {skipbib=true}`, and `entrysubtype` where it applies.
To add a field or kind, change `SourceKind.fields`; to print it in footnotes, also change
`CiteFormatter` and `export/leidraad/leidraad.cbx`.

## Which fields are used

| Shown in the app | Fields, in order of preference |
|---|---|
| Author label | `author`, `editor`, `organization`, `institution`, else the start of `title` |
| Year | `year`, else the first four digits of `date` |
| Title | `title`; `shorttitle` in legal labels |
| Container (parsed, not displayed yet) | `journaltitle`, `journal`, `booktitle`, `publisher` |

All other fields are kept in `BibEntry.fields` and ignored.

Autocomplete matches the key, author label, title, year, `shorttitle`, `ecli` and `number`. Only the first author (or the
two authors of a two-author work) appears in the label, so other co-authors cannot be
searched.

## Footnotes in the preview

With a bibliography linked, bracketed cites and `^[inline notes]` appear as numbered
footnotes under the text. A bare `@key` stays in the sentence.

The footnote text comes from `CiteFormatter.footnote` in Swift, which copies the rules in
`export/leidraad/leidraad.cbx` by hand. **Biber is not involved**, so change both when the
style changes, and check final output in an export. Differences to expect: numbering
restarts in every sheet; `[^1]` reference footnotes are not supported.

## Results for the target `references.bib` (24 December 2026)

All 23 entries parse, with no duplicate keys: 8 `@jurisdiction`, 12 `@report`,
3 `@legislation`. Most have no author, so the label depends on the kind of source
(`BibEntry.category`, from the entry type and `entrysubtype`):

| Source | Label | Without that field |
|---|---|---|
| Case law | `Urgenda (HR 2019)` from `shorttitle` | the ECLI |
| Parliamentary papers | `type` + `number` | `shorttitle`, else `title` |
| Legislation | `shorttitle` | `title` |
| EU documents | `shorttitle` | `number` |
| Everything else | `Smith 2020` | |

The second line in the inspector and autocomplete is `BibEntry.detail` (ECLI and
journal, or number and title). Search also covers `shorttitle`, `ecli` and `number`.
The preview shows cites as footnotes (see above).

This sample has no personal authors, `crossref`, `xdata`, `url` or `ids`, so gaps 1 to 5
below do not show up in it. They may with a larger export.

### What this means for export

The file relies on things a biblatex style handles: `options = {skipbib=true}`,
`entrysubtype`, `ecli` and `annotator`. Pandoc's `--citeproc` route converts entries to
CSL data and is likely to lose some of them (not tested: Pandoc is not installed). That
favours the `--biblatex` + Biber route. `ecli` is not a standard biblatex field, so the
style must declare it in its data model.

If Better BibTeX is to produce this file from Zotero, check that the export really
contains these fields and entry types. Zotero may need them added by hand.

## Moving to Better BibTeX / BibLaTeX data

Set up Zotero to export **Better BibLaTeX** with "Keep updated", then link that file.
Basic entries should work as they are. The following were checked with a test file and
do **not** work correctly today.

| # | Gap | What you would see | Change needed |
|---|---|---|---|
| 1 | Extended names: `{family=Berg, given=Anna, prefix=van der, useprefix=true}` | Author shown as `family=Berg` | Recognise `key=value` name parts in `BibParser.people` |
| 2 | `crossref` and `xdata` inheritance | A chapter lacks the year, book title or publisher of its parent | Resolve after parsing all entries |
| 3 | `@xdata` containers are treated as sources | They appear in the autocomplete | Keep them for inheritance, hide them from lists |
| 4 | `url` is cleaned like prose | `--` becomes `–` and `~` becomes a space | Do not clean verbatim fields (`url`, `doi`, `eprint`, `file`) |
| 5 | `ids` (old citekeys as aliases) | A cite with an old key shows as missing | Add aliases to the key index |
| 6 | `shortauthor`, `shorttitle` | Long organisation names are shown in full | Prefer them in `authorLabel` and the title |
| 7 | Case law and legislation | Handled: see the target file results above | None for now |
| 8 | `pubstate = {forthcoming}`, `subtitle` | Not shown | Include them in the year and title |

Gap 1 matters most for Dutch names. Gaps 4 to 8 are small. Gap 7 is now handled for the
target file (see above), and `shortauthor` is what remains of gap 6.

Not measured: speed with a large library. Parsing runs on the main thread, so a file
with several thousand entries might cause a pause when the app becomes active.

### Suggested order of work

Fix gaps 1 to 4 before adding books and articles with personal authors.

## Export (not built)

Intended route: Pandoc with `--biblatex` writes `\autocite{}` commands, and Biber
formats them with the project's own style in `export/leidraad/`:

| File | Content |
|---|---|
| `leidraad.bbx` | Literature list, based on `authoryear` |
| `leidraad.cbx` | Footnotes per source type |
| `leidraad.dbx` | Adds the `ecli` field |

The files came from the author's own draft. Two changes were made when saving them:
`annotator` is treated as the built-in name field (not redeclared as text), and
`\autocite` is sent to `\footcite`.

**Never compiled.** Pandoc and LaTeX are not installed. The first test compile should
check the footnote for each source type, the form of the annotator's name, cites with
several keys, and the Dutch strings (the document language must be Dutch). The formatting
has not been checked against the *Leidraad voor juridische auteurs* itself.

The alternative, `--citeproc` with a CSL file, is likely to lose `ecli`, `annotator`,
`entrysubtype` and `skipbib` (not tested).
