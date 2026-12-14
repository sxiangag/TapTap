import AppKit

@main
enum Icon {
    static func main() throws {
        let output = URL(fileURLWithPath: ".build/TapTap.iconset")
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        for side in [16, 32, 128, 256, 512] {
            for scale in [1, 2] {
                let px = side * scale
                let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px,
                    bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                    colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
                NSGraphicsContext.saveGraphicsState()
                let ctx = NSGraphicsContext(bitmapImageRep: rep)!
                NSGraphicsContext.current = ctx
                ctx.cgContext.scaleBy(x: CGFloat(px) / 1024, y: CGFloat(px) / 1024)
                drawTile(small: px <= 32)
                NSGraphicsContext.restoreGraphicsState()
                let file = "icon_\(side)x\(side)" + (scale == 2 ? "@2x" : "") + ".png"
                try rep.representation(using: .png, properties: [:])!.write(to: output.appendingPathComponent(file))
            }
        }
    }

    private static func drawTile(small: Bool) {
        let bounds = CGRect(x: 100, y: 100, width: 824, height: 824)
        let tile = NSBezierPath(roundedRect: bounds, xRadius: 192, yRadius: 192)
        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.22)
        shadow.shadowBlurRadius = 32
        shadow.shadowOffset = NSSize(width: 0, height: -18)
        shadow.set()
        NSColor(srgbRed: 0, green: 0.22, blue: 0.27, alpha: 1).setFill()
        tile.fill()
        NSGraphicsContext.restoreGraphicsState()

        let gradient = NSGradient(colors: [
            NSColor(srgbRed: 0, green: 0.93, blue: 0.80, alpha: 1),
            NSColor(srgbRed: 0, green: 0.57, blue: 0.53, alpha: 1),
            NSColor(srgbRed: 0, green: 0.21, blue: 0.28, alpha: 1)
        ])!
        gradient.draw(in: tile, angle: -58)
        if !small {
            let rim = NSBezierPath(roundedRect: bounds.insetBy(dx: 6, dy: 6), xRadius: 186, yRadius: 186)
            rim.lineWidth = 5
            NSColor.white.withAlphaComponent(0.23).setStroke()
            rim.stroke()
        }
        let width: CGFloat = small ? 554 : 488
        let height: CGFloat = small ? 404 : 372
        QuoteMark.draw(in: CGRect(x: 512 - width / 2, y: 514 - height / 2, width: width, height: height),
                       color: .white, compact: small)
    }
}
