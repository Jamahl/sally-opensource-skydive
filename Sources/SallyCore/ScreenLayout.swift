import Foundation
import Vision

public enum ScreenLayout {
    public typealias Line = (text: String, frame: CGRect)

    // Convert Vision's lower-left normalized boxes to global display points.
    public static func textLines(image: Data, frame: CGRect) throws -> [CGRect] {
        try recognizedLines(image: image, frame: frame).map(\.frame)
    }

    public static func recognizedLines(image: Data, frame: CGRect, accurate: Bool = false) throws -> [Line] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = accurate ? .accurate : .fast
        request.usesLanguageCorrection = false
        try VNImageRequestHandler(data: image).perform([request])
        return (request.results ?? []).map {
            let box = $0.boundingBox
            let rect = CGRect(x: frame.minX + frame.width * box.minX, y: frame.minY + frame.height * (1 - box.maxY),
                          width: frame.width * box.width, height: frame.height * box.height)
            return (text: $0.topCandidates(1).first?.string ?? "", frame: rect)
        }.sorted { $0.frame.minY == $1.frame.minY ? $0.frame.minX < $1.frame.minX : $0.frame.minY < $1.frame.minY }
    }

    // A distinct group of large, long links is usually the article list.
    // Only use this shortcut with strong visual separation from smaller links.
    public static func headline(_ position: Int, titles: [String], lines: [CGRect], frame: CGRect) -> Int? {
        guard position > 0, titles.count == lines.count, let largest = lines.map(\.height).max(),
              let smallest = lines.map(\.height).min(), largest >= smallest * 1.25 else { return nil }
        var seen = Set<String>()
        let stories = lines.indices.filter { index in
            let line = lines[index], text = titles[index]
            // Vision rounds Retina bounds to half points. Allow half a pixel
            // at the cutoff so 22.5 pt and 27.5 pt lines stay in the same group.
            return line.height + 0.25 >= largest * 0.82 && line.width >= frame.width * 0.22 &&
                text.count >= 30 && text.range(of: #"(?i)^(ad |sponsored|advertisement|promoted)"#, options: .regularExpression) == nil &&
                seen.insert(text).inserted
        }
        guard stories.count >= position else { return nil }
        return stories[position - 1]
    }

    public static func describe(_ title: String, line: CGRect, frame: CGRect) -> String {
        "x=\(Int(line.minX - frame.minX)) y=\(Int(line.minY - frame.minY)) height=\(Int(line.height)) \(title.prefix(120))"
    }
}
