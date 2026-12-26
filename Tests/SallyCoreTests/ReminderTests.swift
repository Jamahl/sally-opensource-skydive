import Foundation
import Testing
@testable import SallyCore

@Suite struct ReminderTests {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Australia/Perth")!
        return calendar
    }()
    private func time(_ month: Int, _ day: Int, _ hour: Int, _ minute: Int) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour, minute: minute))!
    }

    // Saturday 26 December 2026, 11:01 am.
    @Test(arguments: [
        ("washing | in two hours | in 2 hours", "2026-12-26 13:1", "washing"), ("stretch | in 90 minutes", "2026-12-26 12:31", "stretch"),
        ("water the plants | in 3 days", "2026-12-29", "water the plants"), ("call mum | at 5 | today 17:00", "2026-12-26 17:0", "call mum"),
        ("bins | tonight 20:00", "2026-12-26 20:0", "bins"), ("book the dentist | tomorrow", "2026-12-27", "book the dentist"),
        ("car service | next Friday 10:15", "2027-1-1 10:15", "car service"), ("parcel | saturday 16:00", "2026-12-26 16:0", "parcel"),
        ("parcel | Saturday 09:00", "2027-1-2 9:0", "parcel"), ("tablets | 09:00", "2026-12-27 9:0", "tablets"),
        ("pay rent | 2027-01-03 12:00", "2027-1-3 12:0", "pay rent"), ("timesheets | every monday 09:00", "2026-12-28 9:0 week", "timesheets"),
        ("vitamins | every day 07:00", "2026-12-27 7:0 day", "vitamins"), ("log my hours | every weekday 08:00", "2026-12-28 8:0 weekday", "log my hours"), ("buy milk", "", "buy milk"), ("day trip to Rottnest", "", "day trip to Rottnest")
    ])
    func understandsWhen(line: String, due: String, title: String) throws {
        let reminder = try Reminder(line, now: time(12, 26, 11, 1), calendar: calendar)
        let day = reminder.due.map { "\($0.year!)-\($0.month!)-\($0.day!)" } ?? ""
        let hour = reminder.due?.hour.map { " \($0):\(reminder.due!.minute!)" } ?? ""
        #expect(day + hour + (reminder.every.map { " " + $0.rawValue } ?? "") == due)
        #expect(reminder.title == title)
    }

    @Test func crossesMidnight() throws {
        let due = try Reminder("washing | in 2 hours", now: time(12, 31, 23, 15), calendar: calendar).due
        #expect(due?.year == 2027 && due?.month == 1 && due?.day == 1 && due?.hour == 1 && due?.minute == 15)
    }

    // “What reminders do I have today” once became a reminder called “today”.
    @Test(arguments: ["today", "tomorrow 09:00", "| at 5 | today 17:00", "x | today 10:00", "x | 2026-02-30 09:00", "x | today 25:00", "x | in 0 minutes", "x | 2025-01-01", "x | soon"])
    func refusesWhatCannotBeSet(line: String) {
        #expect(throws: SallyError.self) { try Reminder(line, now: time(12, 26, 11, 1), calendar: calendar) }
    }

    /// “Set a reminder to …” was once read as filling a field called “a reminder”, so it never reached Muse.
    @Test(arguments: ["Set a reminder to call mum in two hours.", "set me a reminder to wash the car", "Set up a reminder to open the garage", "Can you set an alarm to go off at six"])
    func newThingsAreNotFields(line: String) {
        #expect(Commands.parseSpeech(line) == nil)
        #expect(Commands.parseSpeech("set the city to Perth") == [.fill("city", "Perth")])
    }

    /// Muse once copied the word TEXT from her instructions.
    @Test func titleComesFromThePerson() throws {
        let request = GoalRequest(goal: "remind me to stretch", screen: GoalScene(app: "Notes", title: "", controls: []))
        #expect(throws: SallyError.self) { try request.move(for: GoalStep(.remind, value: "TEXT")) }
        #expect(try request.move(for: GoalStep(.remind, value: "stretch")).action == .remind(Reminder("stretch")))
    }

    @MainActor @Test func laterFailureStillSaysItWasSaved() async throws {
        let screen = GoalScene(app: "Notes", title: "", controls: [])
        var steps = [GoalStep(.remind, value: "washing")]
        await #expect {
            try await GoalLoop.run(GoalRequest(goal: "remind me about the washing", screen: screen), conversation: Conversation(screen: screen),
                refresh: { screen }, answer: { _ in "" }, decide: { _ in guard !steps.isEmpty else { throw SallyError("Too slow.") }; return steps.removeFirst() },
                perform: { _, _, _ in .observed(screen, "The reminder is set.") })
        } throws: { $0.localizedDescription == "Reminder set: washing. Then I had to stop. Too slow." }
    }

    /// The person must see the time that was saved, whatever Muse says about it, and get it only once.
    @MainActor @Test func reportsWhatWasSaved() async throws {
        let screen = GoalScene(app: "Notes", title: "", controls: [])
        var steps = [GoalStep(.remind, value: "washing | 2099-01-02 13:05"), GoalStep(.remind, value: "washing | 2099-01-02 13:05"), GoalStep(.done, value: "Set for 3 pm")]
        var saved = 0
        let result = try await GoalLoop.run(GoalRequest(goal: "remind me about the washing", screen: screen), conversation: Conversation(screen: screen),
            refresh: { screen }, answer: { _ in "" }, decide: { _ in steps.removeFirst() }, perform: { _, _, _ in saved += 1; return .observed(screen, "The reminder is set.") })
        #expect(saved == 1)
        #expect(result.message == "Reminder set: " + (try Reminder("washing | 2099-01-02 13:05").summary))
    }
}
