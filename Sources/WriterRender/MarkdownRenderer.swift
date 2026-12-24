#if canImport(AppKit)
import AppKit
import Markdown
import WriterCore

/// Fonts and colours for the rendered preview. The app passes its own theme in.
public struct PreviewStyle: @unchecked Sendable {
    public var bodySize: CGFloat = 18
    public var text: NSColor = .labelColor
    public var title: NSColor = .labelColor
    public var muted: NSColor = .secondaryLabelColor
    public var accent: NSColor = .controlAccentColor
    public var accentSoft: NSColor = NSColor.controlAccentColor.withAlphaComponent(0.12)
    public var codeBackground: NSColor = NSColor.labelColor.withAlphaComponent(0.06)
    public var warning: NSColor = .systemOrange
    public var warningSoft: NSColor = NSColor.systemOrange.withAlphaComponent(0.15)

    public init() {}
}

/// Turns a sheet's markdown body into styled text. Cites (`[@a, p. 3]`, `@a`) become chips.
public struct MarkdownRenderer {
    public var style: PreviewStyle
    /// When set, bracketed cites and `^[notes]` become footnotes; cites it cannot find are flagged.
    public var bibliography: Bibliography?

    public init(style: PreviewStyle = PreviewStyle(), bibliography: Bibliography? = nil) {
        self.style = style
        self.bibliography = bibliography
    }

    /// Marks code so cite chips are not painted inside it.
    private static let codeKey = NSAttributedString.Key("writer.code")
    private static let bracketCitation = try! NSRegularExpression(pattern: #"\[[^\]\n]*@[^\]\n]*\]"#)

    public func render(_ body: String) -> NSAttributedString {
        let out = NSMutableAttributedString()

        // As in the editor: a first line that is not a `#` heading is the sheet's title.
        var rest = Substring(body)
        while let first = rest.first, first.isNewline { rest = rest.dropFirst() }
        if !rest.hasPrefix("#"), !rest.isEmpty {
            let line = rest.prefix { !$0.isNewline }
            out.append(block(String(line), font: .systemFont(ofSize: 38, weight: .bold),
                             color: style.title, kern: -0.95, after: 18, before: 0))
            rest = rest.dropFirst(line.count)
        }

        let document = Document(parsing: String(rest))
        for child in document.children { append(child, to: out, indent: 0) }
        while out.string.hasSuffix("\n\n") { out.deleteCharacters(in: NSRange(location: out.length - 1, length: 1)) }

        if let bibliography {
            buildFootnotes(in: out, formatter: CiteFormatter(bibliography: bibliography))
        } else {
            paintCitations(in: out)
        }
        return out
    }

    // MARK: Blocks

    private func append(_ node: Markup, to out: NSMutableAttributedString, indent: CGFloat) {
        switch node {
        case let heading as Heading:
            let sizes: [CGFloat] = [34, 26, 21, 18, 17, 16]
            let size = sizes[min(heading.level, 6) - 1]
            let text = inline(heading.children, base: [
                .font: NSFont.systemFont(ofSize: size, weight: heading.level == 1 ? .bold : .semibold),
                .foregroundColor: style.title, .kern: -size * 0.02,
            ])
            out.append(paragraph(text, spacingBefore: 14, spacingAfter: 8, indent: indent))

        case let p as Paragraph:
            out.append(paragraph(inline(p.children, base: bodyAttributes), spacingBefore: 0, spacingAfter: 14, indent: indent))

        case let quote as BlockQuote:
            let inner = NSMutableAttributedString()
            for child in quote.children { append(child, to: inner, indent: indent + 20) }
            inner.addAttribute(.foregroundColor, value: style.muted, range: NSRange(location: 0, length: inner.length))
            out.append(inner)

        case let list as UnorderedList:
            appendList(list, ordered: false, start: 1, to: out, indent: indent)
        case let list as OrderedList:
            appendList(list, ordered: true, start: Int(list.startIndex), to: out, indent: indent)

        case let code as CodeBlock:
            var text = code.code
            if text.hasSuffix("\n") { text.removeLast() }
            let attributed = NSMutableAttributedString(string: text, attributes: codeAttributes(size: style.bodySize - 3))
            attributed.addAttribute(.backgroundColor, value: style.codeBackground, range: NSRange(location: 0, length: attributed.length))
            out.append(paragraph(attributed, spacingBefore: 2, spacingAfter: 14, indent: indent + 10))

        case is ThematicBreak:
            let rule = NSAttributedString(string: "⁂", attributes: bodyAttributes.merging([.foregroundColor: style.muted]) { $1 })
            let centered = NSMutableParagraphStyle()
            centered.alignment = .center
            centered.paragraphSpacing = 14
            let text = NSMutableAttributedString(attributedString: rule)
            text.addAttribute(.paragraphStyle, value: centered, range: NSRange(location: 0, length: text.length))
            out.append(text)
            out.append(NSAttributedString(string: "\n"))

        case let table as Table:
            appendTable(table, to: out, indent: indent)

        case let html as HTMLBlock:
            out.append(paragraph(NSAttributedString(string: html.rawHTML.trimmingCharacters(in: .newlines), attributes: codeAttributes(size: style.bodySize - 3)),
                                 spacingBefore: 0, spacingAfter: 14, indent: indent))

        default:
            for child in node.children { append(child, to: out, indent: indent) }
        }
    }

    private func appendList(_ list: ListItemContainer, ordered: Bool, start: Int, to out: NSMutableAttributedString, indent: CGFloat) {
        var number = start
        for item in list.listItems {
            let marker: String
            if let box = item.checkbox { marker = box == .checked ? "☑" : "☐" }
            else { marker = ordered ? "\(number)." : "•" }
            number += 1

            let inner = NSMutableAttributedString()
            for child in item.children { append(child, to: inner, indent: indent + 24) }
            // Hang the marker in the gutter of the item's first paragraph.
            let prefix = NSMutableAttributedString(string: marker + "\t", attributes: bodyAttributes.merging([.foregroundColor: style.muted]) { $1 })
            if inner.length > 0 {
                var range = NSRange()
                let existing = inner.attribute(.paragraphStyle, at: 0, effectiveRange: &range) as? NSParagraphStyle
                let hanging = (existing?.mutableCopy() as? NSMutableParagraphStyle) ?? NSMutableParagraphStyle()
                hanging.firstLineHeadIndent = indent
                hanging.headIndent = indent + 24
                hanging.tabStops = [NSTextTab(textAlignment: .left, location: indent + 24)]
                hanging.paragraphSpacing = 4
                prefix.addAttribute(.paragraphStyle, value: hanging, range: NSRange(location: 0, length: prefix.length))
                inner.insert(prefix, at: 0)
                inner.addAttribute(.paragraphStyle, value: hanging, range: NSRange(location: 0, length: min(range.length + prefix.length, inner.length)))
            }
            out.append(inner)
        }
        // A little air after the whole list.
        if out.length > 0 { out.append(NSAttributedString(string: "", attributes: bodyAttributes)) }
    }

    private func appendTable(_ table: Table, to out: NSMutableAttributedString, indent: CGFloat) {
        let columns = max(table.maxColumnCount, 1)
        let width: CGFloat = 640
        let tabs = (0..<columns).map { NSTextTab(textAlignment: .left, location: indent + CGFloat($0) * (width / CGFloat(columns))) }
        let rowStyle = NSMutableParagraphStyle()
        rowStyle.tabStops = tabs
        rowStyle.paragraphSpacing = 4

        func row(_ cells: [Table.Cell], header: Bool) {
            let line = NSMutableAttributedString()
            for (i, cell) in cells.enumerated() {
                if i > 0 { line.append(NSAttributedString(string: "\t")) }
                var base = bodyAttributes
                if header { base[.font] = NSFont.systemFont(ofSize: style.bodySize - 1, weight: .semibold) }
                line.append(inline(cell.children, base: base))
            }
            line.append(NSAttributedString(string: "\n"))
            line.addAttribute(.paragraphStyle, value: rowStyle, range: NSRange(location: 0, length: line.length))
            out.append(line)
        }
        row(Array(table.head.cells), header: true)
        for body in table.body.rows { row(Array(body.cells), header: false) }
        out.append(NSAttributedString(string: "\n", attributes: bodyAttributes))
    }

    // MARK: Inline

    private func inline(_ children: some Sequence<Markup>, base: [NSAttributedString.Key: Any]) -> NSMutableAttributedString {
        let out = NSMutableAttributedString()
        for child in children {
            switch child {
            case let text as Markdown.Text:
                out.append(NSAttributedString(string: text.string, attributes: base))
            case is SoftBreak:
                out.append(NSAttributedString(string: " ", attributes: base))
            case is LineBreak:
                out.append(NSAttributedString(string: "\u{2028}", attributes: base))
            case let em as Emphasis:
                out.append(inline(em.children, base: base.withTrait(.italicFontMask)))
            case let strong as Strong:
                out.append(inline(strong.children, base: base.withTrait(.boldFontMask)))
            case let s as Strikethrough:
                out.append(inline(s.children, base: base.merging([.strikethroughStyle: NSUnderlineStyle.single.rawValue]) { $1 }))
            case let code as InlineCode:
                var attrs = codeAttributes(size: style.bodySize - 2.5)
                attrs[.backgroundColor] = style.codeBackground
                out.append(NSAttributedString(string: code.code, attributes: attrs))
            case let link as Markdown.Link:
                var attrs = base
                attrs[.foregroundColor] = style.accent
                attrs[.underlineStyle] = NSUnderlineStyle.single.rawValue
                if let destination = link.destination, let url = URL(string: destination) { attrs[.link] = url }
                out.append(inline(link.children, base: attrs))
            case let image as Markdown.Image:
                let alt = image.plainText.isEmpty ? "image" : image.plainText
                out.append(NSAttributedString(string: "[\(alt)]", attributes: base.merging([.foregroundColor: style.muted]) { $1 }))
            case let html as InlineHTML:
                _ = html   // raw HTML is not shown
            default:
                out.append(inline(child.children, base: base))
            }
        }
        return out
    }

    // MARK: Cites

    /// Without a bibliography cites stay as typed, shown as chips.
    private func paintCitations(in out: NSMutableAttributedString) {
        let full = NSRange(location: 0, length: out.length)
        var ranges = Self.bracketCitation.matches(in: out.string, range: full).map(\.range)
        ranges += Citations.ranges(in: out.string)
        for range in ranges where !isCode(range, in: out) {
            out.addAttributes(chip(missing: false), range: range)
        }
    }

    // MARK: Footnotes

    private static let inlineNote = try! NSRegularExpression(pattern: #"\^\[(?:[^\[\]\n]|\[[^\[\]\n]*\])*\]"#)

    private func isCode(_ range: NSRange, in text: NSAttributedString) -> Bool {
        text.attribute(Self.codeKey, at: range.location, effectiveRange: nil) != nil
    }

    private func chip(missing: Bool) -> [NSAttributedString.Key: Any] {
        [.font: NSFont.monospacedSystemFont(ofSize: style.bodySize - 3, weight: .medium),
         .foregroundColor: missing ? style.warning : style.accent,
         .backgroundColor: missing ? style.warningSoft : style.accentSoft]
    }

    /// Replaces cites and inline notes with numbers and lists the notes underneath.
    private func buildFootnotes(in out: NSMutableAttributedString, formatter: CiteFormatter) {
        let full = NSRange(location: 0, length: out.length)
        let inline = Self.inlineNote.matches(in: out.string, range: full).map(\.range)
        let groups = Self.bracketCitation.matches(in: out.string, range: full).map(\.range)
            .filter { group in !inline.contains { NSIntersectionRange($0, group).length > 0 } }
        let ranges = (inline + groups).filter { !isCode($0, in: out) }.sorted { $0.location < $1.location }

        let notes = ranges.map { range -> NSAttributedString in
            let isInline = (out.string as NSString).substring(with: range).hasPrefix("^")
            guard isInline else { return noteText((out.string as NSString).substring(with: range), formatter: formatter) }
            // The note's own words, with any cites inside it written out.
            let body = NSRange(location: range.location + 2, length: range.length - 3)
            let text = NSMutableAttributedString(attributedString: out.attributedSubstring(from: body))
            let whole = NSRange(location: 0, length: text.length)
            var cites = Self.bracketCitation.matches(in: text.string, range: whole).map(\.range)
            cites += Citations.ranges(in: text.string).filter { key in !cites.contains { NSIntersectionRange($0, key).length > 0 } }
            for cite in cites.sorted(by: { $0.location > $1.location }) where !isCode(cite, in: text) {
                text.replaceCharacters(in: cite, with: noteText((text.string as NSString).substring(with: cite), formatter: formatter))
            }
            return text
        }

        // Back to front, so earlier ranges stay valid.
        for (index, range) in ranges.enumerated().reversed() {
            var range = range
            let ns = out.string as NSString
            let original = ns.substring(with: range)
            let missing = Citations.keys(in: original).contains { formatter.bibliography[$0] == nil }
            // As in print: no space before the number, and it follows the punctuation.
            var punctuation = ""
            let end = range.location + range.length
            if end < ns.length, ".,;:".contains(ns.substring(with: NSRange(location: end, length: 1))) {
                punctuation = ns.substring(with: NSRange(location: end, length: 1))
                range.length += 1
            }
            if range.location > 0, ns.substring(with: NSRange(location: range.location - 1, length: 1)) == " " {
                range.location -= 1
                range.length += 1
            }
            let surrounding = out.attributes(at: range.location, effectiveRange: nil)
            let mark = NSMutableAttributedString(string: punctuation, attributes: surrounding)
            var raised = surrounding
            raised[.font] = NSFont.systemFont(ofSize: style.bodySize * 0.65, weight: .semibold)
            raised[.foregroundColor] = missing ? style.warning : style.accent
            raised[.baselineOffset] = style.bodySize * 0.35
            mark.append(NSAttributedString(string: "\(index + 1)", attributes: raised))
            out.replaceCharacters(in: range, with: mark)
        }

        // Bare @key stays in the sentence.
        for range in Citations.ranges(in: out.string).reversed() where !isCode(range, in: out) {
            let key = String((out.string as NSString).substring(with: range).dropFirst())
            var attributes = out.attributes(at: range.location, effectiveRange: nil)
            attributes.merge(chip(missing: formatter.bibliography[key] == nil)) { $1 }
            out.replaceCharacters(in: range, with: NSAttributedString(string: formatter.formatInText(key: key), attributes: attributes))
        }

        appendNotes(notes, to: out)
    }

    private func noteText(_ cite: String, formatter: CiteFormatter) -> NSAttributedString {
        let base: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: style.bodySize - 4), .foregroundColor: style.text]
        let text = NSMutableAttributedString()
        for run in formatter.footnote(cite) {
            var attributes = run.italic ? base.withTrait(.italicFontMask) : base
            if run.text.hasPrefix("@") { attributes[.foregroundColor] = style.warning }
            text.append(NSAttributedString(string: run.text, attributes: attributes))
        }
        return text
    }

    private func appendNotes(_ notes: [NSAttributedString], to out: NSMutableAttributedString) {
        guard !notes.isEmpty else { return }
        if !out.string.hasSuffix("\n") { out.append(NSAttributedString(string: "\n", attributes: bodyAttributes)) }

        let size = style.bodySize - 4
        let small: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: size), .foregroundColor: style.muted]
        out.append(paragraph(NSAttributedString(string: "――――――", attributes: small), spacingBefore: 18, spacingAfter: 8, indent: 0))

        let layout = NSMutableParagraphStyle()
        layout.headIndent = 28
        layout.tabStops = [NSTextTab(textAlignment: .left, location: 28)]
        layout.paragraphSpacing = 5
        layout.lineSpacing = 3

        for (index, note) in notes.enumerated() {
            let line = NSMutableAttributedString(string: "\(index + 1)\t", attributes: small)
            let text = NSMutableAttributedString(attributedString: note)
            text.enumerateAttribute(.font, in: NSRange(location: 0, length: text.length)) { value, range, _ in
                // Inline notes carry body-sized text; bring it down to footnote size.
                if let font = value as? NSFont { text.addAttribute(.font, value: NSFontManager.shared.convert(font, toSize: size), range: range) }
            }
            line.append(text)
            if !text.string.hasSuffix(".") { line.append(NSAttributedString(string: ".", attributes: small)) }
            if index < notes.count - 1 { line.append(NSAttributedString(string: "\n", attributes: small)) }
            line.addAttribute(.paragraphStyle, value: layout, range: NSRange(location: 0, length: line.length))
            out.append(line)
        }
    }

    // MARK: Attributes

    private var bodyAttributes: [NSAttributedString.Key: Any] {
        [.font: NSFont.systemFont(ofSize: style.bodySize), .foregroundColor: style.text]
    }

    private func codeAttributes(size: CGFloat) -> [NSAttributedString.Key: Any] {
        [.font: NSFont.monospacedSystemFont(ofSize: size, weight: .regular), .foregroundColor: style.text, Self.codeKey: true]
    }

    private func paragraph(_ text: NSAttributedString, spacingBefore: CGFloat, spacingAfter: CGFloat, indent: CGFloat) -> NSAttributedString {
        let result = NSMutableAttributedString(attributedString: text)
        let paragraphStyle = NSMutableParagraphStyle()
        paragraphStyle.lineSpacing = 7
        paragraphStyle.paragraphSpacingBefore = spacingBefore
        paragraphStyle.paragraphSpacing = spacingAfter
        paragraphStyle.firstLineHeadIndent = indent
        paragraphStyle.headIndent = indent
        result.addAttribute(.paragraphStyle, value: paragraphStyle, range: NSRange(location: 0, length: result.length))
        result.append(NSAttributedString(string: "\n"))
        return result
    }

    private func block(_ string: String, font: NSFont, color: NSColor, kern: CGFloat, after: CGFloat, before: CGFloat) -> NSAttributedString {
        paragraph(NSAttributedString(string: string, attributes: [.font: font, .foregroundColor: color, .kern: kern]),
                  spacingBefore: before, spacingAfter: after, indent: 0)
    }
}

private extension Dictionary where Key == NSAttributedString.Key, Value == Any {
    func withTrait(_ trait: NSFontTraitMask) -> [NSAttributedString.Key: Any] {
        var copy = self
        if let font = self[.font] as? NSFont {
            copy[.font] = NSFontManager.shared.convert(font, toHaveTrait: trait)
        }
        return copy
    }
}
#endif
