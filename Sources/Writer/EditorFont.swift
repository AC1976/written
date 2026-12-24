import AppKit
import SwiftUI

/// The typeface of the writing surface: one of the fonts that ship with macOS.
enum LineSpacing: String, CaseIterable, Identifiable {
    case extraCompact, compact, normal, relaxed

    var id: String { rawValue }
    var label: String {
        switch self {
        case .extraCompact: "Extra Compact"
        case .compact: "Compact"
        case .normal: "Normal"
        case .relaxed: "Relaxed"
        }
    }
    /// Extra points between the lines of a paragraph.
    var line: CGFloat {
        switch self {
        case .extraCompact: 0
        case .compact: 2.5
        case .normal: 5
        case .relaxed: 8
        }
    }
    /// Points after a paragraph.
    var paragraph: CGFloat {
        switch self {
        case .extraCompact: 6
        case .compact: 8
        case .normal: 11
        case .relaxed: 14
        }
    }
}

struct EditorFont: Equatable {
    var id: String
    var size: CGFloat
    var spacing: LineSpacing

    static let defaultID = "system"
    static let sizes: ClosedRange<CGFloat> = 13...28
    static let defaultSize: CGFloat = 18.5

    /// Apple's own system designs, then preinstalled families that suit long writing.
    private static let designs: [(id: String, name: String, design: NSFontDescriptor.SystemDesign)] = [
        ("system", "San Francisco", .default), ("serif", "New York", .serif),
        ("rounded", "SF Rounded", .rounded), ("mono", "SF Mono", .monospaced),
    ]
    private static let families = [
        "Athelas", "Avenir Next", "Baskerville", "Charter", "Cochin", "Georgia", "Helvetica Neue",
        "Hoefler Text", "Iowan Old Style", "Optima", "Palatino", "Seravek", "Times New Roman",
    ]

    /// Only what this Mac has.
    @MainActor static let choices: [(id: String, name: String)] = {
        // Ask for the font itself: some bundled families load fine but are not listed as available.
        let present = families.filter {
            NSFontManager.shared.font(withFamily: $0, traits: [], weight: 5, size: 12) != nil
        }
        return designs.map { ($0.id, $0.name) } + present.map { ($0, $0) }
    }()

    @MainActor var name: String { Self.choices.first { $0.id == id }?.name ?? "San Francisco" }

    /// A font at `size` points. Falls back to the system font if the family is gone.
    @MainActor func nsFont(size: CGFloat, weight: NSFont.Weight = .regular) -> NSFont {
        let system = NSFont.systemFont(ofSize: size, weight: weight)
        if let design = Self.designs.first(where: { $0.id == id })?.design {
            return system.fontDescriptor.withDesign(design).flatMap { NSFont(descriptor: $0, size: size) } ?? system
        }
        let traits: NSFontTraitMask = weight.rawValue >= NSFont.Weight.semibold.rawValue ? .boldFontMask : []
        return NSFontManager.shared.font(withFamily: id, traits: traits, weight: traits.isEmpty ? 5 : 9, size: size) ?? system
    }
}

/// Font and size controls, shared by the menu bar and the status bar.
struct EditorFontMenuItems: View {
    let store: ProjectStore

    var body: some View {
        Picker("Font", selection: Binding(get: { store.editorFont.id }, set: { store.editorFont.id = $0 })) {
            ForEach(EditorFont.choices, id: \.id) { Text($0.name).tag($0.id) }
        }
        .pickerStyle(.inline)
        Divider()
        Picker("Line Spacing", selection: Binding(get: { store.editorFont.spacing }, set: { store.editorFont.spacing = $0 })) {
            ForEach(LineSpacing.allCases) { Text($0.label).tag($0) }
        }
        .pickerStyle(.inline)
        Divider()
        Button("Bigger Text") { store.resizeEditorText(by: 1) }
            .keyboardShortcut("+")
            .disabled(store.editorFont.size >= EditorFont.sizes.upperBound)
        Button("Smaller Text") { store.resizeEditorText(by: -1) }
            .keyboardShortcut("-")
            .disabled(store.editorFont.size <= EditorFont.sizes.lowerBound)
        Button("Default Text Size") { store.editorFont.size = EditorFont.defaultSize }
            .keyboardShortcut("0")
    }
}
