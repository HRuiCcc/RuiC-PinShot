//
//  Ruler.swift
//  PinShot
//
//  屏幕标尺（拖拽量距离/角度/宽高）、边缘标尺、十字准星。
//  后两者用 sharingType = .none + 截图前挂起，保证不会出现在你的截图里。
//

import Cocoa

final class RulerController {
    static let shared = RulerController()

    private var rulerWindow: RulerWindow?
    private var edgeWindow: EdgeRulerWindow?
    private var crosshairWindow: CrosshairWindow?
    private var followTimer: Timer?
    private var edgeEnabled = false
    private var crosshairEnabled = false
    private var decorationsSuspended = false

    var isEdgeRulerVisible: Bool { edgeEnabled }
    var isCrosshairVisible: Bool { crosshairEnabled }

    private init() {}

    // MARK: - 标尺

    func showRuler() {
        if let window = rulerWindow {
            window.orderOut(nil)
            window.close()
            rulerWindow = nil
            return
        }
        guard let screen = currentScreen() else { return }
        let window = RulerWindow(
            contentRect: screen.frame,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.level = .screenSaver
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.acceptsMouseMovedEvents = true

        let view = RulerView(frame: NSRect(origin: .zero, size: screen.frame.size), controller: self)
        view.scale = screen.backingScaleFactor
        window.contentView = view
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(view)
        NSApp.activate(ignoringOtherApps: true)
        rulerWindow = window
    }

    func closeRuler() {
        rulerWindow?.orderOut(nil)
        rulerWindow?.close()
        rulerWindow = nil
    }

    // MARK: - 边缘标尺

    func toggleEdgeRuler() {
        edgeEnabled.toggle()
        if edgeEnabled {
            createEdgeWindow()
            edgeWindow?.orderFrontRegardless()
            Toast.show("边缘标尺已开启（不会进入截图）")
        } else {
            edgeWindow?.orderOut(nil)
            edgeWindow?.close()
            edgeWindow = nil
        }
        updateFollowTimer()
    }

    private func createEdgeWindow() {
        guard edgeWindow == nil, let screen = currentScreen() else { return }
        let window = EdgeRulerWindow(
            contentRect: screen.frame,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.level = .screenSaver
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.ignoresMouseEvents = true
        window.sharingType = .none
        let view = EdgeRulerView(frame: NSRect(origin: .zero, size: screen.frame.size))
        view.scale = screen.backingScaleFactor
        window.contentView = view
        edgeWindow = window
    }

    // MARK: - 十字准星

    func toggleCrosshair() {
        crosshairEnabled.toggle()
        if crosshairEnabled {
            createCrosshairWindow()
            crosshairWindow?.orderFrontRegardless()
            Toast.show("十字准星已开启（不会进入截图）")
        } else {
            crosshairWindow?.orderOut(nil)
            crosshairWindow?.close()
            crosshairWindow = nil
        }
        updateFollowTimer()
    }

    private func createCrosshairWindow() {
        guard crosshairWindow == nil, let screen = currentScreen() else { return }
        let window = CrosshairWindow(
            contentRect: screen.frame,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.level = .screenSaver
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.ignoresMouseEvents = true
        window.sharingType = .none
        let view = CrosshairView(frame: NSRect(origin: .zero, size: screen.frame.size))
        window.contentView = view
        crosshairWindow = window
    }

    // MARK: - 跟随鼠标

    private func updateFollowTimer() {
        let needsFollow = edgeEnabled || crosshairEnabled
        if needsFollow {
            guard followTimer == nil else { return }
            let timer = Timer(timeInterval: 0.08, repeats: true) { [weak self] _ in
                self?.followMouse()
            }
            RunLoop.main.add(timer, forMode: .common)
            followTimer = timer
            followMouse()
        } else {
            followTimer?.invalidate()
            followTimer = nil
        }
    }

    private func followMouse() {
        guard let screen = currentScreen() else { return }
        let mouse = NSEvent.mouseLocation
        let localPoint = CGPoint(x: mouse.x - screen.frame.minX, y: screen.frame.height - (mouse.y - screen.frame.minY))

        if edgeEnabled, let window = edgeWindow {
            if window.frame != screen.frame {
                window.setFrame(screen.frame, display: false)
            }
            (window.contentView as? EdgeRulerView)?.scale = screen.backingScaleFactor
            window.contentView?.needsDisplay = true
        }
        if crosshairEnabled, let window = crosshairWindow {
            if window.frame != screen.frame {
                window.setFrame(screen.frame, display: false)
            }
            if let view = window.contentView as? CrosshairView {
                view.mousePoint = localPoint
                view.scale = screen.backingScaleFactor
                view.needsDisplay = true
            }
        }
    }

    private func currentScreen() -> NSScreen? {
        let mouse = NSEvent.mouseLocation
        return NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main
    }

    // MARK: - 截图时挂起装饰

    func suspendDecorations() {
        decorationsSuspended = true
        if edgeEnabled { edgeWindow?.orderOut(nil) }
        if crosshairEnabled { crosshairWindow?.orderOut(nil) }
    }

    func resumeDecorations() {
        guard decorationsSuspended else { return }
        decorationsSuspended = false
        if edgeEnabled, let window = edgeWindow, !window.isVisible {
            window.orderFrontRegardless()
        }
        if crosshairEnabled, let window = crosshairWindow, !window.isVisible {
            window.orderFrontRegardless()
        }
    }
}

// MARK: - 窗口

final class RulerWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

final class EdgeRulerWindow: NSWindow {
    override var canBecomeKey: Bool { false }
}

final class CrosshairWindow: NSWindow {
    override var canBecomeKey: Bool { false }
}

// MARK: - 测量标尺

final class RulerView: NSView {
    weak var controller: RulerController?
    var scale: CGFloat = 2
    private var startPoint: CGPoint?
    private var endPoint: CGPoint?

    init(frame: NSRect, controller: RulerController) {
        self.controller = controller
        super.init(frame: frame)
        wantsLayer = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .crosshair)
    }

    override func draw(_ dirtyRect: NSRect) {
        drawHint()
        guard let start = startPoint, let end = endPoint else { return }
        _ = start
        _ = end
        drawMeasurement(from: start, to: end)
    }

    private func drawHint() {
        let text = "拖拽测量 · Shift 吸附 45° · Enter 复制读数 · Esc 关闭"
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 12, weight: .medium),
            .foregroundColor: NSColor.white,
        ]
        let size = text.size(withAttributes: attributes)
        let rect = NSRect(x: bounds.midX - size.width / 2 - 14, y: 26, width: size.width + 28, height: size.height + 14)
        NSColor.black.withAlphaComponent(0.62).setFill()
        NSBezierPath(roundedRect: rect, xRadius: rect.height / 2, yRadius: rect.height / 2).fill()
        text.draw(at: CGPoint(x: rect.minX + 14, y: rect.minY + 7), withAttributes: attributes)
    }

    private func drawMeasurement(from start: CGPoint, to end: CGPoint) {
        let dx = end.x - start.x
        let dy = end.y - start.y
        let pixelWidth = Int((abs(dx) * scale).rounded())
        let pixelHeight = Int((abs(dy) * scale).rounded())
        let distance = Int((hypot(dx, dy) * scale).rounded())
        let angle = atan2(-dy, dx) * 180 / .pi

        // 水平/垂直辅助线
        NSColor.systemRed.withAlphaComponent(0.9).setStroke()
        let guide = NSBezierPath()
        guide.move(to: start)
        guide.line(to: CGPoint(x: end.x, y: start.y))
        guide.line(to: end)
        guide.lineWidth = 1.5
        guide.setLineDash([4, 3], count: 2, phase: 0)
        guide.stroke()

        // 主测量线
        let line = NSBezierPath()
        line.move(to: start)
        line.line(to: end)
        line.lineWidth = 2
        line.setLineDash([], count: 0, phase: 0)
        NSColor.systemYellow.withAlphaComponent(0.95).setStroke()
        line.stroke()

        // 端点
        for point in [start, end] {
            NSColor.systemYellow.setFill()
            NSBezierPath(ovalIn: NSRect(x: point.x - 3.5, y: point.y - 3.5, width: 7, height: 7)).fill()
            NSColor.black.withAlphaComponent(0.5).setStroke()
            let border = NSBezierPath(ovalIn: NSRect(x: point.x - 3.5, y: point.y - 3.5, width: 7, height: 7))
            border.lineWidth = 1
            border.stroke()
        }

        // 读数
        let text = """
        \(pixelWidth) × \(pixelHeight) px
        距离 \(distance) px · 角度 \(String(format: "%.1f", angle))°
        """
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = 2
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .semibold),
            .foregroundColor: NSColor.white,
            .paragraphStyle: paragraph,
        ]
        let attributed = NSAttributedString(string: text, attributes: attributes)
        let textSize = attributed.size()
        var origin = CGPoint(x: end.x + 18, y: end.y + 18)
        if origin.x + textSize.width + 16 > bounds.width - 8 {
            origin.x = end.x - textSize.width - 34
        }
        if origin.y + textSize.height + 16 > bounds.height - 8 {
            origin.y = end.y - textSize.height - 34
        }
        origin.x = clamp(origin.x, 8, bounds.width - textSize.width - 24)
        origin.y = clamp(origin.y, 8, bounds.height - textSize.height - 24)
        let box = NSRect(x: origin.x - 8, y: origin.y - 6, width: textSize.width + 16, height: textSize.height + 12)
        NSColor.black.withAlphaComponent(0.82).setFill()
        NSBezierPath(roundedRect: box, xRadius: 6, yRadius: 6).fill()
        attributed.draw(at: origin)
    }

    private func readoutText(from start: CGPoint, to end: CGPoint) -> String {
        let dx = end.x - start.x
        let dy = end.y - start.y
        let pixelWidth = Int((abs(dx) * scale).rounded())
        let pixelHeight = Int((abs(dy) * scale).rounded())
        let distance = Int((hypot(dx, dy) * scale).rounded())
        let angle = atan2(-dy, dx) * 180 / .pi
        return "\(pixelWidth) × \(pixelHeight) px，距离 \(distance) px，角度 \(String(format: "%.1f", angle))°"
    }

    private func snappedPoint(_ point: CGPoint) -> CGPoint {
        guard let start = startPoint else { return point }
        let dx = point.x - start.x
        let dy = point.y - start.y
        let length = hypot(dx, dy)
        guard length > 0 else { return point }
        let step = CGFloat.pi / 4
        let angle = round(atan2(dy, dx) / step) * step
        return CGPoint(x: start.x + cos(angle) * length, y: start.y + sin(angle) * length)
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeKey()
        window?.makeFirstResponder(self)
        let point = convert(event.locationInWindow, from: nil)
        startPoint = point
        endPoint = point
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        endPoint = event.modifierFlags.contains(.shift) ? snappedPoint(point) : point
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        // 保留读数，便于复制。
    }

    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 53: // Esc
            controller?.closeRuler()
        case 36, 76: // Enter
            if let start = startPoint, let end = endPoint {
                let text = readoutText(from: start, to: end)
                if copyTextToPasteboard(text) { Toast.show("已复制：\(text)") }
            }
        default:
            super.keyDown(with: event)
        }
    }
}

// MARK: - 边缘标尺

final class EdgeRulerView: NSView {
    var scale: CGFloat = 2

    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        let thickness: CGFloat = 22
        let topRect = NSRect(x: 0, y: 0, width: bounds.width, height: thickness)
        let leftRect = NSRect(x: 0, y: 0, width: thickness, height: bounds.height)

        NSColor.black.withAlphaComponent(0.55).setFill()
        topRect.fill()
        leftRect.fill()
        NSColor.white.withAlphaComponent(0.22).setStroke()
        let separator = NSBezierPath()
        separator.move(to: CGPoint(x: 0, y: thickness + 0.5))
        separator.line(to: CGPoint(x: bounds.width, y: thickness + 0.5))
        separator.move(to: CGPoint(x: thickness + 0.5, y: 0))
        separator.line(to: CGPoint(x: thickness + 0.5, y: bounds.height))
        separator.lineWidth = 1
        separator.stroke()

        NSColor.white.withAlphaComponent(0.75).setFill()
        let digitAttributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 8, weight: .regular),
            .foregroundColor: NSColor.white.withAlphaComponent(0.65),
        ]

        var x = thickness + 10
        while x < bounds.width - 6 {
            let pixelValue = Int((x * scale).rounded())
            let major = pixelValue % 100 == 0
            let medium = pixelValue % 50 == 0
            let length: CGFloat = major ? 12 : (medium ? 8 : 4)
            NSBezierPath(rect: NSRect(x: x, y: thickness - length, width: 1, height: length)).fill()
            if major, x + 30 < bounds.width {
                let label = "\(pixelValue)"
                label.draw(at: CGPoint(x: x + 2, y: thickness - 13), withAttributes: digitAttributes)
            }
            x += 10
        }

        var y = thickness + 10
        while y < bounds.height - 6 {
            let pixelValue = Int((y * scale).rounded())
            let major = pixelValue % 100 == 0
            let medium = pixelValue % 50 == 0
            let length: CGFloat = major ? 12 : (medium ? 8 : 4)
            NSBezierPath(rect: NSRect(x: thickness - length, y: y, width: length, height: 1)).fill()
            if major, y + 12 < bounds.height {
                let label = "\(pixelValue)"
                label.draw(at: CGPoint(x: 3, y: y + 1), withAttributes: digitAttributes)
            }
            y += 10
        }
    }
}

// MARK: - 十字准星

final class CrosshairView: NSView {
    var mousePoint: CGPoint? {
        didSet { needsDisplay = true }
    }
    var scale: CGFloat = 2

    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        guard let point = mousePoint else { return }
        let color = NSColor(srgbRed: 0, green: 0.84, blue: 0.96, alpha: 0.85)
        color.setStroke()
        let path = NSBezierPath()
        path.move(to: CGPoint(x: 0, y: point.y))
        path.line(to: CGPoint(x: bounds.width, y: point.y))
        path.move(to: CGPoint(x: point.x, y: 0))
        path.line(to: CGPoint(x: point.x, y: bounds.height))
        path.lineWidth = 1
        path.stroke()

        let pixelX = Int((point.x * scale).rounded())
        let pixelY = Int((point.y * scale).rounded())
        let text = "\(pixelX), \(pixelY)"
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 10, weight: .medium),
            .foregroundColor: NSColor.white,
        ]
        let size = text.size(withAttributes: attributes)
        var origin = CGPoint(x: point.x + 16, y: point.y + 16)
        if origin.x + size.width + 12 > bounds.width { origin.x = point.x - size.width - 28 }
        if origin.y + size.height + 12 > bounds.height { origin.y = point.y - size.height - 28 }
        let box = NSRect(x: origin.x - 5, y: origin.y - 4, width: size.width + 10, height: size.height + 8)
        NSColor.black.withAlphaComponent(0.72).setFill()
        NSBezierPath(roundedRect: box, xRadius: 4, yRadius: 4).fill()
        text.draw(at: origin, withAttributes: attributes)
    }
}
