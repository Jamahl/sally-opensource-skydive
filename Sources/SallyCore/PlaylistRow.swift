import Foundation

/// Resolve library titles and numbered tracks in their own Spotify regions.
public struct PlaylistRow: Equatable, Sendable {
    public let title: String
    public let point: CGPoint
    public typealias Line = (text: String, frame: CGRect)

    /// Library filter chips and episodes can have the same title as a playlist.
    /// Require a playlist subtitle directly below the name in the library column.
    public static func library(_ name: String, in lines: [Line], window: CGRect) throws -> Self {
        func key(_ text: String) -> String {
            text.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }).joined(separator: " ")
        }
        guard let header = lines.first(where: { key($0.text) == "your library" && $0.frame.minX < window.minX + window.width * 0.25 }) else {
            throw SallyError("Expand Your Library in Spotify so I can see the playlist names.")
        }
        // Normalize a spoken number suffix only after literal title matching.
        func numbered(_ text: String) -> String {
            let words = text.split(separator: " ")
            for count in [2, 1] where words.count > count {
                if let n = Commands.spokenNumbers[words.suffix(count).joined(separator: " ")] {
                    return words.dropLast(count).joined(separator: " ") + " " + String(n)
                }
            }
            return text
        }
        let wanted = key(name)
        // Rank only verified playlist rows. A near match must never outrank
        // a literal title or break a tie between two plausible candidates.
        func rank(_ label: String) -> Int? {
            if label == wanted { return 0 }
            let a = wanted.replacing(" ", with: "")
            let b = label.replacing(" ", with: "")
            if a == b || numbered(wanted) == numbered(label) { return 1 }
            if a == b + "s" || b == a + "s" { return 2 }
            return SpokenApp.near(a, b) ? 3 : nil
        }
        var best = Int.max
        var matches = [Line]()
        for title in lines {
            let h = title.frame.height
            let x = title.frame.minX - header.frame.minX
            guard h > 0, x > h, x < 7*h, title.frame.minY > header.frame.maxY,
                  window.contains(title.frame), !wanted.isEmpty, let score = rank(key(title.text)),
                  score <= best else { continue }
            guard lines.contains(where: { sub in
                let dy = sub.frame.midY - title.frame.midY
                return dy > 0.7*h && dy < 2.1*h && abs(sub.frame.minX - title.frame.minX) < h &&
                    key(sub.text).split(separator: " ").first == "playlist"
            }) else { continue }
            if score < best { matches.removeAll(); best = score }
            matches.append(title)
        }
        guard let row = matches.first else { throw SallyError("Scroll to “" + name + "” in Spotify’s Your Library and try again.") }
        guard matches.count == 1 else { throw SallyError("Multiple Spotify playlists match “" + name + "”.") }
        return Self(title: row.text, point: CGPoint(x: row.frame.midX, y: row.frame.midY))
    }

    public static func locate(_ rank: Int, in lines: [Line], window: CGRect) -> Self? {
        let headers = lines.filter { $0.text.lowercased() == "title" }
        guard headers.count == 1, let header = headers.first else { return nil }
        let y = header.frame.midY
        let h = max(10, header.frame.height)
        let headings = lines.filter { abs($0.frame.midY - y) < h }
        guard let album = headings.first(where: { $0.text.lowercased() == "album" }),
              album.frame.minX - header.frame.maxX > 6*h else { return nil }
        let marker = headings.first { $0.text == "#" && $0.frame.midX < header.frame.minX }
        let table = lines.filter { $0.frame.midY > y+h && $0.frame.midY < window.maxY - 3*h }
        let times = table.filter {
            $0.frame.minX > album.frame.maxX && $0.text.wholeMatch(of: #/\d{1,3}:\d\d/#) != nil
        }
        let rows = times.filter { time in
            table.contains { abs($0.frame.minX - album.frame.minX) < h && abs($0.frame.midY - time.frame.midY) < h }
        }.sorted { $0.frame.midY < $1.frame.midY }
        guard let first = rows.first else { return nil }
        let spacing = rows.count > 1 ? rows[1].frame.midY - first.frame.midY : first.frame.midY - y
        guard spacing > 2*h, spacing < 8*h else { return nil }
        let indexX = marker?.frame.midX ?? header.frame.minX - spacing/2
        var starts = Set<Int>()
        for (index,row) in rows.enumerated() {
            guard abs(row.frame.midY - first.frame.midY - CGFloat(index)*spacing) < spacing*0.3 else { return nil }
            for line in table where abs(line.frame.midX - indexX) < spacing*0.28 &&
                abs(line.frame.midY - row.frame.midY) < spacing*0.3 {
                if let number = Int(line.text) { starts.insert(number-index) }
            }
        }
        // When OCR misses every small number, require a playlist masthead
        // above the column labels and the first complete row directly below.
        if starts.isEmpty, marker != nil, abs(first.frame.midY-y-spacing) < spacing*0.25,
           lines.contains(where: { $0.frame.midY < y && $0.frame.minX >= indexX-spacing &&
               $0.frame.minX < album.frame.minX && $0.text.lowercased().hasSuffix("playlist") }) {
            starts.insert(1)
        }
        guard starts.count == 1, let start = starts.first, start > 0,
              rows.indices.contains(rank-start) else { return nil }
        let rowY = rows[rank-start].frame.midY
        let titles = table.filter {
            $0.frame.minX > indexX+spacing*0.65 && $0.frame.minX < album.frame.minX-h &&
                $0.frame.midY < rowY+spacing*0.08 && $0.frame.midY > rowY-spacing*0.45
        }
        guard titles.count == 1, let title = titles.first else { return nil }
        // Double-click empty row space, never an artist, album or playlist-level Play.
        let point = CGPoint(x: album.frame.minX - spacing*0.35, y: rowY)
        guard window.contains(point), !table.contains(where: { $0.frame.insetBy(dx: -3, dy: -3).contains(point) }) else { return nil }
        return Self(title: title.text, point: point)
    }
}
