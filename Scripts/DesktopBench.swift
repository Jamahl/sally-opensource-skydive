// 100 isolated sets of five real filesystem operations. No camera, model, user folders or microphone.
import Foundation
import SallyCore

@main struct DesktopBench {
    static func main() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let dest = root.appendingPathComponent("destination")
        try fm.createDirectory(at: dest, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }
        var durations = [Double]()
        for index in 1...100 {
            let name = "Report \(index)"
            let data = Data(name.utf8)
            try data.write(to: root.appendingPathComponent(name + ".pdf"))
            let cases: [(String, String, FileRequest.Operation)] = [
                ("create a folder called \(name) in Downloads", name, .create),
                ("show \(name).pdf in Downloads", name + ".pdf", .reveal),
                ("copy \(name).pdf from Downloads to Documents", name + ".pdf", .copy),
                ("rename \(name).pdf in Downloads to Reviewed \(index).pdf", "Reviewed \(index).pdf", .rename),
                ("move Reviewed \(index).pdf from Downloads to Documents", "Reviewed \(index).pdf", .move)]
            for (phrase, expected, op) in cases {
                let start = ContinuousClock.now
                guard let actions = Commands.parseSpeech(phrase), actions.count == 1,
                      case .desktop(.file(let request)) = actions[0], request.operation == op,
                      request.folder == .downloads else { throw SallyError("Misrouted " + phrase) }
                let target = try request.perform(in: root, destinationRoot: dest)
                let expectedURL = (op == .move || op == .copy ? dest : root).appendingPathComponent(expected)
                guard target.path == expectedURL.path else { throw SallyError("Wrong path") }
                if op != .create {
                    guard try Data(contentsOf: target) == data else { throw SallyError("Wrong bytes") }
                }
                durations.append((ContinuousClock.now - start) / .milliseconds(1))
            }
        }
        durations.sort()
        print("Verified", durations.count, "operations. Median", durations[250], "p95", durations[475], "ms")
    }
}
