// Same synthetic panels as rows.py. Only the simulated button positions
// and the requested caption are available, never the correct choice.
import Foundation
import SallyCore

struct Panel: Decodable {
    let image: Data
    let label: String
    let order: String
}

let frame = CGRect(x: 0, y: 0, width: 384, height: 216)
while let line = readLine() {
    let panel = try JSONDecoder().decode(Panel.self, from: Data(line.utf8))
    var output = [String]()
    for accurate in [false, true] {
        let start = ProcessInfo.processInfo.systemUptime
        let lines = try ScreenLayout.recognizedLines(image: panel.image, frame: frame, accurate: accurate)
        let ids = Set(lines.compactMap { item -> Character? in
            guard item.frame.midX < 245, item.text.caseInsensitiveCompare(panel.label) == .orderedSame else { return nil }
            let row = Int(item.frame.midY / 72)
            guard (0..<3).contains(row) else { return nil }
            return Array(panel.order)[row]
        })
        output.append(ids.count == 1 ? String(ids.first!) : ids.isEmpty ? "none" : "ambiguous")
        output.append(String((ProcessInfo.processInfo.systemUptime - start) * 1000))
    }
    print(output.joined(separator: " "))
}
