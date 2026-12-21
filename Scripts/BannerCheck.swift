import AppKit
import SallyCore

/// Opt-in live check. Only the newly generated, uniquely named test banner may be dismissed.
@main struct BannerCheck {
    static func main() async {
        _ = NSApplication.shared
        do { try await check() }
        catch { print(error.localizedDescription); exit(1) }
    }

    @MainActor static func check() async throws {
        let label = "Sally test " + String(UUID().uuidString.prefix(8))
        let question = "Read the " + label + " notification"
        let followUp = "close it"
        guard VoiceWorkflow.match(question) == nil, VoiceWorkflow.match(followUp) == nil else {
            throw SallyError("A saved workflow overrides the test phrase.")
        }
        let session = Session()
        let fixture = Process()
        fixture.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        fixture.arguments = ["-e", "display notification \"Local test of banner targeting\" with title \"\(label)\""]
        try fixture.run()
        fixture.waitUntilExit()
        let controls = try NotificationControls()
        let before = NSWorkspace.shared.frontmostApplication?.processIdentifier
        let deadline = ContinuousClock.now + .seconds(4)
        var lastError = "Test banner didn’t appear."
        while ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(100))
            let banner: VisibleBanner
            do { banner = try await controls.read(label) }
            catch { lastError = error.localizedDescription; continue }
            guard banner.text.contains(label), banner.text.contains("Local test of banner targeting"),
                  Commands.parseSpeech("close the " + label + " notification") == [.dismissNotification(label.lowercased())] else {
                throw SallyError("Unexpected test banner or command.")
            }
            let corner = try await controls.upperRightBanner()
            print("Upper-right banner on pointer display matched", corner?.id == banner.id)
            do {
                _ = try await controls.dismiss(label, id: "nonexistent-" + banner.id)
                fatalError("Dismissed a stale notification")
            } catch is SallyError { }
            try await Task.sleep(for: .milliseconds(550))
            let start = ContinuousClock.now
            session.handleTyped(question)
            try await verify(session, contains: label)
            print("Read within", ContinuousClock.now - start)
            guard try await controls.read(label) == banner else { throw SallyError("Test banner changed.") }
            let close = ContinuousClock.now
            session.handleTyped(followUp)
            try await verify(session, contains: "dismissed")
            guard before == NSWorkspace.shared.frontmostApplication?.processIdentifier,
                  (try? await controls.read(label)) == nil else {
                throw SallyError("Focus changed or the banner is still visible.")
            }
            print("PASS follow-up dismissed the unique test banner, unchanged foreground app", ContinuousClock.now - close)
            return
        }
        throw SallyError(lastError)
    }

    @MainActor private static func verify(_ session: Session, contains expected: String) async throws {
        for _ in 0..<80 {
            if case .message(let title, let text, let failed) = session.phase {
                guard title.hasPrefix("Notification Center"), !failed, text.contains(expected) else {
                    throw SallyError("Unexpected result for the test notification.")
                }
                return
            }
            try await Task.sleep(for: .milliseconds(25))
        }
        throw SallyError("Timed out waiting for the notification command.")
    }
}
