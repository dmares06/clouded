import XCTest

final class EventDraftTests: XCTestCase {
    private let calendar = Fixture.calendar
    private let now = Fixture.now   // Wednesday 2 Dec 2026, 10:00

    private func draft(_ title: String = "Dentist", at now: Date? = nil) -> EventDraft {
        EventDraft(now: now ?? self.now, calendar: calendar).with(title: title)
    }

    // MARK: Defaults

    func testStartsAtTheNextFullHourAndLastsAnHour() {
        let draft = EventDraft(now: Fixture.date(2026, 12, 2, 10, 20), calendar: calendar)
        XCTAssertEqual(draft.start, Fixture.date(2026, 12, 2, 11, 0))
        XCTAssertEqual(draft.end, Fixture.date(2026, 12, 2, 12, 0))
        XCTAssertFalse(draft.isAllDay)
    }

    func testOnTheHourStillStartsAnHourLater() {
        let draft = EventDraft(now: now, calendar: calendar)
        XCTAssertEqual(draft.start, Fixture.date(2026, 12, 2, 11, 0))
    }

    func testLateEveningRollsIntoTomorrow() {
        let draft = EventDraft(now: Fixture.date(2026, 12, 2, 23, 30), calendar: calendar)
        XCTAssertEqual(draft.start, Fixture.date(2026, 12, 3, 0, 0))
        XCTAssertEqual(draft.end, Fixture.date(2026, 12, 3, 1, 0))
    }

    // MARK: Validation

    func testNeedsATitle() {
        XCTAssertEqual(draft("").problem, .missingTitle)
        XCTAssertEqual(draft("   \n").problem, .missingTitle)
        XCTAssertNil(draft("Dentist").problem)
    }

    func testTitleAndLocationAreTrimmed() {
        let draft = draft("  Dentist \n").with(location: "  ")
        XCTAssertEqual(draft.trimmedTitle, "Dentist")
        XCTAssertNil(draft.trimmedLocation)
        XCTAssertEqual(draft.with(location: " Main St ").trimmedLocation, "Main St")
    }

    func testEndMustBeAfterStart() {
        let same = draft().with(end: Fixture.date(2026, 12, 2, 11, 0))
        let earlier = draft().with(end: Fixture.date(2026, 12, 2, 9, 0))
        XCTAssertEqual(same.problem, .endsBeforeStart)
        XCTAssertEqual(earlier.problem, .endsBeforeStart)
    }

    func testAllDayIgnoresTheTimes() {
        let draft = draft().with(end: Fixture.date(2026, 12, 2, 9, 0)).with(isAllDay: true)
        XCTAssertNil(draft.problem)
    }

    func testAMissingTitleIsReportedBeforeTheTimes() {
        XCTAssertEqual(draft("").with(end: Fixture.date(2026, 12, 2, 9, 0)).problem, .missingTitle)
    }

    // MARK: Changing the day and time

    func testMovingToAnotherDayKeepsTheClockTimes() {
        let moved = draft().moved(toDay: Fixture.date(2026, 12, 18, 15, 45), calendar: calendar)
        XCTAssertEqual(moved.start, Fixture.date(2026, 12, 18, 11, 0))
        XCTAssertEqual(moved.end, Fixture.date(2026, 12, 18, 12, 0))
    }

    func testMovingTheDayKeepsALongerEvent() {
        let long = draft().with(end: Fixture.date(2026, 12, 2, 14, 30))
        let moved = long.moved(toDay: Fixture.date(2027, 1, 4), calendar: calendar)
        XCTAssertEqual(moved.start, Fixture.date(2027, 1, 4, 11, 0))
        XCTAssertEqual(moved.end, Fixture.date(2027, 1, 4, 14, 30))
    }

    func testChangingTheStartKeepsTheLength() {
        let long = draft().with(end: Fixture.date(2026, 12, 2, 12, 30))   // 90 minutes
        let later = long.starting(at: Fixture.date(2026, 12, 2, 15, 0))
        XCTAssertEqual(later.start, Fixture.date(2026, 12, 2, 15, 0))
        XCTAssertEqual(later.end, Fixture.date(2026, 12, 2, 16, 30))
    }

    func testChangingTheStartOfABrokenDraftGoesBackToAnHour() {
        let broken = draft().with(end: Fixture.date(2026, 12, 2, 9, 0))
        let fixed = broken.starting(at: Fixture.date(2026, 12, 2, 15, 0))
        XCTAssertEqual(fixed.end, Fixture.date(2026, 12, 2, 16, 0))
        XCTAssertNil(fixed.problem)
    }

    func testEndTimeIsReadOnTheStartDay() {
        // The picker hands back the chosen time on whatever date it was holding.
        let picked = Fixture.date(2026, 12, 9, 13, 15)
        let draft = draft().ending(atTimeOf: picked, calendar: calendar)
        XCTAssertEqual(draft.end, Fixture.date(2026, 12, 2, 13, 15))
        XCTAssertFalse(draft.endsOnALaterDay(calendar: calendar))
    }

    func testAnEndTimeBeforeTheStartRunsPastMidnight() {
        let late = draft().starting(at: Fixture.date(2026, 12, 2, 23, 0))
        let draft = late.ending(atTimeOf: Fixture.date(2026, 12, 2, 0, 30), calendar: calendar)
        XCTAssertEqual(draft.end, Fixture.date(2026, 12, 3, 0, 30))
        XCTAssertTrue(draft.endsOnALaterDay(calendar: calendar))
        XCTAssertNil(draft.problem)
    }

    func testPullingTheEndBackFromTheNextDayReturnsToTheStartDay() {
        // 11 PM to midnight, then the end is changed to 11:45 PM: 45 minutes, not 24 hours more.
        let late = draft().starting(at: Fixture.date(2026, 12, 2, 23, 0))
        XCTAssertEqual(late.end, Fixture.date(2026, 12, 3, 0, 0))
        let draft = late.ending(atTimeOf: Fixture.date(2026, 12, 3, 23, 45), calendar: calendar)
        XCTAssertEqual(draft.end, Fixture.date(2026, 12, 2, 23, 45))
    }

    func testMovingAcrossADaylightSavingChangeKeepsTheClockTimeAndLength() {
        var newYork = Calendar(identifier: .gregorian)
        newYork.timeZone = TimeZone(identifier: "America/New_York") ?? .gmt
        func local(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
            newYork.date(from: DateComponents(year: 2027, month: 3, day: day, hour: hour, minute: minute)) ?? Date()
        }
        // Clocks go forward on Sunday 14 March 2027.
        let saturday = EventDraft(now: local(13, 10, 20), calendar: newYork).with(title: "Brunch")
        let sunday = saturday.moved(toDay: local(14, 0), calendar: newYork)
        XCTAssertEqual(sunday.start, local(14, 11))
        XCTAssertEqual(sunday.end.timeIntervalSince(sunday.start), EventDraft.defaultLength)

        let allDay = sunday.with(isAllDay: true).span(calendar: newYork)
        XCTAssertEqual(allDay.start, local(14, 0))
        XCTAssertEqual(allDay.end, local(14, 23, 59))
    }

    func testChangesDoNotAlterTheOriginal() {
        let original = draft()
        _ = original.with(title: "Other").moved(toDay: Fixture.date(2026, 12, 18), calendar: calendar)
        XCTAssertEqual(original.title, "Dentist")
        XCTAssertEqual(original.start, Fixture.date(2026, 12, 2, 11, 0))
    }

    // MARK: What gets saved

    func testTimedSpanIsTheStartAndEnd() {
        let span = draft().span(calendar: calendar)
        XCTAssertEqual(span.start, Fixture.date(2026, 12, 2, 11, 0))
        XCTAssertEqual(span.end, Fixture.date(2026, 12, 2, 12, 0))
    }

    func testAllDaySpanCoversTheWholeDay() {
        let span = draft().with(isAllDay: true).span(calendar: calendar)
        XCTAssertEqual(span.start, Fixture.date(2026, 12, 2))
        XCTAssertEqual(span.end, Fixture.date(2026, 12, 2, 23, 59))
    }

    // MARK: Summary

    func testSummaryForATimedEvent() {
        let summary = draft().summary(now: now, calendar: calendar)
        XCTAssertTrue(summary.hasPrefix("Dentist · Today 11:00"), summary)
    }

    func testSummaryNamesADayFurtherOut() {
        let moved = draft().moved(toDay: Fixture.date(2026, 12, 18), calendar: calendar)
        XCTAssertTrue(moved.summary(now: now, calendar: calendar).hasPrefix("Dentist · Fri, Dec 18 11:00"), moved.summary(now: now, calendar: calendar))
    }

    func testSummaryForAnAllDayEventOnAnotherDay() {
        let moved = draft().with(isAllDay: true).moved(toDay: Fixture.date(2026, 12, 3), calendar: calendar)
        XCTAssertEqual(moved.summary(now: now, calendar: calendar), "Dentist · Tomorrow, all day")
    }
}
