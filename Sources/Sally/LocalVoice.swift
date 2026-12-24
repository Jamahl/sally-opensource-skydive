import Foundation

// Reuse each local process briefly across takes. No temp WAV, URL cache or saved server logs.
actor LocalVoice {
    static let liquid = LocalVoice("Liquid")
    static let gemma = LocalVoice("Gemma")
    private static let gemmaFolder = URL.applicationSupportDirectory.appendingPathComponent("Sally/Models/Gemma", isDirectory: true)
    private static let weights = gemmaFolder.appendingPathComponent("gemma-4-E2B_q4_0-it.gguf").path
    private static let projector = gemmaFolder.appendingPathComponent("gemma-4-E2B-it-mmproj.gguf").path
    static var gemmaInstalled: Bool {
        [weights, projector].allSatisfy { FileManager.default.isReadableFile(atPath: $0) }
    }

    private let name: String
    private init(_ name: String) { self.name = name }
    private var isGemma: Bool { name == "Gemma" }
    private var child: Process?
    private var busy = false

    func warm(resources: URL) throws {
        _ = try start(resources: resources)
    }

    private var port = 0
    private var idle: Task<Void, Never>?
    private let key = UUID().uuidString
    private struct Unavailable: LocalizedError {
        var errorDescription: String? { "Could not transcribe this take. Please retry." }
    }

    func stop() {
        idle?.cancel()
        idle = nil
        if let child, child.isRunning { child.terminate() }
        child = nil
    }

    private func start(resources: URL) throws -> Process {
        if let child, child.isRunning { return child }
        port = Int.random(in: 49152...65000)
        let server = Process()
        let folder = resources.appendingPathComponent(name)
        server.executableURL = folder.appendingPathComponent(isGemma ? "runner/llama-server" : "runner/llama-liquid-audio-server")
        server.currentDirectoryURL = folder
        let suffix = "LFM2.5-Audio-1.5B-Q4_0.gguf"
        let common = ["--host", "127.0.0.1", "--port", String(port), "-c", "4096", "--seed", "42",
                            "--temp", "0"]
        server.arguments = common + (isGemma
            ? ["-m", Self.weights, "--mmproj", Self.projector, "--no-webui", "--reasoning", "off", "-np", "1",
               "--api-key", key, "--no-cache-prompt", "--cache-ram", "0"]
            : ["-m", suffix, "-mm", "mmproj-" + suffix, "-mv", "vocoder-" + suffix,
                            "--tts-speaker-file", "tokenizer-" + suffix])
        server.standardOutput = FileHandle.nullDevice
        server.standardError = FileHandle.nullDevice
        try server.run()
        child = server
        return server
    }

    func transcribe(_ samples: [Float], resources: URL, keepWarm: Bool = false) async throws -> String {
        guard !busy else { throw Unavailable() }
        busy = true
        defer { busy = false }
        idle?.cancel()
        let server = try start(resources: resources)
        let local = "127.0.0.1:\(port)"
        var success = false
        defer {
            if child === server && !success { stop() }
            else if child === server && !keepWarm {
                idle = Task { [weak self] in
                    do { try await Task.sleep(for: .seconds(60)) } catch { return }
                    await self?.stopIfIdle()
                }
            }
        }
        var ready = false
        for _ in 0..<400 {
            guard server.isRunning else { throw Unavailable() }
            let check = Process()
            check.executableURL = URL(fileURLWithPath: "/usr/sbin/lsof")
            check.arguments = ["-nP", "-a", "-p", String(server.processIdentifier), "-iTCP@" + local, "-sTCP:LISTEN"]
            check.standardOutput = FileHandle.nullDevice
            check.standardError = FileHandle.nullDevice
            try check.run()
            check.waitUntilExit()
            if check.terminationStatus == 0 { ready = true; break }
            try await Task.sleep(for: .milliseconds(150))
        }
        guard ready, server.isRunning else { throw Unavailable() }
        let input = ["type": "input_audio", "input_audio": ["format": "wav", "data": wav(samples).base64EncodedString()]] as [String: Any]
        let prompt = """
        Transcribe the following speech segment in English into English text.

        Follow these specific instructions for formatting the answer:
        * Only output the transcription, with no newlines.
        * When transcribing numbers, write the digits, i.e. write 1.7 and not one point seven, and write 3 instead of three. Mac vocabulary includes Google Chrome, Sally, Stremio, Spotlight, Apps, Ollama, Safari, Finder, ChatGPT, Codex, YouTube, GitHub, Reddit, Notion, Spotify, Techmeme, Hacker News, Leaderboards, Bluetooth, Wi-Fi. Return only the words spoken. Do not add punctuation.
        """
        let content: [[String: Any]] = isGemma ? [["type":"text", "text":prompt], input] : [input]
        var messages: [[String: Any]] = [["role":"user", "content":content]]
        if !isGemma { messages.insert(["role":"system", "content":"Perform ASR."], at: 0) }
        var body: [String: Any] = ["model":"", "messages":messages, "temperature":0, "max_tokens":96, "stream":true]
        if !isGemma { body["reset_context"] = true }
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.connectionProxyDictionary = [:]
        let session = URLSession(configuration: config, delegate: NoRedirect(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        if isGemma {
            let health = URLRequest(url: URL(string: "http://" + local + "/health")!, timeoutInterval: 2)
            for _ in 0..<150 {
                guard server.isRunning else { throw Unavailable() }
                let (_, status) = try await session.data(for: health)
                if (status as? HTTPURLResponse)?.statusCode == 200 { break }
                try await Task.sleep(for: .milliseconds(150))
            }
        }
        guard server.isRunning else { throw Unavailable() }
        var request = URLRequest(url: URL(string: "http://" + local + "/v1/chat/completions")!, timeoutInterval: 12)
        if isGemma { request.setValue("Bearer " + key, forHTTPHeaderField: "Authorization") }
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, response) = try await session.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw Unavailable() }
        var text = ""
        var complete = false
        for line in String(decoding: data, as: UTF8.self).split(whereSeparator: \.isNewline) where line.hasPrefix("data:") {
            let json = Data(line.dropFirst(5).utf8)
            if let event = try? JSONSerialization.jsonObject(with: json) as? [String: Any],
               let choices = event["choices"] as? [[String: Any]],
               let delta = choices.first?["delta"] as? [String: Any] {
                if choices.first?["finish_reason"] as? String == "stop" { complete = true }
                text += delta["content"] as? String ?? ""
            }
        }
        guard !text.isEmpty, !isGemma || complete else { throw Unavailable() }
        success = true
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func stopIfIdle() {
        if !Task.isCancelled { stop() }
    }

    private final class NoRedirect: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
            completionHandler(nil)
        }
    }

    private func wav(_ samples: [Float]) -> Data {
        let size = UInt32(samples.count * 2)
        var data = Data()
        func word<T: FixedWidthInteger>(_ value: T) {
            withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) }
        }
        data.append(contentsOf: "RIFF".utf8)
        word(size + 36)
        data.append(contentsOf: "WAVEfmt ".utf8)
        word(UInt32(16)); word(UInt16(1)); word(UInt16(1))
        word(UInt32(16000)); word(UInt32(32000)); word(UInt16(2)); word(UInt16(16))
        data.append(contentsOf: "data".utf8)
        word(size)
        samples.map { Int16(max(-1, min(1, $0)) * 32767) }.withUnsafeBytes { data.append(contentsOf: $0) }
        return data
    }
}
