import Foundation

struct GoalItem: Identifiable, Codable, Equatable {
    let id: UUID
    let title: String
    let isCompleted: Bool
    let createdAt: Date
    /// When the goal was last marked done. `nil` while open, and for goals completed before this field existed.
    let completedAt: Date?

    init(id: UUID = UUID(), title: String, isCompleted: Bool = false, createdAt: Date = Date(), completedAt: Date? = nil) {
        self.id = id
        self.title = title
        self.isCompleted = isCompleted
        self.createdAt = createdAt
        self.completedAt = completedAt
    }

    func toggled(at date: Date = Date()) -> GoalItem {
        GoalItem(id: id, title: title, isCompleted: !isCompleted, createdAt: createdAt, completedAt: isCompleted ? nil : date)
    }

    func withTitle(_ newTitle: String) -> GoalItem {
        GoalItem(id: id, title: newTitle, isCompleted: isCompleted, createdAt: createdAt, completedAt: completedAt)
    }
}
