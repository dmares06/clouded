import XCTest

final class SmartCaptureTests: XCTestCase {
    private let calendar = Fixture.calendar
    private let now = Fixture.now   // Wednesday 2 Dec 2026, 10:00

    private func parse(_ text: String) -> ParsedTask {
        SmartCapture.parse(text, now: now, calendar: calendar)
    }

    func testPlainTextIsLeftAlone() {
        let parsed = parse("Buy sun screen and a sat nav")
        XCTAssertEqual(parsed.title, "Buy sun screen and a sat nav")
        XCTAssertNil(parsed.dueDate)
        XCTAssertNil(parsed.recurrence)
    }

    func testWeekdayName() {
        let parsed = parse("call mom Friday")
        XCTAssertEqual(parsed.title, "call mom")
        XCTAssertEqual(parsed.dueDate, Fixture.date(2026, 12, 4))
        XCTAssertFalse(parsed.hasDueTime)
    }

    func testSameWeekdayMeansNextWeek() {
        XCTAssertEqual(parse("Team lunch on Wednesday").dueDate, Fixture.date(2026, 12, 9))
    }

    func testTomorrowWithTime() {
        let parsed = parse("Dentist tomorrow at 3:30pm")
        XCTAssertEqual(parsed.title, "Dentist")
        XCTAssertEqual(parsed.dueDate, Fixture.date(2026, 12, 3, 15, 30))
        XCTAssertTrue(parsed.hasDueTime)
    }

    func testBareTimeIsTodayOrTomorrow() {
        XCTAssertEqual(parse("Call the bank at 2pm").dueDate, Fixture.date(2026, 12, 2, 14, 0))
        XCTAssertEqual(parse("Stretch at 9am").dueDate, Fixture.date(2026, 12, 3, 9, 0))
    }

    func testAtHourWithoutMeridiemAssumesAfternoon() {
        let parsed = parse("Meet Sam at 5")
        XCTAssertEqual(parsed.title, "Meet Sam")
        XCTAssertEqual(parsed.dueDate, Fixture.date(2026, 12, 2, 17, 0))
    }

    func testNumbersThatAreNotTimesAreKept() {
        XCTAssertNil(parse("Look at 3 apartments").dueDate)
        XCTAssertNil(parse("Write 5 amazing headlines").dueDate)
        XCTAssertEqual(parse("Look at 3 apartments").title, "Look at 3 apartments")
    }

    func testMonthAndDayRollsToNextYearWhenPast() {
        XCTAssertEqual(parse("Renew passport Dec 15").dueDate, Fixture.date(2026, 12, 15))
        XCTAssertEqual(parse("File taxes March 3rd").dueDate, Fixture.date(2027, 3, 3))
        XCTAssertNil(parse("We may need 5 chairs").dueDate)
    }

    func testRelativeDays() {
        XCTAssertEqual(parse("Follow up in 3 days").dueDate, Fixture.date(2026, 12, 5))
        XCTAssertEqual(parse("Plan trip next week").dueDate, Fixture.date(2026, 12, 9))
        XCTAssertEqual(parse("Send invoice today").dueDate, Fixture.date(2026, 12, 2))
    }

    func testPossessivesAreNotDates() {
        XCTAssertNil(parse("Review today's agenda").dueDate)
        XCTAssertEqual(parse("Prep for Monday's meeting").title, "Prep for Monday's meeting")
        XCTAssertNil(parse("Prep for Monday's meeting").dueDate)
        XCTAssertEqual(parse("Draft next week's report").title, "Draft next week's report")
    }

    func testLookAlikesKeepTheirWords() {
        for text in ["Read John 3:16", "Meet at 15", "Dinner Feb 30", "Buy everyday essentials", "Mix at a ratio 1:30"] {
            let parsed = parse(text)
            XCTAssertEqual(parsed.title, text)
            XCTAssertNil(parsed.dueDate, text)
            XCTAssertNil(parsed.recurrence, text)
        }
    }

    func testClockTimeNeedsALeadIn() {
        XCTAssertEqual(parse("Standup at 15:00").dueDate, Fixture.date(2026, 12, 2, 15, 0))
    }

    func testRepeatRules() {
        let daily = parse("Water plants every day")
        XCTAssertEqual(daily.title, "Water plants")
        XCTAssertEqual(daily.recurrence, .daily)
        XCTAssertEqual(daily.dueDate, Fixture.date(2026, 12, 2))

        let weekly = parse("Take out bins every Monday at 7am")
        XCTAssertEqual(weekly.title, "Take out bins")
        XCTAssertEqual(weekly.recurrence, .weekly)
        XCTAssertEqual(weekly.dueDate, Fixture.date(2026, 12, 7, 7, 0))

        XCTAssertEqual(parse("Timesheet every weekday").recurrence, .weekdays)
        XCTAssertEqual(parse("Pay rent monthly").recurrence, .monthly)
    }

    func testAdjectivesAreNotRepeatRules() {
        let parsed = parse("Send weekly report")
        XCTAssertNil(parsed.recurrence)
        XCTAssertEqual(parsed.title, "Send weekly report")
    }

    func testDateOnlyTextKeepsItsTitle() {
        XCTAssertEqual(parse("tomorrow").title, "tomorrow")
    }

    // MARK: Category suggestion

    private let health = TaskCategory(name: "Health", colorHex: "#EC407A")
    private let errands = TaskCategory(name: "Errands", colorHex: "#66BB6A")
    private let work = TaskCategory(name: "Work", colorHex: "#5C6BC0")

    func testSuggestsFromHintWords() {
        let id = SmartCapture.suggestCategory(for: "Book dentist appointment", categories: [health, errands, work], todos: [])
        XCTAssertEqual(id, health.id)
    }

    func testSuggestsFromPastTasks() {
        let history = [
            TodoItem(title: "Quarterly roadmap draft", categoryID: work.id),
            TodoItem(title: "Roadmap feedback", categoryID: work.id),
        ]
        let id = SmartCapture.suggestCategory(for: "Finish roadmap draft", categories: [health, errands, work], todos: history)
        XCTAssertEqual(id, work.id)
    }

    func testCategoryNameWithNoRealWordsDoesNotMatchEverything() {
        let rnd = TaskCategory(name: "R&D", colorHex: "#000000")
        XCTAssertNil(SmartCapture.suggestCategory(for: "Buy milk", categories: [rnd, work], todos: []))
    }

    func testNoSuggestionWhenUnclear() {
        XCTAssertNil(SmartCapture.suggestCategory(for: "Think", categories: [health, errands, work], todos: []))
        XCTAssertNil(SmartCapture.suggestCategory(for: "Something vague", categories: [health, errands, work], todos: []))
    }
}
