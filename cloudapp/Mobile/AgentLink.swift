import Combine
import Foundation
import os
import Security

/// The link between this iPhone and the person's AI agents.
///
/// Turning it on creates a connection on Clouded's server. From then on the app keeps an encrypted
/// copy of the person's items there, which their agents read and change, and brings the agents'
/// changes back into the app. Agents get in by signing in with a code this app shows, or, for
/// agents that can't sign in, with a secret link.
@MainActor
final class AgentLink: ObservableObject {
    enum Status: Equatable {
        case idle
        case syncing
        case synced(Date)
        case failed(String)
    }

    /// A code the person types on an agent's sign-in page.
    struct SignInCode: Equatable {
        let code: String
        let expiresAt: Date
    }

    /// `true` once agent access is turned on.
    @Published private(set) var isConnected = false
    /// The agents that are signed in, as of the last sync.
    @Published private(set) var agents: [ConnectedAgent] = []
    /// The latest sign-in code, until it runs out.
    @Published private(set) var signInCode: SignInCode?
    /// The secret link for agents that can't sign in. `nil` unless the person asked for one.
    @Published private(set) var agentURL: URL?
    @Published private(set) var status: Status = .idle
    /// `true` while something is being set up or taken down on the server.
    @Published private(set) var isBusy = false
    /// Off lets agents read but not change anything.
    @Published var allowsChanges: Bool {
        didSet {
            guard allowsChanges != oldValue else { return }
            defaults.set(allowsChanges, forKey: Keys.allowsChanges)
            Task { await sync() }
        }
    }

    /// The address the person adds to an agent that signs in.
    static let serverURL = CloudedConfig.agentServerURL + "/api/mcp"

    private struct Credentials: Codable {
        let deviceSecret: String
        var agentURL: URL?
    }

    private enum Keys {
        static let allowsChanges = "clouded_agent_allows_changes"
        static let state = "clouded_agent_sync_state"
        static let keychainService = "com.kimberlymares.Cloud.agent"
        static let keychainAccount = "connection"
    }

    private let dataStore: DataStore
    private let calendar: CalendarModel
    private let session: URLSession
    private let defaults: UserDefaults
    private let logger = Logger(subsystem: "com.kimberlymares.Cloud", category: "AgentLink")

    private var credentials: Credentials?
    private var state: AgentSyncState
    private var isSyncing = false
    private var syncAgain = false
    /// Agents the person removed that the server hasn't been told about yet.
    private var revokedAgents: [String] = []
    /// Counts link changes, so a sync that started before one doesn't undo it.
    private var linkVersion = 0

    init(dataStore: DataStore, calendar: CalendarModel, session: URLSession = .shared, defaults: UserDefaults = .standard) {
        self.dataStore = dataStore
        self.calendar = calendar
        self.session = session
        self.defaults = defaults
        allowsChanges = defaults.object(forKey: Keys.allowsChanges) as? Bool ?? true
        state = defaults.data(forKey: Keys.state).flatMap { try? JSONDecoder().decode(AgentSyncState.self, from: $0) }
            ?? AgentSyncState()
        let saved = Keychain.read(service: Keys.keychainService, account: Keys.keychainAccount)
            .flatMap { try? JSONDecoder().decode(Credentials.self, from: $0) }
        credentials = saved
        agentURL = saved?.agentURL
        isConnected = saved != nil
    }

    // MARK: - Connecting

    /// Turns agent access on: creates the connection and uploads the person's items for the first time.
    func connect() async {
        guard credentials == nil, !isBusy else { return }
        isBusy = true
        defer { isBusy = false }
        do {
            let body = try JSONSerialization.data(withJSONObject: ["timeZone": TimeZone.current.identifier])
            let data = try await send("POST", path: "/api/agent/connections", body: body, secret: nil)
            let created = try JSONDecoder().decode(CreatedConnection.self, from: data)
            let fresh = Credentials(deviceSecret: created.deviceSecret, agentURL: nil)
            guard store(fresh) else {
                // Without the secret the app could never sync or disconnect, so take the connection down again.
                _ = try? await send("DELETE", path: "/api/agent/connections", body: nil, secret: created.deviceSecret)
                status = .failed("Agent access couldn't be saved on this iPhone. Please try again.")
                return
            }
            remember(AgentSyncState())
        } catch {
            status = .failed(Self.message(for: error))
            return
        }
        await sync()
    }

    /// Turns agent access off: every agent loses access and the server's copy is erased.
    func disconnect() async {
        guard let current = credentials, !isBusy else { return }
        isBusy = true
        defer { isBusy = false }
        do {
            _ = try await send("DELETE", path: "/api/agent/connections", body: nil, secret: current.deviceSecret)
        } catch ServerError.unknownConnection {
            // Already gone on the server.
        } catch {
            // Keep it here: forgetting it now would leave agents connected with no way to cut them off.
            status = .failed("Couldn't turn agent access off. Check your connection and try again.")
            return
        }
        Keychain.delete(service: Keys.keychainService, account: Keys.keychainAccount)
        credentials = nil
        isConnected = false
        agentURL = nil
        agents = []
        signInCode = nil
        revokedAgents = []
        remember(AgentSyncState())
        status = .idle
    }

    // MARK: - Agents

    /// Gets a fresh code for the person to type on their agent's sign-in page.
    func showSignInCode() async {
        guard let current = credentials, !isBusy else { return }
        isBusy = true
        defer { isBusy = false }
        do {
            let data = try await send("POST", path: "/api/agent/pairing", body: nil, secret: current.deviceSecret)
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            let pairing = try decoder.decode(CreatedPairing.self, from: data)
            signInCode = SignInCode(code: pairing.code, expiresAt: pairing.expiresAt)
        } catch {
            status = .failed(Self.message(for: error))
        }
    }

    /// Forgets the sign-in code once it has run out.
    func clearExpiredSignInCode(now: Date = Date()) {
        if let code = signInCode, code.expiresAt <= now {
            signInCode = nil
        }
    }

    /// Cuts off one signed-in agent.
    func remove(_ agent: ConnectedAgent) async {
        agents = agents.filter { $0.id != agent.id }
        revokedAgents.append(agent.id)
        await sync()
    }

    /// Makes the secret link for an agent that can't sign in. Any earlier link stops working.
    func createLink() async {
        guard let current = credentials, !isBusy else { return }
        isBusy = true
        defer { isBusy = false }
        do {
            let data = try await send("POST", path: "/api/agent/link", body: nil, secret: current.deviceSecret)
            let link = try JSONDecoder().decode(CreatedLink.self, from: data)
            var updated = current
            updated.agentURL = link.agentUrl
            guard store(updated) else {
                // A link the app can't show again is no use; take it back down.
                _ = try? await send("DELETE", path: "/api/agent/link", body: nil, secret: current.deviceSecret)
                status = .failed("The link couldn't be saved on this iPhone. Please try again.")
                return
            }
        } catch {
            status = .failed(Self.message(for: error))
        }
    }

    /// Turns the secret link off. Signed-in agents keep working.
    func removeLink() async {
        guard let current = credentials, !isBusy else { return }
        isBusy = true
        defer { isBusy = false }
        do {
            _ = try await send("DELETE", path: "/api/agent/link", body: nil, secret: current.deviceSecret)
            var updated = current
            updated.agentURL = nil
            _ = store(updated)
        } catch {
            status = .failed("Couldn't turn the link off. Check your connection and try again.")
        }
    }

    /// Saves the credentials in the Keychain and publishes what the screen shows from them.
    private func store(_ updated: Credentials) -> Bool {
        guard let encoded = try? JSONEncoder().encode(updated),
              Keychain.save(encoded, service: Keys.keychainService, account: Keys.keychainAccount) else {
            return false
        }
        if updated.agentURL != credentials?.agentURL { linkVersion += 1 }
        credentials = updated
        isConnected = true
        agentURL = updated.agentURL
        return true
    }

    // MARK: - Syncing

    /// Sends what changed on the phone and brings in what agents changed. Does nothing while disconnected.
    func sync() async {
        guard credentials != nil else { return }
        guard !isSyncing else {
            syncAgain = true
            return
        }
        isSyncing = true
        status = .syncing
        defer { isSyncing = false }

        do {
            // A second pass tells the server about events just added to the calendar; a change made
            // on the phone while a pass was running gets one more.
            var passes = 0
            repeat {
                syncAgain = false
                let addedEvents = try await syncOnce()
                passes += 1
                if addedEvents { syncAgain = true }
            } while syncAgain && passes < 3 && credentials != nil
            status = .synced(Date())
        } catch ServerError.unknownConnection {
            status = .failed("Agent access was reset on the server. Turn it off, then on again.")
        } catch {
            logger.error("Agent sync failed: \(error.localizedDescription, privacy: .public)")
            status = .failed(Self.message(for: error))
        }
    }

    /// One round trip. Returns `true` when it added events to the calendar.
    private func syncOnce() async throws -> Bool {
        guard let current = credentials else { return false }
        calendar.refresh()
        let snapshot = AgentSync.snapshot(of: dataStore)
        let extras = AgentSyncExtras(
            timeZone: TimeZone.current.identifier,
            allowsChanges: allowsChanges,
            events: calendar.events.map { AgentEvent($0) },
            calendarAvailable: calendar.hasAccess,
            stats: AgentSync.combinedStats(of: dataStore),
            revokedAgents: revokedAgents
        )
        let sentState = state
        let sentLinkVersion = linkVersion
        let body = try AgentSync.requestBody(
            state: sentState, changes: AgentSync.outgoing(snapshot: snapshot, state: sentState), extras: extras
        )
        let data = try await send("POST", path: "/api/agent/sync", body: body, secret: current.deviceSecret)
        // Disconnected while the request was in flight: leave the store alone.
        guard credentials != nil else { return false }
        let response = try AgentSync.parseResponse(data)
        // The server has now acted on every removal that was sent.
        revokedAgents = revokedAgents.filter { !extras.revokedAgents.contains($0) }
        let signedIn = response.agents.filter { !revokedAgents.contains($0.id) }
        if signedIn.count > agents.count {
            // A new agent signed in, so the code has done its job.
            signInCode = nil
        }
        agents = signedIn
        if !response.hasLink, linkVersion == sentLinkVersion, var updated = credentials, updated.agentURL != nil {
            // The link is gone on the server, so don't keep showing one that no longer works.
            updated.agentURL = nil
            _ = store(updated)
        }

        var next = AgentSync.apply(response, to: dataStore, snapshot: snapshot, state: sentState)
        // The server has now been told about everything in `sentState.handledEventRequests`.
        next.handledEventRequests = []
        var addedEvents = false
        for request in response.eventRequests where !sentState.handledEventRequests.contains(request.id) {
            if addToCalendar(request) {
                next.handledEventRequests.append(request.id)
                addedEvents = true
            }
        }
        remember(next)
        return addedEvents
    }

    /// Returns `true` when the request is finished with: the event was saved, or never can be.
    private func addToCalendar(_ request: AgentEventRequest) -> Bool {
        do {
            try calendar.add(AgentSync.draft(for: request))
            return true
        } catch AddEventError.incomplete {
            return true
        } catch {
            // No calendar access yet, or the save failed. Try again on a later sync.
            return false
        }
    }

    private func remember(_ newState: AgentSyncState) {
        state = newState
        if let data = try? JSONEncoder().encode(newState) {
            defaults.set(data, forKey: Keys.state)
        }
    }

    // MARK: - Network

    private struct CreatedConnection: Decodable {
        let deviceSecret: String
    }

    private struct CreatedLink: Decodable {
        let agentUrl: URL
    }

    private struct CreatedPairing: Decodable {
        let code: String
        let expiresAt: Date
    }

    private enum ServerError: Error {
        case unknownConnection
        case unavailable
        case rejected(Int)
    }

    private func send(_ method: String, path: String, body: Data?, secret: String?) async throws -> Data {
        guard let url = URL(string: CloudedConfig.agentServerURL + path) else { throw ServerError.unavailable }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.httpBody = body
        request.timeoutInterval = 30
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let secret {
            request.setValue("Bearer \(secret)", forHTTPHeaderField: "Authorization")
        }
        let (data, response) = try await session.data(for: request)
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        switch code {
        case 200..<300: return data
        case 401: throw ServerError.unknownConnection
        case 500...: throw ServerError.unavailable
        default: throw ServerError.rejected(code)
        }
    }

    private static func message(for error: Error) -> String {
        switch error {
        case ServerError.unavailable: return "Clouded's agent service isn't available right now."
        case ServerError.rejected(429): return "Too many tries. Please wait a while and try again."
        case ServerError.rejected(let code): return "The agent service refused the request (\(code))."
        case is URLError: return "Couldn't reach the agent service. Check your connection."
        default: return "Something went wrong syncing with your agent."
        }
    }
}

/// A single secret kept in the iPhone's Keychain.
private enum Keychain {
    private static func query(service: String, account: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
    }

    static func read(service: String, account: String) -> Data? {
        var lookup = query(service: service, account: account)
        lookup[kSecReturnData as String] = true
        lookup[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        guard SecItemCopyMatching(lookup as CFDictionary, &result) == errSecSuccess else { return nil }
        return result as? Data
    }

    static func save(_ data: Data, service: String, account: String) -> Bool {
        delete(service: service, account: account)
        var item = query(service: service, account: account)
        item[kSecValueData as String] = data
        // Readable after the first unlock, so background sync works while the phone is locked.
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        return SecItemAdd(item as CFDictionary, nil) == errSecSuccess
    }

    static func delete(service: String, account: String) {
        SecItemDelete(query(service: service, account: account) as CFDictionary)
    }
}
