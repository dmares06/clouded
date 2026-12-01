import CloudKit
import Foundation
import os.log

private let logger = Logger(subsystem: "com.clouded.app", category: "SyncMetadata")

/// Persists what the sync engine needs between launches: `CKSyncEngine` state, each record's
/// last known server fields (its change tag), and when each record was last edited on this device.
final class SyncMetadataStore: @unchecked Sendable {
    private struct Contents: Codable {
        var engineState: CKSyncEngine.State.Serialization?
        var systemFields: [String: Data] = [:]
        var localModifiedAt: [String: Date] = [:]
    }

    private let url: URL
    private let lock = NSLock()
    private var contents: Contents

    init(directory: URL) {
        let syncDirectory = directory.appendingPathComponent("sync", isDirectory: true)
        try? FileManager.default.createDirectory(at: syncDirectory, withIntermediateDirectories: true)
        url = syncDirectory.appendingPathComponent("metadata.json")

        if let data = try? Data(contentsOf: url) {
            do {
                contents = try JSONDecoder().decode(Contents.self, from: data)
            } catch {
                logger.error("Sync metadata unreadable, starting fresh: \(error.localizedDescription)")
                contents = Contents()
            }
        } else {
            contents = Contents()
        }
    }

    var engineState: CKSyncEngine.State.Serialization? {
        lock.withLock { contents.engineState }
    }

    func setEngineState(_ state: CKSyncEngine.State.Serialization) {
        mutate { $0.engineState = state }
    }

    /// A record carrying the last known server change tag, or `nil` if the server hasn't seen it yet.
    func cachedRecord(named name: String) -> CKRecord? {
        guard let data = lock.withLock({ contents.systemFields[name] }) else { return nil }
        do {
            let unarchiver = try NSKeyedUnarchiver(forReadingFrom: data)
            unarchiver.requiresSecureCoding = true
            defer { unarchiver.finishDecoding() }
            return CKRecord(coder: unarchiver)
        } catch {
            logger.error("Could not decode system fields for \(name): \(error.localizedDescription)")
            return nil
        }
    }

    func storeSystemFields(of record: CKRecord) {
        let archiver = NSKeyedArchiver(requiringSecureCoding: true)
        record.encodeSystemFields(with: archiver)
        archiver.finishEncoding()
        let data = archiver.encodedData
        mutate { $0.systemFields[record.recordID.recordName] = data }
    }

    func removeSystemFields(named name: String) {
        mutate { $0.systemFields[name] = nil }
    }

    func localModifiedAt(named name: String) -> Date? {
        lock.withLock { contents.localModifiedAt[name] }
    }

    func markLocallyModified(_ names: [String], at date: Date) {
        guard !names.isEmpty else { return }
        mutate { contents in names.forEach { contents.localModifiedAt[$0] = date } }
    }

    func clearLocallyModified(named name: String) {
        mutate { $0.localModifiedAt[name] = nil }
    }

    /// Forgets everything about the server, e.g. after an iCloud sign-out. Local data is untouched.
    func reset() {
        mutate { $0 = Contents() }
    }

    private func mutate(_ body: (inout Contents) -> Void) {
        let snapshot: Contents = lock.withLock {
            body(&contents)
            return contents
        }
        do {
            try JSONEncoder().encode(snapshot).write(to: url, options: .atomic)
        } catch {
            logger.error("Failed to save sync metadata: \(error.localizedDescription)")
        }
    }
}
