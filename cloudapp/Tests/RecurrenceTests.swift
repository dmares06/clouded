import XCTest

final class RecurrenceTests: XCTestCase {
    private let calendar = Fixture.calendar
    private let now = Fixture.now

    func testDailyMovesToTomorrow() {
        let next = Recurrence.daily.nextDate(after: Fixture.date(2026, 12, 2, 9, 0), now: now, calendar: calendar)
        XCTAssertEqual(next, Fixture.date(2026, 12, 3, 9, 0))
    }

    func testOverdueDailySkipsToTomorrowNotThePast() {
        let next = Recurrence.daily.nextDate(after: Fixture.date(2026, 11, 20), now: now, calendar: calendar)
        XCTAssertEqual(next, Fixture.date(2026, 12, 3))
    }

    func testCompletingEarlyStillAdvancesPastToday() {
        // Due today at 18:00, completed at 10:00: the next one is tomorrow, not later today.
        let next = Recurrence.daily.nextDate(after: Fixture.date(2026, 12, 2, 18, 0), now: now, calendar: calendar)
        XCTAssertEqual(next, Fixture.date(2026, 12, 3, 18, 0))
    }

    func testWeekdaysSkipTheWeekend() {
        let friday = Fixture.date(2026, 12, 4)
        let next = Recurrence.weekdays.nextDate(after: friday, now: friday, calendar: calendar)
        XCTAssertEqual(next, Fixture.date(2026, 12, 7))
    }

    func testWeeklyKeepsTheWeekday() {
        let lastMonday = Fixture.date(2026, 11, 23)
        let next = Recurrence.weekly.nextDate(after: lastMonday, now: now, calendar: calendar)
        XCTAssertEqual(next, Fixture.date(2026, 12, 7))
    }

    func testMonthlyFromTheThirtyFirstDoesNotDriftWithinOneJump() {
        // Overdue since 31 January: the next one after 2 December is 31 December, not the 28th.
        let next = Recurrence.monthly.nextDate(after: Fixture.date(2026, 1, 31), now: now, calendar: calendar)
        XCTAssertEqual(next, Fixture.date(2026, 12, 31))
    }

    func testMonthlyAndYearly() {
        XCTAssertEqual(
            Recurrence.monthly.nextDate(after: Fixture.date(2026, 12, 2), now: now, calendar: calendar),
            Fixture.date(2027, 1, 2)
        )
        XCTAssertEqual(
            Recurrence.yearly.nextDate(after: Fixture.date(2026, 12, 2), now: now, calendar: calendar),
            Fixture.date(2027, 12, 2)
        )
    }
}
