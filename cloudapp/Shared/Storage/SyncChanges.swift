import Foundation

/// Each synced collection in `DataStore`. The raw value doubles as the CloudKit record type.
enum SyncRecordKind: String, CaseIterable, Codable {
    case todo = "Todo"
    case note = "Note"
    case project = "Project"
    case brainDump = "BrainDump"
    case category = "Category"
    case goal = "Goal"
    case stats = "Stats"
}

/// Points at one item in `DataStore`: a UUID string, or a month key such as "2026-12" for stats.
struct SyncRecordRef: Hashable, Codable {
    let kind: SyncRecordKind
    let id: String
}

/// What changed in one `DataStore` mutation.
struct DataStoreChangeSet {
    var saved: Set<SyncRecordRef> = []
    var deleted: Set<SyncRecordRef> = []

    var isEmpty: Bool { saved.isEmpty && deleted.isEmpty }
}

protocol DataStoreChangeObserver: AnyObject {
    func dataStore(_ store: DataStore, didChange changes: DataStoreChangeSet)
}

/// Anything `DataStore` can diff and sync.
protocol SyncIdentifiable: Equatable {
    var syncID: String { get }
}

extension TodoItem: SyncIdentifiable { var syncID: String { id.uuidString } }
extension NoteItem: SyncIdentifiable { var syncID: String { id.uuidString } }
extension Project: SyncIdentifiable { var syncID: String { id.uuidString } }
extension BrainDump: SyncIdentifiable { var syncID: String { id.uuidString } }
extension TaskCategory: SyncIdentifiable { var syncID: String { id.uuidString } }
extension GoalItem: SyncIdentifiable { var syncID: String { id.uuidString } }
extension MonthlyStats: SyncIdentifiable { var syncID: String { monthKey } }

enum SyncDiff {
    /// Items added or edited in `new`, and items present in `old` but missing from `new`.
    static func changes<T: SyncIdentifiable>(_ kind: SyncRecordKind, old: [T], new: [T]) -> DataStoreChangeSet {
        let oldByID = Dictionary(old.map { ($0.syncID, $0) }, uniquingKeysWith: { first, _ in first })
        let newIDs = Set(new.map(\.syncID))

        let saved = new
            .filter { oldByID[$0.syncID] != $0 }
            .map { SyncRecordRef(kind: kind, id: $0.syncID) }
        let deleted = oldByID.keys
            .filter { !newIDs.contains($0) }
            .map { SyncRecordRef(kind: kind, id: $0) }

        return DataStoreChangeSet(saved: Set(saved), deleted: Set(deleted))
    }
}
