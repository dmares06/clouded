import Foundation

/// An item decoded from an iCloud record.
enum RemoteItem {
    case todo(TodoItem)
    case note(NoteItem)
    case project(Project)
    case brainDump(BrainDump)
    case category(TaskCategory)
    case goal(GoalItem)
    case stats(MonthlyStats, deviceID: String)
}

/// A deletion that arrived from iCloud. Stats deletions carry the device that owned them.
struct RemoteDeletion: Hashable {
    let ref: SyncRecordRef
    let deviceID: String?
}

extension DataStore {
    // MARK: - Outgoing

    /// JSON for the current version of an item, or `nil` if it no longer exists locally.
    func payload(for ref: SyncRecordRef) -> Data? {
        switch ref.kind {
        case .todo: return encodeItem(todos, id: ref.id)
        case .note: return encodeItem(notes, id: ref.id)
        case .project: return encodeItem(projects, id: ref.id)
        case .brainDump: return encodeItem(brainDumps, id: ref.id)
        case .category: return encodeItem(categories, id: ref.id)
        case .goal: return encodeItem(goals, id: ref.id)
        case .stats: return encodeItem(allStats, id: ref.id)
        }
    }

    /// Every local item, used to upload everything the first time sync starts.
    var allRecordRefs: [SyncRecordRef] {
        refs(.todo, todos) + refs(.note, notes) + refs(.project, projects) + refs(.brainDump, brainDumps)
            + refs(.category, categories) + refs(.goal, goals) + refs(.stats, allStats)
    }

    // MARK: - Incoming

    func decodeRemoteItem(kind: SyncRecordKind, payload: Data, deviceID: String?) -> RemoteItem? {
        do {
            switch kind {
            case .todo: return .todo(try decoder.decode(TodoItem.self, from: payload))
            case .note: return .note(try decoder.decode(NoteItem.self, from: payload))
            case .project: return .project(try decoder.decode(Project.self, from: payload))
            case .brainDump: return .brainDump(try decoder.decode(BrainDump.self, from: payload))
            case .category: return .category(try decoder.decode(TaskCategory.self, from: payload))
            case .goal: return .goal(try decoder.decode(GoalItem.self, from: payload))
            case .stats:
                guard let deviceID else { return nil }
                return .stats(try decoder.decode(MonthlyStats.self, from: payload), deviceID: deviceID)
            }
        } catch {
            return nil
        }
    }

    /// Merges items and deletions that came from somewhere else.
    /// - Parameter reportChanges: `false` for changes fetched from iCloud, so they aren't uploaded again.
    ///   `true` for changes an agent made, so iCloud and the other devices hear about them.
    func applyRemote(items: [RemoteItem], deletions: [RemoteDeletion], localDeviceID: String, reportChanges: Bool = false) {
        var batch = RemoteBatch()
        items.forEach { batch.add($0, localDeviceID: localDeviceID) }
        deletions.forEach { batch.delete($0, localDeviceID: localDeviceID) }

        let update = CollectionsUpdate(
            todos: batch.merge(todos, kind: .todo, upserts: batch.todos, newestFirst: true, date: \.createdAt),
            notes: batch.merge(notes, kind: .note, upserts: batch.notes, newestFirst: true, date: \.updatedAt),
            projects: batch.merge(projects, kind: .project, upserts: batch.projects, newestFirst: false, date: \.createdAt),
            brainDumps: batch.merge(brainDumps, kind: .brainDump, upserts: batch.brainDumps, newestFirst: true, date: \.createdAt),
            categories: batch.mergeCategories(categories),
            stats: batch.mergeStats(allStats),
            goals: batch.merge(goals, kind: .goal, upserts: batch.goals, newestFirst: true, date: \.createdAt),
            peerStats: batch.mergePeerStats(peerStats)
        )
        replaceCollections(update, reportChanges: reportChanges)
    }

    // MARK: - Helpers

    private func encodeItem<T: SyncIdentifiable & Encodable>(_ items: [T], id: String) -> Data? {
        guard let item = items.first(where: { $0.syncID == id }) else { return nil }
        return try? encoder.encode(item)
    }

    private func refs<T: SyncIdentifiable>(_ kind: SyncRecordKind, _ items: [T]) -> [SyncRecordRef] {
        items.map { SyncRecordRef(kind: kind, id: $0.syncID) }
    }
}

/// Groups one fetch's worth of remote changes by collection.
private struct RemoteBatch {
    var todos: [TodoItem] = []
    var notes: [NoteItem] = []
    var projects: [Project] = []
    var brainDumps: [BrainDump] = []
    var categories: [TaskCategory] = []
    var goals: [GoalItem] = []
    var ownStats: [MonthlyStats] = []
    var peerStats: [String: [MonthlyStats]] = [:]
    var deletedIDs: [SyncRecordKind: Set<String>] = [:]
    var deletedPeerStats: [String: Set<String>] = [:]

    mutating func add(_ item: RemoteItem, localDeviceID: String) {
        switch item {
        case .todo(let value): todos.append(value)
        case .note(let value): notes.append(value)
        case .project(let value): projects.append(value)
        case .brainDump(let value): brainDumps.append(value)
        case .category(let value): categories.append(value)
        case .goal(let value): goals.append(value)
        case .stats(let value, let deviceID):
            if deviceID == localDeviceID {
                ownStats.append(value)
            } else {
                peerStats[deviceID, default: []].append(value)
            }
        }
    }

    mutating func delete(_ deletion: RemoteDeletion, localDeviceID: String) {
        if deletion.ref.kind == .stats, let deviceID = deletion.deviceID, deviceID != localDeviceID {
            deletedPeerStats[deviceID, default: []].insert(deletion.ref.id)
        } else {
            deletedIDs[deletion.ref.kind, default: []].insert(deletion.ref.id)
        }
    }

    /// Returns `nil` when nothing in this collection changed.
    func merge<T: SyncIdentifiable>(
        _ current: [T],
        kind: SyncRecordKind,
        upserts: [T],
        newestFirst: Bool,
        date: KeyPath<T, Date>
    ) -> [T]? {
        let deleted = deletedIDs[kind] ?? []
        guard !upserts.isEmpty || !deleted.isEmpty else { return nil }

        let upsertsByID = Dictionary(upserts.map { ($0.syncID, $0) }, uniquingKeysWith: { _, last in last })
        let existingIDs = Set(current.map(\.syncID))

        let updated = current
            .filter { !deleted.contains($0.syncID) }
            .map { upsertsByID[$0.syncID] ?? $0 }
        let inserted = upsertsByID.values
            .filter { !existingIDs.contains($0.syncID) && !deleted.contains($0.syncID) }
            .sorted { newestFirst ? $0[keyPath: date] > $1[keyPath: date] : $0[keyPath: date] < $1[keyPath: date] }

        return newestFirst ? inserted + updated : updated + inserted
    }

    func mergeCategories(_ current: [TaskCategory]) -> [TaskCategory]? {
        let deleted = deletedIDs[.category] ?? []
        guard !categories.isEmpty || !deleted.isEmpty else { return nil }

        let upsertsByID = Dictionary(categories.map { ($0.syncID, $0) }, uniquingKeysWith: { _, last in last })
        let existingIDs = Set(current.map(\.syncID))
        let updated = current
            .filter { !deleted.contains($0.syncID) }
            .map { upsertsByID[$0.syncID] ?? $0 }
        let inserted = categories.filter { !existingIDs.contains($0.syncID) && !deleted.contains($0.syncID) }
        return updated + inserted
    }

    func mergeStats(_ current: [MonthlyStats]) -> [MonthlyStats]? {
        let deleted = deletedIDs[.stats] ?? []
        guard !ownStats.isEmpty || !deleted.isEmpty else { return nil }
        return Self.upsertMonths(current, with: ownStats, removing: deleted)
    }

    func mergePeerStats(_ current: [String: [MonthlyStats]]) -> [String: [MonthlyStats]]? {
        guard !peerStats.isEmpty || !deletedPeerStats.isEmpty else { return nil }
        let devices = Set(current.keys).union(peerStats.keys)
        let pairs = devices.map { device in
            (device, Self.upsertMonths(current[device] ?? [], with: peerStats[device] ?? [], removing: deletedPeerStats[device] ?? []))
        }
        return Dictionary(uniqueKeysWithValues: pairs).filter { !$0.value.isEmpty }
    }

    private static func upsertMonths(_ current: [MonthlyStats], with upserts: [MonthlyStats], removing deleted: Set<String>) -> [MonthlyStats] {
        let upsertsByMonth = Dictionary(upserts.map { ($0.monthKey, $0) }, uniquingKeysWith: { _, last in last })
        let existing = Set(current.map(\.monthKey))
        let updated = current
            .filter { !deleted.contains($0.monthKey) }
            .map { upsertsByMonth[$0.monthKey] ?? $0 }
        let inserted = upsertsByMonth.values.filter { !existing.contains($0.monthKey) && !deleted.contains($0.monthKey) }
        return (updated + inserted).sorted { $0.monthKey < $1.monthKey }
    }
}
