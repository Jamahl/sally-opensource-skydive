import Foundation

/// Only app names, fixed task categories and tool counts persist. Never action arguments.
public enum ToolMemory {
    public static let enabledKey = "learnToolPreferences"
    private static let key = "verifiedToolCounts.v1"
    private static func bucket(_ goal: String, app: String) -> String? {
        let category: String
        if goal.contains(#/(?i)\b(play|playing|pause|resume|movie|video|music)\b/#) { category = "media" }
        else if goal.contains(#/(?i)\b(copy|paste|cut|select|highlight|clipboard)\b/#) { category = "editing" }
        else if goal.contains(#/(?i)\b(file|folder|downloads|documents|rename)\b/#) { category = "files" }
        else if goal.contains(#/(?i)\b(tab|window|back|forward|switch)\b/#) { category = "navigation" }
        else if goal.contains(#/(?i)\b(find|search|locate)\b/#) { category = "search" }
        else if goal.contains(#/(?i)\b(zoom|view|format|sidebar|toolbar|menu)\b/#) { category = "view" }
        else { return nil }
        return String(app.lowercased().prefix(80)) + "/" + category
    }

    private static func tool(_ action: Action) -> String? {
        switch action {
        case .menu: "menu"
        case .click: "click"
        case .shortcut: "key"
        case .folder: "folder"
        case .playback: "playback"
        case .history: "history"
        case .chromeTab: "tab"
        case .findInPage: "find"
        case .focusWindow: "window"
        case .selectParagraph: "selectParagraph"
        case .selectText: "selectText"
        case .copyParagraph: "copyParagraph"
        case .desktop(.gesture(let gesture, _, _)): gesture.rawValue
        case .desktop(.arrange): "arrange"
        default: nil
        }
    }

    public static func record(_ action: Action, goal: String, app: String, success: Bool = true,
                              defaults: UserDefaults = .standard) {
        guard defaults.object(forKey: enabledKey) as? Bool ?? true,
              let context = bucket(goal, app: app), let tool = tool(action) else { return }
        var store = defaults.dictionary(forKey: key) as? [String: [String: Int]] ?? [:]
        var row = store[context] ?? [:]
        row[tool] = min(12, max(0, (row[tool] ?? 0) + (success ? 1 : -2)))
        if store.count >= 128, store[context] == nil, let first = store.keys.sorted().first { store.removeValue(forKey: first) }
        store[context] = row
        defaults.set(store, forKey: key)
    }

    public static func suggestions(_ goal: String, app: String, defaults: UserDefaults = .standard) -> [String]? {
        guard defaults.object(forKey: enabledKey) as? Bool ?? true,
              let context = bucket(goal, app: app),
              let row = defaults.dictionary(forKey: key)?[context] as? [String: Int] else { return nil }
        let names = row.filter { $0.value > 0 && GoalStep.Tool(rawValue: $0.key) != nil }.sorted { $0.value > $1.value }.prefix(2).map(\.key)
        return names.isEmpty ? nil : names
    }

    public static func learn(_ rows: [Lesson], defaults: UserDefaults = .standard) {
        for row in rows {
            guard let actions = try? row.workflow.actions(), actions.count == 1 else { continue }
            record(actions[0], goal: row.intention, app: row.app, defaults: defaults)
        }
    }

    public static func reset(_ defaults: UserDefaults = .standard) { defaults.removeObject(forKey: key) }
}
