// Exercise the real local planner and AX adapter on a changing, entirely synthetic page.
let planner = Glimmer()
try await planner.verify()
let preview = pageNode("AXButton", 100, "Preview", "https://example.invalid/")
let back = pageNode("AXButton", 110, "Back to form", "https://example.invalid/")
let city = userField
attrs[city] = ["AXRole":"AXTextField","AXTitle":"City","AXValue":""]
attrs[page]!["AXChildren"] = [city, password, preview]
attrs[page]!["AXURL"] = URL(string: "https://example.invalid/practice")!
attrs[window]!["AXTitle"] = "Practice"
attrs[app]!["AXFocusedUIElement"] = note
let request = "Put Perth as my city and show me the preview"
let numbers = ControlNumbers()
func readScene() throws -> ObservedWindow {
    try ObservedWindow(controller.taskSnapshot(forPlanner: true), controls: controller, app: "Google Chrome", numbers: numbers)
}
var current = try readScene()
assert(!current.scene().controls.contains(where: { $0.name == "PIN" }))
let original = current
let originalItem = original.scene().controls.first(where: { $0.name == "Preview" })!
attrs[page]!["AXChildren"] = [city, pageNode("AXButton",100,"Preview","https://example.invalid/")]
// A rebuilt control keeps its number, so Muse isn't told about it again. Acting on the old one still fails.
guard try readScene().scene().controls.first(where: { $0.name == "Preview" })?.id == originalItem.id else { throw SallyError("A rebuilt control changed its number.") }
shouldFail { _ = try original.validate(originalItem, against: readScene()) }
attrs[page]!["AXChildren"] = [city, password, preview]
let previousPresses = pressed.count
// An app like Spotify describes almost nothing, so Muse gets the words read from its pixels.
func readWords(_ lines: [ScreenLayout.Line]) throws -> [GoalControl] {
    try ObservedWindow(controller.taskSnapshot(forPlanner: true), lines: lines, controls: controller, app: "Player", numbers: words)
        .scene().controls.filter { $0.role == "text" }
}
let words = ControlNumbers()
func row(_ text: String, _ y: CGFloat) -> ScreenLayout.Line { (text, CGRect(x: 900, y: y, width: 80, height: 12)) }
let library = [row("Morning mix", 900), row("Playlist", 915), row("3:42", 915), row("Gym", 940), row("Playlist", 955)]
let listed = try readWords(library)
assert(listed.map(\.name) == ["Morning mix", "Playlist", "Gym", "Playlist"])
assert(Set(listed.map(\.id)).count == 4, "Look-alike rows share a number")
let scrolled = try readWords(library.map { row($0.text, $0.frame.minY - 30) })
assert(scrolled.first(where: { $0.name == "Gym" })?.id == listed[2].id, "A row lost its number by scrolling")
assert(!listed.contains { old in scrolled.contains { $0.id == old.id && $0.name != old.name } }, "A number moved to another row")
var conversation = Conversation(screen: current.scene())
try await planner.read(conversation)
conversation.ask(request, screen: current.scene())
let summary = try await GoalLoop.run(GoalRequest(goal: request, screen: current.scene()), conversation: conversation,
    refresh: { try readScene().scene() },
    answer: { throw SallyError("Asked: " + $0) },
    decide: { input in
        let start = ContinuousClock.now
        let step = try await planner.next(input)
        print("Goal", step.line, ContinuousClock.now - start)
        return step
    },
    perform: { move, step, _ in
        guard let item = move.control else { throw SallyError("Expected a control.") }
        let live = try readScene()
        let index = try current.validate(item, against: live)
        switch (step, move.action) {
        case (1,.fill("City","Perth")), (2,.click("Preview")): break
        default: throw SallyError("Wrong action or repeated step.")
        }
        let proof = try live.apply(move, index:index, controls:controller)
        if step == 1 {
            assert(attrs[city]!["AXValue"] as? String == "Perth")
            attrs[page]!["AXChildren"] = [click,city,preview]
        } else {
            assert(pressed.last == preview && pressed.count == previousPresses + 1)
            assert(tryNoChange(move, live))
            let heading = pageNode("AXStaticText", 80, "Form preview", "https://example.invalid/")
            attrs[page]!["AXChildren"] = [heading,back]
        }
        current = try readScene()
        guard let verified = proof ?? current.evidence(after: move, from: live) else { throw SallyError("Unverified action") }
        return .observed(current.scene(), verified)
    })
func tryNoChange(_ move: GoalMove, _ live: ObservedWindow) -> Bool {
    guard let unchanged = try? readScene() else { return false }
    return unchanged.evidence(after: move, from: live) == nil
}
guard summary.actions == 2 else { throw SallyError("Incomplete goal.") }
print("Verified changing IDs, element replacement, no-effect detection, readback and single Preview click", summary)
