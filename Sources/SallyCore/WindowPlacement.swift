import Foundation

public struct WindowPlacement: Equatable, Sendable {
    public enum Display: String, Sendable {
        case current, other, external, laptop, left, right
    }
    public enum Size: Equatable, Sendable {
        case keep, layout(Layout), percent(Int), points(Int, Int), scale(Int)
    }
    public let display: Display
    public let size: Size
    public let browser: String?

    public init(display: Display = .current, size: Size, browser: String? = nil) {
        self.display = display
        self.size = size
        self.browser = browser
    }

    public func frame(in area: CGRect, current: CGRect) -> CGRect {
        var extent = current.size
        switch size {
        case .keep: break
        case .layout(let layout) where layout != .center:
            return layout.frame(in: area, current: current)
        case .layout: break
        case .points(let width, let height): extent = CGSize(width: width, height: height)
        case .percent(let value):
            extent = CGSize(width: area.width * CGFloat(value)/100, height: area.height * CGFloat(value)/100)
        case .scale(let value):
            extent = CGSize(width: extent.width * CGFloat(value)/100, height: extent.height * CGFloat(value)/100)
        }
        let width = min(area.width, extent.width.rounded())
        let height = min(area.height, extent.height.rounded())
        let relative = display == .current && size != .layout(.center)
        let x = ((relative ? current.midX : area.midX) - width/2).rounded()
        let y = ((relative ? current.midY : area.midY) - height/2).rounded()
        return CGRect(x: min(max(x, area.minX), area.maxX - width),
                      y: min(max(y, area.minY), area.maxY - height), width: width, height: height)
    }

    static func parse(_ text: String) -> Self? {
        let line = text.lowercased().replacing(#/ please$/#, with: "")
        if let move = line.wholeMatch(of: #/(?:move|send|put|shift|bring|transfer|take) (?:this|that|it|(?:(?:the|this|that|my) )?(?:(?:current|active|focused) )?(?:window|((?:web )?browser|(?:google )?chrome|safari|(?:microsoft )?edge|brave|firefox|arc)(?: browser)?(?: window)?)) (?:over )?(?:to|onto|on) (?:the |my )?(other|second|external|built[ -]in|macbook|laptop|left|right)(?: hand)? (?:screen|display|monitor)(?:,? (?:and then|and|then) (.+))?/#) {
            let display = Display(rawValue: String(move.2)) ?? (move.2 == "second" ? .other : .laptop)
            let browser = move.1.map { String($0).replacing(#/^(?:web|google|microsoft) /#, with: "") }
            let size: Size
            if let tail = move.3 {
                guard let requested = resize(String(tail)) else { return nil }
                size = requested
            } else { size = .keep }
            return Self(display: display, size: size, browser: browser)
        }
        guard let size = resize(line) else { return nil }
        return Self(size: size)
    }

    private static func resize(_ text: String) -> Size? {
        let line = text.replacing(#/\b(?:(?:the|this|my|current|active) )?window\b/#, with: "it")
        if line.wholeMatch(of: #/maximi[sz]e it/#) != nil { return .layout(.maximize) }
        if line.wholeMatch(of: #/cent(?:er|re) it/#) != nil { return .layout(.center) }
        if let m = line.wholeMatch(of: #/(?:snap|tile|put|move) it (?:to|on) (?:the )?(left|right|top|bottom)(?: half| side)?/#),
           let layout = Layout(rawValue: String(m.1)) { return .layout(layout) }
        if let m = line.wholeMatch(of: #/make (?:it|this) (?:a (?:bit|little) )?(bigger|larger|smaller)/#) {
            return .scale(m.1 == "smaller" ? 80 : 120)
        }
        if let m = line.wholeMatch(of: #/(?:resize|size|set|make) (?:it|this) (?:to )?(\d{1,3}) *(?:%|percent|per cent)(?: of (?:the |this )?(?:screen|display|monitor))?/#),
           let value = Int(m.1), (1...100).contains(value) { return .percent(value) }
        if let m = line.wholeMatch(of: #/(?:resize|size|set|make) (?:it|this) (?:to )?(\d{2,5}) *(?:x|×|by) *(\d{2,5})(?: points)?/#),
           let width = Int(m.1), let height = Int(m.2), min(width,height) > 0 { return .points(width,height) }
        return nil
    }
}
