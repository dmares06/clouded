import Foundation

struct GoalItem: Identifiable, Codable, Equatable {
    let id: UUID
    let title: String
    let isCompleted: Bool
    let createdAt: Date
    /// When the goal was last marked done. `nil` while open, and for goals completed before this field existed.
    let completedAt: Date?
    /// The day the person wants to have achieved the goal by.
    let targetDate: Date?

    init(
        id: UUID = UUID(),
        title: String,
        isCompleted: Bool = false,
        createdAt: Date = Date(),
        completedAt: Date? = nil,
        targetDate: Date? = nil
    ) {
        self.id = id
        self.title = title
        self.isCompleted = isCompleted
        self.createdAt = createdAt
        self.completedAt = completedAt
        self.targetDate = targetDate
    }

    func toggled(at date: Date = Date()) -> GoalItem {
        GoalItem(
            id: id, title: title, isCompleted: !isCompleted, createdAt: createdAt,
            completedAt: isCompleted ? nil : date, targetDate: targetDate
        )
    }

    func withTitle(_ newTitle: String) -> GoalItem {
        GoalItem(
            id: id, title: newTitle, isCompleted: isCompleted, createdAt: createdAt,
            completedAt: completedAt, targetDate: targetDate
        )
    }

    func withTargetDate(_ date: Date?) -> GoalItem {
        GoalItem(
            id: id, title: title, isCompleted: isCompleted, createdAt: createdAt,
            completedAt: completedAt, targetDate: date
        )
    }

    /// Whole days from today until the target date: 0 on the day, negative once it has passed.
    /// `nil` without a target date.
    func daysLeft(from now: Date = Date(), calendar: Calendar = .current) -> Int? {
        guard let targetDate else { return nil }
        let today = calendar.startOfDay(for: now)
        let target = calendar.startOfDay(for: targetDate)
        return calendar.dateComponents([.day], from: today, to: target).day
    }
}

/// How far along a goal is: its steps that are done, out of all of them.
struct GoalProgress: Equatable {
    let done: Int
    let total: Int

    var fraction: Double { total == 0 ? 0 : Double(done) / Double(total) }

    init(steps: [TodoItem]) {
        done = steps.filter(\.isCompleted).count
        total = steps.count
    }
}
