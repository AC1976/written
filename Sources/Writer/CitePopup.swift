import AppKit
import SwiftUI
import WriterCore

@MainActor @Observable
final class CiteSuggestions {
    var items: [BibEntry] = []
    var selected = 0
    var onPick: (BibEntry) -> Void = { _ in }
}

/// The list that appears under the caret while typing `@…`.
private struct CiteSuggestionList: View {
    let model: CiteSuggestions

    var body: some View {
        VStack(spacing: 2) {
            ForEach(Array(model.items.enumerated()), id: \.element.key) { index, entry in
                let on = index == model.selected
                Button { model.onPick(entry) } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 8) {
                            Text(entry.shortLabel).font(Theme.ui(13.5, .semibold)).foregroundStyle(Theme.text).lineLimit(1)
                            Spacer(minLength: 8)
                            Text(entry.key).font(Theme.mono(11)).foregroundStyle(Theme.accent).lineLimit(1)
                        }
                        if !entry.detail.isEmpty {
                            Text(entry.detail).font(Theme.ui(12)).foregroundStyle(Theme.muted).lineLimit(1)
                        }
                    }
                    .padding(.horizontal, 10).padding(.vertical, 6)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(on ? Theme.accentSoft : Color.clear, in: RoundedRectangle(cornerRadius: 7))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(6)
        .frame(width: 400)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 11))
        .overlay(RoundedRectangle(cornerRadius: 11).stroke(Theme.line))
    }
}

/// A small floating panel that never takes keyboard focus from the editor.
@MainActor
final class CitePopup {
    let model = CiteSuggestions()
    private var panel: NSPanel?
    private let rowHeight: CGFloat = 46

    var isVisible: Bool { panel?.isVisible ?? false }
    var current: BibEntry? { model.items.indices.contains(model.selected) ? model.items[model.selected] : nil }

    func show(_ items: [BibEntry], below caret: NSRect, in window: NSWindow) {
        guard !items.isEmpty else { hide(); return }
        if model.items.map(\.key) != items.map(\.key) { model.selected = 0 }
        model.items = items

        let panel = self.panel ?? makePanel()
        self.panel = panel
        let height = CGFloat(items.count) * rowHeight + CGFloat(items.count - 1) * 2 + 12
        var origin = NSPoint(x: caret.minX, y: caret.minY - height - 6)
        if let screen = window.screen?.visibleFrame {
            origin.x = min(max(origin.x, screen.minX + 8), screen.maxX - 408)
            if origin.y < screen.minY + 8 { origin.y = caret.maxY + 6 }   // no room below: go above
        }
        panel.setFrame(NSRect(origin: origin, size: NSSize(width: 400, height: height)), display: true)
        if panel.parent == nil { window.addChildWindow(panel, ordered: .above) }
        panel.orderFront(nil)
    }

    func move(by delta: Int) {
        guard !model.items.isEmpty else { return }
        model.selected = (model.selected + delta + model.items.count) % model.items.count
    }

    func hide() {
        guard let panel else { return }
        panel.parent?.removeChildWindow(panel)
        panel.orderOut(nil)
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .floating
        panel.hidesOnDeactivate = true
        panel.contentView = NSHostingView(rootView: CiteSuggestionList(model: model))
        return panel
    }
}
