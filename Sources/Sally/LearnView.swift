import SwiftUI
import AVFoundation
import SallyCore

struct LearnBar: View {
    @ObservedObject var learn: LearnSession
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: learn.state == .recording ? "record.circle.fill" : "pause.circle")
                .foregroundStyle(learn.state == .recording ? .red : .orange).font(.title2)
            VStack(alignment: .leading) {
                Text("Copy My Workflow  ·  " + String(format: "%02d:%02d", learn.elapsed/60, learn.elapsed%60))
                    .font(.headline.monospacedDigit())
                Text(learn.state == .starting ? "Preparing recorder…" :
                        learn.state == .paused ? learn.message :
                        learn.preview.isEmpty ? "Recording  ·  \(learn.count) events" : learn.preview)
                    .font(.callout).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            Button(learn.state == .paused ? "Resume" : "Pause") {
                if learn.state == .paused { learn.begin() } else { learn.pause() }
            }.disabled(learn.state == .starting)
            Button("Stop") { learn.stop() }.buttonStyle(.borderedProminent).tint(.red)
        }.padding(.horizontal, 16).frame(width: 460, height: 64)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18))
    }
}

struct LearnView: View {
    @ObservedObject var learn: LearnSession
    let listen: () -> Void
    @State private var examples = false
    @AppStorage(ToolMemory.enabledKey) private var preferences = true
    @State private var selected: UUID?
    @State private var deleting = false
    @State private var player: AVAudioPlayer?
    @State private var confirmWorkflow = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Label("Copy My Workflow", systemImage: "record.circle").font(.title.bold())
                Spacer()
                if learn.state == .review {
                    Picker("Review", selection: $examples) {
                        Text("Workflow").tag(false)
                        Text("Recording").tag(true)
                    }.pickerStyle(.segmented).labelsHidden().frame(width: 225)
                } else {
                    Button("Saved recordings", systemImage: "folder") {
                        do {
                            try FileManager.default.createDirectory(at: LearnSession.directory, withIntermediateDirectories: true)
                            NSWorkspace.shared.open(LearnSession.directory)
                        } catch { learn.message = error.localizedDescription }
                    }
                }
            }
            if learn.state == .review {
                if examples { review } else { workflow }
            } else {
                Text("Record a task and name it").font(.title2.bold())
                Text("Start recording, switch to your app and perform the steps. Stop from the floating bar, review the commands and save a phrase like “Morning briefing”.")
                GroupBox {
                    VStack(alignment: .leading, spacing: 10) {
                        Label("App switches, labelled clicks, scroll direction and common shortcuts", systemImage: "checkmark.circle")
                        Text("Typed characters stay private. Add any text you want to replay during review. Pause before handling sensitive information.").foregroundStyle(.secondary)
                        Divider()
                        Toggle("Include screen snapshots", isOn: $learn.snapshots)
                        Toggle("Transcribe my narration", isOn: $learn.narrate)
                        if learn.narrate { Toggle("Keep voice clips with examples", isOn: $learn.audio) }
                        Text("Optional snapshots may show other windows. Audio clips last up to 20 seconds per utterance. Voice commands pause while recording.")
                            .font(.caption).foregroundStyle(.secondary)
                    }.padding(8).frame(maxWidth: .infinity, alignment: .leading)
                }
                HStack {
                    Toggle("Remember successful tools by app and task", isOn: $preferences)
                    Spacer()
                    Button("Forget preferences") { ToolMemory.reset(); learn.message = "Tool preferences cleared." }
                }
                Text("Tool preferences store local counts. They never trigger actions.").font(.caption).foregroundStyle(.secondary)
                Spacer(minLength: 0)
                HStack {
                    Text(learn.message).foregroundStyle(.secondary).lineLimit(2)
                    Spacer()
                    Button("Start listening", action: listen)
                    Button("Start recording", systemImage: "record.circle") {
                        examples = false
                        learn.begin()
                    }.buttonStyle(.borderedProminent).controlSize(.large).disabled(learn.active)
                }
            }
        }
        .padding(24).frame(width: 780, height: 565).tint(.indigo)
        .onChange(of: examples) { player?.stop() }
        .onChange(of: selected) { player?.stop() }
        .onDisappear { player?.stop() }
    }

    @ViewBuilder private var workflow: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("When I say").font(.headline)
            TextField("Morning briefing", text: $learn.draft.phrase)
                .textFieldStyle(.roundedBorder).controlSize(.large).accessibilityLabel("Trigger phrase")
        }
        HStack(alignment: .top, spacing: 20) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Commands to replay").font(.headline)
                TextEditor(text: $learn.draft.steps).font(.body.monospaced()).padding(6)
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(.quaternary))
                    .accessibilityLabel("Recorded commands")
                Text("One command per line, up to 12 actions. Replace or remove every ⚠ line.").font(.caption).foregroundStyle(.secondary)
            }
            VStack(alignment: .leading, spacing: 8) {
                Text("Preview").font(.headline)
                ScrollView {
                    if let actions = try? learn.draft.actions() {
                        VStack(alignment: .leading, spacing: 10) {
                            ForEach(Array(actions.enumerated()), id: \.offset) { index, action in
                                HStack(alignment: .firstTextBaseline) {
                                    Text(String(index + 1)).monospacedDigit().foregroundStyle(.secondary)
                                    Text(Commands.describe(action))
                                }
                            }
                        }.frame(maxWidth: .infinity, alignment: .leading)
                    } else {
                        Text(validationError).foregroundStyle(.orange).frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                Text("Sally finds controls by name each time. Normal approval rules apply.").font(.caption).foregroundStyle(.secondary)
            }.frame(width: 275)
        }
        Text(learn.message.isEmpty ? "Save keeps only the phrase and commands on this Mac. Unsaved recordings are discarded." : learn.message)
            .foregroundStyle(.secondary).lineLimit(2)
        HStack {
            discardButton
            Spacer()
            Button("Save workflow") { player?.stop(); learn.saveWorkflow() }
                .buttonStyle(.borderedProminent).controlSize(.large)
                .disabled(learn.draft.phrase.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !validationError.isEmpty)
        }
        .onChange(of: learn.draft) { if learn.state == .review { learn.message = "" } }
    }

    private var validationError: String {
        do { _ = try learn.draft.actions(); return "" }
        catch { return error.localizedDescription }
    }

    private var discardButton: some View {
        Button("Discard recording", role: .destructive) { deleting = true }
            .confirmationDialog("Discard the recording and unsaved workflow?", isPresented: $deleting) {
                Button("Discard", role: .destructive) { player?.stop(); learn.discard() }
            }
    }

    @ViewBuilder private var review: some View {
        HStack(alignment: .top, spacing: 16) {
            List(learn.rows, selection: $selected) { row in
                VStack(alignment: .leading, spacing: 3) {
                    Text(row.intention.isEmpty ? row.steps.first?.kind ?? "Example" : row.intention).lineLimit(2)
                    Text("\(Int(row.seconds))s  ·  \(row.app)  ·  \(row.steps.count) events").font(.caption).foregroundStyle(.secondary)
                }.padding(.vertical, 3).tag(row.id)
            }.frame(width: 225)
            if let item = learn.rows.first(where: { $0.id == selected }) {
                ScrollView {
                    editor(Binding(get: { learn.rows.first(where: { $0.id == item.id }) ?? item },
                                   set: { updated in
                        if let i = learn.rows.firstIndex(where: { $0.id == item.id }) { learn.rows[i] = updated }
                    }))
                }.id(item.id)
            } else {
                ContentUnavailableView("No selection", systemImage: "waveform",
                    description: Text(learn.rows.isEmpty ? "No examples captured. Discard to start again." : "Select an example to review it."))
            }
        }.onAppear { selected = learn.rows.first?.id }
        Text(learn.message).font(.callout).foregroundStyle(.secondary).lineLimit(2)
        HStack {
            discardButton
            Spacer()
            Text("Examples are saved separately from the workflow.").font(.caption).foregroundStyle(.secondary)
            Button("Save \(learn.rows.count) examples locally") {
                player?.stop()
                learn.saveExamples()
            }.buttonStyle(.borderedProminent).disabled(learn.rows.isEmpty)
        }
    }

    private func editor(_ row: Binding<Lesson>) -> some View {
        let item = row.wrappedValue
        return VStack(alignment: .leading, spacing: 10) {
            Text("What you meant").font(.headline)
            TextField("Describe this demonstration", text: row.intention, axis: .vertical).textFieldStyle(.roundedBorder)
            if !item.heard.isEmpty { Text("Heard   " + item.heard).textSelection(.enabled) }
            if !item.preview.isEmpty && item.preview != item.heard { Text("Preview   " + item.preview).foregroundStyle(.secondary) }
            if let clip = learn.asset(item.microphone) {
                HStack {
                    Button("Play voice clip", systemImage: "play.fill") {
                        do { player = try AVAudioPlayer(data: clip); player?.play() }
                        catch { learn.message = error.localizedDescription }
                    }
                    Button("Remove audio") { player?.stop(); row.microphone.wrappedValue = nil }
                }
            }
            if let data = learn.asset(item.screenshot), let image = NSImage(data: data) {
                Image(nsImage: image).resizable().scaledToFit().frame(maxHeight: 240)
                Button("Remove snapshot") { row.screenshot.wrappedValue = nil }
            }
            Divider()
            Text("Observed actions").font(.headline)
            ForEach(Array(item.steps.enumerated()), id: \.offset) { _, event in
                Text([String(format: "%.1fs", event.seconds), event.app, event.kind, event.label,
                      event.point.map { "\(Int($0.x)), \(Int($0.y))" }].compactMap { $0 }.joined(separator: "  ·  "))
                    .font(.callout).textSelection(.enabled)
            }
            if item.steps.isEmpty { Text("Narration only").foregroundStyle(.secondary) }
            Text("Workflow steps · optional").font(.headline)
            TextEditor(text: row.commands).font(.body.monospaced()).frame(height: 65)
                .overlay(RoundedRectangle(cornerRadius: 5).stroke(.quaternary))
            Text("One command per line. Use the phrase above as the trigger. Review every step.").font(.caption).foregroundStyle(.secondary)
            HStack {
                Button("Create workflow…") { confirmWorkflow = true }
                    .disabled(item.intention.isEmpty || item.commands.isEmpty)
                    .confirmationDialog("Add “\(item.intention)” to Voice workflows?", isPresented: $confirmWorkflow) {
                        Button("Create workflow") {
                            do {
                                try VoiceWorkflow.save(VoiceWorkflow.load() + [item.workflow])
                                learn.message = "Workflow saved. It will be available when you start listening."
                            } catch { learn.message = error.localizedDescription }
                        }
                    } message: { Text(item.commands) }
                Spacer()
                Button("Remove example", role: .destructive) {
                    player?.stop()
                    learn.rows.removeAll { $0.id == item.id }
                    selected = learn.rows.first?.id
                }
            }
        }.frame(maxWidth: .infinity, alignment: .leading).padding(4)
    }
}
