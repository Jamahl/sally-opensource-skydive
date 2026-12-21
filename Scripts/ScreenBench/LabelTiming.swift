// Compile after ScreenRegion.swift, MacControls.swift and AppCommand.swift with -O. No UI interaction.
let samples = (0..<400).map { i in
    ControlLabel(name: "Other result \(i) about a story", role: i.isMultiple(of: 5) ? "button" : "link",
                 onPage: true, frame: nil)
} + [ControlLabel(name: "Show more AI Overview", role: "button", onPage: true, frame: nil),
     ControlLabel(name: "View Leaderboards", role: "link", onPage: true, frame: nil)]
for (command, expected) in [("Show more AI Overview", 400), ("Show more", 400), ("Leaderboards", 401),
                            ("Missing control", nil)] {
    var times = [Double]()
    for _ in 0..<21 {
        let start = DispatchTime.now().uptimeNanoseconds
        let result = try? ControlLabel.index(of: command, among: samples, fieldOnly: false)
        let stop = DispatchTime.now().uptimeNanoseconds
        precondition(result == expected)
        times.append(Double(stop - start) / 1e6)
    }
    times.sort()
    print(command, String(format: "median %.2f ms, p95 %.2f ms", times[10], times[19]))
}
