import SwiftUI

@main
enum CloudMain {
    @MainActor
    static func main() {
        // An agent started the app as a helper program: relay its messages instead of opening the app.
        if CommandLine.arguments.contains(AgentStdioBridge.flag) {
            AgentStdioBridge.run()
        }
        CloudApp.main()
    }
}

struct CloudApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    var body: some Scene {
        Settings {
            EmptyView()
        }
    }
}
