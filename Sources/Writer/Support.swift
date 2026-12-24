import AppKit
import SwiftUI
import UniformTypeIdentifiers
import WriterCore

// MARK: - Sheet display

extension Sheet {
    /// Sheets have no title field: the first line of the body names them.
    var displayTitle: String {
        for line in body.prefix(400).split(separator: "\n", omittingEmptySubsequences: true) {
            let t = line.drop { $0 == "#" || $0 == " " || $0 == "\t" }.trimmingCharacters(in: .whitespaces)
            if !t.isEmpty { return t }
        }
        return "Untitled sheet"
    }

    /// A one-line preview from the text after the title line.
    var snippet: String {
        let lines = body.prefix(600).split(separator: "\n", omittingEmptySubsequences: true)
        guard lines.count > 1 else { return "" }
        return lines.dropFirst().joined(separator: " ")
    }

    var wordCount: Int {
        body.split(whereSeparator: \.isWhitespace).count
    }
}

extension SheetStatus {
    var label: String { rawValue.capitalized }

    var color: Color {
        switch self {
        case .stub: .gray
        case .draft: .orange
        case .review: .purple
        case .final: .green
        }
    }
}

// MARK: - File panels

@MainActor
enum Panels {
    static func chooseProjectFolder() -> URL? {
        let panel = NSOpenPanel()
        panel.title = "Open Project"
        panel.message = "Choose a Writer project folder (the one containing trunk.yaml and sheets/)."
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        return panel.runModal() == .OK ? panel.url : nil
    }

    static func chooseBibliography() -> URL? {
        let panel = NSOpenPanel()
        panel.title = "Link Bibliography"
        panel.message = "Choose the .bib file exported from Zotero (Better BibTeX). Writer reads it and never changes it."
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.init(filenameExtension: "bib") ?? .plainText, .plainText]
        return panel.runModal() == .OK ? panel.url : nil
    }

    static func chooseNewProjectLocation() -> URL? {
        let panel = NSSavePanel()
        panel.title = "New Project"
        panel.message = "A project is a folder holding trunk.yaml and your sheets."
        panel.nameFieldStringValue = "My Dissertation.writer"
        panel.nameFieldLabel = "Project name:"
        panel.canCreateDirectories = true
        panel.allowsOtherFileTypes = true
        panel.isExtensionHidden = false
        return panel.runModal() == .OK ? panel.url : nil
    }
}

// MARK: - Small shared views

/// Left-to-right layout that wraps onto new lines (for chips).
struct FlowLayout: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0, usedWidth: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > 0 && x + size.width > maxWidth { x = 0; y += rowHeight + spacing; rowHeight = 0 }
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
            usedWidth = max(usedWidth, x - spacing)
        }
        return CGSize(width: usedWidth, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowHeight: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > bounds.minX && x + size.width > bounds.maxX { x = bounds.minX; y += rowHeight + spacing; rowHeight = 0 }
            view.place(at: CGPoint(x: x, y: y), proposal: .unspecified)
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}

struct Chip: View {
    var text: String
    var tint: Color = .accentColor
    var warning = false
    var onRemove: (() -> Void)?

    var body: some View {
        HStack(spacing: 5) {
            Text(text).lineLimit(1)
            if let onRemove {
                Button(action: onRemove) {
                    Image(systemName: "xmark").font(.system(size: 8, weight: .bold))
                }
                .buttonStyle(.plain)
                .help("Remove")
            }
        }
        .font(Theme.ui(12.5))
        .foregroundStyle(warning ? Color.red : tint)
        .padding(.horizontal, 10)
        .padding(.vertical, 3)
        .background(warning ? Color.red.opacity(0.12) : Theme.panel, in: Capsule())
        .frame(maxWidth: 300)
    }
}

/// A one-line text prompt, presented as a sheet.
struct PromptSheet: View {
    let request: PromptRequest
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @FocusState private var focused: Bool

    private var trimmed: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(request.title).font(.headline)
            if !request.message.isEmpty {
                Text(request.message).font(.callout).foregroundStyle(.secondary)
            }
            TextField(request.placeholder, text: $text)
                .textFieldStyle(.roundedBorder)
                .focused($focused)
                .onSubmit(commit)
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(request.confirmLabel, action: commit)
                    .keyboardShortcut(.defaultAction)
                    .disabled(trimmed.isEmpty)
            }
        }
        .padding(20)
        .frame(width: 380)
        .onAppear { focused = true }
    }

    private func commit() {
        guard !trimmed.isEmpty else { return }
        let value = trimmed
        dismiss()
        request.submit(value)
    }
}
