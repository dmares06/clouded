import Foundation
import os.log

private let logger = Logger(subsystem: "com.clouded.app", category: "PendingChangeLog")

/// Records changes made outside the app process (interactive widget buttons) so the app
/// can upload them to iCloud the next time it becomes active.
final class PendingChangeLog: DataStoreChangeObserver {
    private struct Entries: Codable {
        var saved: Set<SyncRecordRef> = []
        var deleted: Set<SyncRecordRef> = []
    }

    private let url: URL
    private let coordinator = NSFileCoordinator()

    init(directory: URL = StorageLocation.dataDirectory()) {
        url = directory.appendingPathComponent("pending-changes.json")
    }

    func dataStore(_ store: DataStore, didChange changes: DataStoreChangeSet) {
        update { entries in
            entries.saved.formUnion(changes.saved)
            entries.saved.subtract(changes.deleted)
            entries.deleted.formUnion(changes.deleted)
        }
    }

    /// Returns every logged change and clears the log.
    func drain() -> DataStoreChangeSet {
        var drained = DataStoreChangeSet()
        update { entries in
            drained = DataStoreChangeSet(saved: entries.saved, deleted: entries.deleted)
            entries = Entries()
        }
        return drained
    }

    private func update(_ body: (inout Entries) -> Void) {
        var coordinationError: NSError?
        coordinator.coordinate(writingItemAt: url, options: [], error: &coordinationError) { fileURL in
            var entries = (try? Data(contentsOf: fileURL)).flatMap { try? JSONDecoder().decode(Entries.self, from: $0) } ?? Entries()
            body(&entries)
            do {
                try JSONEncoder().encode(entries).write(to: fileURL, options: .atomic)
            } catch {
                logger.error("Failed to write pending changes: \(error.localizedDescription)")
            }
        }
        if let coordinationError {
            logger.error("Pending change log coordination failed: \(coordinationError.localizedDescription)")
        }
    }
}
