import Foundation

/// The app's top-level tabs. Widgets link to them with `clouded://<tab>` URLs.
enum AppDestination: String, CaseIterable {
    case today, tasks, goals, notes, focus

    static let urlScheme = "clouded"

    var url: URL {
        var components = URLComponents()
        components.scheme = Self.urlScheme
        components.host = rawValue
        // Scheme and host are fixed ASCII values, so this always yields a URL.
        return components.url ?? URL(fileURLWithPath: "/")
    }

    /// `clouded://capture` opens the quick-capture sheet instead of a tab.
    static let captureURL: URL = {
        var components = URLComponents()
        components.scheme = urlScheme
        components.host = captureHost
        return components.url ?? URL(fileURLWithPath: "/")
    }()

    private static let captureHost = "capture"

    static func isCapture(_ url: URL) -> Bool {
        url.scheme?.lowercased() == urlScheme && url.host?.lowercased() == captureHost
    }

    /// The destination for a `clouded://` URL, or `nil` for anything else.
    init?(url: URL) {
        guard url.scheme?.lowercased() == Self.urlScheme,
              let host = url.host?.lowercased(),
              let destination = AppDestination(rawValue: host) else {
            return nil
        }
        self = destination
    }
}
