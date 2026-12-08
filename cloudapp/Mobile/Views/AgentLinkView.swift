import SwiftUI
import UIKit

/// Connect an AI agent to Clouded: create the private link, copy it, choose whether the agent
/// may make changes, and turn the link off again.
struct AgentLinkView: View {
    @EnvironmentObject private var agent: AgentLink
    @Environment(\.dismiss) private var dismiss
    @State private var copied = false
    @State private var confirmingDisconnect = false

    var body: some View {
        NavigationStack {
            Form {
                if let url = agent.agentURL {
                    connected(url)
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
        }
    }

    // MARK: Not connected

    @ViewBuilder private var notConnected: some View {
        Section {
            VStack(alignment: .leading, spacing: 10) {
                Label("Let your AI agent help", systemImage: "sparkles")
                    .font(.headline)
                Text("Your agent can read your goals, tasks, projects, notes, brain dumps and upcoming calendar events, then plan with you: break a goal into steps, add tasks and events, and check on your progress.")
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
                    Text("Create Agent Link")
                    Spacer()
                    if agent.isBusy { ProgressView() }
                }
            }
            .disabled(agent.isBusy)
        } footer: {
            Text("Creating a link stores an encrypted copy of your Clouded items and upcoming events on Clouded's server so your agent can reach them. Disconnecting erases that copy.")
        }

        failure
    }

    // MARK: Connected

    @ViewBuilder private func connected(_ url: URL) -> some View {
        Section {
            Text(Self.masked(url))
                .font(.footnote.monospaced())
                .foregroundStyle(CloudTheme.textSecondary)
                .lineLimit(2)
            Button {
                UIPasteboard.general.string = url.absoluteString
                copied = true
            } label: {
                Label(copied ? "Copied" : "Copy Link", systemImage: copied ? "checkmark" : "doc.on.doc")
            }
            ShareLink(item: url) {
                Label("Share Link", systemImage: "square.and.arrow.up")
            }
        } header: {
            Text("Your agent link")
        } footer: {
            Text("Add this link to your agent as a remote MCP server (also called a custom connector). Anyone with the link can read your Clouded items, so treat it like a password.")
        }

        Section {
            Toggle("Let agents make changes", isOn: $agent.allowsChanges)
        } footer: {
            Text("When this is off, agents can read but can't add, edit or delete anything.")
        }

        Section {
            LabeledContent("Status", value: statusText)
            Button("Sync Now") {
                Task { await agent.sync() }
            }
            .disabled(agent.status == .syncing)
        } footer: {
            Text("Clouded trades changes with your agent whenever you open the app or change something, and now and then in the background. What your agent adds shows up the next time that happens.")
        }

        failure

        Section {
            Button("Disconnect Agents", role: .destructive) { confirmingDisconnect = true }
                .disabled(agent.isBusy)
        }
        .confirmationDialog(
            "Disconnect your agents?", isPresented: $confirmingDisconnect, titleVisibility: .visible
        ) {
            Button("Disconnect", role: .destructive) {
                Task { await agent.disconnect() }
            }
        } message: {
            Text("The link stops working and the copy on Clouded's server is erased. Everything stays in the app.")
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
