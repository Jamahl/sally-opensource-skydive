import Foundation

// The reference is used for display and scoring only. Never pass it to a recognizer.
enum VoicePrompts {
    static let groups: [(name: String, phrases: [String])] = [
        ("Multiple steps", [
            "Open Apps and type in Stremio",
            "Open Google Chrome and search for the best decision models",
            "Go to Techmeme and click the first article in the newest section",
            "Open a new tab and search for how to install Ollama on a Mac",
            "Pause the video and turn the volume down a little",
            "Highlight the second paragraph and copy it to the clipboard",
            "Go back to the previous tab and refresh the page",
            "Open Notes and type remember to call Alex after lunch",
            "Click the search box and type wireless headphones under fifty dollars",
            "Scroll down a little and click the second link on the left"
        ]),
        ("Screen references", [
            "Highlight the second sentence in the third paragraph",
            "Click the link just underneath the one I selected",
            "Can you get rid of that banner at the bottom",
            "Close the settings notification in the top right corner",
            "Click show more below the overview",
            "Open the second result in a new tab",
            "Select everything from the word price to the end of the sentence",
            "Click where the mouse is right now",
            "Go back to the video I was watching in Stremio",
            "Could you close this tab too"
        ]),
        ("Names and similar sounds", [
            "Type Stremio", "Type a live stream",
            "Open Ollama", "Search for a llama in the mountains",
            "Open Techmeme", "Search for a funny tech meme",
            "Click on Leaderboards", "Type the leaderboard is up to date",
            "Search for Parakeet speech recognition", "Search for a green parakeet"
        ]),
        ("Dictation and corrections", [
            "Type in the message box I'll be there in about fifteen minutes",
            "Enter my name in the first field and leave the second one blank",
            "Type the words click the second link",
            "Search for how to close a tab without using the mouse",
            "Write down we need to open the meeting with a quick update",
            "Type please pause the video before you leave",
            "Click the first link actually make that the second one",
            "Turn the volume down to thirty percent",
            "Type I sent the draft yesterday. Can you check it before lunch?",
            "Search for flights from Perth to Melbourne next Friday morning"
        ]),
        ("Short commands", [
            "Search for the best decision models", "Highlight the second paragraph",
            "Click the second link", "Open Google Chrome", "Type blue shoes", "Close this tab",
            "Go back", "Pause video", "Press enter", "Show more"
        ])
    ]

    static func wordsMatch(_ expected: String, _ actual: String) -> Bool {
        func words(_ text: String) -> [Substring] {
            text.lowercased().split { !$0.isLetter && !$0.isNumber }
        }
        let reference = words(expected)
        return !reference.isEmpty && reference == words(actual)
    }
}

#if EXPORT_PROMPTS
@main struct ExportPrompts {
    static func main() {
        let phrases = VoicePrompts.groups.flatMap(\.phrases)
        precondition(Set(phrases).count == phrases.count)
        for phrase in phrases { print(phrase) }
    }
}
#endif
