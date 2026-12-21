import AppKit

@main struct VisualCheck {
    @MainActor static func main() async {
        do { try await run() } catch { print(error); exit(1) }
    }
    @MainActor static func run() async throws {
        let titles = ["Home", "Leaderboard", "The Newsroom", "Sponsor",
                      "Local robotics team wins the national finals",
                      "New electric trains start running this week"]
        let page = NSImage(size: NSSize(width: 1000, height: 560))
        page.lockFocus()
        NSColor.white.setFill()
        NSRect(x: 0, y: 0, width: 1000, height: 560).fill()
        for (index, origin) in [NSPoint(x: 40, y: 510), NSPoint(x: 155, y: 510),
                                NSPoint(x: 850, y: 375), NSPoint(x: 40, y: 410),
                                NSPoint(x: 40, y: 330), NSPoint(x: 40, y: 180)].enumerated() {
            let font = index >= 4 ? NSFont.boldSystemFont(ofSize: 29) : NSFont.systemFont(ofSize: 19)
            (titles[index] as NSString).draw(at: origin, withAttributes: [.font: font, .foregroundColor: NSColor.systemBlue])
        }
        page.unlockFocus()
        let image = NSBitmapImageRep(data: page.tiffRepresentation!)!.representation(using: .png, properties: [:])!
        let frame = NSRect(x: 0, y: 0, width: 1000, height: 560)
        let bounds = [14.5, 14, 17.5, 14.5, 22.5, 27.5].map { CGRect(x: 40, y: 0, width: 560, height: $0) }
        precondition(ScreenLayout.headline(1, titles: titles, lines: bounds, frame: frame) == 4)
        precondition(ScreenLayout.headline(2, titles: titles, lines: bounds, frame: frame) == 5)
        let lines = try ScreenLayout.textLines(image: image, frame: frame)
        let visible = try ScreenLayout.recognizedLines(image: image, frame: frame)
        guard visible.contains(where: { $0.text.lowercased() == "leaderboard" && $0.frame.minY < 80 }) else {
            print("Missing visible navigation label", visible); exit(1)
        }
        print("OCR lines", lines.count)
        guard lines.count == titles.count else { exit(1) }
        for position in [1, 2] {
            guard let index = ScreenLayout.headline(position, titles: titles, lines: lines, frame: frame),
                  index == position + 3 else { print(lines); exit(1) }
            print("Main link", position, titles[index])
        }
        guard ScreenLayout.headline(3, titles: titles, lines: lines, frame: frame) == nil else { exit(1) }
        guard CommandLine.arguments.contains("--model") else { return }
        let labels = zip(titles, lines).map { ScreenLayout.describe($0.0, line: $0.1, frame: frame) }
        let client = Glimmer()
        try await client.verify()
        for position in [1, 2] {
            let start = ContinuousClock.now
            let choice = try await client.selectControl(request: "Open main link \(position)", labels: labels)
            print("Main link", position, titles[choice], ContinuousClock.now - start)
            guard choice == position + 3 else { exit(1) }
        }
    }
}
