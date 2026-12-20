import XCTest

final class GoalStepsTests: XCTestCase {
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

    private func addGoal(_ title: String) throws -> GoalItem {
        store.addGoal(title: title)
        return try XCTUnwrap(store.goals.first { $0.title == title })
    }

    func testProgressCountsAGoalsOwnSteps() throws {
        let goal = try addGoal("Dunk a basketball")
        let other = try addGoal("Read more")
        let first = try XCTUnwrap(store.addTodo(title: "Measure vertical", goalID: goal.id))
        _ = try XCTUnwrap(store.addTodo(title: "Squats", goalID: goal.id))
        _ = try XCTUnwrap(store.addTodo(title: "Pick a book", goalID: other.id))
        _ = try XCTUnwrap(store.addTodo(title: "Unrelated"))

        XCTAssertEqual(store.progress(for: goal.id).total, 2)
        XCTAssertEqual(store.progress(for: goal.id).done, 0)
        XCTAssertEqual(store.progress(for: goal.id).fraction, 0)

        store.toggleTodo(first)

        XCTAssertEqual(store.progress(for: goal.id).done, 1)
        XCTAssertEqual(store.progress(for: goal.id).fraction, 0.5)
        XCTAssertEqual(store.progress(for: other.id).done, 0)
    }

    func testAGoalWithoutStepsHasNoProgress() throws {
        let goal = try addGoal("Empty")
        XCTAssertEqual(store.progress(for: goal.id).total, 0)
        XCTAssertEqual(store.progress(for: goal.id).fraction, 0)
    }

    func testStepsListOpenOnesBySoonestDueThenFinishedOnes() throws {
        let goal = try addGoal("Run a 10k")
        let later = try XCTUnwrap(store.addTodo(title: "Long run", dueDate: Fixture.date(2026, 12, 20), goalID: goal.id))
        let undated = try XCTUnwrap(store.addTodo(title: "Buy shoes", goalID: goal.id))
        let sooner = try XCTUnwrap(store.addTodo(title: "Easy run", dueDate: Fixture.date(2026, 12, 5), goalID: goal.id))
        let finished = try XCTUnwrap(store.addTodo(title: "Sign up", goalID: goal.id))
        store.toggleTodo(finished)

        XCTAssertEqual(store.steps(for: goal.id).map(\.id), [sooner.id, later.id, undated.id, finished.id])
    }

    func testAStepAddedFromTextReadsItsDate() throws {
        let goal = try addGoal("Run a 10k")
        let step = try XCTUnwrap(store.addSmartTodo(text: "Easy run tomorrow", goalID: goal.id, now: Fixture.now))
        XCTAssertEqual(step.goalID, goal.id)
        XCTAssertNotNil(step.dueDate)
    }

    func testARoutinesNextOccurrenceStaysOnTheGoal() throws {
        let goal = try addGoal("Run a 10k")
        let run = try XCTUnwrap(store.addTodo(title: "Easy run", dueDate: Date(), recurrence: .daily, goalID: goal.id))

        store.toggleTodo(run)

        XCTAssertEqual(store.steps(for: goal.id).count, 2)
        XCTAssertEqual(store.progress(for: goal.id), GoalProgress(steps: store.todos))
        XCTAssertEqual(store.progress(for: goal.id).done, 1)
    }

    func testGoalStepsStayInsideTheirGoal() throws {
        let goal = try addGoal("Run a 10k")
        let today = Date()
        _ = try XCTUnwrap(store.addTodo(title: "Easy run", dueDate: today, goalID: goal.id))
        _ = try XCTUnwrap(store.addTodo(title: "Buy shoes", goalID: goal.id))
        let finishedStep = try XCTUnwrap(store.addTodo(title: "Sign up", goalID: goal.id))
        store.toggleTodo(finishedStep)
        _ = try XCTUnwrap(store.addTodo(title: "Call mom", dueDate: today))

        let snapshot = ProgressSnapshot(store: store, now: today)

        XCTAssertEqual(snapshot.openTasks.map(\.title), ["Call mom"])
        XCTAssertEqual(snapshot.dueTodayOpen, 1)
        XCTAssertEqual(snapshot.completedToday, 0)
        XCTAssertEqual(snapshot.activeGoals.first?.openSteps, 2)
    }

    func testAGoalWithEveryStepDoneHasNothingLeft() throws {
        let goal = try addGoal("Read more")
        let step = try XCTUnwrap(store.addTodo(title: "Pick a book", goalID: goal.id))
        store.toggleTodo(step)

        XCTAssertEqual(ProgressSnapshot(store: store).activeGoals.first?.openSteps, 0)
    }

    func testClearingDoneTasksKeepsFinishedGoalSteps() throws {
        let goal = try addGoal("Run a 10k")
        let step = try XCTUnwrap(store.addTodo(title: "Sign up", goalID: goal.id))
        let chore = try XCTUnwrap(store.addTodo(title: "Laundry"))
        store.toggleTodo(step)
        store.toggleTodo(chore)

        store.clearCompleted()

        XCTAssertEqual(store.todos.map(\.title), ["Sign up"])
        XCTAssertEqual(store.progress(for: goal.id).done, 1)
    }

    func testDeletingAGoalKeepsItsStepsAsPlainTasks() throws {
        let goal = try addGoal("Dunk a basketball")
        _ = try XCTUnwrap(store.addTodo(title: "Squats", goalID: goal.id))

        store.deleteGoal(goal)

        XCTAssertEqual(store.todos.map(\.title), ["Squats"])
        XCTAssertNil(store.todos.first?.goalID)
    }

    func testClearingAchievedGoalsUnlinksTheirSteps() throws {
        let achieved = try addGoal("Done goal")
        let open = try addGoal("Open goal")
        _ = try XCTUnwrap(store.addTodo(title: "Old step", goalID: achieved.id))
        _ = try XCTUnwrap(store.addTodo(title: "Next step", goalID: open.id))
        store.toggleGoal(achieved)

        store.clearCompletedGoals()

        XCTAssertNil(store.todos.first { $0.title == "Old step" }?.goalID)
        XCTAssertEqual(store.todos.first { $0.title == "Next step" }?.goalID, open.id)
    }

    func testTheTargetDateIsSavedAndSurvivesEdits() throws {
        let goal = try addGoal("Dunk a basketball")
        let target = Fixture.date(2027, 4, 1)

        store.setGoalTargetDate(goal, date: target)
        store.updateGoal(try XCTUnwrap(store.goals.first), title: "Dunk")
        store.toggleGoal(try XCTUnwrap(store.goals.first))

        let reloaded = DataStore(directory: directory, seedDefaultCategories: false)
        let saved = try XCTUnwrap(reloaded.goals.first)
        XCTAssertEqual(saved.title, "Dunk")
        XCTAssertEqual(saved.targetDate, target)
        XCTAssertTrue(saved.isCompleted)

        reloaded.setGoalTargetDate(saved, date: nil)
        XCTAssertNil(reloaded.goals.first?.targetDate)
    }

    func testDaysLeftCountsWholeDays() {
        let goal = GoalItem(title: "Goal", targetDate: Fixture.date(2026, 12, 12))
        XCTAssertEqual(goal.daysLeft(from: Fixture.now, calendar: Fixture.calendar), 10)
        XCTAssertEqual(goal.daysLeft(from: Fixture.date(2026, 12, 12, 23, 0), calendar: Fixture.calendar), 0)
        XCTAssertEqual(goal.daysLeft(from: Fixture.date(2026, 12, 14, 1, 0), calendar: Fixture.calendar), -2)
        XCTAssertNil(GoalItem(title: "No target").daysLeft())
    }

    func testTasksAndGoalsSavedBeforeTheseFieldsStillLoad() throws {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let oldTask = Data("""
        {"id":"0F1E2D3C-4B5A-4978-8695-A4B3C2D1E0F9","title":"Old","isCompleted":false,"createdAt":"2026-12-02T10:00:00Z"}
        """.utf8)
        let oldGoal = Data("""
        {"id":"0A0B0C0D-1111-4222-8333-444455556666","title":"Old goal","isCompleted":false,"createdAt":"2026-12-02T10:00:00Z"}
        """.utf8)

        XCTAssertNil(try decoder.decode(TodoItem.self, from: oldTask).goalID)
        XCTAssertNil(try decoder.decode(GoalItem.self, from: oldGoal).targetDate)
    }
}
