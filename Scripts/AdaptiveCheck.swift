// Appended to the fake Accessibility transport. No real page, profile or key events.
cancelBeforeWrite = false
attrs[window]!["AXChildren"] = [page]
attrs[page]!["AXChildren"] = [email, password, click, userField]
attrs[email]!["AXValue"] = ""
attrs[userField]!["AXValue"] = ""
let suite = "SallyTests." + UUID().uuidString
let prefs = UserDefaults(suiteName: suite)!
defer { prefs.removePersistentDomain(forName: suite) }
prefs.set("test@example.invalid", forKey: ProfileKey.email.preference)
prefs.set("testuser", forKey: ProfileKey.username.preference)
let task = AdaptiveTask(controls: controller, actions: [.form([.email,.username])], defaults: prefs)
let clicks = pressed.count
var steps = 0
let count = try await task.run { _,_ in
    steps += 1
    if steps == 1 { attrs[page]!["AXChildren"] = [userField, click, email] }
}
assert(count == 2 && steps == 2 && pressed.count == clicks)
assert(attrs[email]!["AXValue"] as? String == "test@example.invalid")
assert(attrs[userField]!["AXValue"] as? String == "testuser")
_ = try await task.run { _,_ in fatalError("Replayed a completed action") }
func rejectedTask(_ run: () async throws -> Void) async {
    do { try await run(); fatalError("Task should have stopped") }
    catch { print("Stopped as expected", error.localizedDescription) }
}
attrs[email]!["AXValue"] = "preserve"
await rejectedTask { _ = try await task.run { _,_ in fatalError() } }
attrs[email]!["AXValue"] = ""
attrs[page]!["AXChildren"] = [email, userField, duplicate]
await rejectedTask { _ = try await task.run { _,_ in fatalError() } }
attrs[page]!["AXChildren"] = [email, userField]
let initialURL = attrs[page]!["AXURL"]
await rejectedTask { _ = try await task.run { _,_ in attrs[page]!["AXURL"] = URL(string:"https://wrong.invalid")! } }
attrs[page]!["AXURL"] = initialURL
let interrupted = Task { try await task.run { _,_ in withUnsafeCurrentTask { $0?.cancel() } } }
await rejectedTask { _ = try await interrupted.value }
assert(attrs[email]!["AXValue"] as? String == "")
let toggle = add(["AXRole":"AXCheckBox","AXSubrole":"AXSwitch","AXTitle":"Notifications","AXValue":0])
attrs[page]!["AXChildren"] = [toggle]
let switchTask = AdaptiveTask(controls: controller, actions: [.setControl("notifications",true)])
for _ in 0..<2 { _ = try await switchTask.run { _,_ in } }
assert(pressed.count == clicks + 1 && pressed.last == toggle)
print("Verified adaptive tasks, reorder, no replay, duplicate, page change, cancellation and state-aware switch")
attrs[page]!["AXChildren"] = [nav]
var scrolls = 0
try await controller.findClick("Tap this", validate: { _ in }) { _ in
    scrolls += 1
    attrs[page]!["AXChildren"] = [click]
}
assert(scrolls == 1 && pressed.last == click)
attrs[page]!["AXChildren"] = [click,add(["AXRole":"AXButton","AXTitle":"Tap this"])]
await rejectedTask { try await controller.findClick("Tap this", validate: { _ in }) { _ in fatalError() } }
await rejectedTask { try await controller.findClick("Missing", validate: { _ in }) { _ in scrolls += 1 } }
assert(scrolls == 2 && pressed.count == clicks + 2)
print("Verified scroll progress, duplicate controls, exact single click and stalled page")

// A popup that leaves the page usable must not hide it. One that covers the page must.
do {
    let search = pageNode("AXTextField", 60, "Search the shop", "https://example.invalid/")
    let deals = pageNode("AXLink", 100, "Deals", "https://example.invalid/deals")
    let notice = add(["AXRole":"AXGroup", "AXSubrole":"AXApplicationDialog"])
    let dismiss = pageNode("AXButton", 200, "Dismiss", "https://example.invalid/")
    attrs[page]!["AXChildren"] = [search, deals, notice]
    attrs[notice]!["AXChildren"] = [dismiss]
    defer { hitElement = nil }
    hitElement = deals
    let open = try controller.taskSnapshot(forPlanner: true).targets.map(\.label.name)
    assert(open == ["Search the shop", "Deals", "Dismiss"])
    hitElement = dismiss
    let covered = try controller.taskSnapshot(forPlanner: true).targets.map(\.label.name)
    assert(covered == ["Dismiss"])
    print("Passed popup checks")
}
