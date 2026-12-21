// Read only. Check the installed app's real AX tree without raising it or changing playback.
// Compile after ScreenRegion, MacControls and AppCommand in a single Swift file.
import AppKit

guard AXIsProcessTrusted(),
      let running = NSRunningApplication.runningApplications(withBundleIdentifier: "com.westbridge.stremio5-mac").first else {
    print("Requires Accessibility and an open Stremio window.")
    exit(2)
}
let controls = MacControls(pid: running.processIdentifier)
guard let win = asElement(controls.app.read("AXFocusedWindow")) ??
        (controls.app.read("AXWindows") as? [AXUIElement])?.first else { exit(2) }
let window = WindowIdentity(element: win, title: nil, document: nil)
let start = DispatchTime.now().uptimeNanoseconds
let state = try controls.scan(in: window, useCache: false)
let operations = state.targets.compactMap { AppCommand.operation($0.label) }
let seconds = Double(DispatchTime.now().uptimeNanoseconds - start) / 1e6
let player = MacControls.isPlayer(state.pageURL)
print("Complete", state.complete, "player", player, "panels", state.panels.count, "operations", operations,
      "scan ms", seconds)
guard state.complete, player, operations.filter({ if case .playback = $0 { return true }; return false }).count == 1 else { exit(1) }
