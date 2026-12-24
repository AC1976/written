import AppKit
import SwiftUI
import WriterCore
import WriterRender

/// Rendered, read-only view of the selected sheet. Lives beside the editor or in its own window.
struct PreviewPane: View {
    let store: ProjectStore
    let windowed: Bool

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text("PREVIEW").font(Theme.ui(10.5, .semibold)).tracking(1).foregroundStyle(Theme.muted)
                Spacer()
                Button { windowed ? store.dockPreview() : store.popOutPreview() } label: {
                    Label(windowed ? "Dock" : "Pop out", systemImage: windowed ? "rectangle.righthalf.inset.filled" : "arrow.up.forward.app")
                        .labelStyle(.titleAndIcon).font(Theme.ui(12)).foregroundStyle(Theme.muted)
                }
                .buttonStyle(.plain)
                .help(windowed ? "Move the preview back into the main window" : "Move the preview to its own window")
                if !windowed {
                    Button { store.previewMode = .hidden } label: {
                        Image(systemName: "xmark").font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.muted)
                    }
                    .buttonStyle(.plain).help("Hide preview (⇧⌘P)")
                }
            }
            .padding(.horizontal, 18).frame(height: 48)
            .padding(.top, windowed ? 0 : 0)

            if let sheet = store.selectedSheet {
                RenderedText(markdown: sheet.body, bibliography: store.bibliography)
                    .frame(maxWidth: 700)
                    .frame(maxWidth: .infinity)
            } else {
                Spacer()
                Text("Select a sheet to preview it.").font(Theme.ui(14)).foregroundStyle(Theme.muted)
                Spacer()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.bg)
        .tint(Theme.accent)
    }
}

private struct RenderedText: NSViewRepresentable {
    let markdown: String
    let bibliography: Bibliography

    var renderer: MarkdownRenderer {
        var style = PreviewStyle()
        style.text = Theme.nsText
        style.title = Theme.nsTitle
        style.muted = Theme.nsMuted
        style.accent = Theme.nsAccent
        style.accentSoft = Theme.nsAccentSoft
        style.codeBackground = Theme.nsAccentSoft.withAlphaComponent(0.5)
        return MarkdownRenderer(style: style, bibliography: bibliography.isEmpty ? nil : bibliography)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSTextView.scrollableTextView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        guard let tv = scroll.documentView as? NSTextView else { return scroll }
        tv.isEditable = false
        tv.isSelectable = true
        tv.drawsBackground = false
        tv.textContainerInset = NSSize(width: 24, height: 24)
        tv.linkTextAttributes = [:]   // keep the renderer's own link styling
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        let signature = markdown + "\u{0}\(bibliography.entries.count)"
        guard let tv = scroll.documentView as? NSTextView, context.coordinator.last != signature else { return }
        context.coordinator.last = signature
        tv.textStorage?.setAttributedString(renderer.render(markdown))
    }

    func makeCoordinator() -> Coordinator { Coordinator() }
    final class Coordinator { var last: String? }
}
