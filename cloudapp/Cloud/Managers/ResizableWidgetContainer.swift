import SwiftUI
import AppKit

private struct WidgetAccentColorKey: EnvironmentKey {
    static let defaultValue = Color(hex: "#4FC3F7")
}

extension EnvironmentValues {
    var widgetAccentColor: Color {
        get { self[WidgetAccentColorKey.self] }
        set { self[WidgetAccentColorKey.self] = newValue }
    }
}

// MARK: - Resize Corner

enum WidgetResizeCorner {
    case topLeading
    case topTrailing
    case bottomLeading
    case bottomTrailing
}

struct ResizeCornerHandle: View {
    let corner: WidgetResizeCorner
    let onDragStart: () -> Void
    let onDrag: (CGSize) -> Void
    let onDragEnd: () -> Void
    @State private var isDragging = false
    @State private var cursorIsPushed = false

    var body: some View {
        Rectangle()
            .fill(Color.clear)
            .frame(width: 24, height: 24)
        .contentShape(Rectangle())
        .onHover { hovering in
            if hovering {
                DispatchQueue.main.async {
                    guard !cursorIsPushed else { return }
                    cursor.push()
                    cursorIsPushed = true
                }
            } else if !isDragging {
                DispatchQueue.main.async {
                    popCursorIfNeeded()
                }
            }
        }
        .simultaneousGesture(
            DragGesture(minimumDistance: 0)
                .onChanged { value in
                    if !isDragging {
                        isDragging = true
                        onDragStart()
                    }
                    onDrag(value.translation)
                }
                .onEnded { _ in
                    isDragging = false
                    onDragEnd()
                    DispatchQueue.main.async {
                        popCursorIfNeeded()
                    }
                }
        )
    }

    private var cursor: NSCursor {
        switch corner {
        case .topLeading, .bottomTrailing:
            return WidgetResizeCursors.northwestSoutheast
        case .topTrailing, .bottomLeading:
            return WidgetResizeCursors.northeastSouthwest
        }
    }

    private func popCursorIfNeeded() {
        guard cursorIsPushed else { return }
        NSCursor.pop()
        cursorIsPushed = false
    }
}

private enum WidgetResizeCursors {
    static let northwestSoutheast = diagonalCursor(primaryEndpoint: NSPoint(x: 4, y: 16), secondaryEndpoint: NSPoint(x: 16, y: 4))
    static let northeastSouthwest = diagonalCursor(primaryEndpoint: NSPoint(x: 16, y: 16), secondaryEndpoint: NSPoint(x: 4, y: 4))

    private static func diagonalCursor(primaryEndpoint: NSPoint, secondaryEndpoint: NSPoint) -> NSCursor {
        let image = NSImage(size: NSSize(width: 20, height: 20))
        image.lockFocus()

        drawArrow(from: pointNearCenter(toward: primaryEndpoint), to: primaryEndpoint, color: .white, lineWidth: 3.8)
        drawArrow(from: pointNearCenter(toward: secondaryEndpoint), to: secondaryEndpoint, color: .white, lineWidth: 3.8)
        drawArrow(from: pointNearCenter(toward: primaryEndpoint), to: primaryEndpoint, color: .black, lineWidth: 1.8)
        drawArrow(from: pointNearCenter(toward: secondaryEndpoint), to: secondaryEndpoint, color: .black, lineWidth: 1.8)

        image.unlockFocus()
        return NSCursor(image: image, hotSpot: NSPoint(x: 10, y: 10))
    }

    private static func pointNearCenter(toward endpoint: NSPoint) -> NSPoint {
        let center = NSPoint(x: 10, y: 10)
        let dx = endpoint.x - center.x
        let dy = endpoint.y - center.y
        let length = max(sqrt(dx * dx + dy * dy), 1)
        let inset: CGFloat = 2.4
        return NSPoint(
            x: center.x + dx / length * inset,
            y: center.y + dy / length * inset
        )
    }

    private static func drawArrow(from start: NSPoint, to end: NSPoint, color: NSColor, lineWidth: CGFloat) {
        color.setStroke()

        let dx = end.x - start.x
        let dy = end.y - start.y
        let length = max(sqrt(dx * dx + dy * dy), 1)
        let ux = dx / length
        let uy = dy / length
        let px = -uy
        let py = ux
        let headLength: CGFloat = 4.4
        let headWidth: CGFloat = 3.0
        let headBase = NSPoint(x: end.x - ux * headLength, y: end.y - uy * headLength)

        let path = NSBezierPath()
        path.lineWidth = lineWidth
        path.lineCapStyle = .round
        path.lineJoinStyle = .round
        path.move(to: start)
        path.line(to: end)
        path.move(to: end)
        path.line(to: NSPoint(x: headBase.x + px * headWidth, y: headBase.y + py * headWidth))
        path.move(to: end)
        path.line(to: NSPoint(x: headBase.x - px * headWidth, y: headBase.y - py * headWidth))
        path.stroke()
    }
}

// MARK: - Resizable Widget Container

struct ResizableWidgetContainer<Content: View>: View {
    let widgetKey: String
    @ObservedObject var panelManager: PanelManager
    let content: Content
    
    @State private var currentSize: CGSize
    @State private var dragStartFrame: NSRect = .zero
    
    init(widgetKey: String, panelManager: PanelManager, @ViewBuilder content: () -> Content) {
        self.widgetKey = widgetKey
        self.panelManager = panelManager
        self.content = content()
        _currentSize = State(initialValue: panelManager.getWidgetSize(for: widgetKey))
    }

    private var accentColor: Color {
        Color(hex: panelManager.widgetColorHex(for: widgetKey))
    }
    
    var body: some View {
        ZStack {
            content
                .environment(\.widgetAccentColor, accentColor)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .overlay(alignment: .topTrailing) {
                    widgetColorMenu
                        .padding(.top, 8)
                        .padding(.trailing, 8)
                }

            resizeCorners
        }
        .frame(width: currentSize.width, height: currentSize.height)
    }

    private var resizeCorners: some View {
        VStack {
            Spacer()

            HStack {
                resizeCorner(.bottomLeading)
                Spacer()
                resizeCorner(.bottomTrailing)
            }
        }
    }

    private func resizeCorner(_ corner: WidgetResizeCorner) -> some View {
        ResizeCornerHandle(
            corner: corner,
            onDragStart: {
                dragStartFrame = panelManager.widgetFrame(for: widgetKey) ?? .zero
            },
            onDrag: { delta in
                guard dragStartFrame != .zero else { return }
                currentSize = panelManager.resizeWidget(
                    for: widgetKey,
                    from: corner,
                    startingFrame: dragStartFrame,
                    translation: delta,
                    shouldReposition: false
                )
            },
            onDragEnd: {
                dragStartFrame = .zero
            }
        )
    }

    private var widgetColorMenu: some View {
        Menu {
            ForEach(PanelManager.widgetColorOptions, id: \.hex) { option in
                Button {
                    panelManager.setWidgetColorHex(option.hex, for: widgetKey)
                } label: {
                    Label(option.name, systemImage: panelManager.widgetColorHex(for: widgetKey) == option.hex ? "checkmark.circle.fill" : "circle.fill")
                }
            }
        } label: {
            Circle()
                .fill(accentColor)
                .frame(width: 13, height: 13)
                .overlay(Circle().stroke(Color.white.opacity(0.85), lineWidth: 1))
                .shadow(color: .black.opacity(0.35), radius: 2, x: 0, y: 1)
                .contentShape(Circle())
        }
        .menuStyle(.borderlessButton)
        .buttonStyle(.plain)
        .help("Widget color")
    }
}

// MARK: - NSView-based Resize Handle (Alternative)

class ResizableWidgetNSView: NSView {
    var onResize: ((CGSize) -> Void)?
    private var trackingArea: NSTrackingArea?
    
    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setupTrackingArea()
    }
    
    required init?(coder: NSCoder) {
        super.init(coder: coder)
        setupTrackingArea()
    }
    
    private func setupTrackingArea() {
        let options: NSTrackingArea.Options = [.mouseEnteredAndExited, .activeAlways, .inVisibleRect]
        trackingArea = NSTrackingArea(rect: bounds, options: options, owner: self, userInfo: nil)
        if let trackingArea = trackingArea {
            addTrackingArea(trackingArea)
        }
    }
    
    override func mouseEntered(with event: NSEvent) {
        DispatchQueue.main.async {
            if #available(macOS 15.0, *) {
                NSCursor.frameResize(position: .bottom, directions: [.inward, .outward]).set()
            } else {
                // Fallback for earlier macOS versions
                NSCursor.crosshair.set()
            }
        }
    }
    
    override func mouseExited(with event: NSEvent) {
        DispatchQueue.main.async {
            NSCursor.arrow.set()
        }
    }
    
    override func mouseDown(with event: NSEvent) {
        guard let window = window else { return }
        let initialFrame = window.frame
        let initialMouseLocation = NSEvent.mouseLocation
        
        var keepGoing = true
        while keepGoing {
            guard let nextEvent = window.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]) else { continue }
            
            switch nextEvent.type {
            case .leftMouseDragged:
                let currentMouseLocation = NSEvent.mouseLocation
                let deltaX = currentMouseLocation.x - initialMouseLocation.x
                let deltaY = currentMouseLocation.y - initialMouseLocation.y
                
                let newWidth = max(180, min(400, initialFrame.width + deltaX))
                let newHeight = max(120, min(600, initialFrame.height - deltaY))
                
                var newFrame = initialFrame
                newFrame.size = CGSize(width: newWidth, height: newHeight)
                newFrame.origin.y = initialFrame.maxY - newHeight
                
                window.setFrame(newFrame, display: true, animate: false)
                onResize?(newFrame.size)
                
            case .leftMouseUp:
                keepGoing = false
                
            default:
                break
            }
        }
    }
}
