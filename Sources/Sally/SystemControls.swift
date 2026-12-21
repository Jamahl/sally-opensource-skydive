import AppKit
import AudioToolbox
import CoreAudio
import SallyCore

enum SystemControls {
    // Address only the current default output. Never change the input or a different device.
    static func volume(_ change: VolumeChange) async throws {
        let error = SallyError("This output doesn’t support Mac volume control. Check Sound settings.")
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var device = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &device) == noErr,
              device != kAudioObjectUnknown else { throw error }
        address.mScope = kAudioDevicePropertyScopeOutput
        func update<T: Equatable & Numeric>(_ initial: T, _ desired: (T) -> T) throws {
            var value = initial
            size = UInt32(MemoryLayout<T>.size)
            func read() throws {
                let status = withUnsafeMutableBytes(of: &value) {
                    AudioObjectGetPropertyData(device, &address, 0, nil, &size, $0.baseAddress!)
                }
                guard status == noErr else { throw error }
            }
            try read()
            var next = desired(value)
            if value == next { return }
            try Task.checkCancellation()
            let status = withUnsafeBytes(of: &next) {
                AudioObjectSetPropertyData(device, &address, 0, nil, size, $0.baseAddress!)
            }
            guard status == noErr else { throw error }
            for _ in 0..<10 {
                try read()
                if value == next { return }
                if let actual = value as? Float, let target = next as? Float, abs(actual - target) < 0.01 { return }
                Thread.sleep(forTimeInterval: 0.01)
            }
            throw SallyError("The output volume change couldn’t be verified.")
        }
        address.mSelector = kAudioHardwareServiceDeviceProperty_VirtualMainVolume
        switch change {
        case .level(let n): try update(Float(0)) { _ in Float(n) / 100 }
        case .adjust(let n): try update(Float(0)) { min(1, max(0, $0 + Float(n) / 100)) }
        case .muted(let mute):
            address.mSelector = kAudioDevicePropertyMute
            try update(UInt32(0)) { _ in mute ? 1 : 0 }
        }
    }

    static func bluetooth(_ enabled: Bool, pid: pid_t) async throws {
        let controls = MacControls(pid: pid)
        for _ in 0..<12 {
            try await Task.sleep(for: .milliseconds(150))
            if try controls.setBluetooth(enabled) { return }
        }
        throw SallyError("Bluetooth settings opened, but Sally couldn’t identify the Bluetooth switch.")
    }
}
