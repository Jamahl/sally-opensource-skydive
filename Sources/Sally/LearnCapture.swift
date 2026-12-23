import AppKit
import AVFoundation
import Carbon
import Synchronization
import SallyCore

/// Optional, bounded, mono microphone buffer. Never write an unreviewed take to disk.
final class LessonAudio: Sendable {
    private struct Clip {
        var rate: UInt32 = 0
        var samples = [Int16]()
    }
    private let clip = Mutex(Clip())

    func tap() -> AVAudioNodeTapBlock {
        { [weak self] buffer, _ in
            guard let channel = buffer.floatChannelData?[0] else { return }
            self?.clip.withLock { clip in
                clip.rate = UInt32(buffer.format.sampleRate)
                let count = Int(buffer.frameLength)
                if clip.samples.count + count > Int(clip.rate) * 20 {
                    clip.samples.removeFirst(min(clip.samples.count, Int(clip.rate) * 2))
                }
                for i in 0..<count {
                    clip.samples.append(Int16(max(-1, min(1, channel[i])) * 32767))
                }
            }
        }
    }

    func take(duration: Double) -> Data? {
        let part = clip.withLock { current in
            defer { current = Clip() }
            return current
        }
        guard !part.samples.isEmpty, duration > 0 else { return nil }
        let samples = part.samples.suffix(Int(Double(part.rate) * min(20, duration)))
        let size = UInt32(samples.count * 2)
        var data = Data()
        func word<T: FixedWidthInteger>(_ value: T) {
            withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) }
        }
        data.append(contentsOf: "RIFF".utf8)
        word(size + 36)
        data.append(contentsOf: "WAVEfmt ".utf8)
        word(UInt32(16)); word(UInt16(1)); word(UInt16(1))
        word(part.rate); word(part.rate * 2); word(UInt16(2)); word(UInt16(16))
        data.append(contentsOf: "data".utf8)
        word(size)
        samples.withUnsafeBytes { data.append(contentsOf: $0) }
        return data
    }
}

enum LearnCapture {
    // Whitelist only navigation and editing shortcuts. Never read characters,
    // AXValue, document URLs, selected text or the clipboard.
    static func shortcut(_ event: NSEvent) -> String? {
        guard !event.isARepeat else { return nil }
        let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
        if flags == .command {
            return [kVK_ANSI_C:"Copy", kVK_ANSI_V:"Paste", kVK_ANSI_X:"Cut", kVK_ANSI_A:"Select all",
                    kVK_ANSI_Z:"Undo", kVK_ANSI_T:"New tab", kVK_ANSI_L:"Address bar",
                    kVK_ANSI_N:"Press command n", kVK_ANSI_S:"Press command s", kVK_ANSI_F:"Press command f", kVK_ANSI_W:"Press command w"][Int(event.keyCode)]
        }
        guard flags.isEmpty else { return nil }
        return [kVK_Return:"Press Return", kVK_Tab:"Press Tab", kVK_Escape:"Press Escape"][Int(event.keyCode)]
    }

    static func target(at point: CGPoint, appPID: pid_t) -> (label: String?, command: String?)? {
        let system = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(system, 0.08)
        var hit: AXUIElement?
        guard AXUIElementCopyElementAtPosition(system, Float(point.x), Float(point.y), &hit) == .success,
              var element = hit else { return (nil, nil) }
        var owner: pid_t = 0
        AXUIElementGetPid(element, &owner)
        guard owner != getpid() else { return nil }
        guard owner == appPID else { return ("Window switch", nil) }
        for _ in 0..<5 {
            AXUIElementSetMessagingTimeout(element, 0.06)
            let role = element.read("AXRole") as? String ?? ""
            guard element.read("AXSubrole") as? String != "AXSecureTextField",
                  element.read("AXProtectedContent") as? Bool != true else { return nil }
            if ["AXTextField", "AXTextArea", "AXComboBox", "AXSearchField"].contains(role) {
                return ("Input field", nil)
            }
            if ["AXButton","AXLink","AXMenuItem","AXCheckBox","AXRadioButton","AXPopUpButton","AXTabButton"].contains(role),
               let name = ["AXTitle", "AXDescription"].compactMap({ element.read($0) as? String })
                .map({ $0.trimmingCharacters(in: .whitespacesAndNewlines) }).first(where: { !$0.isEmpty }) {
                guard name.count <= 100, !name.contains(where: \.isNewline) else { return (nil, nil) }
                let cmd = "Click " + name
                return (name, Commands.parse(cmd) == [.click(name)] ? cmd : nil)
            }
            guard let parent = asElement(element.read("AXParent")) else { break }
            element = parent
        }
        return (nil, nil)
    }
}
