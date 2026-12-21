import Carbon
import AppKit

@MainActor final class HotKeys {
    private var keys = [EventHotKeyRef]()
    private var handler: EventHandlerRef?
    private var monitor: Any?
    private var lastEscape = -1.0
    private let handle: (UInt32) -> Void

    init(handle: @escaping (UInt32) -> Void) {
        self.handle = handle
        var event = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
            guard let context, let event else { return OSStatus(eventNotHandledErr) }
            var hotKey = EventHotKeyID()
            let result = GetEventParameter(event, EventParamName(kEventParamDirectObject),
                                           EventParamType(typeEventHotKeyID), nil,
                                           MemoryLayout<EventHotKeyID>.size, nil, &hotKey)
            guard result == noErr, hotKey.signature == 0x53414C59 else { return OSStatus(eventNotHandledErr) }
            let owner = Unmanaged<HotKeys>.fromOpaque(context).takeUnretainedValue()
            MainActor.assumeIsolated { owner.handle(hotKey.id) }
            return noErr
        }, 1, &event, Unmanaged.passUnretained(self).toOpaque(), &handler)
        for (index, code) in [kVK_Space, kVK_Return].enumerated() {
            var ref: EventHotKeyRef?
            let id = EventHotKeyID(signature: 0x53414C59, id: UInt32(index + 1))
            let status = RegisterEventHotKey(UInt32(code), UInt32(controlKey | shiftKey), id,
                                             GetApplicationEventTarget(), 0, &ref)
            if status == noErr, let ref { keys.append(ref) }
        }
    }

    var registered: Bool { keys.count == 2 && handler != nil }

    func observeInterruptions(_ session: Session) {
        guard monitor == nil, AXIsProcessTrusted() else { return }
        monitor = NSEvent.addGlobalMonitorForEvents(matching: [.keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown]) {
            [weak self, weak session] event in
            guard let self, let session, event.cgEvent?.getIntegerValueField(.eventSourceUserData) != 0x53414C59 else { return }
            if event.type == .keyDown && event.keyCode == kVK_Escape && !event.isARepeat {
                if event.timestamp - self.lastEscape < 0.55 { session.stop() }
                self.lastEscape = event.timestamp
                session.grid.hide()
            }
            if session.phase == .typing { session.reset() }
            session.handleOverride()
        }
    }
}
