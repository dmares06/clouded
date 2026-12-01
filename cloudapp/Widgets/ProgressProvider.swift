import SwiftUI
import WidgetKit

struct ProgressEntry: TimelineEntry {
    let date: Date
    let snapshot: ProgressSnapshot
}

/// Reads the app's shared files and refreshes at least every 30 minutes and just after midnight,
/// so "today" counts reset. The app also asks WidgetKit to reload whenever data changes.
struct ProgressProvider: TimelineProvider {
    func placeholder(in context: Context) -> ProgressEntry {
        ProgressEntry(date: Date(), snapshot: .placeholder)
    }

    func getSnapshot(in context: Context, completion: @escaping (ProgressEntry) -> Void) {
        completion(context.isPreview ? placeholder(in: context) : currentEntry())
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<ProgressEntry>) -> Void) {
        let entry = currentEntry()
        let calendar = Calendar.current
        let halfHour = entry.date.addingTimeInterval(30 * 60)
        let midnight = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: entry.date)) ?? halfHour
        completion(Timeline(entries: [entry], policy: .after(min(halfHour, midnight.addingTimeInterval(60)))))
    }

    private func currentEntry() -> ProgressEntry {
        let store = DataStore(seedDefaultCategories: false)
        return ProgressEntry(date: Date(), snapshot: ProgressSnapshot(store: store))
    }
}

/// Small shared pieces used across the widgets.
enum WidgetStyle {
    static let background = LinearGradient(
        colors: [CloudTheme.cloudWhite, CloudTheme.skyBackground],
        startPoint: .top,
        endPoint: .bottom
    )
}

struct WidgetRing: View {
    let fraction: Double
    var lineWidth: CGFloat = 8

    var body: some View {
        ZStack {
            Circle().stroke(CloudTheme.borderBlue.opacity(0.7), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: min(max(fraction, 0), 1))
                .stroke(CloudTheme.gradient, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
    }
}

struct WidgetCheckbox: View {
    var body: some View {
        Image(systemName: "circle")
            .font(.system(size: 17, weight: .medium))
            .foregroundStyle(CloudTheme.accentBlue)
    }
}
