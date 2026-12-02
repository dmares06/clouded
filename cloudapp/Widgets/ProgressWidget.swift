import SwiftUI
import WidgetKit

/// Today's progress, goals and focus at a glance. Home Screen (small, medium) and Lock Screen.
struct ProgressWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetKinds.progress, provider: ProgressProvider()) { entry in
            ProgressWidgetView(snapshot: entry.snapshot)
                .cloudWidgetBackground()
                .widgetURL(AppDestination.today.url)
        }
        .configurationDisplayName("Progress")
        .description("Tasks done today, goal progress and focus time.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

struct ProgressWidgetView: View {
    let snapshot: ProgressSnapshot
    @Environment(\.widgetFamily) private var family

    var body: some View {
        switch family {
        case .systemMedium: medium
        case .accessoryCircular: circular
        case .accessoryRectangular: rectangular
        case .accessoryInline: inline
        default: small
        }
    }

    private var small: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Today", systemImage: "cloud.fill")
                .font(.caption.weight(.bold))
                .foregroundStyle(WidgetStyle.accent)
                .widgetAccentable()
            HStack(spacing: 10) {
                ZStack {
                    WidgetRing(fraction: snapshot.todayFraction, lineWidth: 9)
                    Text("\(snapshot.completedToday)")
                        .font(.system(size: 22, weight: .bold, design: .rounded))
                        .foregroundStyle(CloudTheme.textPrimary)
                }
                .frame(width: 62, height: 62)
                VStack(alignment: .leading, spacing: 2) {
                    Text("done").font(.caption2).foregroundStyle(CloudTheme.textSecondary)
                    Text("\(snapshot.dueTodayOpen) due")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(CloudTheme.textPrimary)
                }
            }
            Spacer(minLength: 0)
            Text("\(snapshot.goalsCompleted)/\(snapshot.goalsTotal) goals · \(snapshot.month.focusMinutes)m focus")
                .font(.caption2.weight(.medium))
                .foregroundStyle(CloudTheme.textSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var medium: some View {
        HStack(spacing: 14) {
            ring(title: "Today", value: "\(snapshot.completedToday)", detail: "\(snapshot.dueTodayOpen) due", fraction: snapshot.todayFraction)
            ring(title: "Goals", value: "\(snapshot.goalsCompleted)/\(snapshot.goalsTotal)", detail: "done", fraction: snapshot.goalFraction)
            VStack(alignment: .leading, spacing: 8) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("\(snapshot.month.focusMinutes)m")
                        .font(.system(size: 20, weight: .bold, design: .rounded))
                        .foregroundStyle(CloudTheme.textPrimary)
                    Text("focus this month").font(.caption2).foregroundStyle(CloudTheme.textSecondary)
                }
                if let project = snapshot.projects.first {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(project.name)
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(CloudTheme.textPrimary)
                            .lineLimit(1)
                        ProgressView(value: project.fraction).tint(WidgetStyle.accent)
                    }
                } else {
                    Text("\(snapshot.month.tasksCompleted) tasks done this month")
                        .font(.caption2)
                        .foregroundStyle(CloudTheme.textSecondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func ring(title: String, value: String, detail: String, fraction: Double) -> some View {
        VStack(spacing: 6) {
            ZStack {
                WidgetRing(fraction: fraction)
                Text(value)
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                    .foregroundStyle(CloudTheme.textPrimary)
                    .minimumScaleFactor(0.6)
                    .padding(6)
            }
            .frame(width: 60, height: 60)
            Text(title).font(.caption.weight(.semibold)).foregroundStyle(CloudTheme.textPrimary)
            Text(detail).font(.caption2).foregroundStyle(CloudTheme.textSecondary)
        }
    }

    private var circular: some View {
        Gauge(value: snapshot.todayFraction) {
            Image(systemName: "checkmark")
        } currentValueLabel: {
            Text("\(snapshot.completedToday)")
        }
        .gaugeStyle(.accessoryCircularCapacity)
        .widgetAccentable()
    }

    private var rectangular: some View {
        VStack(alignment: .leading, spacing: 2) {
            Label("\(snapshot.completedToday) done · \(snapshot.dueTodayOpen) due", systemImage: "cloud.fill")
                .font(.subheadline.weight(.semibold))
                .widgetAccentable()
                .lineLimit(1)
                .minimumScaleFactor(LockScreenCardMetrics.headerScale)
            if let next = snapshot.openTasks.first {
                Text(next.title).font(.caption).lineLimit(1)
            }
            Text("\(snapshot.goalsCompleted)/\(snapshot.goalsTotal) goals").font(.caption2)
        }
        .lockScreenCard()
    }

    private var inline: some View {
        Text("☁︎ \(snapshot.completedToday) done · \(snapshot.dueTodayOpen) due")
    }
}

#Preview(as: .systemMedium) {
    ProgressWidget()
} timeline: {
    ProgressEntry(date: .now, snapshot: .placeholder)
}
