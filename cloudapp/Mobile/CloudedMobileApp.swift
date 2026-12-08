import SwiftUI
import UIKit

@main
struct CloudedMobileApp: App {
    @UIApplicationDelegateAdaptor(MobileAppDelegate.self) private var appDelegate
    @StateObject private var model = AppModel.shared
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage(AppearanceMode.storageKey) private var appearance = AppearanceMode.defaultMode

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(model)
                .environmentObject(model.dataStore)
                .environmentObject(model.syncStatus)
                .environmentObject(model.focusTimer)
                .environmentObject(model.calendar)
                .environmentObject(model.router)
                .environmentObject(model.reminders)
                .environmentObject(model.agent)
                .tint(CloudTheme.accentBlue)
                .onChange(of: appearance, initial: true) { _, mode in mode.apply() }
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .active:
                // Windows created while the app was away start out following the phone.
                appearance.apply()
                model.sceneBecameActive()
            case .background: model.sceneMovedToBackground()
            default: break
            }
        }
        // iOS wakes the app now and then to sync, so widget edits reach the Mac without opening Clouded.
        .backgroundTask(.appRefresh(AppModel.refreshTaskID)) {
            await AppModel.shared.scheduleBackgroundRefresh()
            await AppModel.shared.backgroundSync()
        }
    }
}

final class MobileAppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        // Create the model before anything else, so its notification handler is in place
        // when a reminder button launches the app in the background.
        _ = AppModel.shared
        // Silent pushes from iCloud arrive when another device changes data.
        application.registerForRemoteNotifications()
        return true
    }

    /// A silent push means the Mac changed something: sync both ways while the app is awake.
    func application(
        _ application: UIApplication,
        didReceiveRemoteNotification userInfo: [AnyHashable: Any],
        fetchCompletionHandler completionHandler: @escaping (UIBackgroundFetchResult) -> Void
    ) {
        Task { @MainActor in
            await AppModel.shared.backgroundSync()
            completionHandler(.newData)
        }
    }
}
