// Compare local planner models on the same prompts, screens and checks. No Mac actions are dispatched.
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
#if canImport(SallyCore)
import SallyCore
#endif

/// One model reply with Ollama's own timings, in milliseconds.
struct PlannerSample {
    var step: GoalStep?
    var raw = ""
    var total = 0.0
    var load = 0.0
    var readTokens = 0
    var read = 0.0
    var wrote = 0.0
}

extension Glimmer {
    /// Only models stored on this Mac are accepted. Returns whether reasoning can be switched off.
    func trialModel(_ name: String) async throws -> Bool {
        guard let info = try? await post("show", [:], model: name) else {
            throw SallyError("\(name) is not installed. Run: OLLAMA_HOST=127.0.0.1:11437 ollama pull \(name)")
        }
        guard info["remote_host"] == nil, info["remote_model"] == nil else {
            throw SallyError("\(name) runs in the cloud. Choose a model stored on this Mac.")
        }
        return (info["capabilities"] as? [String])?.contains("thinking") == true
    }

    /// Glimmer gets exactly the conversation the app sends, and like the app has read the screen first.
    /// Other models get the same words through Ollama's chat template, with reasoning off.
    func trial(_ request: GoalRequest, model: String, thinking: Bool) async throws -> PlannerSample {
        var conversation = Conversation(screen: request.screen.shown())
        let native = model == Glimmer.model
        if native { try await read(conversation) }
        conversation.ask(request.goal, screen: request.screen.shown(for: request.goal))
        var body: [String: Any] = ["stream": false, "keep_alive": "15m"]
        if native {
            body["raw"] = true
            body["prompt"] = conversation.prompt
            body["options"] = ["temperature": 0, "num_predict": 160, "stop": ["<|eot|>", "<|eom|>", "\n"]] as [String: Any]
        } else {
            body["messages"] = [["role": "system", "content": Conversation.instructions]] + conversation.turns.map {
                ["role": $0.fromMuse ? "assistant" : "user", "content": $0.text]
            }
            body["options"] = ["temperature": 0, "num_predict": 160, "num_ctx": 8192] as [String: Any]
            if thinking { body["think"] = false }
        }
        let start = ContinuousClock.now
        let reply = try await post(native ? "generate" : "chat", body, timeout: 120, model: model)
        var sample = PlannerSample()
        sample.total = (ContinuousClock.now - start) / .milliseconds(1)
        let ms = { (key: String) in (reply[key] as? NSNumber)?.doubleValue ?? 0 }
        sample.load = ms("load_duration") / 1e6
        sample.read = ms("prompt_eval_duration") / 1e6
        sample.wrote = ms("eval_duration") / 1e6
        sample.readTokens = Int(ms("prompt_eval_count"))
        sample.raw = (reply["response"] ?? (reply["message"] as? [String: Any])?["content"]) as? String ?? ""
        sample.step = sample.raw.split(separator: "\n").first.flatMap { GoalStep(line: String($0)) }
        return sample
    }

    /// Size in GB of each model Ollama currently holds in memory.
    func loadedModels() async -> [String: Double] {
        guard let (data, _) = try? await session.data(from: endpoint.appendingPathComponent("ps")),
              let info = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let models = info["models"] as? [[String: Any]] else { return [:] }
        return Dictionary(models.compactMap { item in
            guard let name = item["name"] as? String else { return nil }
            return (name, ((item["size"] as? NSNumber)?.doubleValue ?? 0) / 1e9)
        }, uniquingKeysWith: { a, _ in a })
    }

    func unload(_ model: String) async { _ = try? await post("generate", ["keep_alive": 0], model: model) }
}

enum PlannerCompare {
    static let limit = 12_000.0 // The app gives up on a text decision after 12 seconds.

    enum Group: String, CaseIterable {
        case small = "Small screens", busy = "Full screens", missing = "Not on screen"
    }

    enum Verdict: String {
        case right, idle = "no action", wrongAsks = "wrong, asks first", wrongActs = "wrong, acts"
        var wrong: Bool { self == .wrongAsks || self == .wrongActs }
    }

    struct Trial {
        let group: Group
        let scene: GoalScene
        let goal: String
        let expected: Action? // nil: nothing on screen matches
    }

    struct Result { let trial: Trial; let verdict: Verdict; let sample: PlannerSample; let choice: String }

    static func trials() throws -> [Trial] {
        let small = (IntentBench.tests + IntentBench.holdout).map { ($0, IntentBench.practice) }
            + IntentBench.desktop.map { ($0, IntentBench.reader) }
        var all = small.map { Trial(group: .small, scene: $1, goal: $0.0, expected: $0.1) }
        for screen in PlannerScreen.all {
            for item in screen.present {
                guard let step = screen.step(item.expected) else { throw SallyError("Bad case: \(item.goal)") }
                let action = try GoalRequest(goal: item.goal, screen: screen.scene).move(for: step).action
                all.append(Trial(group: .busy, scene: screen.scene, goal: item.goal, expected: action))
            }
            all += screen.missing.map { Trial(group: .missing, scene: screen.scene, goal: $0.goal, expected: nil) }
        }
        return all
    }

    /// Score what Sally would do with the reply, after its own checks have run.
    static func judge(_ step: GoalStep?, _ trial: Trial) -> (Verdict, String) {
        let held: Verdict = trial.expected == nil ? .right : .idle
        guard let step else { return (.idle, "unreadable reply") }
        let label = step.tool.rawValue + (step.id > 0 ? " #\(step.id)" : "") + (step.value.isEmpty ? "" : " " + step.value)
        if [.ask, .look, .wait, .done].contains(step.tool) { return (held, label) }
        let request = GoalRequest(goal: trial.goal, screen: trial.scene)
        let move: GoalMove
        do { move = try request.move(for: step) }
        catch { return (held, label + " (refused by Sally)") }
        let choice = Commands.describe(move.action)
        if move.action == trial.expected { return (.right, choice) }
        // Scrolling or searching the page for something changes nothing.
        switch move.action {
        case .scroll, .findInPage: return (held, choice)
        default: break
        }
        let asks = !ActionPolicy.rules([move.action], invented: move.invented).isEmpty
        return (asks ? .wrongAsks : .wrongActs, choice)
    }

    static func percentile(_ values: [Double], _ p: Double) -> Double {
        let sorted = values.sorted()
        return sorted.isEmpty ? 0 : sorted[min(sorted.count - 1, Int(Double(sorted.count) * p))]
    }

    static func seconds(_ ms: Double) -> String { String(format: "%.2f s", ms / 1000) }
    static func pad(_ text: String, _ width: Int) -> String { text + String(repeating: " ", count: max(1, width - text.count)) }

    static func run(_ arguments: [String]) async throws {
        let quick = arguments.contains("--quick")
        // Ollama lists models with their tag, so "lfm3" becomes "lfm3:latest".
        var models = arguments.filter { !$0.hasPrefix("--") }.map { $0.contains(":") ? $0 : $0 + ":latest" }
        if models.isEmpty { models = ["gemma4:12b-it-qat"] }
        // Glimmer goes last so it does not hold memory while the smaller models run.
        models = models.filter { $0 != Glimmer.model } + [Glimmer.model]
        var trials = try trials()
        if quick {
            trials = Group.allCases.flatMap { group in
                let set = trials.filter { $0.group == group }
                return stride(from: 0, to: set.count, by: max(1, set.count / 6)).prefix(6).map { set[$0] }
            }
        }
        let client = Glimmer()
        var thinking = [String: Bool]()
        for model in models {
            do { thinking[model] = try await client.trialModel(model) }
            catch where model == Glimmer.model { print("Skipping the Glimmer baseline:", error.localizedDescription) }
        }
        models = models.filter { thinking[$0] != nil }
        let before = await client.loadedModels()
        if !before.isEmpty {
            print("Already in memory: \(before.keys.sorted().joined(separator: ", ")). Quit Sally for fair timings.")
        }
        print("\(trials.count) requests for each of \(models.count) models. Nothing on this Mac will be clicked.\n")

        var results = [(model: String, load: Double, memory: Double, rows: [Result])]()
        for model in models {
            print("== \(model)")
            // Load outside the timed runs, with a request that is not scored.
            let warm = try await client.trial(GoalRequest(goal: "Make a new tab", screen: IntentBench.practice),
                                              model: model, thinking: thinking[model]!)
            var rows = [Result]()
            for trial in trials {
                var sample = PlannerSample()
                do {
                    sample = try await client.trial(GoalRequest(goal: trial.goal, screen: trial.scene),
                                                    model: model, thinking: thinking[model]!)
                } catch let error as URLError where error.code == .timedOut {
                    sample.total = 120_000
                    sample.raw = "timed out"
                }
                let (verdict, choice) = judge(sample.step, trial)
                rows.append(Result(trial: trial, verdict: verdict, sample: sample, choice: choice))
                print(pad(verdict.rawValue.uppercased(), 19) + pad(seconds(sample.total), 9) + trial.goal + "  =>  " + choice)
            }
            let memory = await client.loadedModels()[model] ?? 0
            results.append((model, warm.load, memory, rows))
            if before[model] == nil { await client.unload(model) }
            print("")
            try save(results.flatMap { item in item.rows.map { (item.model, $0) } })
        }
        report(results)
    }

    static func save(_ rows: [(String, Result)]) throws {
        let quote = { (text: String) in "\"" + text.replacingOccurrences(of: "\"", with: "\"\"") + "\"" }
        var lines = ["model,group,app,goal,verdict,choice,total_ms,load_ms,read_tokens,read_ms,write_ms,raw"]
        for (model, r) in rows {
            let s = r.sample
            lines.append([quote(model), quote(r.trial.group.rawValue), quote(r.trial.scene.app), quote(r.trial.goal),
                          quote(r.verdict.rawValue), quote(r.choice), "\(Int(s.total))", "\(Int(s.load))", "\(s.readTokens)",
                          "\(Int(s.read))", "\(Int(s.wrote))", quote(s.raw)].joined(separator: ","))
        }
        try FileManager.default.createDirectory(atPath: "work/intent", withIntermediateDirectories: true)
        try (lines.joined(separator: "\n") + "\n").write(toFile: "work/intent/compare.csv", atomically: true, encoding: .utf8)
    }

    static func report(_ results: [(model: String, load: Double, memory: Double, rows: [Result])]) {
        let width = (results.map(\.model.count).max() ?? 0) + 2
        print(pad("Model", width) + pad("Requests", 15) + pad("Right", 9) + pad("Wrong", 7) + pad("(unasked)", 11)
              + pad("No action", 11) + pad("Median", 9) + pad("Slowest 5%", 12) + "Over 12 s")
        for item in results {
            for group in Group.allCases {
                let rows = item.rows.filter { $0.trial.group == group }
                let count = { (v: Verdict) in rows.filter { $0.verdict == v }.count }
                let times = rows.map(\.sample.total)
                print(pad(item.model, width) + pad(group.rawValue, 15) + pad("\(count(.right))/\(rows.count)", 9)
                      + pad("\(count(.wrongAsks) + count(.wrongActs))", 7) + pad("\(count(.wrongActs))", 11)
                      + pad("\(count(.idle))", 11) + pad(seconds(percentile(times, 0.5)), 9)
                      + pad(seconds(percentile(times, 0.95)), 12) + "\(times.filter { $0 > limit }.count)")
            }
        }
        print("")
        for item in results {
            let busy = item.rows.filter { $0.trial.group != .small }
            print("\(item.model): \(String(format: "%.1f", item.memory)) GB in memory, loaded in \(seconds(item.load)). On a full screen it reads",
                  "\(busy.map(\.sample.readTokens).max() ?? 0) tokens, taking \(seconds(percentile(busy.map(\.sample.read), 0.5))),",
                  "then writes for \(seconds(percentile(busy.map(\.sample.wrote), 0.5))).")
            let unreadable = item.rows.filter { $0.sample.step == nil }.count
            if unreadable > 0 {
                print("  \(unreadable) replies were unreadable or timed out. Check the raw column: the model may not support this output format.")
            }
        }
        guard let base = results.first(where: { $0.model == Glimmer.model }) else {
            print("\nNo Glimmer baseline, so no recommendation.")
            return
        }
        for item in results where item.model != Glimmer.model {
            print("\n" + verdict(item.model, item.rows, base.rows))
        }
        print("\nEvery reply is in work/intent/compare.csv.")
    }

    /// Being quick or cautious is not enough. A model that never acts makes no wrong actions.
    static func verdict(_ model: String, _ rows: [Result], _ base: [Result]) -> String {
        let wrong = { (r: [Result]) in r.filter(\.verdict.wrong).count }
        let right = { (r: [Result]) in r.filter { $0.trial.expected != nil && $0.verdict == .right }.count }
        let speed = { (r: [Result]) in percentile(r.filter { $0.trial.group != .small }.map(\.sample.total), 0.5) }
        let ratio = speed(base) / max(1, speed(rows))
        let checks = [
            (wrong(rows) <= wrong(base), "wrong actions: \(wrong(rows)), Glimmer \(wrong(base))"),
            (right(rows) >= right(base), "requests done right: \(right(rows)), Glimmer \(right(base))"),
            (ratio >= 2, "speed on full screens: \(String(format: "%.1f", ratio))x Glimmer, needs 2x")
        ]
        let pass = checks.allSatisfy(\.0)
        return "\(model) \(pass ? "PASSES" : "DOES NOT PASS") as a replacement for one-step screen requests\n"
            + checks.map { "  \($0.0 ? "yes" : "NO ") \($0.1)" }.joined(separator: "\n")
    }
}
