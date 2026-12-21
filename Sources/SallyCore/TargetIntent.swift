import Foundation

public enum LinkEffect: String, Equatable, Sendable {
    case copy = "Copy address of"
    case background = "Open in background tab"
    case newTab = "Open in new tab"
    case context = "Right-click"
    case hover = "Hover over"
}

public enum UserFolder: String, Sendable {
    case downloads, desktop, documents, pictures, music, movies
    public var directory: FileManager.SearchPathDirectory {
        switch self {
        case .desktop: .desktopDirectory
        case .documents: .documentDirectory
        case .downloads: .downloadsDirectory
        case .pictures: .picturesDirectory
        case .music: .musicDirectory
        case .movies: .moviesDirectory
        }
    }
}

extension Commands {
    // A named object isn't necessarily text to select, an app to open or a field to fill.
    static func requiresObjectLookup(_ text: String) -> Bool {
        text.contains(#/(?i)^(?:(?:can|could|would) you )?(?:please )?(?:select (?:the )?(?:rows?|columns?|cells?|files?) .+|select .+ (?:files?|folders?|rows?|columns?|cells?|from (?:the )?.*?(?:drop[ -]?down|picker|menu))|(?:set|change|adjust) (?:the |my )?(?:brightness|display brightness|playback speed|(?:[\w-]+ )?slider|date) (?:to|at) .+|(?:go|switch|move) to (?:desktop|space) (?:\d+|one|two|three|four|five|six|seven|eight|nine|ten))(?: please)?[.?!]?$/#)
    }

    static func specialTarget(_ text: String) -> Action? {
        if let m = text.wholeMatch(of: #/(?i)(?:in finder )?(?:open(?: up)?|go to|show me|take me to) (?:my |the )?(downloads?|documents|desktop|music|movies|pictures)( folder)?(?: in finder)?(?: please)?/#),
           let folder = UserFolder(rawValue: m.1.lowercased() == "download" ? "downloads" : m.1.lowercased()),
           folder != .music || m.2 != nil {
            return .folder(folder)
        }
        if let m = text.wholeMatch(of: #/(?i)(?:search|find on) (?:this|the|current) page for (.+)/#) {
            return .findInPage(String(m.1))
        }
        if let m = text.wholeMatch(of: #/(?i)find (.+?) on (?:this|the|current) page/#) {
            return .findInPage(String(m.1))
        }
        return nil
    }
}
