import Foundation

/// What a tool call produced: JSON text for the agent, and whether it describes a failure.
struct AgentToolResult: Equatable {
    let text: String
    let isError: Bool
}

/// Everything a personal agent can do in Clouded. Each tool goes through `DataStore`, the same
/// way the app's own screens do, so an agent's changes save and sync like any other.
///
/// Use it on the main thread, like `DataStore` itself.
final class AgentToolbox {
    let store: DataStore
    /// The device calendar. `nil` where there isn't one to offer, which makes the calendar tools report that.
    var calendar: AgentCalendar?
    /// Keeps a calendar event that the Mac linked to a task in step when an agent moves or deletes that task.
    var linkedEventWriter: CalendarEventWriting?
    /// `false` hides and refuses every tool that changes data.
    var allowsChanges = true
    /// Called after a tool ran without an error.
    var onToolRun: ((AgentTool) -> Void)?

    let clock: () -> Date
    /// The person's calendar and time zone, used to read and write days.
    let dayCalendar: Calendar

    init(store: DataStore, dayCalendar: Calendar = .current, clock: @escaping () -> Date = { Date() }) {
        self.store = store
        self.dayCalendar = dayCalendar
        self.clock = clock
    }

    /// The tools on offer right now.
    var availableTools: [AgentTool] {
        AgentTool.all.filter { allowsChanges || !$0.changesData }
    }

    /// Runs a tool. Returns `nil` when no tool has that name.
    func call(_ name: String, arguments: JSONObject) -> AgentToolResult? {
        guard let tool = AgentTool.all.first(where: { $0.name == name }) else { return nil }
        guard allowsChanges || !tool.changesData else {
            return AgentToolResult(
                text: "Clouded is set to read-only for agents. The person can allow changes in Clouded's Agent Access window.",
                isError: true
            )
        }

        do {
            let value = try tool.run(self)(AgentArguments(values: arguments))
            onToolRun?(tool)
            return AgentToolResult(text: value.encodedString(), isError: false)
        } catch let error as AgentToolError {
            return AgentToolResult(text: error.message, isError: true)
        } catch {
            return AgentToolResult(text: error.localizedDescription, isError: true)
        }
    }

    /// Sent to an agent when it connects, so it knows how Clouded is meant to be used.
    static let instructions = """
    Clouded is the person's own planner: goals, tasks, projects (each with its own task list), notes, \
    brain dumps and their calendar. Everything you read here was written by them, and everything you \
    add shows up in Clouded on their Mac and iPhone.

    Start with get_overview to see what they are working toward and what is due.

    Turning a goal into a plan: create a project named after the goal and put the plan's steps in it \
    in order (create_project takes the steps directly). Add dated tasks with create_task for the next \
    concrete actions, using "repeat" for habits such as daily practice. Put longer reasoning in a note. \
    Leave the goal itself open until the person has achieved it.

    Keeping them on track: check list_tasks for overdue and upcoming work, mark tasks done with \
    update_task when they tell you they finished something, and reschedule rather than delete.

    Dates are 2026-12-10 for a day, or 2026-12-10T15:00 for a clock time in the person's time zone. \
    Ids come from the list tools. Only delete something when the person asked you to.
    """
}

// MARK: - JSON for each item

extension AgentToolbox {
    func momentText(_ date: Date) -> String {
        AgentDate.moment(date, calendar: dayCalendar)
    }

    func dayText(_ date: Date) -> String {
        AgentDate.day(date, calendar: dayCalendar)
    }

    func taskJSON(_ task: TodoItem) -> JSONValue {
        var fields = JSONObject()
        fields["id"] = .string(task.id.uuidString)
        fields["title"] = .string(task.title)
        fields["completed"] = .bool(task.isCompleted)
        if let due = task.dueDate {
            fields["due"] = .string(task.hasDueTime ? momentText(due) : dayText(due))
            fields["due_has_time"] = .bool(task.hasDueTime)
        }
        if task.isOverdue(at: clock(), calendar: dayCalendar) {
            fields["overdue"] = .bool(true)
        }
        if let recurrence = task.recurrence {
            fields["repeat"] = .string(recurrence.rawValue)
        }
        if let category = store.category(for: task.categoryID) {
            fields["category"] = .string(category.name)
        }
        if let completedAt = task.completedAt {
            fields["completed_at"] = .string(momentText(completedAt))
        }
        if task.focusMinutes > 0 {
            fields["focus_minutes"] = .int(task.focusMinutes)
        }
        fields["created_at"] = .string(momentText(task.createdAt))
        return .object(fields)
    }

    func goalJSON(_ goal: GoalItem) -> JSONValue {
        var fields = JSONObject()
        fields["id"] = .string(goal.id.uuidString)
        fields["title"] = .string(goal.title)
        fields["completed"] = .bool(goal.isCompleted)
        fields["created_at"] = .string(momentText(goal.createdAt))
        if let completedAt = goal.completedAt {
            fields["completed_at"] = .string(momentText(completedAt))
        }
        return .object(fields)
    }

    func noteJSON(_ note: NoteItem) -> JSONValue {
        var fields = JSONObject()
        fields["id"] = .string(note.id.uuidString)
        fields["content"] = .string(note.content)
        fields["updated_at"] = .string(momentText(note.updatedAt))
        return .object(fields)
    }

    func projectJSON(_ project: Project, includeTasks: Bool = true) -> JSONValue {
        var fields = JSONObject()
        fields["id"] = .string(project.id.uuidString)
        fields["name"] = .string(project.name)
        fields["open_tasks"] = .int(project.activeCount)
        fields["completed_tasks"] = .int(project.completedCount)
        fields["created_at"] = .string(momentText(project.createdAt))
        if includeTasks {
            fields["tasks"] = .array(project.tasks.map(projectTaskJSON))
        }
        return .object(fields)
    }

    func projectTaskJSON(_ task: TodoItem) -> JSONValue {
        var fields = JSONObject()
        fields["id"] = .string(task.id.uuidString)
        fields["title"] = .string(task.title)
        fields["completed"] = .bool(task.isCompleted)
        if let due = task.dueDate {
            fields["due"] = .string(dayText(due))
        }
        return .object(fields)
    }

    func brainDumpJSON(_ dump: BrainDump) -> JSONValue {
        var fields = JSONObject()
        fields["id"] = .string(dump.id.uuidString)
        fields["title"] = .string(dump.title)
        fields["text"] = .string(dump.rawText)
        fields["items"] = .array(dump.structuredItems.map { JSONValue.string($0) })
        fields["created_at"] = .string(momentText(dump.createdAt))
        return .object(fields)
    }

    func categoryJSON(_ category: TaskCategory) -> JSONValue {
        var fields = JSONObject()
        fields["id"] = .string(category.id.uuidString)
        fields["name"] = .string(category.name)
        fields["color"] = .string(category.colorHex)
        return .object(fields)
    }

    func statsJSON(_ stats: MonthlyStats) -> JSONValue {
        var fields = JSONObject()
        fields["month"] = .string(stats.monthKey)
        fields["tasks_created"] = .int(stats.tasksCreated)
        fields["tasks_completed"] = .int(stats.tasksCompleted)
        fields["goals_created"] = .int(stats.goalsCreated)
        fields["goals_completed"] = .int(stats.goalsCompleted)
        fields["notes_created"] = .int(stats.notesCreated)
        fields["projects_created"] = .int(stats.projectsCreated)
        fields["brain_dumps_recorded"] = .int(stats.brainDumpsRecorded)
        fields["focus_sessions_completed"] = .int(stats.focusSessionsCompleted)
        fields["focus_minutes"] = .int(stats.focusMinutes)
        return .object(fields)
    }

    func eventJSON(_ event: AgentCalendarEvent) -> JSONValue {
        var fields = JSONObject()
        fields["id"] = .string(event.id)
        fields["title"] = .string(event.title)
        fields["all_day"] = .bool(event.isAllDay)
        fields["start"] = .string(event.isAllDay ? dayText(event.start) : momentText(event.start))
        fields["end"] = .string(event.isAllDay ? dayText(event.end) : momentText(event.end))
        if let location = event.location {
            fields["location"] = .string(location)
        }
        if let calendarName = event.calendarName {
            fields["calendar"] = .string(calendarName)
        }
        return .object(fields)
    }

    /// The confirmation returned after something was deleted.
    func deletedJSON(id: UUID, name: String) -> JSONValue {
        var fields = JSONObject()
        fields["deleted"] = .bool(true)
        fields["id"] = .string(id.uuidString)
        fields["name"] = .string(name)
        return .object(fields)
    }
}

// MARK: - Lookups

extension AgentToolbox {
    func findTask(_ args: AgentArguments, key: String = "id") throws -> TodoItem {
        let id = try args.uuid(key)
        guard let task = store.todos.first(where: { $0.id == id }) else {
            throw AgentToolError("No task has the id \(id.uuidString). Use list_tasks to find it.")
        }
        return task
    }

    func findGoal(_ args: AgentArguments) throws -> GoalItem {
        let id = try args.uuid("id")
        guard let goal = store.goals.first(where: { $0.id == id }) else {
            throw AgentToolError("No goal has the id \(id.uuidString). Use list_goals to find it.")
        }
        return goal
    }

    func findNote(_ args: AgentArguments) throws -> NoteItem {
        let id = try args.uuid("id")
        guard let note = store.notes.first(where: { $0.id == id }) else {
            throw AgentToolError("No note has the id \(id.uuidString). Use list_notes to find it.")
        }
        return note
    }

    func findProject(_ args: AgentArguments, key: String) throws -> Project {
        let id = try args.uuid(key)
        guard let project = store.projects.first(where: { $0.id == id }) else {
            throw AgentToolError("No project has the id \(id.uuidString). Use list_projects to find it.")
        }
        return project
    }

    func findProjectTask(_ args: AgentArguments, in project: Project) throws -> TodoItem {
        let id = try args.uuid("task_id")
        guard let task = project.tasks.first(where: { $0.id == id }) else {
            throw AgentToolError("The project \"\(project.name)\" has no task with the id \(id.uuidString).")
        }
        return task
    }

    /// The repeat rule in `repeat`, or `nil` for "none" or when it wasn't sent.
    func repeatRule(_ args: AgentArguments) throws -> Recurrence? {
        guard let text = try args.choice("repeat", AgentTool.repeatOptions), text != "none" else { return nil }
        return Recurrence(rawValue: text)
    }

    /// The id of the category with this name, created if there isn't one yet.
    func resolveCategory(named name: String?) -> UUID? {
        guard let name else { return nil }
        return store.categoryID(forTag: name)
    }

    /// Dated tasks first, soonest at the top, then undated ones from newest to oldest.
    func sortedByDue(_ tasks: [TodoItem]) -> [TodoItem] {
        tasks.sorted { first, second in
            switch (first.dueDate, second.dueDate) {
            case let (firstDue?, secondDue?):
                return firstDue < secondDue
            case (.some, .none):
                return true
            case (.none, .some):
                return false
            case (.none, .none):
                return first.createdAt > second.createdAt
            }
        }
    }

    /// The first moment of the day after the one `date` falls on.
    func startOfNextDay(after date: Date) -> Date {
        let start = dayCalendar.startOfDay(for: date)
        return dayCalendar.date(byAdding: .day, value: 1, to: start) ?? start.addingTimeInterval(86_400)
    }
}
