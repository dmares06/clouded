import XCTest

final class TodoItemTests: XCTestCase {
    private let calendar = Fixture.calendar
    private let now = Fixture.now

    func testDecodesTasksSavedBeforeNewFieldsExisted() throws {
        let json = #"[{"id":"8E2C1F0A-6C3B-4B8E-9E0A-1D2C3B4A5F60","title":"Old task","isCompleted":false,"createdAt":"2026-01-01T00:00:00Z"}]"#
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let items = try decoder.decode([TodoItem].self, from: Data(json.utf8))
        XCTAssertEqual(items.first?.title, "Old task")
        XCTAssertEqual(items.first?.hasDueTime, false)
        XCTAssertNil(items.first?.recurrence)
        XCTAssertEqual(items.first?.focusMinutes, 0)
    }

    func testUnknownRepeatRuleIsDroppedNotFatal() throws {
        let json = #"{"id":"8E2C1F0A-6C3B-4B8E-9E0A-1D2C3B4A5F60","title":"Future","isCompleted":false,"createdAt":"2026-01-01T00:00:00Z","recurrence":"fortnightly"}"#
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let item = try decoder.decode(TodoItem.self, from: Data(json.utf8))
        XCTAssertNil(item.recurrence)
    }

    func testRoundTripsNewFields() throws {
        let item = TodoItem(title: "Standup", dueDate: now, hasDueTime: true, recurrence: .weekdays, focusMinutes: 50)
        let decoded = try JSONDecoder().decode(TodoItem.self, from: JSONEncoder().encode(item))
        XCTAssertEqual(decoded, item)
    }

    func testDueTimeNeedsADueDate() {
        XCTAssertFalse(TodoItem(title: "No date", hasDueTime: true).hasDueTime)
        let timed = TodoItem(title: "Timed", dueDate: now, hasDueTime: true)
        XCTAssertFalse(timed.withDueDate(nil, hasTime: true).hasDueTime)
    }

    func testDatedTaskIsOverdueOnlyAfterItsDay() {
        let dueToday = TodoItem(title: "Today", dueDate: Fixture.date(2026, 12, 2))
        let dueYesterday = TodoItem(title: "Yesterday", dueDate: Fixture.date(2026, 12, 1))
        XCTAssertFalse(dueToday.isOverdue(at: now, calendar: calendar))
        XCTAssertTrue(dueYesterday.isOverdue(at: now, calendar: calendar))
    }

    func testTimedTaskIsOverdueOnceItsTimePasses() {
        let earlier = TodoItem(title: "9am", dueDate: Fixture.date(2026, 12, 2, 9, 0), hasDueTime: true)
        let later = TodoItem(title: "3pm", dueDate: Fixture.date(2026, 12, 2, 15, 0), hasDueTime: true)
        XCTAssertTrue(earlier.isOverdue(at: now, calendar: calendar))
        XCTAssertFalse(later.isOverdue(at: now, calendar: calendar))
        XCTAssertFalse(earlier.toggled().isOverdue(at: now, calendar: calendar))
    }

    func testNextOccurrenceIsAFreshOpenTask() throws {
        let category = UUID()
        let done = TodoItem(
            title: "Water plants", categoryID: category, dueDate: Fixture.date(2026, 12, 2, 8, 0),
            hasDueTime: true, recurrence: .daily, focusMinutes: 25
        )
        let next = try XCTUnwrap(done.nextOccurrence(after: now, calendar: calendar))
        XCTAssertNotEqual(next.id, done.id)
        XCTAssertEqual(next.title, "Water plants")
        XCTAssertEqual(next.categoryID, category)
        XCTAssertEqual(next.dueDate, Fixture.date(2026, 12, 3, 8, 0))
        XCTAssertTrue(next.hasDueTime)
        XCTAssertEqual(next.recurrence, .daily)
        XCTAssertFalse(next.isCompleted)
        XCTAssertEqual(next.focusMinutes, 0)
        XCTAssertNil(TodoItem(title: "One-off").nextOccurrence(after: now, calendar: calendar))
    }
}
