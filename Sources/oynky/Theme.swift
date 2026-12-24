import AppKit
import SwiftUI

/// The system's own greys, so the panel sits among the other menu bar panels, and two colors of ours: sage for the measure itself (the figure and its curve),
/// vermilion only for what is worth a look.
enum Theme {
    static let alert = adaptive(0xD93A26, 0xFF6F5C)

    /// Nearly solid: a hint of what is behind, never enough to blur the text.
    static let background = Color(nsColor: .windowBackgroundColor).opacity(0.95)
    static let ink = Color(nsColor: .labelColor)
    static let dim = Color(nsColor: .secondaryLabelColor)
    static let line = Color(nsColor: .separatorColor)
    static let fill = Color(nsColor: .tertiarySystemFill)
    static let tile = Color(nsColor: .secondarySystemFill)
    static let curve = Color(nsColor: .secondaryLabelColor)
    static let sage = Color(nsColor: adaptive(0x276F50, 0x6FCF9F))
    static let mark = Color(nsColor: alert)
    /// Vermilion for text: a step further from the background than the marks.
    static let warning = Color(nsColor: adaptive(0xBE2E1C, 0xFF8D7D))

    private static func adaptive(_ light: Int, _ dark: Int) -> NSColor {
        NSColor(name: nil) { appearance in
            let hex = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
        }
    }
}
