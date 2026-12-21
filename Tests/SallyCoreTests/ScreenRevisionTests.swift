import Testing
import Foundation
@testable import SallyCore

struct ScreenRevisionTests {
    @Test func reuseOnlyWhileUnchanged() {
        let first = ContinuousClock.now
        var view = ScreenRevision()
        view.observe(at:first, unchanged:false)
        let previous = view.generation
        #expect(!view.stable)
        view.observe(at:first + .milliseconds(350), unchanged:true)
        #expect(view.stable)
        #expect(view.accepts(previous, now:first + .milliseconds(800)))
        #expect(!view.accepts(previous, now:first + .milliseconds(1010)))
        view.observe(at:first + .milliseconds(1100), unchanged:false)
        #expect(!view.accepts(previous, now:first + .milliseconds(1120)))
        #expect(view.predatesCurrentView(first + .milliseconds(900)))
        #expect(!view.predatesCurrentView(first + .milliseconds(1120)))
        let pending = view.generation
        view.invalidate()
        #expect(!view.accepts(pending, now:first + .milliseconds(1140)))
        #expect(!view.stable)
    }
}
