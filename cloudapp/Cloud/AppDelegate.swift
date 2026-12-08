import AppKit
import SwiftUI
import ServiceManagement
import Security

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let panelManager = PanelManager()
    private var statusItem: NSStatusItem?
    private var hotKeyMonitor: Any?
    private let syncStatus = SyncStatusModel()
    private var cloudSync: CloudSyncEngine?
    private lazy var agentAccess = AgentAccessController(
        dataStore: panelManager.dataStore,
        calendar: panelManager.calendarManager
    )
    private var agentAccessWindow: NSWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)

        // Register as login item so the notch pill appears on boot
        enableLaunchAtLogin()

        // Menu bar icon — left click toggles the panel, right click shows menu
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem?.button {
            button.image = NSImage(systemSymbolName: "cloud.fill", accessibilityDescription: "Clouded")
            button.action = #selector(togglePanel)
            button.target = self
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }

        panelManager.setup()
        startCloudSync()
        agentAccess.startIfEnabled()

        // Global hotkey: Cmd+Shift+C
        hotKeyMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
            if event.modifierFlags.contains([.command, .shift]) && event.keyCode == 8 {
                DispatchQueue.main.async {
                    self?.panelManager.togglePanel()
                }
            }
        }
    }

    @objc private func togglePanel() {
        guard let event = NSApp.currentEvent else {
            panelManager.togglePanel()
            return
        }

        if event.type == .rightMouseUp {
            showMenu()
        } else {
            panelManager.togglePanel()
        }
    }

    private func showMenu() {
        let menu = NSMenu()

        menu.addItem(withTitle: "About Clouded", action: #selector(showAbout), keyEquivalent: "")
        menu.addItem(.separator())

        if cloudSync != nil {
            let statusLine = NSMenuItem(title: "iCloud: \(syncStatus.summary)", action: nil, keyEquivalent: "")
            statusLine.isEnabled = false
            menu.addItem(statusLine)
            menu.addItem(withTitle: "Sync Now", action: #selector(syncNow), keyEquivalent: "")
            menu.addItem(.separator())
        }

        menu.addItem(withTitle: "Agent Access…", action: #selector(showAgentAccess), keyEquivalent: "")
        menu.addItem(.separator())

        let launchItem = NSMenuItem(
            title: "Launch at Login",
            action: #selector(toggleLaunchAtLogin),
            keyEquivalent: ""
        )
        launchItem.state = SMAppService.mainApp.status == .enabled ? .on : .off
        menu.addItem(launchItem)

        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit Clouded", action: #selector(quitApp), keyEquivalent: "q")

        for item in menu.items where item.action != nil {
            item.target = self
        }

        statusItem?.menu = menu
        statusItem?.button?.performClick(nil)
        // Clear the menu so left-click continues to toggle the panel
        statusItem?.menu = nil
    }

    @objc private func showAbout() {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"

        let alert = NSAlert()
        alert.messageText = "Clouded"
        alert.informativeText = "Version \(version) (\(build))\n\nYour simple cloud note for macOS."
        alert.alertStyle = .informational
        alert.addButton(withTitle: "OK")
        alert.runModal()
    }

    // MARK: - Agent Access

    @objc private func showAgentAccess() {
        if agentAccessWindow == nil {
            let window = NSWindow(contentViewController: NSHostingController(rootView: AgentAccessView(controller: agentAccess)))
            window.title = "Agent Access"
            window.styleMask = [.titled, .closable]
            window.isReleasedWhenClosed = false
            window.center()
            agentAccessWindow = window
        }
        NSApp.activate(ignoringOtherApps: true)
        agentAccessWindow?.makeKeyAndOrderFront(nil)
    }

    @objc private func quitApp() {
        NSApp.terminate(nil)
    }

    // MARK: - iCloud Sync

    /// Starts CloudKit sync when this build is signed with the iCloud entitlement.
    /// Unsigned builds (such as command-line verification builds) would crash creating a CKContainer.
    private func startCloudSync() {
        guard Self.hasCloudKitEntitlement() else {
            NSLog("Clouded: iCloud entitlement missing, sync disabled for this build")
            return
        }
        let engine = CloudSyncEngine(dataStore: panelManager.dataStore, status: syncStatus)
        engine.start()
        cloudSync = engine
        NSApp.registerForRemoteNotifications()
    }

    @objc private func syncNow() {
        guard let cloudSync else { return }
        Task {
            await cloudSync.sendChanges()
            await cloudSync.fetchChanges()
        }
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        guard let cloudSync else { return }
        Task { await cloudSync.fetchChanges() }
    }

    private static func hasCloudKitEntitlement() -> Bool {
        guard let task = SecTaskCreateFromSelf(nil) else { return false }
        let services = SecTaskCopyValueForEntitlement(task, "com.apple.developer.icloud-services" as CFString, nil)
        return services != nil
    }

    // MARK: - Launch at Login

    private func enableLaunchAtLogin() {
        if SMAppService.mainApp.status != .enabled {
            try? SMAppService.mainApp.register()
        }
    }

    @objc private func toggleLaunchAtLogin() {
        if SMAppService.mainApp.status == .enabled {
            try? SMAppService.mainApp.unregister()
        } else {
            try? SMAppService.mainApp.register()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        agentAccess.shutDown()
        if let monitor = hotKeyMonitor {
            NSEvent.removeMonitor(monitor)
        }
    }
}
