import Foundation

/// A new item for the person's default list in Reminders.
public struct Reminder: Equatable, Sendable {
    public enum Interval: String, Sendable { case day, weekday, week, month, year }

    public let title: String
    /// A day without an hour is an all-day reminder. Nil means no date was asked for.
    public private(set) var due: DateComponents?
    public private(set) var every: Interval?

    /// “ring Dana | at 10 to 6 | today 17:50”, or only “ring Dana”. The end may also be like “in 90 minutes”, “every friday 09:00” or “2026-12-26”.
    /// Muse writes the task and then the words she heard, because she gets the time wrong without working up to it.
    /// Those words are not used here.
    init(_ line: String, now: Date = .now, calendar: Calendar = .current) throws {
        let parts = line.split(separator: "|", omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) }
        title = parts[0]
        let when = parts.count > 1 ? parts.last!.lowercased() : ""
        guard !title.isEmpty, title.lowercased().wholeMatch(of: Self.day) == nil else {
            throw SallyError("Say what the reminder is about, like “remind call the bank | tomorrow at half past 5 | tomorrow 17:30”. To see reminders, open Reminders.")
        }
        if !when.isEmpty { (due, every) = try Self.date(when, now: now, calendar: calendar) }
    }

    private static let day = #/(next |this |on |every )?(today|tonight|tomorrow|day|weekday|week|month|year|(?:mon|tues|wednes|thurs|fri|satur|sun)day|\d{4}-\d{1,2}-\d{1,2})?(?: ?(\d{1,2}):(\d{2}))?/#

    /// Muse gets sums and weekdays wrong, so she repeats what was said and the calendar works it out.
    private static func date(_ when: String, now: Date, calendar: Calendar) throws -> (DateComponents, Interval?) {
        let missing = SallyError("That date or time does not exist.")
        if let match = when.wholeMatch(of: #/in (\d{1,4}) (minute|hour|day|week|month)s?/#) {
            let units: [Substring: Calendar.Component] = ["minute": .minute, "hour": .hour, "day": .day, "week": .weekOfYear, "month": .month]
            let unit = units[match.2]!
            guard let count = Int(match.1), count > 0, let date = calendar.date(byAdding: unit, value: count, to: now) else { throw missing }
            return (calendar.dateComponents(unit == .minute || unit == .hour ? [.year, .month, .day, .hour, .minute] : [.year, .month, .day], from: date), nil)
        }
        guard let match = when.wholeMatch(of: day), match.2 != nil || match.3 != nil else {
            throw SallyError("Write when like “in 90 minutes”, “today 17:30”, “friday 09:00”, “every day” or “2026-01-31”.")
        }
        let name = match.2.map(String.init), hour = match.3.flatMap { Int($0) }, minute = match.4.flatMap { Int($0) }
        let interval = name.flatMap(Interval.init(rawValue:)), repeats = match.1 == "every "
        guard interval == nil || repeats else { throw SallyError("Give the day.") }

        func date(_ date: Date) -> DateComponents { calendar.dateComponents([.year, .month, .day], from: date) }
        func next(_ parts: DateComponents) throws -> DateComponents {
            guard let found = calendar.nextDate(after: now, matching: parts, matchingPolicy: .nextTime) else { throw missing }
            return date(found)
        }
        var due: DateComponents, every = interval
        let weekdays = ["sunday", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday"]
        if let index = name.flatMap(weekdays.firstIndex) {
            // The same weekday counts while its time is still ahead.
            due = try next(DateComponents(hour: hour ?? 0, minute: minute ?? 0, weekday: index + 1))
            if repeats { every = .week }
        } else if name == nil || interval != nil {
            due = hour == nil ? date(now) : try next(DateComponents(hour: hour, minute: minute))
            while interval == .weekday, let day = calendar.date(from: due), calendar.isDateInWeekend(day) {
                due = date(calendar.date(byAdding: .day, value: 1, to: day)!)
            }
        } else if name == "today" || name == "tonight" {
            due = date(now)
        } else if name == "tomorrow" {
            due = date(calendar.date(byAdding: .day, value: 1, to: now) ?? now)
        } else {
            let numbers = name!.split(separator: "-").compactMap { Int($0) }
            due = DateComponents(year: numbers[0], month: numbers[1], day: numbers[2])
        }
        due.hour = hour
        due.minute = minute
        guard due.isValidDate(in: calendar), let date = calendar.date(from: due) else { throw missing }
        guard hour == nil ? date >= calendar.startOfDay(for: now) : date > now else {
            throw SallyError("That time has already passed. " + clock(now))
        }
        return (due, every)
    }

    /// “At nine” means nothing without this.
    public static func clock(_ now: Date = .now) -> String {
        "It is now " + now.formatted(date: .complete, time: .shortened) + "."
    }

    /// Such as “washing · Today at 1:05 pm”.
    public var summary: String {
        guard let due, let date = Calendar.current.date(from: due) else { return title }
        let style = DateFormatter()
        style.dateStyle = .full
        style.timeStyle = due.hour == nil ? .none : .short
        style.doesRelativeDateFormatting = true
        return title + " · " + style.string(from: date) + (every.map { ", then every " + $0.rawValue } ?? "")
    }
}
