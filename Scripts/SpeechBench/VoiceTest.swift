import SwiftUI
import AVFoundation
import Synchronization
import SallyCore

// Neither the command executor nor the Ollama client is linked into this app.
private actor Parakeet {
    static let shared = Parakeet()
    private var model: OpaquePointer?
    func unload() {
        if let model { parakeet_free(model) }
        model = nil
    }
    func load() throws {
        guard model == nil else { return }
        ggml_backend_load_all_from_path("/opt/homebrew/opt/ggml/libexec")
        let path = Bundle.main.resourceURL!.appendingPathComponent("parakeet-q8.bin").path
        model = parakeet_init_from_file_with_params(path, parakeet_context_default_params())
        if model == nil { throw Failure("Couldn’t load the local Parakeet model.") }
    }
    func transcribe(_ samples: [Float]) throws -> String {
        guard let model, samples.count >= 1600 else { throw Failure("Try speaking for a little longer.") }
        var config = parakeet_full_default_params(PARAKEET_SAMPLING_GREEDY)
        config.no_context = true
        guard parakeet_full(model, config, samples, Int32(samples.count)) == 0 else {
            throw Failure("Parakeet couldn’t decode the audio.")
        }
        return (0..<parakeet_full_n_segments(model)).map {
            String(cString: parakeet_full_get_segment_text(model, $0))
        }.joined().trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

private struct Failure: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

// Convert once, then give the same mono 16 kHz samples to all engines.
private final class Capture: @unchecked Sendable {
    let format = AVAudioFormat(standardFormatWithSampleRate: 16000, channels: 1)!
    let samples = Mutex<[Float]>([])

    func waitForAudio() async throws {
        // Starting AVAudioEngine can precede delivery of the first input buffer.
        for _ in 0..<200 {
            if samples.withLock({ $0.count >= 1600 }) { return }
            try await Task.sleep(for: .milliseconds(10))
        }
        throw Failure("No microphone samples arrived. Check Sound → Input.")
    }

    func makeTap(from source: AVAudioFormat, feed: @escaping AVAudioNodeTapBlock) throws -> AVAudioNodeTapBlock {
        guard let converter = AVAudioConverter(from: source, to: format) else { throw Failure("Check your microphone format.") }
        converter.channelMap = [0]
        return { [self] buffer, time in
            let frames = AVAudioFrameCount(ceil(Double(buffer.frameLength) * 16000 / source.sampleRate)) + 32
            guard let out = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames) else { return }
            let input = Mutex<AVAudioPCMBuffer?>(buffer)
            var error: NSError?
            converter.convert(to: out, error: &error) { _, state in
                input.withLock { next in
                    state.pointee = next == nil ? .noDataNow : .haveData
                    defer { next = nil }
                    return next
                }
            }
            guard error == nil, out.frameLength > 0 else { return }
            samples.withLock { $0.append(contentsOf: UnsafeBufferPointer(start: out.floatChannelData![0], count: Int(out.frameLength))) }
            feed(out, time)
        }
    }
}

@MainActor private final class Trial: ObservableObject {
    enum Stage { case loading, ready, preparing, recording, comparing, failed }
    @Published var stage = Stage.loading
    @Published var message = "Loading Parakeet on this Mac…"
    @Published var apple = ""
    @Published var nvidia = ""
    @Published var liquid = ""
    @Published var gemma = ""
    @Published var preview = ""
    @Published var phrase = VoicePrompts.groups[0].phrases[0]
    @Published var level = 0.0
    @Published private(set) var results = [[String]]()
    var export: String {
        let rows = [["Expected", "Apple", "Parakeet", "Liquid", "Gemma"]] + results
        return rows.map { row in
            row.map { $0.components(separatedBy: .newlines).joined(separator: " ").replacingOccurrences(of: "\t", with: " ") }
                .joined(separator: "\t")
        }.joined(separator: "\n")
    }
    private let model = Parakeet.shared
    private let speech = SpeechEngine()
    private var engine: AVAudioEngine?
    private var capture = Capture()
    private var feed: AVAudioNodeTapBlock?
    private var timer: Task<Void, Never>?

    func prepare() async {
        do {
            try await model.load()
            stage = .ready
            message = "Ready. Speak one command per take."
        } catch { stage = .failed; message = error.localizedDescription }
    }

    func start(file: URL? = nil) async {
        guard stage == .ready else { return }
        stage = .preparing
        message = "Preparing audio…"
        apple = ""; nvidia = ""; liquid = ""; gemma = ""; preview = ""; level = 0
        do {
            if file == nil {
                guard await AVCaptureDevice.requestAccess(for: .audio) else {
                    throw Failure("Allow Sally Voice Lab in System Settings → Privacy & Security → Microphone.")
                }
            }
            capture = Capture()
            speech.onCommand = { [weak self] text in
                guard let self else { return }
                apple += (apple.isEmpty ? "" : " | ") + text
            }
            speech.onPartial = { [weak self] in self?.preview = $0 }
            speech.onLevel = { [weak self] in self?.level = $0 }
            speech.onError = { [weak self] in self?.finish($0) }
            let tap = try await speech.prepare(for: capture.format)
            guard stage == .preparing else { return }
            feed = tap
            if let file {
                let audio = try AVAudioFile(forReading: file)
                let input = try capture.makeTap(from: audio.processingFormat, feed: tap)
                stage = .recording
                while audio.framePosition < audio.length {
                    let b = AVAudioPCMBuffer(pcmFormat: audio.processingFormat, frameCapacity: 320)!
                    try audio.read(into: b)
                    input(b, AVAudioTime(hostTime: 0))
                    try await Task.sleep(for: .milliseconds(20))
                }
                await stop()
                return
            }
            let mic = try SpeechEngine.makeMicrophone(filterPlayback: true)
            let node = mic.inputNode
            let input = try capture.makeTap(from: node.outputFormat(forBus: 0), feed: tap)
            node.installTap(onBus: 0, bufferSize: 1024, format: nil, block: input)
            engine = mic
            mic.prepare()
            try mic.start()
            message = "Waiting for microphone…"
            try await capture.waitForAudio()
            guard stage == .preparing else { return }
            stage = .recording
            message = "Speak now · Stop after speaking. Ends automatically at 10 seconds."
            timer = Task { [weak self] in
                try? await Task.sleep(for: .seconds(10))
                if !Task.isCancelled {
                    self?.timer = nil
                    await self?.stop()
                }
            }
        } catch { finish(error.localizedDescription) }
    }

    func stop() async {
        guard stage == .recording else { return }
        stage = .comparing
        stopMic()
        message = "Comparing locally… The first take loads both audio models."
        do {
            var audio = capture.samples.withLock { $0 }
            guard audio.contains(where: { abs($0) > 0.0028 }) else { throw Failure("No speech detected. Check Sound → Input.") }
            let pad = AVAudioPCMBuffer(pcmFormat: capture.format, frameCapacity: 16000)!
            pad.frameLength = 16000
            pad.floatChannelData![0].update(repeating: 0, count: 16000)
            feed?(pad, AVAudioTime(hostTime: 0))
            audio.append(contentsOf: repeatElement(0, count: 16000))
            let take = audio
            async let third = LocalVoice.liquid.transcribe(take, resources: Bundle.main.resourceURL!)
            async let fourth = LocalVoice.gemma.transcribe(take, resources: Bundle.main.resourceURL!)
            nvidia = try await model.transcribe(take)
            var issues = [String]()
            do { liquid = try await third } catch { issues.append("Liquid: " + error.localizedDescription) }
            do { gemma = try await fourth } catch { issues.append("Gemma: " + error.localizedDescription) }
            for _ in 0..<25 where apple.isEmpty { try await Task.sleep(for: .milliseconds(40)) }
            guard stage == .comparing else { return }
            results.append([phrase, apple, nvidia, liquid, gemma])
            finish(issues.isEmpty ? "Compared locally. No audio saved." : issues.joined(separator: " "))
        } catch { finish(error.localizedDescription) }
    }

    private func stopMic() {
        timer?.cancel()
        timer = nil
        engine?.inputNode.removeTap(onBus: 0)
        engine?.stop()
        engine = nil
    }

    func finish(_ info: String) {
        stopMic()
        speech.stop()
        feed = nil
        capture = Capture()
        level = 0
        stage = .ready
        message = info
    }
}

private struct TestView: View {
    @ObservedObject var test: Trial
    @State private var group = 0
    @State private var index = 0
    private var phrases: [String] { VoicePrompts.groups[group].phrases }
    private func select(_ position: Int) {
        index = position
        test.phrase = phrases[position]
    }
    @State private var paused = false
    private func interpretation(_ text: String) -> String {
        guard !text.isEmpty else { return "—" }
        return text.components(separatedBy: " | ").map {
            Commands.parseSpeech($0)?.map(Commands.describe).joined(separator: " → ") ?? "No direct match"
        }.joined(separator: " · ")
    }

    private func card(_ label: String, _ text: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(label, systemImage: "waveform").foregroundStyle(color).font(.headline)
            Text(text.isEmpty ? "—" : text).font(.title3).textSelection(.enabled)
            if !text.isEmpty {
                let match = VoicePrompts.wordsMatch(test.phrase, text)
                Label(match ? "Words match" : "Words differ", systemImage: match ? "checkmark.circle" : "text.magnifyingglass")
                    .font(.caption).foregroundStyle(match ? Color.green : Color.secondary)
            }
            Divider()
            Text("DIRECT COMMAND").font(.caption.bold()).foregroundStyle(.secondary)
            Text(interpretation(text)).textSelection(.enabled)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, minHeight: 155, alignment: .topLeading)
        .padding(16).background(color.opacity(0.08), in: RoundedRectangle(cornerRadius: 16))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("Voice comparison").font(.title.bold())
                Spacer()
                Label("Local only", systemImage: "lock.fill").foregroundStyle(.secondary)
            }
            Toggle("I’ve paused Sally so the main app won’t act on my test phrases", isOn: $paused)
                .disabled(test.stage != .ready)
            HStack {
                Picker("Phrase set", selection: $group) {
                    ForEach(VoicePrompts.groups.indices, id: \.self) { i in
                        Text(VoicePrompts.groups[i].name).tag(i)
                    }
                }.fixedSize().onChange(of: group) { select(0) }
                Spacer()
                Button("Previous", systemImage: "arrow.left") { select((index + phrases.count - 1) % phrases.count) }
                Text("\(index + 1) of \(phrases.count)").monospacedDigit()
                Button("Next phrase", systemImage: "arrow.right") { select((index + 1) % phrases.count) }
            }.disabled(test.stage != .ready)
            TextField("Your test command", text: $test.phrase, axis: .vertical).lineLimit(1...3).textFieldStyle(.roundedBorder)
                .font(.title2).disabled(test.stage != .ready)
                .onChange(of: test.phrase) {
                    let old = test.results.last { $0.first == test.phrase } ?? ["", "", "", "", ""]
                    test.apple = old[1]; test.nvidia = old[2]; test.liquid = old[3]
                    test.gemma = old[4]; test.preview = ""
                }
            HStack {
                Button(test.stage == .recording ? "Stop and compare" : "Record phrase",
                       systemImage: test.stage == .recording ? "stop.fill" : "mic.fill") {
                    Task { if test.stage == .recording { await test.stop() } else { await test.start() } }
                }
                .buttonStyle(.borderedProminent).controlSize(.large)
                .tint(test.stage == .recording ? .red : .indigo)
                .disabled(!paused || test.phrase.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || (test.stage != .ready && test.stage != .recording))
                Text(test.message).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            if test.stage == .recording { ProgressView(value: test.level) }
            Text("Apple preview   " + (test.preview.isEmpty ? "—" : test.preview)).lineLimit(2).foregroundStyle(.secondary)
            HStack(spacing: 14) {
                card("Sally · Apple Dictation", test.apple, .indigo)
                card("NVIDIA Parakeet", test.nvidia, .teal)
                card("Liquid Audio", test.liquid, .orange)
                card("Gemma · Mac terms", test.gemma, .purple)
            }
            HStack {
                Text("No actions run. Audio stays in memory during each take.").foregroundStyle(.secondary)
                Spacer()
                Button("Copy results (\(test.results.count))") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(test.export, forType: .string)
                }.disabled(test.results.isEmpty || test.stage != .ready)
            }
        }
        .padding(26).frame(minWidth: 960, idealWidth: 1060, minHeight: 570)
        .task { await test.prepare() }
        .onDisappear { test.finish("Closed") }
    }
}

private final class TestDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        Task { @MainActor in
            await LocalVoice.liquid.stop()
            await LocalVoice.gemma.stop()
            await Parakeet.shared.unload()
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }
}

@main struct VoiceTest: App {
    @NSApplicationDelegateAdaptor(TestDelegate.self) private var delegate
    @StateObject private var test = Trial()
    var body: some Scene {
        Window("Sally Voice Lab 2", id: "test") {
            TestView(test: test)
        }.windowResizability(.contentMinSize)
    }
}
