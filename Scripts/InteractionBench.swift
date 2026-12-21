// File-only command benchmark. No execution, microphone, or model calls.
import Foundation
import SallyCore

var samples = [(String, [Action]?)]()
let cases: [(String, [Action])] = [
    ("click the second link", [.webLink(2)]),
    ("close this tab too", [.closeTab]),
    ("go back to the previous tab and refresh the page", [.shortcut("control shift tab"), .shortcut("command r")]),
    ("pause the video and turn the volume down a little", [.playback(playing: false), .volume(.adjust(-6))]),
    ("turn the volume down to thirty percent", [.volume(.level(30))]),
    ("click the first link actually make that the second one", [.webLink(2)]),
    ("click the third article, I mean the first one", [.webLink(1)]),
    ("click the button just below my mouse", [.click("button just below my mouse")]),
    ("type the words click the second link", [.type("click the second link")]),
    ("type in the message box I'll be there in fifteen minutes", [.fill("message", "I'll be there in fifteen minutes")]),
    ("type please pause the video before you leave", [.type("please pause the video before you leave")]),
    ("search for how to close a tab without using the mouse", [.search("how to close a tab without using the mouse")])
]
for prefix in ["", "please ", "could you ", "can you please ", "would you mind ", "could you just ", "hey, can you ", "okay, please "] {
    for (text, expected) in cases { samples.append((prefix + text, expected)) }
}
samples += [
    ("click send actually don't", [.cancel]), ("could you just not click send", [.cancel]),
    ("type click the first link actually make that the second one", [.type("click the first link actually make that the second one")]),
    ("dictate please close this tab too", [.type("please close this tab too")]),
    ("open the second result in a new tab", [.linkEffect(.newTab, 2, .main, nil)]),
    ("click the button that says Confirm", [.click("Confirm")])
]
var timings = [Double]()
var correct = 0, wrong = 0
for pass in 0...5 {
    for (text, expected) in samples {
        let start = ContinuousClock.now
        let result = Commands.parseSpeech(text)
        let elapsed = (ContinuousClock.now - start) / .milliseconds(1)
        if pass > 0 { timings.append(elapsed); continue }
        if result == expected { correct += 1 }
        else {
            if result != nil { wrong += 1 }
            print(text, result?.map(Commands.describe) ?? ["deferred"])
        }
    }
}
timings.sort()
print("Matches", correct, "/", samples.count, "wrong direct", wrong, "deferred unexpectedly", samples.count - correct - wrong,
      "median ms", timings[timings.count / 2], "p95", timings[timings.count * 95 / 100])
if CommandLine.arguments.contains("--strict"), correct != samples.count { exit(1) }
