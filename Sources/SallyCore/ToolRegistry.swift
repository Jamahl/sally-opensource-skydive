import Foundation

// The same tool list drives the model's JSON schema, instructions and local dispatch.
// A model can propose a capability, never executable code or an arbitrary file path.
extension GoalStep.Tool {
    var instruction: String {
        switch self {
        case .menu: "menu value exact enabled Menu > Item from menus"
        case .arrange: "arrange focused window value left/right/top/bottom/center/maximize"
        case .file: "file value exact user instruction for a standard folder"
        case .hover: "hover over control by id"
        case .rightClick: "rightClick control by id"
        case .doubleClick: "doubleClick control by id"
        case .drag: "drag control id to destination id in value"
        case .click: "click current control by id"
        case .focus: "focus current field by id"
        case .fill: "fill field by id with exact user text, format spoken email"
        case .scroll: "scroll up/down/left/right"
        case .open: "open named application only"
        case .folder: "folder in Finder, value downloads/documents/desktop/pictures/movies/music. Downloaded files means downloads"
        case .window: "window with title or app from goal, bring forward"
        case .chromeTab: "chromeTab switch to existing Chrome tab by name or domain from goal"
        case .visit: "visit user-supplied website"
        case .search: "search web, only words in goal"
        case .settings: "settings pane name"
        case .shortcut: "shortcut such as command t, command n, tab, escape, return"
        case .system: "system volume or Bluetooth command"
        case .playback: "playback video or audio, value play/pause"
        case .history: "history navigate one page, value back/forward"
        case .paragraph: "paragraph highlight, value is number e.g. 2, opening means 1"
        case .copyParagraph: "copyParagraph to clipboard, value is number e.g. 3"
        case .selectText: "selectText exact words from goal"
        case .article: "article open main story, value is rank, leading means 1"
        case .findInPage: "findInPage use browser Find to locate text anywhere on this page even when offscreen, value exact query"
        case .overlay: "overlay dismiss without accepting, value banner/popup/dialog"
        case .editAddress: "editAddress value 'replace X with Y in the address bar' without navigating"
        case .replaceText: "replaceText in focused editor, value 'replace X with Y'"
        case .inspect: "inspect fresh image if text insufficient"
        case .wait: "wait only for loading"
        case .done: "done concise answer supported by evidence"
        case .ask: "ask specific question if blocked"
        }
    }
}

extension GoalRequest {
    // The text to find is not permission to enter it in a page form.
    var pageLookup: Bool {
        goal.contains(#/(?i)\b(find|locate|search|look for)\b/#) &&
        goal.contains(#/(?i)\b(?:in|on|within|across) (?:this|the|current) (?:web ?)?page\b/#) &&
        !goal.contains(#/(?i)\b(and then|then|click|fill|enter|type|submit|write)\b/#)
    }

    // A persistent behaviour is a setting, even when it concerns playback.
    private var automaticBehavior: Bool {
        goal.contains(#/(?i)\b(auto[ -]?play|automatically|by (?:itself|themselves)|every time)\b/#)
    }

    var playbackRequest: Bool {
        !automaticBehavior &&
        goal.contains(#/(?i)\b(playing|play|resume|pause|unpause)\b/#) &&
        !goal.contains(#/(?i)\b(and|then|before|after|click|tap|select|type|write|search|find)\b/#)
    }

    // Prefer domain tools on the first single-task decision. Reopen the
    // catalogue for recovery, follow-ups and goals spanning multiple apps.
    func suggestedTools(image: Bool) -> [GoalStep.Tool] {
        let all = availableTools(image: image)
        guard !readOnly, history.isEmpty, feedback.isEmpty, !image,
              !goal.contains(#/(?i)\b(and|then|after|before|next|also)\b/#) else { return all }
        var preferred = Set<GoalStep.Tool>()
        if goal.contains(#/(?i)\b(downloads?|downloaded|desktop|documents|pictures|folder|directory|finder)\b/#) {
            preferred.formUnion([.folder, .open, .window])
        }
        if goal.contains(#/(?i)\b(playing|play|resume|pause|video|audio|movie|music)\b/#) {
            preferred.formUnion([.playback, .system])
        }
        if goal.contains(#/(?i)\b(back|forward)\b/#) { preferred.formUnion([.history, .window]) }
        if goal.contains(#/(?i)\b(paragraphs?|highlight|select|clipboard)\b/#) {
            preferred.formUnion([.paragraph, .copyParagraph, .selectText])
        }
        if goal.contains(#/(?i)\b(article|story|link|headline)\b/#) { preferred.insert(.article) }
        if goal.contains(#/(?i)\b(locate|find|search)\b/#) {
            preferred.formUnion([.findInPage, .search, .chromeTab])
        }
        if goal.contains(#/(?i)\b(popup|dialog|banner|overlay)\b/#) { preferred.insert(.overlay) }
        let gestures = all.filter { Gesture(rawValue: $0.rawValue) != nil }
        if !gestures.isEmpty { return gestures + [.ask, .inspect] }
        if all.contains(.menu), !preferred.isEmpty || goal.contains(#/(?i)\bmenu\b/#) { preferred.insert(.menu) }
        preferred.formUnion(all.filter { [.file, .arrange].contains($0) })
        guard !preferred.isDisjoint(with: all) else { return all }
        if playbackRequest, preferred.contains(.playback) {
            return all.filter { [.playback, .ask, .inspect].contains($0) }
        }
        preferred.formUnion([.click, .focus, .fill, .ask, .inspect])
        return all.filter(preferred.contains)
    }

    func availableTools(image: Bool) -> [GoalStep.Tool] {
        if !readOnly, !pageLookup, WindowPlacement.transfer(goal, planned: true) != nil {
            return history.isEmpty ? [.arrange, .ask] : [.done, .ask]
        }
        // A display transfer cannot be satisfied by tiling on the current screen.
        let transfer = goal.contains(#/(?i)\b(other|second|another|external|built[ -]in|laptop|macbook|left|right)(?:[ -]hand)? (?:screen|monitor|display)\b/#)
        let browser = !screen.site.isEmpty || screen.app.contains(#/(?i)chrome|safari|firefox|edge|brave|arc|vivaldi|opera/#)
        return GoalStep.Tool.allCases.filter { tool in
            if readOnly && ![.ask, .done, .inspect].contains(tool) { return false }
            if pageLookup && ![.findInPage, .ask, .done, .inspect].contains(tool) { return false }
            switch tool {
            case .menu: return !transfer && screen.menus?.isEmpty == false
            case .arrange: return !transfer && !goal.contains(#/(?i)\bfull[ -]?screen\b/#) && goal.contains(#/(?i)\b(window|tile|snap|maximi[sz]e)\b/#)
            case .file: return FileRequest(goal) != nil
            case .hover: return !screen.controls.isEmpty && goal.contains(#/(?i)\b(hover|point at|point to|mouse over|move the cursor)\b/#)
            case .drag: return screen.controls.count > 1 && goal.contains(#/(?i)\b(drag|drop)\b/#)
            case .rightClick: return !screen.controls.isEmpty && goal.contains(#/(?i)\b(right[ -]?click|context menu|secondary click)\b/#)
            case .doubleClick: return !screen.controls.isEmpty && goal.contains(#/(?i)\bdouble[ -]?click\b/#)
            case .inspect: return !image
            case .focus, .fill: return screen.controls.contains { $0.role == "field" }
            case .playback: return !automaticBehavior
            case .click: return !screen.controls.isEmpty
            case .article, .findInPage, .overlay, .editAddress: return browser
            case .copyParagraph: return goal.contains(#/(?i)\b(copy|clipboard)\b/#)
            case .replaceText: return goal.contains(#/(?i)\b(replace|change|swap|substitute|switch)\b/#)
            default: return true
            }
        }
    }

    func nativeAction(_ tool: GoalStep.Tool, value: String) throws -> Action {
        let invalid = SallyError("Choose an available tool with arguments supplied by the user.")
        guard availableTools(image: false).contains(tool) else { throw invalid }
        var key = value.lowercased()
        if tool == .overlay, let descriptor = goal.firstMatch(of: #/(?i)\b(banner|popup|dialog)\b/#) {
            key = descriptor.1.lowercased()
        }
        guard !key.isEmpty else { throw invalid }
        switch tool {
        case .menu:
            let parts = value.components(separatedBy: " > ")
            guard parts.count == 2, screen.menus?.contains(value) == true else { throw invalid }
            return .menu(parts[0], parts[1])
        case .arrange:
            if let transfer = WindowPlacement.transfer(goal, planned: true) {
                guard key == "transfer" else { throw invalid }
                return .desktop(.place(transfer))
            }
            guard let layout = Layout(rawValue: key) else { throw invalid }
            return .desktop(.arrange(layout))
        case .file:
            guard let task = FileRequest(goal), value == goal else { throw invalid }
            return .desktop(.file(task))
        case .folder:
            guard let folder = UserFolder(rawValue: key),
                  goal.contains(#/(?i)\b(folder|directory|finder|downloads?|downloaded|saved|files?|documents|desktop|pictures|photos|movies|videos|music|songs)\b/#) ||
                  previousAction?.hasSuffix(" folder") == true else { throw invalid }
            return .folder(folder)
        case .window, .chromeTab, .selectText, .findInPage:
            guard goal.localizedCaseInsensitiveContains(value) else { throw invalid }
            switch tool {
            case .window: return .focusWindow(value)
            case .chromeTab: return .chromeTab(value)
            case .selectText: return .selectText(value)
            default: return .findInPage(value)
            }
        case .paragraph, .copyParagraph, .article:
            guard let n = Int(value), (1...9999).contains(n) else { throw invalid }
            if tool == .article {
                guard goal.contains(#/(?i)\b(article|link|story|result|headline|post|item|news)\b/#) else { throw invalid }
                return .webLink(n)
            }
            guard goal.contains(#/(?i)\b(paragraphs?|block|text|passage|intro|opening|selection)\b/#) ||
                    previousAction?.contains("paragraph") == true else { throw invalid }
            if tool == .copyParagraph { return .copyParagraph(n) }
            return .selectParagraph(n, page: false)
        case .playback:
            guard ["play","pause"].contains(key),
                  goal.contains(#/(?i)\b(play|playing|pause|resume|unpause|music|song|video|movie|audio|media|playback|player|episode)\b/#) ||
                  previousAction?.contains("video") == true else { throw invalid }
            return .playback(playing: key == "play")
        case .history:
            guard ["back","forward"].contains(key),
                  goal.contains(#/(?i)\b(back|forward|previous|next|return|earlier|history)\b/#) else { throw invalid }
            return .history(forward: key == "forward")
        case .overlay:
            guard ["banner","popup","dialog"].contains(key),
                  goal.contains(#/(?i)\b(dismiss|hide|close|remove|get rid|out of|clear)\b/#) else { throw invalid }
            return .dismissOverlay(key)
        case .editAddress:
            guard goal.contains(#/(?i)\b(address bar|url|web address)\b/#),
                  let edit = AddressEdit(value), !edit.submit,
                  goal.localizedCaseInsensitiveContains(edit.from), goal.localizedCaseInsensitiveContains(edit.to) else { throw invalid }
            return .editAddress(edit)
        case .replaceText:
            guard let edit = TextReplacement(value), goal.contains(edit.source), goal.contains(edit.replacement),
                  !goal.contains(#/(?i)\b(address bar|url|web address)\b/#) else { throw invalid }
            return .replaceText(edit)
        default: throw invalid
        }
    }
}

// Speculate only on self-contained intents. A screen-dependent or compound
// goal needs the full observer. No screen contents are used for speculation.
extension GoalRequest {
    public static func quickIntent(_ text: String, app: String) -> GoalRequest? {
        guard text.utf8.count <= 256,
              !text.contains(#/(?i)\b(and|then|after|before|also|without|not|never|don.t|except|unless|if|click|type|write|fill|delete|move|rename|send|share|upload|save|copy|paste|search|find|select|this one|that one)\b/#)
        else { return nil }
        let request = GoalRequest(goal: text, screen: GoalScene(app: app, title: "", controls: []))
        guard !request.readOnly, !Commands.requiresObjectLookup(text) else { return nil }
        let choices = request.suggestedTools(image: false)
        guard !choices.contains(.done), choices.contains(where: { [.folder, .playback, .history].contains($0) }) else { return nil }
        return request
    }

    public func quickAction(_ step: GoalStep) -> Action? {
        guard suggestedTools(image: false).contains(step.tool),
              [.folder, .playback, .history].contains(step.tool),
              let action = try? move(for: step).action else { return nil }
        return action
    }
}
