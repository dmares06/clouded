import AppIntents

/// "Add a task to Clouded": works from Siri, Spotlight, the Shortcuts app and the Action button.
struct AddTaskIntent: AppIntent {
    static let title: LocalizedStringResource = "Add Task"
    static let description = IntentDescription("Adds a task to Clouded. Dates like “Friday at 3pm” become the due date.")

    @Parameter(title: "Task", requestValueDialog: "What's the task?")
    var text: String

    static var parameterSummary: some ParameterSummary {
        Summary("Add \(\.$text) to Clouded")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        AppModel.shared.loadLatestFromDisk()
        guard let task = AppModel.shared.captureTask(text, askForReminders: false) else {
            return .result(dialog: "I couldn't add an empty task.")
        }
        await AppModel.shared.backgroundSync()
        let due = task.dueDate.map { " for \(DueLabel.text(for: $0, hasTime: task.hasDueTime))" } ?? ""
        return .result(dialog: "Added “\(task.title)”\(due).")
    }
}

/// "Brain dump in Clouded": saves everything you say as one dump, split into items.
struct AddBrainDumpIntent: AppIntent {
    static let title: LocalizedStringResource = "Brain Dump"
    static let description = IntentDescription("Saves what's on your mind to Clouded and splits it into items.")

    @Parameter(title: "Thoughts", requestValueDialog: "What's on your mind?")
    var text: String

    static var parameterSummary: some ParameterSummary {
        Summary("Brain dump \(\.$text)")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        AppModel.shared.loadLatestFromDisk()
        guard let dump = AppModel.shared.dataStore.addBrainDump(rawText: text) else {
            return .result(dialog: "There was nothing to save.")
        }
        await AppModel.shared.backgroundSync()
        let count = dump.structuredItems.count
        return .result(dialog: "Saved \(count) \(count == 1 ? "item" : "items") to your brain dump.")
    }
}

/// "Start focus in Clouded": starts the focus timer and its Live Activity.
struct StartFocusIntent: AppIntent {
    static let title: LocalizedStringResource = "Start Focus"
    static let description = IntentDescription("Starts a focus session in Clouded.")

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let timer = AppModel.shared.focusTimer
        guard timer.phase != .running else {
            return .result(dialog: "A session is already running.")
        }
        if timer.isBreak { timer.switchMode() }
        timer.start()
        return .result(dialog: "Started a \(timer.focusMinutes)-minute focus session.")
    }
}

struct CloudedShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: AddTaskIntent(),
            phrases: [
                "Add a task to \(.applicationName)",
                "Add to \(.applicationName)",
                "New \(.applicationName) task",
            ],
            shortTitle: "Add Task",
            systemImageName: "plus.circle"
        )
        AppShortcut(
            intent: AddBrainDumpIntent(),
            phrases: [
                "Brain dump in \(.applicationName)",
                "\(.applicationName) brain dump",
            ],
            shortTitle: "Brain Dump",
            systemImageName: "brain"
        )
        AppShortcut(
            intent: StartFocusIntent(),
            phrases: [
                "Start focus in \(.applicationName)",
                "Start a \(.applicationName) focus session",
            ],
            shortTitle: "Start Focus",
            systemImageName: "timer"
        )
    }
}
