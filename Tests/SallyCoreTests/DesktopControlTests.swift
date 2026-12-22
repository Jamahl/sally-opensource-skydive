import Foundation
import Testing
@testable import SallyCore

struct DesktopControlTests {
    @Test func copySelectionWithoutInference() {
        #expect(Commands.parseSpeech("copy this selection") == [.shortcut("command c")])
    }

    @Test func windowGeometry() throws {
        let area = CGRect(x: -1440, y: 26, width: 1440, height: 875)
        let left = Layout.left.frame(in: area, current: .zero)
        let right = Layout.right.frame(in: area, current: .zero)
        #expect(left.union(right) == area)
        #expect(left.maxX == right.minX)
        #expect(Layout.bottom.frame(in: area, current: .zero).maxY == area.maxY)
        #expect(Commands.parseSpeech("Snap this window to the left half") == [.desktop(.arrange(.left))])
        #expect(Commands.parseSpeech("Center this window") == [.desktop(.arrange(.center))])
        #expect(Commands.parseSpeech("type center this window") == [.type("center this window")])
    }

    @Test func fileSafety() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: root) }
        for name in ["../escape", "/tmp/a", ".hidden", "a/b", "a:b", "a\\b", "a\u{202E}b"] {
            #expect(FileRequest("open " + name + " in Downloads") == nil)
        }
        #expect(FileRequest("rename bill.pdf in downloads to bill.app") == nil)
        let source = root.appendingPathComponent("sample.pdf")
        try Data("sample".utf8).write(to: source)
        let link = root.appendingPathComponent("alias.pdf")
        try fm.createSymbolicLink(at: link, withDestinationURL: source)
        let alias = try #require(FileRequest("open alias.pdf in Downloads"))
        #expect(throws: (any Error).self) { try alias.perform(in: root) }
        let latest = try #require(FileRequest("open the latest PDF in Downloads"))
        let resolved = try latest.perform(in: root)
        #expect(resolved.standardizedFileURL.path == source.standardizedFileURL.path)
        #expect(resolved.lastPathComponent == "sample.pdf")
        let occupied = root.appendingPathComponent("existing.pdf")
        try Data("original".utf8).write(to: occupied)
        let rename = try #require(FileRequest("rename sample.pdf in downloads to existing.pdf"))
        #expect(throws: (any Error).self) { try rename.perform(in: root) }
        #expect(try Data(contentsOf: occupied) == Data("original".utf8))
        #expect(ActionPolicy.rules([.desktop(.file(rename))], planned: false).contains("File changes"))
        #expect(Commands.parseSpeech("type rename sample.pdf in downloads to existing.pdf") == [.type("rename sample.pdf in downloads to existing.pdf")])
    }

    @Test func bindToVisibleControls() throws {
        var scene = GoalScene(app: "Preview", title: "", controls: [
            .init(id: 7, role: "button", name: "Card"), .init(id: 2, role: "button", name: "Tray")])
        let request = GoalRequest(goal: "drag Card to Tray", screen: scene)
        #expect(try request.move(for: .init(.drag, id: 7, value: "2")).action == .desktop(.gesture(.drag, "Card", "Tray")))
        #expect(throws: SallyError.self) { try request.move(for: .init(.drag, id: 7, value: "777")) }
        #expect(throws: SallyError.self) { try request.move(for: .init(.doubleClick, id: 2)) }
        scene.menus = ["View > Zoom In"]
        let view = GoalRequest(goal: "make the view larger", screen: scene)
        #expect(try view.move(for: .init(.menu, value: "View > Zoom In")).action == .menu("View", "Zoom In"))
        #expect(throws: SallyError.self) { try view.move(for: .init(.menu, value: "File > Delete")) }
    }

    @Test func preferences() throws {
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        var row = Lesson(seconds: 1, app: "Reader", heard: "Zoom this view")
        row.commands = "click Zoom"
        ToolMemory.learn([row], defaults: defaults)
        #expect(ToolMemory.suggestions("zoom", app: "Reader", defaults: defaults) == ["click"])
        #expect(ToolMemory.suggestions("zoom", app: "Notes", defaults: defaults) == nil)
        ToolMemory.record(.click("Zoom"), goal: "zoom", app: "Reader", success: false, defaults: defaults)
        #expect(ToolMemory.suggestions("zoom", app: "Reader", defaults: defaults) == nil)
        ToolMemory.reset(defaults)
    }
}
