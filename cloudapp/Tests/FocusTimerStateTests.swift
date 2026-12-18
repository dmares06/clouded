import XCTest

final class FocusTimerStateTests: XCTestCase {
    private let now = Fixture.now
    private var defaults: UserDefaults!
    private var suiteName: String!

    override func setUp() {
        super.setUp()
        suiteName = "FocusTimerStateTests-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        super.tearDown()
    }

    private func running(endingIn seconds: TimeInterval, of session: Int = 1_500) -> FocusTimerState {
        FocusTimerState(phase: .running, isBreak: false, endDate: now.addingTimeInterval(seconds),
                        pausedRemaining: nil, sessionSeconds: session, title: "Write report")
    }

    func testEmptyDefaultsLoadAsIdle() {
        let state = FocusTimerState.load(from: defaults)
        XCTAssertEqual(state.phase, .idle)
        XCTAssertFalse(state.isActive(at: now))
    }

    func testSaveAndLoadRoundTrip() {
        let state = running(endingIn: 600)
        state.save(to: defaults)
        XCTAssertEqual(FocusTimerState.load(from: defaults), state)
    }

    func testPausedStateRoundTrip() {
        let state = FocusTimerState(phase: .paused, isBreak: true, endDate: nil,
                                    pausedRemaining: 120, sessionSeconds: 300, title: "")
        state.save(to: defaults)
        let loaded = FocusTimerState.load(from: defaults)
        XCTAssertEqual(loaded.phase, .paused)
        XCTAssertEqual(loaded.pausedRemaining, 120)
        XCTAssertTrue(loaded.isBreak)
        XCTAssertNil(loaded.endDate)
    }

    func testRunningTimerIsActiveUntilItsEnd() {
        let state = running(endingIn: 600)
        XCTAssertTrue(state.isActive(at: now))
        XCTAssertEqual(state.remaining(at: now), 600)
        XCTAssertFalse(state.isActive(at: now.addingTimeInterval(600)))
        XCTAssertEqual(state.remaining(at: now.addingTimeInterval(700)), 0)
    }

    func testFractionRemainingDrainsOverTheSession() {
        let state = running(endingIn: 750, of: 1_500)
        XCTAssertEqual(state.fractionRemaining(at: now), 0.5, accuracy: 0.001)
        XCTAssertEqual(state.fractionRemaining(at: now.addingTimeInterval(2_000)), 0)
    }

    func testPausedTimerKeepsItsRemainingTime() {
        let state = FocusTimerState(phase: .paused, isBreak: false, endDate: nil,
                                    pausedRemaining: 300, sessionSeconds: 1_200, title: "")
        XCTAssertTrue(state.isActive(at: now))
        XCTAssertEqual(state.remaining(at: now.addingTimeInterval(10_000)), 300)
        XCTAssertEqual(state.fractionRemaining(at: now), 0.25, accuracy: 0.001)
    }

    func testMinutesRemainingMatchesTheCountdown() {
        let state = running(endingIn: 1_389)   // 23:09
        XCTAssertEqual(state.minutesRemaining(at: now), 23)
        XCTAssertEqual(state.minutesRemaining(at: now.addingTimeInterval(1_329)), 1)   // 1:00
        XCTAssertEqual(state.minutesRemaining(at: now.addingTimeInterval(1_330)), 0)   // 0:59
    }

    func testDisplayTitle() {
        XCTAssertEqual(running(endingIn: 60).displayTitle, "Write report")
        let untitled = FocusTimerState(phase: .running, isBreak: false, endDate: now, pausedRemaining: nil, sessionSeconds: 60, title: "  ")
        XCTAssertEqual(untitled.displayTitle, "Focus")
        let onBreak = FocusTimerState(phase: .running, isBreak: true, endDate: now, pausedRemaining: nil, sessionSeconds: 60, title: "Write report")
        XCTAssertEqual(onBreak.displayTitle, "Break")
    }
}
