import AppKit

/// One outline for the app tile and the transparent menu bar template.
enum QuoteMark {
    static func draw(in rect: CGRect, color: NSColor, compact: Bool = false) {
        let advance: CGFloat = compact ? 118 : 108
        let path = NSBezierPath()
        for x in [CGFloat.zero, advance] {
            func p(_ dx: CGFloat, _ y: CGFloat) -> CGPoint {
                CGPoint(x: rect.minX + (x + dx) * rect.width / (96 + advance),
                        y: rect.minY + y * rect.height / 156)
            }
            path.move(to: p(0, 46))
            path.curve(to: p(74, 154), controlPoint1: p(0, 94), controlPoint2: p(30, 135))
            path.curve(to: p(89, 132), controlPoint1: p(91, 162), controlPoint2: p(104, 143))
            path.curve(to: p(46, 92), controlPoint1: p(71, 120), controlPoint2: p(56, 109))
            path.curve(to: p(96, 46), controlPoint1: p(74, 93), controlPoint2: p(96, 75))
            path.curve(to: p(48, 0), controlPoint1: p(96, 20), controlPoint2: p(75, 0))
            path.curve(to: p(0, 46), controlPoint1: p(21, 0), controlPoint2: p(0, 19))
            path.close()
        }
        color.setFill()
        path.fill()
    }

    static let menuIcon: NSImage = {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { bounds in
            draw(in: bounds.insetBy(dx: 0, dy: 2.5), color: .black, compact: true)
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "TapTap"
        return image
    }()
}
