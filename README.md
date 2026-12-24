# Writer

A macOS writing app for PhD dissertations, built around **sheets** instead of pages.

A dissertation is rarely written in the order it is read. In Writer you write small,
self-contained sheets, decide later where they belong, and re-string them as the argument
takes shape. Built with SwiftUI. Made with legal scholarship in Dutch in mind, but the
writing side works for any field.

> **Early days.** It runs and is in use for experiments. Export to a finished manuscript
> is not built yet. Keep a backup of anything you care about.

## The idea

- **Sheets.** Each one is a plain markdown file with a little YAML on top.
- **The trunk.** Research questions, chapters and themes live in `trunk.yaml`. Sheets link
  to them by ID, so the framework of the thesis is kept in one place.
- **No empty slots.** A sheet can sit in the inbox, lean towards a chapter, or have a fixed
  place in it. You never have to plan the slot before you write.
- **Your files stay yours.** Everything is plain text in a folder you choose.

## What it does

| | |
|---|---|
| **Write** | A calm markdown editor with citation chips, a choice of macOS fonts, text size and line spacing |
| **Organise** | Outline by chapter, status (stub, draft, review, final), research questions and themes |
| **Storyline** | All sheets on one waving string; drag to re-order, try it out, then apply it to the manuscript |
| **Cite** | Type `[@` for autocomplete from your `.bib` file |
| **Sources** | A library for case law, legislation, EU documents, parliamentary papers, articles, books and reports |
| **Preview** | Rendered text with numbered footnotes, beside the editor or in its own window |

## Getting started

You need macOS 14 or later and a Swift 6 toolchain (Xcode 16 or later).

```bash
git clone https://github.com/AC1976/written.git
cd written
swift run Writer
```

Then choose **New Project** (`⇧⌘N`). To open a project straight away:

```bash
swift run Writer --project "/path/to/My Dissertation.writer"
```

The folder name, without `.writer`, is the manuscript's title.

## A project on disk

```
My Dissertation.writer/
├── trunk.yaml        research questions, chapters and their order, themes
├── refs.bib          bibliography (or link one elsewhere)
└── sheets/
    └── 2026-03-01-a1.md
```

A sheet:

```markdown
---
id: sheet-a1
rq: [rq-1]
chapter: ch-method
status: draft
created: 2026-03-01T09:00:00Z
modified: 2026-03-02T14:30:00Z
---
# The duty of care after Urgenda

The court went further [@hr_2019_urgenda, r.o. 5.7.1].
```

The first line is the sheet's title. Cites use
[Pandoc's citation syntax](https://pandoc.org/MANUAL.html#citation-syntax).

## Citations and footnotes

Writer reads a BibTeX/BibLaTeX file, and its library window writes to it. It changes only
the entry you edit, and keeps `.bib.original` and `.bib.bak` copies.

**If Zotero or another tool exports to the same file, turn that off**, or it will overwrite
what you enter in Writer.

The footnotes in the preview follow the style in `export/leidraad/`, modelled on the Dutch
*Leidraad voor juridische auteurs*. They are an approximation made by the app: Biber is not
involved. See [docs/bibliography.md](docs/bibliography.md) for the details and known gaps.

## Shortcuts

| Keys | Action |
|---|---|
| `⌘K` | Quick actions and jump to a sheet |
| `⌘N` | New sheet |
| `⌘]` / `⌘[` | Next / previous sheet |
| `⇧⌘L` | Storyline |
| `⇧⌘B` | Bibliography library |
| `⇧⌘P` / `⌥⇧⌘P` | Show preview / move it to its own window |
| `⌃⌘S` / `⌥⌘I` | Show or hide outline / inspector |
| `⌘+` / `⌘−` / `⌘0` | Editor text size |

## For developers

| Target | Contents |
|---|---|
| `WriterCore` | Sheets, trunk, outline, storyline, citations and `.bib` handling |
| `WriterRender` | Markdown to styled preview with footnotes |
| `Writer` | The SwiftUI app |

```bash
swift test
```

Dependencies: [Yams](https://github.com/jpsim/Yams) and
[swift-markdown](https://github.com/swiftlang/swift-markdown).

## Not there yet

- Export through Pandoc, Biber and LaTeX. The style files have never been compiled.
- Noticing changes made to sheets outside the app (use `⌘R` to reload).
- A packaged `.app`.
- Some BibLaTeX features, such as `crossref` and extended name formats.

## Licence

No licence has been chosen yet, so all rights are reserved by the author.
