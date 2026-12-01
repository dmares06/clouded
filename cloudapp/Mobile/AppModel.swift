import CloudKit
import Combine
import SwiftUI
import WidgetKit

/// Owns the iPhone app's data store, iCloud sync and focus timer, and keeps widgets fresh.
@MainActor
final class AppModel: ObservableObject {
    let dataStore: DataStore
    let syncStatus = SyncStatusModel()
    let focusTimer: FocusTimer
    let calendar = CalendarModel()

    private let sync: CloudSyncEngine
    private var widgetRefresh: AnyCancellable?

    init() {
        // Defaults are seeded after the first iCloud fetch, so the Mac's categories aren't duplicated.
        let store = DataStore(seedDefaultCategories: false)
        dataStore = store
        focusTimer = FocusTimer(dataStore: store)

        sync = CloudSyncEngine(dataStore: store, status: syncStatus)
        sync.onFetchCompleted = { store.seedDefaultCategoriesIfNeeded() }
        sync.start()

        // Widgets read the same files; refresh them shortly after any change settles.
        widgetRefresh = store.objectWillChange
            .debounce(for: .seconds(1), scheduler: RunLoop.main)
            .sink { WidgetCenter.shared.reloadAllTimelines() }

        Task { await checkICloudAccount() }
    }

    func sceneBecameActive() {
        // Pick up anything a widget button changed while the app was in the background.
        dataStore.reloadFromDisk()
        sync.uploadPendingWidgetChanges()
        focusTimer.refresh()
        calendar.refresh()
        Task { await sync.fetchChanges() }
    }

    func sceneMovedToBackground() {
        WidgetCenter.shared.reloadAllTimelines()
        Task { await sync.sendChanges() }
    }

    func syncNow() {
        Task {
            await sync.sendChanges()
            await sync.fetchChanges()
        }
    }

    private func checkICloudAccount() async {
        let status = try? await CKContainer(identifier: CloudedConfig.cloudKitContainerID).accountStatus()
        guard status != .available else { return }
        syncStatus.set(.noAccount)
        // Without iCloud there is nothing to fetch, so seed the defaults now.
        dataStore.seedDefaultCategoriesIfNeeded()
    }
}
