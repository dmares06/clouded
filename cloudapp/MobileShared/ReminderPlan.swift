import Foundation

/// One notification to schedule for a task.
struct TaskReminder: Equatable {
    let taskID: UUID
    let title: String
    let fireDate: Date
    /// `true` when the task has a due time; `false` for the morning nudge on a dated task.
    let isTimed: Bool
}

/// Decides which task reminders to schedule. Pure, so it can be tested without notifications.
enum ReminderPlan {
    /// Tasks with a date but no time are announced at this hour on their due day.
    static let morningHour = 9
    /// iOS keeps at most 64 pending notifications per app; leave room for focus and snoozes.
    static let limit = 40

    /// Reminders for open tasks whose moment is still ahead, soonest first.
    static func reminders(for todos: [TodoItem], now: Date = Date(), calendar: Calendar = .current) -> [TaskReminder] {
        todos
            .compactMap { todo -> TaskReminder? in
                guard !todo.isCompleted, let due = todo.dueDate else { return nil }
                let fireDate = todo.hasDueTime
                    ? due
                    : calendar.date(bySettingHour: morningHour, minute: 0, second: 0, of: calendar.startOfDay(for: due))
                guard let fireDate, fireDate > now else { return nil }
                return TaskReminder(taskID: todo.id, title: todo.title, fireDate: fireDate, isTimed: todo.hasDueTime)
            }
            .sorted { $0.fireDate != $1.fireDate ? $0.fireDate < $1.fireDate : $0.title < $1.title }
            .prefix(limit)
            .map { $0 }
    }
}
