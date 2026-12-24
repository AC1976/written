import SwiftUI
import WriterCore

/// The writing surface: one centred column of text, nothing else.
struct CanvasView: View {
    let store: ProjectStore
    let sheetID: String

    var body: some View {
        let text = Binding(
            get: { store.sheet(sheetID)?.body ?? "" },
            set: { store.updateBody(sheetID, $0) }
        )
        let isEmpty = text.wrappedValue.isEmpty
        MarkdownEditor(text: text, focusToken: store.focusEditorToken, autofocus: isEmpty, font: store.editorFont, bibliography: store.bibliography)
            .overlay(alignment: .topLeading) {
                if isEmpty {
                    Text("Name this sheet on the first line, then write. Cite with [@citekey].")
                        .font(Font(store.editorFont.nsFont(size: store.editorFont.size) as CTFont))
                        .foregroundStyle(Theme.muted.opacity(0.85))
                        .padding(.top, 6).padding(.leading, 1)
                        .allowsHitTesting(false)
                }
            }
            .frame(maxWidth: 640)
            .padding(.horizontal, 48)
            .padding(.top, 34)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct StatusBar: View {
    let store: ProjectStore
    let sheet: Sheet

    var body: some View {
        let sources = Citations.keys(in: sheet.body).count
        HStack(spacing: 16) {
            Text("\(sheet.wordCount) \(sheet.wordCount == 1 ? "word" : "words")")
            Text("\(sources) \(sources == 1 ? "source" : "sources")")
            Spacer()
            Menu {
                EditorFontMenuItems(store: store)
            } label: {
                Text("Aa  \(store.editorFont.name)")
            }
            .menuStyle(.button).buttonStyle(.plain).fixedSize()
            .help("Editor font and text size")
            HStack(spacing: 5) {
                Circle().fill(store.hasUnsavedChanges ? Color.orange : Color.green).frame(width: 6, height: 6)
                Text(store.hasUnsavedChanges ? "Saving…" : "Saved")
            }
        }
        .font(Theme.ui(12))
        .foregroundStyle(Theme.muted)
        .padding(.horizontal, 40)
        .frame(height: 34)
    }
}
