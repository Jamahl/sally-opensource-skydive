import AppKit
#if canImport(SallyCore)
import SallyCore
#endif

/// Only requested end states enter this loop. Page content cannot add actions.
struct AdaptiveTask {
    let controls: MacControls
    let actions: [Action]
    var defaults = UserDefaults.standard

    private enum Goal {
        case profile(ProfileKey, String)
        case fill(String, String)
        case toggle(String, Bool)

        var name: String {
            switch self {
            case .profile(let key, _): key.rawValue
            case .fill(let name, _), .toggle(let name, _): name
            }
        }

        func matches(in labels: [ControlLabel]) -> [Int] {
            if case .fill = self {
                guard let index = try? ControlLabel.index(of: name, among: labels, fieldOnly: true) else { return [] }
                return [index]
            }
            return labels.indices.filter { index in
                let label = labels[index]
                if case .profile(let key, _) = self {
                    return label.role == "field" && ProfileKey.field(label.name) == key
                }
                return ["switch","checkbox"].contains(label.role) && label.name.caseInsensitiveCompare(name) == .orderedSame
            }
        }

        func satisfied(_ value: AnyObject?) throws -> Bool {
            switch self {
            case .toggle(_, let on):
                guard let number = value as? NSNumber, [0,1].contains(number.intValue) else {
                    throw SallyError("Can’t verify the state of " + name + ".")
                }
                return number.boolValue == on
            case .profile(_, let text), .fill(_, let text):
                guard let current = value as? String else { throw SallyError("Can’t read " + name + ".") }
                if current == text { return true }
                if case .profile = self, !current.isEmpty { throw SallyError(name + " already has a different value.") }
                return false
            }
        }

        var text: String? {
            switch self {
            case .profile(_, let value), .fill(_, let value): value
            case .toggle: nil
            }
        }
    }

    private func goals(in state: ControlSnapshot) throws -> [Goal] {
        var result = [Goal]()
        for action in actions {
            switch action {
            case .form(let requested):
                let fields = Set(state.targets.compactMap { $0.label.role == "field" ? ProfileKey.field($0.label.name) : nil })
                var keys = requested.isEmpty ? ProfileKey.allCases.filter { fields.contains($0) } : requested
                if !fields.contains(.name), fields.contains(.first), fields.contains(.last), let i = keys.firstIndex(of: .name) {
                    keys.replaceSubrange(i...i, with: [.first, .last])
                }
                for key in keys {
                    if requested.isEmpty && defaults.string(forKey: key.preference)?.isEmpty != false { continue }
                    result.append(.profile(key, try key.value(in: defaults)))
                }
            case .fill(let name, let text): result.append(.fill(name, text))
            case .setControl(let name, let on): result.append(.toggle(name, on))
            default: throw SallyError("Unsupported task step.")
            }
        }
        guard !result.isEmpty else { throw SallyError("No matching saved details. Check My context and the visible fields.") }
        guard result.count <= 12 else { throw SallyError("Try fewer fields.") }
        return result
    }

    /// Read, choose one unsatisfied goal, mutate once and re-observe. Never replay a write.
    func run(progress: @MainActor (Int, String) -> Void) async throws -> Int {
        let deadline = ContinuousClock.now + .seconds(12)
        let initial = try controls.taskSnapshot()
        let goals = try goals(in: initial)
        var state = initial
        var attempted = Set<Int>()
        var retries = 0
        while true {
            try Task.checkCancellation()
            guard ContinuousClock.now < deadline else { throw SallyError("Task timed out. Check the current values.") }
            guard initial.window == state.window, initial.page == state.page, initial.pageURL == state.pageURL else {
                throw SallyError("The page changed. Stopped before the next step.")
            }
            let labels = state.targets.map(\.label)
            var seen = Set<AXUIElement>()
            var next: (goal: Int, index: Int, value: AnyObject?)?
            var missing: String?
            for (id, goal) in goals.enumerated() {
                let matches = goal.matches(in: labels)
                guard let index = matches.first else { missing = goal.name; continue }
                let (label, element) = state.targets[index]
                guard matches.count == 1, seen.insert(element).inserted else {
                    throw SallyError("More than one match for " + goal.name + ". Choose a specific field.")
                }
                let value = try controls.taskValue(element, label: label)
                if try goal.satisfied(value) { continue }
                if attempted.contains(id) { missing = goal.name; continue }
                if next == nil { next = (id, index, value) }
            }
            if let missing {
                guard retries < 2 else { throw SallyError("Couldn’t verify " + missing + ". Check the page.") }
                retries += 1
                try await Task.sleep(for: .milliseconds(60 * retries))
            } else if let next {
                let goal = goals[next.goal]
                await progress(attempted.count + 1, goal.name)
                try Task.checkCancellation()
                guard ContinuousClock.now < deadline else { throw SallyError("Task timed out.") }
                attempted.insert(next.goal)
                try controls.applyTask(state, index: next.index, text: goal.text, expectedValue: next.value)
            } else {
                _ = try controls.windowIdentity()
                try Task.checkCancellation()
                return goals.count
            }
            state = try controls.taskSnapshot()
        }
    }
}

extension MacControls {
    /// Only scroll again after observed progress. Never repeat the final press.
    func findClick(_ name: String, validate: (ControlLabel) throws -> Void, scroll: @MainActor (Int) throws -> Void) async throws {
        let deadline = ContinuousClock.now + .seconds(10)
        let initial = try taskSnapshot()
        var state = initial
        var previous: [ControlLabel]?
        var passes = 0
        var stalled = 0
        while ContinuousClock.now < deadline {
            try Task.checkCancellation()
            guard initial.window == state.window, initial.page == state.page, initial.pageURL == state.pageURL else { throw SallyError("The page changed.") }
            let labels = state.targets.map(\.label)
            let matches = labels.indices.filter {
                ["link","button","menu","tab"].contains(labels[$0].role) &&
                labels[$0].name.caseInsensitiveCompare(name) == .orderedSame
            }
            if let i = matches.first {
                guard matches.count == 1 else { throw SallyError("Several matches. Point to the one you want.") }
                try validate(labels[i])
                try pressTaskControl(state, index: i)
                return
            }
            guard stalled < 2, state.page != nil else { break }
            if labels == previous {
                stalled += 1
                try await Task.sleep(for: .milliseconds(65))
            } else {
                guard passes < 8 else { break }
                passes += 1
                stalled = 0
                previous = labels
                _ = try windowIdentity()
                try await scroll(passes)
                try await Task.sleep(for: .milliseconds(45))
            }
            state = try taskSnapshot()
        }
        throw SallyError("Couldn’t locate " + name + ". Stopped scrolling.")
    }
}
