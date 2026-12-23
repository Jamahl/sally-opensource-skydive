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

    // Resolve the subject once, independently of the requested window operation.
    static func command(_ text: String) -> DesktopTask? {
        var line = text.lowercased().replacing(#/ please$/#, with: "")
        guard line.contains(#/^(?:make|set|put|take|switch|enter|exit|leave|get|go|full(?:screen)?|move|send|shift|bring|transfer|resize|size|maximi[sz]e|cent(?:er|re)|snap|tile|position)\b/#) else { return nil }
        var browser: String?
        if let subject = line.firstMatch(of: #/\b(?:(?:the|this|that|my) )?(?:(?:current|active|focused) )?(?:window|((?:web )?browser|(?:google )?chrome|safari|(?:microsoft )?edge|brave|firefox|arc)(?: browser)?(?: window)?)\b/#) {
            browser = subject.1.map { String($0).replacing(#/^(?:web|google|microsoft) /#, with: "") }
            line.replaceSubrange(subject.range, with: "it")
        }
        line = line.replacing(#/\b(?:this|that)\b(?! (?:screen|display|monitor)\b)/#, with: "it")
        if line.contains(#/\bfull[ -]?screen\b/#) {
            let mode = line.replacing(#/full[ -]?screen(?: mode)?/#, with: "fullscreen")
            if mode.wholeMatch(of: #/(?:(?:make|set|put|take|switch|go) it (?:to |into |in )?fullscreen|(?:enter |go |go into |switch to )?fullscreen(?: (?:for |on |in )?it)?|it fullscreen)/#) != nil {
                return .fullScreen(true, browser: browser)
            }
            if mode.wholeMatch(of: #/(?:(?:exit|leave) fullscreen(?: (?:for |on |in )?it)?|(?:take|get|bring) (?:it )?out of fullscreen)/#) != nil {
                return .fullScreen(false, browser: browser)
            }
            return nil
        }
        if let move = line.wholeMatch(of: #/(?:move|send|put|shift|bring|transfer|take) it (?:over )?(?:to|onto|on) (?:the |my )?(other|second|external|built[ -]in|macbook|laptop|left|right)(?: hand)? (?:screen|display|monitor)(?:,? (?:and then|and|then) (.+))?/#) {
            let display = Display(rawValue: String(move.1)) ?? (move.1 == "second" ? .other : .laptop)
            let size: Size
            if let tail = move.2 {
                guard let requested = resize(String(tail)) else { return nil }
                size = requested
            } else { size = .keep }
            return .place(Self(display: display, size: size, browser: browser))
        }
        guard let size = resize(line) else { return nil }
        if browser == nil, case .layout(let layout) = size { return .arrange(layout) }
        return .place(Self(size: size, browser: browser))
    }

    private static func resize(_ line: String) -> Size? {
        if line.wholeMatch(of: #/maximi[sz]e it/#) != nil { return .layout(.maximize) }
        if line.wholeMatch(of: #/cent(?:er|re) it/#) != nil { return .layout(.center) }
        if let m = line.wholeMatch(of: #/(?:snap|tile|put|move|position) it (?:to |on )?(?:the )?(left|right|top|bottom|center)(?: half| side)?(?: of (?:the |my )?screen)?/#),
           let layout = Layout(rawValue: String(m.1)) { return .layout(layout) }
        if let m = line.wholeMatch(of: #/make it (?:a (?:bit|little) )?(bigger|larger|smaller)/#) {
            return .scale(m.1 == "smaller" ? 80 : 120)
        }
        if let m = line.wholeMatch(of: #/(?:resize|size|set|make) it (?:to )?(\d{1,3}) *(?:%|percent|per cent)(?: of (?:the |this )?(?:screen|display|monitor))?/#),
           let value = Int(m.1), (1...100).contains(value) { return .percent(value) }
        if let m = line.wholeMatch(of: #/(?:resize|size|set|make) it (?:to )?(\d{2,5}) *(?:x|×|by) *(\d{2,5})(?: points)?/#),
           let width = Int(m.1), let height = Int(m.2), min(width,height) > 0 { return .points(width,height) }
        return nil
    }
}
