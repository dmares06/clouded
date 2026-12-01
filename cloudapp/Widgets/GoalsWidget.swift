import AppIntents
import SwiftUI
import WidgetKit

/// Goal completion ring, plus open goals you can tick off (medium).
struct GoalsWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetKinds.goals, provider: ProgressProvider()) { entry in
            GoalsWidgetView(snapshot: entry.snapshot)
                .containerBackground(for: .widget) { WidgetStyle.background }
                .widgetURL(AppDestination.goals.url)
        }
        .configurationDisplayName("Goals")
        .description("How many of your goals you've achieved.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular])
    }
}

struct GoalsWidgetView: View {
    let snapshot: ProgressSnapshot
    @Environment(\.widgetFamily) private var family

    var body: some View {
        switch family {
        case .accessoryCircular:
            Gauge(value: snapshot.goalFraction) {
                Image(systemName: "target")
            } currentValueLabel: {
                Text("\(snapshot.goalsCompleted)")
            }
            .gaugeStyle(.accessoryCircularCapacity)
            .widgetAccentable()
        case .systemMedium:
            HStack(spacing: 16) {
                ring
                VStack(alignment: .leading, spacing: 8) {
                    if snapshot.activeGoals.isEmpty {
                        Text("Every goal achieved 🎉")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(CloudTheme.textPrimary)
                    }
                    ForEach(snapshot.activeGoals.prefix(3)) { goal in
                        HStack(spacing: 8) {
                            Button(intent: ToggleGoalIntent(goalID: goal.id)) {
                                WidgetCheckbox()
                            }
                            .buttonStyle(.plain)
                            Text(goal.title)
                                .font(.subheadline)
                                .foregroundStyle(CloudTheme.textPrimary)
                                .lineLimit(1)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        default:
            VStack(spacing: 8) {
                ring
                Text("\(snapshot.month.goalsCompleted) this month")
                    .font(.caption2)
                    .foregroundStyle(CloudTheme.textSecondary)
            }
        }
    }

    private var ring: some View {
        ZStack {
            WidgetRing(fraction: snapshot.goalFraction, lineWidth: 10)
            VStack(spacing: 0) {
                Text("\(snapshot.goalsCompleted)/\(snapshot.goalsTotal)")
                    .font(.system(size: 20, weight: .bold, design: .rounded))
                    .foregroundStyle(CloudTheme.textPrimary)
                Text("goals").font(.caption2).foregroundStyle(CloudTheme.textSecondary)
            }
        }
        .frame(width: 92, height: 92)
    }
}

#Preview(as: .systemSmall) {
    GoalsWidget()
} timeline: {
    ProgressEntry(date: .now, snapshot: .placeholder)
}
