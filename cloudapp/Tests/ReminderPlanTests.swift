import XCTest

final class ReminderPlanTests: XCTestCase {
    private let calendar = Fixture.calendar
    private let now = Fixture.now   // Wednesday 2 Dec 2026, 10:00

    private func plan(_ todos: [TodoItem]) -> [TaskReminder] {
        ReminderPlan.reminders(for: todos, now: now, calendar: calendar)
    }

    func testTimedTaskFiresAtItsTime() {
        let due = Fixture.date(2026, 12, 2, 15, 0)
        let reminders = plan([TodoItem(title: "Call", dueDate: due, hasDueTime: true)])
        XCTAssertEqual(reminders.map(\.fireDate), [due])
        XCTAssertEqual(reminders.first?.isTimed, true)
    }

    func testDatedTaskFiresInTheMorning() {
        let reminders = plan([TodoItem(title: "Bins", dueDate: Fixture.date(2026, 12, 3, 17, 45))])
        XCTAssertEqual(reminders.map(\.fireDate), [Fixture.date(2026, 12, 3, 9, 0)])
        XCTAssertEqual(reminders.first?.isTimed, false)
    }

    func testSkipsPastCompletedAndUndatedTasks() {
        let reminders = plan([
            TodoItem(title: "Morning already gone", dueDate: Fixture.date(2026, 12, 2)),
            TodoItem(title: "Earlier today", dueDate: Fixture.date(2026, 12, 2, 9, 30), hasDueTime: true),
            TodoItem(title: "Done", isCompleted: true, dueDate: Fixture.date(2026, 12, 5, 9, 0), hasDueTime: true),
            TodoItem(title: "No date"),
        ])
        XCTAssertTrue(reminders.isEmpty)
    }

    func testSoonestFirstAndCapped() {
        let todos = (1...60).map { offset in
            TodoItem(title: "Task \(offset)", dueDate: now.addingTimeInterval(TimeInterval(3_600 * (61 - offset))), hasDueTime: true)
        }
        let reminders = plan(todos)
        XCTAssertEqual(reminders.count, ReminderPlan.limit)
        XCTAssertEqual(reminders.first?.title, "Task 60")
        XCTAssertEqual(reminders.map(\.fireDate), reminders.map(\.fireDate).sorted())
    }
}
