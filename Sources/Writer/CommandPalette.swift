import SwiftUI

/// ⌘K: type to run any action or jump to any sheet.
struct CommandPalette: View {
    let store: ProjectStore
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var highlighted = 0
    @FocusState private var focused: Bool

    private var results: [QuickAction] { store.quickActions(matching: query) }

    var body: some View {
        let results = results
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass").foregroundStyle(Theme.muted)
                TextField("Run an action or jump to a sheet…", text: $query)
                    .textFieldStyle(.plain)
                    .font(Theme.ui(18))
                    .focused($focused)
                    .onSubmit { run(results) }
                    .onKeyPress(.downArrow) { move(1, count: results.count); return .handled }
                    .onKeyPress(.upArrow) { move(-1, count: results.count); return .handled }
                    .onKeyPress(.escape) { dismiss(); return .handled }
            }
            .padding(14)
            Divider()
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(Array(results.enumerated()), id: \.element.id) { index, action in
                            row(action, selected: index == highlighted)
                                .id(action.id)
                                .onTapGesture { highlighted = index; run(results) }
                        }
                        if results.isEmpty {
                            Text("No matches").foregroundStyle(.secondary).padding(20)
                        }
                    }
                    .padding(6)
                }
                .onChange(of: highlighted) { _, i in
                    if results.indices.contains(i) { proxy.scrollTo(results[i].id) }
                }
            }
            .frame(height: 320)
        }
        .frame(width: 560)
        .background(Theme.card)
        .onAppear { focused = true }
        .onChange(of: query) { highlighted = 0 }
    }

    private func row(_ action: QuickAction, selected: Bool) -> some View {
        HStack(spacing: 10) {
            Image(systemName: action.symbol).frame(width: 20).foregroundStyle(selected ? Theme.accent : Theme.muted)
            Text(action.title).font(Theme.ui(14)).lineLimit(1)
            Spacer()
            if !action.subtitle.isEmpty {
                Text(action.subtitle).font(Theme.ui(12)).foregroundStyle(Theme.muted)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(selected ? Theme.accentSoft : .clear, in: RoundedRectangle(cornerRadius: 8))
        .contentShape(Rectangle())
    }

    private func move(_ delta: Int, count: Int) {
        guard count > 0 else { return }
        highlighted = min(max(highlighted + delta, 0), count - 1)
    }

    private func run(_ results: [QuickAction]) {
        guard results.indices.contains(highlighted) else { return }
        let action = results[highlighted]
        dismiss()
        // Let the palette finish closing before an action opens another sheet.
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(180))
            action.perform()
        }
    }
}
