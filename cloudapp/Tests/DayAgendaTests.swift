import XCTest

final class DayAgendaTests: XCTestCase {
    private let day = Fixture.date(2026, 12, 3)

    private func event(_ title: String, _ startHour: Int, _ endHour: Int, dayOfMonth: Int = 3) -> UpcomingEvent {
        UpcomingEvent(
            id: title, title: title,
            start: Fixture.date(2026, 12, dayOfMonth, startHour), end: Fixture.date(2026, 12, dayOfMonth, endHour),
            location: nil, colorHex: nil
        )
    }

    private func agenda(events: [UpcomingEvent] = [], tasks: [TodoItem] = [], excluding: UUID? = nil) -> DayAgenda {
        DayAgenda(day: day, events: events, tasks: tasks, excluding: excluding, calendar: Fixture.calendar)
    }

    func testEventsAndTimedTasksAreListedInTimeOrder() {
        let call = TodoItem(title: "Call bank", dueDate: Fixture.date(2026, 12, 3, 11, 0), hasDueTime: true)
        let result = agenda(events: [event("Dentist", 15, 16), event("Standup", 9, 10)], tasks: [call])

        XCTAssertEqual(result.timed.map(\.title), ["Standup", "Call bank", "Dentist"])
        XCTAssertTrue(result.anytime.isEmpty)
        XCTAssertFalse(result.isEmpty)
    }

    func testOnlyTheDaysOwnOpenTasksAndEventsAreUsed() {
        let untimed = TodoItem(title: "Laundry", dueDate: day)
        let done = TodoItem(title: "Done", isCompleted: true, dueDate: Fixture.date(2026, 12, 3, 9, 0), hasDueTime: true)
        let tomorrow = TodoItem(title: "Tomorrow", dueDate: Fixture.date(2026, 12, 4, 9, 0), hasDueTime: true)
        let undated = TodoItem(title: "Someday")
        let result = agenda(events: [event("Other day", 9, 10, dayOfMonth: 4)], tasks: [untimed, done, tomorrow, undated])

        XCTAssertTrue(result.timed.isEmpty)
        XCTAssertEqual(result.anytime.map(\.title), ["Laundry"])
    }

    func testTheTaskBeingEditedIsLeftOut() {
        let editing = TodoItem(title: "Me", dueDate: Fixture.date(2026, 12, 3, 9, 0), hasDueTime: true)
        XCTAssertTrue(agenda(tasks: [editing], excluding: editing.id).isEmpty)
    }

    func testATimeInsideAnEventIsAConflictAndOneAfterItIsNot() {
        let result = agenda(events: [event("Dentist", 15, 16)])

        XCTAssertEqual(result.conflicts(at: Fixture.date(2026, 12, 3, 15, 30)).map(\.title), ["Dentist"])
        XCTAssertEqual(result.conflicts(at: Fixture.date(2026, 12, 3, 14, 45)).map(\.title), ["Dentist"], "a half-hour task would run into it")
        XCTAssertTrue(result.conflicts(at: Fixture.date(2026, 12, 3, 16, 0)).isEmpty)
        XCTAssertTrue(result.conflicts(at: Fixture.date(2026, 12, 3, 14, 30)).isEmpty)
    }
}
