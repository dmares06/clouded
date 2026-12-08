import AppKit
import SwiftUI

/// The Agent Access window: turn access on, choose what agents may do, and copy what an agent needs to connect.
struct AgentAccessView: View {
    @ObservedObject var controller: AgentAccessController
    @State private var copiedLabel: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Agent Access")
                    .font(.title2.bold())
                Text("Let your personal AI agent read what you keep in Clouded and act on it: plan a goal, add tasks, schedule events. Changes it makes sync to your iPhone.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            VStack(alignment: .leading, spacing: 10) {
                Toggle("Let agents connect", isOn: $controller.isEnabled)
                Toggle("Agents can add, change and delete", isOn: $controller.allowsChanges)
                    .disabled(!controller.isEnabled)
                statusLine
            }

            if let serverURL = controller.serverURL {
                Divider()
                connectSection(serverURL: serverURL)
            }

            Text("Agents connect through this Mac, so Clouded needs to be running here. Only apps on this Mac can reach it, and only with your access token.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(20)
        .frame(width: 460)
    }

    private var statusLine: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(statusColor)
                .frame(width: 8, height: 8)
            Text(statusText)
                .font(.callout)
                .foregroundStyle(.secondary)
        }
    }

    private var statusColor: Color {
        switch controller.status {
        case .running: return .green
        case .starting: return .yellow
        case .failed: return .red
        case .off: return .gray
        }
    }

    private var statusText: String {
        switch controller.status {
        case .off:
            return "Off"
        case .starting:
            return "Starting…"
        case .failed(let message):
            return "Couldn't start: \(message)"
        case .running:
            if let lastActivity = controller.lastActivity {
                return "On. Last activity: \(lastActivity)"
            }
            return "On. Waiting for an agent."
        }
    }

    private func connectSection(serverURL: String) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Connect an agent")
                .font(.headline)

            copyRow(label: "Server address", value: serverURL, shown: serverURL)
            copyRow(label: "Access token", value: controller.token, shown: String(controller.token.prefix(8)) + "…")

            VStack(alignment: .leading, spacing: 8) {
                if let command = controller.claudeCodeCommand {
                    copyButton(title: "Copy command for Claude Code", value: command)
                }
                copyButton(title: "Copy setup for agents that run a local program", value: controller.localProgramConfig)
            }

            HStack {
                Button("Reset Token") {
                    controller.resetToken()
                }
                Text("Disconnects every agent until it has the new token.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            if let copiedLabel {
                Text("Copied \(copiedLabel)")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func copyRow(label: String, value: String, shown: String) -> some View {
        HStack {
            Text(label)
                .frame(width: 110, alignment: .leading)
            Text(shown)
                .font(.system(.callout, design: .monospaced))
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer()
            Button("Copy") {
                copy(value, label: label.lowercased())
            }
        }
    }

    private func copyButton(title: String, value: String) -> some View {
        Button(title) {
            copy(value, label: "to the clipboard")
        }
    }

    private func copy(_ value: String, label: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(value, forType: .string)
        copiedLabel = label
    }
}
