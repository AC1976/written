import AppKit
import SwiftUI

extension NSColor {
    convenience init(hex: UInt32, alpha: CGFloat = 1) {
        self.init(
            srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: alpha
        )
    }

    /// A colour that follows the system light/dark appearance.
    static func dynamic(light: UInt32, dark: UInt32) -> NSColor {
        NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            return NSColor(hex: isDark ? dark : light)
        }
    }
}

/// "Studio": near-white paper, one electric violet accent, system fonts.
/// Each colour has a light and a dark value; all text pairs meet 4.5:1.
enum Theme {
    // AppKit versions (used by the text editor)
    static let nsText = NSColor.dynamic(light: 0x1F1F1C, dark: 0xE9E9E4)
    static let nsMuted = NSColor.dynamic(light: 0x6A6A64, dark: 0xA3A39B)
    static let nsAccent = NSColor.dynamic(light: 0x5B3DF5, dark: 0x9C8FFF)
    static let nsAccentSoft = NSColor.dynamic(light: 0xEFEBFF, dark: 0x2B2658)
    static let nsTitle = NSColor.dynamic(light: 0x111110, dark: 0xF6F6F2)

    // SwiftUI versions
    static let bg = Color(nsColor: .dynamic(light: 0xFAFAF8, dark: 0x131312))
    static let panel = Color(nsColor: .dynamic(light: 0xF2F2EE, dark: 0x1A1A19))
    static let card = Color(nsColor: .dynamic(light: 0xFFFFFF, dark: 0x222221))
    static let line = Color(nsColor: .dynamic(light: 0xE4E4DE, dark: 0x2C2C2A))
    static let track = Color(nsColor: .dynamic(light: 0xDADAD3, dark: 0x3A3A37))
    static let text = Color(nsColor: nsTitle)
    static let body = Color(nsColor: nsText)
    static let muted = Color(nsColor: nsMuted)
    static let accent = Color(nsColor: nsAccent)
    static let accentSoft = Color(nsColor: .dynamic(light: 0xEAE6FF, dark: 0x2B2658))
    static let accentText = Color(nsColor: .dynamic(light: 0x4630C8, dark: 0xC4BCFF))

    static func ui(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight)
    }

    static func mono(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: .monospaced)
    }
}

/// Makes the window's title bar transparent so the panes run edge to edge.
struct WindowStyler: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        Task { @MainActor in
            guard let window = view.window else { return }
            window.titlebarAppearsTransparent = true
            window.titleVisibility = .hidden
            window.styleMask.insert(.fullSizeContentView)
            window.isMovableByWindowBackground = false  // would swallow sheet drags in the outline
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {}
}

/// A thin hairline between panes.
struct Hairline: View {
    var body: some View { Rectangle().fill(Theme.line).frame(width: 1) }
}
