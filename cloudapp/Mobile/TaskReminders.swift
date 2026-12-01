import Combine
import os
import UserNotifications

/// Local notifications for tasks with a due date: at the due time, or at 9 AM on the due day.
/// Reminders are rebuilt from the task list whenever it changes, so edits, completions and
/// changes synced from the Mac are always reflected.
@MainActor
final class TaskReminders: NSObject, ObservableObject {
    @Published private(set) var isAuthorized = false

    /// Called after a notification button changed a task, so the change can be synced.
    var onTaskChanged: (() async -> Void)?

    private let dataStore: DataStore
    private let router: AppRouter
    private let center = UNUserNotificationCenter.current()
    private let logger = Logger(subsystem: "com.kimberlymares.Cloud", category: "Reminders")
    private var taskChanges: AnyCancellable?
    /// The reschedule in flight. Each new one waits for it, so two runs never interleave.
    private var rescheduling: Task<Void, Never>?

    private enum ID {
        static let category = "clouded.task"
        static let done = "clouded.task.done"
        static let snooze = "clouded.task.snooze"
        static let reminderPrefix = "clouded.task.due."
        static let snoozePrefix = "clouded.task.snoozed."
        static let taskKey = "taskID"
    }

    private static let snoozeInterval: TimeInterval = 60 * 60

    init(dataStore: DataStore, router: AppRouter) {
        self.dataStore = dataStore
        self.router = router
    }

    func start() {
        center.delegate = self
        center.setNotificationCategories([
            UNNotificationCategory(
                identifier: ID.category,
                actions: [
                    UNNotificationAction(identifier: ID.done, title: "Mark Done"),
                    UNNotificationAction(identifier: ID.snooze, title: "Remind Me in 1 Hour"),
                ],
                intentIdentifiers: []
            ),
        ])
        taskChanges = dataStore.$todos
            .debounce(for: .seconds(1), scheduler: RunLoop.main)
            .sink { [weak self] _ in
                Task { await self?.reschedule() }
            }
    }

    /// Asks for permission the first time; afterwards just reports the current setting.
    @discardableResult
    func requestAuthorization() async -> Bool {
        do {
            _ = try await center.requestAuthorization(options: [.alert, .sound, .badge])
        } catch {
            logger.error("Notification permission request failed: \(error.localizedDescription, privacy: .public)")
        }
        await reschedule()
        return isAuthorized
    }

    /// Replaces every pending task reminder with the current plan. Runs one at a time: an older
    /// run finishing late could otherwise re-add a reminder that a newer run had just removed.
    func reschedule() async {
        let previous = rescheduling
        let run = Task { [weak self] in
            await previous?.value
            await self?.rebuildReminders()
        }
        rescheduling = run
        await run.value
    }

    private func rebuildReminders() async {
        let status = await center.notificationSettings().authorizationStatus
        isAuthorized = [.authorized, .provisional, .ephemeral].contains(status)
        guard isAuthorized else { return }

        // Drop every scheduled reminder, plus snoozes for tasks that are done or gone.
        let openTaskIDs = Set(dataStore.todos.filter { !$0.isCompleted }.map(\.id.uuidString))
        let stale = await center.pendingNotificationRequests()
            .map(\.identifier)
            .filter { identifier in
                if identifier.hasPrefix(ID.reminderPrefix) { return true }
                guard identifier.hasPrefix(ID.snoozePrefix) else { return false }
                return !openTaskIDs.contains(String(identifier.dropFirst(ID.snoozePrefix.count)))
            }
        center.removePendingNotificationRequests(withIdentifiers: stale)

        for reminder in ReminderPlan.reminders(for: dataStore.todos) {
            let components = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: reminder.fireDate)
            let request = UNNotificationRequest(
                identifier: ID.reminderPrefix + reminder.taskID.uuidString,
                content: content(title: reminder.title, body: reminder.isTimed ? "Due now" : "Due today", taskID: reminder.taskID),
                trigger: UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
            )
            do {
                try await center.add(request)
            } catch {
                logger.error("Couldn't schedule a task reminder: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    private func content(title: String, body: String, taskID: UUID) -> UNMutableNotificationContent {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        content.categoryIdentifier = ID.category
        content.userInfo = [ID.taskKey: taskID.uuidString]
        return content
    }

    private func handle(action: String, taskID: UUID?, title: String) async {
        // A widget may have edited the files while the app sat in the background; start from those.
        dataStore.reloadFromDisk()
        switch action {
        case ID.done:
            guard let todo = dataStore.todos.first(where: { $0.id == taskID }), !todo.isCompleted else { return }
            dataStore.toggleTodo(todo)
            await onTaskChanged?()
        case ID.snooze:
            guard let taskID else { return }
            let request = UNNotificationRequest(
                identifier: ID.snoozePrefix + taskID.uuidString,
                content: content(title: title, body: "Snoozed reminder", taskID: taskID),
                trigger: UNTimeIntervalNotificationTrigger(timeInterval: Self.snoozeInterval, repeats: false)
            )
            do {
                try await center.add(request)
            } catch {
                logger.error("Couldn't snooze a reminder: \(error.localizedDescription, privacy: .public)")
            }
        case UNNotificationDefaultActionIdentifier:
            if taskID != nil { router.destination = .tasks }
        default:
            break
        }
    }
}

extension TaskReminders: UNUserNotificationCenterDelegate {
    /// Show reminders (and the focus timer's alert) even while Clouded is open.
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse
    ) async {
        let content = response.notification.request.content
        let taskID = (content.userInfo[ID.taskKey] as? String).flatMap(UUID.init(uuidString:))
        await handle(action: response.actionIdentifier, taskID: taskID, title: content.title)
    }
}
