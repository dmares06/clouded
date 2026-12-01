import Foundation
import Combine
import os.log
import UniformTypeIdentifiers

private let logger = Logger(subsystem: "com.clouded.app", category: "DataStore")

final class DataStore: ObservableObject {
    @Published private(set) var todos: [TodoItem] = []
    @Published private(set) var notes: [NoteItem] = []
    @Published private(set) var projects: [Project] = []
    @Published private(set) var brainDumps: [BrainDump] = []
    @Published private(set) var categories: [TaskCategory] = []
    @Published private(set) var allStats: [MonthlyStats] = []
    @Published private(set) var goals: [GoalItem] = []

    private let fileManager = FileManager.default
    private let todosURL: URL
    private let notesURL: URL
    private let projectsURL: URL
    private let brainDumpsURL: URL
    private let categoriesURL: URL
    private let statsURL: URL
    private let goalsURL: URL
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    init() {
        let appSupport = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let cloudDir = appSupport.appendingPathComponent("Cloud", isDirectory: true)

        if !fileManager.fileExists(atPath: cloudDir.path) {
            try? fileManager.createDirectory(at: cloudDir, withIntermediateDirectories: true)
        }

        todosURL = cloudDir.appendingPathComponent("todos.json")
        notesURL = cloudDir.appendingPathComponent("notes.json")
        projectsURL = cloudDir.appendingPathComponent("projects.json")
        brainDumpsURL = cloudDir.appendingPathComponent("braindumps.json")
        categoriesURL = cloudDir.appendingPathComponent("categories.json")
        statsURL = cloudDir.appendingPathComponent("stats.json")
        goalsURL = cloudDir.appendingPathComponent("goals.json")

        encoder.dateEncodingStrategy = .iso8601
        decoder.dateDecodingStrategy = .iso8601

        loadAll()
    }

    // MARK: - Category Helpers

    func category(for id: UUID?) -> TaskCategory? {
        guard let id = id else { return nil }
        return categories.first { $0.id == id }
    }

    // MARK: - Stats

    var currentMonthStats: MonthlyStats {
        let key = MonthlyStats.currentMonthKey
        return allStats.first { $0.monthKey == key } ?? MonthlyStats(monthKey: key)
    }

    func incrementStat(_ update: (inout MonthlyStats) -> Void) {
        let key = MonthlyStats.currentMonthKey
        if let idx = allStats.firstIndex(where: { $0.monthKey == key }) {
            var stats = allStats[idx]
            update(&stats)
            allStats = allStats.enumerated().map { $0.offset == idx ? stats : $0.element }
        } else {
            var stats = MonthlyStats(monthKey: key)
            update(&stats)
            allStats = allStats + [stats]
        }
        saveStats()
    }

    func recordFocusSession(minutes: Int) {
        incrementStat { stats in
            stats.focusSessionsCompleted += 1
            stats.focusMinutes += minutes
        }
    }

    // MARK: - Categories

    func addCategory(name: String, colorHex: String) {
        guard !name.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        let cat = TaskCategory(name: name.trimmingCharacters(in: .whitespaces), colorHex: colorHex)
        categories = categories + [cat]
        saveCategories()
    }

    @discardableResult
    func categoryID(forTag tag: String) -> UUID? {
        let name = tag.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return nil }
        if let existing = categories.first(where: { $0.name.localizedCaseInsensitiveCompare(name) == .orderedSame }) {
            return existing.id
        }

        let colorOptions = ["#4FC3F7", "#AB47BC", "#FFA726", "#66BB6A", "#EC407A", "#26C6DA", "#5C6BC0"]
        let colorSeed = name.unicodeScalars.reduce(0) { $0 + Int($1.value) }
        let color = colorOptions[colorSeed % colorOptions.count]
        let category = TaskCategory(name: name, colorHex: color)
        categories = categories + [category]
        saveCategories()
        return category.id
    }

    func deleteCategory(_ cat: TaskCategory) {
        categories = categories.filter { $0.id != cat.id }
        // Remove category from tasks that had it
        todos = todos.map { $0.categoryID == cat.id ? $0.withCategory(nil) : $0 }
        saveCategories()
        saveTodos()
    }

    // MARK: - Todos

    @discardableResult
    func addTodo(title: String, categoryID: UUID? = nil) -> TodoItem? {
        guard !title.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
        let newTodo = TodoItem(title: title.trimmingCharacters(in: .whitespaces), categoryID: categoryID)
        todos = [newTodo] + todos
        saveTodos()
        incrementStat { $0.tasksCreated += 1 }
        return newTodo
    }

    func toggleTodo(_ item: TodoItem) {
        if !item.isCompleted {
            incrementStat { $0.tasksCompleted += 1 }
        }
        todos = todos.map { $0.id == item.id ? $0.toggled() : $0 }
        saveTodos()
    }

    func deleteTodo(_ item: TodoItem, calendarManager: CalendarManager? = nil) {
        if let eventID = item.calendarEventID {
            calendarManager?.deleteEvent(identifier: eventID)
        }
        todos = todos.filter { $0.id != item.id }
        saveTodos()
    }

    func updateTodo(_ item: TodoItem, title: String) {
        guard !title.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        todos = todos.map { $0.id == item.id ? $0.withTitle(title.trimmingCharacters(in: .whitespaces)) : $0 }
        saveTodos()
    }

    func setTaskDueDate(_ item: TodoItem, date: Date?, calendarManager: CalendarManager) {
        // Remove old calendar event if one exists
        if let oldEventID = item.calendarEventID {
            calendarManager.deleteEvent(identifier: oldEventID)
        }

        // Create new calendar event if a date was provided
        var newEventID: String?
        if let date = date {
            newEventID = calendarManager.createAllDayEvent(title: item.title, date: date)
        }

        let updated = item.withDueDate(date, calendarEventID: newEventID)
        todos = todos.map { $0.id == item.id ? updated : $0 }
        saveTodos()
    }

    func clearCompleted() {
        todos = todos.filter { !$0.isCompleted }
        saveTodos()
    }

    // MARK: - Notes

    func addNote() -> NoteItem {
        let note = NoteItem()
        notes = [note] + notes
        saveNotes()
        incrementStat { $0.notesCreated += 1 }
        return note
    }

    @discardableResult
    func addNote(content: String) -> NoteItem? {
        let trimmed = content.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let note = NoteItem(content: trimmed)
        notes = [note] + notes
        saveNotes()
        incrementStat { $0.notesCreated += 1 }
        return note
    }

    func updateNote(_ item: NoteItem, content: String) {
        notes = notes.map { $0.id == item.id ? $0.withContent(content) : $0 }
        saveNotes()
    }

    func deleteNote(_ item: NoteItem) {
        notes = notes.filter { $0.id != item.id }
        saveNotes()
    }

    // MARK: - Projects

    @discardableResult
    func addProject(name: String) -> Project? {
        guard !name.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
        let project = Project(name: name.trimmingCharacters(in: .whitespaces))
        projects = projects + [project]
        saveProjects()
        incrementStat { $0.projectsCreated += 1 }
        return project
    }

    func deleteProject(_ project: Project) {
        projects = projects.filter { $0.id != project.id }
        saveProjects()
    }

    func renameProject(_ project: Project, to name: String) {
        projects = projects.map { $0.id == project.id ? $0.withName(name) : $0 }
        saveProjects()
    }

    @discardableResult
    func addTaskToProject(_ projectID: UUID, title: String) -> TodoItem? {
        guard !title.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
        let task = TodoItem(title: title.trimmingCharacters(in: .whitespaces))
        projects = projects.map { $0.id == projectID ? $0.addingTask(task) : $0 }
        saveProjects()
        incrementStat { $0.tasksCreated += 1 }
        return task
    }

    func project(matching reference: String) -> Project? {
        let needle = reference.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !needle.isEmpty else { return nil }
        return projects.first { project in
            project.name.localizedCaseInsensitiveCompare(needle) == .orderedSame
        } ?? projects.first { project in
            project.name.range(of: needle, options: [.caseInsensitive, .diacriticInsensitive]) != nil
        }
    }

    func toggleProjectTask(_ projectID: UUID, taskID: UUID) {
        projects = projects.map { $0.id == projectID ? $0.togglingTask(taskID) : $0 }
        saveProjects()
    }

    func updateProjectTask(_ projectID: UUID, taskID: UUID, title: String) {
        guard !title.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        projects = projects.map { $0.id == projectID ? $0.updatingTask(taskID, title: title.trimmingCharacters(in: .whitespaces)) : $0 }
        saveProjects()
    }

    func setProjectTaskDueDate(_ projectID: UUID, taskID: UUID, date: Date?, calendarManager: CalendarManager) {
        guard let project = projects.first(where: { $0.id == projectID }),
              let task = project.tasks.first(where: { $0.id == taskID }) else {
            return
        }

        if let oldEventID = task.calendarEventID {
            calendarManager.deleteEvent(identifier: oldEventID)
        }

        var newEventID: String?
        if let date = date {
            newEventID = calendarManager.createAllDayEvent(title: "\(project.name): \(task.title)", date: date)
        }

        let updated = task.withDueDate(date, calendarEventID: newEventID)
        projects = projects.map { $0.id == projectID ? $0.replacingTask(taskID, with: updated) : $0 }
        saveProjects()
    }

    func deleteProjectTask(_ projectID: UUID, taskID: UUID, calendarManager: CalendarManager? = nil) {
        if let project = projects.first(where: { $0.id == projectID }),
           let task = project.tasks.first(where: { $0.id == taskID }),
           let eventID = task.calendarEventID {
            calendarManager?.deleteEvent(identifier: eventID)
        }
        projects = projects.map { $0.id == projectID ? $0.deletingTask(taskID) : $0 }
        saveProjects()
    }

    // MARK: - Brain Dumps

    @discardableResult
    func addBrainDump(rawText: String) -> BrainDump? {
        guard !rawText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        let structured = BrainDump.structure(rawText)
        let dump = BrainDump(rawText: rawText, structuredItems: structured)
        brainDumps = [dump] + brainDumps
        saveBrainDumps()
        incrementStat { $0.brainDumpsRecorded += 1 }
        return dump
    }

    func deleteBrainDump(_ dump: BrainDump) {
        brainDumps = brainDumps.filter { $0.id != dump.id }
        saveBrainDumps()
    }

    func convertDumpItemToTask(_ item: String) {
        addTodo(title: item)
    }

    // MARK: - Goals

    func addGoal(title: String) {
        guard !title.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        let newGoal = GoalItem(title: title.trimmingCharacters(in: .whitespaces))
        goals = [newGoal] + goals
        saveGoals()
        incrementStat { $0.goalsCreated += 1 }
    }

    func toggleGoal(_ item: GoalItem) {
        if !item.isCompleted {
            incrementStat { $0.goalsCompleted += 1 }
        }
        goals = goals.map { $0.id == item.id ? $0.toggled() : $0 }
        saveGoals()
    }

    func deleteGoal(_ item: GoalItem) {
        goals = goals.filter { $0.id != item.id }
        saveGoals()
    }

    func updateGoal(_ item: GoalItem, title: String) {
        guard !title.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        goals = goals.map { $0.id == item.id ? $0.withTitle(title.trimmingCharacters(in: .whitespaces)) : $0 }
        saveGoals()
    }

    func clearCompletedGoals() {
        goals = goals.filter { !$0.isCompleted }
        saveGoals()
    }

    // MARK: - Persistence

    private func loadAll() {
        if let data = try? Data(contentsOf: todosURL),
           let loaded = try? decoder.decode([TodoItem].self, from: data) {
            todos = loaded
        }

        if let data = try? Data(contentsOf: notesURL),
           let loaded = try? decoder.decode([NoteItem].self, from: data) {
            notes = loaded
        }

        if let data = try? Data(contentsOf: projectsURL),
           let loaded = try? decoder.decode([Project].self, from: data) {
            projects = loaded
        }

        if let data = try? Data(contentsOf: brainDumpsURL),
           let loaded = try? decoder.decode([BrainDump].self, from: data) {
            brainDumps = loaded
        }

        if let data = try? Data(contentsOf: categoriesURL),
           let loaded = try? decoder.decode([TaskCategory].self, from: data) {
            categories = loaded
        } else {
            // Seed with defaults on first launch
            categories = TaskCategory.defaults
            saveCategories()
        }

        if let data = try? Data(contentsOf: statsURL),
           let loaded = try? decoder.decode([MonthlyStats].self, from: data) {
            allStats = loaded
        }

        if let data = try? Data(contentsOf: goalsURL),
           let loaded = try? decoder.decode([GoalItem].self, from: data) {
            goals = loaded
        }
    }

    private func save<T: Encodable>(_ items: T, to url: URL, label: String) {
        do {
            let data = try encoder.encode(items)
            try data.write(to: url, options: .atomic)
        } catch {
            logger.error("Failed to save \(label) to \(url.path): \(error.localizedDescription)")
        }
    }

    private func saveBrainDumps() { save(brainDumps, to: brainDumpsURL, label: "brain dumps") }
    private func saveTodos() { save(todos, to: todosURL, label: "todos") }
    private func saveNotes() { save(notes, to: notesURL, label: "notes") }
    private func saveProjects() { save(projects, to: projectsURL, label: "projects") }
    private func saveCategories() { save(categories, to: categoriesURL, label: "categories") }
    private func saveStats() { save(allStats, to: statsURL, label: "stats") }
    private func saveGoals() { save(goals, to: goalsURL, label: "goals") }
}

enum CloudDragKind: String, Codable {
    case task
    case note
    case goal
    case brainDump
    case project
    case projectTask
    case external
}

struct CloudDragPayload: Codable {
    let kind: CloudDragKind
    let id: UUID?
    let projectID: UUID?
    let text: String

    init(kind: CloudDragKind, id: UUID? = nil, projectID: UUID? = nil, text: String) {
        self.kind = kind
        self.id = id
        self.projectID = projectID
        self.text = text
    }

    var itemProvider: NSItemProvider {
        NSItemProvider(object: encodedString as NSString)
    }

    private var encodedString: String {
        guard let data = try? JSONEncoder().encode(self),
              let string = String(data: data, encoding: .utf8)
        else {
            return text
        }
        return string
    }

    static func load(from providers: [NSItemProvider], completion: @escaping @MainActor (CloudDragPayload) -> Void) -> Bool {
        guard let provider = providers.first(where: { $0.hasItemConformingToTypeIdentifier(UTType.plainText.identifier) }) else {
            return false
        }

        provider.loadItem(forTypeIdentifier: UTType.plainText.identifier, options: nil) { item, _ in
            let string: String?
            if let item = item as? String {
                string = item
            } else if let data = item as? Data {
                string = String(data: data, encoding: .utf8)
            } else if let item = item as? NSString {
                string = item as String
            } else {
                string = nil
            }

            guard let raw = string?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
                return
            }

            let payload: CloudDragPayload
            if let data = raw.data(using: .utf8),
               let decoded = try? JSONDecoder().decode(CloudDragPayload.self, from: data) {
                payload = decoded
            } else {
                payload = CloudDragPayload(kind: .external, text: raw)
            }

            Task { @MainActor in
                completion(payload)
            }
        }

        return true
    }
}

extension DataStore {
    func deleteDraggedPayload(_ payload: CloudDragPayload, calendarManager: CalendarManager? = nil) {
        switch payload.kind {
        case .task:
            if let id = payload.id, let todo = todos.first(where: { $0.id == id }) {
                deleteTodo(todo, calendarManager: calendarManager)
            }
        case .note:
            if let id = payload.id, let note = notes.first(where: { $0.id == id }) {
                deleteNote(note)
            }
        case .goal:
            if let id = payload.id, let goal = goals.first(where: { $0.id == id }) {
                deleteGoal(goal)
            }
        case .brainDump:
            if let id = payload.id, let dump = brainDumps.first(where: { $0.id == id }) {
                deleteBrainDump(dump)
            }
        case .project:
            if let id = payload.id, let project = projects.first(where: { $0.id == id }) {
                deleteProject(project)
            }
        case .projectTask:
            if let projectID = payload.projectID, let id = payload.id {
                deleteProjectTask(projectID, taskID: id, calendarManager: calendarManager)
            }
        case .external:
            break
        }
    }
}
