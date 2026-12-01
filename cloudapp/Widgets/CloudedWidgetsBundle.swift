import SwiftUI
import WidgetKit

@main
struct CloudedWidgetsBundle: WidgetBundle {
    var body: some Widget {
        ProgressWidget()
        TasksWidget()
        GoalsWidget()
        TodayTasksWidget()
        NextEventWidget()
        CaptureWidget()
        FocusLiveActivity()
    }
}
