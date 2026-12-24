import SwiftUI
import WriterCore

/// Actions on one sheet. Used by the Sheet menu, the sidebar context menu and the toolbar,
/// so they can never drift apart.
struct SheetMenuItems: View {
    let store: ProjectStore
    let id: String?

    var body: some View {
        let sheet = store.sheet(id)
        Group {
            Menu("Status") {
                ForEach(SheetStatus.allCases, id: \.self) { s in
                    Button { store.setStatus(id, s) } label: {
                        if sheet?.status == s { Label(s.label, systemImage: "checkmark") } else { Text(s.label) }
                    }
                }
            }
            Menu("Move to Chapter") {
                Button { store.setChapter(id, to: nil) } label: {
                    if sheet?.chapter == nil { Label("Inbox", systemImage: "checkmark") } else { Text("Inbox") }
                }
                Divider()
                ForEach(store.trunk.chapters) { c in
                    Button { store.setChapter(id, to: c.id) } label: {
                        if sheet?.chapter == c.id { Label(c.title, systemImage: "checkmark") } else { Text(c.title) }
                    }
                }
            }
            if let id, let chapter = sheet?.chapter {
                switch store.placement(of: id) {
                case .proposed: Button("Place at End of Chapter") { store.place(id, inChapter: chapter) }
                case .placed: Button("Take Out of Manuscript Order") { store.unplace(id) }
                case .inbox: EmptyView()
                }
            }
            Divider()
            Button("Show in Finder") { store.revealInFinder(id) }
            Button("Move to Trash…", role: .destructive) { store.requestDelete(id) }
        }
        .disabled(sheet == nil)
    }
}

// MARK: - Quick actions

struct QuickAction: Identifiable {
    let id: String
    var title: String
    var subtitle: String = ""
    var symbol: String
    var perform: @MainActor () -> Void
}

extension ProjectStore {
    /// Everything the command palette can do right now, filtered by `query`.
    func quickActions(matching query: String) -> [QuickAction] {
        var all: [QuickAction] = []
        let selected = selection
        let sheet = selectedSheet

        if hasProject {
            all.append(QuickAction(id: "new", title: "New Sheet", subtitle: "⌘N", symbol: "square.and.pencil") { [self] in newSheet() })
            for c in trunk.chapters {
                all.append(QuickAction(id: "new-in-\(c.id)", title: "New Sheet in “\(c.title)”", symbol: "square.and.pencil") { [self] in
                    newSheet(inChapter: c.id)
                })
            }
            all.append(QuickAction(id: "chapter", title: "New Chapter…", symbol: "text.book.closed") { [self] in askNewChapter() })
            all.append(QuickAction(id: "rq", title: "New Research Question…", symbol: "questionmark.bubble") { [self] in askNewResearchQuestion() })
            all.append(QuickAction(id: "theme", title: "New Theme…", symbol: "tag") { [self] in askNewTheme() })

            if let sheet, let selected {
                for s in SheetStatus.allCases where s != sheet.status {
                    all.append(QuickAction(id: "status-\(s.rawValue)", title: "Mark as \(s.label)", symbol: "circle.fill") { [self] in
                        setStatus(selected, s)
                    })
                }
                for c in trunk.chapters where c.id != sheet.chapter {
                    all.append(QuickAction(id: "move-\(c.id)", title: "Move to “\(c.title)”", subtitle: "Sheet", symbol: "arrow.right.circle") { [self] in
                        setChapter(selected, to: c.id)
                    })
                }
                if sheet.chapter != nil {
                    all.append(QuickAction(id: "to-inbox", title: "Move to Inbox", subtitle: "Sheet", symbol: "tray") { [self] in
                        setChapter(selected, to: nil)
                    })
                }
                switch placement(of: selected) {
                case let .proposed(chapter):
                    all.append(QuickAction(id: "place", title: "Place at End of Chapter", subtitle: "Sheet", symbol: "checkmark.circle") { [self] in
                        place(selected, inChapter: chapter)
                    })
                case .placed:
                    all.append(QuickAction(id: "unplace", title: "Take Out of Manuscript Order", subtitle: "Sheet", symbol: "circle.dashed") { [self] in
                        unplace(selected)
                    })
                case .inbox: break
                }
                all.append(QuickAction(id: "reveal", title: "Show Sheet in Finder", symbol: "folder") { [self] in revealInFinder(selected) })
                all.append(QuickAction(id: "trash", title: "Move Sheet to Trash…", symbol: "trash") { [self] in requestDelete(selected) })
            }

            all.append(QuickAction(id: "outline", title: showOutline ? "Hide Outline" : "Show Outline", subtitle: "⌃⌘S", symbol: "sidebar.left") { [self] in
                showOutline.toggle()
            })
            all.append(QuickAction(id: "inspector", title: showInspector ? "Hide Inspector" : "Show Inspector", subtitle: "⌥⌘I", symbol: "sidebar.right") { [self] in
                showInspector.toggle()
            })
            all.append(QuickAction(id: "preview", title: previewMode == .hidden ? "Show Preview" : "Hide Preview", subtitle: "⇧⌘P", symbol: "doc.text.magnifyingglass") { [self] in togglePreview() })
            all.append(QuickAction(id: "previewWindow", title: previewMode == .window ? "Dock Preview in Window" : "Move Preview to Its Own Window", subtitle: "⌥⇧⌘P", symbol: "arrow.up.forward.app") { [self] in
                previewMode == .window ? dockPreview() : popOutPreview()
            })
            all.append(QuickAction(id: "yaml", title: showYAML ? "Hide Raw YAML" : "Show Raw YAML", subtitle: "⌥⌘Y", symbol: "curlybraces") { [self] in
                showYAML.toggle(); if showYAML { showInspector = true }
            })
            all.append(QuickAction(id: "reload", title: "Reload Project from Disk", subtitle: "⌘R", symbol: "arrow.clockwise") { [self] in reload() })
            all.append(QuickAction(id: "storyline", title: "Storyline", subtitle: "⇧⌘L", symbol: "point.topleft.down.to.point.bottomright.curvepath") { [self] in storylineToken += 1 })
            all.append(QuickAction(id: "library", title: "Bibliography Library", subtitle: "⇧⌘B", symbol: "books.vertical") { [self] in openLibrary() })
            all.append(QuickAction(id: "linkbib", title: "Link Bibliography…", subtitle: "Choose a .bib file", symbol: "books.vertical") { [self] in chooseAndLinkBibliography() })
            all.append(QuickAction(id: "finder", title: "Show Project in Finder", symbol: "folder") { [self] in revealInFinder(nil) })
        }
        all.append(QuickAction(id: "open", title: "Open Project…", subtitle: "⌘O", symbol: "folder.badge.gearshape") { [self] in chooseAndOpenProject() })
        all.append(QuickAction(id: "create", title: "New Project…", subtitle: "⇧⌘N", symbol: "folder.badge.plus") { [self] in chooseAndCreateProject() })

        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard !q.isEmpty else { return all }

        let words = q.split(separator: " ")
        let commands = all.filter { a in
            let hay = (a.title + " " + a.subtitle).lowercased()
            return words.allSatisfy { hay.contains($0) }
        }

        // Jump-to-sheet entries only appear once you type; they match titles, chapters and text.
        var jumps: [QuickAction] = []
        for id in visibleOrder {
            guard let s = self.sheet(id) else { continue }
            let place = chapterTitle(s.chapter) ?? "Inbox"
            let hay = (s.displayTitle + " " + place).lowercased()
            let inTitle = words.allSatisfy { hay.contains($0) }
            let inBody = words.allSatisfy { s.body.localizedCaseInsensitiveContains($0) }
            guard inTitle || inBody else { continue }
            jumps.append(QuickAction(id: "go-\(id)", title: s.displayTitle, subtitle: inTitle ? place : "\(place) · in text", symbol: "doc.text") { [self] in
                selection = id
                focusEditorToken += 1
            })
        }
        return commands + jumps
    }
}
