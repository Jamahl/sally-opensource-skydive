import AppKit
import SallyCore

extension Target {
    func verifiedHit(at location: CGPoint) async throws -> VisibleControl? {
        let controls = MacControls(pid: pid, expected: identity)
        let window = try controls.windowIdentity()
        guard let hit = controls.atPoint(location, systemWide: true),
              asElement(hit.element.read("AXWindow")) == window.element else { return nil }
        return hit
    }

    func pressIcon(_ lookup: IconLookup) async throws -> ClickAnchor {
        guard CGPreflightScreenCaptureAccess() else { throw lookup }
        let bounds = try await frame()
        let controls = MacControls(pid: pid, expected: identity)
        let index = try lookup.match(await LiveWindow.pixels(self, frame: bounds), frame: bounds)
        let state = try controls.scan(in: controls.windowIdentity(), useCache: false)
        guard try lookup.match(await LiveWindow.pixels(self, frame: bounds), frame: bounds) == index else {
            throw ControlError("The symbol changed. Name it again.")
        }
        return try controls.pressIcon(lookup, index: index, state: state) {
            try Self.validateClick($0, requested: lookup.request.name)
        }
    }

    func previewHit(_ lines: [(text: String, frame: CGRect)], name: String) async throws -> VisibleControl? {
        let requested = ControlLabel.requestedLabel(name)
        let exact = lines.filter { ControlLabel.printedMatch($0.text, requested: requested) }
        guard exact.count == 1 else { return nil }
        let controls = MacControls(pid: pid, expected: identity)
        let hits = try controls.visibleControls(at: exact, named: name)
        guard hits.count == 1, let hit = hits.first, hit.matchesCurrentCaption(requested) else { return nil }
        return hit
    }

    func visualCandidates(image: Data, frame: CGRect, name: String?) async throws -> [VisibleControl] {
        var lines = try ScreenLayout.recognizedLines(image: image, frame: frame)
        if let requested = name.map(ControlLabel.requestedLabel),
           !lines.contains(where: { ControlLabel.printedMatch($0.text, requested: requested) }) {
            // The fast recognizer can drop short, small captions entirely.
            try Task.checkCancellation()
            let detailed = try ScreenLayout.recognizedLines(image: image, frame: frame, accurate: true)
            if detailed.contains(where: { ControlLabel.printedMatch($0.text, requested: requested) }) {
                lines = detailed
            }
        }
        try Task.checkCancellation()
        return try MacControls(pid: pid, expected: identity).visibleControls(at: lines, named: name)
    }

    func resolveField(_ name: String, text: String?, image: Data, frame: CGRect) async throws {
        let lines = try ScreenLayout.textLines(image: image, frame: frame)
        try MacControls(pid: pid, expected: identity).resolveField(name, text: text, lines: lines)
    }

    func press(_ control: VisibleControl) async throws {
        try MacControls(pid: pid, expected: identity).pressVerified(control)
    }
}
