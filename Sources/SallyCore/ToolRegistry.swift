import Foundation

// One list drives Muse's instructions, the reply parser and local dispatch.
// Muse can propose a capability, never executable code or an arbitrary file path.
extension GoalStep.Tool {
    var usage: String {
        switch self {
        case .click: "click N = press a button, link, row, tab or any other control"
        case .fill: "fill N TEXT = put text in a field, replacing what is there. Only for fields"
        case .focus: "focus N = put the cursor in a field"
        case .key: "key KEYS = press keys, such as return, escape, command t for a new browser tab, command n for a new item or window, command c to copy what is selected, command z to undo"
        case .scroll: "scroll up|down|left|right"
        case .menu: "menu MENU > ITEM = only an item listed under Menus"
        case .open: "open APP = open or switch to an application. For a folder use folder instead"
        case .visit: "visit SITE = go to a website address"
        case .search: "search WORDS = search the web"
        case .folder: "folder NAME = downloads, documents, desktop, pictures, movies or music, in Finder"
        case .window: "window NAME = bring an open window to the front"
        case .tab: "tab NAME = switch to an open browser tab"
        case .settings: "settings PANE = open a page of System Settings"
        case .system: "system COMMAND = such as set volume to 40, mute, turn Bluetooth off"
        case .playback: "playback play|pause = music or video"
        case .history: "history back|forward = previous or next page"
        case .article: "article N = open the Nth story or result on a web page, counting from the top"
        case .find: "find WORDS = find words on the current web page"
        case .selectParagraph: "selectParagraph N = highlight the Nth paragraph, without copying"
        case .copyParagraph: "copyParagraph N = copy the Nth paragraph to the clipboard. It needs no highlighting first"
        case .selectText: "selectText WORDS = highlight these exact words"
        case .replaceText: "replaceText replace OLD with NEW = change text in the focused editor"
        case .editAddress: "editAddress replace OLD with NEW in the address bar = without going there"
        case .dismiss: "dismiss banner|popup|dialog = close it without accepting"
        case .hover: "hover N = hold the pointer over a control"
        case .rightClick: "rightClick N = open its context menu"
        case .doubleClick: "doubleClick N = only when they say double-click"
        case .drag: "drag N M = drag control N onto control M"
        case .arrange: "arrange left|right|top|bottom|center|maximize|display = move the front window. display means the other screen the person named"
        case .file: "file = open, copy, move, rename or make a file, exactly as the request says"
        case .remind: "remind TEXT | SAID | WHEN = add to their reminders. Use this even when Reminders is in front. SAID is their words for the time. WHEN is what that means, like in 90 minutes, today 17:30, tomorrow, friday 09:00, every weekday or 2026-01-31 08:00. If they gave no time: remind TEXT"
        case .wait: "wait = the screen is still loading"
        case .look: "look = see a picture of the window, only if the list is not enough"
        case .ask: "ask QUESTION = something needed is missing or unclear"
        case .done: "done ANSWER = finished, or the answer to a question. At most 15 words"
        }
    }
}

extension GoalRequest {
    /// Steps that don't act on a numbered control.
    func nativeMove(_ tool: GoalStep.Tool, value: String) throws -> GoalMove {
        let unusable = SallyError("That is not a usable “\(tool.rawValue)”. Follow the command list, or choose another command.")
        let key = value.lowercased()
        func free(_ action: Action) -> GoalMove { GoalMove(action: action, control: nil) }
        func number() throws -> Int {
            guard let n = Int(value), (1...9999).contains(n) else { throw unusable }
            return n
        }
        if tool != .file, value.isEmpty { throw unusable }
        switch tool {
        case .scroll:
            guard ["up","down","left","right"].contains(key) else { throw unusable }
            return free(.scroll(key))
        case .open:
            guard let parsed = Commands.parse("open " + value), parsed.count == 1 else { throw unusable }
            switch parsed[0] {
            case .launch, .folder, .settings: return free(parsed[0])
            default: throw unusable
            }
        case .visit:
            guard let url = Commands.webURL(value) else { throw unusable }
            return GoalMove(action: .visit(url.absoluteString), control: nil, invented: !names(url))
        case .search:
            let words = value.split { !$0.isLetter && !$0.isNumber }
            guard !words.isEmpty, words.count <= 32, var url = URLComponents(string: "https://www.google.com/search") else { throw unusable }
            url.queryItems = [URLQueryItem(name: "q", value: value)]
            guard let link = url.url?.absoluteString else { throw unusable }
            return GoalMove(action: .visit(link), control: nil, invented: !words.allSatisfy { mentions(String($0)) })
        case .settings:
            guard let parsed = Commands.parse("open " + value + " settings"), parsed.count == 1, case .settings = parsed[0] else { throw unusable }
            return free(parsed[0])
        case .key:
            guard let keys = Commands.normalizeShortcut(value) else { throw unusable }
            // The clipboard can hold anything. Pasting it takes a request to paste.
            let pastes = ["command v", "command option shift v"].contains(keys)
            return GoalMove(action: .shortcut(keys), control: nil, invented: pastes && !mentions("paste"))
        case .system:
            guard let parsed = Commands.parse(value), parsed.count == 1 else { throw unusable }
            switch parsed[0] {
            case .volume, .bluetooth: return free(parsed[0])
            default: throw unusable
            }
        case .menu:
            guard let path = screen.menus?.first(where: { $0.lowercased() == key }) else { throw unusable }
            let parts = path.components(separatedBy: " > ")
            guard parts.count == 2 else { throw unusable }
            return free(.menu(parts[0], parts[1]))
        case .arrange:
            // The person's words decide which screen and which window.
            if let transfer = WindowPlacement.transfer(goal, planned: true) { return free(.desktop(.place(transfer))) }
            guard let layout = Layout(rawValue: key) else { throw unusable }
            return free(.desktop(.arrange(layout)))
        case .file:
            guard let task = FileRequest(goal) else { throw unusable }
            return free(.desktop(.file(task)))
        case .remind:
            let reminder = try Reminder(value)
            guard reminder.title.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).contains(where: { mentions(String($0)) }) else {
                throw SallyError("Use the person's own words for the reminder, or ask.")
            }
            return free(.remind(reminder))
        case .folder:
            guard let folder = UserFolder(rawValue: key) else { throw unusable }
            return free(.folder(folder))
        case .window: return free(.focusWindow(value))
        case .tab: return free(.chromeTab(value))
        case .selectText: return free(.selectText(value))
        case .find: return free(.findInPage(value))
        case .article: return free(.webLink(try number()))
        case .selectParagraph: return free(.selectParagraph(try number(), page: false))
        case .copyParagraph: return free(.copyParagraph(try number()))
        case .playback:
            guard ["play","pause"].contains(key) else { throw unusable }
            return free(.playback(playing: key == "play"))
        case .history:
            guard ["back","forward"].contains(key) else { throw unusable }
            return free(.history(forward: key == "forward"))
        case .dismiss:
            guard ["banner","popup","dialog"].contains(key) else { throw unusable }
            return free(.dismissOverlay(key))
        case .editAddress:
            guard let edit = AddressEdit(value), !edit.submit else { throw unusable }
            return GoalMove(action: .editAddress(edit), control: nil, invented: !goal.localizedCaseInsensitiveContains(edit.to))
        case .replaceText:
            guard let edit = TextReplacement(value) else { throw unusable }
            return GoalMove(action: .replaceText(edit), control: nil, invented: !goal.localizedCaseInsensitiveContains(edit.replacement))
        case .click, .fill, .focus, .hover, .rightClick, .doubleClick, .drag, .wait, .look, .ask, .done: throw unusable
        }
    }
}
