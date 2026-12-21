// Compare the direct route, preserving punctuation and case in typed text.
import Foundation
import SallyCore

func route(_ phrase: String) -> [Action]? {
    Commands.parseSpeech(phrase)?.map {
        switch $0 {
        case .launch(let name): return .launch(name.lowercased())
        case .click(let label): return .click(label.lowercased())
        default: return $0
        }
    }
}

let controls = CommandLine.arguments.dropFirst().first == "--controls"
for file in CommandLine.arguments.dropFirst(controls ? 2 : 1) {
    let rows = try String(contentsOfFile: file, encoding: .utf8).split(separator: "\n")
    var hits = 0, falseTriggers = 0, negatives = 0
    for row in rows {
        let cells = row.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
        guard let reference = route(cells[1]) else {
            guard controls else { fatalError("Missing reference for " + cells[1]) }
            negatives += 1
            if route(cells[2]) != nil {
                falseTriggers += 1
                print("Spurious command", cells[0], cells[2])
            }
            continue
        }
        if reference == route(cells[2]) { hits += 1 }
        else { print("Mismatch", cells[0], cells[2]) }
    }
    if controls { print(file, "spurious commands", falseTriggers, "/", negatives) }
    print(file, "direct routes", hits, "/", rows.count - negatives)
}
