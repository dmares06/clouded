import BackgroundTasks
import CloudKit
import Combine
import os
import SwiftUI
import WidgetKit

/// Where the app should navigate next. Set by widget links, notifications and Siri.
@MainActor
final class AppRouter: ObservableObject {
    @Published var destination: AppDestination?
    @Published var isCapturing = false

    func open(_ url: URL) {
        if AppDestination.isCapture(url) {
            isCapturing = true
        } else if let destination = AppDestination(url: url) {
            self.destination = destination
        }
    }
}

/// Owns the iPhone app's data store, iCloud sync, reminders and focus timer, and keeps widgets fresh.
/// A single shared instance, so Siri shortcuts and notification buttons that wake the app in the
/// background use the same store as the screens.
@MainActor
final class AppModel: ObservableObject {
    static let shared = AppModel()
    static let refreshTaskID = "com.kimberlymares.Cloud.refresh"

    let dataStore: DataStore
    let syncStatus = SyncStatusModel()
    let focusTimer: FocusTimer
    let calendar = CalendarModel()
    let router = AppRouter()
    let reminders: TaskReminders
    /// The link to the person's AI agents, when they've turned one on.
    let agent: AgentLink

    private let sync: CloudSyncEngine
    private let logger = Logger(subsystem: "com.kimberlymares.Cloud", category: "AppModel")
    private var widgetRefresh: AnyCancellable?
    private var agentRefresh: AnyCancellable?

    private static let refreshInterval: TimeInterval = 15 * 60

    private init() {
        // Defaults are seeded after the first iCloud fetch, so the Mac's categories aren't duplicated.
        let store = DataStore(seedDefaultCategories: false)
        dataStore = store
        focusTimer = FocusTimer(dataStore: store)
        reminders = TaskReminders(dataStore: store, router: router)
        agent = AgentLink(dataStore: store, calendar: calendar)

        sync = CloudSyncEngine(dataStore: store, status: syncStatus)
        sync.onFetchCompleted = { store.seedDefaultCategoriesIfNeeded() }
        sync.start()

        reminders.onTaskChanged = { [weak self] in await self?.backgroundSync() }
        reminders.start()

        // Widgets read the same files; refresh them shortly after any change settles.
        widgetRefresh = store.objectWillChange
            .debounce(for: .seconds(1), scheduler: RunLoop.main)
            .sink { WidgetCenter.shared.reloadAllTimelines() }

        // Keep a connected agent's copy current once a burst of edits has settled.
        let agentLink = agent
        agentRefresh = store.objectWillChange
            .debounce(for: .seconds(4), scheduler: RunLoop.main)
            .sink { Task { await agentLink.sync() } }

        Task { await checkICloudAccount() }
    }

    func sceneBecameActive() {
        // Pick up anything a widget button changed while the app was in the background.
        dataStore.reloadFromDisk()
        sync.uploadPendingWidgetChanges()
        focusTimer.refresh()
        calendar.refresh()
        Task {
            await sync.fetchChanges()
            await agent.sync()
            await reminders.reschedule()
        }
    }

    func sceneMovedToBackground() {
        WidgetCenter.shared.reloadAllTimelines()
        scheduleBackgroundRefresh()
        Task { await sync.sendChanges() }
    }

    func syncNow() {
        Task {
            await sync.sendChanges()
            await sync.fetchChanges()
            await agent.sync()
        }
    }

    // MARK: - Background sync

    /// Uploads widget edits and pulls the Mac's and agents' changes without the app being opened.
    /// Runs from iOS background refresh, iCloud's silent pushes and notification buttons.
    func backgroundSync() async {
        dataStore.reloadFromDisk()
        sync.uploadPendingWidgetChanges()
        await sync.sendChanges()
        await sync.fetchChanges()
        await agent.sync()
        focusTimer.refresh()
        await reminders.reschedule()
        WidgetCenter.shared.reloadAllTimelines()
    }

    /// Asks iOS to wake the app again later. iOS picks the actual time based on how the phone is used.
    func scheduleBackgroundRefresh() {
        let request = BGAppRefreshTaskRequest(identifier: Self.refreshTaskID)
        request.earliestBeginDate = Date(timeIntervalSinceNow: Self.refreshInterval)
        do {
            try BGTaskScheduler.shared.submit(request)
        } catch {
            // Expected in the Simulator and when Background App Refresh is off in Settings.
            logger.info("Background refresh not scheduled: \(error.localizedDescription, privacy: .public)")
        }
    }

    // MARK: - Capture (quick capture sheet, Siri)

    /// Call before changing data from Siri or another entry point that can run while the app is in
    /// the background: a widget may have edited the files since the app last looked at them.
    func loadLatestFromDisk() {
        dataStore.reloadFromDisk()
        sync.uploadPendingWidgetChanges()
    }

    /// Adds a task from free text, reading any date out of it, and asks for reminder permission if it has one.
    @discardableResult
    func captureTask(_ text: String, categoryID: UUID? = nil, askForReminders: Bool = true) -> TodoItem? {
        let task = dataStore.addSmartTodo(text: text, categoryID: categoryID)
        if askForReminders, task?.dueDate != nil {
            Task { await reminders.requestAuthorization() }
        }
        return task
    }

    private func checkICloudAccount() async {
        let status = try? await CKContainer(identifier: CloudedConfig.cloudKitContainerID).accountStatus()
        guard status != .available else { return }
        syncStatus.set(.noAccount)
        // Without iCloud there is nothing to fetch, so seed the defaults now.
        dataStore.seedDefaultCategoriesIfNeeded()
    }
}
