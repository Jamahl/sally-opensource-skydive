import AppKit

for points in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let px = points * scale
        let canvas = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px,
                                      bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                      colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: canvas)
        let factor = CGFloat(px) / 1024
        NSGraphicsContext.current!.cgContext.scaleBy(x: factor, y: factor)
        let square = NSBezierPath(roundedRect: NSRect(x: 80, y: 80, width: 864, height: 864), xRadius: 205, yRadius: 205)
        let colors = [NSColor(srgbRed: 0.46, green: 0.34, blue: 1, alpha: 1),
                      NSColor(srgbRed: 0.21, green: 0.16, blue: 0.7, alpha: 1)]
        NSGradient(colors: colors)!.draw(in: square, angle: -60)
        NSColor.white.setStroke()
        for (i, height) in [110, 320, 508, 276, 110].enumerated() {
            let line = NSBezierPath()
            line.lineCapStyle = .round
            line.lineWidth = 78
            let x = 252 + i * 130
            line.move(to: CGPoint(x: x, y: 512 - height / 2))
            line.line(to: CGPoint(x: x, y: 512 + height / 2))
            line.stroke()
        }
        NSGraphicsContext.restoreGraphicsState()
        let path = "work/Sally.iconset/icon_\(points)x\(points)\(scale == 1 ? "" : "@2x").png"
        try canvas.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
    }
}
