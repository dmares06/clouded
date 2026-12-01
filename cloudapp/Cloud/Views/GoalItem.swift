import Foundation

struct GoalItem: Identifiable, Codable, Equatable {
    let id: UUID
    let title: String
    let isCompleted: Bool
    let createdAt: Date

    init(id: UUID = UUID(), title: String, isCompleted: Bool = false, createdAt: Date = Date()) {
        self.id = id
        self.title = title
        self.isCompleted = isCompleted
        self.createdAt = createdAt
    }

    func toggled() -> GoalItem {
        GoalItem(id: id, title: title, isCompleted: !isCompleted, createdAt: createdAt)
    }

    func withTitle(_ newTitle: String) -> GoalItem {
        GoalItem(id: id, title: newTitle, isCompleted: isCompleted, createdAt: createdAt)
    }
}
