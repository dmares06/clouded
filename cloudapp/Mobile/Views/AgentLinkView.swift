import SwiftUI
import UIKit

/// AI agents: turn agent access on, sign an agent in with a code, see and remove the agents that
/// are connected, and make a secret link for an agent that can't sign in.
struct AgentLinkView: View {
    @EnvironmentObject private var agent: AgentLink
    @Environment(\.dismiss) private var dismiss
    @State private var copied: String?
    @State private var confirmingDisconnect = false
    @State private var confirmingNewLink = false

    var body: some View {
        NavigationStack {
            Form {
                if agent.isConnected {
                    signIn
                    connectedAgents
                    link
                    permissions
                    syncStatus
                    failure
                    turnOff
                } else {
                    notConnected
                }
            }
            .navigationTitle("AI Agents")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .task(id: agent.isConnected) {
                // Picks up an agent that signed in while this screen was open.
                while agent.isConnected, !Task.isCancelled {
                    agent.clearExpiredSignInCode()
                    if agent.signInCode != nil { await agent.sync() }
                    try? await Task.sleep(for: .seconds(5))
                }
            }
        }
    }

    // MARK: Off

    @ViewBuilder private var notConnected: some View {
        Section {
            VStack(alignment: .leading, spacing: 10) {
                Label("Let your AI agent help", systemImage: "sparkles")
                    .font(.headline)
                Text("Your agent can read your goals, tasks, projects, notes, brain dumps and upcoming calendar events, then plan with you: break a goal into dated steps, add tasks, routines and events, and check on your progress.")
                    .font(.subheadline)
                    .foregroundStyle(CloudTheme.textSecondary)
            }
            .padding(.vertical, 4)
        }

        Section {
            Button {
                Task { await agent.connect() }
            } label: {
                HStack {
                    Text("Turn On Agent Access")
                    Spacer()
                    if agent.isBusy { ProgressView() }
                }
            }
            .disabled(agent.isBusy)
        } footer: {
            Text("This stores an encrypted copy of your Clouded items and upcoming events on Clouded's server so your agents can reach them. Turning it off erases that copy.")
        }

        failure
    }

    // MARK: Sign in

    @ViewBuilder private var signIn: some View {
        Section {
            copyRow(title: "Server address", value: AgentLink.serverURL, shown: AgentLink.serverURL)

            if let code = agent.signInCode {
                VStack(spacing: 6) {
                    Text(code.code)
                        .font(.system(.largeTitle, design: .monospaced).weight(.bold))
                        .kerning(2)
                        .textSelection(.enabled)
                        .accessibilityLabel("Sign-in code \(code.code.map { String($0) }.joined(separator: " "))")
                    Text("Type this on your agent's sign-in page. Works once, until \(code.expiresAt.formatted(date: .omitted, time: .shortened)).")
                        .font(.footnote)
                        .foregroundStyle(CloudTheme.textSecondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
            }

            Button {
                Task { await agent.showSignInCode() }
            } label: {
                HStack {
                    Text(agent.signInCode == nil ? "Show Sign-In Code" : "Get a New Code")
                    Spacer()
                    if agent.isBusy { ProgressView() }
                }
            }
            .disabled(agent.isBusy)
        } header: {
            Text("Connect an agent")
        } footer: {
            Text("In Claude, Codex or another agent, add a custom connector (remote MCP server) with the server address. When it asks you to sign in, type the code shown here.")
        }
    }

    @ViewBuilder private var connectedAgents: some View {
        Section("Connected agents") {
            if agent.agents.isEmpty {
                Text("No agent has signed in yet")
                    .foregroundStyle(CloudTheme.textSecondary)
            }
            ForEach(agent.agents) { connected in
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(connected.name)
                        Text("Connected \(connected.connectedAt.formatted(date: .abbreviated, time: .omitted))")
                            .font(.caption)
                            .foregroundStyle(CloudTheme.textSecondary)
                    }
                    Spacer()
                    Button("Remove", role: .destructive) {
                        Task { await agent.remove(connected) }
                    }
                    .buttonStyle(.borderless)
                }
            }
        }
    }

    // MARK: Link

    @ViewBuilder private var link: some View {
        Section {
            if let url = agent.agentURL {
                copyRow(title: "Secret link", value: url.absoluteString, shown: Self.masked(url))
                Button("Replace With a New Link") { confirmingNewLink = true }
                    .disabled(agent.isBusy)
                Button("Turn Off Link", role: .destructive) {
                    Task { await agent.removeLink() }
                }
                .disabled(agent.isBusy)
            } else {
                Button("Create a Secret Link") {
                    Task { await agent.createLink() }
                }
                .disabled(agent.isBusy)
            }
        } header: {
            Text("Agents that can't sign in")
        } footer: {
            Text("Some agents only accept a web address. A secret link works for those, but anyone who has the link can read your Clouded items, so treat it like a password and prefer signing in when your agent supports it.")
        }
        .confirmationDialog("Replace the link?", isPresented: $confirmingNewLink, titleVisibility: .visible) {
            Button("Replace Link") {
                Task { await agent.createLink() }
            }
        } message: {
            Text("The current link stops working. Any agent using it needs the new one.")
        }
    }

    // MARK: Settings

    @ViewBuilder private var permissions: some View {
        Section {
            Toggle("Let agents make changes", isOn: $agent.allowsChanges)
        } footer: {
            Text("When this is off, agents can read but can't add, edit or delete anything.")
        }
    }

    @ViewBuilder private var syncStatus: some View {
        Section {
            LabeledContent("Status", value: statusText)
            Button("Sync Now") {
                Task { await agent.sync() }
            }
            .disabled(agent.status == .syncing)
        } footer: {
            Text("Clouded trades changes with your agents whenever you open the app or change something, and now and then in the background. What an agent adds shows up the next time that happens.")
        }
    }

    @ViewBuilder private var turnOff: some View {
        Section {
            Button("Turn Off Agent Access", role: .destructive) { confirmingDisconnect = true }
                .disabled(agent.isBusy)
        }
        .confirmationDialog(
            "Turn off agent access?", isPresented: $confirmingDisconnect, titleVisibility: .visible
        ) {
            Button("Turn Off", role: .destructive) {
                Task { await agent.disconnect() }
            }
        } message: {
            Text("Every agent loses access and the copy on Clouded's server is erased. Everything stays in the app.")
        }
    }

    @ViewBuilder private var failure: some View {
        if case .failed(let message) = agent.status {
            Section {
                Label(message, systemImage: "exclamationmark.triangle")
                    .font(.footnote)
                    .foregroundStyle(CloudTheme.dangerRed)
            }
        }
    }

    // MARK: Pieces

    /// A value with a Copy button. `shown` can hide part of a secret.
    private func copyRow(title: String, value: String, shown: String) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.caption)
                    .foregroundStyle(CloudTheme.textSecondary)
                Text(shown)
                    .font(.footnote.monospaced())
                    .lineLimit(2)
            }
            Spacer()
            Button(copied == value ? "Copied" : "Copy") {
                UIPasteboard.general.string = value
                copied = value
            }
            .buttonStyle(.borderless)
        }
    }

    private var statusText: String {
        switch agent.status {
        case .idle: return "Waiting to sync"
        case .syncing: return "Syncing…"
        case .synced(let date): return "Synced \(date.formatted(.relative(presentation: .named)))"
        case .failed: return "Not synced"
        }
    }

    /// The link with most of its secret hidden, so it can be on screen without being readable over a shoulder.
    static func masked(_ url: URL) -> String {
        let secret = url.lastPathComponent
        guard secret.count > 12 else { return url.absoluteString }
        let hidden = "\(secret.prefix(8))…\(secret.suffix(4))"
        return url.deletingLastPathComponent().absoluteString + hidden
    }
}
