// A self-contained, nonactivating fixture. Only this process's test panel
// is eligible for capture. Read one centre pixel and keep no screen images.
import AppKit
import ScreenCaptureKit

private func ms(_ interval: Double) -> Int { Int((interval * 1000).rounded()) }
private let now = { ProcessInfo.processInfo.systemUptime }

private final class PixelReader: NSObject, SCStreamOutput, @unchecked Sendable {
    let lock = NSLock()
    private var samples: [(Double, Int)] = []

    func stream(_ stream: SCStream, didOutputSampleBuffer buffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard let image = buffer.imageBuffer else { return }
        CVPixelBufferLockBaseAddress(image, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(image, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(image) else { return }
        let offset = CVPixelBufferGetHeight(image)/2 * CVPixelBufferGetBytesPerRow(image) + CVPixelBufferGetWidth(image)/2 * 4
        let value = Int(base.load(fromByteOffset: offset, as: UInt8.self))
        lock.withLock { samples.append((now(), value)) }
    }

    func first(_ value: Int, since time: Double) -> Double? {
        lock.withLock { samples.first { $0.0 >= time && abs($0.1 - value) <= 5 }?.0 }
    }

    var values: [Int] { lock.withLock { samples.suffix(6).map { $0.1 } } }
}

@main enum FrameTiming {
    @MainActor static func main() async throws {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        NSApp.finishLaunching()
        let panel = NSPanel(contentRect: NSRect(x: 32, y: 52, width: 512, height: 320),
                            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.ignoresMouseEvents = true
        panel.hasShadow = false
        panel.backgroundColor = .windowBackgroundColor
        let marker = NSView(frame: NSRect(x: 248, y: 152, width: 16, height: 16))
        marker.wantsLayer = true
        panel.contentView?.addSubview(marker)
        let caption = NSTextField(labelWithString: "Sally · local display timing test")
        caption.setFrameOrigin(NSPoint(x: 24, y: 265))
        panel.contentView?.addSubview(caption)
        func draw(_ value: Int) -> Double {
            let start = now()
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            marker.layer?.backgroundColor = NSColor(srgbRed: CGFloat(value)/255, green: CGFloat(value)/255,
                                                   blue: CGFloat(value)/255, alpha: 1).cgColor
            CATransaction.commit()
            CATransaction.flush()
            return start
        }
        _ = draw(32)
        panel.orderBack(nil)
        defer { panel.orderOut(nil) }
        try await Task.sleep(for: .milliseconds(220))
        let available = try await SCShareableContent.currentProcess
        guard let own = available.windows.first(where: { $0.windowID == panel.windowNumber && $0.owningApplication?.processID == getpid() }) else {
            print("Own fixture unavailable")
            exit(2)
        }
        let filter = SCContentFilter(desktopIndependentWindow: own)
        let config = SCStreamConfiguration()
        config.width = 1024
        config.height = 640
        config.showsCursor = false
        config.capturesAudio = false
        config.ignoreShadowsSingleWindow = true
        config.pixelFormat = kCVPixelFormatType_32BGRA
        config.colorSpaceName = CGColorSpace.sRGB
        config.queueDepth = 3
        config.minimumFrameInterval = CMTime(value: 1, timescale: CommandLine.arguments.contains("--60hz") ? 60 : 30)
        let sensor = PixelReader()
        let stream = SCStream(filter: filter, configuration: config, delegate: nil)
        try stream.addStreamOutput(sensor, type: .screen, sampleHandlerQueue: DispatchQueue(label: "sally.bench"))
        let start = now()
        try await stream.startCapture()
        for _ in 0..<100 where sensor.first(32, since: start) == nil { try await Task.sleep(for: .milliseconds(5)) }
        print("Startup", sensor.first(32, since: start).map { ms($0 - start) } ?? -1, sensor.values)
        let changes = (0..<24).map { i in 42 + 15 * ((i < 12) ? i : (23 - i)) + (i >= 12 ? 18 : 0) }
        for (i, value) in changes.enumerated() {
            let sent = draw(value)
            try await Task.sleep(for: .milliseconds(105 + (i * 13) % 36))
            print("Stream", i, value, sensor.first(value, since: sent).map { ms($0 - sent) } ?? -1, sensor.values.last ?? -1)
        }
        try await stream.stopCapture()
        // Start one-shot capture immediately on a change. This gives a polling
        // design a head start by removing the wait until its next scheduled tick.
        for (i, value) in changes.enumerated() {
            let sent = draw(value)
            var read = -1
            var attempts = 0
            repeat {
                let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
                var rgba = [UInt8](repeating: 0, count: 4)
                rgba.withUnsafeMutableBytes { bytes in
                    let ctx = CGContext(data: bytes.baseAddress, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
                    ctx.draw(image, in: CGRect(x: -image.width/2, y: -image.height/2, width: image.width, height: image.height))
                }
                read = Int(rgba[0])
                attempts += 1
            } while abs(read - value) > 5 && attempts < 3
            print("Shot", i, value, abs(read-value) <= 5 ? ms(now() - sent) : -1, read, attempts)
            try await Task.sleep(for: .milliseconds(80))
        }
    }
}
