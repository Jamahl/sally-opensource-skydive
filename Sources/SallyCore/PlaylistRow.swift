import Foundation

/// Read a Spotify table, never the sidebar or the now-playing panel. Row numbers
/// can disappear on hover, so use neighbouring numbered rows as anchors.
public struct PlaylistRow: Equatable, Sendable {
    public let title: String
    public let point: CGPoint
    public typealias Line = (text: String, frame: CGRect)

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
