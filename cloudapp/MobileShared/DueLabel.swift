import Foundation

/// Short due-date text shared by the app and its widgets.
enum DueLabel {
    /// "Today", "Tomorrow", "Yesterday" or "Dec 5".
    static func day(_ date: Date, calendar: Calendar = .current) -> String {
        if calendar.isDateInToday(date) { return "Today" }
        if calendar.isDateInTomorrow(date) { return "Tomorrow" }
        if calendar.isDateInYesterday(date) { return "Yesterday" }
        return date.formatted(.dateTime.month(.abbreviated).day())
    }

    /// Adds the time for timed tasks: "3:00 PM" today, "Tomorrow 3:00 PM" otherwise.
    static func text(for date: Date, hasTime: Bool, calendar: Calendar = .current) -> String {
        guard hasTime else { return day(date, calendar: calendar) }
        let time = date.formatted(date: .omitted, time: .shortened)
        return calendar.isDateInToday(date) ? time : "\(day(date, calendar: calendar)) \(time)"
    }
}
