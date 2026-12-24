import SwiftUI
import WriterCore

/// All sources of the project: a list on the left, a form for one source on the right.
struct LibraryView: View {
    let store: ProjectStore
    @Bindable var model: LibraryModel

    var body: some View {
        Group {
            if store.project == nil {
                placeholder("Open a project to manage its sources.")
            } else {
                HStack(spacing: 0) {
                    list.frame(width: 300).background(Theme.panel)
                    Hairline()
                    if model.draft != nil {
                        SourceForm(store: store, model: model)
                    } else {
                        placeholder(store.bibliography.isEmpty
                            ? "No sources yet. Add one with the + button."
                            : "Select a source, or add one with the + button.")
                    }
                }
            }
        }
        .background(Theme.bg)
        .tint(Theme.accent)
        .confirmationDialog("Save your changes to this source?",
                            isPresented: flag(model.pending != nil) { model.pending = nil }) {
            if model.problems.isEmpty {
                Button("Save") {
                    let next = model.pending
                    model.pending = nil
                    model.save()   // a rename of a cited source asks first, and stays on the form
                    if model.draft?.hasChanges == false, let next { model.open(next) }
                }
            }
            Button("Discard Changes", role: .destructive) { if let next = model.pending { model.open(next) } }
            Button("Keep Editing", role: .cancel) { model.pending = nil }
        }
        .alert("Bibliography", isPresented: flag(model.error != nil) { model.error = nil }) {
            Button("OK") {}
        } message: {
            Text(model.error ?? "")
        }
    }

    private func flag(_ value: Bool, clear: @escaping () -> Void) -> Binding<Bool> {
        Binding(get: { value }, set: { if !$0 { clear() } })
    }

    private func placeholder(_ text: String) -> some View {
        Text(text).font(Theme.ui(14)).foregroundStyle(Theme.muted)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var matches: [BibEntry] {
        let query = model.search.trimmingCharacters(in: .whitespaces)
        return query.isEmpty
            ? store.bibliography.entries.sorted { $0.shortLabel.localizedStandardCompare($1.shortLabel) == .orderedAscending }
            : store.bibliography.search(query, limit: .max)
    }

    private var list: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                TextField("Search sources", text: $model.search).textFieldStyle(.roundedBorder)
                Menu {
                    ForEach(SourceKind.allCases.filter { $0 != .other }) { kind in
                        Button(kind.label) { model.go(to: .new(kind)) }
                    }
                } label: { Image(systemName: "plus") }
                .fixedSize().help("New source")
            }
            .padding(12)

            List(selection: Binding(get: { model.draft?.originalKey },
                                    set: { if let key = $0 { model.go(to: .entry(key)) } })) {
                let grouped = Dictionary(grouping: matches) {
                    SourceKind.of(type: $0.type, subtype: $0.fields["entrysubtype"])
                }
                ForEach(SourceKind.allCases.filter { grouped[$0] != nil }) { kind in
                    Section(kind.label) {
                        ForEach(grouped[kind] ?? []) { entry in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(entry.shortLabel).font(Theme.ui(13, .medium)).lineLimit(1)
                                Text(entry.key).font(Theme.mono(10.5)).foregroundStyle(.secondary).lineLimit(1)
                            }
                            .tag(entry.key)
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
        }
    }
}

private struct SourceForm: View {
    let store: ProjectStore
    @Bindable var model: LibraryModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        if let draft = model.draft {
            VStack(spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        Text(draft.isNew ? "New \(draft.kind.label.lowercased())" : draft.kind.label)
                            .font(Theme.ui(20, .bold)).foregroundStyle(Theme.text)
                        footnote(draft)
                        if draft.kind == .legislation { subtype(draft) }
                        ForEach(draft.kind.fields) { field in row(field, draft) }
                        citekey(draft)
                        if !draft.keptFieldNames.isEmpty {
                            caption("Also in this entry, and kept as they are: \(draft.keptFieldNames.joined(separator: ", "))")
                        }
                        if !draft.isNew { usage(draft) }
                    }
                    .padding(24)
                    .frame(maxWidth: 640, alignment: .leading)
                    .frame(maxWidth: .infinity)
                }
                actions(draft)
            }
            .id(draft.originalKey ?? "new-\(draft.kind.rawValue)")
            .confirmationDialog("Delete “\(draft.originalKey ?? "")”?", isPresented: $model.confirmingDelete) {
                Button("Delete Source", role: .destructive) { model.delete() }
            } message: {
                let count = store.sheets(citing: draft.originalKey ?? "").count
                Text(count == 0 ? "No sheet cites it." : "\(count) sheet(s) cite it. Those cites will show as missing.")
            }
            .confirmationDialog("Sheets cite “\(draft.originalKey ?? "")”", isPresented: $model.confirmingRename) {
                Button("Rename and Update Sheets") { model.write(updatingSheets: true) }
                Button("Rename Only", role: .destructive) { model.write(updatingSheets: false) }
            } message: {
                Text("\(store.sheets(citing: draft.originalKey ?? "").count) sheet(s) use the old citekey.")
            }
        }
    }

    private func value(_ name: String) -> Binding<String> {
        Binding(get: { model.draft?.values[name] ?? "" },
                set: { new in model.edit { $0.values[name] = new.isEmpty ? nil : new } })
    }

    private func caption(_ text: String) -> some View {
        Text(text).font(Theme.ui(11.5)).foregroundStyle(Theme.muted)
    }

    private func label(_ text: String) -> some View {
        Text(text).font(Theme.ui(12, .semibold)).foregroundStyle(Theme.muted)
    }

    @ViewBuilder private func row(_ field: SourceField, _ draft: SourceDraft) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            label(field.required ? "\(field.label) *" : field.label)
            if field.isNames {
                TextField(field.hint, text: value(field.name), axis: .vertical)
                    .lineLimit(1...6).textFieldStyle(.roundedBorder)
                Toggle("Organisation", isOn: Binding(
                    get: { model.draft?.organisations.contains(field.name) ?? false },
                    set: { on in model.edit { if on { $0.organisations.insert(field.name) } else { $0.organisations.remove(field.name) } } }))
                    .font(Theme.ui(11.5))
                caption("One name per line (⌥↩ for a new line).")
            } else {
                TextField(field.hint, text: value(field.name)).textFieldStyle(.roundedBorder)
            }
        }
    }

    private func subtype(_ draft: SourceDraft) -> some View {
        let known = SourceDraft.legislationSubtypes
        return Picker("Kind", selection: Binding(get: { model.draft?.subtype ?? "" },
                                                 set: { new in model.edit { $0.subtype = new } })) {
            ForEach(known.contains(draft.subtype) ? known : known + [draft.subtype], id: \.self) {
                Text($0.isEmpty ? "Not set" : $0).tag($0)
            }
        }
        .fixedSize()
    }

    private func citekey(_ draft: SourceDraft) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            label("Citekey *")
            TextField("Filled in as you type", text: Binding(
                get: { model.draft?.key ?? "" },
                set: { new in
                    guard new != model.draft?.key else { return }
                    model.keyIsSuggested = false
                    model.edit { $0.key = new }
                }))
                .textFieldStyle(.roundedBorder).font(Theme.mono(12.5))
        }
    }

    /// The footnote as the preview would print it, from the entry as it would be written.
    private func footnote(_ draft: SourceDraft) -> some View {
        var sample = draft
        if sample.key.isEmpty { sample.key = "new" }
        let bibliography = Bibliography.parse(sample.entryText())
        var line = AttributedString()
        for run in CiteFormatter(bibliography: bibliography).footnote("[@\(sample.key)]") {
            var part = AttributedString(run.text)
            if run.italic { part.inlinePresentationIntent = .emphasized }
            line += part
        }
        return VStack(alignment: .leading, spacing: 5) {
            label("FOOTNOTE")
            Text(draft.values.isEmpty ? AttributedString("Fill in the fields to see it.") : line)
                .font(Theme.ui(13)).foregroundStyle(Theme.body).textSelection(.enabled)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.accentSoft, in: RoundedRectangle(cornerRadius: 9))
    }

    private func usage(_ draft: SourceDraft) -> some View {
        let sheets = store.sheets(citing: draft.originalKey ?? "")
        return VStack(alignment: .leading, spacing: 5) {
            label("CITED IN")
            if sheets.isEmpty { caption("Not cited yet.") }
            ForEach(sheets, id: \.id) { sheet in
                Button(sheet.displayTitle) {
                    store.selection = sheet.id
                    openWindow(id: "main")
                }
                .buttonStyle(.link)
            }
        }
    }

    private func actions(_ draft: SourceDraft) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if draft.hasChanges, !draft.values.isEmpty {
                ForEach(model.problems, id: \.self) { Text($0).font(Theme.ui(12)).foregroundStyle(.orange) }
            }
            HStack {
                if !draft.isNew {
                    Button("Delete…", role: .destructive) { model.confirmingDelete = true }
                    Button("Copy Cite") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString("[@\(draft.originalKey ?? "")]", forType: .string)
                    }
                }
                Spacer()
                Button(draft.isNew ? "Cancel" : "Revert") {
                    if let key = draft.originalKey { model.open(.entry(key)) } else { model.draft = nil }
                }
                .disabled(!draft.isNew && !draft.hasChanges)
                Button("Save") { model.save() }
                    .keyboardShortcut(.return, modifiers: .command)
                    .buttonStyle(.borderedProminent)
                    .disabled(!draft.hasChanges || !model.problems.isEmpty)
            }
        }
        .padding(14)
        .background(Theme.card)
        .overlay(alignment: .top) { Rectangle().fill(Theme.line).frame(height: 1) }
    }
}
