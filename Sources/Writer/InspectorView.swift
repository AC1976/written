import SwiftUI
import WriterCore

/// Right pane: the sheet's YAML front matter as controls.
/// Everything that points into the trunk is a picker with "New…" built in.
struct InspectorView: View {
    let store: ProjectStore
    let sheet: Sheet

    var body: some View {
        VStack(spacing: 0) {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                section("PLACEMENT") { placement }.padding(.top, 8)
                section("STATUS") { status }
                section("RESEARCH QUESTIONS") { questions }
                section("THEMES") { themes }
                section("SOURCES · \(Citations.keys(in: sheet.body).count)") { sources }
                if store.showYAML { rawYAML }
            }
        }
        footer
        }
        .frame(width: 310)
        .background(Theme.card)
    }

    // MARK: Sections

    private func section<Content: View>(_ title: String, @ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            Text(title).font(Theme.ui(10.5, .semibold)).tracking(1).foregroundStyle(Theme.muted)
            content()
        }
        .padding(.horizontal, 18).padding(.vertical, 16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.line).frame(height: 1) }
    }

    private var placement: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Menu {
                    Button { store.setChapter(sheet.id, to: nil) } label: { check("Inbox (no chapter)", sheet.chapter == nil) }
                    Divider()
                    ForEach(store.trunk.chapters) { c in
                        Button { store.setChapter(sheet.id, to: c.id) } label: { check(c.title, sheet.chapter == c.id) }
                    }
                    Divider()
                    Button("New Chapter…") { store.askNewChapter(assignTo: sheet.id) }
                } label: {
                    let known = store.chapterTitle(sheet.chapter)
                    Text(known ?? (sheet.chapter.map { "Unknown: \($0)" } ?? "Inbox"))
                        .foregroundStyle(sheet.chapter != nil && known == nil ? Color.red : Color.primary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .menuStyle(.button).buttonStyle(.bordered).menuIndicator(.visible)
                .controlSize(.large)

            }
            switch store.placement(of: sheet.id) {
            case .inbox:
                hint("Not in a chapter yet. Choose a chapter to place it at the end.")
            case let .proposed(chapter):
                action("Proposed here, not yet in the order.", "Place at end") { store.place(sheet.id, inChapter: chapter) }
            case let .placed(chapter, index):
                let count = store.trunk.chapter(id: chapter)?.order.count ?? index + 1
                Menu {
                    ForEach(0..<count, id: \.self) { i in
                        Button { store.place(sheet.id, inChapter: chapter, at: i) } label: {
                            check("No. \(i + 1)" + (i == index ? "" : (store.sheetID(inChapter: chapter, at: i).flatMap { store.sheet($0)?.displayTitle }.map { " · \($0)" } ?? "")), i == index)
                        }
                    }
                    Divider()
                    Button("Unplace (keep chapter)") { store.unplace(sheet.id) }
                } label: {
                    Text("No. \(index + 1) of \(count)").frame(maxWidth: .infinity, alignment: .leading)
                }
                .menuStyle(.button).buttonStyle(.bordered).menuIndicator(.visible)
                .controlSize(.large)
            }
        }
    }

    private var status: some View {
        HStack(spacing: 0) {
            ForEach(SheetStatus.allCases, id: \.self) { s in
                Button { store.setStatus(sheet.id, s) } label: {
                    Text(s.label).font(Theme.ui(12.5, sheet.status == s ? .semibold : .regular))
                        .foregroundStyle(sheet.status == s ? Theme.text : Theme.muted)
                        .frame(maxWidth: .infinity).padding(.vertical, 6)
                        .background {
                            if sheet.status == s {
                                RoundedRectangle(cornerRadius: 7).fill(Theme.card)
                                    .shadow(color: .black.opacity(0.14), radius: 1.5, y: 1)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(Theme.panel, in: RoundedRectangle(cornerRadius: 9))
    }

    private var questions: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(sheet.researchQuestions, id: \.self) { id in
                let known = store.trunk.allResearchQuestions.first { $0.id == id }
                HStack(alignment: .top, spacing: 8) {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(known?.text ?? "Unknown question").font(Theme.ui(13.5)).foregroundStyle(known == nil ? .red : Theme.body)
                            .fixedSize(horizontal: false, vertical: true)
                        Text(subtitle(for: id)).font(Theme.mono(11)).foregroundStyle(Theme.muted)
                    }
                    Spacer(minLength: 0)
                    Button { store.toggleResearchQuestion(sheet.id, id) } label: { Image(systemName: "xmark") .font(.system(size: 9, weight: .bold)) }
                        .buttonStyle(.plain).foregroundStyle(Theme.muted).help("Remove")
                }
                .padding(.horizontal, 11).padding(.vertical, 9)
                .overlay(RoundedRectangle(cornerRadius: 9).stroke(Theme.line))
            }
            Menu {
                let all = store.trunk.allResearchQuestions
                ForEach(all) { q in
                    Button { store.toggleResearchQuestion(sheet.id, q.id) } label: { check(q.text, sheet.researchQuestions.contains(q.id)) }
                }
                if !all.isEmpty { Divider() }
                Button("New Research Question…") { store.askNewResearchQuestion(assignTo: sheet.id) }
            } label: { addLabel("Add question") }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
        }
    }

    private var themes: some View {
        FlowLayout(spacing: 6) {
            ForEach(sheet.themes, id: \.self) { id in
                let known = store.trunk.themes.first { $0.id == id }
                Chip(text: known?.name ?? "Unknown: \(id)", tint: Theme.body, warning: known == nil) {
                    store.toggleTheme(sheet.id, id)
                }
            }
            Menu {
                ForEach(store.trunk.themes) { t in
                    Button { store.toggleTheme(sheet.id, t.id) } label: { check(t.name, sheet.themes.contains(t.id)) }
                }
                if !store.trunk.themes.isEmpty { Divider() }
                Button("New Theme…") { store.askNewTheme(assignTo: sheet.id) }
            } label: { addLabel("Add") }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
        }
    }

    @ViewBuilder private var sources: some View {
        let keys = Citations.keys(in: sheet.body)
        VStack(alignment: .leading, spacing: 10) {
            if keys.isEmpty {
                hint("None cited yet. Type @ in the text to cite.")
            }
            ForEach(keys, id: \.self) { key in
                SourceRow(key: key, entry: store.bibliography[key], haveBibliography: !store.bibliography.isEmpty)
                    .contentShape(Rectangle())
                    .onTapGesture { store.openLibrary(key) }
                    .help("Open in the library")
            }
            bibliographyNote
        }
    }

    @ViewBuilder private var bibliographyNote: some View {
        switch store.bibliographyStatus {
        case .missing:
            Button { store.chooseAndLinkBibliography() } label: {
                Text("No bibliography linked. Link a .bib file ›").font(Theme.ui(12)).foregroundStyle(Theme.accent)
            }
            .buttonStyle(.plain)
        case .unreadable(let message):
            hint("Could not read the bibliography: \(message)")
        case .loaded(let count):
            Button { store.chooseAndLinkBibliography() } label: {
                Text("\(count) references · change ›").font(Theme.ui(12)).foregroundStyle(Theme.muted)
            }
            .buttonStyle(.plain).help("Link a different .bib file")
        }
    }

    private var rawYAML: some View {
        Text((try? sheet.frontMatterYAML()) ?? "")
            .font(Theme.mono(11)).foregroundStyle(Theme.muted).textSelection(.enabled)
            .padding(10).frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.panel, in: RoundedRectangle(cornerRadius: 8))
            .padding(18)
    }

    /// Pinned to the bottom of the inspector.
    private var footer: some View {
        VStack(alignment: .leading, spacing: 8) {
            dateRow("Created", sheet.created.formatted(date: .abbreviated, time: .omitted))
            dateRow("Edited", sheet.modified.formatted(date: .abbreviated, time: .shortened))
            Button { store.showYAML.toggle() } label: {
                Text(store.showYAML ? "Hide raw YAML ‹" : "View raw YAML ›").font(Theme.ui(12)).foregroundStyle(Theme.accent)
            }
            .buttonStyle(.plain).padding(.top, 2)
        }
        .padding(.horizontal, 18).padding(.vertical, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.card)
        .overlay(alignment: .top) { Rectangle().fill(Theme.line).frame(height: 1) }
    }

    private func dateRow(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label).foregroundStyle(Theme.muted)
            Spacer()
            Text(value).foregroundStyle(Theme.body)
        }
        .font(Theme.ui(12))
    }

    // MARK: Bits

    private func subtitle(for id: String) -> String {
        if let parent = store.trunk.parentResearchQuestion(of: id) { return "\(id) · under \(parent.id)" }
        return id
    }

    @ViewBuilder private func check(_ text: String, _ on: Bool) -> some View {
        if on { Label(text, systemImage: "checkmark") } else { Text(text) }
    }

    private func field(_ text: String, warning: Bool = false) -> some View {
        HStack {
            Text(text).font(Theme.ui(13.5)).foregroundStyle(warning ? Color.red : Theme.body).lineLimit(1)
            Spacer(minLength: 4)
            Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold)).foregroundStyle(Theme.muted)
        }
        .padding(.horizontal, 10).padding(.vertical, 7)
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Theme.line))
        .contentShape(Rectangle())
    }

    private func hint(_ text: String) -> some View {
        Text(text).font(Theme.ui(12)).foregroundStyle(Theme.muted)
    }

    private func action(_ text: String, _ label: String, _ run: @escaping () -> Void) -> some View {
        HStack {
            hint(text)
            Spacer()
            Button(action: run) { Text(label).font(Theme.ui(12)).foregroundStyle(Theme.accent).underline() }.buttonStyle(.plain)
        }
    }

    private func addLabel(_ text: String) -> some View {
        Label(text, systemImage: "plus").font(Theme.ui(12.5)).foregroundStyle(Theme.accent)
    }
}

/// One cited source: short label and title when the bibliography knows it, a warning when it does not.
private struct SourceRow: View {
    let key: String
    let entry: BibEntry?
    let haveBibliography: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            if let entry {
                Text(entry.shortLabel).font(Theme.ui(13.5, .semibold)).foregroundStyle(Theme.text)
                if !entry.detail.isEmpty, entry.detail != entry.shortLabel {
                    Text(entry.detail).font(Theme.ui(12)).foregroundStyle(Theme.muted).lineLimit(2)
                }
                Text(key).font(Theme.mono(11)).foregroundStyle(Theme.accent)
            } else {
                Text(key).font(Theme.mono(12.5)).foregroundStyle(haveBibliography ? Color.orange : Theme.accent)
                if haveBibliography {
                    Text("Not in the bibliography").font(Theme.ui(12)).foregroundStyle(Color.orange)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .textSelection(.enabled)
    }
}
