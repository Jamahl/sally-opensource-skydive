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

    // Bind the subject and destination independently. A browser "screen" is
    // a window, while the final "other screen" describes a physical display.
    private static func subject(_ input: String) -> (line: String, browser: String?) {
        var line = input
        var browser: String?
        if let subject = line.firstMatch(of: #/\b(?:(?:the|this|that|my) )?(?:(?:current|active|focused) )?(?:window|((?:web )?browser|(?:google )?chrome|safari|(?:microsoft )?edge|brave|firefox|arc)(?: browser)?(?: window| screen)?)\b/#) {
            browser = subject.1.map { String($0).replacing(#/^(?:web|google|microsoft) /#, with: "") }
            line.replaceSubrange(subject.range, with: "it")
        }
        if browser == nil {
            line = line.replacing(#/\b(?:this|that)\b(?! (?:screen|display|monitor)\b)/#, with: "it")
        }
        return (line, browser)
    }

    static func transfer(_ text: String, planned: Bool = false) -> Self? {
        guard text.utf8.count <= 320, text.contains(#/(?i)\b(?:screen|display|monitor)\b/#) else { return nil }
        let input = text.lowercased().replacing(#/[.!?]$/#, with: "").replacing(#/ please$/#, with: "")
            .replacing(#/^(?:would you mind |mind |(?:can|could|would) (?:you|we) )?(?:please )?(?:just )?/#, with: "")
            .replacing(#/^moving /#, with: "move ")
            .replacing(#/^putting /#, with: "put ")
            .replacing(#/^sending /#, with: "send ")
        let parts = input.split(separator: #/,? (?:and then|and|then) /#, maxSplits: 1)
        guard let first = parts.first, let reference = DisplayReference(String(first)) else { return nil }
        let (phrase, browser) = subject(reference.subject)
        // DisplayReference removes "on" but leaves directional prepositions.
        let intent = phrase.replacing(#/ (?:to|onto|over to|over onto)$/#, with: "")
        let direct = intent.wholeMatch(of: #/(?:(?:i (?:want|need) you to |i['’]d like you to )?(?:move|send|put|shift|bring|transfer|take|switch|relocate|slide|drag|carry) it(?: over| across)?|(?:make|get|have|let|i want|i need|i['’]d like) it(?: (?:to )?(?:go|move|switch|appear|show up|be|be moved|sent|moved))?(?: over| across)?)/#) != nil
        if !direct {
            // For less familiar wording the model can decide the intent only.
            // Never let it invent the window, destination or additional steps.
            guard planned, phrase.contains(#/\bit\b/#),
                  phrase.contains(#/\b(?:move|send|put|bring|shift|transfer|relocate|go|moved)\b/#),
                  !phrase.contains(#/\b(?:not|never|don['’]t|no|without|instead|type|write|enter|say|dictate|search|click|open|close|screen|monitor|display|window|browser|tab|file|folder|text|selection|link|cursor|mouse|document|button|image|photo|video|how|why)\b/#),
                  phrase.matches(of: #/\bit\b/#).count == 1 else { return nil }
        }
        let size: Size
        if parts.count == 2 {
            let tail = subject(String(parts[1]))
            guard tail.browser == nil || tail.browser == browser, let requested = resize(tail.line) else { return nil }
            size = requested
        } else { size = .keep }
        return Self(display: reference.display, size: size, browser: browser)
    }

    static func command(_ text: String) -> DesktopTask? {
        if let placement = transfer(text) { return .place(placement) }
        let input = text.lowercased().replacing(#/ please$/#, with: "")
        guard input.contains(#/^(?:make|set|put|take|switch|enter|exit|leave|get|go|full(?:screen)?|move|send|shift|bring|transfer|resize|size|maximi[sz]e|cent(?:er|re)|snap|tile|position)\b/#) else { return nil }
        let (line, browser) = subject(input)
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
        if let m = line.wholeMatch(of: #/(?:resize|size|set|make) it (?:to )?(\d{1,3}|[a-z]+(?:[ -][a-z]+)?) *(?:%|percent|per cent)(?: of (?:the |this )?(?:screen|display|monitor))?/#),
           let value = Int(m.1) ?? Commands.spokenNumbers[m.1.replacingOccurrences(of: "-", with: " ")], (1...100).contains(value) { return .percent(value) }
        if let m = line.wholeMatch(of: #/(?:resize|size|set|make) it (?:to )?(\d{2,5}) *(?:x|×|by) *(\d{2,5})(?: points)?/#),
           let width = Int(m.1), let height = Int(m.2), min(width,height) > 0 { return .points(width,height) }
        return nil
    }
}
