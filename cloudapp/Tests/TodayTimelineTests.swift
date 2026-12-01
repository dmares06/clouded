import XCTest

final class TodayTimelineTests: XCTestCase {
    private let calendar = Fixture.calendar
    private let now = Fixture.now   // Wednesday 2 Dec 2026, 10:00

    private func event(_ title: String, _ startHour: Int, _ endHour: Int, day: Int = 2) -> UpcomingEvent {
        UpcomingEvent(
            id: title, title: title,
            start: Fixture.date(2026, 12, day, startHour, 0), end: Fixture.date(2026, 12, day, endHour, 0),
            location: nil, colorHex: nil
        )
    }

    private func task(_ title: String, due: Date?, timed: Bool = false, overdue: Bool = false) -> ProgressSnapshot.TaskRow {
        ProgressSnapshot.TaskRow(id: UUID(), title: title, dueDate: due, colorHex: nil, isOverdue: overdue, hasDueTime: timed)
    }

    func testMergesEventsAndTimedTasksInOrder() {
        let timeline = TodayTimeline(
            events: [event("Lunch", 12, 13), event("Review", 15, 16)],
            tasks: [task("Send deck", due: Fixture.date(2026, 12, 2, 14, 0), timed: true)],
            now: now, calendar: calendar, showFreeSlots: false
        )
        XCTAssertEqual(timeline.items.map(\.id).map { $0.components(separatedBy: "-").first }, ["event", "task", "event"])
        XCTAssertTrue(timeline.anytime.isEmpty)
    }

    func testUntimedAndOverdueTasksGoToAnytime() {
        let untimed = task("Groceries", due: Fixture.date(2026, 12, 2))
        let overdueTimed = task("Call back", due: Fixture.date(2026, 12, 2, 9, 0), timed: true, overdue: true)
        let later = task("Next week", due: Fixture.date(2026, 12, 9))
        let undated = task("Someday", due: nil)
        let timeline = TodayTimeline(
            events: [], tasks: [overdueTimed, untimed, later, undated], now: now, calendar: calendar, showFreeSlots: false
        )
        XCTAssertEqual(timeline.anytime.map(\.title), ["Call back", "Groceries"])
        XCTAssertTrue(timeline.items.isEmpty)
    }

    func testFreeSlotsFillTheGapsBetweenEvents() {
        let timeline = TodayTimeline(
            events: [event("Lunch", 12, 13), event("Review", 15, 16)],
            tasks: [], now: now, calendar: calendar
        )
        let slots: [(Date, Date)] = timeline.items.compactMap {
            if case .freeSlot(let start, let end) = $0 { return (start, end) } else { return nil }
        }
        XCTAssertEqual(slots.map(\.0), [Fixture.date(2026, 12, 2, 10), Fixture.date(2026, 12, 2, 13), Fixture.date(2026, 12, 2, 16)])
        XCTAssertEqual(slots.map(\.1), [Fixture.date(2026, 12, 2, 12), Fixture.date(2026, 12, 2, 15), Fixture.date(2026, 12, 2, 21)])
    }

    func testTimedTasksTakeUpFreeTime() {
        let timeline = TodayTimeline(
            events: [],
            tasks: [task("Send deck", due: Fixture.date(2026, 12, 2, 14, 0), timed: true)],
            now: now, calendar: calendar
        )
        let slots: [(Date, Date)] = timeline.items.compactMap {
            if case .freeSlot(let start, let end) = $0 { return (start, end) } else { return nil }
        }
        XCTAssertEqual(slots.map(\.0), [Fixture.date(2026, 12, 2, 10), Fixture.date(2026, 12, 2, 14, 30)])
        XCTAssertEqual(slots.map(\.1), [Fixture.date(2026, 12, 2, 14), Fixture.date(2026, 12, 2, 21)])
    }

    func testShortGapsAndOtherDaysAreIgnored() {
        let backToBack = [
            UpcomingEvent(id: "a", title: "A", start: Fixture.date(2026, 12, 2, 10, 0), end: Fixture.date(2026, 12, 2, 11, 0), location: nil, colorHex: nil),
            UpcomingEvent(id: "b", title: "B", start: Fixture.date(2026, 12, 2, 11, 15), end: Fixture.date(2026, 12, 2, 21, 0), location: nil, colorHex: nil),
            event("Tomorrow", 9, 10, day: 3),
        ]
        let timeline = TodayTimeline(events: backToBack, tasks: [], now: now, calendar: calendar)
        XCTAssertEqual(timeline.items.count, 2, "only today's two events, no 15-minute slot")
    }

    func testNoFreeSlotsAfterTheDayEnds() {
        let lateNight = Fixture.date(2026, 12, 2, 22, 0)
        let timeline = TodayTimeline(events: [], tasks: [], now: lateNight, calendar: calendar)
        XCTAssertTrue(timeline.isEmpty)
    }
}
