import Foundation
import Combine
import os.log
import UniformTypeIdentifiers

private let logger = Logger(subsystem: "com.clouded.app", category: "DataStore")

final class DataStore: ObservableObject {
    @Published private(set) var todos: [TodoItem] = [] {
        didSet { report(SyncDiff.changes(.todo, old: oldValue, new: todos)) }
    }
    @Published private(set) var notes: [NoteItem] = [] {
        didSet { report(SyncDiff.changes(.note, old: oldValue, new: notes)) }
    }
    @Published private(set) var projects: [Project] = [] {
        didSet { report(SyncDiff.changes(.project, old: oldValue, new: projects)) }
    }
    @Published private(set) var brainDumps: [BrainDump] = [] {
        didSet { report(SyncDiff.changes(.brainDump, old: oldValue, new: brainDumps)) }
    }
    @Published private(set) var categories: [TaskCategory] = [] {
        didSet { report(SyncDiff.changes(.category, old: oldValue, new: categories)) }
    }
    /// This device's monthly stats. Other devices' stats live in `peerStats`.
    @Published private(set) var allStats: [MonthlyStats] = [] {
        didSet { report(SyncDiff.changes(.stats, old: oldValue, new: allStats)) }
    }
    @Published private(set) var goals: [GoalItem] = [] {
        didSet { report(SyncDiff.changes(.goal, old: oldValue, new: goals)) }
    }
    /// Monthly stats synced from other devices, keyed by device ID.
    @Published private(set) var peerStats: [String: [MonthlyStats]] = [:]

    /// Told about every local change. The sync engine sets itself here; the widget extension uses a pending-change log.
    weak var changeObserver: DataStoreChangeObserver?

    /// True while remote or on-disk state is being applied, so those writes are not echoed back to the sync engine.
    private var isApplyingExternalChanges = false

    let directory: URL
    private let fileManager = FileManager.default
    private let todosURL: URL
    private let notesURL: URL
    private let projectsURL: URL
    private let brainDumpsURL: URL
    private let categoriesURL: URL
    private let statsURL: URL
    private let peerStatsURL: URL
    private let goalsURL: URL
    let encoder = JSONEncoder()
    let decoder = JSONDecoder()

    /// - Parameters:
    ///   - directory: Folder holding the JSON files. Defaults to the platform location from `StorageLocation`.
    ///   - seedDefaultCategories: Seed the built-in categories when none exist yet. The iPhone app and widgets
    ///     pass `false` and seed after the first iCloud fetch, so two devices don't both create the defaults.
    init(directory: URL = StorageLocation.dataDirectory(), seedDefaultCategories: Bool = true) {
        self.directory = directory

        if !fileManager.fileExists(atPath: directory.path) {
            try? fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        }

        todosURL = directory.appendingPathComponent("todos.json")
        notesURL = directory.appendingPathComponent("notes.json")
        projectsURL = directory.appendingPathComponent("projects.json")
        brainDumpsURL = directory.appendingPathComponent("braindumps.json")
        categoriesURL = directory.appendingPathComponent("categories.json")
        statsURL = directory.appendingPathComponent("stats.json")
        peerStatsURL = directory.appendingPathComponent("peer-stats.json")
        goalsURL = directory.appendingPathComponent("goals.json")

        encoder.dateEncodingStrategy = .iso8601
        decoder.dateDecodingStrategy = .iso8601

        loadAll(seedDefaultCategories: seedDefaultCategories)
    }

    private func report(_ changes: DataStoreChangeSet) {
        guard !isApplyingExternalChanges, !changes.isEmpty else { return }
        changeObserver?.dataStore(self, didChange: changes)
    }

    /// Runs `body` without reporting its changes to `changeObserver`.
    func applyingExternalChanges(_ body: () -> Void) {
        let wasApplying = isApplyingExternalChanges
        isApplyingExternalChanges = true
        body()
        isApplyingExternalChanges = wasApplying
    }

    // MARK: - Category Helpers

    func category(for id: UUID?) -> TaskCategory? {
        guard let id = id else { return nil }
        return categories.first { $0.id == id }
    }

    // MARK: - Stats

    /// This month's stats summed across every synced device.
    var currentMonthStats: MonthlyStats {
        combinedStats(for: MonthlyStats.currentMonthKey)
    }

    func combinedStats(for monthKey: String) -> MonthlyStats {
        let local = allStats.first { $0.monthKey == monthKey } ?? MonthlyStats(monthKey: monthKey)
        return peerStats.values
            .compactMap { months in months.first { $0.monthKey == monthKey } }
            .reduce(local) { $0.adding($1) }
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

    /// Adds the built-in categories if there are none yet.
    func seedDefaultCategoriesIfNeeded() {
        guard categories.isEmpty else { return }
        categories = TaskCategory.defaults
        saveCategories()
    }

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
    func addTodo(
        title: String,
        categoryID: UUID? = nil,
        dueDate: Date? = nil,
        hasDueTime: Bool = false,
        recurrence: Recurrence? = nil,
        goalID: UUID? = nil
    ) -> TodoItem? {
        guard !title.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
        let newTodo = TodoItem(
            title: title.trimmingCharacters(in: .whitespaces),
            categoryID: categoryID,
            dueDate: dueDate,
            hasDueTime: hasDueTime,
            recurrence: recurrence,
            goalID: goalID
        )
        todos = [newTodo] + todos
        saveTodos()
        incrementStat { $0.tasksCreated += 1 }
        return newTodo
    }

    /// Adds a task from free text, reading any date, time or repeat rule out of it
    /// ("call mom Friday at 3pm") and suggesting a category when none is given.
    @discardableResult
    func addSmartTodo(text: String, categoryID: UUID? = nil, goalID: UUID? = nil, now: Date = Date()) -> TodoItem? {
        let parsed = SmartCapture.parse(text, now: now)
        let category = categoryID ?? SmartCapture.suggestCategory(for: parsed.title, categories: categories, todos: todos)
        return addTodo(
            title: parsed.title,
            categoryID: category,
            dueDate: parsed.dueDate,
            hasDueTime: parsed.hasDueTime,
            recurrence: parsed.recurrence,
            goalID: goalID
        )
    }

    /// Checks a task off or back on. Completing a repeating task adds its next occurrence;
    /// un-checking it takes that occurrence away again, as long as it hasn't been touched.
    func toggleTodo(_ item: TodoItem, now: Date = Date()) {
        guard let current = todos.first(where: { $0.id == item.id }) else { return }
        var updated = todos.map { $0.id == current.id ? $0.toggled(at: now) : $0 }

        if !current.isCompleted {
            incrementStat { $0.tasksCompleted += 1 }
            // The next occurrence has a predictable id, so it is only ever added once.
            if let next = current.nextOccurrence(after: now), !updated.contains(where: { $0.id == next.id }) {
                updated = [next] + updated
            }
        } else if let spawned = current.nextOccurrence(after: current.completedAt ?? now),
                  let existing = updated.first(where: { $0.id == spawned.id }),
                  !existing.isCompleted, existing.dueDate == spawned.dueDate, existing.title == spawned.title {
            updated = updated.filter { $0.id != spawned.id }
        }

        todos = updated
        saveTodos()
    }

    func deleteTodo(_ item: TodoItem, calendarManager: CalendarEventWriting? = nil) {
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

    /// Sets or clears a task's due date.
    /// - Parameters:
    ///   - hasTime: Whether `date` carries a time of day. `nil` keeps what the task has now: a timed task
    ///     moved to another day keeps its time (the Mac's date pickers only choose a day).
    ///   - calendarManager: Mirrors the due date as a calendar event. The iPhone passes `nil`, which
    ///     leaves any event the Mac created linked so the Mac can still update or remove it.
    func setTaskDueDate(_ item: TodoItem, date: Date?, hasTime: Bool? = nil, calendarManager: CalendarEventWriting?) {
        let current = todos.first(where: { $0.id == item.id }) ?? item
        let keepsTime = hasTime ?? current.hasDueTime
        var newDate = date
        if hasTime == nil, current.hasDueTime, let date, let oldDue = current.dueDate {
            let time = Calendar.current.dateComponents([.hour, .minute], from: oldDue)
            newDate = Calendar.current.date(
                bySettingHour: time.hour ?? 0, minute: time.minute ?? 0, second: 0, of: date
            ) ?? date
        }

        var eventID = current.calendarEventID
        if let calendarManager {
            if let oldEventID = current.calendarEventID {
                calendarManager.deleteEvent(identifier: oldEventID)
            }
            eventID = newDate.flatMap { calendarManager.createAllDayEvent(title: current.title, date: $0) }
        }

        todos = todos.map {
            $0.id == item.id ? $0.withDueDate(newDate, hasTime: keepsTime, calendarEventID: eventID) : $0
        }
        saveTodos()
    }

    func setTaskRecurrence(_ item: TodoItem, recurrence: Recurrence?) {
        todos = todos.map { $0.id == item.id ? $0.withRecurrence(recurrence) : $0 }
        saveTodos()
    }

    func setTaskCategory(_ item: TodoItem, categoryID: UUID?) {
        todos = todos.map { $0.id == item.id ? $0.withCategory(categoryID) : $0 }
        saveTodos()
    }

    /// Credits a finished focus session to the task it was started on.
    func addFocusMinutes(_ minutes: Int, toTask id: UUID) {
        guard minutes > 0, todos.contains(where: { $0.id == id }) else { return }
        todos = todos.map { $0.id == id ? $0.addingFocus(minutes: minutes) : $0 }
        saveTodos()
    }

    /// Removes finished tasks. Finished steps toward a goal stay, since they count toward its progress.
    func clearCompleted() {
        todos = todos.filter { !$0.isCompleted || $0.goalID != nil }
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

    func setProjectTaskDueDate(_ projectID: UUID, taskID: UUID, date: Date?, calendarManager: CalendarEventWriting?) {
        guard let project = projects.first(where: { $0.id == projectID }),
              let task = project.tasks.first(where: { $0.id == taskID }) else {
            return
        }

        if let oldEventID = task.calendarEventID {
            calendarManager?.deleteEvent(identifier: oldEventID)
        }

        var newEventID: String?
        if let date = date {
            newEventID = calendarManager?.createAllDayEvent(title: "\(project.name): \(task.title)", date: date)
        }

        let updated = task.withDueDate(date, calendarEventID: newEventID)
        projects = projects.map { $0.id == projectID ? $0.replacingTask(taskID, with: updated) : $0 }
        saveProjects()
    }

    func deleteProjectTask(_ projectID: UUID, taskID: UUID, calendarManager: CalendarEventWriting? = nil) {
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
        addSmartTodo(text: item)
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

    /// Deletes a goal. Its steps stay as ordinary tasks.
    func deleteGoal(_ item: GoalItem) {
        goals = goals.filter { $0.id != item.id }
        saveGoals()
        unlinkSteps(ofGoals: [item.id])
    }

    func setGoalTargetDate(_ item: GoalItem, date: Date?) {
        goals = goals.map { $0.id == item.id ? $0.withTargetDate(date) : $0 }
        saveGoals()
    }

    /// The tasks that are steps toward a goal: open ones first, soonest due at the top, then finished ones.
    func steps(for goalID: UUID) -> [TodoItem] {
        let steps = todos.filter { $0.goalID == goalID }
        let open = steps.filter { !$0.isCompleted }.sorted { first, second in
            switch (first.dueDate, second.dueDate) {
            case let (firstDue?, secondDue?): return firstDue < secondDue
            case (.some, nil): return true
            case (nil, .some): return false
            case (nil, nil): return first.createdAt < second.createdAt
            }
        }
        let done = steps.filter(\.isCompleted).sorted {
            ($0.completedAt ?? $0.createdAt) > ($1.completedAt ?? $1.createdAt)
        }
        return open + done
    }

    func progress(for goalID: UUID) -> GoalProgress {
        GoalProgress(steps: todos.filter { $0.goalID == goalID })
    }

    private func unlinkSteps(ofGoals goalIDs: Set<UUID>) {
        guard todos.contains(where: { todo in todo.goalID.map { goalIDs.contains($0) } ?? false }) else { return }
        todos = todos.map { todo in
            guard let goalID = todo.goalID, goalIDs.contains(goalID) else { return todo }
            return todo.withGoal(nil)
        }
        saveTodos()
    }

    func updateGoal(_ item: GoalItem, title: String) {
        guard !title.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        goals = goals.map { $0.id == item.id ? $0.withTitle(title.trimmingCharacters(in: .whitespaces)) : $0 }
        saveGoals()
    }

    func clearCompletedGoals() {
        let cleared = Set(goals.filter(\.isCompleted).map(\.id))
        goals = goals.filter { !$0.isCompleted }
        saveGoals()
        unlinkSteps(ofGoals: cleared)
    }

    // MARK: - Persistence

    /// Collections to swap in at once. `nil` leaves a collection unchanged.
    struct CollectionsUpdate {
        var todos: [TodoItem]?
        var notes: [NoteItem]?
        var projects: [Project]?
        var brainDumps: [BrainDump]?
        var categories: [TaskCategory]?
        var stats: [MonthlyStats]?
        var goals: [GoalItem]?
        var peerStats: [String: [MonthlyStats]]?
    }

    /// Replaces the given collections and saves them to disk.
    /// - Parameter reportChanges: `false` for changes that came from iCloud, so they aren't uploaded again.
    func replaceCollections(_ update: CollectionsUpdate, reportChanges: Bool) {
        let apply = {
            if let todos = update.todos, todos != self.todos { self.todos = todos; self.saveTodos() }
            if let notes = update.notes, notes != self.notes { self.notes = notes; self.saveNotes() }
            if let projects = update.projects, projects != self.projects { self.projects = projects; self.saveProjects() }
            if let dumps = update.brainDumps, dumps != self.brainDumps { self.brainDumps = dumps; self.saveBrainDumps() }
            if let categories = update.categories, categories != self.categories { self.categories = categories; self.saveCategories() }
            if let stats = update.stats, stats != self.allStats { self.allStats = stats; self.saveStats() }
            if let goals = update.goals, goals != self.goals { self.goals = goals; self.saveGoals() }
            if let peers = update.peerStats, peers != self.peerStats { self.peerStats = peers; self.savePeerStats() }
        }

        if reportChanges {
            apply()
        } else {
            applyingExternalChanges(apply)
        }
    }

    /// Re-reads the JSON files, e.g. after a widget edited them. Differences are reported so they get synced.
    func reloadFromDisk() {
        let loaded = readCollections()
        replaceCollections(loaded, reportChanges: true)
    }

    private func loadAll(seedDefaultCategories: Bool) {
        let loaded = readCollections()
        todos = loaded.todos ?? []
        notes = loaded.notes ?? []
        projects = loaded.projects ?? []
        brainDumps = loaded.brainDumps ?? []
        allStats = loaded.stats ?? []
        goals = loaded.goals ?? []
        peerStats = loaded.peerStats ?? [:]

        if let categories = loaded.categories {
            self.categories = categories
        } else if seedDefaultCategories {
            seedDefaultCategoriesIfNeeded()
        }
    }

    private func readCollections() -> CollectionsUpdate {
        CollectionsUpdate(
            todos: read([TodoItem].self, from: todosURL),
            notes: read([NoteItem].self, from: notesURL),
            projects: read([Project].self, from: projectsURL),
            brainDumps: read([BrainDump].self, from: brainDumpsURL),
            categories: read([TaskCategory].self, from: categoriesURL),
            stats: read([MonthlyStats].self, from: statsURL),
            goals: read([GoalItem].self, from: goalsURL),
            peerStats: read([String: [MonthlyStats]].self, from: peerStatsURL)
        )
    }

    private func read<T: Decodable>(_ type: T.Type, from url: URL) -> T? {
        guard fileManager.fileExists(atPath: url.path) else { return nil }
        do {
            return try decoder.decode(type, from: Data(contentsOf: url))
        } catch {
            logger.error("Failed to read \(url.lastPathComponent): \(error.localizedDescription)")
            return nil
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
    private func savePeerStats() { save(peerStats, to: peerStatsURL, label: "peer stats") }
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
    func deleteDraggedPayload(_ payload: CloudDragPayload, calendarManager: CalendarEventWriting? = nil) {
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
