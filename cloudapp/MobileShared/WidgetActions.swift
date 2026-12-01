import AppIntents
import Foundation
import WidgetKit

enum WidgetKinds {
    static let progress = "CloudedProgressWidget"
    static let tasks = "CloudedTasksWidget"
    static let goals = "CloudedGoalsWidget"
    static let todayTasks = "CloudedTodayTasksWidget"
    static let nextEvent = "CloudedNextEventWidget"
    static let capture = "CloudedCaptureWidget"
}

/// Edits made from widget buttons. They run in the widget's process, so they write the shared files
/// and log the change; the app uploads the log to iCloud the next time it becomes active.
enum WidgetActions {
    static func toggleTodo(id: UUID) {
        mutate { store in
            guard let todo = store.todos.first(where: { $0.id == id }) else { return }
            store.toggleTodo(todo)
        }
    }

    static func toggleGoal(id: UUID) {
        mutate { store in
            guard let goal = store.goals.first(where: { $0.id == id }) else { return }
            store.toggleGoal(goal)
        }
    }

    private static func mutate(_ body: (DataStore) -> Void) {
        let store = DataStore(seedDefaultCategories: false)
        let log = PendingChangeLog(directory: store.directory)
        store.changeObserver = log
        body(store)
        WidgetCenter.shared.reloadAllTimelines()
    }
}

struct ToggleTodoIntent: AppIntent {
    static let title: LocalizedStringResource = "Complete Task"
    static let isDiscoverable = false

    @Parameter(title: "Task ID")
    var taskID: String

    init() {}

    init(taskID: UUID) {
        self.taskID = taskID.uuidString
    }

    func perform() async throws -> some IntentResult {
        if let id = UUID(uuidString: taskID) {
            WidgetActions.toggleTodo(id: id)
        }
        return .result()
    }
}

struct ToggleGoalIntent: AppIntent {
    static let title: LocalizedStringResource = "Complete Goal"
    static let isDiscoverable = false

    @Parameter(title: "Goal ID")
    var goalID: String

    init() {}

    init(goalID: UUID) {
        self.goalID = goalID.uuidString
    }

    func perform() async throws -> some IntentResult {
        if let id = UUID(uuidString: goalID) {
            WidgetActions.toggleGoal(id: id)
        }
        return .result()
    }
}
