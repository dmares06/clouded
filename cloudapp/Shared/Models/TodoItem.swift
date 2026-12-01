import Foundation

struct TodoItem: Identifiable, Codable, Equatable {
    let id: UUID
    let title: String
    let isCompleted: Bool
    let createdAt: Date
    let categoryID: UUID?
    let dueDate: Date?
    let calendarEventID: String?
    /// When the task was last checked off. `nil` for open tasks and for tasks completed before this field existed.
    let completedAt: Date?

    init(
        id: UUID = UUID(),
        title: String,
        isCompleted: Bool = false,
        createdAt: Date = Date(),
        categoryID: UUID? = nil,
        dueDate: Date? = nil,
        calendarEventID: String? = nil,
        completedAt: Date? = nil
    ) {
        self.id = id
        self.title = title
        self.isCompleted = isCompleted
        self.createdAt = createdAt
        self.categoryID = categoryID
        self.dueDate = dueDate
        self.calendarEventID = calendarEventID
        self.completedAt = completedAt
    }

    func toggled(at date: Date = Date()) -> TodoItem {
        copy(isCompleted: !isCompleted, completedAt: isCompleted ? .some(nil) : .some(date))
    }

    func withTitle(_ newTitle: String) -> TodoItem {
        copy(title: newTitle)
    }

    func withCategory(_ categoryID: UUID?) -> TodoItem {
        copy(categoryID: .some(categoryID))
    }

    func withDueDate(_ date: Date?, calendarEventID: String? = nil) -> TodoItem {
        copy(dueDate: .some(date), calendarEventID: .some(calendarEventID))
    }

    /// Returns a copy with the given fields replaced. Double optionals let callers set a field to `nil`.
    private func copy(
        title: String? = nil,
        isCompleted: Bool? = nil,
        categoryID: UUID?? = nil,
        dueDate: Date?? = nil,
        calendarEventID: String?? = nil,
        completedAt: Date?? = nil
    ) -> TodoItem {
        TodoItem(
            id: id,
            title: title ?? self.title,
            isCompleted: isCompleted ?? self.isCompleted,
            createdAt: createdAt,
            categoryID: categoryID ?? self.categoryID,
            dueDate: dueDate ?? self.dueDate,
            calendarEventID: calendarEventID ?? self.calendarEventID,
            completedAt: completedAt ?? self.completedAt
        )
    }
}
