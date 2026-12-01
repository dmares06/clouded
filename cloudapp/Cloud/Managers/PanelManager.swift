import AppKit
import SwiftUI

// MARK: - Custom Panel that accepts keyboard input

final class KeyablePanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
    override var acceptsFirstResponder: Bool { true }

    override func mouseDown(with event: NSEvent) {
        makeKey()
        super.mouseDown(with: event)
    }
}

final class KeyableWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

final class FirstClickHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

enum SpotlightOrientation: String {
    case horizontal, vertical
}

private enum SpotlightAttachmentEdge {
    case top, bottom, left, right
}

@MainActor
final class PanelManager: ObservableObject {
    private var panel: KeyablePanel?
    private var spotlightWindow: NSWindow?
    private var spotlightView: SpotlightArchView?
    @Published var isVisible = false
    @Published var spotlightOrientation: SpotlightOrientation {
        didSet { UserDefaults.standard.set(spotlightOrientation.rawValue, forKey: "spotlight_orientation") }
    }

    // Desktop widgets
    static let allWidgetKeys = ["tasks", "calendar", "notes", "brainDump", "projects", "notifications"]
    private var widgetWindows: [String: NSWindow] = [:]
    @Published var enabledWidgets: Set<String> {
        didSet {
            UserDefaults.standard.set(Array(enabledWidgets), forKey: "enabled_widgets")
        }
    }
    var widgetsVisible: Bool { !enabledWidgets.isEmpty }
    
    // Custom widget sizes (width x height)
    @Published var widgetSizes: [String: CGSize] = [:] {
        didSet {
            saveWidgetSizes()
        }
    }

    @Published var widgetColorHexes: [String: String] = [:] {
        didSet {
            saveWidgetColors()
        }
    }

    // Notch panel widgets
    static let allNotchWidgetKeys = ["tasks", "projects", "pomodoro", "notes", "calendar", "brainDump", "notifications"]
    @Published var enabledNotchWidgets: Set<String> {
        didSet {
            UserDefaults.standard.set(Array(enabledNotchWidgets), forKey: "enabled_notch_widgets")
        }
    }

    func toggleNotchWidget(_ key: String) {
        if enabledNotchWidgets.contains(key) {
            guard enabledNotchWidgets.count > 1 else { return }
            enabledNotchWidgets.remove(key)
        } else {
            enabledNotchWidgets.insert(key)
        }
    }

    func isNotchWidgetEnabled(_ key: String) -> Bool {
        enabledNotchWidgets.contains(key)
    }

    let dataStore = DataStore()
    let calendarManager = CalendarManager()
    let pomodoroTimer = PomodoroTimer()
    let notificationManager = NotificationManager()

    private let pillHorizontalSize = CGSize(width: 190, height: 54)
    private let pillVerticalSize = CGSize(width: 54, height: 190)

    init() {
        let defaults = UserDefaults.standard
        if let saved = defaults.array(forKey: "enabled_widgets") as? [String] {
            self.enabledWidgets = Set(saved)
        } else {
            self.enabledWidgets = Set(PanelManager.allWidgetKeys)
            defaults.set(PanelManager.allWidgetKeys, forKey: "enabled_widgets")
        }

        let defaultNotch = ["tasks", "projects", "pomodoro", "notes", "calendar"]
        if let savedNotch = defaults.array(forKey: "enabled_notch_widgets") as? [String] {
            self.enabledNotchWidgets = Set(savedNotch)
        } else {
            self.enabledNotchWidgets = Set(defaultNotch)
            defaults.set(defaultNotch, forKey: "enabled_notch_widgets")
        }

        let orientationString = defaults.string(forKey: "spotlight_orientation") ?? "horizontal"
        self.spotlightOrientation = SpotlightOrientation(rawValue: orientationString) ?? .horizontal
        
        // Load saved widget sizes
        loadWidgetSizes()
        loadWidgetColors()
    }

    func toggleWidget(_ key: String) {
        if enabledWidgets.contains(key) {
            enabledWidgets.remove(key)
            hideWidgetWindow(key)
        } else {
            enabledWidgets.insert(key)
            showWidgetWindow(key)
        }
        repositionWidgets()
    }

    func isWidgetEnabled(_ key: String) -> Bool {
        enabledWidgets.contains(key)
    }

    func setup() {
        pomodoroTimer.onFocusSessionCompleted = { [weak self] in
            self?.dataStore.recordFocusSession(minutes: 25)
        }
        createPanel()
        createSpotlightPill()
        createDesktopWidgets()
        showWidgets()

        // When Cloud loses focus, drop widgets behind other windows
        NotificationCenter.default.addObserver(
            forName: NSApplication.didResignActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            guard let self = self, self.widgetsVisible else { return }
            for (key, window) in self.widgetWindows where self.enabledWidgets.contains(key) {
                window.level = .init(rawValue: Int(CGWindowLevelForKey(.normalWindow)) - 1)
                window.orderBack(nil)
            }
        }

        // When Cloud gains focus, bring widgets back
        NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            guard let self = self, self.widgetsVisible else { return }
            for (key, window) in self.widgetWindows where self.enabledWidgets.contains(key) {
                window.level = .init(rawValue: Int(CGWindowLevelForKey(.normalWindow)))
                window.orderFront(nil)
            }
        }

        // Fallback: detect clicks outside our windows (LSUIElement apps may not get resign notifications)
        NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown]) { [weak self] event in
            guard let self = self, self.widgetsVisible else { return }
            let mouse = NSEvent.mouseLocation
            let inWidget = self.widgetWindows.values.contains { $0.frame.contains(mouse) }
            let inPanel = self.panel?.frame.contains(mouse) ?? false
            if !inWidget && !inPanel {
                for (key, window) in self.widgetWindows where self.enabledWidgets.contains(key) {
                    window.level = .init(rawValue: Int(CGWindowLevelForKey(.normalWindow)) - 1)
                    window.orderBack(nil)
                }
            }
        }
    }

    func togglePanel() {
        if isVisible {
            hidePanel()
        } else {
            showPanel()
        }
    }

    func showPanel() {
        guard let panel = panel, let screen = NSScreen.main else { return }

        let screenFrame = screen.frame
        let panelWidth = CloudTheme.panelWidth + 32
        let panelHeight = CloudTheme.panelHeight
        let panelX = screenFrame.midX - panelWidth / 2

        let panelY = screenFrame.maxY - panelHeight - 6
        let startOffsetY: CGFloat = 14  // slides down from above

        let finalFrame = NSRect(x: panelX, y: panelY, width: panelWidth, height: panelHeight)
        let startFrame = NSRect(x: panelX, y: panelY + startOffsetY, width: panelWidth, height: panelHeight)

        panel.setFrame(startFrame, display: false)
        panel.alphaValue = 0
        panel.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)

        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.25
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            panel.animator().alphaValue = 1
            panel.animator().setFrame(finalFrame, display: true)
        }

        isVisible = true
        spotlightView?.setGlow(true)

        // Hide the pill so it doesn't cover the panel
        spotlightWindow?.orderOut(nil)
    }

    func hidePanel() {
        guard let panel = panel else { return }

        let slideOffset: CGFloat = 14
        let slideFrame = NSRect(
            x: panel.frame.origin.x,
            y: panel.frame.origin.y + slideOffset,
            width: panel.frame.width,
            height: panel.frame.height
        )

        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.15
            context.timingFunction = CAMediaTimingFunction(name: .easeIn)
            panel.animator().alphaValue = 0
            panel.animator().setFrame(slideFrame, display: true)
        }, completionHandler: { [weak self] in
            panel.orderOut(nil)
            self?.isVisible = false
            self?.spotlightView?.setGlow(false)

            // Bring the pill back
            self?.spotlightWindow?.orderFrontRegardless()
        })
    }

    // MARK: - Desktop Widgets

    func showWidgets() {
        for key in enabledWidgets {
            showWidgetWindow(key)
        }
        repositionWidgets()
    }

    func hideAllWidgets() {
        for (_, window) in widgetWindows {
            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = 0.2
                ctx.timingFunction = CAMediaTimingFunction(name: .easeIn)
                window.animator().alphaValue = 0
            }, completionHandler: {
                window.orderOut(nil)
            })
        }
        enabledWidgets.removeAll()
    }

    private func showWidgetWindow(_ key: String) {
        guard let w = widgetWindows[key] else { return }
        w.alphaValue = 0
        w.orderFront(nil)
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.3
            ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
            w.animator().alphaValue = 1
        }
    }

    private func hideWidgetWindow(_ key: String) {
        guard let w = widgetWindows[key] else { return }
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.2
            ctx.timingFunction = CAMediaTimingFunction(name: .easeIn)
            w.animator().alphaValue = 0
        }, completionHandler: {
            w.orderOut(nil)
        })
    }

    private static let widgetHeights: [String: CGFloat] = [
        "tasks": 220,
        "calendar": 160,
        "notes": 150,
        "brainDump": 160,
        "projects": 170,
        "notifications": 200
    ]
    
    private static let defaultWidgetWidth: CGFloat = 200
    private static let minWidgetWidth: CGFloat = 180
    private static let maxWidgetWidth: CGFloat = 520
    private static let minWidgetHeight: CGFloat = 120
    private static let maxWidgetHeight: CGFloat = 720
    
    func getWidgetSize(for key: String) -> CGSize {
        if let customSize = widgetSizes[key] {
            return customSize
        }
        let height = PanelManager.widgetHeights[key] ?? 160
        return CGSize(width: PanelManager.defaultWidgetWidth, height: height)
    }
    
    func setWidgetSize(for key: String, size: CGSize, shouldReposition: Bool = true) {
        let clampedSize = clampedWidgetSize(size)
        widgetSizes[key] = clampedSize
        
        // Update the window size
        if let window = widgetWindows[key] {
            var frame = window.frame
            let topY = frame.maxY
            frame.size = clampedSize
            frame.origin.y = topY - clampedSize.height
            window.setFrame(frame, display: true, animate: false)
        }
        
        if shouldReposition {
            repositionWidgets()
        }
    }

    func widgetFrame(for key: String) -> NSRect? {
        widgetWindows[key]?.frame
    }

    func resizeWidget(
        for key: String,
        from corner: WidgetResizeCorner,
        startingFrame: NSRect,
        translation: CGSize,
        shouldReposition: Bool = false
    ) -> CGSize {
        let proposedSize: CGSize
        switch corner {
        case .topLeading:
            proposedSize = CGSize(width: startingFrame.width - translation.width, height: startingFrame.height - translation.height)
        case .topTrailing:
            proposedSize = CGSize(width: startingFrame.width + translation.width, height: startingFrame.height - translation.height)
        case .bottomLeading:
            proposedSize = CGSize(width: startingFrame.width - translation.width, height: startingFrame.height + translation.height)
        case .bottomTrailing:
            proposedSize = CGSize(width: startingFrame.width + translation.width, height: startingFrame.height + translation.height)
        }

        let clampedSize = clampedWidgetSize(proposedSize)
        widgetSizes[key] = clampedSize

        if let window = widgetWindows[key] {
            let frame: NSRect
            switch corner {
            case .topLeading:
                frame = NSRect(x: startingFrame.maxX - clampedSize.width, y: startingFrame.minY, width: clampedSize.width, height: clampedSize.height)
            case .topTrailing:
                frame = NSRect(x: startingFrame.minX, y: startingFrame.minY, width: clampedSize.width, height: clampedSize.height)
            case .bottomLeading:
                frame = NSRect(x: startingFrame.maxX - clampedSize.width, y: startingFrame.maxY - clampedSize.height, width: clampedSize.width, height: clampedSize.height)
            case .bottomTrailing:
                frame = NSRect(x: startingFrame.minX, y: startingFrame.maxY - clampedSize.height, width: clampedSize.width, height: clampedSize.height)
            }
            window.setFrame(frame, display: true, animate: false)
        }

        if shouldReposition {
            repositionWidgets()
        }

        return clampedSize
    }

    private func clampedWidgetSize(_ size: CGSize) -> CGSize {
        CGSize(
            width: min(max(size.width, PanelManager.minWidgetWidth), PanelManager.maxWidgetWidth),
            height: min(max(size.height, PanelManager.minWidgetHeight), PanelManager.maxWidgetHeight)
        )
    }

    func widgetColorHex(for key: String) -> String {
        widgetColorHexes[key] ?? PanelManager.defaultWidgetColorHexes[key] ?? "#4FC3F7"
    }

    func setWidgetColorHex(_ hex: String, for key: String) {
        widgetColorHexes[key] = hex
    }
    
    private func saveWidgetSizes() {
        let dict = widgetSizes.mapValues { ["width": $0.width, "height": $0.height] }
        UserDefaults.standard.set(dict, forKey: "widget_sizes")
    }
    
    private func loadWidgetSizes() {
        guard let dict = UserDefaults.standard.dictionary(forKey: "widget_sizes") as? [String: [String: CGFloat]] else {
            return
        }
        for (key, sizeDict) in dict {
            if let width = sizeDict["width"], let height = sizeDict["height"] {
                widgetSizes[key] = CGSize(width: width, height: height)
            }
        }
    }

    private static let defaultWidgetColorHexes: [String: String] = [
        "tasks": "#4FC3F7",
        "calendar": "#4FC3F7",
        "notes": "#FFA726",
        "brainDump": "#AB47BC",
        "projects": "#66BB6A",
        "notifications": "#4FC3F7"
    ]

    static let widgetColorOptions: [(name: String, hex: String)] = [
        ("Sky", "#4FC3F7"),
        ("Blue", "#0288D1"),
        ("Green", "#66BB6A"),
        ("Orange", "#FFA726"),
        ("Purple", "#AB47BC"),
        ("Pink", "#EC407A"),
        ("Red", "#EF5350"),
        ("Indigo", "#5C6BC0")
    ]

    private func saveWidgetColors() {
        UserDefaults.standard.set(widgetColorHexes, forKey: "widget_color_hexes")
    }

    private func loadWidgetColors() {
        guard let saved = UserDefaults.standard.dictionary(forKey: "widget_color_hexes") as? [String: String] else {
            return
        }
        widgetColorHexes = saved
    }

    func repositionWidgets() {
        guard let screen = NSScreen.main else { return }
        let screenFrame = screen.visibleFrame
        let margin: CGFloat = 16
        let spacing: CGFloat = 10
        let x = screenFrame.minX + margin

        var currentY = screenFrame.maxY - margin

        for key in PanelManager.allWidgetKeys {
            guard enabledWidgets.contains(key), let window = widgetWindows[key] else { continue }
            let size = getWidgetSize(for: key)
            currentY -= size.height
            window.setFrame(NSRect(x: x, y: currentY, width: size.width, height: size.height), display: true)
            currentY -= spacing
        }
    }

    private func createDesktopWidgets() {
        guard let screen = NSScreen.main else { return }
        let screenFrame = screen.visibleFrame
        let margin: CGFloat = 16
        let x = screenFrame.minX + margin

        // Create all widget windows at a temporary position; repositionWidgets() will lay them out
        let tempFrame = NSRect(x: x, y: screenFrame.maxY - 220 - margin, width: 200, height: 220)

        widgetWindows["tasks"] = makeWidgetWindow(
            frame: tempFrame,
            key: "tasks",
            content: DesktopTasksWidget(dataStore: dataStore)
        )
        widgetWindows["calendar"] = makeWidgetWindow(
            frame: tempFrame,
            key: "calendar",
            content: DesktopCalendarWidget(calendarManager: calendarManager)
        )
        widgetWindows["notes"] = makeWidgetWindow(
            frame: tempFrame,
            key: "notes",
            content: DesktopNotesWidget(dataStore: dataStore, notificationManager: notificationManager)
        )
        widgetWindows["brainDump"] = makeWidgetWindow(
            frame: tempFrame,
            key: "brainDump",
            content: DesktopBrainDumpWidget(dataStore: dataStore)
        )
        widgetWindows["projects"] = makeWidgetWindow(
            frame: tempFrame,
            key: "projects",
            content: DesktopProjectsWidget(dataStore: dataStore)
        )
        widgetWindows["notifications"] = makeWidgetWindow(
            frame: tempFrame,
            key: "notifications",
            content: DesktopNotificationsWidget(notificationManager: notificationManager)
        )
    }

    private func makeWidgetWindow<Content: View>(frame: NSRect, key: String, content: Content) -> NSWindow {
        let window = KeyableWindow(
            contentRect: frame,
            styleMask: [.borderless, .resizable],
            backing: .buffered,
            defer: false
        )
        window.isOpaque = false
        window.backgroundColor = .clear
        window.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.normalWindow)))
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .managed]
        window.ignoresMouseEvents = false
        window.hasShadow = true
        window.isMovableByWindowBackground = true
        window.hidesOnDeactivate = false
        
        // Set min and max size constraints
        window.minSize = NSSize(width: 180, height: 120)
        window.maxSize = NSSize(width: 520, height: 720)
        
        // Wrap content in resizable container
        let wrappedContent = ResizableWidgetContainer(
            widgetKey: key,
            panelManager: self
        ) {
            content
        }

        let hostingView = FirstClickHostingView(rootView: wrappedContent)
        window.contentView = hostingView
        
        return window
    }

    // MARK: - Main Panel

    private func createPanel() {
        let contentView = NotchPanelView(
            dataStore: dataStore,
            calendarManager: calendarManager,
            pomodoroTimer: pomodoroTimer,
            panelManager: self,
            notificationManager: notificationManager,
            onClose: { [weak self] in self?.hidePanel() }
        )

        let hostingView = FirstClickHostingView(rootView: contentView)

        let panel = KeyablePanel(
            contentRect: NSRect(x: 0, y: 0, width: CloudTheme.panelWidth + 32, height: CloudTheme.panelHeight),
            styleMask: [.borderless, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )

        panel.isFloatingPanel = true
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.isMovable = false
        panel.contentView = hostingView
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = false

        NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            guard let self = self, self.isVisible else { return }
            if let panel = self.panel {
                let mouse = NSEvent.mouseLocation
                if !panel.frame.contains(mouse) {
                    self.hidePanel()
                }
            }
        }

        self.panel = panel
    }

    // MARK: - Spotlight Pill

    private func createSpotlightPill() {
        guard let screen = NSScreen.main else { return }

        let size = spotlightSize
        let frame = savedSpotlightFrame(size: size) ?? defaultSpotlightFrame(on: screen, size: size)

        let window = NSWindow(
            contentRect: frame,
            styleMask: .borderless,
            backing: .buffered,
            defer: false
        )

        window.isOpaque = false
        window.backgroundColor = .clear
        window.level = .screenSaver
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        window.ignoresMouseEvents = false
        window.hasShadow = false

        window.contentView = makeSpotlightView()
        window.orderFrontRegardless()

        self.spotlightWindow = window
        self.spotlightView = window.contentView as? SpotlightArchView
    }

    private func showSpotlightContextMenu() {
        let menu = NSMenu()
        let rotateTitle = spotlightOrientation == .horizontal ? "Rotate Vertical" : "Rotate Horizontal"
        let rotateItem = NSMenuItem(title: rotateTitle, action: #selector(rotateSpotlightAction), keyEquivalent: "")
        rotateItem.target = self
        menu.addItem(rotateItem)

        let resetItem = NSMenuItem(title: "Reset to Top Center", action: #selector(resetSpotlightAction), keyEquivalent: "")
        resetItem.target = self
        menu.addItem(resetItem)

        if let window = spotlightWindow {
            let location = NSPoint(x: window.frame.midX, y: window.frame.midY)
            menu.popUp(positioning: nil, at: window.convertPoint(fromScreen: location), in: spotlightView)
        }
    }

    @objc private func rotateSpotlightAction() {
        spotlightOrientation = spotlightOrientation == .horizontal ? .vertical : .horizontal
        updateSpotlightWindow(preservingCenter: true)
    }

    @objc private func resetSpotlightAction() {
        spotlightOrientation = .horizontal
        guard let screen = NSScreen.main else { return }
        let frame = defaultSpotlightFrame(on: screen, size: spotlightSize)
        spotlightWindow?.setFrame(frame, display: true, animate: true)
        saveSpotlightFrame(frame)
        installSpotlightView()
    }

    private var spotlightSize: CGSize {
        spotlightOrientation == .horizontal ? pillHorizontalSize : pillVerticalSize
    }

    private func makeSpotlightView() -> SpotlightArchView {
        SpotlightArchView(
            orientation: spotlightOrientation,
            onHoverTrigger: { [weak self] in
                guard let self = self, !self.isVisible else { return }
                self.showPanel()
            },
            onRightClick: { [weak self] in
                self?.showSpotlightContextMenu()
            },
            onDragFrameChanged: { [weak self] proposedFrame in
                guard let self else { return proposedFrame }
                return self.clampedSpotlightFrame(proposedFrame)
            },
            onDragEnded: { [weak self] frame in
                self?.settleSpotlightAfterDrag(frame)
            }
        )
    }

    private func installSpotlightView() {
        guard let window = spotlightWindow else { return }
        let pillView = makeSpotlightView()
        window.contentView = pillView
        spotlightView = pillView
    }

    private func updateSpotlightWindow(preservingCenter: Bool) {
        guard let window = spotlightWindow else {
            createSpotlightPill()
            return
        }

        let size = spotlightSize
        let frame: NSRect
        if preservingCenter {
            frame = clampedSpotlightFrame(NSRect(
                x: window.frame.midX - size.width / 2,
                y: window.frame.midY - size.height / 2,
                width: size.width,
                height: size.height
            ))
        } else if let screen = NSScreen.main {
            frame = defaultSpotlightFrame(on: screen, size: size)
        } else {
            frame = NSRect(origin: window.frame.origin, size: size)
        }

        window.setFrame(frame, display: true, animate: true)
        saveSpotlightFrame(frame)
        installSpotlightView()
    }

    private func defaultSpotlightFrame(on screen: NSScreen, size: CGSize) -> NSRect {
        let visibleFrame = screen.visibleFrame
        return NSRect(
            x: visibleFrame.midX - size.width / 2,
            y: visibleFrame.maxY - size.height + 4,
            width: size.width,
            height: size.height
        )
    }

    private func savedSpotlightFrame(size: CGSize) -> NSRect? {
        guard
            let dict = UserDefaults.standard.dictionary(forKey: "spotlight_frame"),
            let x = dict["x"] as? Double,
            let y = dict["y"] as? Double
        else {
            return nil
        }

        return clampedSpotlightFrame(NSRect(
            x: CGFloat(x),
            y: CGFloat(y),
            width: size.width,
            height: size.height
        ))
    }

    private func saveSpotlightFrame(_ frame: NSRect) {
        UserDefaults.standard.set([
            "x": Double(frame.origin.x),
            "y": Double(frame.origin.y)
        ], forKey: "spotlight_frame")
    }

    private func settleSpotlightAfterDrag(_ frame: NSRect) {
        let targetOrientation = preferredSpotlightOrientation(for: frame)
        guard targetOrientation != spotlightOrientation else {
            saveSpotlightFrame(frame)
            installSpotlightView()
            return
        }

        spotlightOrientation = targetOrientation
        let size = spotlightSize
        let rotatedFrame = clampedSpotlightFrame(NSRect(
            x: frame.midX - size.width / 2,
            y: frame.midY - size.height / 2,
            width: size.width,
            height: size.height
        ))

        spotlightWindow?.setFrame(rotatedFrame, display: true, animate: true)
        saveSpotlightFrame(rotatedFrame)
        installSpotlightView()
    }

    private func preferredSpotlightOrientation(for frame: NSRect) -> SpotlightOrientation {
        guard let screen = screenForSpotlightFrame(frame) else {
            return spotlightOrientation
        }

        let visibleFrame = screen.visibleFrame
        let horizontalDistance = min(
            abs(frame.minX - visibleFrame.minX),
            abs(visibleFrame.maxX - frame.maxX)
        )
        let verticalDistance = min(
            abs(visibleFrame.maxY - frame.maxY),
            abs(frame.minY - visibleFrame.minY)
        )

        return horizontalDistance < verticalDistance ? .vertical : .horizontal
    }

    private func clampedSpotlightFrame(_ frame: NSRect) -> NSRect {
        guard let screen = screenForSpotlightFrame(frame) else { return frame }
        let insetAllowance: CGFloat = 8
        let visibleFrame = screen.visibleFrame

        let minX = visibleFrame.minX - insetAllowance
        let maxX = visibleFrame.maxX - frame.width + insetAllowance
        let minY = visibleFrame.minY - insetAllowance
        let maxY = visibleFrame.maxY - frame.height + insetAllowance

        return NSRect(
            x: min(max(frame.origin.x, minX), maxX),
            y: min(max(frame.origin.y, minY), maxY),
            width: frame.width,
            height: frame.height
        )
    }

    private func screenForSpotlightFrame(_ frame: NSRect) -> NSScreen? {
        let center = NSPoint(x: frame.midX, y: frame.midY)
        return NSScreen.screens.first { $0.frame.contains(center) } ?? NSScreen.main
    }
}

// MARK: - Spotlight Arch View

final class SpotlightArchView: NSView {
    private let orientation: SpotlightOrientation
    private var onHoverTrigger: () -> Void
    private var onRightClick: () -> Void
    private var onDragFrameChanged: (NSRect) -> NSRect
    private var onDragEnded: (NSRect) -> Void
    private var trackingArea: NSTrackingArea?
    private var hoverTimer: Timer?
    private var glowing = false
    private var isDragging = false
    private var didDrag = false
    private var dragStartMouseLocation: NSPoint?
    private var dragStartWindowFrame: NSRect?

    private let archLayer = CAShapeLayer()
    private let cloudGradientLayer = CAGradientLayer()
    private let cloudGradientMaskLayer = CAShapeLayer()
    private let shineLayer = CAShapeLayer()
    private let lowerTintLayer = CAShapeLayer()
    private let edgeHaloLayer = CAShapeLayer()
    private let edgeLayer = CAShapeLayer()
    private let labelLayer = CATextLayer()

    init(
        orientation: SpotlightOrientation = .horizontal,
        onHoverTrigger: @escaping () -> Void,
        onRightClick: @escaping () -> Void = {},
        onDragFrameChanged: @escaping (NSRect) -> NSRect = { $0 },
        onDragEnded: @escaping (NSRect) -> Void = { _ in }
    ) {
        self.orientation = orientation
        self.onHoverTrigger = onHoverTrigger
        self.onRightClick = onRightClick
        self.onDragFrameChanged = onDragFrameChanged
        self.onDragEnded = onDragEnded
        super.init(frame: .zero)
        wantsLayer = true
        layer?.masksToBounds = false
        setupLayers()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) not implemented")
    }

    private var normalCloudGradientColors: [CGColor] {
        [
            NSColor.white.withAlphaComponent(0.98).cgColor,
            NSColor(red: 0.82, green: 0.93, blue: 1.0, alpha: 0.96).cgColor,
            NSColor(red: 0.38, green: 0.70, blue: 1.0, alpha: 0.92).cgColor
        ]
    }

    private var glowingCloudGradientColors: [CGColor] {
        [
            NSColor.white.withAlphaComponent(1.0).cgColor,
            NSColor(red: 0.74, green: 0.90, blue: 1.0, alpha: 1.0).cgColor,
            NSColor(red: 0.18, green: 0.58, blue: 1.0, alpha: 0.98).cgColor
        ]
    }

    private func setupLayers() {
        guard let layer = self.layer else { return }

        // Main cloud shape and shadow
        archLayer.fillColor = NSColor(red: 0.60, green: 0.82, blue: 1.0, alpha: 0.52).cgColor
        archLayer.strokeColor = nil
        archLayer.shadowColor = NSColor(red: 0.02, green: 0.37, blue: 1.0, alpha: 1.0).cgColor
        archLayer.shadowRadius = 9
        archLayer.shadowOpacity = 0.26
        archLayer.shadowOffset = .zero
        layer.addSublayer(archLayer)

        cloudGradientLayer.colors = normalCloudGradientColors
        cloudGradientLayer.locations = [0, 0.52, 1]
        cloudGradientLayer.startPoint = CGPoint(x: 0.50, y: 0.02)
        cloudGradientLayer.endPoint = CGPoint(x: 0.50, y: 1.0)
        cloudGradientLayer.mask = cloudGradientMaskLayer
        layer.addSublayer(cloudGradientLayer)

        lowerTintLayer.fillColor = NSColor(red: 0.15, green: 0.56, blue: 1.0, alpha: 0.18).cgColor
        lowerTintLayer.strokeColor = nil
        layer.addSublayer(lowerTintLayer)

        shineLayer.fillColor = NSColor.white.withAlphaComponent(0.36).cgColor
        shineLayer.strokeColor = nil
        layer.addSublayer(shineLayer)

        edgeHaloLayer.fillColor = nil
        edgeHaloLayer.strokeColor = NSColor(red: 0.04, green: 0.42, blue: 1.0, alpha: 0.72).cgColor
        edgeHaloLayer.lineWidth = 4.8
        edgeHaloLayer.lineJoin = .round
        edgeHaloLayer.lineCap = .round
        layer.addSublayer(edgeHaloLayer)

        edgeLayer.fillColor = nil
        edgeLayer.strokeColor = NSColor(red: 0.0, green: 0.34, blue: 0.92, alpha: 0.96).cgColor
        edgeLayer.lineWidth = 2.1
        edgeLayer.lineJoin = .round
        edgeLayer.lineCap = .round
        layer.addSublayer(edgeLayer)

        // Fixed product label
        labelLayer.string = "Clouded"
        labelLayer.font = NSFont.boldSystemFont(ofSize: 12)
        labelLayer.fontSize = 12
        labelLayer.foregroundColor = NSColor(red: 0.02, green: 0.24, blue: 0.62, alpha: 0.92).cgColor
        labelLayer.alignmentMode = .center
        labelLayer.isWrapped = true
        labelLayer.shadowColor = NSColor.white.withAlphaComponent(0.92).cgColor
        labelLayer.shadowOpacity = 0.9
        labelLayer.shadowRadius = 1.3
        labelLayer.shadowOffset = .zero
        labelLayer.contentsScale = NSScreen.main?.backingScaleFactor ?? 2.0
        layer.addSublayer(labelLayer)
    }

    private func cloudPoint(in shape: NSRect, x: CGFloat, y: CGFloat) -> CGPoint {
        if orientation == .horizontal {
            return CGPoint(
                x: shape.minX + x * shape.width,
                y: shape.minY + y * shape.height
            )
        }

        return CGPoint(
            x: shape.minX + y * shape.width,
            y: shape.minY + x * shape.height
        )
    }

    private func archPath(in rect: NSRect, inset: CGFloat = 0) -> CGPath {
        let shape = rect.insetBy(dx: inset, dy: inset)
        let path = CGMutablePath()

        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            cloudPoint(in: shape, x: x, y: y)
        }

        path.move(to: point(0.07, 0.34))
        path.addCurve(to: point(0.28, 0.56), control1: point(-0.01, 0.36), control2: point(0.01, 0.60))
        path.addCurve(to: point(0.36, 0.84), control1: point(0.28, 0.70), control2: point(0.31, 0.81))
        path.addCurve(to: point(0.64, 0.80), control1: point(0.43, 1.09), control2: point(0.59, 1.06))
        path.addCurve(to: point(0.78, 0.58), control1: point(0.68, 0.72), control2: point(0.74, 0.64))
        path.addCurve(to: point(0.94, 0.40), control1: point(0.91, 0.60), control2: point(1.00, 0.51))
        path.addCurve(to: point(0.82, 0.19), control1: point(0.98, 0.26), control2: point(0.91, 0.14))
        path.addCurve(to: point(0.72, 0.24), control1: point(0.79, 0.16), control2: point(0.75, 0.18))
        path.addCurve(to: point(0.56, 0.20), control1: point(0.67, 0.12), control2: point(0.61, 0.11))
        path.addCurve(to: point(0.43, 0.25), control1: point(0.51, 0.13), control2: point(0.46, 0.14))
        path.addCurve(to: point(0.29, 0.21), control1: point(0.39, 0.13), control2: point(0.33, 0.13))
        path.addCurve(to: point(0.07, 0.34), control1: point(0.18, 0.11), control2: point(0.06, 0.18))
        path.closeSubpath()

        return path
    }

    private func shinePath(in rect: NSRect) -> CGPath {
        let shape = rect.insetBy(dx: rect.width * 0.08, dy: rect.height * 0.12)
        let path = CGMutablePath()

        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            cloudPoint(in: shape, x: x, y: y)
        }

        path.move(to: point(0.07, 0.62))
        path.addCurve(to: point(0.78, 0.72), control1: point(0.24, 0.86), control2: point(0.58, 0.92))
        path.addCurve(to: point(0.45, 0.46), control1: point(0.66, 0.58), control2: point(0.56, 0.48))
        path.addCurve(to: point(0.05, 0.50), control1: point(0.28, 0.40), control2: point(0.14, 0.44))
        path.addCurve(to: point(0.07, 0.62), control1: point(0.05, 0.55), control2: point(0.06, 0.59))
        path.closeSubpath()

        return path
    }

    private func lowerTintPath(in rect: NSRect) -> CGPath {
        let shape = rect.insetBy(dx: rect.width * 0.08, dy: rect.height * 0.10)
        let path = CGMutablePath()

        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            cloudPoint(in: shape, x: x, y: y)
        }

        path.move(to: point(0.10, 0.32))
        path.addCurve(to: point(0.92, 0.34), control1: point(0.30, 0.10), control2: point(0.70, 0.08))
        path.addCurve(to: point(0.74, 0.17), control1: point(0.88, 0.20), control2: point(0.81, 0.14))
        path.addCurve(to: point(0.54, 0.20), control1: point(0.66, 0.08), control2: point(0.59, 0.10))
        path.addCurve(to: point(0.34, 0.20), control1: point(0.48, 0.10), control2: point(0.39, 0.09))
        path.addCurve(to: point(0.10, 0.32), control1: point(0.23, 0.10), control2: point(0.12, 0.15))
        path.closeSubpath()

        return path
    }

    private func attachmentEdge() -> SpotlightAttachmentEdge {
        guard let window else {
            return orientation == .horizontal ? .top : .left
        }

        let screen = NSScreen.screens.first { $0.frame.contains(NSPoint(x: window.frame.midX, y: window.frame.midY)) } ?? NSScreen.main
        guard let visibleFrame = screen?.visibleFrame else {
            return orientation == .horizontal ? .top : .left
        }

        if orientation == .horizontal {
            let distanceToTop = abs(visibleFrame.maxY - window.frame.maxY)
            let distanceToBottom = abs(window.frame.minY - visibleFrame.minY)
            return distanceToBottom < distanceToTop ? .bottom : .top
        }

        let distanceToLeft = abs(window.frame.minX - visibleFrame.minX)
        let distanceToRight = abs(visibleFrame.maxX - window.frame.maxX)
        return distanceToRight < distanceToLeft ? .right : .left
    }

    override func layout() {
        super.layout()
        let rect = bounds
        let cloudPath = archPath(in: rect)

        // Main cloud
        archLayer.path = cloudPath
        archLayer.frame = rect
        archLayer.shadowPath = cloudPath

        cloudGradientLayer.frame = rect
        cloudGradientMaskLayer.frame = rect
        cloudGradientMaskLayer.path = cloudPath

        lowerTintLayer.path = lowerTintPath(in: rect)
        lowerTintLayer.frame = rect

        shineLayer.path = shinePath(in: rect)
        shineLayer.frame = rect

        let edgePath = archPath(in: rect, inset: 0.75)
        edgeHaloLayer.path = edgePath
        edgeHaloLayer.frame = rect
        edgeLayer.path = edgePath
        edgeLayer.frame = rect

        labelLayer.setAffineTransform(.identity)

        if orientation == .horizontal {
            let labelHeight: CGFloat = 16
            labelLayer.string = "Clouded"
            labelLayer.fontSize = 12
            labelLayer.alignmentMode = .center
            labelLayer.frame = CGRect(
                x: rect.minX,
                y: rect.midY - labelHeight / 2,
                width: rect.width,
                height: labelHeight
            )
        } else {
            labelLayer.string = "C\nl\no\nu\nd\ne\nd"
            labelLayer.fontSize = 10.5
            labelLayer.alignmentMode = .center
            let labelHeight: CGFloat = min(rect.height - 44, 116)
            labelLayer.frame = CGRect(
                x: rect.minX,
                y: rect.midY - labelHeight / 2,
                width: rect.width,
                height: labelHeight
            )
        }
    }

    func setGlow(_ on: Bool) {
        glowing = on
        CATransaction.begin()
        CATransaction.setAnimationDuration(0.3)
        archLayer.fillColor = on
            ? NSColor(red: 0.50, green: 0.78, blue: 1.0, alpha: 0.62).cgColor
            : NSColor(red: 0.60, green: 0.82, blue: 1.0, alpha: 0.52).cgColor
        cloudGradientLayer.colors = on ? glowingCloudGradientColors : normalCloudGradientColors
        lowerTintLayer.fillColor = on
            ? NSColor(red: 0.08, green: 0.48, blue: 1.0, alpha: 0.24).cgColor
            : NSColor(red: 0.15, green: 0.56, blue: 1.0, alpha: 0.18).cgColor
        shineLayer.fillColor = NSColor.white.withAlphaComponent(on ? 0.46 : 0.36).cgColor
        archLayer.shadowOpacity = on ? 0.46 : 0.26
        edgeHaloLayer.strokeColor = on
            ? NSColor(red: 0.08, green: 0.54, blue: 1.0, alpha: 0.96).cgColor
            : NSColor(red: 0.04, green: 0.42, blue: 1.0, alpha: 0.72).cgColor
        edgeLayer.strokeColor = NSColor(red: 0.0, green: 0.30, blue: 0.96, alpha: on ? 1.0 : 0.96).cgColor
        CATransaction.commit()
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = trackingArea {
            removeTrackingArea(existing)
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeAlways],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseEntered(with event: NSEvent) {
        guard !isDragging else { return }

        CATransaction.begin()
        CATransaction.setAnimationDuration(0.15)
        archLayer.fillColor = NSColor(red: 0.50, green: 0.78, blue: 1.0, alpha: 0.62).cgColor
        cloudGradientLayer.colors = glowingCloudGradientColors
        lowerTintLayer.fillColor = NSColor(red: 0.08, green: 0.48, blue: 1.0, alpha: 0.24).cgColor
        shineLayer.fillColor = NSColor.white.withAlphaComponent(0.46).cgColor
        archLayer.shadowOpacity = 0.46
        edgeHaloLayer.strokeColor = NSColor(red: 0.08, green: 0.54, blue: 1.0, alpha: 0.96).cgColor
        edgeLayer.strokeColor = NSColor(red: 0.0, green: 0.30, blue: 0.96, alpha: 1.0).cgColor
        CATransaction.commit()

        hoverTimer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: false) { [weak self] _ in
            self?.onHoverTrigger()
        }
    }

    override func mouseExited(with event: NSEvent) {
        hoverTimer?.invalidate()
        hoverTimer = nil

        if !glowing {
            CATransaction.begin()
            CATransaction.setAnimationDuration(0.2)
            archLayer.fillColor = NSColor(red: 0.60, green: 0.82, blue: 1.0, alpha: 0.52).cgColor
            cloudGradientLayer.colors = normalCloudGradientColors
            lowerTintLayer.fillColor = NSColor(red: 0.15, green: 0.56, blue: 1.0, alpha: 0.18).cgColor
            shineLayer.fillColor = NSColor.white.withAlphaComponent(0.36).cgColor
            archLayer.shadowOpacity = 0.26
            edgeHaloLayer.strokeColor = NSColor(red: 0.04, green: 0.42, blue: 1.0, alpha: 0.72).cgColor
            edgeLayer.strokeColor = NSColor(red: 0.0, green: 0.34, blue: 0.92, alpha: 0.96).cgColor
            CATransaction.commit()
        }
    }

    override func rightMouseDown(with event: NSEvent) {
        onRightClick()
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }

    override func mouseDown(with event: NSEvent) {
        hoverTimer?.invalidate()
        hoverTimer = nil
        isDragging = true
        didDrag = false
        dragStartMouseLocation = NSEvent.mouseLocation
        dragStartWindowFrame = window?.frame
        NSCursor.closedHand.push()
    }

    override func mouseDragged(with event: NSEvent) {
        guard
            let window,
            let dragStartMouseLocation,
            let dragStartWindowFrame
        else {
            return
        }

        let currentMouseLocation = NSEvent.mouseLocation
        let deltaX = currentMouseLocation.x - dragStartMouseLocation.x
        let deltaY = currentMouseLocation.y - dragStartMouseLocation.y
        if abs(deltaX) > 2 || abs(deltaY) > 2 {
            didDrag = true
        }

        let proposedFrame = NSRect(
            x: dragStartWindowFrame.origin.x + deltaX,
            y: dragStartWindowFrame.origin.y + deltaY,
            width: dragStartWindowFrame.width,
            height: dragStartWindowFrame.height
        )
        let clampedFrame = onDragFrameChanged(proposedFrame)
        window.setFrame(clampedFrame, display: true, animate: false)
        needsLayout = true
        layoutSubtreeIfNeeded()
    }

    override func mouseUp(with event: NSEvent) {
        if isDragging {
            NSCursor.pop()
        }
        isDragging = false
        dragStartMouseLocation = nil
        dragStartWindowFrame = nil

        if let frame = window?.frame, didDrag {
            onDragEnded(frame)
        }
        didDrag = false
    }
}
