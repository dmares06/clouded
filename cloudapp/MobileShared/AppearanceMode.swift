import SwiftUI
import UIKit

/// Whether the iPhone app follows the phone's Light or Dark Mode or always uses one of them.
/// Saved in `UserDefaults` under `storageKey`, so `@AppStorage` can read and write it.
enum AppearanceMode: String, CaseIterable, Identifiable {
    case system
    case light
    case dark

    static let storageKey = "appearanceMode"
    static let defaultMode = AppearanceMode.system

    var id: String { rawValue }

    /// Reads a saved value, falling back to System for one this version doesn't know.
    init(stored: String?) {
        self = stored.flatMap(AppearanceMode.init(rawValue:)) ?? Self.defaultMode
    }

    var label: String {
        switch self {
        case .system: return "System"
        case .light: return "Light"
        case .dark: return "Dark"
        }
    }

    var systemImage: String {
        switch self {
        case .system: return "circle.lefthalf.filled"
        case .light: return "sun.max"
        case .dark: return "moon"
        }
    }

    /// The style to force on the app's windows. `.unspecified` follows the phone.
    var interfaceStyle: UIUserInterfaceStyle {
        switch self {
        case .system: return .unspecified
        case .light: return .light
        case .dark: return .dark
        }
    }

    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }
}
