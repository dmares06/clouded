import Foundation

/// A calendar event being filled in, before it's saved to the iPhone's calendar.
/// Every change returns a new draft, so a half-edited one can't leak into another screen.
struct EventDraft: Equatable {
    enum Problem: Equatable {
        case missingTitle
        case endsBeforeStart
    }

    /// How long a new event lasts until the end time is changed.
    static let defaultLength: TimeInterval = 60 * 60
    /// An all-day event is stored as ending this long before the next day starts.
    private static let allDayEndGap: TimeInterval = 60

    let title: String
    let location: String
    let start: Date
    let end: Date
    let isAllDay: Bool
    /// The calendar to save into; `nil` uses the phone's default calendar.
    let calendarID: String?

    /// A blank one-hour event starting at the next full hour.
    init(now: Date = Date(), calendar: Calendar = .current) {
        let thisHour = calendar.dateInterval(of: .hour, for: now)?.start ?? now
        let start = calendar.date(byAdding: .hour, value: 1, to: thisHour) ?? now
        self.init(
            title: "", location: "", start: start, end: start.addingTimeInterval(Self.defaultLength),
            isAllDay: false, calendarID: nil
        )
    }

    private init(title: String, location: String, start: Date, end: Date, isAllDay: Bool, calendarID: String?) {
        self.title = title
        self.location = location
        self.start = start
        self.end = end
        self.isAllDay = isAllDay
        self.calendarID = calendarID
    }

    // MARK: Validation

    var trimmedTitle: String {
        title.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var trimmedLocation: String? {
        let trimmed = location.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    /// What stops this draft from being saved, if anything.
    var problem: Problem? {
        if trimmedTitle.isEmpty { return .missingTitle }
        if !isAllDay, end <= start { return .endsBeforeStart }
        return nil
    }

    // MARK: Changes

    func with(title: String) -> EventDraft { copy(title: title) }
    func with(location: String) -> EventDraft { copy(location: location) }
    func with(end: Date) -> EventDraft { copy(end: end) }
    func with(isAllDay: Bool) -> EventDraft { copy(isAllDay: isAllDay) }
    func with(calendarID: String?) -> EventDraft { copy(calendarID: .some(calendarID)) }

    /// Moves the start and keeps the event the same length, the way Calendar does.
    func starting(at newStart: Date) -> EventDraft {
        let length = end > start ? end.timeIntervalSince(start) : Self.defaultLength
        return copy(start: newStart, end: newStart.addingTimeInterval(length))
    }

    /// Sets the end to a clock time. The time is read on the start's day, so a picker that only
    /// shows hours and minutes can't leave the end on a stale date. A time at or before the
    /// start means the event runs past midnight and ends the next day.
    func ending(atTimeOf picked: Date, calendar: Calendar = .current) -> EventDraft {
        let time = calendar.dateComponents([.hour, .minute], from: picked)
        let sameDay = calendar.date(
            bySettingHour: time.hour ?? 0, minute: time.minute ?? 0, second: 0, of: calendar.startOfDay(for: start)
        ) ?? picked
        guard sameDay <= start else { return copy(end: sameDay) }
        return copy(end: calendar.date(byAdding: .day, value: 1, to: sameDay) ?? sameDay)
    }

    /// `true` for a timed event that runs past midnight.
    func endsOnALaterDay(calendar: Calendar = .current) -> Bool {
        !isAllDay && end > start && !calendar.isDate(start, inSameDayAs: end)
    }

    /// Moves the event to another day at the same clock time.
    func moved(toDay day: Date, calendar: Calendar = .current) -> EventDraft {
        let time = calendar.dateComponents([.hour, .minute], from: start)
        let dayStart = calendar.startOfDay(for: day)
        let newStart = calendar.date(
            bySettingHour: time.hour ?? 0, minute: time.minute ?? 0, second: 0, of: dayStart
        ) ?? dayStart
        return copy(start: newStart, end: newStart.addingTimeInterval(end.timeIntervalSince(start)))
    }

    // MARK: Saving

    /// The start and end to store. An all-day event covers its whole day.
    func span(calendar: Calendar = .current) -> (start: Date, end: Date) {
        guard isAllDay else { return (start, end) }
        let dayStart = calendar.startOfDay(for: start)
        guard let nextDay = calendar.date(byAdding: .day, value: 1, to: dayStart) else { return (dayStart, dayStart) }
        return (dayStart, nextDay.addingTimeInterval(-Self.allDayEndGap))
    }

    /// "Dentist · Tomorrow 3:00 PM", shown after the event is added.
    func summary(now: Date = Date(), calendar: Calendar = .current) -> String {
        let day = Self.dayLabel(start, now: now, calendar: calendar)
        if isAllDay { return "\(trimmedTitle) · \(day), all day" }
        return "\(trimmedTitle) · \(day) \(start.formatted(Self.style(calendar).hour().minute()))"
    }

    /// Formats in the given calendar's time zone and locale, so the text agrees with the day math.
    private static func style(_ calendar: Calendar) -> Date.FormatStyle {
        Date.FormatStyle(locale: calendar.locale ?? .current, calendar: calendar, timeZone: calendar.timeZone)
    }

    private static func dayLabel(_ date: Date, now: Date, calendar: Calendar) -> String {
        let days = calendar.dateComponents(
            [.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: date)
        ).day
        switch days {
        case 0: return "Today"
        case 1: return "Tomorrow"
        default: return date.formatted(style(calendar).weekday(.abbreviated).month(.abbreviated).day())
        }
    }

    private func copy(
        title: String? = nil,
        location: String? = nil,
        start: Date? = nil,
        end: Date? = nil,
        isAllDay: Bool? = nil,
        calendarID: String?? = nil
    ) -> EventDraft {
        EventDraft(
            title: title ?? self.title,
            location: location ?? self.location,
            start: start ?? self.start,
            end: end ?? self.end,
            isAllDay: isAllDay ?? self.isAllDay,
            calendarID: calendarID ?? self.calendarID
        )
    }
}
