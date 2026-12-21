import Carbon
import SallyCore
import AppKit

enum Keyboard {
    // macOS physical ANSI key positions. Free text uses Unicode directly, never the clipboard.
    private static let codes: [String: CGKeyCode] = [
        "a":0,"s":1,"d":2,"f":3,"h":4,"g":5,"z":6,"x":7,"c":8,"v":9,"b":11,
        "q":12,"w":13,"e":14,"r":15,"y":16,"t":17,"1":18,"2":19,"3":20,"4":21,"6":22,"5":23,
        "=":24,"9":25,"7":26,"-":27,"8":28,"0":29,"]":30,"o":31,"u":32,"[":33,
        "i":34,"p":35,"return":36,"l":37,"j":38,"'":39,"k":40,";":41,"\\":42,",":43,"/":44,
        "n":45,"m":46,".":47,"tab":48,"space":49,"`":50,"delete":51,"escape":53,
        "f5":96,"f6":97,"f7":98,"f3":99,"f8":100,"f9":101,"f11":103,"f10":109,"f12":111,
        "home":115,"pageup":116,"forwarddelete":117,"f4":118,"end":119,"f2":120,"pagedown":121,
        "f1":122,"left":123,"right":124,"down":125,"up":126
    ]

    static func shortcut(_ keys: String, pid: pid_t) throws {
        var parts = keys.split(separator: " ")
        guard let key = parts.popLast(), let code = codes[String(key)] else { throw SallyError("Unsupported key.") }
        var flags: CGEventFlags = []
        if parts.contains("command") { flags.insert(.maskCommand) }
        if parts.contains("shift") { flags.insert(.maskShift) }
        if parts.contains("option") { flags.insert(.maskAlternate) }
        if parts.contains("control") { flags.insert(.maskControl) }
        try post(code: code, flags: flags, pid: pid)
    }

    static func type(_ text: String, pid: pid_t, validate: () throws -> Void = {}) async throws {
        var chunk = [UniChar]()
        for scalar in text.unicodeScalars {
            if chunk.count + scalar.utf16.count > 16 {
                try validate()
                try post(code: 0, characters: chunk, pid: pid)
                chunk.removeAll(keepingCapacity: true)
                try await Task.sleep(for: .milliseconds(6))
            }
            chunk.append(contentsOf: scalar.utf16)
        }
        if !chunk.isEmpty {
            try validate()
            try post(code: 0, characters: chunk, pid: pid)
        }
    }

    private static func post(code: CGKeyCode, flags: CGEventFlags = [], characters: [UniChar] = [], pid: pid_t) throws {
        try Task.checkCancellation()
        guard !IsSecureEventInputEnabled(), NSWorkspace.shared.frontmostApplication?.processIdentifier == pid,
              let down = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: true),
              let up = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: false) else {
            throw SallyError("The active app changed or secure keyboard input is on.")
        }
        for event in [down, up] {
            event.flags = flags
            event.setIntegerValueField(.eventSourceUserData, value: 0x53414C59)
            if !characters.isEmpty {
                event.keyboardSetUnicodeString(stringLength: characters.count, unicodeString: characters)
            }
            // Modifier shortcuts need normal macOS menu dispatch. Keep literal text process-bound.
            if characters.isEmpty && !flags.isEmpty {
                event.post(tap: .cghidEventTap)
            } else {
                event.postToPid(pid)
            }
        }
    }
}
