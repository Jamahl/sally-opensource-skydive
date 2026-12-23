import Foundation

/// Applies only to explicit cookie-banner dismissal after neutral controls fail.
public enum CookiePolicy: String, CaseIterable, Sendable {
    case ask, preferNecessary, accept
    public static let key = "cookieBannerFallback"
    public static var current: Self {
        UserDefaults.standard.string(forKey: key).flatMap(Self.init(rawValue:)) ?? .ask
    }

    public enum Choice: Sendable {
        case accept, necessary

        public init?(_ title: String) {
            let label = title.lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " ")
            switch label {
            case "accept", "accept all", "accept cookies", "accept all cookies", "accept and close",
                 "allow all cookies", "allow all", "agree and close": self = .accept
            case "reject", "reject all", "reject all cookies", "reject optional cookies",
                 "decline", "decline all", "necessary only", "only necessary cookies",
                 "accept necessary cookies only", "essential only", "essential cookies only": self = .necessary
            default: return nil
            }
        }
    }

    public func select(_ choices: [Choice]) throws -> Int? {
        guard self != .ask else { return nil }
        let wanted: Choice = self == .preferNecessary && choices.contains(.necessary) ? .necessary : .accept
        let matches = choices.indices.filter { choices[$0] == wanted }
        guard matches.count <= 1 else { throw SallyError("Several cookie options match. Say the exact button name.") }
        return matches.first
    }
}
