import Foundation

public struct SallyError: LocalizedError, Sendable {
    public let message: String
    public var errorDescription: String? { message }
    public init(_ message: String) { self.message = message }
}

public struct Plan: Equatable, Sendable {
    public let actions: [Action]
    public let answer: String

    init(description: String) throws {
        answer = String(description.trimmingCharacters(in: .whitespacesAndNewlines).prefix(480))
        guard !answer.isEmpty else { throw SallyError("No image description was returned.") }
        actions = []
    }

    public init(modelJSON: String) throws {
        struct Reply: Decodable {
            let actions: [String]
            let answer: String?
        }
        let invalid = SallyError("Glimmer couldn’t produce a safe command. Try a shorter request.")
        guard let reply = try? JSONDecoder().decode(Reply.self, from: Data(modelJSON.utf8)),
              reply.actions.count <= 8 else { throw invalid }
        // Glimmer sometimes encodes a visual answer as a two-item tuple.
        // Consume the entire tuple as data. Never parse the description as a command.
        if reply.answer == nil, reply.actions.count == 2, reply.actions[0] == "answer",
           !reply.actions[1].trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            actions = []
            answer = String(reply.actions[1].prefix(480))
            return
        }
        answer = String((reply.answer ?? "").prefix(480))
        actions = try reply.actions.map { line in
            guard let parsed = Commands.parse(line), parsed.count == 1, let action = parsed.first,
                  line.count < 1024, !line.unicodeScalars.contains(where: { $0.properties.isBidiControl })
            else { throw invalid }
            // The model cannot confirm itself, control the session or click arbitrary pixels.
            switch action {
            case .telegramDraft, .newTabVisit, .desktop, .replaceText, .folder, .linkEffect, .findInPage, .editAddress, .chromeTab, .focusWindow, .search, .sectionLink, .dismissNotification, .dismissOverlay, .readNotification, .describeDisplay: throw invalid
            case .findClick, .form, .setControl, .fieldReturn, .personal, .stop, .cancel, .pressPrompt, .help, .confirm, .cursorInfo, .closeWindow, .copyParagraph, .selectParagraph, .selectText, .menu, .input, .cursorLink, .pointer, .point, .grid: throw invalid
            default: return action
            }
        }
        guard !actions.isEmpty || !answer.isEmpty else {
            throw SallyError("I couldn’t match that. Try a field label or say “show grid”.")
        }
    }
}

public enum ActionPolicy {
    public static let preference = "disabledReviewRules"
    public static let groups = [
        "Bluetooth", "Close window", "App menus", "Grid drag", "Terminal and automation apps",
        "Return key", "Command W", "Command Q", "Other restricted shortcuts",
        "Mixed command sequences", "Model-generated actions", "File changes"
    ]
    public static let clickWords = singleWords + clickPhrases
    private static let singleWords = "send submit post publish pay buy order purchase checkout book confirm delete remove erase trash share invite transfer allow install accept unsubscribe clear reset sign agree discard empty join approve place save merge deploy replace overwrite block revoke uninstall wipe logout signout deactivate terminate withdraw donate".split(separator: " ").map(String.init)
    /// Ordinary words alone, consequential together.
    private static let clickPhrases = ["log out", "log off", "sign off", "shut down", "check out", "restart", "force push", "report spam", "report abuse", "close account",
        "cancel subscription", "cancel membership", "cancel plan", "cancel order", "cancel booking",
        "cancel reservation", "cancel flight", "cancel appointment"]

    public static func needsReview(_ actions: [Action], planned: Bool, request: String = "",
                                   app: String? = nil, defaults: UserDefaults = .standard) -> Bool {
        let disabled = Set(defaults.stringArray(forKey: preference) ?? [])
        return !rules(actions, planned: planned, request: request, app: app).subtracting(disabled).isEmpty
    }

    /// Pass the app in front so text and Return get a review before they reach a shell.
    public static func rules(_ actions: [Action], planned: Bool, request: String = "", app: String? = nil) -> Set<String> {
        let shell: Set<String> = entersTerminal(actions, app: app) ? ["Terminal and automation apps"] : []
        return shell.union(actionRules(actions, planned: planned, request: request))
    }

    /// True when a step would put text into, or press Return in, a terminal or automation app.
    public static func entersTerminal(_ actions: [Action], app: String?) -> Bool {
        var front = app
        for action in actions {
            switch action {
            case .focusWindow("under the cursor"), .focusWindow("left"), .focusWindow("right"): break
            case .launch(let name), .focusWindow(let name): front = name
            case .visit, .newTabVisit, .browserVisit, .chromeTab, .folder, .settings, .bluetooth: front = nil
            // Open dictation shows a draft and waits for “done” before typing.
            case .type, .input(_, .some), .fill, .form, .personal, .search, .replaceText, .fieldReturn,
                 .shortcut("return"), .shortcut("command v"), .shortcut("command option shift v"):
                if let front, restrictedApp(front) { return true }
            default: break
            }
        }
        return false
    }

    private static func actionRules(_ actions: [Action], planned: Bool, request: String) -> Set<String> {
        if !planned, actions.count == 2, case .launch(let name) = actions[0],
           !restrictedApp(name), case .type = actions[1] { return [] }
        if actions.allSatisfy({ action in
            switch action {
            case .desktop(.fullScreen), .desktop(.player), .desktop(.track), .desktop(.spotifyPlaylist), .desktop(.browserWindow): return !planned
            case .desktop(.gesture(.hover, let name, _)):
                return request.localizedCaseInsensitiveContains(name)
            case .playback(let playing):
                if !planned || Commands.parseSpeech(request)?.contains(action) == true { return true }
                guard GoalRequest.quickIntent(request, app: "")?.playbackRequest == true else { return false }
                let play = request.contains(#/(?i)\b(play|playing|resume|unpause)\b/#)
                let pause = request.contains(#/(?i)\bpause\b/#)
                return play != pause && playing == play
            case .search, .history:
                return !planned || Commands.parseSpeech(request)?.contains(action) == true
            case .focusWindow(let name): return !planned && !restrictedApp(name)
            case .folder(let folder):
                return !planned || request.lowercased().contains(folder.rawValue) ||
                    (folder == .downloads && request.contains(#/(?i)\b(download|downloaded)\b/#))
            case .telegramDraft, .linkEffect, .findInPage, .editAddress, .chromeTab, .sectionLink, .dismissNotification, .dismissOverlay, .readNotification, .describeDisplay: return !planned
            case .closeTab:
                return !planned || Commands.parseSpeech(request)?.contains(.closeTab) == true
            case .visit, .newTabVisit, .browserVisit, .scroll, .settings, .webLink, .volume: return true
            case .launch(let name): return !restrictedApp(name)
            case .shortcut(let keys): return ["command t","command n","command l","command [","command ]","command r","control tab","control shift tab","command =","command -"].contains(keys)
            default: return false
            }
        }) { return [] }
        var rules = Set<String>()
        if planned {
            if actions.count == 1, case .click(let label) = actions.first,
               !label.isEmpty, request.localizedCaseInsensitiveContains(label) {
                return individualRules(.click(label))
            }
            rules.insert("Model-generated actions")
        }
        for action in actions {
            rules.formUnion(individualRules(action))
            guard actions.count > 1 else { continue }
            switch action {
            case .folder, .linkEffect, .findInPage, .dismissNotification, .dismissOverlay, .findClick, .fieldReturn, .form, .setControl, .personal, .playback, .history, .visit, .newTabVisit, .browserVisit, .search, .launch, .settings, .scroll, .volume,
                 .webLink, .sectionLink, .click, .focusWindow, .focus, .fill, .input(_, .some), .copyParagraph, .selectParagraph, .selectText, .closeTab,
                 .shortcut("tab"), .shortcut("shift tab"), .shortcut("command t"), .shortcut("command a"),
                 .shortcut("command x"), .shortcut("command c"), .shortcut("command v"),
                 .shortcut("command b"), .shortcut("command i"), .shortcut("command u"): break
            default: rules.insert("Mixed command sequences")
            }
        }
        return rules
    }

    static func restrictedApp(_ name: String) -> Bool {
        name.range(of: #"(?i)terminal|i ?term\b|iterm|(?<!desktop\.)console|script ?(?:editor|debugger)|automator|shell|warp|ghostt?y|(?:^|\.)kitty\b|alacritty|wez ?term|\bhyper\b|\btabby\b|termius|\brio\b"#, options: .regularExpression) != nil
    }

    private static func individualRules(_ action: Action) -> Set<String> {
        switch action {
        case .desktop(.file(let task)): return task.writes ? ["File changes"] : []
        case .desktop(.gesture(.drag, _, _)): return ["Grid drag"]
        case .desktop(.gesture(_, let label, _)): return individualRules(.click(label))
        case .bluetooth: return ["Bluetooth"]
        case .menu: return ["App menus"]
        case .closeWindow: return ["Close window"]
        case .click(let label), .findClick(let label), .setControl(let label, _), .pressPrompt(let label, _):
            let words = Set(label.lowercased().split { !$0.isLetter && !$0.isNumber && $0 != "_" }.map(String.init))
            let phrase = " " + label.lowercased().split { !$0.isLetter && !$0.isNumber && $0 != "_" }.joined(separator: " ") + " "
            return words.intersection(singleWords).union(clickPhrases.filter {
                switch $0 {
                // “Check out our blog” and “Restart video” are harmless.
                case "check out", "restart":
                    return phrase == " \($0) " || phrase.contains(try! Regex("^ \($0) (?:now|and|as|with|securely|mac|computer|device|system) "))
                // “Cancel my free subscription”, but not “Cancel download of flight.pdf”.
                case let name where name.hasPrefix("cancel "):
                    return phrase.contains(try! Regex(" cancel (?:(?!of )[^ ]+ ){0,2}\(name.dropFirst(7)) "))
                default: return phrase.contains(" " + $0 + " ")
                }
            })
        case .shortcut(let keys):
            let immediate = ["tab","shift tab","control tab","control shift tab","command t","command shift t",
                             "command n","command l","command [","command ]","command r","command =","command -",
                             "command a","command c","command x","command v","command option shift v","command z",
                             "command b","command i","command u","command g","command shift g","command p",
                             "command left","command right","command up","command down","command m","command h",
                             "command control f","command tab","command shift s","command space","command shift z","escape","space","left","right",
                             "up","down","pageup","pagedown","home","end","delete","command f","command s"]
            if immediate.contains(keys) { return [] }
            switch keys {
            case "return": return ["Return key"]
            case "command w": return ["Command W"]
            case "command q": return ["Command Q"]
            default: return ["Other restricted shortcuts"]
            }
        case .point(.drag, _): return ["Grid drag"]
        case .grid(let action): return action.hasPrefix("drag ") ? ["Grid drag"] : []
        case .launch(let name), .focusWindow(let name): return restrictedApp(name) ? ["Terminal and automation apps"] : []
        default: return []
        }
    }
}
