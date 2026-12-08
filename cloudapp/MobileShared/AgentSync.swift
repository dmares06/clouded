import CryptoKit
import Foundation

/// What the phone remembers between syncs with the agent server.
struct AgentSyncState: Codable, Equatable {
    /// How far into the agents' changes the phone has read.
    var cursor = 0
    /// Record name → fingerprint of the version the server has.
    var uploaded: [String: String] = [:]
    /// Event requests already added to the calendar that the server hasn't been told about yet.
    var handledEventRequests: [String] = []
}

/// One item going to or coming from the agent server. A `nil` payload is a deletion.
struct AgentChange: Equatable {
    let ref: SyncRecordRef
    let payload: Data?
}

/// A calendar event an agent asked for.
struct AgentEventRequest: Codable, Equatable, Identifiable {
    let id: String
    let title: String
    let start: Date
    let end: Date
    let isAllDay: Bool
    let location: String?
}

/// A calendar event as agents see it.
struct AgentEvent: Codable, Equatable {
    let id: String
    let title: String
    let start: Date
    let end: Date
    let location: String?

    init(_ event: UpcomingEvent) {
        id = event.id
        title = event.title
        start = event.start
        end = event.end
        location = event.location
    }
}

/// An agent the person signed in.
struct ConnectedAgent: Codable, Equatable, Identifiable {
    let id: String
    let name: String
    let connectedAt: Date
}

/// Everything besides the items that one sync sends.
struct AgentSyncExtras {
    var timeZone: String
    var allowsChanges: Bool
    var events: [AgentEvent]
    var calendarAvailable: Bool
    var stats: [MonthlyStats]
    /// Ids of signed-in agents the person removed since the last sync.
    var revokedAgents: [String] = []
}

struct AgentSyncResponse: Equatable {
    let cursor: Int
    let changes: [AgentChange]
    let eventRequests: [AgentEventRequest]
    /// The agents that are signed in.
    let agents: [ConnectedAgent]
    /// Whether a link for agents that can't sign in exists on the server.
    let hasLink: Bool

    init(
        cursor: Int,
        changes: [AgentChange],
        eventRequests: [AgentEventRequest],
        agents: [ConnectedAgent] = [],
        hasLink: Bool = false
    ) {
        self.cursor = cursor
        self.changes = changes
        self.eventRequests = eventRequests
        self.agents = agents
        self.hasLink = hasLink
    }
}

enum AgentSyncError: Error {
    case malformedResponse
}

/// Works out what to send to the agent server and applies what comes back.
/// The server keeps a copy of the person's items for their agents; this keeps the two in step.
enum AgentSync {
    /// The collections agents can read and change. Stats go up as a summary instead.
    static let kinds: [SyncRecordKind] = [.todo, .goal, .note, .project, .brainDump, .category]

    private static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        // Sorted keys make the same item always encode to the same bytes, so fingerprints are stable.
        encoder.outputFormatting = [.sortedKeys]
        return encoder
    }()

    private static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }()

    // MARK: - Names

    /// The name an item is stored under on the server, the same one iCloud uses.
    static func name(for ref: SyncRecordRef) -> String {
        "\(ref.kind.rawValue)_\(ref.id)"
    }

    static func ref(named name: String) -> SyncRecordRef? {
        guard let separator = name.firstIndex(of: "_"),
              let kind = SyncRecordKind(rawValue: String(name[..<separator])),
              kinds.contains(kind) else {
            return nil
        }
        return SyncRecordRef(kind: kind, id: String(name[name.index(after: separator)...]))
    }

    static func fingerprint(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    // MARK: - Outgoing

    /// Every item agents can see, as JSON, keyed by record name.
    static func snapshot(of store: DataStore) -> [String: Data] {
        var result: [String: Data] = [:]
        add(store.todos, kind: .todo, to: &result)
        add(store.goals, kind: .goal, to: &result)
        add(store.notes, kind: .note, to: &result)
        add(store.projects, kind: .project, to: &result)
        add(store.brainDumps, kind: .brainDump, to: &result)
        add(store.categories, kind: .category, to: &result)
        return result
    }

    private static func add<T: SyncIdentifiable & Encodable>(_ items: [T], kind: SyncRecordKind, to result: inout [String: Data]) {
        for item in items {
            guard let data = try? encoder.encode(item) else { continue }
            result[name(for: SyncRecordRef(kind: kind, id: item.syncID))] = data
        }
    }

    /// Items that are new or edited since the last sync, and deletions of items the server still has.
    static func outgoing(snapshot: [String: Data], state: AgentSyncState) -> [AgentChange] {
        var changes: [AgentChange] = []
        for (name, data) in snapshot where state.uploaded[name] != fingerprint(data) {
            guard let ref = Self.ref(named: name) else { continue }
            changes.append(AgentChange(ref: ref, payload: data))
        }
        for name in state.uploaded.keys where snapshot[name] == nil {
            guard let ref = Self.ref(named: name) else { continue }
            changes.append(AgentChange(ref: ref, payload: nil))
        }
        return changes.sorted { Self.name(for: $0.ref) < Self.name(for: $1.ref) }
    }

    /// This month's and earlier months' stats, summed across the person's devices.
    static func combinedStats(of store: DataStore) -> [MonthlyStats] {
        let months = Set(store.allStats.map(\.monthKey)).union(store.peerStats.values.flatMap { $0.map(\.monthKey) })
        return months.sorted().map { store.combinedStats(for: $0) }
    }

    static func requestBody(state: AgentSyncState, changes: [AgentChange], extras: AgentSyncExtras) throws -> Data {
        var entries: [[String: Any]] = []
        for change in changes {
            var entry: [String: Any] = ["kind": change.ref.kind.rawValue, "id": change.ref.id]
            if let payload = change.payload {
                entry["payload"] = try JSONSerialization.jsonObject(with: payload)
            } else {
                entry["payload"] = NSNull()
            }
            entries.append(entry)
        }
        let body: [String: Any] = [
            "cursor": state.cursor,
            "changes": entries,
            "timeZone": extras.timeZone,
            "allowsChanges": extras.allowsChanges,
            "events": try jsonObject(extras.events),
            "calendarAvailable": extras.calendarAvailable,
            "stats": try jsonObject(extras.stats),
            "handledEventRequests": state.handledEventRequests,
            "revokedAgents": extras.revokedAgents,
        ]
        return try JSONSerialization.data(withJSONObject: body)
    }

    private static func jsonObject<T: Encodable>(_ value: T) throws -> Any {
        try JSONSerialization.jsonObject(with: encoder.encode(value))
    }

    // MARK: - Incoming

    static func parseResponse(_ data: Data) throws -> AgentSyncResponse {
        guard let body = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let cursor = body["cursor"] as? Int,
              let rawChanges = body["changes"] as? [[String: Any]] else {
            throw AgentSyncError.malformedResponse
        }

        var changes: [AgentChange] = []
        for raw in rawChanges {
            guard let kindName = raw["kind"] as? String,
                  let kind = SyncRecordKind(rawValue: kindName),
                  kinds.contains(kind),
                  let id = raw["id"] as? String else {
                continue
            }
            let ref = SyncRecordRef(kind: kind, id: id)
            if let payload = raw["payload"] as? [String: Any] {
                changes.append(AgentChange(ref: ref, payload: try JSONSerialization.data(withJSONObject: payload)))
            } else {
                changes.append(AgentChange(ref: ref, payload: nil))
            }
        }

        var eventRequests: [AgentEventRequest] = []
        if let rawRequests = body["eventRequests"] as? [Any] {
            let requestData = try JSONSerialization.data(withJSONObject: rawRequests)
            eventRequests = try decoder.decode([AgentEventRequest].self, from: requestData)
        }
        var agents: [ConnectedAgent] = []
        if let rawAgents = body["agents"] as? [Any] {
            agents = try decoder.decode([ConnectedAgent].self, from: JSONSerialization.data(withJSONObject: rawAgents))
        }
        return AgentSyncResponse(
            cursor: cursor,
            changes: changes,
            eventRequests: eventRequests,
            agents: agents,
            hasLink: body["hasLink"] as? Bool ?? false
        )
    }

    /// Puts the agents' changes into the store and returns what to remember for the next sync.
    /// The changes are reported like the person's own edits, so iCloud carries them to their other devices.
    /// - Parameter snapshot: The snapshot the request was built from. Anything edited since then
    ///   differs from it and is sent next time.
    static func apply(
        _ response: AgentSyncResponse,
        to store: DataStore,
        snapshot: [String: Data],
        state: AgentSyncState
    ) -> AgentSyncState {
        var next = state
        next.cursor = response.cursor
        next.uploaded = snapshot.mapValues(fingerprint)
        guard !response.changes.isEmpty else { return next }

        var items: [RemoteItem] = []
        var deletions: [RemoteDeletion] = []
        var saved: [String] = []
        for change in response.changes {
            let recordName = Self.name(for: change.ref)
            // Forgetting the old fingerprint means the phone's version is sent again if this one can't be read.
            next.uploaded[recordName] = nil
            guard let payload = change.payload else {
                deletions.append(RemoteDeletion(ref: change.ref, deviceID: nil))
                continue
            }
            if let item = store.decodeRemoteItem(kind: change.ref.kind, payload: payload, deviceID: nil) {
                items.append(item)
                saved.append(recordName)
            }
        }
        store.applyRemote(items: items, deletions: deletions, localDeviceID: "", reportChanges: true)

        let current = Self.snapshot(of: store)
        for recordName in saved {
            if let data = current[recordName] {
                next.uploaded[recordName] = fingerprint(data)
            }
        }
        return next
    }

    // MARK: - Calendar

    /// The draft to save for an event an agent asked for.
    static func draft(for request: AgentEventRequest) -> EventDraft {
        let draft = EventDraft()
            .with(title: request.title)
            .with(location: request.location ?? "")
            .starting(at: request.start)
        return request.isAllDay ? draft.with(isAllDay: true) : draft.with(end: request.end)
    }
}
