import SwiftUI
import WidgetKit

/// A Lock Screen button that opens Clouded straight into quick capture.
struct CaptureWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetKinds.capture, provider: CaptureProvider()) { _ in
            ZStack {
                AccessoryWidgetBackground()
                Image(systemName: "mic.badge.plus")
                    .font(.title2.weight(.semibold))
                    .widgetAccentable()
            }
            .containerBackground(for: .widget) { Color.clear }
            .widgetURL(AppDestination.captureURL)
            .accessibilityLabel("Quick capture")
        }
        .configurationDisplayName("Quick Capture")
        .description("One tap to add a task or brain dump, by typing or by voice.")
        .supportedFamilies([.accessoryCircular])
    }
}

struct CaptureEntry: TimelineEntry {
    let date: Date
}

/// The button never changes, so one entry is enough.
struct CaptureProvider: TimelineProvider {
    func placeholder(in context: Context) -> CaptureEntry { CaptureEntry(date: Date()) }

    func getSnapshot(in context: Context, completion: @escaping (CaptureEntry) -> Void) {
        completion(CaptureEntry(date: Date()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<CaptureEntry>) -> Void) {
        completion(Timeline(entries: [CaptureEntry(date: Date())], policy: .never))
    }
}

#Preview(as: .accessoryCircular) {
    CaptureWidget()
} timeline: {
    CaptureEntry(date: .now)
}
