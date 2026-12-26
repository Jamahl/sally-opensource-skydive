import EventKit
import SallyCore

@MainActor enum ReminderStore {
    /// macOS is asking the person for access. Their click on Allow must not count as taking over from Sally.
    private(set) static var asking = false

    static func add(_ reminder: Reminder) async throws {
        let store = EKEventStore()
        asking = EKEventStore.authorizationStatus(for: .reminder) == .notDetermined
        defer { asking = false }
        guard try await store.requestFullAccessToReminders() else {
            throw SallyError("Sally isn’t allowed to use Reminders. Turn it on in System Settings → Privacy & Security → Reminders.")
        }
        guard let list = store.defaultCalendarForNewReminders() else { throw SallyError("Reminders has no default list.") }
        try Task.checkCancellation()
        let item = EKReminder(eventStore: store)
        item.title = reminder.title
        item.calendar = list
        item.dueDateComponents = reminder.due
        if let due = reminder.due, due.hour != nil, let date = Calendar.current.date(from: due) { item.addAlarm(EKAlarm(absoluteDate: date)) }
        if let every = reminder.every {
            let frequency: EKRecurrenceFrequency = switch every { case .day: .daily; case .weekday, .week: .weekly; case .month: .monthly; case .year: .yearly }
            let days: [EKRecurrenceDayOfWeek]? = every == .weekday ? [EKWeekday.monday, .tuesday, .wednesday, .thursday, .friday].map { EKRecurrenceDayOfWeek($0) } : nil
            item.addRecurrenceRule(EKRecurrenceRule(recurrenceWith: frequency, interval: 1, daysOfTheWeek: days, daysOfTheMonth: nil, monthsOfTheYear: nil, weeksOfTheYear: nil, daysOfTheYear: nil, setPositions: nil, end: nil))
        }
        try store.save(item, commit: true)
        guard store.calendarItem(withIdentifier: item.calendarItemIdentifier) is EKReminder else {
            throw SallyError("The reminder couldn’t be verified. Check Reminders.")
        }
    }
}
