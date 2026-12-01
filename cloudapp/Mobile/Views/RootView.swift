import SwiftUI

struct RootView: View {
    @SceneStorage("selectedTab") private var selectedTab = Tab.today

    enum Tab: String {
        case today, tasks, projects, goals, focus
    }

    var body: some View {
        TabView(selection: $selectedTab) {
            TodayView()
                .tabItem { Label("Today", systemImage: "sun.max") }
                .tag(Tab.today)
            TasksView()
                .tabItem { Label("Tasks", systemImage: "checklist") }
                .tag(Tab.tasks)
            ProjectsListView()
                .tabItem { Label("Projects", systemImage: "folder") }
                .tag(Tab.projects)
            GoalsView()
                .tabItem { Label("Goals", systemImage: "target") }
                .tag(Tab.goals)
            FocusView()
                .tabItem { Label("Focus", systemImage: "timer") }
                .tag(Tab.focus)
        }
    }
}
