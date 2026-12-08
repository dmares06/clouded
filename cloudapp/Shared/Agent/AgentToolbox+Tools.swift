import Foundation

// MARK: - The tool list

extension AgentTool {
    static let repeatOptions = ["none"] + Recurrence.allCases.map(\.rawValue)
    static let statusOptions = ["open", "completed", "all"]

    private static let dateHelp = "Use 2026-12-10 for a day, or 2026-12-10T15:00 for a time in the person's time zone."

    static let all: [AgentTool] = [
        overviewTools, goalTools, taskTools, projectTools, noteTools, brainDumpTools, categoryTools, calendarTools,
    ].flatMap { $0 }

    private static let overviewTools: [AgentTool] = [
        AgentTool(
            "get_overview",
            title: "Get overview",
            "Everything at a glance: the current date, open goals, open tasks with due dates, projects, "
                + "categories and this month's progress. Call this first.",
            run: AgentToolbox.getOverview
        ),
        AgentTool(
            "get_stats",
            title: "Get monthly stats",
            "How much the person got done in a month: tasks and goals created and completed, notes, focus time.",
            parameters: [.text("month", "The month as YYYY-MM. Leave out for the current month.")],
            run: AgentToolbox.getStats
        ),
    ]

    private static let goalTools: [AgentTool] = [
        AgentTool(
            "list_goals",
            title: "List goals",
            "The goals the person has written down.",
            parameters: [.choice("status", "Which goals to return. Defaults to open.", statusOptions)],
            run: AgentToolbox.listGoals
        ),
        AgentTool(
            "create_goal",
            title: "Create goal",
            "Adds a goal. A goal is one line stating what the person wants to achieve; plan its steps in a project.",
            parameters: [.text("title", "The goal, in the person's words.", required: true)],
            changesData: true,
            run: AgentToolbox.createGoal
        ),
        AgentTool(
            "update_goal",
            title: "Update goal",
            "Rewords a goal, or marks it achieved or open again.",
            parameters: [
                .text("id", "The goal's id.", required: true),
                .text("title", "New wording for the goal."),
                .flag("completed", "true once the goal is achieved, false to reopen it."),
            ],
            changesData: true,
            run: AgentToolbox.updateGoal
        ),
        AgentTool(
            "delete_goal",
            title: "Delete goal",
            "Deletes a goal for good. Only when the person asked.",
            parameters: [.text("id", "The goal's id.", required: true)],
            changesData: true,
            isDestructive: true,
            run: AgentToolbox.deleteGoal
        ),
    ]

    private static let taskTools: [AgentTool] = [
        AgentTool(
            "list_tasks",
            title: "List tasks",
            "The person's tasks, soonest due first. Tasks inside projects are listed by list_projects instead.",
            parameters: [
                .choice("status", "Which tasks to return. Defaults to open.", statusOptions),
                .text("due_before", "Only tasks due on or before this day or time. " + dateHelp),
                .text("due_after", "Only tasks due on or after this day or time. " + dateHelp),
                .text("category", "Only tasks in the category with this name."),
                .text("query", "Only tasks whose title contains this text."),
                .number("limit", "The most tasks to return. Defaults to 100."),
            ],
            run: AgentToolbox.listTasks
        ),
        AgentTool(
            "create_task",
            title: "Create task",
            "Adds a task. It appears in Clouded on the person's Mac and iPhone, where a due time also sets a reminder.",
            parameters: [
                .text("title", "What needs doing.", required: true),
                .text("due", "When it's due. " + dateHelp),
                .choice("repeat", "How often the task comes back after it's completed.", repeatOptions),
                .text("category", "The name of a category to file it under. A new name creates the category."),
            ],
            changesData: true,
            run: AgentToolbox.createTask
        ),
        AgentTool(
            "update_task",
            title: "Update task",
            "Changes a task: its wording, due date, repeat rule or category, or whether it's done. "
                + "Send only the fields that change. Completing a repeating task adds its next occurrence.",
            parameters: [
                .text("id", "The task's id.", required: true),
                .text("title", "New wording."),
                .flag("completed", "true to check the task off, false to reopen it."),
                .clearableText("due", "The new due date, or null to remove it. " + dateHelp),
                .choice("repeat", "The new repeat rule; \"none\" stops it repeating.", repeatOptions),
                .clearableText("category", "The name of the category to move it to, or null for no category."),
            ],
            changesData: true,
            run: AgentToolbox.updateTask
        ),
        AgentTool(
            "delete_task",
            title: "Delete task",
            "Deletes a task for good. Prefer completing or rescheduling; delete only when the person asked.",
            parameters: [.text("id", "The task's id.", required: true)],
            changesData: true,
            isDestructive: true,
            run: AgentToolbox.deleteTask
        ),
    ]

    private static let projectTools: [AgentTool] = [
        AgentTool(
            "list_projects",
            title: "List projects",
            "The person's projects. Each project has its own ordered list of tasks.",
            parameters: [.flag("include_tasks", "false to leave out each project's tasks. Defaults to true.")],
            run: AgentToolbox.listProjects
        ),
        AgentTool(
            "create_project",
            title: "Create project",
            "Adds a project, optionally with its tasks. A good home for the steps of a plan toward a goal.",
            parameters: [
                .text("name", "The project's name.", required: true),
                .textList("tasks", "The project's tasks, in the order they should be done."),
            ],
            changesData: true,
            run: AgentToolbox.createProject
        ),
        AgentTool(
            "update_project",
            title: "Rename project",
            "Renames a project.",
            parameters: [
                .text("id", "The project's id.", required: true),
                .text("name", "The new name.", required: true),
            ],
            changesData: true,
            run: AgentToolbox.updateProject
        ),
        AgentTool(
            "delete_project",
            title: "Delete project",
            "Deletes a project and every task in it for good. Only when the person asked.",
            parameters: [.text("id", "The project's id.", required: true)],
            changesData: true,
            isDestructive: true,
            run: AgentToolbox.deleteProject
        ),
        AgentTool(
            "add_project_task",
            title: "Add project task",
            "Adds a task to the top of a project's list.",
            parameters: [
                .text("project_id", "The project's id.", required: true),
                .text("title", "What needs doing.", required: true),
                .text("due", "The day it's due, as 2026-12-10."),
            ],
            changesData: true,
            run: AgentToolbox.addProjectTask
        ),
        AgentTool(
            "update_project_task",
            title: "Update project task",
            "Changes a task inside a project: its wording, due day, or whether it's done. Send only the fields that change.",
            parameters: [
                .text("project_id", "The project's id.", required: true),
                .text("task_id", "The task's id.", required: true),
                .text("title", "New wording."),
                .flag("completed", "true to check the task off, false to reopen it."),
                .clearableText("due", "The new due day as 2026-12-10, or null to remove it."),
            ],
            changesData: true,
            run: AgentToolbox.updateProjectTask
        ),
        AgentTool(
            "delete_project_task",
            title: "Delete project task",
            "Deletes a task from a project for good. Only when the person asked.",
            parameters: [
                .text("project_id", "The project's id.", required: true),
                .text("task_id", "The task's id.", required: true),
            ],
            changesData: true,
            isDestructive: true,
            run: AgentToolbox.deleteProjectTask
        ),
    ]

    private static let noteTools: [AgentTool] = [
        AgentTool(
            "list_notes",
            title: "List notes",
            "The person's notes, most recent first.",
            parameters: [
                .text("query", "Only notes containing this text."),
                .number("limit", "The most notes to return. Defaults to 50."),
            ],
            run: AgentToolbox.listNotes
        ),
        AgentTool(
            "create_note",
            title: "Create note",
            "Adds a note. Use it for anything longer than a task: a strategy, a training plan, a summary.",
            parameters: [.text("content", "The note's text.", required: true)],
            changesData: true,
            run: AgentToolbox.createNote
        ),
        AgentTool(
            "update_note",
            title: "Update note",
            "Replaces a note's text. Read the note first and keep what the person wrote unless asked to change it.",
            parameters: [
                .text("id", "The note's id.", required: true),
                .text("content", "The note's full new text.", required: true),
            ],
            changesData: true,
            run: AgentToolbox.updateNote
        ),
        AgentTool(
            "delete_note",
            title: "Delete note",
            "Deletes a note for good. Only when the person asked.",
            parameters: [.text("id", "The note's id.", required: true)],
            changesData: true,
            isDestructive: true,
            run: AgentToolbox.deleteNote
        ),
    ]

    private static let brainDumpTools: [AgentTool] = [
        AgentTool(
            "list_brain_dumps",
            title: "List brain dumps",
            "The person's brain dumps: unsorted thoughts they spoke or typed, each split into separate items.",
            parameters: [.number("limit", "The most brain dumps to return. Defaults to 20.")],
            run: AgentToolbox.listBrainDumps
        ),
        AgentTool(
            "create_brain_dump",
            title: "Create brain dump",
            "Saves a block of unsorted thoughts. Clouded splits it into separate items.",
            parameters: [.text("text", "The thoughts, as said or written.", required: true)],
            changesData: true,
            run: AgentToolbox.createBrainDump
        ),
        AgentTool(
            "delete_brain_dump",
            title: "Delete brain dump",
            "Deletes a brain dump for good. Only when the person asked.",
            parameters: [.text("id", "The brain dump's id.", required: true)],
            changesData: true,
            isDestructive: true,
            run: AgentToolbox.deleteBrainDump
        ),
    ]

    private static let categoryTools: [AgentTool] = [
        AgentTool(
            "list_categories",
            title: "List categories",
            "The categories tasks can be filed under.",
            run: AgentToolbox.listCategories
        ),
        AgentTool(
            "create_category",
            title: "Create category",
            "Adds a task category. Returns the existing one when the name is already taken.",
            parameters: [
                .text("name", "The category's name.", required: true),
                .text("color", "A color as #RRGGBB. Leave out and Clouded picks one."),
            ],
            changesData: true,
            run: AgentToolbox.createCategory
        ),
        AgentTool(
            "delete_category",
            title: "Delete category",
            "Deletes a category. Its tasks are kept, without a category. Only when the person asked.",
            parameters: [.text("id", "The category's id.", required: true)],
            changesData: true,
            isDestructive: true,
            run: AgentToolbox.deleteCategory
        ),
    ]

    private static let calendarTools: [AgentTool] = [
        AgentTool(
            "list_calendar_events",
            title: "List calendar events",
            "Events on the person's calendar, so plans fit around what's already scheduled.",
            parameters: [
                .text("start", "The start of the range. Defaults to now. " + dateHelp),
                .text("end", "The end of the range. Defaults to seven days after the start. " + dateHelp),
            ],
            run: AgentToolbox.listCalendarEvents
        ),
        AgentTool(
            "create_calendar_event",
            title: "Create calendar event",
            "Adds an event to the person's default calendar. A start with a time makes a timed event; "
                + "a start that is only a day makes an all-day event.",
            parameters: [
                .text("title", "The event's title.", required: true),
                .text("start", "When it starts. " + dateHelp, required: true),
                .text("end", "When it ends. Defaults to one hour after the start, or the same day for all-day events."),
                .text("location", "Where it is."),
                .text("notes", "Notes to store on the event."),
            ],
            changesData: true,
            run: AgentToolbox.createCalendarEvent
        ),
    ]
}

// MARK: - Overview and stats

extension AgentToolbox {
    func getOverview(_ args: AgentArguments) throws -> JSONValue {
        let openTasks = sortedByDue(store.todos.filter { !$0.isCompleted })
        let openGoals = store.goals.filter { !$0.isCompleted }

        var result = JSONObject()
        result["now"] = .string(momentText(clock()))
        result["time_zone"] = .string(dayCalendar.timeZone.identifier)
        result["open_goals"] = .array(openGoals.map(goalJSON))
        result["open_tasks"] = .array(openTasks.prefix(100).map(taskJSON))
        result["open_task_count"] = .int(openTasks.count)
        result["projects"] = .array(store.projects.map { projectJSON($0, includeTasks: false) })
        result["categories"] = .array(store.categories.map { JSONValue.string($0.name) })
        result["note_count"] = .int(store.notes.count)
        result["this_month"] = statsJSON(store.currentMonthStats)
        return .object(result)
    }

    func getStats(_ args: AgentArguments) throws -> JSONValue {
        let month = try args.string("month") ?? MonthlyStats.currentMonthKey
        let parts = month.split(separator: "-")
        guard parts.count == 2, parts[0].count == 4, parts[1].count == 2, Int(parts[0]) != nil, Int(parts[1]) != nil else {
            throw AgentToolError("\"month\" must look like 2026-12.")
        }
        return statsJSON(store.combinedStats(for: month))
    }
}

// MARK: - Goals

extension AgentToolbox {
    func listGoals(_ args: AgentArguments) throws -> JSONValue {
        let status = try args.choice("status", AgentTool.statusOptions) ?? "open"
        let goals = store.goals.filter { goal in
            status == "all" || goal.isCompleted == (status == "completed")
        }
        var result = JSONObject()
        result["goals"] = .array(goals.map(goalJSON))
        return .object(result)
    }

    func createGoal(_ args: AgentArguments) throws -> JSONValue {
        let title = try args.requiredString("title")
        guard let goal = store.addGoal(title: title) else {
            throw AgentToolError("The goal could not be added.")
        }
        return goalJSON(goal)
    }

    func updateGoal(_ args: AgentArguments) throws -> JSONValue {
        let goal = try findGoal(args)
        let title = try args.string("title")
        let completed = try args.bool("completed")

        if let title {
            store.updateGoal(goal, title: title)
        }
        if let completed, completed != goal.isCompleted {
            store.toggleGoal(goal)
        }
        guard let updated = store.goals.first(where: { $0.id == goal.id }) else {
            throw AgentToolError("The goal is no longer there.")
        }
        return goalJSON(updated)
    }

    func deleteGoal(_ args: AgentArguments) throws -> JSONValue {
        let goal = try findGoal(args)
        store.deleteGoal(goal)
        return deletedJSON(id: goal.id, name: goal.title)
    }
}

// MARK: - Tasks

extension AgentToolbox {
    func listTasks(_ args: AgentArguments) throws -> JSONValue {
        let status = try args.choice("status", AgentTool.statusOptions) ?? "open"
        let dueBefore = try args.date("due_before", calendar: dayCalendar)
        let dueAfter = try args.date("due_after", calendar: dayCalendar)
        let categoryName = try args.string("category")
        let query = try args.string("query")
        let limit = try max(1, args.int("limit") ?? 100)

        var tasks = store.todos
        if status != "all" {
            let wantsCompleted = status == "completed"
            tasks = tasks.filter { $0.isCompleted == wantsCompleted }
        }
        if let dueBefore {
            // A day on its own includes everything due that day.
            let latest = dueBefore.hasTime ? dueBefore.date : startOfNextDay(after: dueBefore.date).addingTimeInterval(-1)
            tasks = tasks.filter { task in
                guard let due = task.dueDate else { return false }
                return due <= latest
            }
        }
        if let dueAfter {
            tasks = tasks.filter { task in
                guard let due = task.dueDate else { return false }
                return due >= dueAfter.date
            }
        }
        if let categoryName {
            guard let category = store.categories.first(where: {
                $0.name.localizedCaseInsensitiveCompare(categoryName) == .orderedSame
            }) else {
                throw AgentToolError("There is no category named \"\(categoryName)\". Use list_categories to see them.")
            }
            tasks = tasks.filter { $0.categoryID == category.id }
        }
        if let query {
            tasks = tasks.filter { $0.title.range(of: query, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
        }

        let sorted = sortedByDue(tasks)
        var result = JSONObject()
        result["tasks"] = .array(sorted.prefix(limit).map(taskJSON))
        result["total"] = .int(sorted.count)
        return .object(result)
    }

    func createTask(_ args: AgentArguments) throws -> JSONValue {
        let title = try args.requiredString("title")
        let due = try args.date("due", calendar: dayCalendar)
        let recurrence = try repeatRule(args)
        let categoryName = try args.string("category")

        let created = store.addTodo(
            title: title,
            categoryID: resolveCategory(named: categoryName),
            dueDate: due?.date,
            hasDueTime: due?.hasTime ?? false,
            recurrence: recurrence
        )
        guard let created else {
            throw AgentToolError("The task could not be added.")
        }
        return taskJSON(created)
    }

    func updateTask(_ args: AgentArguments) throws -> JSONValue {
        let original = try findTask(args)
        // Everything is read before anything changes, so a bad field leaves the task untouched.
        let title = try args.string("title")
        let completed = try args.bool("completed")
        let due = try args.date("due", calendar: dayCalendar)
        let recurrence = try repeatRule(args)
        let categoryName = try args.string("category")

        if let title {
            store.updateTodo(original, title: title)
        }
        if args.has("due") {
            // Only a task the Mac already put on the calendar has its event moved along with it.
            let writer = original.calendarEventID == nil ? nil : linkedEventWriter
            store.setTaskDueDate(original, date: due?.date, hasTime: due?.hasTime ?? false, calendarManager: writer)
        }
        if args.has("repeat") {
            store.setTaskRecurrence(original, recurrence: recurrence)
        }
        if args.has("category") {
            store.setTaskCategory(original, categoryID: resolveCategory(named: categoryName))
        }
        if let completed, let current = store.todos.first(where: { $0.id == original.id }), current.isCompleted != completed {
            store.toggleTodo(current, now: clock())
        }

        guard let updated = store.todos.first(where: { $0.id == original.id }) else {
            throw AgentToolError("The task is no longer there.")
        }
        return taskJSON(updated)
    }

    func deleteTask(_ args: AgentArguments) throws -> JSONValue {
        let found = try findTask(args)
        store.deleteTodo(found, calendarManager: linkedEventWriter)
        return deletedJSON(id: found.id, name: found.title)
    }
}

// MARK: - Projects

extension AgentToolbox {
    func listProjects(_ args: AgentArguments) throws -> JSONValue {
        let includeTasks = try args.bool("include_tasks") ?? true
        var result = JSONObject()
        result["projects"] = .array(store.projects.map { projectJSON($0, includeTasks: includeTasks) })
        return .object(result)
    }

    func createProject(_ args: AgentArguments) throws -> JSONValue {
        let name = try args.requiredString("name")
        let taskTitles = try args.strings("tasks")
        guard let project = store.addProject(name: name) else {
            throw AgentToolError("The project could not be added.")
        }
        // Each new task goes to the top of the list, so adding them last-first keeps the given order.
        for title in taskTitles.reversed() {
            store.addTaskToProject(project.id, title: title)
        }
        return try currentProjectJSON(project.id)
    }

    func updateProject(_ args: AgentArguments) throws -> JSONValue {
        let project = try findProject(args, key: "id")
        let name = try args.requiredString("name")
        store.renameProject(project, to: name)
        return try currentProjectJSON(project.id)
    }

    func deleteProject(_ args: AgentArguments) throws -> JSONValue {
        let project = try findProject(args, key: "id")
        store.deleteProject(project)
        return deletedJSON(id: project.id, name: project.name)
    }

    func addProjectTask(_ args: AgentArguments) throws -> JSONValue {
        let project = try findProject(args, key: "project_id")
        let title = try args.requiredString("title")
        let due = try args.date("due", calendar: dayCalendar)

        guard let added = store.addTaskToProject(project.id, title: title) else {
            throw AgentToolError("The task could not be added.")
        }
        if let due {
            store.setProjectTaskDueDate(project.id, taskID: added.id, date: due.date, calendarManager: nil)
        }
        return try currentProjectTaskJSON(project.id, taskID: added.id)
    }

    func updateProjectTask(_ args: AgentArguments) throws -> JSONValue {
        let project = try findProject(args, key: "project_id")
        let original = try findProjectTask(args, in: project)
        let title = try args.string("title")
        let completed = try args.bool("completed")
        let due = try args.date("due", calendar: dayCalendar)

        if let title {
            store.updateProjectTask(project.id, taskID: original.id, title: title)
        }
        if args.has("due") {
            // Only a task the Mac already put on the calendar has its event moved along with it.
            let writer = original.calendarEventID == nil ? nil : linkedEventWriter
            store.setProjectTaskDueDate(project.id, taskID: original.id, date: due?.date, calendarManager: writer)
        }
        if let completed, completed != original.isCompleted {
            store.toggleProjectTask(project.id, taskID: original.id)
        }
        return try currentProjectTaskJSON(project.id, taskID: original.id)
    }

    func deleteProjectTask(_ args: AgentArguments) throws -> JSONValue {
        let project = try findProject(args, key: "project_id")
        let found = try findProjectTask(args, in: project)
        store.deleteProjectTask(project.id, taskID: found.id, calendarManager: linkedEventWriter)
        return deletedJSON(id: found.id, name: found.title)
    }

    private func currentProjectJSON(_ id: UUID) throws -> JSONValue {
        guard let project = store.projects.first(where: { $0.id == id }) else {
            throw AgentToolError("The project is no longer there.")
        }
        return projectJSON(project)
    }

    private func currentProjectTaskJSON(_ projectID: UUID, taskID: UUID) throws -> JSONValue {
        guard let project = store.projects.first(where: { $0.id == projectID }),
              let found = project.tasks.first(where: { $0.id == taskID }) else {
            throw AgentToolError("The task is no longer there.")
        }
        return projectTaskJSON(found)
    }
}

// MARK: - Notes

extension AgentToolbox {
    func listNotes(_ args: AgentArguments) throws -> JSONValue {
        let query = try args.string("query")
        let limit = try max(1, args.int("limit") ?? 50)

        var notes = store.notes.sorted { $0.updatedAt > $1.updatedAt }
        if let query {
            notes = notes.filter { $0.content.range(of: query, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
        }
        var result = JSONObject()
        result["notes"] = .array(notes.prefix(limit).map(noteJSON))
        result["total"] = .int(notes.count)
        return .object(result)
    }

    func createNote(_ args: AgentArguments) throws -> JSONValue {
        let content = try args.requiredString("content")
        guard let created = store.addNote(content: content) else {
            throw AgentToolError("The note could not be added.")
        }
        return noteJSON(created)
    }

    func updateNote(_ args: AgentArguments) throws -> JSONValue {
        let found = try findNote(args)
        let content = try args.requiredString("content")
        store.updateNote(found, content: content)
        guard let updated = store.notes.first(where: { $0.id == found.id }) else {
            throw AgentToolError("The note is no longer there.")
        }
        return noteJSON(updated)
    }

    func deleteNote(_ args: AgentArguments) throws -> JSONValue {
        let found = try findNote(args)
        store.deleteNote(found)
        return deletedJSON(id: found.id, name: String(found.content.prefix(60)))
    }
}

// MARK: - Brain dumps

extension AgentToolbox {
    func listBrainDumps(_ args: AgentArguments) throws -> JSONValue {
        let limit = try max(1, args.int("limit") ?? 20)
        var result = JSONObject()
        result["brain_dumps"] = .array(store.brainDumps.prefix(limit).map(brainDumpJSON))
        result["total"] = .int(store.brainDumps.count)
        return .object(result)
    }

    func createBrainDump(_ args: AgentArguments) throws -> JSONValue {
        let text = try args.requiredString("text")
        guard let created = store.addBrainDump(rawText: text) else {
            throw AgentToolError("The brain dump could not be added.")
        }
        return brainDumpJSON(created)
    }

    func deleteBrainDump(_ args: AgentArguments) throws -> JSONValue {
        let id = try args.uuid("id")
        guard let found = store.brainDumps.first(where: { $0.id == id }) else {
            throw AgentToolError("No brain dump has the id \(id.uuidString). Use list_brain_dumps to find it.")
        }
        store.deleteBrainDump(found)
        return deletedJSON(id: found.id, name: found.title)
    }
}

// MARK: - Categories

extension AgentToolbox {
    func listCategories(_ args: AgentArguments) throws -> JSONValue {
        var result = JSONObject()
        result["categories"] = .array(store.categories.map(categoryJSON))
        return .object(result)
    }

    func createCategory(_ args: AgentArguments) throws -> JSONValue {
        let name = try args.requiredString("name")
        let color = try args.string("color")
        if let color, !Self.isHexColor(color) {
            throw AgentToolError("\"color\" must look like #4FC3F7.")
        }

        let existing = store.categories.first { $0.name.localizedCaseInsensitiveCompare(name) == .orderedSame }
        if existing == nil, let color {
            store.addCategory(name: name, colorHex: color.uppercased())
        } else if existing == nil {
            store.categoryID(forTag: name)
        }
        guard let category = store.categories.first(where: {
            $0.name.localizedCaseInsensitiveCompare(name) == .orderedSame
        }) else {
            throw AgentToolError("The category could not be added.")
        }
        return categoryJSON(category)
    }

    func deleteCategory(_ args: AgentArguments) throws -> JSONValue {
        let id = try args.uuid("id")
        guard let found = store.categories.first(where: { $0.id == id }) else {
            throw AgentToolError("No category has the id \(id.uuidString). Use list_categories to find it.")
        }
        store.deleteCategory(found)
        return deletedJSON(id: found.id, name: found.name)
    }

    private static func isHexColor(_ text: String) -> Bool {
        let digits = text.dropFirst()
        return text.hasPrefix("#") && digits.count == 6 && digits.allSatisfy(\.isHexDigit)
    }
}

// MARK: - Calendar

extension AgentToolbox {
    private static let calendarUnavailable = "The calendar can't be reached from this device."

    func listCalendarEvents(_ args: AgentArguments) throws -> JSONValue {
        guard let calendar else { throw AgentToolError(Self.calendarUnavailable) }
        let startInput = try args.date("start", calendar: dayCalendar)
        let endInput = try args.date("end", calendar: dayCalendar)

        let start = startInput?.date ?? clock()
        let end: Date
        if let endInput {
            // A day on its own runs to the end of that day.
            end = endInput.hasTime ? endInput.date : startOfNextDay(after: endInput.date)
        } else {
            end = dayCalendar.date(byAdding: .day, value: 7, to: start) ?? start.addingTimeInterval(7 * 86_400)
        }
        guard end > start else {
            throw AgentToolError("\"end\" must be after \"start\".")
        }

        let events = try calendar.agentEvents(from: start, to: end)
        var result = JSONObject()
        result["events"] = .array(events.map(eventJSON))
        return .object(result)
    }

    func createCalendarEvent(_ args: AgentArguments) throws -> JSONValue {
        guard let calendar else { throw AgentToolError(Self.calendarUnavailable) }
        let title = try args.requiredString("title")
        guard let start = try args.date("start", calendar: dayCalendar) else {
            throw AgentToolError("\"start\" is required.")
        }
        let endInput = try args.date("end", calendar: dayCalendar)
        let location = try args.string("location")
        let notes = try args.string("notes")

        let isAllDay = !start.hasTime
        let end: Date
        if isAllDay {
            end = endInput?.date ?? start.date
            guard end >= start.date else {
                throw AgentToolError("\"end\" must not be before \"start\".")
            }
        } else {
            end = endInput?.date ?? start.date.addingTimeInterval(60 * 60)
            guard end > start.date else {
                throw AgentToolError("\"end\" must be after \"start\".")
            }
        }

        let request = AgentCalendarRequest(
            title: title, start: start.date, end: end, isAllDay: isAllDay, location: location, notes: notes
        )
        let created = try calendar.agentCreateEvent(request)
        return eventJSON(created)
    }
}
