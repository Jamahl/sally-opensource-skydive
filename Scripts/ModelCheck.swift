import Foundation

@main struct ModelCheck {
    static func main() async {
        do { try await check() } catch { print(error.localizedDescription); exit(1) }
    }

    static func check() async throws {
        let glimmer = Glimmer()
        try await glimmer.warm()
        let cases = ["Can you put Alex in the first name box", "Use Sam Rivera and sam at example dot org as the contact details", "I need a fresh browser tab", "Would you mind putting Perth as my city?"]
        let expected: [[Action]] = [
            [.fill("First name", "Alex")],
            [.fill("First name", "Sam"), .fill("Last name", "Rivera"), .fill("Email", "sam@example.org")],
            [.shortcut("command t")],
            [.fill("City", "Perth")]
        ]
        var passed = 0
        for (request, expectedActions) in zip(cases, expected) {
            let start = ContinuousClock.now
            do {
                let plan = try await glimmer.plan(request, app: "Chrome", controls: ["field First name", "field Last name", "field City", "field Email", "button Preview"], image: nil)
                print(request, plan, ContinuousClock.now - start)
                if plan.actions == expectedActions { passed += 1 }
            } catch { print(error.localizedDescription) }
        }
        print("Matched \(passed) of \(cases.count) expected plans.")
        if let path = CommandLine.arguments.dropFirst().first {
            let image = try Data(contentsOf: URL(fileURLWithPath: path))
            let result = try await glimmer.plan("Look at this image and describe it briefly", app: "Preview", controls: [], image: image)
            print("Visual test", result)
            guard !result.answer.isEmpty, result.actions.isEmpty else { exit(1) }
        }
        if passed != cases.count { exit(1) }
    }
}
