import Foundation

/// Everything already on one day: calendar events and timed tasks in time order, plus the tasks
/// that are due that day without a time. Shown while picking a task's date and time.
struct DayAgenda: Equatable {
    enum Item: Identifiable, Equatable {
        case event(UpcomingEvent)
        case task(TodoItem)

        var id: String {
            switch self {
            case .event(let event): return "event-\(event.id)"
            case .task(let task): return "task-\(task.id.uuidString)"
            }
        }

        var title: String {
            switch self {
            case .event(let event): return event.title
            case .task(let task): return task.title
            }
        }

        var start: Date {
            switch self {
            case .event(let event): return event.start
            case .task(let task): return task.dueDate ?? .distantFuture
            }
        }

        /// A timed task is assumed to take as long as the Today timeline assumes.
        var end: Date {
            switch self {
            case .event(let event): return max(event.start, event.end)
            case .task: return start.addingTimeInterval(TodayTimeline.taskDuration)
            }
        }
    }

    /// Events and timed tasks, earliest first.
    let timed: [Item]
    /// Open tasks due that day without a time.
    let anytime: [TodoItem]

    var isEmpty: Bool { timed.isEmpty && anytime.isEmpty }

    /// - Parameters:
    ///   - events: Calendar events; only the ones touching `day` are used.
    ///   - tasks: All tasks; only open ones due on `day` are used.
    ///   - excluding: The task being edited, so it isn't listed against itself.
    init(day: Date, events: [UpcomingEvent], tasks: [TodoItem], excluding: UUID? = nil, calendar: Calendar = .current) {
        let dayStart = calendar.startOfDay(for: day)
        let dayEnd = calendar.date(byAdding: .day, value: 1, to: dayStart) ?? dayStart

        let dayEvents = events.filter { $0.start < dayEnd && $0.end > dayStart }
        let dayTasks = tasks.filter { task in
            guard !task.isCompleted, task.id != excluding, let due = task.dueDate else { return false }
            return due >= dayStart && due < dayEnd
        }

        timed = (dayEvents.map(Item.event) + dayTasks.filter(\.hasDueTime).map(Item.task))
            .sorted { $0.start != $1.start ? $0.start < $1.start : $0.id < $1.id }
        anytime = dayTasks.filter { !$0.hasDueTime }.sorted { $0.createdAt < $1.createdAt }
    }

    /// What a task starting at `time` would run into.
    func conflicts(at time: Date, length: TimeInterval = TodayTimeline.taskDuration) -> [Item] {
        let end = time.addingTimeInterval(length)
        return timed.filter { $0.start < end && $0.end > time }
    }
}
