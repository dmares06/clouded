import Foundation

/// Identifiers shared by the Mac app, the iPhone app and the widget extension.
/// They must match the entitlements files and the capabilities in the Apple Developer account.
enum CloudedConfig {
    static let appGroupID = "group.com.kimberlymares.Cloud"
    static let cloudKitContainerID = "iCloud.com.kimberlymares.Cloud"
    static let cloudKitZoneName = "CloudedZone"
    /// The site that serves agent connections (`landing/app/api`), running on Cloudflare Workers.
    /// If this changes, keep the old address serving too: installed builds still use it.
    static let agentServerURL = "https://clouded.dylanmares06.workers.dev"
}

/// Resolves where Clouded keeps its JSON files on each platform.
enum StorageLocation {
    private static let folderName = "Cloud"
    private static let deviceIDKey = "clouded_device_id"

    /// macOS keeps the original `~/Library/Application Support/Cloud` folder so existing data is untouched.
    /// iOS uses the App Group container so the widget extension can read the same files.
    static func dataDirectory(fileManager: FileManager = .default) -> URL {
        let base: URL
        #if os(macOS)
        base = applicationSupport(fileManager)
        #else
        base = fileManager.containerURL(forSecurityApplicationGroupIdentifier: CloudedConfig.appGroupID)
            ?? applicationSupport(fileManager)
        #endif

        let directory = base.appendingPathComponent(folderName, isDirectory: true)
        if !fileManager.fileExists(atPath: directory.path) {
            try? fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        }
        return directory
    }

    /// Defaults shared between the iPhone app and its widgets. Plain `.standard` on macOS.
    static var sharedDefaults: UserDefaults {
        #if os(macOS)
        return .standard
        #else
        return UserDefaults(suiteName: CloudedConfig.appGroupID) ?? .standard
        #endif
    }

    /// A stable per-install identifier, used to keep each device's monthly stats in their own sync record.
    static var deviceID: String {
        let defaults = sharedDefaults
        if let existing = defaults.string(forKey: deviceIDKey) {
            return existing
        }
        let created = UUID().uuidString
        defaults.set(created, forKey: deviceIDKey)
        return created
    }

    private static func applicationSupport(_ fileManager: FileManager) -> URL {
        fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    }
}
