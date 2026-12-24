import SwiftUI
import WriterCore

/// Left pane: the manuscript as an outline. Chapters show progress rings;
/// sheets can be dragged onto a sheet (take its slot), a chapter (go to its end) or the Inbox.
struct OutlineView: View {
    @Bindable var store: ProjectStore
    @State private var collapsed: Set<String> = []
    @State private var showIssues = false
    @State private var dropTarget: String?

    private var placedCount: Int { store.outline.chapters.reduce(0) { $0 + $1.placed.count } }
    private var assignedCount: Int { store.outline.chapters.reduce(0) { $0 + $1.placed.count + $1.loose.count } }

    var body: some View {
        VStack(spacing: 0) {
            header
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    inbox
                    ForEach(store.trunk.chapters) { chapterBlock($0) }
                    if store.trunk.chapters.isEmpty {
                        Button { store.askNewChapter() } label: {
                            Label("Add your first chapter", systemImage: "plus")
                                .font(Theme.ui(13)).foregroundStyle(Theme.muted)
                                .padding(.horizontal, 8).padding(.top, 14)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.bottom, 14)
            }
            bibliographyRow
            footer
        }
        .frame(width: 264)
        .background(Theme.panel)
    }

    // MARK: Header and footer

    private var header: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(store.projectName).font(Theme.ui(16, .bold)).tracking(-0.2).lineLimit(1)
            Text("Manuscript · \(placedCount) of \(assignedCount) placed")
                .font(Theme.ui(12)).foregroundStyle(Theme.muted)
        }
        .padding(.top, 42).padding(.horizontal, 18).padding(.bottom, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Which `.bib` this project reads, and where it lives.
    private var bibliographyRow: some View {
        let status = store.bibliographyStatus
        // A path was chosen but nothing is there (moved, renamed, another Mac).
        let lost = status == .missing && store.trunk.bibliography != nil
        return Menu {
            Button("Open Library") { store.openLibrary() }
            Button(status == .missing && !lost ? "Link Bibliography…" : "Change Bibliography…") { store.chooseAndLinkBibliography() }
            if status != .missing { Button("Show in Finder") { store.revealBibliography() } }
        } label: {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "books.vertical").foregroundStyle(lost ? Color.orange : Theme.muted)
                VStack(alignment: .leading, spacing: 2) {
                    Text(status == .missing && !lost ? "No bibliography linked" : store.bibliographyFileName)
                        .font(Theme.ui(12.5, .semibold)).foregroundStyle(Theme.body)
                    Group {
                        switch status {
                        case .loaded(let n): Text("\(n) \(n == 1 ? "reference" : "references") · \(store.bibliographyFolder)")
                        case .missing: Text(lost ? "Not found in \(store.bibliographyFolder)" : "Click to choose a .bib file")
                        case .unreadable: Text("Could not be read · \(store.bibliographyFolder)")
                        }
                    }
                    .font(Theme.ui(11.5)).foregroundStyle(lost ? Color.orange : Theme.muted)
                }
                .lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
        .help("\(store.bibliographyFolder)/\(store.bibliographyFileName)")
        .padding(.horizontal, 18).padding(.vertical, 10)
        .overlay(alignment: .top) { Rectangle().fill(Theme.line).frame(height: 1) }
    }

    private var footer: some View {
        HStack(spacing: 10) {
            Button { store.newSheet() } label: {
                HStack(spacing: 6) { Image(systemName: "plus"); Text("New sheet") }
            }
            .buttonStyle(.plain)
            Text("⌘N").font(Theme.mono(11)).padding(.horizontal, 6).padding(.vertical, 1)
                .overlay(RoundedRectangle(cornerRadius: 5).stroke(Theme.track))
            Spacer()
            if !store.issueMessages.isEmpty {
                Button { showIssues.toggle() } label: {
                    Label("\(store.issueMessages.count)", systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                }
                .buttonStyle(.plain)
                .help("Things that need attention")
                .popover(isPresented: $showIssues, arrowEdge: .top) { IssuesList(messages: store.issueMessages) }
            }
        }
        .font(Theme.ui(13))
        .foregroundStyle(Theme.muted)
        .padding(.horizontal, 18).padding(.vertical, 11)
        .overlay(alignment: .top) { Rectangle().fill(Theme.line).frame(height: 1) }
    }

    // MARK: Inbox and chapters

    private var inbox: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button { toggle("inbox") } label: {
                HStack(spacing: 9) {
                    Image(systemName: "tray").frame(width: 16)
                    Text("Inbox").font(Theme.ui(13.5, .semibold))
                    Spacer()
                    Text("\(store.outline.inbox.count)").font(Theme.ui(12))
                }
                .foregroundStyle(Theme.accentText)
                .padding(.horizontal, 8).padding(.vertical, 7)
                .background(dropTarget == "inbox" ? Theme.accent.opacity(0.25) : Theme.accentSoft, in: RoundedRectangle(cornerRadius: 8))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .dropDestination(for: String.self) { items, _ in
                if let id = items.first { store.dropSheetOntoInbox(id) }
                return true
            } isTargeted: { dropTarget = $0 ? "inbox" : (dropTarget == "inbox" ? nil : dropTarget) }
            .contextMenu { Button("New Sheet") { store.newSheet() } }

            if !collapsed.contains("inbox") {
                ForEach(store.outline.inbox, id: \.self) { id in
                    OutlineSheetRow(store: store, id: id, marker: "·", dropTarget: $dropTarget)
                }
            }
        }
    }

    private func chapterBlock(_ chapter: Chapter) -> some View {
        let outline = store.outline.chapters.first { $0.chapterID == chapter.id }
        let placed = outline?.placed ?? []
        let loose = outline?.loose ?? []
        let total = placed.count + loose.count
        return VStack(alignment: .leading, spacing: 0) {
            Button { toggle(chapter.id) } label: {
                HStack(spacing: 9) {
                    ProgressRing(progress: total == 0 ? 0 : Double(placed.count) / Double(total))
                    Text(chapter.title).font(Theme.ui(13.5, .semibold)).lineLimit(1)
                    Spacer()
                    Text("\(placed.count)/\(total)").font(Theme.ui(12)).foregroundStyle(Theme.muted)
                }
                .padding(.horizontal, 8).padding(.vertical, 7)
                .background(dropTarget == chapter.id ? Theme.accent.opacity(0.22) : .clear, in: RoundedRectangle(cornerRadius: 8))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .dropDestination(for: String.self) { items, _ in
                if let id = items.first { store.dropSheet(id, ontoChapter: chapter.id) }
                return true
            } isTargeted: { dropTarget = $0 ? chapter.id : (dropTarget == chapter.id ? nil : dropTarget) }
            .contextMenu { Button("New Sheet in “\(chapter.title)”") { store.newSheet(inChapter: chapter.id) } }

            if !collapsed.contains(chapter.id) {
                ForEach(Array(placed.enumerated()), id: \.element) { index, id in
                    OutlineSheetRow(store: store, id: id, marker: "\(index + 1)", dropTarget: $dropTarget)
                }
                ForEach(loose, id: \.self) { id in
                    OutlineSheetRow(store: store, id: id, marker: "·", loose: true, dropTarget: $dropTarget)
                }
                if total == 0 {
                    Text("No sheets yet").font(Theme.ui(12)).foregroundStyle(Theme.muted.opacity(0.8))
                        .padding(.leading, 32).padding(.vertical, 4)
                }
            }
        }
        .padding(.top, 10)
    }

    private func toggle(_ key: String) {
        if !collapsed.insert(key).inserted { collapsed.remove(key) }
    }
}

private struct ProgressRing: View {
    var progress: Double

    var body: some View {
        ZStack {
            Circle().stroke(Theme.track, lineWidth: 2)
            Circle().trim(from: 0, to: progress)
                .stroke(Theme.accent, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .frame(width: 15, height: 15)
        .frame(width: 16)
    }
}

private struct OutlineSheetRow: View {
    let store: ProjectStore
    let id: String
    let marker: String
    var loose = false
    @Binding var dropTarget: String?

    var body: some View {
        if let sheet = store.sheet(id) {
            let selected = store.selection == id
            HStack(alignment: .firstTextBaseline, spacing: 9) {
                    Text(marker).font(Theme.mono(11, selected ? .semibold : .regular))
                        .foregroundStyle(selected ? Theme.accent : Theme.muted)
                        .frame(width: 14, alignment: .trailing)
                    Text(sheet.displayTitle)
                        .font(Theme.ui(13.5, selected ? .semibold : .regular))
                        .foregroundStyle(loose ? Theme.muted : Theme.body)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    Circle().fill(sheet.status.color).frame(width: 6, height: 6).opacity(selected || sheet.status != .draft ? 1 : 0)
                }
                .padding(.leading, 32).padding(.trailing, 8).padding(.vertical, 6)
                .background {
                    if selected {
                        RoundedRectangle(cornerRadius: 8).fill(Theme.card)
                            .overlay(RoundedRectangle(cornerRadius: 8).stroke(Theme.line))
                            .shadow(color: .black.opacity(0.06), radius: 2, y: 1)
                    }
                }
                .overlay(alignment: .top) {
                    if dropTarget == id { Capsule().fill(Theme.accent).frame(height: 2).padding(.leading, 24) }
                }
                .contentShape(Rectangle())
            .onTapGesture { store.selection = id }
            .draggable(id)
            .dropDestination(for: String.self) { items, _ in
                if let dragged = items.first { store.dropSheet(dragged, onto: id) }
                return true
            } isTargeted: { dropTarget = $0 ? id : (dropTarget == id ? nil : dropTarget) }
            .contextMenu { SheetMenuItems(store: store, id: id) }
            .help(loose ? "Proposed for this chapter, not yet placed" : sheet.displayTitle)
        }
    }
}

struct IssuesList: View {
    let messages: [String]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                Text("Needs attention").font(.headline)
                ForEach(Array(messages.enumerated()), id: \.offset) { _, m in
                    Label(m, systemImage: "exclamationmark.triangle").font(.callout)
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(width: 340, height: min(CGFloat(messages.count) * 52 + 60, 320))
    }
}
