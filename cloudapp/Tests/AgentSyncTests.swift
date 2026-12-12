import XCTest

final class AgentSyncTests: XCTestCase {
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

    /// The state after a sync in which the server had nothing new.
    private func stateAfterQuietSync(_ state: AgentSyncState = AgentSyncState()) -> AgentSyncState {
        let response = AgentSyncResponse(cursor: state.cursor, changes: [], eventRequests: [])
        return AgentSync.apply(response, to: store, snapshot: AgentSync.snapshot(of: store), state: state)
    }

    private func outgoing(_ state: AgentSyncState) -> [AgentChange] {
        AgentSync.outgoing(snapshot: AgentSync.snapshot(of: store), state: state)
    }

    private func serverTask(id: String, title: String) -> Data {
        Data("""
        {"id":"\(id)","title":"\(title)","isCompleted":false,"createdAt":"2026-12-02T10:00:00Z","hasDueTime":false,"focusMinutes":0}
        """.utf8)
    }

    // MARK: Outgoing

    func testTheFirstSyncSendsEverythingAndTheNextSendsNothing() throws {
        let task = try XCTUnwrap(store.addTodo(title: "Stretch"))
        store.addGoal(title: "Dunk a basketball")

        let first = outgoing(AgentSyncState())
        XCTAssertEqual(Set(first.map(\.ref.kind)), [.todo, .goal])
        XCTAssertTrue(first.contains { $0.ref.id == task.id.uuidString && $0.payload != nil })

        XCTAssertTrue(outgoing(stateAfterQuietSync()).isEmpty)
    }

    func testOnlyEditedAndDeletedItemsAreSent() throws {
        let kept = try XCTUnwrap(store.addTodo(title: "Keep"))
        let edited = try XCTUnwrap(store.addTodo(title: "Edit me"))
        let removed = try XCTUnwrap(store.addTodo(title: "Remove me"))
        let state = stateAfterQuietSync()

        store.updateTodo(edited, title: "Edited")
        store.deleteTodo(removed)

        let changes = outgoing(state)
        XCTAssertEqual(changes.count, 2)
        XCTAssertNotNil(changes.first { $0.ref.id == edited.id.uuidString }?.payload)
        XCTAssertNil(try XCTUnwrap(changes.first { $0.ref.id == removed.id.uuidString }).payload)
        XCTAssertFalse(changes.contains { $0.ref.id == kept.id.uuidString })
    }

    func testStatsAreNotSentAsItems() throws {
        _ = try XCTUnwrap(store.addTodo(title: "Counts toward stats"))
        XCTAssertFalse(outgoing(AgentSyncState()).contains { $0.ref.kind == .stats })
    }

    // MARK: Incoming

    func testAnAgentsNewTaskIsAddedReportedForICloudAndNotSentBack() throws {
        final class Recorder: DataStoreChangeObserver {
            var saved: Set<SyncRecordRef> = []
            func dataStore(_ store: DataStore, didChange changes: DataStoreChangeSet) {
                saved.formUnion(changes.saved)
            }
        }
        let recorder = Recorder()
        store.changeObserver = recorder
        let id = "0F1E2D3C-4B5A-4978-8695-A4B3C2D1E0F9"
        let ref = SyncRecordRef(kind: .todo, id: id)
        let response = AgentSyncResponse(
            cursor: 7, changes: [AgentChange(ref: ref, payload: serverTask(id: id, title: "Jump rope"))], eventRequests: []
        )

        let state = AgentSync.apply(response, to: store, snapshot: AgentSync.snapshot(of: store), state: AgentSyncState())

        XCTAssertEqual(store.todos.map(\.title), ["Jump rope"])
        XCTAssertTrue(recorder.saved.contains(ref), "an agent's change must reach iCloud like the person's own")
        XCTAssertEqual(state.cursor, 7)
        XCTAssertTrue(outgoing(state).isEmpty)
    }

    func testAnAgentsDeletionRemovesTheItem() throws {
        let task = try XCTUnwrap(store.addTodo(title: "Old plan"))
        let before = stateAfterQuietSync()
        let ref = SyncRecordRef(kind: .todo, id: task.id.uuidString)
        let response = AgentSyncResponse(cursor: 3, changes: [AgentChange(ref: ref, payload: nil)], eventRequests: [])

        let state = AgentSync.apply(response, to: store, snapshot: AgentSync.snapshot(of: store), state: before)

        XCTAssertTrue(store.todos.isEmpty)
        XCTAssertTrue(outgoing(state).isEmpty)
    }

    func testAnEditMadeWhileSyncingIsSentNextTime() throws {
        let task = try XCTUnwrap(store.addTodo(title: "Draft"))
        let snapshot = AgentSync.snapshot(of: store)
        store.updateTodo(task, title: "Final")
        let response = AgentSyncResponse(cursor: 1, changes: [], eventRequests: [])

        let state = AgentSync.apply(response, to: store, snapshot: snapshot, state: AgentSyncState())

        XCTAssertEqual(outgoing(state).map(\.ref.id), [task.id.uuidString])
    }

    func testAnAgentsGoalArrivesWithItsTargetDateAndSteps() throws {
        let goalID = "0A0B0C0D-1111-4222-8333-444455556666"
        let stepID = "0F1E2D3C-4B5A-4978-8695-A4B3C2D1E0F9"
        let goal = Data("""
        {"id":"\(goalID)","title":"Dunk a basketball","isCompleted":false,"createdAt":"2026-12-02T10:00:00Z","targetDate":"2027-04-01T04:00:00Z"}
        """.utf8)
        let step = Data("""
        {"id":"\(stepID)","title":"Squats","isCompleted":false,"createdAt":"2026-12-02T10:00:00Z","hasDueTime":false,"focusMinutes":0,"goalID":"\(goalID)"}
        """.utf8)
        let response = AgentSyncResponse(
            cursor: 2,
            changes: [
                AgentChange(ref: SyncRecordRef(kind: .goal, id: goalID), payload: goal),
                AgentChange(ref: SyncRecordRef(kind: .todo, id: stepID), payload: step),
            ],
            eventRequests: []
        )

        let state = AgentSync.apply(response, to: store, snapshot: AgentSync.snapshot(of: store), state: AgentSyncState())

        let saved = try XCTUnwrap(store.goals.first)
        XCTAssertNotNil(saved.targetDate)
        XCTAssertEqual(store.steps(for: saved.id).map(\.title), ["Squats"])
        XCTAssertEqual(store.progress(for: saved.id), GoalProgress(steps: store.todos))
        XCTAssertTrue(outgoing(state).isEmpty)
    }

    // MARK: Wire format

    func testTheRequestCarriesItemsAsJSONObjects() throws {
        let task = try XCTUnwrap(store.addTodo(title: "Stretch"))
        let extras = AgentSyncExtras(
            timeZone: "America/Chicago", allowsChanges: false, events: [], calendarAvailable: true, stats: [],
            revokedAgents: ["agent-1"]
        )
        var state = AgentSyncState()
        state.cursor = 4
        state.handledEventRequests = ["request-1"]
        let deleted = AgentChange(ref: SyncRecordRef(kind: .goal, id: "GONE"), payload: nil)

        let data = try AgentSync.requestBody(state: state, changes: outgoing(state) + [deleted], extras: extras)
        let body = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let changes = try XCTUnwrap(body["changes"] as? [[String: Any]])

        XCTAssertEqual(body["cursor"] as? Int, 4)
        XCTAssertEqual(body["allowsChanges"] as? Bool, false)
        XCTAssertEqual(body["timeZone"] as? String, "America/Chicago")
        XCTAssertEqual(body["handledEventRequests"] as? [String], ["request-1"])
        XCTAssertEqual(body["revokedAgents"] as? [String], ["agent-1"])
        let payload = try XCTUnwrap(changes.first?["payload"] as? [String: Any])
        XCTAssertEqual(payload["id"] as? String, task.id.uuidString)
        XCTAssertEqual(changes.first?["kind"] as? String, "Todo")
        XCTAssertTrue(changes.last?["payload"] is NSNull)
    }

    func testAServerReplyIsRead() throws {
        let id = "0F1E2D3C-4B5A-4978-8695-A4B3C2D1E0F9"
        let reply = Data("""
        {"cursor":12,
         "changes":[{"kind":"Todo","id":"\(id)","payload":{"id":"\(id)","title":"Jump rope","isCompleted":false,
                     "createdAt":"2026-12-02T10:00:00Z","hasDueTime":false,"focusMinutes":0}},
                    {"kind":"Goal","id":"GONE","payload":null},
                    {"kind":"Stats","id":"2026-12","payload":null}],
         "eventRequests":[{"id":"request-1","title":"Practice","start":"2026-12-03T23:00:00Z","end":"2026-12-04T00:00:00Z",
                           "isAllDay":false,"location":"Gym","createdAt":"2026-12-02T10:00:00Z"}],
         "agents":[{"id":"agent-1","name":"Claude","connectedAt":"2026-12-01T09:00:00Z"}],
         "hasLink":true}
        """.utf8)

        let response = try AgentSync.parseResponse(reply)

        XCTAssertEqual(response.cursor, 12)
        XCTAssertEqual(response.changes.map(\.ref.kind), [.todo, .goal], "stats aren't the agents' to change")
        XCTAssertNotNil(response.changes.first?.payload)
        XCTAssertNil(response.changes.last?.payload)
        XCTAssertEqual(response.eventRequests.first?.title, "Practice")
        XCTAssertEqual(response.eventRequests.first?.start, Fixture.date(2026, 12, 3, 23, 0))
        XCTAssertEqual(response.agents, [ConnectedAgent(id: "agent-1", name: "Claude", connectedAt: Fixture.date(2026, 12, 1, 9, 0))])
        XCTAssertTrue(response.hasLink)
        XCTAssertThrowsError(try AgentSync.parseResponse(Data("[]".utf8)))
    }

    // MARK: Calendar

    func testAnEventRequestBecomesADraft() {
        let start = Fixture.date(2026, 12, 3, 17, 0)
        let end = Fixture.date(2026, 12, 3, 18, 30)
        let timed = AgentEventRequest(id: "a", title: "Practice", start: start, end: end, isAllDay: false, location: "Gym")
        let allDay = AgentEventRequest(id: "b", title: "Rest day", start: start, end: start, isAllDay: true, location: nil)

        let timedDraft = AgentSync.draft(for: timed)
        XCTAssertEqual(timedDraft.trimmedTitle, "Practice")
        XCTAssertEqual(timedDraft.trimmedLocation, "Gym")
        XCTAssertEqual(timedDraft.start, start)
        XCTAssertEqual(timedDraft.end, end)
        XCTAssertNil(timedDraft.problem)

        let allDayDraft = AgentSync.draft(for: allDay)
        XCTAssertTrue(allDayDraft.isAllDay)
        XCTAssertNil(allDayDraft.problem)
    }
}
