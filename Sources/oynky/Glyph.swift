import AppKit

/// The menu bar glyph: a rounded square with three bars cut out of it. Two states only: a template
/// image (the menu bar's own color) with level bars while nothing is found, vermilion with rising
/// bars on a finding. The shape changes with the color, so the state does not rest on color alone.
enum Glyph {
    static let size = NSSize(width: 18, height: 18)
    /// The slot in the menu bar: square, like the icons around it.
    static let slot: CGFloat = 24

    static func image(alert: Bool) -> NSImage {
        // Drawn on demand, so the vermilion follows the menu bar when it turns light or dark.
        let image = NSImage(size: size, flipped: false) { bounds in
            (alert ? Theme.alert : .black).set()
            let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 1.3, dy: 1.3), xRadius: 4.6, yRadius: 4.6)
            path.windingRule = .evenOdd  // the bars are holes: the menu bar shows through
            let bars: [Double] = alert ? [3, 5, 9] : [3, 3, 3]
            for (i, height) in bars.enumerated() {
                path.appendRoundedRect(NSRect(x: 4.6 + Double(i) * 3.4, y: 4.6, width: 2, height: height), xRadius: 0.6, yRadius: 0.6)
            }
            path.fill()
            return true
        }
        image.isTemplate = !alert
        image.accessibilityDescription = "oynky"
        return image
    }
}
