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
                Text("Learn Mode  ·  " + String(format: "%02d:%02d", learn.elapsed/60, learn.elapsed%60))
                    .font(.headline.monospacedDigit())
                Text(learn.state == .starting ? "Preparing microphone…" :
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
    @AppStorage(ToolMemory.enabledKey) private var preferences = true
    @State private var selected: UUID?
    @State private var deleting = false
    @State private var player: AVAudioPlayer?
    @State private var confirmWorkflow = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Label("Learn Mode", systemImage: "graduationcap.fill").font(.title.bold())
                Spacer()
                Button("Saved lessons", systemImage: "folder") {
                    do {
                        try FileManager.default.createDirectory(at: LearnSession.directory, withIntermediateDirectories: true)
                        NSWorkspace.shared.open(LearnSession.directory)
                    } catch { learn.message = error.localizedDescription }
                }
            }
            if learn.state == .review {
                review
            } else {
                HStack {
                    Toggle("Learn tool preferences from verified actions and saved examples", isOn: $preferences)
                    Button("Forget preferences") { ToolMemory.reset(); learn.message = "Tool preferences cleared." }
                }
                Text("Keeps app names and tool counts on this Mac. Examples guide future choices and never run automatically.")
                    .font(.caption).foregroundStyle(.secondary)
                Text("Show Sally how you work").font(.title2.bold())
                Text("Explain what you want and why, then do it on your Mac. Speak naturally as you go. Sally transcribes your voice and observes clicks, scrolling, app switches and common shortcuts. Voice commands stay off during recording.")
                GroupBox {
                    VStack(alignment: .leading, spacing: 12) {
                        Toggle("Include screen snapshots", isOn: $learn.snapshots)
                        Text("Samples the display under the pointer. Visible text, messages and other windows may appear.").foregroundStyle(.secondary)
                        Toggle("Keep voice clips with examples", isOn: $learn.audio)
                        Text("Keeps up to 20 seconds of mic audio per utterance for speech testing. Leave off for transcripts only.").foregroundStyle(.secondary)
                    }.padding(10).frame(maxWidth: .infinity, alignment: .leading)
                }
                Text("Pause before entering private information. Sally skips typed characters and pauses on detected secure fields. Review before saving locally. Nothing is uploaded.")
                    .font(.callout).foregroundStyle(.secondary)
                Spacer()
                HStack {
                    Text(learn.message).foregroundStyle(.secondary)
                    Spacer()
                    Button("Start recording", systemImage: "record.circle") { learn.begin() }
                        .buttonStyle(.borderedProminent).controlSize(.large).disabled(learn.active)
                }
            }
        }
        .padding(24).frame(width: 780, height: 565).tint(.indigo)
        .onChange(of: selected) { player?.stop() }
        .onDisappear { player?.stop() }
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
            Button("Discard session", role: .destructive) { deleting = true }
                .confirmationDialog("Discard this recording and its unsaved examples?", isPresented: $deleting) {
                    Button("Discard", role: .destructive) { player?.stop(); learn.discard() }
                }
            Spacer()
            Button("Save \(learn.rows.count) examples locally") {
                player?.stop()
                learn.save()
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
