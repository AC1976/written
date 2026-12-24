import AppKit
import SwiftUI
import WriterCore

/// A markdown text view that styles as you type: a large title on the first line,
/// headings, and `@citekey` chips. The text itself stays plain markdown.
struct MarkdownEditor: NSViewRepresentable {
    @Binding var text: String
    var focusToken: Int
    var autofocus: Bool
    var font: EditorFont
    var bibliography: Bibliography = .empty

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.borderType = .noBorder

        let tv = PlainPasteTextView()
        tv.delegate = context.coordinator
        tv.isRichText = true            // attributes are ours; paste is forced to plain text
        tv.allowsUndo = true
        tv.usesFindBar = true
        tv.drawsBackground = false
        tv.isAutomaticQuoteSubstitutionEnabled = false
        tv.isAutomaticDashSubstitutionEnabled = false
        tv.isAutomaticTextReplacementEnabled = false
        tv.textContainerInset = NSSize(width: 0, height: 6)
        tv.textContainer?.lineFragmentPadding = 0
        tv.minSize = NSSize(width: 0, height: 0)
        tv.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        tv.isVerticallyResizable = true
        tv.isHorizontallyResizable = false
        tv.autoresizingMask = [.width]
        tv.textContainer?.widthTracksTextView = true
        tv.insertionPointColor = Theme.nsAccent
        tv.string = text
        EditorStyle.apply(to: tv, font: font)

        scroll.documentView = tv
        context.coordinator.textView = tv
        context.coordinator.lastToken = focusToken
        context.coordinator.lastFont = font
        if autofocus {
            Task { @MainActor in tv.window?.makeFirstResponder(tv) }
        }
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        let coordinator = context.coordinator
        coordinator.parent = self
        guard let tv = coordinator.textView else { return }

        if tv.string != text {
            let selection = tv.selectedRange()
            tv.string = text
            let length = (text as NSString).length
            tv.setSelectedRange(NSRange(location: min(selection.location, length), length: 0))
            EditorStyle.apply(to: tv, font: font)
        }
        if font != coordinator.lastFont {
            coordinator.lastFont = font
            EditorStyle.apply(to: tv, font: font)
        }
        if focusToken != coordinator.lastToken {
            coordinator.lastToken = focusToken
            Task { @MainActor in tv.window?.makeFirstResponder(tv) }
        }
    }

    static func dismantleNSView(_ nsView: NSScrollView, coordinator: Coordinator) {
        MainActor.assumeIsolated { coordinator.dismissSuggestions() }
    }

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: MarkdownEditor
        weak var textView: NSTextView?
        var lastToken = 0
        var lastFont: EditorFont?
        private let popup = CitePopup()
        /// After accepting a suggestion the key is complete; do not offer it again until the text changes.
        private var settledText: String?

        init(_ parent: MarkdownEditor) {
            self.parent = parent
            super.init()
            popup.model.onPick = { [weak self] entry in self?.accept(entry) }
        }

        func textDidChange(_ notification: Notification) {
            guard let tv = textView else { return }
            parent.text = tv.string
            EditorStyle.apply(to: tv, font: parent.font)
            refreshSuggestions()
        }

        func textViewDidChangeSelection(_ notification: Notification) { refreshSuggestions() }

        func textDidEndEditing(_ notification: Notification) { popup.hide() }
        func dismissSuggestions() { popup.hide() }

        // MARK: Citation suggestions

        private func refreshSuggestions() {
            guard let tv = textView, let window = tv.window, !parent.bibliography.isEmpty,
                  tv.selectedRange().length == 0, !tv.hasMarkedText(),
                  tv.string != settledText,
                  let token = Citations.activeToken(in: tv.string, caret: tv.selectedRange().location)
            else { popup.hide(); return }
            let matches = parent.bibliography.search(token.query)
            let caret = tv.firstRect(forCharacterRange: NSRange(location: tv.selectedRange().location, length: 0), actualRange: nil)
            popup.show(matches, below: caret, in: window)
        }

        private func accept(_ entry: BibEntry) {
            guard let tv = textView, let token = Citations.activeToken(in: tv.string, caret: tv.selectedRange().location) else { return }
            popup.hide()
            tv.insertText(entry.key, replacementRange: token.range)
            settledText = tv.string
            tv.window?.makeFirstResponder(tv)
        }

        func textView(_ textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            guard popup.isVisible else { return false }
            switch selector {
            case #selector(NSResponder.moveDown(_:)): popup.move(by: 1); return true
            case #selector(NSResponder.moveUp(_:)): popup.move(by: -1); return true
            case #selector(NSResponder.insertNewline(_:)), #selector(NSResponder.insertTab(_:)):
                if let entry = popup.current { accept(entry); return true }
                return false
            case #selector(NSResponder.cancelOperation(_:)):
                settledText = textView.string
                popup.hide()
                return true
            default: return false
            }
        }
    }
}

/// Pastes are always plain text, so styles from other apps never sneak in.
final class PlainPasteTextView: NSTextView {
    override func paste(_ sender: Any?) { pasteAsPlainText(sender) }
}

@MainActor
enum EditorStyle {
    private static let bracketCitation = try! NSRegularExpression(pattern: #"\[[^\]\n]*@[^\]\n]*\]"#)

    static func apply(to tv: NSTextView, font: EditorFont) {
        guard let storage = tv.textStorage, !tv.hasMarkedText() else { return }
        let ns = storage.string as NSString
        let full = NSRange(location: 0, length: ns.length)

        let bodyFont = font.nsFont(size: font.size)
        let scale = font.size / EditorFont.defaultSize   // headings and chips follow the body size
        let bodyStyle = NSMutableParagraphStyle()
        bodyStyle.lineSpacing = font.spacing.line
        bodyStyle.paragraphSpacing = font.spacing.paragraph
        let bodyAttributes: [NSAttributedString.Key: Any] = [
            .font: bodyFont, .foregroundColor: Theme.nsText, .paragraphStyle: bodyStyle,
        ]

        storage.beginEditing()
        storage.setAttributes(bodyAttributes, range: full)

        // Title (first non-empty line) and `#` headings.
        var seenTitle = false
        ns.enumerateSubstrings(in: full, options: .byParagraphs) { line, range, _, _ in
            guard let line, !line.trimmingCharacters(in: .whitespaces).isEmpty else { return }
            let isHeading = line.hasPrefix("#")
            guard !seenTitle || isHeading else { return }

            let size: CGFloat = (seenTitle ? 24 : 38) * scale
            let style = NSMutableParagraphStyle()
            style.lineSpacing = 2
            style.paragraphSpacing = seenTitle ? 8 : 18
            style.paragraphSpacingBefore = seenTitle ? 8 : 0
            storage.addAttributes([
                .font: font.nsFont(size: size, weight: seenTitle ? .semibold : .bold),
                .foregroundColor: Theme.nsTitle,
                .kern: -size * 0.025,
                .paragraphStyle: style,
            ], range: range)

            let hashes = line.prefix { $0 == "#" || $0 == " " }.utf16.count
            if hashes > 0 {
                storage.addAttribute(.foregroundColor, value: Theme.nsMuted, range: NSRange(location: range.location, length: hashes))
            }
            seenTitle = true
        }

        // Citation chips: `[@a, p. 3; @b]` as one chip, bare `@key` too.
        let chip: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedSystemFont(ofSize: 15 * scale, weight: .medium),
            .foregroundColor: Theme.nsAccent,
            .backgroundColor: Theme.nsAccentSoft,
        ]
        for match in bracketCitation.matches(in: storage.string, range: full) {
            storage.addAttributes(chip, range: match.range)
        }
        for range in Citations.ranges(in: storage.string) {
            storage.addAttributes(chip, range: range)
        }
        storage.endEditing()

        tv.typingAttributes = bodyAttributes
    }
}
