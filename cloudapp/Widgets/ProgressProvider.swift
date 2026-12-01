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
    /// A soft blue wash in light mode and a deep navy blue in Dark Mode.
    static let background = LinearGradient(
        colors: [
            CloudTheme.adaptive(light: 0xE6F3FF, dark: 0x1B3459),
            CloudTheme.adaptive(light: 0xBBDDFB, dark: 0x0D1B36),
        ],
        startPoint: .top,
        endPoint: .bottom
    )

    /// The Lock Screen card behind the focus timer.
    static let liveActivityTint = CloudTheme.adaptive(light: 0xD3E9FD, dark: 0x14274A)

    // Deeper than the app's accent and warning colors in light mode, so they stay
    // readable on the blue background.
    static let accent = CloudTheme.adaptive(light: 0x0277BD, dark: 0x4FB6F0)
    static let danger = CloudTheme.adaptive(light: 0xB71C1C, dark: 0xFF7B7B)

    /// The unfilled part of a ring.
    static let track = Color(UIColor { traits in
        UIColor(white: 1, alpha: traits.userInterfaceStyle == .dark ? 0.14 : 0.8)
    })

    static let ringGradient = LinearGradient(
        colors: [CloudTheme.primaryBlue, accent],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )
}

/// `widgetAccentable()` marks the parts that take the color the user picks when their
/// Home Screen is set to tinted widgets. It has no effect in the normal full-color style.
struct WidgetRing: View {
    let fraction: Double
    var lineWidth: CGFloat = 8

    var body: some View {
        ZStack {
            Circle().stroke(WidgetStyle.track, lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: min(max(fraction, 0), 1))
                .stroke(WidgetStyle.ringGradient, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .widgetAccentable()
        }
    }
}

struct WidgetCheckbox: View {
    var body: some View {
        Image(systemName: "circle")
            .font(.system(size: 17, weight: .medium))
            .foregroundStyle(WidgetStyle.accent)
            .widgetAccentable()
    }
}
