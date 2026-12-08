import Combine
import Foundation

/// Runs Agent Access on the Mac: the switch that lets personal agents in, the token they must
/// present, and the local server they talk to. Use it on the main thread.
final class AgentAccessController: ObservableObject {
    enum Status: Equatable {
        case off
        case starting
        case running(url: String)
        case failed(String)
    }

    private enum Key {
        static let enabled = "agent_access_enabled"
        static let allowsChanges = "agent_access_allows_changes"
        static let token = "agent_access_token"
    }

    /// The first port tried. If something else is using it, the next few are tried in turn.
    private static let firstPort: UInt16 = 41417
    private static let portAttempts = 10

    @Published var isEnabled: Bool {
        didSet {
            guard isEnabled != oldValue else { return }
            defaults.set(isEnabled, forKey: Key.enabled)
            if isEnabled {
                start()
            } else {
                stop()
            }
        }
    }

    /// `false` lets agents read but not add, change or delete anything.
    @Published var allowsChanges: Bool {
        didSet {
            defaults.set(allowsChanges, forKey: Key.allowsChanges)
            toolbox.allowsChanges = allowsChanges
        }
    }

    @Published private(set) var status: Status = .off
    @Published private(set) var token: String
    /// The last thing an agent did, e.g. "Create task · 3:42 PM".
    @Published private(set) var lastActivity: String?

    private let defaults: UserDefaults
    private let toolbox: AgentToolbox
    private let mcp: MCPServer
    private var server: AgentHTTPServer?
    private var attempt = 0

    init(dataStore: DataStore, calendar: (AgentCalendar & CalendarEventWriting)?, defaults: UserDefaults = .standard) {
        self.defaults = defaults

        let toolbox = AgentToolbox(store: dataStore)
        toolbox.calendar = calendar
        toolbox.linkedEventWriter = calendar
        self.toolbox = toolbox

        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
        mcp = MCPServer(toolbox: toolbox, appVersion: version)

        let savedToken = defaults.string(forKey: Key.token) ?? ""
        let startingToken = savedToken.isEmpty ? AgentAccessToken.generate() : savedToken
        defaults.set(startingToken, forKey: Key.token)
        token = startingToken

        let allowsChanges = defaults.object(forKey: Key.allowsChanges) as? Bool ?? true
        self.allowsChanges = allowsChanges
        toolbox.allowsChanges = allowsChanges
        isEnabled = defaults.bool(forKey: Key.enabled)

        toolbox.onToolRun = { [weak self] tool in
            let time = Date().formatted(date: .omitted, time: .shortened)
            self?.lastActivity = "\(tool.title) · \(time)"
        }
    }

    /// Starts the server if the person left Agent Access on. Call once at launch.
    func startIfEnabled() {
        if isEnabled {
            start()
        }
    }

    /// Stops listening without changing the setting. Call when the app quits.
    func shutDown() {
        stop()
    }

    /// Replaces the token. Agents that were connected must be given the new one.
    func resetToken() {
        token = AgentAccessToken.generate()
        defaults.set(token, forKey: Key.token)
        if isEnabled {
            start()
        }
    }

    // MARK: Connecting an agent

    var serverURL: String? {
        guard case .running(let url) = status else { return nil }
        return url
    }

    /// The command that adds Clouded to Claude Code.
    var claudeCodeCommand: String? {
        guard let serverURL else { return nil }
        return "claude mcp add --transport http clouded \(serverURL) --header \"Authorization: Bearer \(token)\""
    }

    /// The `mcpServers` entry for agents that start a local program, such as Claude Desktop.
    var localProgramConfig: String {
        let program = Bundle.main.executablePath ?? "/Applications/Cloud.app/Contents/MacOS/Cloud"
        let entry: JSONObject = [
            "command": .string(program),
            "args": .array([.string(AgentStdioBridge.flag)]),
        ]
        let servers: JSONObject = ["clouded": .object(entry)]
        let config: JSONObject = ["mcpServers": .object(servers)]
        return JSONValue.object(config).encodedString()
    }

    // MARK: Server

    private func start() {
        attempt = 0
        listen()
    }

    private func listen() {
        server?.stop()
        let port = Self.firstPort + UInt16(attempt)
        let router = AgentHTTPRouter(token: token, handleMessage: { [weak self] body in
            self?.mcp.handle(body)
        })
        let newServer = AgentHTTPServer(router: router)
        newServer.onStateChange = { [weak self] state in
            self?.serverChanged(state, port: port)
        }
        server = newServer
        status = .starting
        newServer.start(port: port)
    }

    private func serverChanged(_ state: AgentHTTPServer.State, port: UInt16) {
        switch state {
        case .running:
            let url = "http://127.0.0.1:\(port)\(AgentHTTPRouter.path)"
            status = .running(url: url)
            do {
                try AgentConnectionInfo(url: url, token: token).save()
            } catch {
                NSLog("Clouded: could not save the agent connection file: \(error.localizedDescription)")
            }
        case .failed(let message):
            attempt += 1
            if attempt < Self.portAttempts {
                listen()
            } else {
                server?.stop()
                server = nil
                status = .failed(message)
            }
        }
    }

    private func stop() {
        server?.stop()
        server = nil
        AgentConnectionInfo.remove()
        status = .off
    }
}
