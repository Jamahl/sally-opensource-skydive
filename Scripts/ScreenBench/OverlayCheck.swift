import AppKit
import SallyCore
@testable import Sally

// Run via overlays.sh only. This harness never targets the user's own profile.
let pid = Int32(CommandLine.arguments[1])!
let fixture = CommandLine.arguments[2]
guard let chrome = NSRunningApplication(processIdentifier: pid), chrome.bundleIdentifier == "com.google.Chrome",
      fixture.hasSuffix("/Scripts/ScreenBench/overlays.html") else { exit(2) }
let controls = MacControls(pid: pid)
if !chrome.isActive { _ = chrome.activate() }
for _ in 0..<60 {
    if (try? controls.windowIdentity().document) == fixture { break }
    try await Task.sleep(for: .milliseconds(40))
}
guard let original = try? controls.windowIdentity(), original.document == fixture else { print("Lost fixture"); exit(2) }

func expect(_ status: String) throws {
    for _ in 0..<12 {
        guard try controls.windowIdentity() == original else { throw ControlError("Lost the test tab.") }
        let state = try controls.scan(in: original, planning: true, useCache: false)
        if state.excerpts.contains(status) { return }
        Thread.sleep(forTimeInterval: 0.04)
    }
    let state = try controls.scan(in: original, planning: true, useCache: false)
    throw ControlError("Missing fixture result " + status + " in " + state.excerpts.joined(separator: ", "))
}

func check(_ command: String, result: String, rejection: String? = nil, policy: CookiePolicy = .ask) async throws {
    guard try controls.windowIdentity() == original, let actions = Commands.parseSpeech(command), actions.count == 1,
          case .dismissOverlay(let name) = actions[0] else { throw ControlError("Invalid test action.") }
    let start = ContinuousClock.now
    do {
        try await controls.dismissOverlay(name, policy: policy)
        if rejection != nil { throw ControlError("Ambiguous or unsafe click executed.") }
    } catch let error as ControlError {
        guard let rejection, error.localizedDescription.contains(rejection) else { throw error }
    }
    let elapsed = ContinuousClock.now - start
    try expect(result)
    print(command, "→", rejection ?? result, elapsed.formatted(.units(allowed: [.milliseconds])))
}

do {
    for example in 1...9 {
        guard try controls.windowIdentity() == original else { throw ControlError("Lost the test tab.") }
        let state = try controls.scan(in: original, useCache: false)
        guard let advance = state.targets.first(where: { $0.label.name == "Next example" }) else { exit(2) }
        if example > 1 {
            try controls.pressPageButton(advance.element, label: advance.label, in: original)
        }
        try expect("Example " + String(example))
        switch example {
        case 1: try await check("Can you get rid of that banner?", result: "Donation dismissed")
        case 2: try await check("Dismiss the cookie banner", result: "Cookies dismissed", policy: .accept)
        case 3: try await check("Close that popup", result: "Example 3", rejection: "cookie option")
        case 5: try await check("Close that banner", result: "Appeal collapsed")
        case 6:
            try await check("Close that cookie banner", result: "Example 6", rejection: "cookie option")
            try await check("Close that banner", result: "Example 6", rejection: "cookie option", policy: .accept)
            try await check("Close that cookie banner", result: "Accepted cookies", policy: .preferNecessary)
        case 7: try await check("Close that cookie banner", result: "Restricted cookies", policy: .preferNecessary)
        case 8, 9: try await check("Close that cookie banner", result: "Example " + String(example), rejection: "cookie option", policy: .accept)
        default:
            try await check("Get rid of the banner", result: "Example 4", rejection: "Several banners")
            try await check("Close the bottom banner", result: "Bottom dismissed")
        }
    }
} catch {
    print("Overlay check failed", error.localizedDescription)
    exit(1)
}
