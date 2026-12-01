import Foundation

/// iCloud sync state for the UI.
@MainActor
final class SyncStatusModel: ObservableObject {
    enum Status: Equatable {
        case starting
        case syncing
        case upToDate(Date)
        case noAccount
        case error(String)
    }

    @Published private(set) var status: Status = .starting

    nonisolated init() {}

    func set(_ newStatus: Status) {
        status = newStatus
    }

    var summary: String {
        switch status {
        case .starting: return "Connecting to iCloud…"
        case .syncing: return "Syncing…"
        case .upToDate(let date): return "Synced \(date.formatted(.relative(presentation: .named)))"
        case .noAccount: return "Sign in to iCloud to sync"
        case .error(let message): return "Sync issue: \(message)"
        }
    }
}
