import AppKit
import SwiftUI

/// "Sauge et vermillon": greys tinted green, and one color, vermilion, kept for what is worth a
/// look. Each color has a light and a dark value; text ones reach 4.5:1 on the background.
enum Theme {
    static let alert = adaptive(0xD93A26, 0xFF6F5C)

    static let background = Color(nsColor: adaptive(0xFFFFFF, 0x16201B))
    static let ink = Color(nsColor: adaptive(0x14231D, 0xEDF4F0))
    static let dim = Color(nsColor: adaptive(0x52655D, 0x9CAFA6))
    static let line = Color(nsColor: adaptive(0xDEE7E2, 0x2A3730))
    static let fill = Color(nsColor: adaptive(0xEEF3F0, 0x202C26))
    static let tile = Color(nsColor: adaptive(0xD7E3DD, 0x304039))
    static let curve = Color(nsColor: adaptive(0x82958C, 0x788C82))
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
