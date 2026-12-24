import AppKit
#if canImport(SallyCore)
import SallyCore
#endif

/// Small local vocabulary. A classification never supplies a coordinate or a key.
enum IconGlyph: String, CaseIterable {
    case search, settings, add, more, menu, play, pause, back, forward, bell, favorite, filter

    private static let names: [String: Self] = {
        let aliases: [Self: [String]] = [
            .search: ["search", "magnifier", "magnifying glass"],
            .settings: ["settings", "preferences", "gear", "cog", "cogwheel"],
            .add: ["plus", "add", "plus sign"], .more: ["more", "more options", "three dots", "ellipsis"],
            .menu: ["menu", "hamburger", "hamburger menu", "three lines"],
            .play: ["play", "play triangle"], .pause: ["pause", "pause bars"],
            .back: ["back", "left chevron", "left arrow"], .forward: ["forward", "right chevron", "right arrow"],
            .bell: ["bell", "notifications", "notification bell"], .favorite: ["star", "favorite", "favourite"],
            .filter: ["filter", "filters", "funnel"]
        ]
        return Dictionary(uniqueKeysWithValues: aliases.flatMap { glyph, words in
            Set(words + glyph.symbols).map { ($0, glyph) }
        })
    }()

    static func named(_ phrase: String) -> Self? {
        names[ControlLabel.requestedLabel(phrase).lowercased()]
    }

    var symbols: [String] {
        switch self {
        case .search: ["magnifyingglass"]
        case .settings: ["gearshape", "gearshape.fill", "gear"]
        case .add: ["plus"]
        case .more: ["ellipsis"]
        case .menu: ["line.3.horizontal"]
        case .play: ["play", "play.fill"]
        case .pause: ["pause", "pause.fill"]
        case .back: ["chevron.left", "arrow.left"]
        case .forward: ["chevron.right", "arrow.right"]
        case .bell: ["bell", "bell.fill"]
        case .favorite: ["star", "star.fill"]
        case .filter: ["line.3.horizontal.decrease"]
        }
    }
}

/// Compare the ink inside a verified button with local SF Symbols, independent
/// of light/dark appearance and button size. No image is saved or sent to a model.
struct IconMask {
    private let pixels: [UInt32]
    private let area: Int

    init?(_ image: CGImage) {
        let n = 64
        var gray = [UInt8](repeating: 255, count: n * n)
        let drawn = gray.withUnsafeMutableBytes { bytes -> Bool in
            guard let context = CGContext(data: bytes.baseAddress, width: n, height: n, bitsPerComponent: 8,
                bytesPerRow: n, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: n, height: n))
            return true
        }
        guard drawn else { return nil }
        let background = Int(gray.sorted()[gray.count / 2])
        let contrast = gray.map { abs(Int($0) - background) }
        guard let peak = contrast.max(), peak >= 44 else { return nil }
        let threshold = max(30, peak * 45 / 100)
        let ink = contrast.indices.filter { contrast[$0] >= threshold }
        guard (20...2000).contains(ink.count) else { return nil }
        let xs = ink.map { $0 % n }, ys = ink.map { $0 / n }
        let x = xs.min()!, y = ys.min()!
        let w = xs.max()! - x + 1, h = ys.max()! - y + 1
        let scale = Double(max(w, h)) / 30
        func source(_ i: Int, _ size: Int) -> Int {
            Int(floor((Double(i) - 15.5) * scale + Double(size) / 2))
        }
        var lines = [UInt32](repeating: 0, count: 32)
        for row in 0..<32 {
            let dy = source(row, h)
            guard (0..<h).contains(dy) else { continue }
            for col in 0..<32 {
                let dx = source(col, w)
                if (0..<w).contains(dx), contrast[(y + dy) * n + x + dx] >= threshold {
                    lines[row] |= 1 << col
                }
            }
        }
        pixels = lines
        area = lines.reduce(0) { $0 + $1.nonzeroBitCount }
    }

    private func similarity(_ other: Self) -> Double {
        // Odd-sized strokes can land a pixel either side of the center line.
        var best = 0
        for dy in -1...1 {
            for dx in -1...1 {
                var shared = 0
                for row in 1...30 {
                    shared += (pixels[row] & (other.pixels[row + dy] << dx)).nonzeroBitCount
                }
                best = max(best, shared)
            }
        }
        return Double(2 * best) / Double(max(1, area + other.area))
    }

    private static let templates: [(IconGlyph?, IconMask)] = {
        // Negative examples prevent similar shapes such as × and a plus or
        // a stop square and pause bars from winning by default.
        let reject = ["xmark", "minus", "square.fill", "circle", "circle.fill", "checkmark",
                      "trash", "trash.fill", "heart", "heart.fill", "arrow.up", "arrow.down", "paperplane"]
        let names = IconGlyph.allCases.flatMap { glyph in glyph.symbols.map { (Optional(glyph), $0) } }
        return (names + reject.map { (nil, $0) }).flatMap { glyph, symbol in
            [NSFont.Weight.regular, .bold].compactMap { weight -> (IconGlyph?, IconMask)? in
                let config = NSImage.SymbolConfiguration(pointSize: 36, weight: weight)
                    .applying(.init(paletteColors: [.black]))
                guard let icon = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
                    .withSymbolConfiguration(config) else { return nil }
                let canvas = NSImage(size: NSSize(width: 72, height: 72))
                canvas.lockFocus()
                NSColor.white.setFill()
                NSRect(origin: .zero, size: canvas.size).fill()
                icon.draw(at: NSPoint(x: (72 - icon.size.width) / 2, y: (72 - icon.size.height) / 2),
                          from: .zero, operation: .sourceOver, fraction: 1)
                canvas.unlockFocus()
                guard let image = canvas.cgImage(forProposedRect: nil, context: nil, hints: nil),
                      let mask = Self(image) else { return nil }
                return (glyph, mask)
            }
        }
    }()

    func classify() -> IconGlyph? {
        let scores = Self.templates.map { ($0.0, similarity($0.1)) }
        guard let best = scores.max(by: { $0.1 < $1.1 }), let glyph = best.0, best.1 >= 0.80,
              !scores.contains(where: { $0.0 != glyph && $0.1 >= best.1 - 0.09 }) else { return nil }
        return glyph
    }
}

struct IconLookup: LocalizedError, @unchecked Sendable {
    let glyph: IconGlyph?
    let colour: ControlColour?
    let candidates: [(label: ControlLabel, element: AXUIElement)]
    let request: ClickRequest
    let state: ControlSnapshot
    let indices: [Int]
    var errorDescription: String? { "Enable Screen Recording in Sally Setup to identify unnamed icons." }

    init?(_ request: ClickRequest, state: ControlSnapshot) {
        let glyph = IconGlyph.named(request.name)
        let colour = ControlColour(request.name)
        guard state.complete, glyph != nil || colour != nil, request.beside == nil,
              state.panels.isEmpty || (state.panels.count == 1 && state.panels.values.first == 1) else { return nil }
        let region = request.region ?? state.panels.keys.first
        guard state.panels.isEmpty || region == state.panels.keys.first else { return nil }
        func inScope(_ label: ControlLabel) -> Bool {
            if region == .page { return label.onPage && label.region?.transient != true }
            return region == nil || label.region == region
        }
        var candidates = state.icons
        if let colour {
            candidates += state.targets.filter { label, _ in
                guard label.role == "button" || (colour.icon && label.role == "link"),
                      let box = label.frame, box.width >= 12, box.height >= 12, box.height <= 110 else { return false }
                return colour.icon ? (0.55...1.8).contains(box.width / box.height) : box.width <= 480
            }
        } else if !ControlLabel.matchingIndices(request.name, among: state.targets.map(\.label).filter(inScope), fieldOnly: false).isEmpty {
            return nil
        }
        let indices = candidates.indices.filter { inScope(candidates[$0].label) }
        guard (1...(colour == nil ? 32 : 128)).contains(indices.count) else { return nil }
        self.candidates = candidates
        self.request = request
        self.colour = colour
        self.glyph = glyph
        self.indices = indices
        self.state = state
    }

    func match(_ image: CGImage, frame: CGRect) throws -> Int {
        let scale = CGFloat(image.width) / frame.width
        let matches = try indices.filter { index in
            try Task.checkCancellation()
            guard let box = candidates[index].label.frame, frame.contains(box) else { return false }
            let rect = box.insetBy(dx: box.width * 0.125, dy: box.height * 0.125)
                .offsetBy(dx: -frame.minX, dy: -frame.minY).applying(CGAffineTransform(scaleX: scale, y: scale))
            guard let crop = image.cropping(to: rect.integral) else { return false }
            if let colour { return colour.matches(crop) }
            return IconMask(crop)?.classify() == glyph
        }
        if let colour {
            guard !matches.isEmpty else { throw ControlError("I couldn’t verify a \(request.name). Try its label or the grid.") }
            if matches.count > 1, let side = colour.side {
                let vertical = side == "top" || side == "bottom"
                func position(_ i: Int) -> CGFloat {
                    let box = candidates[i].label.frame!
                    return (vertical ? box.midY : box.midX) * (side == "top" || side == "left" ? 1 : -1)
                }
                let sorted = matches.sorted { position($0) < position($1) }
                if position(sorted[1]) - position(sorted[0]) > 12 { return sorted[0] }
            }
            guard matches.count == 1 else { throw ControlError("Several controls match. Say left, right, top or bottom, or name the panel.") }
        }
        guard let match = matches.first else { throw ControlError("I couldn’t verify that symbol. Point at it and say “click here”.") }
        guard matches.count == 1 else { throw ControlError("Several icons match. Name the toolbar or panel.") }
        return match
    }
}
