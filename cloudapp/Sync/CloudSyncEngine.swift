import CloudKit
import Foundation
import os.log

private let logger = Logger(subsystem: "com.clouded.app", category: "CloudSync")

/// Syncs `DataStore` with the user's private iCloud database using `CKSyncEngine`.
///
/// Each todo, note, project, brain dump, category and goal is one record whose encrypted `payload`
/// field holds the item's JSON. Monthly stats are stored per device (`Stats_<device>_<month>`) and summed
/// for display, so counters on two devices never conflict. When the same record changes on two devices,
/// the edit with the later `modifiedAt` wins.
final class CloudSyncEngine: CKSyncEngineDelegate, DataStoreChangeObserver, @unchecked Sendable {
    private enum Field {
        static let payload = "payload"
        static let modifiedAt = "modifiedAt"
        static let deviceID = "deviceID"
    }

    let status: SyncStatusModel

    private let dataStore: DataStore
    private let metadata: SyncMetadataStore
    private let pendingLog: PendingChangeLog
    private let container: CKContainer
    private let zoneID = CKRecordZone.ID(zoneName: CloudedConfig.cloudKitZoneName)
    private let deviceID = StorageLocation.deviceID
    private var engine: CKSyncEngine?

    /// Called on the main actor after each completed fetch. The iPhone app uses it to seed default categories.
    var onFetchCompleted: (@MainActor () -> Void)?

    @MainActor
    init(dataStore: DataStore, status: SyncStatusModel) {
        self.dataStore = dataStore
        self.status = status
        self.metadata = SyncMetadataStore(directory: dataStore.directory)
        self.pendingLog = PendingChangeLog(directory: dataStore.directory)
        self.container = CKContainer(identifier: CloudedConfig.cloudKitContainerID)
    }

    /// Creates the engine and starts listening for local changes. Call once, on the main actor.
    @MainActor
    func start() {
        guard engine == nil else { return }

        let savedState = metadata.engineState
        var configuration = CKSyncEngine.Configuration(
            database: container.privateCloudDatabase,
            stateSerialization: savedState,
            delegate: self
        )
        configuration.automaticallySync = true
        let engine = CKSyncEngine(configuration)
        self.engine = engine

        dataStore.changeObserver = self

        if savedState == nil {
            logger.info("First sync on this device: uploading all local data")
            enqueueFullUpload()
        }
        uploadPendingWidgetChanges()
    }

    /// Pulls the latest changes now, e.g. when the app comes to the foreground.
    func fetchChanges() async {
        guard let engine else { return }
        do {
            try await engine.fetchChanges()
        } catch {
            logger.error("Fetch failed: \(error.localizedDescription)")
            await status.set(.error(error.localizedDescription))
        }
    }

    /// Pushes pending changes now instead of waiting for the engine's automatic schedule.
    func sendChanges() async {
        guard let engine else { return }
        do {
            try await engine.sendChanges()
        } catch {
            logger.error("Send failed: \(error.localizedDescription)")
            await status.set(.error(error.localizedDescription))
        }
    }

    /// Queues edits that widgets logged while the app wasn't running.
    func uploadPendingWidgetChanges() {
        let pending = pendingLog.drain()
        guard !pending.isEmpty else { return }
        enqueue(pending)
    }

    // MARK: - DataStoreChangeObserver

    func dataStore(_ store: DataStore, didChange changes: DataStoreChangeSet) {
        enqueue(changes)
    }

    // MARK: - CKSyncEngineDelegate

    func handleEvent(_ event: CKSyncEngine.Event, syncEngine: CKSyncEngine) async {
        switch event {
        case .stateUpdate(let update):
            metadata.setEngineState(update.stateSerialization)
        case .accountChange(let change):
            await handleAccountChange(change)
        case .fetchedDatabaseChanges(let changes):
            handleDatabaseChanges(changes)
        case .fetchedRecordZoneChanges(let changes):
            await applyFetchedChanges(changes, syncEngine: syncEngine)
        case .sentRecordZoneChanges(let sent):
            await handleSentChanges(sent, syncEngine: syncEngine)
        case .willFetchChanges, .willSendChanges:
            await status.set(.syncing)
        case .didFetchChanges:
            await status.set(.upToDate(Date()))
            if let onFetchCompleted {
                await onFetchCompleted()
            }
        case .didSendChanges:
            await status.set(.upToDate(Date()))
        case .sentDatabaseChanges, .willFetchRecordZoneChanges, .didFetchRecordZoneChanges:
            break
        @unknown default:
            logger.info("Unhandled sync event: \(String(describing: event))")
        }
    }

    func nextRecordZoneChangeBatch(
        _ context: CKSyncEngine.SendChangesContext,
        syncEngine: CKSyncEngine
    ) async -> CKSyncEngine.RecordZoneChangeBatch? {
        let changes = syncEngine.state.pendingRecordZoneChanges.filter { context.options.scope.contains($0) }
        guard !changes.isEmpty else { return nil }

        return await CKSyncEngine.RecordZoneChangeBatch(pendingChanges: changes) { recordID in
            if let record = await self.makeRecord(for: recordID) {
                return record
            }
            // The item was deleted locally after the save was queued; drop the stale save.
            syncEngine.state.remove(pendingRecordZoneChanges: [.saveRecord(recordID)])
            return nil
        }
    }

    // MARK: - Outgoing

    private func enqueue(_ changes: DataStoreChangeSet) {
        guard let engine else { return }
        let saves = changes.saved.map(recordID(for:))
        let deletes = changes.deleted.map(recordID(for:))
        metadata.markLocallyModified(saves.map(\.recordName), at: Date())
        engine.state.add(pendingRecordZoneChanges: saves.map { .saveRecord($0) } + deletes.map { .deleteRecord($0) })
    }

    @MainActor
    private func enqueueFullUpload() {
        engine?.state.add(pendingDatabaseChanges: [.saveZone(CKRecordZone(zoneID: zoneID))])
        enqueue(DataStoreChangeSet(saved: Set(dataStore.allRecordRefs)))
    }

    private func makeRecord(for recordID: CKRecord.ID) async -> CKRecord? {
        guard let (ref, _) = parse(recordID.recordName) else { return nil }
        let payload = await MainActor.run { dataStore.payload(for: ref) }
        guard let payload else { return nil }

        let record = metadata.cachedRecord(named: recordID.recordName)
            ?? CKRecord(recordType: ref.kind.rawValue, recordID: recordID)
        record.encryptedValues[Field.payload] = payload
        record[Field.modifiedAt] = metadata.localModifiedAt(named: recordID.recordName) ?? Date()
        if ref.kind == .stats {
            record[Field.deviceID] = deviceID
        }
        return record
    }

    // MARK: - Incoming

    private func applyFetchedChanges(_ changes: CKSyncEngine.Event.FetchedRecordZoneChanges, syncEngine: CKSyncEngine) async {
        let pendingSaves = Set(syncEngine.state.pendingRecordZoneChanges.compactMap { change -> String? in
            if case .saveRecord(let id) = change { return id.recordName }
            return nil
        })

        var fetched: [(record: CKRecord, ref: SyncRecordRef, deviceID: String?)] = []
        for modification in changes.modifications {
            let record = modification.record
            guard let (ref, deviceID) = parse(record.recordID.recordName) else { continue }
            metadata.storeSystemFields(of: record)

            let name = record.recordID.recordName
            if pendingSaves.contains(name), isLocalNewer(than: record) {
                continue // Our queued edit is newer and will overwrite the server copy.
            }
            metadata.clearLocallyModified(named: name)
            fetched.append((record, ref, deviceID))
        }

        let deletions: [RemoteDeletion] = changes.deletions.compactMap { deletion in
            metadata.removeSystemFields(named: deletion.recordID.recordName)
            guard let (ref, deviceID) = parse(deletion.recordID.recordName) else { return nil }
            return RemoteDeletion(ref: ref, deviceID: deviceID)
        }

        guard !fetched.isEmpty || !deletions.isEmpty else { return }
        let fetchedRecords = fetched
        await MainActor.run {
            let items = fetchedRecords.compactMap { entry -> RemoteItem? in
                guard let payload = entry.record.encryptedValues[Field.payload] as? Data else { return nil }
                return dataStore.decodeRemoteItem(kind: entry.ref.kind, payload: payload, deviceID: entry.deviceID)
            }
            dataStore.applyRemote(items: items, deletions: deletions, localDeviceID: deviceID)
        }
    }

    private func handleSentChanges(_ sent: CKSyncEngine.Event.SentRecordZoneChanges, syncEngine: CKSyncEngine) async {
        for record in sent.savedRecords {
            metadata.storeSystemFields(of: record)
            metadata.clearLocallyModified(named: record.recordID.recordName)
        }
        for recordID in sent.deletedRecordIDs {
            metadata.removeSystemFields(named: recordID.recordName)
        }

        var retrySaves: [CKSyncEngine.PendingRecordZoneChange] = []
        var zoneSaves: [CKSyncEngine.PendingDatabaseChange] = []
        var serverWins: [CKRecord] = []

        for failure in sent.failedRecordSaves {
            let recordID = failure.record.recordID
            switch failure.error.code {
            case .serverRecordChanged:
                guard let serverRecord = failure.error.serverRecord else { continue }
                metadata.storeSystemFields(of: serverRecord)
                if isLocalNewer(than: serverRecord) {
                    retrySaves.append(.saveRecord(recordID))
                } else {
                    metadata.clearLocallyModified(named: recordID.recordName)
                    serverWins.append(serverRecord)
                }
            case .zoneNotFound:
                zoneSaves.append(.saveZone(CKRecordZone(zoneID: recordID.zoneID)))
                metadata.removeSystemFields(named: recordID.recordName)
                retrySaves.append(.saveRecord(recordID))
            case .unknownItem:
                metadata.removeSystemFields(named: recordID.recordName)
                retrySaves.append(.saveRecord(recordID))
            case .networkFailure, .networkUnavailable, .zoneBusy, .serviceUnavailable,
                 .notAuthenticated, .operationCancelled, .requestRateLimited:
                break // CKSyncEngine retries these on its own.
            default:
                logger.error("Save of \(recordID.recordName) failed: \(failure.error.localizedDescription)")
                await status.set(.error(failure.error.localizedDescription))
            }
        }

        for (recordID, error) in sent.failedRecordDeletes {
            logger.error("Delete of \(recordID.recordName) failed: \(error.localizedDescription)")
        }

        syncEngine.state.add(pendingDatabaseChanges: zoneSaves)
        syncEngine.state.add(pendingRecordZoneChanges: retrySaves)

        if !serverWins.isEmpty {
            let winners = serverWins
            await MainActor.run {
                let items = winners.compactMap { record -> RemoteItem? in
                    guard let (ref, recordDevice) = parse(record.recordID.recordName),
                          let payload = record.encryptedValues[Field.payload] as? Data else { return nil }
                    return dataStore.decodeRemoteItem(kind: ref.kind, payload: payload, deviceID: recordDevice)
                }
                dataStore.applyRemote(items: items, deletions: [], localDeviceID: deviceID)
            }
        }
    }

    private func handleDatabaseChanges(_ changes: CKSyncEngine.Event.FetchedDatabaseChanges) {
        guard changes.deletions.contains(where: { $0.zoneID == zoneID }) else { return }
        // The zone was removed (e.g. the user cleared iCloud data). Keep local data and upload it again.
        logger.info("Sync zone was deleted on the server; re-uploading local data")
        metadata.reset()
        Task { @MainActor in enqueueFullUpload() }
    }

    private func handleAccountChange(_ change: CKSyncEngine.Event.AccountChange) async {
        switch change.changeType {
        case .signIn:
            await MainActor.run { enqueueFullUpload() }
        case .switchAccounts:
            metadata.reset()
            await MainActor.run { enqueueFullUpload() }
        case .signOut:
            // Local data stays on the device; only server bookkeeping is cleared.
            metadata.reset()
            await status.set(.noAccount)
        @unknown default:
            break
        }
    }

    // MARK: - Record names

    private func recordID(for ref: SyncRecordRef) -> CKRecord.ID {
        let name = ref.kind == .stats
            ? "\(SyncRecordKind.stats.rawValue)_\(deviceID)_\(ref.id)"
            : "\(ref.kind.rawValue)_\(ref.id)"
        return CKRecord.ID(recordName: name, zoneID: zoneID)
    }

    /// Splits a record name back into the item it points at, plus the owning device for stats.
    private func parse(_ recordName: String) -> (SyncRecordRef, String?)? {
        guard let separator = recordName.firstIndex(of: "_"),
              let kind = SyncRecordKind(rawValue: String(recordName[..<separator])) else {
            return nil
        }
        let rest = String(recordName[recordName.index(after: separator)...])

        guard kind == .stats else {
            return (SyncRecordRef(kind: kind, id: rest), nil)
        }
        guard let monthSeparator = rest.lastIndex(of: "_") else { return nil }
        let device = String(rest[..<monthSeparator])
        let month = String(rest[rest.index(after: monthSeparator)...])
        return (SyncRecordRef(kind: .stats, id: month), device)
    }

    private func isLocalNewer(than serverRecord: CKRecord) -> Bool {
        let local = metadata.localModifiedAt(named: serverRecord.recordID.recordName) ?? .distantPast
        let server = serverRecord[Field.modifiedAt] as? Date ?? .distantPast
        return local > server
    }
}
