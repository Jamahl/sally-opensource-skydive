import Foundation

public enum VolumeChange: Equatable, Sendable {
    case level(Int), adjust(Int), muted(Bool)
}

public enum SettingsPane: String, CaseIterable, Sendable {
    case bluetooth = "Bluetooth", wifi = "Wi-Fi", privacy = "Privacy & Security"
    case sound = "Sound", displays = "Displays", accessibility = "Accessibility"
    case network = "Network", battery = "Battery", keyboard = "Keyboard", mouse = "Mouse"
    case trackpad = "Trackpad", notifications = "Notifications", focus = "Focus"
    case appearance = "Appearance", wallpaper = "Wallpaper", desktop = "Desktop & Dock"
    case control = "Control Center"

    public var identifier: String {
        switch self {
        case .bluetooth: "com.apple.BluetoothSettings"
        case .wifi: "com.apple.wifi-settings-extension"
        case .privacy: "com.apple.settings.PrivacySecurity.extension"
        case .desktop: "com.apple.Desktop-Settings.extension"
        default: "com.apple." + rawValue.replacingOccurrences(of: " ", with: "") + "-Settings.extension"
        }
    }
}

extension Commands {
    static func systemAction(_ text: String) -> Action? {
        switch text {
        case "go to settings", "go to system settings", "show settings", "open settings": return .launch("System Settings")
        case "mute", "mute sound", "mute volume", "mute my mac": return .volume(.muted(true))
        case "unmute", "unmute sound", "unmute volume", "unmute my mac": return .volume(.muted(false))
        case "turn off bluetooth", "turn bluetooth off", "disable bluetooth", "switch off bluetooth": return .bluetooth(false)
        case "turn on bluetooth", "turn bluetooth on", "enable bluetooth", "switch on bluetooth": return .bluetooth(true)
        default: break
        }
        if let match = text.wholeMatch(of: #/(?:(?:set|change|turn) )?(?:the |my )?(?:system |output )?volume (?:(?:up |down )?(?:to |at ))?([0-9]{1,3}|[a-z]+(?:[ -][a-z]+)??)(?:%| percent)?/#),
           let level = Int(match.1) ?? spokenNumbers[match.1.replacingOccurrences(of: "-", with: " ")], level <= 100 { return .volume(.level(level)) }
        if let match = text.wholeMatch(of: #/((?:turn )?(?:the )?volume (?:up|down)|(?:turn up|turn down|raise|lower|increase|decrease) (?:the )?volume|(?:make it )?(?:louder|quieter))(?: a little| (?:by )?([0-9]{1,3})(?:%| percent)?)?/#) {
            let step = match.2.flatMap { Int($0) } ?? 6
            guard (1...100).contains(step) else { return nil }
            let up = ["up","increase","raise","louder"].contains { match.1.contains($0) }
            return .volume(.adjust(up ? step : -step))
        }
        guard let match = text.wholeMatch(of: #/(?:open|show|go to|take me to) (?:the )?(.+?) (?:settings|preferences)/#) else { return nil }
        let key = match.1.replacingOccurrences(of: " and ", with: "").filter(\.isLetter)
        let aliases: [String: SettingsPane] = ["display": .displays, "audio": .sound, "privacy": .privacy,
                                               "dock": .desktop, "controlcentre": .control]
        return (aliases[key] ?? SettingsPane.allCases.first { $0.rawValue.lowercased().filter(\.isLetter) == key }).map(Action.settings)
    }
}
