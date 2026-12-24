import Observation
import SwiftUI
import WriterCore

/// Re-ordering that is being tried out: kept until applied or discarded.
@MainActor @Observable
final class StorylineModel {
    var moves: [Storyline.Move] = []
    /// Sections the user has switched off. The inbox starts off.
    var hidden: Set<String> = [StorylineModel.inboxKey]
    var selected: String?

    nonisolated static let inboxKey = "inbox"

    func reset() {
        moves = []
        hidden = [Self.inboxKey]
        selected = nil
    }
}

/// Sheets strung in manuscript order, to be dragged into a new one.
struct StorylineView: View {
    let store: ProjectStore
    @Bindable var model: StorylineModel
    @Environment(\.openWindow) private var openWindow
    @State private var stubSection: Storyline.Section?
    @State private var stubTitle = ""
    @State private var dropTarget: String?

    private let slot: CGFloat = 176
    private let rowHeight: CGFloat = 158
    private let margin: CGFloat = 36

    private enum Item: Identifiable {
        case heading(Storyline.Section)
        case sheet(String, Storyline.Section)
        case end(Storyline.Section)

        var id: String {
            switch self {
            case .heading(let s): "head-\(s.chapterID ?? "inbox")"
            case .sheet(let id, _): id
            case .end(let s): "end-\(s.chapterID ?? "inbox")"
            }
        }
    }

    private var base: Storyline { Storyline(outline: store.outline) }

    var body: some View {
        let base = self.base
        let line = base.applying(model.moves)
        let changes = line.changes(from: base)
        VStack(spacing: 0) {
            if store.project == nil {
                Text("Open a project to see its storyline.").font(Theme.ui(14)).foregroundStyle(Theme.muted)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                filters(line)
                Rectangle().fill(Theme.line).frame(height: 1)
                string(line, changed: changes.isEmpty ? [] : Set(model.moves.map(\.sheetID)))
                footer(changes)
            }
        }
        .background(Theme.bg)
        .tint(Theme.accent)
        .alert("New stub", isPresented: Binding(get: { stubSection != nil }, set: { if !$0 { stubSection = nil } })) {
            TextField("Title", text: $stubTitle)
            Button("Create") {
                store.newStub(titled: stubTitle, inChapter: stubSection?.chapterID)
                stubSection = nil
            }
            Button("Cancel", role: .cancel) { stubSection = nil }
        } message: {
            Text("A sheet with only a title, to hold a place until you write it.")
        }
    }

    // MARK: Section choice

    private func title(of section: Storyline.Section) -> String {
        section.chapterID.map { store.chapterTitle($0) ?? $0 } ?? "Inbox"
    }

    private func filters(_ line: Storyline) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(line.sections, id: \.chapterID) { section in
                    let key = section.chapterID ?? StorylineModel.inboxKey
                    Toggle(isOn: Binding(get: { !model.hidden.contains(key) },
                                         set: { if $0 { model.hidden.remove(key) } else { model.hidden.insert(key) } })) {
                        Text("\(title(of: section)) · \(section.sheetIDs.count)").font(Theme.ui(12.5))
                    }
                    .toggleStyle(.button)
                }
            }
            .padding(.horizontal, 20).padding(.vertical, 12)
        }
    }

    // MARK: The string

    private func point(_ index: Int, perRow: Int) -> CGPoint {
        let row = index / perRow, column = index % perRow
        let wave = 20 * sin(Double(column) * 1.4) + Double(column) * 5   // waves, drifting down to the right
        return CGPoint(x: margin + slot * (CGFloat(column) + 0.5),
                       y: 76 + CGFloat(row) * (rowHeight + CGFloat(perRow) * 5) + CGFloat(wave))
    }

    private func string(_ line: Storyline, changed: Set<String>) -> some View {
        let items: [Item] = line.sections
            .filter { !model.hidden.contains($0.chapterID ?? StorylineModel.inboxKey) }
            .flatMap { section in
                [Item.heading(section)] + section.sheetIDs.map { Item.sheet($0, section) } + [Item.end(section)]
            }
        return GeometryReader { geometry in
            let perRow = max(2, Int((geometry.size.width - margin * 2) / slot))
            let points = items.indices.map { point($0, perRow: perRow) }
            let height = (points.map(\.y).max() ?? 0) + 110
            ScrollView {
                ZStack(alignment: .topLeading) {
                    thread(points, perRow: perRow)
                        .stroke(Theme.accent.opacity(0.45), style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                    ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                        node(item, changed: changed).position(points[index])
                    }
                }
                .frame(width: geometry.size.width, height: max(height, geometry.size.height), alignment: .topLeading)
            }
            .overlay {
                if items.isEmpty {
                    Text("Choose at least one section above.").font(Theme.ui(14)).foregroundStyle(Theme.muted)
                }
            }
        }
    }

    private func thread(_ points: [CGPoint], perRow: Int) -> Path {
        Path { path in
            for (i, p) in points.enumerated() {
                guard i > 0 else { path.move(to: p); continue }
                let q = points[i - 1]
                if i % perRow == 0 {
                    // Swing back under the row to start the next one on the left.
                    path.addCurve(to: p, control1: CGPoint(x: q.x + 110, y: q.y + 110),
                                  control2: CGPoint(x: p.x - 110, y: p.y - 100))
                } else {
                    let middle = (q.x + p.x) / 2
                    path.addCurve(to: p, control1: CGPoint(x: middle, y: q.y), control2: CGPoint(x: middle, y: p.y))
                }
            }
        }
    }

    @ViewBuilder private func node(_ item: Item, changed: Set<String>) -> some View {
        switch item {
        case .heading(let section):
            Text(title(of: section))
                .font(Theme.ui(12.5, .bold)).foregroundStyle(Theme.bg).multilineTextAlignment(.center).lineLimit(3)
                .padding(.horizontal, 12).padding(.vertical, 8)
                .frame(maxWidth: slot - 40)
                .background(Theme.text, in: RoundedRectangle(cornerRadius: 14))
                .overlay { highlight(item.id, radius: 14) }
                .dropDestination(for: String.self) { ids, _ in
                    drop(ids, into: section, before: section.sheetIDs.first)
                } isTargeted: { target(item.id, $0) }
                .help("Drop here to put a sheet first in this section")

        case .end(let section):
            Button { stubTitle = ""; stubSection = section } label: {
                Image(systemName: "plus").font(.system(size: 13, weight: .bold)).foregroundStyle(Theme.accent)
                    .frame(width: 34, height: 34)
                    .background(Theme.card, in: Circle())
                    .overlay(Circle().stroke(Theme.accent.opacity(0.6)))
            }
            .buttonStyle(.plain)
            .overlay { highlight(item.id, radius: 17) }
            .dropDestination(for: String.self) { ids, _ in
                drop(ids, into: section, before: nil)
            } isTargeted: { target(item.id, $0) }
            .help("New stub, or drop a sheet here to put it last in this section")

        case .sheet(let id, let section):
            if let sheet = store.sheet(id) {
                let loose = section.loose.contains(id)
                VStack(spacing: 6) {
                    Text(sheet.status.label.uppercased())
                        .font(Theme.ui(9.5, .bold)).tracking(0.8).foregroundStyle(sheet.status.color)
                        .padding(.horizontal, 7).padding(.vertical, 2)
                        .background(sheet.status.color.opacity(0.14), in: Capsule())
                    Text(sheet.displayTitle)
                        .font(Theme.ui(12.5, .medium)).foregroundStyle(loose ? Theme.muted : Theme.text)
                        .multilineTextAlignment(.center).lineLimit(3)
                }
                .padding(9)
                .frame(width: slot - 26)
                .background(Theme.card, in: RoundedRectangle(cornerRadius: 11))
                .overlay(RoundedRectangle(cornerRadius: 11).stroke(
                    changed.contains(id) || model.selected == id ? Theme.accent : Theme.line,
                    style: StrokeStyle(lineWidth: changed.contains(id) ? 2 : 1, dash: loose ? [4, 3] : [])))
                .shadow(color: .black.opacity(0.08), radius: 4, y: 2)
                .overlay(alignment: .leading) {
                    // Where a dragged sheet will go: just ahead of this one.
                    if dropTarget == id { Capsule().fill(Theme.accent).frame(width: 4).offset(x: -9) }
                }
                .contentShape(Rectangle())
                .onTapGesture(count: 2) {
                    store.selection = id
                    openWindow(id: "main")
                }
                .simultaneousGesture(TapGesture().onEnded { model.selected = id })
                .draggable(id)
                .dropDestination(for: String.self) { ids, _ in
                    drop(ids, into: section, before: id)
                } isTargeted: { target(id, $0) }
                .contextMenu {
                    Button("Open Sheet") { store.selection = id; openWindow(id: "main") }
                    Menu("Status") {
                        ForEach(SheetStatus.allCases, id: \.self) { status in
                            Button(status.label) { store.setStatus(id, status) }
                        }
                    }
                }
                .help(loose ? "Proposed for this chapter, not yet placed. Drag it to place it." : sheet.displayTitle)
            }
        }
    }

    @ViewBuilder private func highlight(_ id: String, radius: CGFloat) -> some View {
        if dropTarget == id { RoundedRectangle(cornerRadius: radius).stroke(Theme.accent, lineWidth: 3).padding(-4) }
    }

    private func target(_ id: String, _ inside: Bool) {
        if inside { dropTarget = id } else if dropTarget == id { dropTarget = nil }
    }

    private func drop(_ ids: [String], into section: Storyline.Section, before: String?) -> Bool {
        dropTarget = nil
        guard let id = ids.first, store.sheet(id) != nil, id != before else { return false }
        model.moves.append(.init(id, to: section.chapterID, before: before))
        return true
    }

    // MARK: Apply

    private func footer(_ changes: Storyline.Changes) -> some View {
        HStack(spacing: 12) {
            Text(changes.isEmpty
                ? "Drag a sheet onto another to put it ahead of it. Nothing changes until you apply."
                : "New order not yet applied.")
                .font(Theme.ui(12.5)).foregroundStyle(changes.isEmpty ? Theme.muted : Theme.accentText)
            Spacer()
            Button("Undo") { _ = model.moves.popLast() }
                .keyboardShortcut("z")
                .disabled(model.moves.isEmpty)
            Button("Discard") { model.moves = [] }
                .disabled(model.moves.isEmpty)
            Button("Apply to Manuscript") { store.applyStoryline() }
                .buttonStyle(.borderedProminent)
                .disabled(changes.isEmpty)
        }
        .padding(.horizontal, 20).padding(.vertical, 12)
        .background(Theme.card)
        .overlay(alignment: .top) { Rectangle().fill(Theme.line).frame(height: 1) }
    }
}
