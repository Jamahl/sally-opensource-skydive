// Compare precomputed control selection only. No system calls or live dispatch.
import Foundation
struct Scene: Decodable {
    struct Item: Decodable { let area, name: String; let row: Int }
    let id, group, phrase, expected: String
    let options: [String: Item]
}
struct Prediction: Encodable {
    let id, group, expected, choice: String
    let ms: Double
}
let cases = try JSONDecoder().decode([Scene].self, from: Data(contentsOf: URL(fileURLWithPath: "work/liquid/cases.json")))
for scene in cases where ["region", "overlay", "ordinary", "stop"].contains(scene.group) {
    let keys = scene.options.keys.sorted()
    let labels = keys.map { key -> ControlLabel in
        let item = scene.options[key]!
        let frame = CGRect(x: 155, y: 56 + 124 * item.row, width: 205, height: 50)
        let onPage = !["toolbar", "sheet", "dropdown"].contains(item.area)
        var label = ControlLabel(name: item.name, role: item.area == "dropdown" ? "menu" : "button",
                                 web: onPage ? WebContext(navigation: ["header","navigation"].contains(item.area)) : nil,
                                 onPage: onPage, frame: frame)
        #if !BASELINE
        label.region = item.area == "sheet" ? .dialog : ScreenRegion(rawValue: item.area)
        #endif
        return label
    }
    let name = String(scene.phrase.dropFirst("Click ".count))
    #if !BASELINE
    let panels = Dictionary(uniqueKeysWithValues: Set(labels.compactMap(\.region).filter(\.transient)).map { ($0, 1) })
    #endif
    func predict() -> String {
        #if BASELINE
        let index = try? ControlLabel.index(of: name, among: labels, fieldOnly: false)
        #else
        let index = try? ClickRequest(name).select(labels, panels: panels)
        #endif
        return index.map { keys[$0] } ?? "none"
    }
    let choice = predict()
    let start = ProcessInfo.processInfo.systemUptime
    for _ in 0..<100 { precondition(predict() == choice) }
    let elapsed = (ProcessInfo.processInfo.systemUptime - start) * 10
    let result = Prediction(id: scene.id, group: scene.group, expected: scene.expected, choice: choice, ms: elapsed)
    print(String(decoding: try JSONEncoder().encode(result), as: UTF8.self))
}
