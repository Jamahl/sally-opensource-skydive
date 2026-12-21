// Read-only. Run as documented in SallyActionAudit.md. A parse is not evidence of execution.
import Foundation
import SallyCore

@main enum CapabilityAudit {
    static func main() {
        print("Area\tRequest\tDirect speech interpretation")
        for (area, phrases) in groups {
            for phrase in phrases {
                let result = Commands.parseSpeech(phrase)?.map(Commands.describe).joined(separator: " → ")
                print([area, phrase, result ?? "Deferred"].joined(separator: "\t"))
            }
        }
    }

    static let groups = [
        ("Browser", ["replace au with uk in the address bar", "open a new tab", "find the x.com tab in Chrome",
         "open the second link in a background tab", "copy the link address", "duplicate this tab",
         "mute this tab", "pin the current tab", "move this tab to the other window", "close all tabs except this one"]),
        ("Page", ["click the second link", "click the first article in the newest section", "click the tweet by Marc",
         "search this page for price", "find the next occurrence of price", "scroll the comments a little",
         "reject optional cookies", "get rid of that banner", "download this image", "bookmark this page"]),
        ("Pointer", ["click where the mouse is", "right click here", "double click the second file", "hover over Products",
         "right click the article by Satya", "command click the first link", "drag the photo into Notes",
         "hold down the mouse button", "scroll down a little", "click the link in grid 20"]),
        ("Text", ["highlight the second paragraph", "select the second sentence in the third paragraph",
         "replace the second Tuesday with Friday", "insert hello after Alex", "delete the last sentence",
         "move the cursor before the word project", "capitalize the selection", "undo", "redo", "find and replace all"]),
        ("Dictation", ["start dictation", "type blue shoes", "scratch that", "new paragraph", "spell that out",
         "copy the second sentence", "paste as plain text", "paste into Subject", "copy the first paragraph", "show clipboard history"]),
        ("Forms", ["enter my email", "fill the name field with Alex", "press enter on the input box",
         "select Australia from the country dropdown", "choose the second radio button", "set the date to next Friday",
         "set the slider to 30 percent", "check remember me", "upload the newest PDF", "use the same address for billing"]),
        ("Finder", ["open Finder", "open my downloads folder", "find the newest PDF", "select the first three files",
         "quick look this file", "rename this file to Invoice", "move the selected files to Documents",
         "create a folder called Receipts", "restore the last item from the trash", "compress these files"]),
        ("Windows", ["close this window", "minimize this window", "go full screen", "focus the window under the cursor",
         "tile Chrome to the left", "move this window to the other display", "restore the minimized window",
         "resize this window to 800 by 600", "switch to desktop two", "show all windows for this app"]),
        ("System", ["turn off bluetooth", "turn the volume down a little", "open Wi-Fi settings",
         "connect to my headphones", "switch audio output to speakers", "turn on do not disturb",
         "set brightness to 50 percent", "take a screenshot of this window", "turn on dark mode", "lock the screen"]),
        ("Media", ["pause video", "play video", "go back", "skip forward 30 seconds", "play the next track",
         "turn on subtitles", "set playback speed to 1.5", "mute the video only", "pause Spotify", "play the previous episode"]),
        ("Apps", ["open Notes", "open a new window", "save", "print this document", "export this as a PDF",
         "sort by date modified", "select rows two through five", "freeze the first column", "archive this email", "reply to the last message"]),
        ("Sequences", ["open Google Chrome and search for the best decision models", "highlight the second paragraph and copy it to the clipboard",
         "open Apps and type in Stremio", "click the second link and then highlight the first paragraph",
         "click Show more and then click the second article", "do that again", "do the same for the next three",
         "copy that and paste it into Notes", "wait until the download finishes then open it", "if there is a banner dismiss it"])
    ]
}
