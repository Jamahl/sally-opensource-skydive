import Foundation

/// Revision identity belongs to one listening session. No pixels or captions escape the Mac adapter.
public struct ScreenRevision: Sendable {
    public private(set) var generation: UInt64 = 0
    public private(set) var stable = false
    private var capturedAt: ContinuousClock.Instant?
    private var beganAt: ContinuousClock.Instant?

    public init() {}

    public mutating func observe(at instant: ContinuousClock.Instant, unchanged: Bool) {
        stable = unchanged && capturedAt != nil
        if !stable {
            generation &+= 1
            beganAt = instant
        }
        capturedAt = instant
    }

    public mutating func invalidate() {
        generation &+= 1
        capturedAt = nil
        beganAt = nil
        stable = false
    }

    public func accepts(_ generation: UInt64, now: ContinuousClock.Instant = .now) -> Bool {
        guard self.generation == generation, let capturedAt else { return false }
        return now - capturedAt < .milliseconds(650)
    }

    public func predatesCurrentView(_ instant: ContinuousClock.Instant) -> Bool {
        beganAt.map { instant < $0 } ?? false
    }
}
