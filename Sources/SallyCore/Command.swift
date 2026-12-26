import Foundation

public enum ProfileKey: String, CaseIterable, Sendable {
    case name = "Full name", first = "First name", last = "Last name"
    case email = "Email", username = "Username", phone = "Phone"

    public static func field(_ label: String) -> ProfileKey? {
        switch label.lowercased().filter(\.isLetter) {
        case "name", "fullname": .name
        case "firstname", "givenname": .first
        case "lastname", "surname", "familyname": .last
        case "email", "emailaddress": .email
        case "username", "usernameoremail", "userid": .username
        case "phone", "phonenumber", "mobile", "mobilenumber": .phone
        default: nil
        }
    }

    public var preference: String { "profile." + rawValue }
    public func value(in defaults: UserDefaults = .standard) throws -> String {
        let value = defaults.string(forKey: preference)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !value.isEmpty, value.utf8.count <= 512, value.rangeOfCharacter(from: .controlCharacters) == nil else {
            throw SallyError("Set " + rawValue + " in Sally → My context first.")
        }
        return value
    }
}

public enum LinkOrder: String, Sendable { case main, visible, page }

public enum Action: Equatable, Sendable {
    case fieldReturn, findClick(String), form([ProfileKey]), setControl(String, Bool)
    case telegramDraft(String)
    case launch(String), visit(String), search(String), type(String), fill(String, String)
    case click(String), focus(String), shortcut(String), scroll(String)
    case linkEffect(LinkEffect, Int, LinkOrder, String?)
    case folder(UserFolder), findInPage(String)
    case replaceText(TextReplacement)
    case editAddress(AddressEdit)
    case browserVisit(String, String), newTabVisit(String)
    case volume(VolumeChange), settings(SettingsPane), bluetooth(Bool)
    case webLink(Int, order: LinkOrder = .main)
    case sectionLink(Int, String)
    case chromeTab(String, Int? = nil)
    case input(field: String?, value: String?)
    case cursorInfo, cursorLink
    case dismissNotification(String, id: String? = nil, bannerOnly: Bool = false), readNotification(String), describeDisplay(String)
    /// A button on a dialog or notification of any app, in focus or not. An empty description means the only one.
    case pressPrompt(String, in: String)
    case dismissOverlay(String)
    case personal(ProfileKey, field: String?), playback(playing: Bool)
    case history(forward: Bool), focusWindow(String)
    case copyParagraph(Int), closeTab, closeWindow
    case selectParagraph(Int, page: Bool), selectText(String), menu(String, String)
    case pointer(String), grid(String)
    /// Aimed by “this”, “that” or “here”. Without positions it uses the pointer as it is now.
    case point(Pointing, at: [CGPoint] = [])
    case desktop(DesktopTask)
    case remind(Reminder)
    case stop, confirm, cancel, help
}

public enum Commands {
    public static func describe(_ action: Action) -> String {
        switch action {
        case .desktop(let task): return task.description
        case .remind(let reminder): return "Set a reminder · " + reminder.summary
        case .findClick(let name): return "Find and click " + name
        case .fieldReturn: return "Press Enter in the focused field"
        case .form(let keys): return "Fill " + (keys.isEmpty ? "saved details" : keys.map(\.rawValue).joined(separator: ", "))
        case .setControl(let name, let on): return (on ? "Check " : "Uncheck ") + name
        case .launch(let app): return "Open \(app)"
        case .chromeTab(let name, let number):
            return "Find " + (number.map { "#\($0) " } ?? "") + name + " in open Chrome tabs"
        case .focusWindow("under the cursor"): return "Focus the window under the cursor"
        case .focusWindow(let name): return "Focus the \(name) window"
        case .linkEffect(let effect, let position, let order, let section):
            return effect.rawValue + " · " + order.rawValue + " link " + String(position) + (section.map { " in " + $0 } ?? "")
        case .folder(let folder): return "Open " + folder.rawValue.capitalized + " folder"
        case .findInPage(let text): return "Find “\(text)” on this page"
        case .replaceText: return "Replace text in the focused field"
        case .editAddress(let edit): return "Replace “\(edit.from)” with “\(edit.to)” in address bar" + (edit.submit ? " and load" : "")
        case .browserVisit(let url, let app): return "Visit \(url) in \(app)"
        case .newTabVisit(let url): return "Open \(url) in a new tab"
        case .visit(let url): return "Visit \(url)"
        case .telegramDraft: return "Draft message in Telegram"
        case .type(let text): return "Type “\(text)”"
        case .search(let query): return "Search for “\(query)”"
        case .fill(let field, let value): return "Fill “\(field)” with “\(value)”"
        case .settings(let pane): return "Open \(pane.rawValue) settings"
        case .bluetooth(let on): return on ? "Turn Bluetooth on" : "Turn Bluetooth off · wireless devices may disconnect"
        case .volume(.level(let n)): return "Set volume to \(n)%"
        case .volume(.adjust(let n)): return "Volume \(n > 0 ? "up" : "down") \(abs(n))%"
        case .volume(.muted(let mute)): return mute ? "Mute" : "Unmute"
        case .webLink(let index, let order): return "Open " + order.rawValue + " link " + String(index)
        case .sectionLink(let index, let name): return "Open story \(index) in “\(name)”"
        case .click(let label): return "Click “\(label)”"
        case .focus(let field): return "Focus “\(field)”"
        case .shortcut(let keys): return "Press \(keys.capitalized)"
        case .scroll(let direction): return "Scroll \(direction)"
        case .closeTab: return "Close the active tab"
        case .closeWindow: return "Close the active window"
        case .copyParagraph(let index): return index == -1 ? "Copy bottom paragraph" : "Copy visible paragraph \(index)"
        case .selectParagraph(let index, let page):
            return "Highlight " + (page ? "page " : "") + "paragraph " + (index == -1 ? "at the bottom" : String(index))
        case .selectText(let text): return "Highlight “\(text)”"
        case .menu(let menu, let item): return "\(menu) → \(item)"
        case .personal(let key, let field): return "Enter my " + key.rawValue.lowercased() + (field.map { " in " + $0 } ?? "")
        case .playback(let playing): return playing ? "Play video" : "Pause video"
        case .history(let forward): return forward ? "Go forward" : "Go back"
        case .cursorInfo: return "Identify the control under the cursor"
        case .dismissOverlay(let name): return "Dismiss the " + name
        case .dismissNotification(let query, let id, _):
            if id != nil { return "Dismiss the notification just read" }
            return query.isEmpty ? "Dismiss the visible notification" : "Dismiss the \(query) notification"
        case .readNotification(let query): return query.isEmpty ? "Read the visible notification" : "Read the \(query) notification"
        case .describeDisplay: return "Check the requested display"
        case .input(let field, let value):
            return (value == nil ? "Dictate into " : "Enter text in ") + (field ?? "the input box")
        case .cursorLink: return "Open the link under the cursor"
        case .pointer(let verb): return "\(verb.capitalized) at the pointer"
        case .point(let gesture, _): return gesture.rawValue + " you pointed at"
        case .grid("show"): return "Show grid"
        case .grid("hide"): return "Hide grid"
        case .grid(let command): return "Grid · \(command.capitalized)"
        case .stop: return "Stop listening"
        case .confirm: return "Confirm"
        case .pressPrompt(let button, let name): return "Press \(button.capitalized) on the " + (name.isEmpty ? "visible prompt" : name + " prompt")
        case .cancel: return "Cancel"
        case .help: return "Show commands"
        }
    }

    // Match the entire authority before URL parsing. Foundation also accepts
    // credentials, empty ports and encoded hosts, all ambiguous when spoken.
    private static let site = #/(?i)(?:(https?):\/\/)?((?:[a-z0-9-]+\.)+[a-z]{2,63}|localhost|(?:[0-9]{1,3}\.){3}[0-9]{1,3})(?::([0-9]{1,5}))?(?:[\/?#].*)?/#

    public static func webURL(_ input: String) -> URL? {
        guard let parts = input.wholeMatch(of: site), parts.2.count <= 253 else { return nil }
        let labels = parts.2.split(separator: ".")
        guard labels.allSatisfy({ $0.count <= 63 && !$0.hasPrefix("-") && !$0.hasSuffix("-") }) else { return nil }
        if parts.2.last?.isNumber == true, !labels.allSatisfy({ UInt8($0) != nil }) { return nil }
        if let port = parts.3, !(1...65535).contains(Int(port) ?? 0) { return nil }
        let qualified = parts.1 == nil ? "https://" + input : input
        return URL(string: qualified, encodingInvalidCharacters: false)
    }

    private static let modifiers = ["command", "control", "option", "shift"]
    private static let modifierAliases = ["cmd": "command", "ctrl": "control", "alt": "option"]
    private static let keyAliases = [
        "forward delete": "forwarddelete", "page up": "pageup", "page down": "pagedown",
        "left bracket": "[", "right bracket": "]", "space bar": "space",
        "left arrow": "left", "right arrow": "right", "up arrow": "up", "down arrow": "down",
        "arrow left": "left", "arrow right": "right", "arrow up": "up", "arrow down": "down",
        "enter": "return", "esc": "escape", "backspace": "delete", "spacebar": "space",
        "period": ".", "dot": ".", "comma": ",", "slash": "/", "backslash": "\\",
        "dash": "-", "minus": "-", "equals": "=", "semicolon": ";", "quote": "'",
        "backtick": "`", "leftbracket": "[", "rightbracket": "]"
    ]

    private static let supportedKey = #/[a-z0-9]|f(?:[1-9]|1[0-2])|return|escape|delete|forwarddelete|tab|space|left|right|up|down|home|end|pageup|pagedown|[-=\[\]\\;',.\/`]/#

    public static func normalizeShortcut(_ input: String) -> String? {
        guard input.count <= 80, !input.hasPrefix("+"), !input.contains(where: \.isNewline) else { return nil }
        var words = input.lowercased().split(whereSeparator: { $0.isWhitespace || $0 == "+" }).map(String.init)[...]
        if input.hasSuffix("+") { words.append("plus") }
        var held = Set<String>()
        while let word = words.first {
            let modifier = modifierAliases[word] ?? word
            guard modifiers.contains(modifier) else { break }
            guard held.insert(modifier).inserted else { return nil }
            words = words.dropFirst()
        }
        let name = words.joined(separator: " ")
        var key = keyAliases[name] ?? name
        if key == "plus" {
            held.insert("shift")
            key = "="
        }
        guard key.wholeMatch(of: supportedKey) != nil else { return nil }
        return (modifiers.filter(held.contains) + [key]).joined(separator: " ")
    }
}
