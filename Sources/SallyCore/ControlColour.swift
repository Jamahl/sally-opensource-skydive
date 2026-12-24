import Foundation
import CoreGraphics

/// Colour describes an existing control. Never search arbitrary screen pixels for a click point.
public struct ControlColour: Sendable {
    public let colour: String
    public let icon: Bool
    public let side: String?

    public init?(_ name: String) {
        guard let m = name.lowercased().wholeMatch(of: #/(?:the |that |this )?(red|orange|yellow|green|teal|cyan|blue|purple|pink) (icon|button)(?: (?:on |at )?(?:the )?(left|right|top|bottom))?/#) else { return nil }
        colour = String(m.1)
        icon = m.2 == "icon"
        side = m.3.map(String.init)
    }

    // Measure the dominant chromatic ink. A small badge or a photograph with
    // several competing hues shouldn't decide which control gets pressed.
    public func matches(_ image: CGImage) -> Bool {
        let size = 32
        var bytes = [UInt8](repeating: 0, count: size * size * 4)
        let drawn = bytes.withUnsafeMutableBytes { buffer -> Bool in
            guard let space = CGColorSpace(name: CGColorSpace.sRGB),
                  let context = CGContext(data: buffer.baseAddress, width: size, height: size,
                    bitsPerComponent: 8, bytesPerRow: size * 4, space: space,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue) else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: size, height: size))
            return true
        }
        guard drawn else { return false }
        var total = 0, hits = 0, central = 0
        for i in stride(from: 0, to: bytes.count, by: 4) {
            let r = Double(bytes[i]), g = Double(bytes[i+1]), b = Double(bytes[i+2])
            let peak = max(r,g,b), spread = peak - min(r,g,b)
            guard spread >= 42, spread >= peak * 0.30, peak >= 72 else { continue }
            let sector = peak == r ? (g-b)/spread : peak == g ? 2+(b-r)/spread : 4+(r-g)/spread
            let hue = (sector < 0 ? sector + 6 : sector) * 60
            total += 1
            let label: String
            switch hue {
            case 15..<44: label = "orange"
            case 44..<75: label = "yellow"
            case 75..<163: label = "green"
            case 163..<184: label = "teal"
            case 184..<198: label = "cyan"
            case 198..<253: label = "blue"
            case 253..<303: label = "purple"
            case 303..<345: label = "pink"
            default: label = "red"
            }
            if label == colour || (colour == "cyan" && (176..<184).contains(hue)) {
                hits += 1
                if (6..<26).contains(i/4 % size), (6..<26).contains(i/4 / size) { central += 1 }
            }
        }
        return hits >= 32 && central >= 12 && hits * 4 >= total * 3
    }
}
