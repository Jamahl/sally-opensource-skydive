import Foundation

public enum Gesture: String, Sendable {
    case hover, doubleClick, rightClick, drag

    public var label: String {
        switch self {
        case .hover: "Hover over"
        case .doubleClick: "Double-click"
        case .rightClick: "Right-click"
        case .drag: "Drag"
        }
    }
}

public enum Layout: String, CaseIterable, Sendable {
    case left, right, top, bottom, center, maximize

    public func frame(in area: CGRect, current: CGRect) -> CGRect {
        switch self {
        case .left: area.divided(atDistance: floor(area.width/2), from: .minXEdge).slice
        case .right: area.divided(atDistance: floor(area.width/2), from: .minXEdge).remainder
        case .top: area.divided(atDistance: floor(area.height/2), from: .minYEdge).slice
        case .bottom: area.divided(atDistance: floor(area.height/2), from: .minYEdge).remainder
        case .center: CGRect(x: area.midX - current.width/2, y: area.midY - current.height/2,
                             width: current.width, height: current.height).integral
        case .maximize: area
        }
    }
}

public enum MusicPlayer: String, Sendable {
    case spotify = "Spotify", music = "Music"
    // The player may be registered before it accepts events. Wait for a state,
    // send at most one explicit command, then verify without toggling playback.
    @MainActor public func control(playing: Bool, running: Bool, launch: () async throws -> Void,
                                   state: () throws -> Bool?, send: () throws -> Void) async throws {
        try Task.checkCancellation()
        if !running {
            guard playing else { return }
            try await launch()
        }
        var sent = false
        let deadline = ContinuousClock.now + .seconds(running ? 2 : 6)
        repeat {
            try Task.checkCancellation()
            if let current = try state() {
                if current == playing { return }
                if !sent {
                    try Task.checkCancellation()
                    try send()
                    sent = true
                }
            }
            try await Task.sleep(for: .milliseconds(running ? 60 : 120))
        } while .now < deadline
        throw SallyError(sent ? "Couldn’t verify playback in " + rawValue + ". Check its queue or device." :
            rawValue + " didn’t report its playback state.")
    }

    public var bundle: String { self == .spotify ? "com.spotify.client" : "com.apple.Music" }
}

public enum DesktopTask: Equatable, Sendable {
    case gesture(Gesture, String, String?)
    case arrange(Layout)
    case place(WindowPlacement)
    case fullScreen(Bool, browser: String?)
    case file(FileRequest)
    case player(MusicPlayer, playing: Bool)
    case browserWindow(String)
    case track(Int)
    case spotifyPlaylist(String)

    public var description: String {
        switch self {
        case .gesture(let kind, let source, let destination):
            kind.label + " " + source + (destination.map { " to " + $0 } ?? "")
        case .arrange(let layout): "Arrange current window · " + layout.rawValue
        case .fullScreen(let enter, let browser): (enter ? "Enter" : "Exit") + " full screen · " + (browser ?? "focused window")
        case .place(let placement): "Position focused window · " + placement.display.rawValue + " display"
        case .file(let task): task.description
        case .player(let app, let playing): (playing ? "Play " : "Pause ") + app.rawValue
        case .spotifyPlaylist(let name): "Open Spotify playlist “" + name + "”"
        case .track(let rank): "Play track " + String(rank) + " in the open Spotify list"
        case .browserWindow(let app): "New " + app + " window on the focused display"
        }
    }

    // Interpret the destination and object separately. Speech engines split
    // "play list" and sometimes insert punctuation just before the app name.
    static func playlistName(_ text: String, inSpotify: Bool = false) -> String? {
        guard text.utf8.count <= 256, text.contains(#/(?i)\bplay[ -]?lists?\b/#),
              let request = text.wholeMatch(of: #/(?i)(?:open(?: up)?|show(?: me)?|go to|bring up|pull up) +(?:(?:the|my) +)?(.+)/#) else { return nil }
        let body = request.1.replacing(#/(?i)(?:,? +for me)?(?:,? +please)?[,.!?]*$/#, with: "")
        let object: String
        if let suffix = body.wholeMatch(of: #/(?i)(.+?)[,.]? +(?:(?:on|in|from) +)?(?:the +)?spot[ -]?if[ -]?[iy](?: app)?/#) {
            object = String(suffix.1)
        } else if let prefix = body.wholeMatch(of: #/(?i)spot[ -]?if[ -]?[iy](?:'s|’s)? +(.+)/#) {
            object = String(prefix.1)
        } else if inSpotify {
            object = String(body)
        } else { return nil }
        guard let title = object.wholeMatch(of: #/(?i)(?:(.+?) +play[ -]?lists?|play[ -]?list +(?:(?:called|named) +)?(.+))/#),
              let name = title.1 ?? title.2, name.count <= 120 else { return nil }
        return String(name)
    }

    static func parse(_ text: String, inSpotify: Bool = false) -> Self? {
        if let name = playlistName(text, inSpotify: inSpotify) { return .spotifyPlaylist(name) }
        if let match = text.wholeMatch(of: #/(?i)(play|pause|resume|unpause)(?: (?:the |my |some )?(?:music|audio|playback|song|track))? (?:on |in |from )?(?:the |my )?(spot[ -]?if[ -]?[iy]|apple[ -]?music)(?: playback| music| app)?(?: for me)?(?: please)?/#) {
            let player: MusicPlayer = match.2.lowercased().hasPrefix("spot") ? .spotify : .music
            return .player(player, playing: match.1.lowercased() != "pause")
        }
        if let match = text.wholeMatch(of: #/(?i)(?:(?:open(?: up)?|create|make|start|launch|give me) )?(?:a |one )?(?:new|another) ((?:google )?chrome|safari|(?:microsoft )?edge|brave|firefox)(?: browser)?(?: window)?(?: here| (?:on|in) (?:this|the current|the focused) (?:screen|monitor|display|window))?(?: please)?/#) {
            return .browserWindow(String(match.1))
        }
        if let command = WindowPlacement.command(text) { return command }
        if let request = FileRequest(text) { return .file(request) }
        return nil
    }
}

public struct FileRequest: Equatable, Sendable {
    public enum Operation: String, Sendable { case reveal, open, create, move, copy, rename }
    public let operation: Operation
    public let folder: UserFolder
    public let name: String
    public let destination: String?
    public var writes: Bool { ![.reveal, .open].contains(operation) }
    public var description: String {
        operation.rawValue.capitalized + (operation == .create ? " folder " : " ") + name +
            " in " + folder.rawValue.capitalized + (destination.map { " to " + $0 } ?? "")
    }

    // Only an immediate child of a standard user directory. No free-form paths.
    static func valid(_ name: String) -> Bool {
        !name.isEmpty && name.utf8.count <= 255 && !name.hasPrefix(".") &&
        !name.contains(#/[/\\:\p{Cc}\p{Cf}]/#) && name == name.trimmingCharacters(in: .whitespaces)
    }

    public init?(_ text: String) {
        guard let m = text.wholeMatch(of: #/(?i)(show|find|reveal|open|create|make|move|copy|rename) (?:me )?(?:a |the )?(?:(?:new )?(folder|file) (?:called |named )?)?(.+?) (?:in|from) (?:my |the )?(downloads|documents|desktop|pictures|music|movies)(?: folder)?(?: to (.+))?/#),
              let root = UserFolder(rawValue: m.4.lowercased()) else { return nil }
        let verb = m.1.lowercased()
        let op = Operation(rawValue: verb) ?? (verb == "make" ? .create : .reveal)
        let source = String(m.3)
        let dest = m.5.map(String.init)
        guard Self.valid(source), !source.contains(#/(?i)\b(then|and|instead)\b/#) else { return nil }
        switch op {
        case .create: guard m.2?.lowercased() == "folder", dest == nil else { return nil }
        case .move, .copy:
            guard let dest, let other = UserFolder(rawValue: dest.lowercased()), other != root else { return nil }
        case .rename:
            guard let dest, Self.valid(dest), dest != source,
                  (source as NSString).pathExtension == (dest as NSString).pathExtension else { return nil }
        case .open, .reveal: guard dest == nil else { return nil }
        }
        operation = op
        folder = root
        name = source
        destination = dest
    }

    public func resolve(in root: URL, now: Date = Date()) throws -> URL {
        let manager = FileManager.default
        if [.open, .reveal].contains(operation),
           let match = name.wholeMatch(of: #/(?i)(?:latest|newest|most recent|last) (pdf|image|file|document|screenshot)(?: (?:from )?(today|yesterday))?/#) {
            let day = match.2.map { Calendar.current.date(byAdding: .day, value: $0.lowercased() == "today" ? 0 : -1, to: now) ?? now }
            let keys: Set<URLResourceKey> = [.isRegularFileKey, .isSymbolicLinkKey, .contentModificationDateKey]
            let files = try manager.contentsOfDirectory(at: root, includingPropertiesForKeys: Array(keys), options: .skipsHiddenFiles)
            var best: (URL, Date)?
            var tied = false
            for file in files {
                try Task.checkCancellation()
                let ext = file.pathExtension.lowercased()
                switch match.1.lowercased() {
                case "pdf": guard ext == "pdf" else { continue }
                case "image": guard ["jpg","jpeg","png","heic","webp"].contains(ext) else { continue }
                case "document": guard ["docx","pdf","txt","pages","rtf"].contains(ext) else { continue }
                case "screenshot": guard file.lastPathComponent.lowercased().hasPrefix("screenshot") else { continue }
                default: break
                }
                guard let values = try? file.resourceValues(forKeys: keys), values.isRegularFile == true,
                      values.isSymbolicLink == false, let date = values.contentModificationDate,
                      day.map({ Calendar.current.isDate(date, inSameDayAs: $0) }) ?? true else { continue }
                if let previous = best, date <= previous.1 {
                    if date == previous.1 { tied = true }
                } else { best = (file, date); tied = false }
            }
            guard let best, !tied else { throw SallyError("No unique recent match. Say the exact filename.") }
            return best.0
        }
        return root.appendingPathComponent(name)
    }

    public func perform(in root: URL, destinationRoot: URL? = nil) throws -> URL {
        let fm = FileManager.default
        let source = try resolve(in: root)
        try Task.checkCancellation()
        if operation == .create {
            try fm.createDirectory(at: source, withIntermediateDirectories: false)
            guard (try source.resourceValues(forKeys: [.isDirectoryKey])).isDirectory == true else {
                throw SallyError("Couldn’t verify the new folder.")
            }
            return source
        }
        let attrs = try source.resourceValues(forKeys: [.isSymbolicLinkKey, .isRegularFileKey, .isAliasFileKey])
        guard attrs.isSymbolicLink == false, attrs.isAliasFile != true, attrs.isRegularFile == true else {
            throw SallyError("Choose a regular file, not an alias or folder.")
        }
        if !writes {
            if operation == .open, !["pdf","txt","rtf","docx","pages","jpg","png","jpeg","heic","webp","mp4","mov","mp3","wav"].contains(source.pathExtension.lowercased()) {
                throw SallyError("Reveal this file in Finder to open it manually.")
            }
            return source
        }
        guard let destination, let base = operation == .rename ? root : destinationRoot else { throw SallyError("Missing destination.") }
        let target = base.appendingPathComponent(operation == .rename ? destination : source.lastPathComponent)
        guard !fm.fileExists(atPath: target.path) else { throw SallyError("That name already exists. Nothing was overwritten.") }
        if operation == .copy { try fm.copyItem(at: source, to: target) }
        else { try fm.moveItem(at: source, to: target) }
        guard fm.fileExists(atPath: target.path), fm.fileExists(atPath: source.path) == (operation == .copy) else {
            throw SallyError("Check Finder. The file change could not be verified.")
        }
        return target
    }
}

extension GoalRequest {
    // Resolve exact names against this observation only. Ambiguity stays with the planner.
    var namedGesture: GoalStep? {
        guard !readOnly, history.isEmpty,
              let match = goal.wholeMatch(of: #/(?i)(?:(?:can|could|would) you )?(?:please )?(hover over|right[ -]click|double[ -]click|drag) (?:on )?(?:the )?(.+?)(?: please)?[.!?]?/#)
        else { return nil }
        func unique(_ name: String) -> GoalControl? {
            let candidates = screen.controls.filter {
                $0.role != "field" && $0.name.caseInsensitiveCompare(name) == .orderedSame
            }
            return candidates.count == 1 ? candidates.first : nil
        }
        let verb = match.1.lowercased()
        if verb == "drag" {
            let parts = String(match.2).components(separatedBy: " to ")
            guard parts.count == 2, let from = unique(parts[0]), let to = unique(parts[1]), from.id != to.id else { return nil }
            return .init(.drag, id: from.id, value: String(to.id))
        }
        guard let item = unique(String(match.2)) else { return nil }
        return .init(verb.hasPrefix("hover") ? .hover : verb.hasPrefix("right") ? .rightClick : .doubleClick, id: item.id)
    }
}
