import SwiftUI
import AVFoundation
import SallyCore

private let violet = Color(red: 0.34, green: 0.25, blue: 0.84)
private let ink = Color(red: 0.095, green: 0.09, blue: 0.18)
private let muted = Color(red: 0.37, green: 0.37, blue: 0.46)

enum SetupPage: String, CaseIterable {
    case setup = "Setup", commands = "Commands", profile = "Context", workflows = "Workflows", rules = "Approvals"
    var title: String {
        switch self {
        case .setup: "Your Mac, by voice"
        case .commands: "Say it out loud"
        case .profile: "My context"
        case .workflows: "Voice workflows"
        case .rules: "When Sally asks"
        }
    }
    var subtitle: String {
        switch self {
        case .setup: "Press ⌃ ⇧ Space to start or stop listening."
        case .commands: "Speak commands directly while listening."
        case .profile: "Say “Enter my name” in a focused field."
        case .workflows: "One phrase runs your saved steps in order."
        case .rules: "Choose which actions need confirmation."
        }
    }
}

struct SetupView: View {
    @ObservedObject var model: LocalModel
    @State var page: SetupPage
    @State private var example = ""
    let keysReady: Bool
    let voice: () -> Void
    let type: () -> Void
    let learn: () -> Void
    let practice: () -> Void

    @AppStorage("liveWindow") private var liveWindow = true
    @State private var mic = AVCaptureDevice.authorizationStatus(for: .audio)
    @State private var screen = CGPreflightScreenCaptureAccess()
    @State private var access = AXIsProcessTrusted()

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 38, height: 38).padding(.leading, -4)
                Text("Sally").font(.system(size: 22, weight: .bold, design: .rounded)).tracking(-0.6)
                Spacer()
                Picker("Sally", selection: $page) {
                    ForEach(SetupPage.allCases, id: \.self) { item in
                        Text(item.rawValue).tag(item)
                    }
                }.labelsHidden().pickerStyle(.segmented).frame(width: 393)
            }
            ZStack(alignment: .leading) {
                Ribbon().frame(width: 245, height: 110).offset(x: 295, y: -6)
                VStack(alignment: .leading, spacing: 7) {
                    Text(page.title)
                        .font(.system(size: 31, weight: .bold)).tracking(-1)
                    Text(page.subtitle)
                        .font(.system(size: 14)).foregroundStyle(muted)
                }
            }.frame(height: 113)
            Group {
                switch page {
                case .setup: setup
                case .commands: examples
                case .profile: ProfileView()
                case .workflows: WorkflowEditor()
                case .rules: approvalRules
                }
            }
            .frame(width: 502, height: 290)
            .background(.white, in: RoundedRectangle(cornerRadius: 20))
            .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(ink.opacity(0.09)))
            .shadow(color: ink.opacity(0.035), radius: 10, y: 4)
            HStack {
                Image(systemName: "macwindow").foregroundStyle(violet)
                Button("Practice form", action: practice).buttonStyle(.plain).foregroundStyle(violet)
                Button("Copy My Workflow", systemImage: "record.circle", action: learn).buttonStyle(.plain).foregroundStyle(violet)
                Spacer()
                Toggle("Live window", isOn: $liveWindow)
                    .toggleStyle(.switch).controlSize(.small).disabled(!screen)
                    .help("Keep the active window and its text, plus visible app names and window positions, in memory while listening.")
            }.font(.system(size: 13, weight: .medium)).padding(.vertical, 20)
            HStack(spacing: 12) {
                Button(action: voice) { Label("Start listening", systemImage: "mic.fill").frame(maxWidth: .infinity) }
                    .buttonStyle(PrimaryStyle())
                Button(action: type) { Label("Type a command", systemImage: "keyboard").frame(maxWidth: .infinity) }
                    .buttonStyle(PrimaryStyle(secondary: true))
            }
            Text(keysReady ? "⌃ ⇧ Return to type   ·   “stop listening” or double Esc"
                 : "A shortcut is in use. Start Sally from the menu bar instead.")
                .font(.system(size: 12)).foregroundStyle(muted).frame(maxWidth: .infinity).padding(.top, 15)
        }
        .foregroundStyle(ink).tint(violet)
        .padding(.horizontal, 30).padding(.top, 37).padding(.bottom, 25)
        .background(LinearGradient(colors: [Color(red: 0.94, green: 0.935, blue: 1), Color(white: 0.978)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing))
        .environment(\.colorScheme, .light)
        .task {
            while !Task.isCancelled {
                mic = AVCaptureDevice.authorizationStatus(for: .audio)
                access = AXIsProcessTrusted()
                screen = CGPreflightScreenCaptureAccess()
                do { try await Task.sleep(for: .seconds(1)) } catch { return }
            }
        }
    }

    private var setup: some View {
        VStack(spacing: 0) {
            row("mic", "Microphone", "Transcribe speech on this Mac.", ok: mic == .authorized, button: "Allow") {
                if mic == .notDetermined {
                    Task { _ = await AVCaptureDevice.requestAccess(for: .audio) }
                } else { openPrivacy("Microphone") }
            }
            Divider().padding(.leading, 70)
            row("cursorarrow.click.2", "Accessibility", "Let Sally click, type and fill in fields.", ok: access, button: "Enable") {
                let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
                _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
                openPrivacy("Accessibility")
            }
            Divider().padding(.leading, 70)
            row("rectangle.dashed.badge.record", "Screen Recording", "Window controls and optional snapshots.", ok: screen, button: "Enable") {
                if !CGRequestScreenCaptureAccess() { openPrivacy("ScreenCapture") }
                screen = CGPreflightScreenCaptureAccess()
            }
            Divider().padding(.leading, 70)
            row("cpu", "Muse Glimmer 1.5", model.problem ?? modelStatus,
                ok: model.ready, button: model.problem == nil ? nil : "Retry", handler: model.start)
        }
    }

    private var modelStatus: String {
        guard model.ready else { return "Warming up in Ollama…" }
        return model.routerReady ? "Local Ollama · FunctionGemma ready" : "Local Ollama · Glimmer only"
    }

    private func row(_ icon: String, _ title: String, _ description: String, ok: Bool,
                     button: String?, handler: @escaping () -> Void) -> some View {
        HStack(spacing: 14) {
            Image(systemName: icon).font(.system(size: 17, weight: .medium))
                .foregroundStyle(violet).frame(width: 38, height: 38)
                .background(violet.opacity(0.075), in: RoundedRectangle(cornerRadius: 12))
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.system(size: 15, weight: .semibold))
                Text(description).font(.system(size: 12.5)).foregroundStyle(muted).lineLimit(2).help(description)
            }
            Spacer(minLength: 6)
            if ok {
                Label("Ready", systemImage: "checkmark.circle.fill")
                    .font(.system(size: 12, weight: .semibold)).foregroundStyle(Color(red: 0.03, green: 0.48, blue: 0.34))
            } else if let button {
                Button(button, action: handler).buttonStyle(.plain).font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(violet).frame(width: 76, height: 31)
                    .background(violet.opacity(0.09), in: Capsule()).accessibilityLabel(button + " " + title)
            } else { ProgressView().controlSize(.small).padding(.trailing, 14) }
        }.padding(.horizontal, 19).frame(maxHeight: .infinity)
    }

    private static let rules: [String] = {
        guard let url = Bundle.main.url(forResource: "Approvals", withExtension: "md"),
              let text = try? String(contentsOf: url, encoding: .utf8) else { return ["Couldn’t load approval rules."] }
        return Array(text.components(separatedBy: "\n\n").dropFirst())
    }()

    private var approvalRules: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                ApprovalSettings()
                Divider()
                Text("Default rules").font(.headline)
                ForEach(Self.rules, id: \.self) { paragraph in
                    let heading = paragraph.hasPrefix("## ")
                    Text(heading ? String(paragraph.dropFirst(3)) : paragraph)
                        .font(.system(size: heading ? 15 : 13, weight: heading ? .semibold : .regular))
                        .foregroundStyle(heading ? violet : ink).lineSpacing(3).textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }.frame(maxWidth: .infinity, alignment: .leading).padding(20)
        }
    }

    private var preview: [Action]? {
        let command = Commands.afterWake(example) ?? example
        if let flow = VoiceWorkflow.match(command) { return try? flow.actions() }
        return Commands.parseSpeech(command)
    }

    private var examples: some View {
        VStack(spacing: 0) {
            HStack {
                Image(systemName: "text.bubble").foregroundStyle(violet)
                TextField("Preview a phrase without running it…", text: $example)
                    .textFieldStyle(.plain).accessibilityLabel("Preview a spoken command")
                if !example.isEmpty {
                    Button { example = "" } label: { Image(systemName: "xmark.circle.fill") }
                        .buttonStyle(.plain).foregroundStyle(muted).accessibilityLabel("Clear preview")
                }
            }.padding(.horizontal, 20).frame(height: 46)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 13) {
                    if example.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        ForEach(Self.samples, id: \.0) { title, sample in
                            HStack(alignment: .top) {
                                Text(title).fontWeight(.semibold).foregroundStyle(violet).frame(width: 102, alignment: .leading)
                                Text(sample).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    } else if let control = RecentCommands.control(example) {
                        Text(control == .show ? "Show recent command summaries" : "Clear recent command summaries")
                            .fontWeight(.semibold).foregroundStyle(violet)
                        Text("Sally remembers up to five commands for two minutes. Stopping listening clears them.")
                    } else if let actions = preview {
                        Text(ActionPolicy.needsReview(actions, planned: false) ? "Review required" : "Direct command")
                            .fontWeight(.semibold).foregroundStyle(violet)
                        ForEach(Array(actions.enumerated()), id: \.offset) { index, action in
                            Text("\(index + 1).  " + Commands.describe(action)).textSelection(.enabled)
                            if case .input(_, let value) = action {
                                Text(value.map { "Text to insert  “" + $0 + "”" } ?? "Speak your text, then pause and say “done”.")
                                    .foregroundStyle(muted)
                            }
                        }
                    } else if model.routerReady, BrowserRequest(example) != nil {
                        Text("Browser request").fontWeight(.semibold).foregroundStyle(violet)
                        Text("With a browser active, Sally can check this phrase with FunctionGemma. Preview leaves both models idle.")
                    } else {
                        Text("No direct match").fontWeight(.semibold).foregroundStyle(violet)
                        Text("Sally can work toward a goal one step at a time with local Glimmer. Check each review and say “cancel” to stop.")
                    }
                }.font(.system(size: 13.5)).frame(maxWidth: .infinity, alignment: .leading).padding(20)
            }
        }
    }

    private static let samples = [
        ("Recent actions", "“Show recent commands”   ·   “Clear recent commands”"),
        ("Follow-ups", "“Highlight the second paragraph” then “Now the next one”"),
        ("My context", "“Enter my name”   ·   “Enter my email into the email field”"),
        ("Telegram", "“Write in Telegram I’ll be there soon” drafts in the open chat without sending."),
        ("Spotify", "“Open my gym playlist on Spotify” with the playlist visible in Your Library   ·   “Play track number 3”"),
        ("Playback", "“Play video”   ·   “Pause the video”   ·   “Resume playback”"),
        ("App navigation", "“Go back”   ·   “Go forward”   ·   “Take me back one screen”"),
        ("Multiple steps", "“Open Chrome, go to Techmeme, then click the first main link”"),
        ("Switch apps", "“Open Safari”   ·   “Switch to Chrome”"),
        ("Windows", "“Switch to the Downloads window”   ·   “Click Preview in the window on the right”"),
        ("Nearby controls", "“Click the button below Preview”   ·   “The one underneath that” within 15 seconds of a click"),
        ("Icons", "“Click the gear in the toolbar”   ·   “Click the magnifying glass”"),
        ("Browse", "“Visit example dot com”   ·   “Scroll down”"),
        ("Find a tab", "“Find my X.com tab in Chrome”   ·   “Switch to the second YouTube tab”"),
        ("Tabs", "“Close this tab”   ·   “Reopen the last closed tab”"),
        ("FunctionGemma", "In a browser, try “I need a fresh browser tab” or “Would you zoom the page in a little”."),
        ("Browser Find", "“Search this page for price”"),
        ("Link actions", "“Copy the second link address” · “Open the first article in a background tab”"),
        ("Folders", "“Open my Downloads folder”"),
        ("Replace text", "“Replace the second Tuesday with Friday”"),
        ("Edit address", "“Replace au with uk in the address bar”"),
        ("Web search", "“Search for the best decision models”"),
        ("Site search", "“Search this site for local AI”"),
        ("Long text", "Say “Start dictation”. Speak several sentences, then pause and say “done” to insert or “cancel” to discard."),
        ("Input box", "“Enter blue shoes into the input box” or “Enter this into the input box” then speak and say “done” separately."),
        ("Username", "“Fill username with sam underscore lee”"),
        ("Adaptive tasks", "“Fill my name and email without submitting”   ·   “Find and click Leaderboards”   ·   “Check the Notifications checkbox”"),
        ("Enter", "“Press Enter on the input box” runs immediately in a focused editable field."),
        ("Fill a form", "“Fill email with sam at example dot com”"),
        ("Dictate", "“Next field”   ·   “Type a quick note for me”"),
        ("Mac controls", "“Volume up”   ·   “Set volume to 40%”   ·   “Mute”"),
        ("Settings", "“Open Wi-Fi settings”   ·   “Turn Bluetooth off”"),
        ("Dialogs", "“Press Cancel on that notification”   ·   “Cancel” by itself stops Sally’s current command."),
        ("Notifications", "“What does that notification say?”   ·   “Close the Settings notification”"),
        ("Cursor", "“Click the link where my cursor is”   ·   “What am I pointing at?”"),
        ("Page text", "“Highlight the first paragraph”   ·   “Select the second paragraph on this page”   ·   “Copy the paragraph at the top”"),
        ("Page controls", "“Click the Pricing tab”   ·   “Tap the button that says Learn more”   ·   “Click Preview at the bottom”"),
        ("Which one?", "When Sally asks, reply “the one in the sidebar”, “the second one” or “next to Invoice” within 12 seconds."),
        ("Windows", "“Switch apps”   ·   “Minimize this window”   ·   “Open Spotlight”"),
        ("Web links", "“Click the second link” uses story numbers or main headlines. After scrolling, try “Click the second visible link”."),
        ("Authors", "“Click the tweet by Marc”   ·   “Open the article by Satya”"),
        ("Controls", "“Click preview”   ·   “Focus city”"),
        ("Select", "“Highlight the last three words”   ·   “Select this sentence”   ·   “Highlight blue shoes”"),
        ("Edit", "“Select all and copy it”   ·   “Cut that”   ·   “Paste here”   ·   “Undo that”"),
        ("Displays", "“Move this window to the other screen”   ·   “Resize it to 75%”   ·   “Make this window bigger”"),
        ("Full screen", "“Make that Chrome browser full screen”   ·   “Exit full screen”"),
        ("Window layout", "“Snap this window to the left”   ·   “Center this window”   ·   “Maximize this window”"),
        ("Finder", "“Show the latest PDF in Downloads”   ·   “Create a folder called Projects in Documents”"),
        ("Named controls", "“Hover over Preview”   ·   “Right click Inbox”   ·   “Drag Card to Tray”"),
        ("App menus", "“Choose Export from the File menu”"),
        ("Keyboard", "“Press command shift T”   ·   “Undo”"),
        ("Use the grid", "“Show grid”   ·   “Click the link in grid 20”   ·   “Zoom 14”   ·   “Click 7”"),
        ("Mouse", "“Click where the mouse is”   ·   “Right click”   ·   “Drag 7 to 12” on the grid"),
        ("Multi-step goals", "“Put Perth as my city and show me the preview”   ·   “Open Safari and find the latest news about Perth”"),
        ("Ask Glimmer", "“Use Sam Rivera and sam at example dot org as the contact details”"),
        ("Visual help", "“Describe my whole screen” checks the display under the pointer once. Say “Describe the other screen” or “What’s open on my external monitor?” to choose a display."),
        ("Review", "“confirm” runs the preview. “cancel” dismisses it. Check the target before confirming."),
        ("Finish", "“stop listening”   ·   Double Escape")
    ]

    private func openPrivacy(_ service: String) {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_\(service)") {
            NSWorkspace.shared.open(url)
        }
    }
}

private struct PrimaryStyle: ButtonStyle {
    var secondary = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size: 14, weight: .semibold))
            .foregroundStyle(secondary ? ink : Color.white)
            .frame(height: 46).background(secondary ? .white : violet, in: Capsule())
            .overlay(Capsule().strokeBorder(ink.opacity(0.1)))
            .contentShape(Capsule()).opacity(configuration.isPressed ? 0.7 : 1)
    }
}

private struct Ribbon: View {
    var body: some View {
        Canvas { context, size in
            let gradient = Gradient(colors: [violet.opacity(0), violet, Color.purple, .blue, violet.opacity(0)])
            for i in 0...35 {
                let t = Double(i) / 35
                var path = Path()
                for j in 0...168 {
                    let u = Double(j) / 168
                    let envelope = sin(u * .pi)
                    let y = 0.5 + envelope * (0.28 * sin(10 * u + t * 3.5) + 0.31 * (t - 0.5))
                    let point = CGPoint(x: u * size.width, y: y * size.height)
                    if j == 0 { path.move(to: point) } else { path.addLine(to: point) }
                }
                context.stroke(path, with: .linearGradient(gradient, startPoint: .zero,
                    endPoint: .init(x: size.width, y: 0)), lineWidth: 0.7)
            }
        }.accessibilityHidden(true).allowsHitTesting(false)
    }
}

private struct ProfileView: View {
    @AppStorage(VoiceWorkflow.contextKey) private var notes = ""
    private enum Section { case details, notes, websites }
    @State private var section = Section.details
    @AppStorage(GuardianEdition.preference) private var edition = GuardianEdition.automatic
    @State private var fields = Dictionary(uniqueKeysWithValues: ProfileKey.allCases.map {
        ($0, UserDefaults.standard.string(forKey: $0.preference) ?? "")
    })

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Picker("Context", selection: $section) {
                Text("Personal details").tag(Section.details)
                Text("Free-text notes").tag(Section.notes)
                Text("Websites").tag(Section.websites)
            }.labelsHidden().pickerStyle(.segmented)
            if section == .websites {
                Picker("Guardian edition", selection: $edition) {
                    Text("Website default").tag(GuardianEdition.automatic)
                    Text("United Kingdom").tag(GuardianEdition.uk)
                    Text("Australia").tag(GuardianEdition.australia)
                    Text("United States").tag(GuardianEdition.us)
                    Text("International").tag(GuardianEdition.international)
                }
                Text("Applies when you say “open the Guardian”. A specific edition or web address always takes priority. Saved on this Mac.")
                    .foregroundStyle(muted).fixedSize(horizontal: false, vertical: true)
            } else if section == .notes {
                Text("Shared with local Glimmer for requests it interprets. Add preferences or useful background. Leave out passwords and secrets.")
                    .foregroundStyle(muted).fixedSize(horizontal: false, vertical: true)
                TextEditor(text: $notes).font(.body).padding(6).frame(height: 135)
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(violet.opacity(0.25)))
                    .accessibilityLabel("Free-text context")
                    .onChange(of: notes) { _, value in if value.count > 2000 { notes = String(value.prefix(2000)) } }
                HStack {
                    Text("Saved locally · \(notes.count)/2000").foregroundStyle(muted)
                    Spacer()
                    Button("Clear notes") { notes = "" }.buttonStyle(.plain).foregroundStyle(violet)
                }
            } else {
                details
            }
        }.font(.system(size: 13)).padding(.horizontal, 20)
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Saved automatically in local preferences. Leave fields blank to omit them. Anyone who can speak to Sally can use these details.")
                .font(.system(size: 12.5)).foregroundStyle(muted).fixedSize(horizontal: false, vertical: true)
            ForEach(ProfileKey.allCases, id: \.self) { key in
                HStack {
                    Text(key.rawValue).frame(width: 90, alignment: .leading)
                    TextField("Optional", text: Binding(get: { fields[key] ?? "" }, set: { save($0, key: key) }))
                        .textFieldStyle(.roundedBorder).accessibilityLabel(key.rawValue)
                }
            }
            HStack {
                Text("Use “dictate my name” for the literal words.").foregroundStyle(muted)
                Spacer()
                Button("Clear details") { for key in ProfileKey.allCases { save("", key: key) } }
                    .buttonStyle(.plain).foregroundStyle(violet)
            }.font(.system(size: 12))
        }
    }

    private func save(_ text: String, key: ProfileKey) {
        let value = String(text.prefix(128))
        fields[key] = value
        if value.isEmpty { UserDefaults.standard.removeObject(forKey: key.preference) }
        else { UserDefaults.standard.set(value, forKey: key.preference) }
    }
}

private struct ApprovalSettings: View {
    @AppStorage(CookiePolicy.key) private var cookies = CookiePolicy.ask
    @State private var disabled = Set(UserDefaults.standard.stringArray(forKey: ActionPolicy.preference) ?? [])

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Ask before running").font(.headline)
                Spacer()
                Button("Restore defaults") { update([]); cookies = .ask }.disabled(disabled.isEmpty && cookies == .ask)
            }
            Text("Off lets a command run immediately. Any other matching rule still applies. Nearby speech can trigger actions.")
                .foregroundStyle(muted).fixedSize(horizontal: false, vertical: true)
            Picker("Cookie banners", selection: $cookies) {
                Text("Ask me").tag(CookiePolicy.ask)
                Text("Prefer necessary only, otherwise accept").tag(CookiePolicy.preferNecessary)
                Text("Accept cookies").tag(CookiePolicy.accept)
            }
            Text("When you ask to close a cookie banner, Sally tries Close first. If there’s no close button, this choice applies across sites. Accepting may allow tracking.")
                .foregroundStyle(muted).fixedSize(horizontal: false, vertical: true)
            Divider()
            ForEach(ActionPolicy.groups, id: \.self) { rule in row(rule) }
            Divider()
            Text("Click labels").font(.headline)
            Text("Match whole words or phrases in a control’s name.").foregroundStyle(muted)
            ForEach(ActionPolicy.clickWords, id: \.self) { word in row(word) }
        }.font(.system(size: 13))
    }

    private func row(_ rule: String) -> some View {
        let title = rule.prefix(1).uppercased() + rule.dropFirst()
        return HStack {
            Text(title)
            Spacer()
            Toggle(title, isOn: Binding(
                get: { !disabled.contains(rule) },
                set: { enabled in update(enabled ? disabled.subtracting([rule]) : disabled.union([rule])) }
            )).labelsHidden().toggleStyle(.switch).controlSize(.small)
        }
    }

    private func update(_ rules: Set<String>) {
        disabled = rules
        UserDefaults.standard.set(rules.sorted(), forKey: ActionPolicy.preference)
    }
}

private struct WorkflowEditor: View {
    @State private var flows = VoiceWorkflow.load()
    @State private var draft = VoiceWorkflow()
    @State private var status = ""
    @State private var deleting = false

    private var existing: Bool { flows.contains { $0.id == draft.id } }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Menu(existing ? draft.phrase : "Saved phrases (\(flows.count))") {
                    ForEach(flows) { flow in Button(flow.phrase) { select(flow) } }
                }.disabled(flows.isEmpty).frame(maxWidth: 220)
                Spacer()
                Button("New") { select(VoiceWorkflow()) }
                Button("Delete") { deleting = true }.disabled(!existing)
                    .confirmationDialog("Delete this workflow?", isPresented: $deleting) {
                        Button("Delete", role: .destructive) { persist(remove: true) }
                    }
            }
            TextField("When I say…   e.g. Morning briefing", text: $draft.phrase)
                .accessibilityLabel("Trigger phrase").textFieldStyle(.roundedBorder)
            Text("One direct command per line · Up to 12 actions · Stored locally")
                .font(.caption).foregroundStyle(muted)
            TextEditor(text: $draft.steps).font(.system(size: 13)).padding(5).frame(height: 83)
                .overlay(RoundedRectangle(cornerRadius: 7).stroke(violet.opacity(0.24)))
                .accessibilityLabel("Workflow commands")
            HStack {
                Button("Use example") { select(VoiceWorkflow(phrase: "Morning briefing", steps: "Open Chrome\nNew tab\nGo to Techmeme")) }
                    .buttonStyle(.plain).foregroundStyle(violet)
                Spacer()
                Button("Save workflow") { persist(remove: false) }.buttonStyle(.borderedProminent)
            }
            Text(status.isEmpty ? preview : status).font(.caption).foregroundStyle(muted)
                .lineLimit(2, reservesSpace: true).help(status.isEmpty ? preview : status)
        }.font(.system(size: 13)).padding(.horizontal, 18)
            .onChange(of: draft) { old, new in if old.id == new.id { status = "" } }
    }

    private var preview: String {
        guard !draft.steps.isEmpty else { return "Say the exact saved phrase while listening. Try the example to get started." }
        do {
            let actions = try draft.actions()
            let rules = ActionPolicy.rules(actions, planned: false)
                .subtracting(UserDefaults.standard.stringArray(forKey: ActionPolicy.preference) ?? [])
            let mode = rules.isEmpty ? "Direct" : "Review · " + rules.sorted().joined(separator: ", ")
            return mode + " — " + actions.map(Commands.describe).joined(separator: " → ")
        } catch { return error.localizedDescription }
    }

    private func select(_ flow: VoiceWorkflow) {
        draft = flow
        status = ""
    }

    private func persist(remove: Bool) {
        var next = VoiceWorkflow.load().filter { $0.id != draft.id }
        if !remove { next.append(draft) }
        do {
            try VoiceWorkflow.save(next)
            flows = next
            if remove { select(VoiceWorkflow()) }
            status = remove ? "Deleted." : "Saved. Say “" + draft.phrase + "” while listening."
        } catch { status = error.localizedDescription }
    }
}
