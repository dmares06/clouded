import SwiftUI

/// A circular progress ring in the Clouded blue gradient.
struct ProgressRing: View {
    let fraction: Double
    var lineWidth: CGFloat = 10
    var tint: AnyShapeStyle = AnyShapeStyle(CloudTheme.gradient)

    var body: some View {
        ZStack {
            Circle()
                .stroke(CloudTheme.borderBlue.opacity(0.6), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: min(max(fraction, 0), 1))
                .stroke(tint, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(CloudTheme.springAnimation, value: fraction)
        }
    }
}

/// A ring with a value in the middle and a caption underneath.
struct RingStat: View {
    let title: String
    let value: String
    let detail: String
    let fraction: Double

    var body: some View {
        VStack(spacing: 8) {
            ZStack {
                ProgressRing(fraction: fraction, lineWidth: 9)
                Text(value)
                    .font(.system(size: 18, weight: .bold, design: .rounded))
                    .foregroundStyle(CloudTheme.textPrimary)
                    .minimumScaleFactor(0.6)
                    .padding(10)
            }
            .frame(width: 78, height: 78)
            VStack(spacing: 2) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(CloudTheme.textPrimary)
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(CloudTheme.textSecondary)
            }
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}

/// A small labelled number tile.
struct StatTile: View {
    let title: String
    let value: String
    let systemImage: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Image(systemName: systemImage)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(CloudTheme.gradient)
            Text(value)
                .font(.title2.weight(.bold))
                .fontDesign(.rounded)
                .foregroundStyle(CloudTheme.textPrimary)
            Text(title)
                .font(.caption)
                .foregroundStyle(CloudTheme.textSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(CloudTheme.surfaceBlue, in: RoundedRectangle(cornerRadius: CloudTheme.smallCorner))
        .accessibilityElement(children: .combine)
    }
}

/// A horizontal progress bar with a label and "done/total" count.
struct ProgressBarRow: View {
    let title: String
    let completed: Int
    let total: Int

    private var fraction: Double { total == 0 ? 0 : Double(completed) / Double(total) }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(CloudTheme.textPrimary)
                    .lineLimit(1)
                Spacer()
                Text("\(completed)/\(total)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(CloudTheme.textSecondary)
            }
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule().fill(CloudTheme.borderBlue.opacity(0.6))
                    Capsule()
                        .fill(CloudTheme.gradient)
                        .frame(width: proxy.size.width * fraction)
                }
            }
            .frame(height: 8)
        }
        .accessibilityElement(children: .combine)
    }
}

/// A round checkbox button.
struct CheckCircle: View {
    let isOn: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: isOn ? "checkmark.circle.fill" : "circle")
                .font(.title3)
                .foregroundStyle(isOn ? AnyShapeStyle(CloudTheme.checkGreen) : AnyShapeStyle(CloudTheme.borderBlue))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.success, trigger: isOn) { _, new in new }
        .accessibilityLabel(isOn ? "Mark as not done" : "Mark as done")
    }
}

/// A text field with a plus icon that calls `onSubmit` with the trimmed text and clears itself.
struct QuickAddField: View {
    let placeholder: String
    let onSubmit: (String) -> Void
    @State private var text = ""
    @FocusState private var isFocused: Bool

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "plus.circle.fill")
                .font(.title3)
                .foregroundStyle(CloudTheme.gradient)
            TextField(placeholder, text: $text)
                .focused($isFocused)
                .submitLabel(.done)
                .onSubmit(submit)
            if !text.isEmpty {
                Button("Add", action: submit)
                    .font(.subheadline.weight(.semibold))
            }
        }
        .padding(12)
        .background(CloudTheme.cloudWhite, in: RoundedRectangle(cornerRadius: CloudTheme.smallCorner))
        .overlay(RoundedRectangle(cornerRadius: CloudTheme.smallCorner).stroke(CloudTheme.borderBlue, lineWidth: 1))
    }

    private func submit() {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        onSubmit(trimmed)
        text = ""
    }
}

/// A titled white card.
struct Card<Content: View>: View {
    let title: String?
    let systemImage: String?
    @ViewBuilder let content: Content

    init(_ title: String? = nil, systemImage: String? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.systemImage = systemImage
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let title {
                Label {
                    Text(title).font(.headline)
                } icon: {
                    if let systemImage {
                        Image(systemName: systemImage).foregroundStyle(CloudTheme.gradient)
                    }
                }
                .foregroundStyle(CloudTheme.textPrimary)
            }
            content
        }
        .padding(CloudTheme.padding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(CloudTheme.cloudWhite, in: RoundedRectangle(cornerRadius: CloudTheme.cornerRadius))
        .shadow(color: CloudTheme.cardShadow, radius: 8, x: 0, y: 3)
    }
}

/// Toolbar menu on every tab: iCloud sync state with a "Sync Now" action, connecting an AI agent,
/// and the app's Light / Dark / System appearance.
struct SyncMenu: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var syncStatus: SyncStatusModel
    @EnvironmentObject private var agent: AgentLink
    @State private var showingAgents = false

    var body: some View {
        Menu {
            Text(syncStatus.summary)
            Button("Sync Now", systemImage: "arrow.triangle.2.circlepath") { model.syncNow() }
            Divider()
            Button(agent.isConnected ? "AI Agents: Connected" : "Connect an AI Agent", systemImage: "sparkles") {
                showingAgents = true
            }
            Divider()
            AppearancePicker()
        } label: {
            Image(systemName: iconName)
                .symbolEffect(.pulse, isActive: syncStatus.status == .syncing)
        }
        .sheet(isPresented: $showingAgents) {
            AgentLinkView().environmentObject(agent)
        }
        .accessibilityLabel("iCloud sync and appearance: \(syncStatus.summary)")
    }

    private var iconName: String {
        switch syncStatus.status {
        case .noAccount, .error: return "exclamationmark.icloud"
        default: return "checkmark.icloud"
        }
    }
}

extension View {
    /// The sky gradient used behind every screen.
    func cloudBackground() -> some View {
        background(CloudTheme.subtleGradient.ignoresSafeArea())
    }
}

extension Date {
    /// "Today", "Tomorrow", "Yesterday" or a short date.
    var shortDueLabel: String {
        DueLabel.day(self)
    }
}
