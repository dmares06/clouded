import XCTest

final class DataStoreTests: XCTestCase {
    private var directory: URL!
    private var store: DataStore!

    override func setUpWithError() throws {
        directory = try Fixture.temporaryDirectory()
        store = DataStore(directory: directory, seedDefaultCategories: false)
    }

    override func tearDownWithError() throws {
        store = nil
        try? FileManager.default.removeItem(at: directory)
    }

    func testCompletingARepeatingTaskAddsTheNextOne() throws {
        let yesterday = Calendar.current.date(byAdding: .day, value: -1, to: Calendar.current.startOfDay(for: Date()))
        let task = try XCTUnwrap(store.addTodo(title: "Water plants", dueDate: yesterday, recurrence: .daily))

        store.toggleTodo(task)

        XCTAssertEqual(store.todos.count, 2)
        let done = try XCTUnwrap(store.todos.first { $0.id == task.id })
        let next = try XCTUnwrap(store.todos.first { $0.id != task.id })
        XCTAssertTrue(done.isCompleted)
        XCTAssertFalse(next.isCompleted)
        XCTAssertEqual(next.recurrence, .daily)
        XCTAssertTrue(try XCTUnwrap(next.dueDate) > Date())
    }

    func testUncheckingRemovesTheNextOneAndRecheckingAddsItBack() throws {
        let task = try XCTUnwrap(store.addTodo(title: "Stretch", dueDate: Date(), recurrence: .daily))
        store.toggleTodo(task)
        XCTAssertEqual(store.todos.count, 2)
        store.toggleTodo(task)
        XCTAssertEqual(store.todos.map(\.id), [task.id], "un-checking puts things back as they were")
        XCTAssertEqual(store.todos.first?.recurrence, .daily)
        store.toggleTodo(task)
        XCTAssertEqual(store.todos.count, 2)
    }

    func testUncheckingKeepsANextOccurrenceTheUserEdited() throws {
        let task = try XCTUnwrap(store.addTodo(title: "Stretch", dueDate: Date(), recurrence: .daily))
        store.toggleTodo(task)
        let next = try XCTUnwrap(store.todos.first { $0.id != task.id })
        store.updateTodo(next, title: "Stretch for longer")
        store.toggleTodo(task)
        XCTAssertEqual(store.todos.count, 2)
    }

    func testTwoDevicesCompletingTheSameTaskCreateTheSameNextOne() throws {
        let task = TodoItem(title: "Water plants", dueDate: Date(), recurrence: .daily)
        let now = Date()
        let onPhone = try XCTUnwrap(task.nextOccurrence(after: now))
        let onMac = try XCTUnwrap(task.nextOccurrence(after: now.addingTimeInterval(90)))
        XCTAssertEqual(onPhone.id, onMac.id, "same id means iCloud merges them instead of keeping two")
        XCTAssertNotEqual(onPhone.id, task.id)
    }

    func testMovingATimedTaskToAnotherDayKeepsItsTime() throws {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        let due = try XCTUnwrap(calendar.date(bySettingHour: 15, minute: 30, second: 0, of: today))
        let task = try XCTUnwrap(store.addTodo(title: "Call", dueDate: due, hasDueTime: true))
        let nextWeek = try XCTUnwrap(calendar.date(byAdding: .day, value: 7, to: today))

        // What the Mac's date picker does: a new day, nothing said about the time.
        store.setTaskDueDate(task, date: nextWeek, calendarManager: nil)

        let moved = try XCTUnwrap(store.todos.first)
        XCTAssertTrue(moved.hasDueTime)
        XCTAssertEqual(moved.dueDate, calendar.date(bySettingHour: 15, minute: 30, second: 0, of: nextWeek))
    }

    func testChangingTheDateWithoutACalendarKeepsTheMacsEventLink() throws {
        final class FakeCalendar: CalendarEventWriting {
            func createAllDayEvent(title: String, date: Date) -> String? { "event-1" }
            func deleteEvent(identifier: String) {}
        }
        let task = try XCTUnwrap(store.addTodo(title: "Renew passport"))
        store.setTaskDueDate(task, date: Date(), calendarManager: FakeCalendar())
        XCTAssertEqual(store.todos.first?.calendarEventID, "event-1")

        store.setTaskDueDate(task, date: Date().addingTimeInterval(86_400), calendarManager: nil)

        XCTAssertEqual(store.todos.first?.calendarEventID, "event-1")
    }

    func testOneOffTaskJustCompletes() throws {
        let task = try XCTUnwrap(store.addTodo(title: "Once"))
        store.toggleTodo(task)
        XCTAssertEqual(store.todos.count, 1)
        XCTAssertEqual(store.todos.first?.isCompleted, true)
    }

    func testSmartTodoSetsDateAndCategory() throws {
        store.addCategory(name: "Health", colorHex: "#EC407A")
        let health = try XCTUnwrap(store.categories.first)

        let task = try XCTUnwrap(store.addSmartTodo(text: "Book dentist appointment tomorrow at 3pm"))

        XCTAssertEqual(task.title, "Book dentist appointment")
        XCTAssertEqual(task.categoryID, health.id)
        XCTAssertTrue(task.hasDueTime)
        let due = try XCTUnwrap(task.dueDate)
        XCTAssertTrue(Calendar.current.isDateInTomorrow(due))
        XCTAssertEqual(Calendar.current.component(.hour, from: due), 15)
    }

    func testChosenCategoryWinsOverSuggestion() throws {
        store.addCategory(name: "Health", colorHex: "#EC407A")
        store.addCategory(name: "Work", colorHex: "#5C6BC0")
        let work = try XCTUnwrap(store.categories.last)
        let task = try XCTUnwrap(store.addSmartTodo(text: "Dentist checkup", categoryID: work.id))
        XCTAssertEqual(task.categoryID, work.id)
    }

    func testDueTimeAndFocusMinutesPersistAcrossReload() throws {
        let task = try XCTUnwrap(store.addTodo(title: "Write report"))
        let due = Date(timeIntervalSince1970: 1_800_000_000)
        store.setTaskDueDate(task, date: due, hasTime: true, calendarManager: nil)
        store.setTaskRecurrence(task, recurrence: .weekly)
        store.addFocusMinutes(25, toTask: task.id)
        store.addFocusMinutes(25, toTask: UUID())

        let reloaded = DataStore(directory: directory, seedDefaultCategories: false)
        let saved = try XCTUnwrap(reloaded.todos.first)
        XCTAssertEqual(saved.dueDate, due)
        XCTAssertTrue(saved.hasDueTime)
        XCTAssertEqual(saved.recurrence, .weekly)
        XCTAssertEqual(saved.focusMinutes, 25)
    }

    func testChangesAreReportedForSync() throws {
        final class Recorder: DataStoreChangeObserver {
            var saved: Set<SyncRecordRef> = []
            func dataStore(_ store: DataStore, didChange changes: DataStoreChangeSet) {
                saved.formUnion(changes.saved)
            }
        }
        let recorder = Recorder()
        store.changeObserver = recorder
        let task = try XCTUnwrap(store.addTodo(title: "Repeat", dueDate: Date(), recurrence: .daily))
        recorder.saved = []

        store.toggleTodo(task)

        let todoChanges = recorder.saved.filter { $0.kind == .todo }
        XCTAssertEqual(todoChanges.count, 2, "both the finished task and its next occurrence must sync")
    }
}
