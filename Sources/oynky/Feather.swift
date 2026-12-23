import AppKit

/// The menu bar glyph: the goose feather of the "Plumes" board. Two states only: still and
/// colorless while nothing is found, teal and slowly swaying on a finding.
enum Feather {
    static let accent = NSColor(srgbRed: 0x30 / 255.0, green: 0xD9 / 255.0, blue: 0xC0 / 255.0, alpha: 1)
    static let size = NSSize(width: 31, height: 20)

    /// The board's 28×18 drawing, scaled to the menu bar. Cuts (the shaft and the notches in the
    /// vanes) are cleared out of the fill, so the feather reads on any menu bar.
    static func image(color: NSColor, template: Bool) -> NSImage {
        let image = NSImage(size: size, flipped: false) { _ in
            let transform = NSAffineTransform()
            transform.scaleX(by: size.width / 28, yBy: size.height / 18)
            transform.translateX(by: 3, yBy: 0)  // the board's translate(3 0); its y flip cancels AppKit's y-up
            transform.concat()

            let vane = NSBezierPath()
            vane.move(to: NSPoint(x: 3.4, y: 9.6))
            vane.curve(to: NSPoint(x: 18.6, y: 6.8), controlPoint1: NSPoint(x: 6, y: 6.4), controlPoint2: NSPoint(x: 11, y: 5.2))
            vane.curve(to: NSPoint(x: 7.4, y: 11.6), controlPoint1: NSPoint(x: 14.6, y: 8.2), controlPoint2: NSPoint(x: 10.8, y: 10.4))
            vane.curve(to: NSPoint(x: 3.4, y: 9.6), controlPoint1: NSPoint(x: 5.8, y: 12.2), controlPoint2: NSPoint(x: 4.4, y: 11.4))
            vane.close()
            color.set()
            vane.fill()
            stroke([NSPoint(x: 3.7, y: 9.9), NSPoint(x: 1.4, y: 10.9)], width: 0.55)  // the quill

            NSGraphicsContext.current?.compositingOperation = .clear
            let shaft = NSBezierPath()
            shaft.move(to: NSPoint(x: 3.9, y: 9.9))
            shaft.curve(to: NSPoint(x: 18.2, y: 6.9), controlPoint1: NSPoint(x: 8, y: 8.6), controlPoint2: NSPoint(x: 12.6, y: 7.4))
            shaft.lineWidth = 0.45
            shaft.lineCapStyle = .round
            shaft.stroke()
            for (a, b) in [((9.4, 6.1), (10.2, 7.2)), ((13.6, 5.8), (14, 6.9)), ((8.6, 11.4), (9.6, 10.1)), ((12.6, 9.8), (13.2, 8.8))] {
                stroke([NSPoint(x: a.0, y: a.1), NSPoint(x: b.0, y: b.1)], width: 0.5)
            }
            return true
        }
        image.isTemplate = template
        image.accessibilityDescription = "oynky"
        return image
    }

    private static func stroke(_ points: [NSPoint], width: CGFloat) {
        let path = NSBezierPath()
        path.move(to: points[0])
        path.line(to: points[1])
        path.lineWidth = width
        path.lineCapStyle = .round
        path.stroke()
    }

    /// The swaying feather, played by Core Animation in the render server: the status item's
    /// image never changes while it moves, so menu bar managers have nothing to re-read.
    /// A pendulum hung above the feather (±13°), the feather itself turning back the other way
    /// (±12°) so it stays nearly level, like a leaf falling. One way takes 6 s.
    static func swayingLayer(in bounds: CGRect, scale: CGFloat) -> CALayer {
        let feather = CALayer()
        feather.bounds = CGRect(origin: .zero, size: size)
        feather.contents = image(color: accent, template: false)
        feather.contentsScale = scale
        feather.add(swing(from: 12, to: -12), forKey: "flutter")

        let pendulum = CALayer()
        pendulum.bounds = feather.bounds
        // The board hangs it 10 units above the top of its 18-unit box.
        pendulum.anchorPoint = CGPoint(x: 0.5, y: 28.0 / 18)
        pendulum.position = CGPoint(x: bounds.midX, y: bounds.midY + size.height * (28.0 / 18 - 0.5))
        feather.position = CGPoint(x: size.width / 2, y: size.height / 2)
        pendulum.addSublayer(feather)
        pendulum.add(swing(from: -13, to: 13), forKey: "fall")
        return pendulum
    }

    private static func swing(from: Double, to: Double) -> CABasicAnimation {
        let swing = CABasicAnimation(keyPath: "transform.rotation.z")
        swing.fromValue = from * .pi / 180
        swing.toValue = to * .pi / 180
        swing.duration = 6
        swing.autoreverses = true
        swing.repeatCount = .infinity
        swing.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        // A slow 6 s sway reads the same at 15 frames a second; at the display's 120 the
        // WindowServer redraws the menu bar non-stop (measured: +1 to 3 % of a core).
        swing.preferredFrameRateRange = CAFrameRateRange(minimum: 8, maximum: 15, preferred: 12)
        return swing
    }
}
