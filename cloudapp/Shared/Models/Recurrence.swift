import Foundation

/// How often a task repeats. Completing a repeating task creates its next occurrence.
enum Recurrence: String, Codable, CaseIterable, Identifiable {
    case daily, weekdays, weekly, monthly, yearly

    var id: String { rawValue }

    var label: String {
        switch self {
        case .daily: return "Every day"
        case .weekdays: return "Every weekday"
        case .weekly: return "Every week"
        case .monthly: return "Every month"
        case .yearly: return "Every year"
        }
    }

    /// The next occurrence after `date` that falls on a later day than `now`, keeping the time of day.
    /// An overdue task therefore skips straight to its next upcoming date instead of landing in the past.
    func nextDate(after date: Date, now: Date = Date(), calendar: Calendar = .current) -> Date {
        let today = calendar.startOfDay(for: now)
        // Each candidate is counted from the original date, so "the 31st" isn't worn down to
        // the 28th by passing through February. Bounded so a far-past date can't spin for long.
        for count in 1...Self.maxSteps {
            let candidate = advanced(date, by: count, calendar: calendar)
            if calendar.startOfDay(for: candidate) > today { return candidate }
        }
        return advanced(date, by: 1, calendar: calendar)
    }

    private static let maxSteps = 4_000

    private func advanced(_ date: Date, by count: Int, calendar: Calendar) -> Date {
        switch self {
        case .daily:
            return calendar.date(byAdding: .day, value: count, to: date) ?? date
        case .weekdays:
            var next = date
            for _ in 0..<count {
                repeat {
                    next = calendar.date(byAdding: .day, value: 1, to: next) ?? next.addingTimeInterval(86_400)
                } while calendar.isDateInWeekend(next)
            }
            return next
        case .weekly:
            return calendar.date(byAdding: .weekOfYear, value: count, to: date) ?? date
        case .monthly:
            return calendar.date(byAdding: .month, value: count, to: date) ?? date
        case .yearly:
            return calendar.date(byAdding: .year, value: count, to: date) ?? date
        }
    }
}
