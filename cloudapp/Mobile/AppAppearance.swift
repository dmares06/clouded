import SwiftUI
import UIKit

extension AppearanceMode {
    /// Applies the choice to every window of the app. Setting the window's style, rather than
    /// only SwiftUI's color scheme, also reaches sheets, alerts and menus, and going back to
    /// System takes effect right away instead of after a relaunch.
    @MainActor
    func apply() {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
            .forEach { $0.overrideUserInterfaceStyle = interfaceStyle }
    }
}

/// The Light / Dark / System choice, shown as a submenu.
struct AppearancePicker: View {
    @AppStorage(AppearanceMode.storageKey) private var mode = AppearanceMode.defaultMode

    var body: some View {
        Picker(selection: $mode) {
            ForEach(AppearanceMode.allCases) { option in
                Label(option.label, systemImage: option.systemImage).tag(option)
            }
        } label: {
            Label("Appearance", systemImage: "circle.lefthalf.filled")
        }
        .pickerStyle(.menu)
    }
}
