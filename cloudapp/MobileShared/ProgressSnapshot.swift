import Foundation

/// The numbers behind the Today screen and the home-screen widgets, computed from `DataStore`.
struct ProgressSnapshot {
    struct TaskRow: Identifiable, Equatable {
        let id: UUID
        let title: String
        let dueDate: Date?
        let colorHex: String?
        let isOverdue: Bool
        /// `true` when `dueDate` includes a time of day.
        var hasDueTime = false
        var repeats = false
        var focusMinutes = 0

        var dueLabel: String? {
            dueDate.map { DueLabel.text(for: $0, hasTime: hasDueTime) }
        }
    }

    struct GoalRow: Identifiable, Equatable {
        let id: UUID
        let title: String
        /// Steps toward the goal still to do. They show only on the goal, not in task lists.
        var openSteps = 0
    }

    struct ProjectProgress: Identifiable, Equatable {
        let id: UUID
        let name: String
        let completed: Int
        let total: Int

        var fraction: Double { total == 0 ? 0 : Double(completed) / Double(total) }
    }

    let date: Date
    /// Open tasks, most urgent first: overdue, due today, then undated (newest first), then later.
    /// Steps toward a goal are left out: they live on their goal.
    let openTasks: [TaskRow]
    let completedToday: Int
    /// Open tasks due today or earlier.
    let dueTodayOpen: Int
    let activeGoals: [GoalRow]
    let goalsCompleted: Int
    let goalsTotal: Int
    let month: MonthlyStats
    /// Projects that still have open tasks, most open tasks first.
    let projects: [ProjectProgress]

    var openTaskCount: Int { openTasks.count }

    /// Open tasks due today or overdue, most urgent first.
    var dueTodayTasks: [TaskRow] {
        let calendar = Calendar.current
        let startOfTomorrow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: date)) ?? date
        return openTasks.filter { ($0.dueDate ?? .distantFuture) < startOfTomorrow }
    }

    /// Share of today's work done: tasks finished today against those plus what is still due today.
    var todayFraction: Double {
        let total = completedToday + dueTodayOpen
        return total == 0 ? (completedToday > 0 ? 1 : 0) : Double(completedToday) / Double(total)
    }

    var goalFraction: Double {
        goalsTotal == 0 ? 0 : Double(goalsCompleted) / Double(goalsTotal)
    }

    init(store: DataStore, now: Date = Date(), calendar: Calendar = .current) {
        let startOfToday = calendar.startOfDay(for: now)
        let startOfTomorrow = calendar.date(byAdding: .day, value: 1, to: startOfToday) ?? now
        let colors = Dictionary(store.categories.map { ($0.id, $0.colorHex) }, uniquingKeysWith: { first, _ in first })

        let todos = store.todos.filter { $0.goalID == nil }
        let open = todos.filter { !$0.isCompleted }
        let rows = open.map { todo in
            TaskRow(
                id: todo.id,
                title: todo.title,
                dueDate: todo.dueDate,
                colorHex: todo.categoryID.flatMap { colors[$0] },
                isOverdue: todo.isOverdue(at: now, calendar: calendar),
                hasDueTime: todo.hasDueTime,
                repeats: todo.recurrence != nil,
                focusMinutes: todo.focusMinutes
            )
        }

        func urgency(_ row: TaskRow) -> Int {
            guard let due = row.dueDate else { return 2 }
            if row.isOverdue || due < startOfToday { return 0 }
            return due < startOfTomorrow ? 1 : 3
        }

        date = now
        openTasks = rows.enumerated()
            .sorted { lhs, rhs in
                let (l, r) = (urgency(lhs.element), urgency(rhs.element))
                if l != r { return l < r }
                if let ld = lhs.element.dueDate, let rd = rhs.element.dueDate, ld != rd { return ld < rd }
                return lhs.offset < rhs.offset
            }
            .map(\.element)
        dueTodayOpen = open.filter { ($0.dueDate ?? .distantFuture) < startOfTomorrow }.count
        completedToday = todos.filter { ($0.completedAt ?? .distantPast) >= startOfToday }.count
            + store.projects.flatMap(\.tasks).filter { ($0.completedAt ?? .distantPast) >= startOfToday }.count

        let openStepsByGoal = Dictionary(
            grouping: store.todos.filter { !$0.isCompleted }.compactMap(\.goalID), by: { $0 }
        ).mapValues(\.count)
        activeGoals = store.goals.filter { !$0.isCompleted }.map {
            GoalRow(id: $0.id, title: $0.title, openSteps: openStepsByGoal[$0.id] ?? 0)
        }
        goalsCompleted = store.goals.filter(\.isCompleted).count
        goalsTotal = store.goals.count
        month = store.currentMonthStats
        projects = store.projects
            .filter { $0.activeCount > 0 }
            .sorted { $0.activeCount > $1.activeCount }
            .map { ProjectProgress(id: $0.id, name: $0.name, completed: $0.completedCount, total: $0.totalCount) }
    }

    private init(
        date: Date, openTasks: [TaskRow], completedToday: Int, dueTodayOpen: Int, activeGoals: [GoalRow],
        goalsCompleted: Int, goalsTotal: Int, month: MonthlyStats, projects: [ProjectProgress]
    ) {
        self.date = date
        self.openTasks = openTasks
        self.completedToday = completedToday
        self.dueTodayOpen = dueTodayOpen
        self.activeGoals = activeGoals
        self.goalsCompleted = goalsCompleted
        self.goalsTotal = goalsTotal
        self.month = month
        self.projects = projects
    }

    /// Sample data for widget previews and the widget gallery.
    static var placeholder: ProgressSnapshot {
        var month = MonthlyStats(monthKey: MonthlyStats.currentMonthKey)
        month.tasksCompleted = 42
        month.focusMinutes = 375
        month.focusSessionsCompleted = 15
        return ProgressSnapshot(
            date: Date(),
            openTasks: [
                TaskRow(id: UUID(), title: "Book dentist appointment", dueDate: Date().addingTimeInterval(-86_400), colorHex: "#EC407A", isOverdue: true),
                TaskRow(id: UUID(), title: "Send the client proposal", dueDate: Date().addingTimeInterval(3_600), colorHex: "#5C6BC0", isOverdue: false, hasDueTime: true),
                TaskRow(id: UUID(), title: "Plan weekend groceries", dueDate: nil, colorHex: "#66BB6A", isOverdue: false),
                TaskRow(id: UUID(), title: "Review landing page copy", dueDate: nil, colorHex: "#AB47BC", isOverdue: false),
            ],
            completedToday: 3,
            dueTodayOpen: 2,
            activeGoals: [GoalRow(id: UUID(), title: "Run a half marathon"), GoalRow(id: UUID(), title: "Ship Clouded for iPhone")],
            goalsCompleted: 3,
            goalsTotal: 5,
            month: month,
            projects: [
                ProjectProgress(id: UUID(), name: "Clouded iOS", completed: 6, total: 10),
                ProjectProgress(id: UUID(), name: "Home office", completed: 2, total: 5),
            ]
        )
    }
}
