import Foundation

/// Today's calendar events and timed tasks in one ordered list, with the free gaps between them.
struct TodayTimeline: Equatable {
    enum Item: Identifiable, Equatable {
        case event(UpcomingEvent)
        case task(ProgressSnapshot.TaskRow)
        case freeSlot(start: Date, end: Date)

        var id: String {
            switch self {
            case .event(let event): return "event-\(event.id)"
            case .task(let task): return "task-\(task.id.uuidString)"
            case .freeSlot(let start, _): return "free-\(Int(start.timeIntervalSince1970))"
            }
        }

        var start: Date {
            switch self {
            case .event(let event): return event.start
            case .task(let task): return task.dueDate ?? .distantFuture
            case .freeSlot(let start, _): return start
            }
        }
    }

    /// Overdue tasks and tasks due today without a time, most urgent first.
    let anytime: [ProgressSnapshot.TaskRow]
    /// What's left of today in time order.
    let items: [Item]

    var isEmpty: Bool { anytime.isEmpty && items.isEmpty }

    /// Free slots are only offered inside these hours and when at least this long.
    static let dayStartHour = 8
    static let dayEndHour = 21
    static let minimumSlot: TimeInterval = 30 * 60
    /// How long a timed task is assumed to take when working out free time.
    static let taskDuration: TimeInterval = 30 * 60

    /// - Parameters:
    ///   - events: Upcoming calendar events (any day; only today's are used).
    ///   - tasks: Open tasks, already in urgency order.
    ///   - showFreeSlots: `false` when the calendar isn't connected, since every gap would look free.
    init(
        events: [UpcomingEvent],
        tasks: [ProgressSnapshot.TaskRow],
        now: Date = Date(),
        calendar: Calendar = .current,
        showFreeSlots: Bool = true
    ) {
        let startOfToday = calendar.startOfDay(for: now)
        let startOfTomorrow = calendar.date(byAdding: .day, value: 1, to: startOfToday) ?? now

        let todaysEvents = events
            .filter { $0.end > now && $0.start < startOfTomorrow }
            .sorted { $0.start < $1.start }
        let dueByToday = tasks.filter { ($0.dueDate ?? .distantFuture) < startOfTomorrow }
        let timedLater = dueByToday.filter { $0.hasDueTime && !$0.isOverdue }

        anytime = dueByToday.filter { !$0.hasDueTime || $0.isOverdue }

        // Events and timed tasks both take up time; a free slot is what's left between them.
        let busy = (todaysEvents.map { DateInterval(start: $0.start, end: max($0.start, $0.end)) }
            + timedLater.compactMap { task in
                task.dueDate.map { DateInterval(start: $0, duration: Self.taskDuration) }
            })
            .sorted { $0.start < $1.start }
        let slots = showFreeSlots
            ? Self.freeSlots(around: busy, now: now, startOfToday: startOfToday, calendar: calendar)
            : []
        items = (todaysEvents.map(Item.event) + timedLater.map(Item.task) + slots)
            .sorted { lhs, rhs in
                lhs.start != rhs.start ? lhs.start < rhs.start : lhs.id < rhs.id
            }
    }

    private static func freeSlots(
        around busy: [DateInterval],
        now: Date,
        startOfToday: Date,
        calendar: Calendar
    ) -> [Item] {
        // Set the clock hour rather than adding hours, so the window is right on daylight-saving days.
        guard let dayStart = calendar.date(bySettingHour: dayStartHour, minute: 0, second: 0, of: startOfToday),
              let dayEnd = calendar.date(bySettingHour: dayEndHour, minute: 0, second: 0, of: startOfToday) else { return [] }

        var cursor = max(roundedUp(now), dayStart)
        var slots: [Item] = []
        for interval in busy where interval.start < dayEnd {
            if interval.start.timeIntervalSince(cursor) >= minimumSlot {
                slots.append(.freeSlot(start: cursor, end: interval.start))
            }
            cursor = max(cursor, interval.end)
        }
        if dayEnd.timeIntervalSince(cursor) >= minimumSlot {
            slots.append(.freeSlot(start: cursor, end: dayEnd))
        }
        return slots
    }

    /// Rounds up to the next quarter hour, so a slot starts at a time you'd actually pick.
    private static func roundedUp(_ date: Date) -> Date {
        let quarter: TimeInterval = 15 * 60
        let seconds = date.timeIntervalSinceReferenceDate
        return Date(timeIntervalSinceReferenceDate: (seconds / quarter).rounded(.up) * quarter)
    }
}
