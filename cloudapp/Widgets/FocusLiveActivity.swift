import ActivityKit
import SwiftUI
import WidgetKit

/// The focus timer on the Lock Screen and in the Dynamic Island. The countdown uses
/// `Text(timerInterval:)`, so it ticks live without the app running.
struct FocusLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: FocusActivityAttributes.self) { context in
            lockScreen(context)
                .padding()
                .activityBackgroundTint(WidgetStyle.liveActivityTint)
                .activitySystemActionForegroundColor(WidgetStyle.accent)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Label(context.state.isBreak ? "Break" : "Focus", systemImage: context.state.isBreak ? "cup.and.saucer.fill" : "timer")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(CloudTheme.primaryBlue)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    countdown(context.state)
                        .font(.title3.weight(.bold))
                        .monospacedDigit()
                        .frame(maxWidth: 80)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    Text(context.attributes.focusTitle)
                        .font(.subheadline)
                        .lineLimit(1)
                }
            } compactLeading: {
                Image(systemName: context.state.isBreak ? "cup.and.saucer.fill" : "timer")
                    .foregroundStyle(CloudTheme.primaryBlue)
            } compactTrailing: {
                countdown(context.state)
                    .monospacedDigit()
                    .frame(maxWidth: 46)
            } minimal: {
                Image(systemName: "timer").foregroundStyle(CloudTheme.primaryBlue)
            }
        }
    }

    private func lockScreen(_ context: ActivityViewContext<FocusActivityAttributes>) -> some View {
        HStack(spacing: 14) {
            Image(systemName: context.state.isBreak ? "cup.and.saucer.fill" : "cloud.fill")
                .font(.title2)
                .foregroundStyle(WidgetStyle.ringGradient)
            VStack(alignment: .leading, spacing: 2) {
                Text(context.attributes.focusTitle)
                    .font(.headline)
                    .foregroundStyle(CloudTheme.textPrimary)
                    .lineLimit(1)
                Text(context.state.pausedRemaining == nil ? "\(context.attributes.sessionMinutes)-minute session" : "Paused")
                    .font(.caption)
                    .foregroundStyle(CloudTheme.textSecondary)
            }
            Spacer()
            countdown(context.state)
                .font(.system(size: 32, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(WidgetStyle.accent)
                .frame(maxWidth: 110, alignment: .trailing)
        }
    }

    @ViewBuilder
    private func countdown(_ state: FocusActivityAttributes.ContentState) -> some View {
        if let paused = state.pausedRemaining {
            Text(Duration.seconds(paused), format: .time(pattern: .minuteSecond))
        } else {
            Text(timerInterval: Date()...max(Date(), state.endDate), countsDown: true)
                .multilineTextAlignment(.trailing)
        }
    }
}
