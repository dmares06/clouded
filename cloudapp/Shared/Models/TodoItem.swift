import CryptoKit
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
    /// `true` when `dueDate` carries a time of day; `false` when the task is just due on that day.
    let hasDueTime: Bool
    let recurrence: Recurrence?
    /// Minutes of completed focus sessions started on this task.
    let focusMinutes: Int
    /// The goal this task is a step toward, if any.
    let goalID: UUID?

    init(
        id: UUID = UUID(),
        title: String,
        isCompleted: Bool = false,
        createdAt: Date = Date(),
        categoryID: UUID? = nil,
        dueDate: Date? = nil,
        calendarEventID: String? = nil,
        completedAt: Date? = nil,
        hasDueTime: Bool = false,
        recurrence: Recurrence? = nil,
        focusMinutes: Int = 0,
        goalID: UUID? = nil
    ) {
        self.id = id
        self.title = title
        self.isCompleted = isCompleted
        self.createdAt = createdAt
        self.categoryID = categoryID
        self.dueDate = dueDate
        self.calendarEventID = calendarEventID
        self.completedAt = completedAt
        self.hasDueTime = dueDate != nil && hasDueTime
        self.recurrence = recurrence
        self.focusMinutes = max(0, focusMinutes)
        self.goalID = goalID
    }

    /// Fields added after the first release are optional on disk and in iCloud, so older data still loads.
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            id: try values.decode(UUID.self, forKey: .id),
            title: try values.decode(String.self, forKey: .title),
            isCompleted: try values.decode(Bool.self, forKey: .isCompleted),
            createdAt: try values.decode(Date.self, forKey: .createdAt),
            categoryID: try values.decodeIfPresent(UUID.self, forKey: .categoryID),
            dueDate: try values.decodeIfPresent(Date.self, forKey: .dueDate),
            calendarEventID: try values.decodeIfPresent(String.self, forKey: .calendarEventID),
            completedAt: try values.decodeIfPresent(Date.self, forKey: .completedAt),
            hasDueTime: try values.decodeIfPresent(Bool.self, forKey: .hasDueTime) ?? false,
            // An unknown repeat rule from a newer version is dropped rather than failing the whole task.
            recurrence: try? values.decodeIfPresent(Recurrence.self, forKey: .recurrence),
            focusMinutes: try values.decodeIfPresent(Int.self, forKey: .focusMinutes) ?? 0,
            goalID: try values.decodeIfPresent(UUID.self, forKey: .goalID)
        )
    }

    // MARK: - Derived

    /// Past due at `now`: a timed task once its time passes, a dated task once its day is over.
    func isOverdue(at now: Date = Date(), calendar: Calendar = .current) -> Bool {
        guard !isCompleted, let dueDate else { return false }
        return hasDueTime ? dueDate < now : dueDate < calendar.startOfDay(for: now)
    }

    /// The task that follows this one when a repeating task is completed, or `nil` if it doesn't repeat.
    /// Its id is derived from this task and the next date, so two devices that both complete the task
    /// before syncing create the same record instead of two copies.
    func nextOccurrence(after now: Date = Date(), calendar: Calendar = .current) -> TodoItem? {
        guard let recurrence else { return nil }
        let base = dueDate ?? calendar.startOfDay(for: now)
        let nextDue = recurrence.nextDate(after: base, now: now, calendar: calendar)
        return TodoItem(
            id: .derived(from: "\(id.uuidString)|next|\(Int(nextDue.timeIntervalSince1970))"),
            title: title,
            createdAt: now,
            categoryID: categoryID,
            dueDate: nextDue,
            hasDueTime: hasDueTime,
            recurrence: recurrence,
            goalID: goalID
        )
    }

    // MARK: - Copies

    func toggled(at date: Date = Date()) -> TodoItem {
        copy(isCompleted: !isCompleted, completedAt: isCompleted ? .some(nil) : .some(date))
    }

    func withTitle(_ newTitle: String) -> TodoItem {
        copy(title: newTitle)
    }

    func withCategory(_ categoryID: UUID?) -> TodoItem {
        copy(categoryID: .some(categoryID))
    }

    func withDueDate(_ date: Date?, hasTime: Bool = false, calendarEventID: String? = nil) -> TodoItem {
        copy(dueDate: .some(date), calendarEventID: .some(calendarEventID), hasDueTime: date != nil && hasTime)
    }

    func withRecurrence(_ recurrence: Recurrence?) -> TodoItem {
        copy(recurrence: .some(recurrence))
    }

    /// Makes the task a step toward a goal, or takes it off its goal with `nil`.
    func withGoal(_ goalID: UUID?) -> TodoItem {
        copy(goalID: .some(goalID))
    }

    func addingFocus(minutes: Int) -> TodoItem {
        copy(focusMinutes: focusMinutes + max(0, minutes))
    }

    /// Returns a copy with the given fields replaced. Double optionals let callers set a field to `nil`.
    private func copy(
        title: String? = nil,
        isCompleted: Bool? = nil,
        categoryID: UUID?? = nil,
        dueDate: Date?? = nil,
        calendarEventID: String?? = nil,
        completedAt: Date?? = nil,
        hasDueTime: Bool? = nil,
        recurrence: Recurrence?? = nil,
        focusMinutes: Int? = nil,
        goalID: UUID?? = nil
    ) -> TodoItem {
        TodoItem(
            id: id,
            title: title ?? self.title,
            isCompleted: isCompleted ?? self.isCompleted,
            createdAt: createdAt,
            categoryID: categoryID ?? self.categoryID,
            dueDate: dueDate ?? self.dueDate,
            calendarEventID: calendarEventID ?? self.calendarEventID,
            completedAt: completedAt ?? self.completedAt,
            hasDueTime: hasDueTime ?? self.hasDueTime,
            recurrence: recurrence ?? self.recurrence,
            focusMinutes: focusMinutes ?? self.focusMinutes,
            goalID: goalID ?? self.goalID
        )
    }
}

extension UUID {
    /// A stable UUID computed from `name`: the same name always gives the same id.
    static func derived(from name: String) -> UUID {
        var bytes = Array(SHA256.hash(data: Data(name.utf8)).prefix(16))
        bytes[6] = (bytes[6] & 0x0F) | 0x50   // version 5 (name-based)
        bytes[8] = (bytes[8] & 0x3F) | 0x80   // RFC 4122 variant
        return UUID(uuid: (
            bytes[0], bytes[1], bytes[2], bytes[3], bytes[4], bytes[5], bytes[6], bytes[7],
            bytes[8], bytes[9], bytes[10], bytes[11], bytes[12], bytes[13], bytes[14], bytes[15]
        ))
    }
}
