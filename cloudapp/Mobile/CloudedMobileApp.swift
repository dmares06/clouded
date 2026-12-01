import SwiftUI
import UIKit

@main
struct CloudedMobileApp: App {
    @UIApplicationDelegateAdaptor(MobileAppDelegate.self) private var appDelegate
    @StateObject private var model = AppModel()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(model)
                .environmentObject(model.dataStore)
                .environmentObject(model.syncStatus)
                .environmentObject(model.focusTimer)
                .environmentObject(model.calendar)
                .tint(CloudTheme.accentBlue)
                // Clouded's palette is light-only (matching the Mac app); without this, Dark Mode
                // turns system text and list rows dark on top of the light cards.
                .preferredColorScheme(.light)
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .active: model.sceneBecameActive()
            case .background: model.sceneMovedToBackground()
            default: break
            }
        }
    }
}

/// Registers for the silent pushes CloudKit sends when another device changes data.
final class MobileAppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        application.registerForRemoteNotifications()
        return true
    }
}
