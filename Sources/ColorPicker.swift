//
//  ColorPicker.swift
//  PinShot
//
//  取色器：放大镜跟随鼠标，点击复制颜色，Shift 切 HEX / RGB，Esc / 右键关闭。
//  取色基于抓屏那一瞬间的冻结画面，拿到的就是屏幕上的真实像素。
//

import Cocoa

final class ColorPicker {
    enum ColorFormat {
        case hex
        case rgb

        func string(for color: NSColor) -> String {
            switch self {
            case .hex: return hexString(from: color)
            case .rgb: return rgbString(from: color)
            }
        }

        var label: String {
            switch self {
            case .hex: return "HEX"
            case .rgb: return "RGB"
            }
        }
    }

    static let shared = ColorPicker()

    static let formatDidChange = Notification.Name("RuiCColorPickerFormatDidChange")

    private(set) var isActive = false
    private var windows: [ColorPickerWindow] = []
    private var isCapturing = false
    private(set) var format: ColorFormat = .hex
    private(set) var lastColor: NSColor?
    private(set) var lastPoint: CGPoint = .zero
    private(set) var lastPixelPoint: CGPoint = .zero

    private init() {}

    func show() {
        guard !isActive, !isCapturing else { return }
        guard ScreenCapturer.hasPermission else {
            if CGRequestScreenCaptureAccess() {
                show()
            } else {
                Toast.show("取色需要屏幕录制权限：系统设置 → 隐私与安全性 → 屏幕录制", duration: 3.5)
            }
            return
        }
        isCapturing = true
        RulerController.shared.suspendDecorations()
        Task {
            do {
                let images = try await ScreenCapturer.shared.captureAllDisplays()
                await MainActor.run {
                    self.isCapturing = false
                    self.present(images: images)
                }
            } catch {
                await MainActor.run {
                    self.isCapturing = false
                    Toast.show((error as? LocalizedError)?.errorDescription ?? error.localizedDescription)
                }
            }
        }
    }

    private func present(images: [CGDirectDisplayID: CGImage]) {
        guard !isActive else { return }
        isActive = true
        let mouse = NSEvent.mouseLocation
        var keyWindow: ColorPickerWindow?

        for screen in NSScreen.screens {
            guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber,
                  let displayID = CGDirectDisplayID(exactly: number.uint32Value),
                  let image = images[displayID] else { continue }

            let window = ColorPickerWindow(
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
            window.ignoresMouseEvents = false

            let container = NSView(frame: NSRect(origin: .zero, size: screen.frame.size))
            container.autoresizingMask = [.width, .height]
            let background = NSImageView(frame: container.bounds)
            background.imageScaling = .scaleAxesIndependently
            background.image = NSImage(cgImage: image, size: screen.frame.size)
            background.autoresizingMask = [.width, .height]
            container.addSubview(background)

            let view = ColorPickerView(frame: container.bounds,
                                       screen: screen,
                                       baseImage: image,
                                       picker: self)
            view.autoresizingMask = [.width, .height]
            container.addSubview(view)
            window.contentView = container
            windows.append(window)
            window.orderFrontRegardless()
            if screen.frame.contains(mouse) { keyWindow = window }
        }

        (keyWindow ?? windows.first)?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func toggleFormat() {
        format = (format == .hex) ? .rgb : .hex
        NotificationCenter.default.post(name: ColorPicker.formatDidChange, object: self)
        refreshViews()
    }

    func update(color: NSColor?, point: CGPoint, pixelPoint: CGPoint) {
        lastColor = color
        lastPoint = point
        lastPixelPoint = pixelPoint
    }

    func close() {
        windows.forEach { $0.orderOut(nil); $0.close() }
        windows.removeAll()
        isActive = false
        RulerController.shared.resumeDecorations()
    }

    private func refreshViews() {
        for window in windows {
            window.contentView?.needsDisplay = true
        }
    }
}

final class ColorPickerWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

final class ColorPickerView: NSView {
    private let screen: NSScreen
    private let baseImage: CGImage
    private weak var picker: ColorPicker?
    private var mousePoint: CGPoint?
    private var color: NSColor?
    private var pixelPoint: CGPoint = .zero

    private let lensSize: CGFloat = 150

    init(frame: NSRect, screen: NSScreen, baseImage: CGImage, picker: ColorPicker) {
        self.screen = screen
        self.baseImage = baseImage
        self.picker = picker
        super.init(frame: frame)
        wantsLayer = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(
            rect: bounds,
            options: [.mouseMoved, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        ))
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .crosshair)
    }

    // MARK: - 绘制

    override func draw(_ dirtyRect: NSRect) {
        drawHint()
        guard let point = mousePoint, let picker else { return }
        drawLens(at: point, picker: picker)
    }

    private func drawHint() {
        let text = "点击复制颜色 · 按住 Shift 切 HEX/RGB · Esc 或右键关闭"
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

    private func drawLens(at point: CGPoint, picker: ColorPicker) {
        let scaleX = CGFloat(baseImage.width) / bounds.width
        let scaleY = CGFloat(baseImage.height) / bounds.height
        let pixelX = Int(clamp(point.x * scaleX, 0, CGFloat(baseImage.width - 1)))
        let pixelY = Int(clamp(point.y * scaleY, 0, CGFloat(baseImage.height - 1)))
        pixelPoint = CGPoint(x: pixelX, y: pixelY)

        let color = pixelColor(in: baseImage, at: point, viewSize: bounds.size)
        self.color = color
        picker.update(color: color, point: point, pixelPoint: pixelPoint)

        let radius = 9
        let sampleRect = CGRect(
            x: max(0, pixelX - radius),
            y: max(0, pixelY - radius),
            width: min(baseImage.width, 2 * radius + 1),
            height: min(baseImage.height, 2 * radius + 1)
        )
        guard let sample = baseImage.cropping(to: sampleRect) else { return }

        var lensOrigin = CGPoint(x: point.x + 24, y: point.y + 24)
        if lensOrigin.x + lensSize > bounds.width - 10 {
            lensOrigin.x = point.x - lensSize - 24
        }
        if lensOrigin.y + lensSize + 54 > bounds.height - 10 {
            lensOrigin.y = point.y - lensSize - 54
        }
        lensOrigin.x = clamp(lensOrigin.x, 10, bounds.width - lensSize - 10)
        lensOrigin.y = clamp(lensOrigin.y, 10, bounds.height - lensSize - 10)

        let lensRect = NSRect(x: lensOrigin.x, y: lensOrigin.y, width: lensSize, height: lensSize)

        // 放大镜底板
        NSColor.black.withAlphaComponent(0.88).setFill()
        NSBezierPath(roundedRect: lensRect.insetBy(dx: -5, dy: -5), xRadius: 9, yRadius: 9).fill()

        NSGraphicsContext.current?.imageInterpolation = .none
        let sampleRectForDraw = lensRect.insetBy(dx: 1, dy: 1)
        NSImage(cgImage: sample, size: sampleRectForDraw.size).draw(in: sampleRectForDraw)
        NSGraphicsContext.current?.imageInterpolation = .high

        let cells = CGFloat(max(1, min(sample.width, sample.height)))
        let cellSize = sampleRectForDraw.width / cells
        let centerX = sampleRectForDraw.minX + (CGFloat(pixelX - Int(sampleRect.minX))) * cellSize
        let centerY = sampleRectForDraw.minY + (CGFloat(pixelY - Int(sampleRect.minY))) * cellSize
        let centerRect = NSRect(x: centerX, y: centerY, width: cellSize, height: cellSize)
        NSColor.white.setStroke()
        let marker = NSBezierPath(rect: centerRect.insetBy(dx: -1.2, dy: -1.2))
        marker.lineWidth = 1.4
        marker.stroke()

        guard let color else { return }
        let valueText = picker.format.string(for: color)
        let coordinateText = "(\(pixelX), \(pixelY))"
        let valueAttributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .semibold),
            .foregroundColor: NSColor.white,
        ]
        let coordinateAttributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 10, weight: .regular),
            .foregroundColor: NSColor.white.withAlphaComponent(0.7),
        ]
        let valueSize = valueText.size(withAttributes: valueAttributes)
        let coordinateSize = coordinateText.size(withAttributes: coordinateAttributes)
        let boxWidth = max(valueSize.width, coordinateSize.width) + 16
        let boxHeight = valueSize.height + coordinateSize.height + 12
        let box = NSRect(
            x: lensRect.minX,
            y: lensRect.maxY + 7,
            width: boxWidth,
            height: boxHeight
        )
        NSColor.black.withAlphaComponent(0.88).setFill()
        NSBezierPath(roundedRect: box, xRadius: 7, yRadius: 7).fill()
        // 颜色小方块
        NSColor.white.withAlphaComponent(0.85).setStroke()
        color.setFill()
        let chip = NSRect(x: box.minX + 7, y: box.maxY - 24, width: 14, height: 14)
        NSBezierPath(roundedRect: chip, xRadius: 3, yRadius: 3).fill()
        NSBezierPath(roundedRect: chip, xRadius: 3, yRadius: 3).stroke()
        valueText.draw(at: CGPoint(x: box.minX + 27, y: box.minY + coordinateSize.height + 4), withAttributes: valueAttributes)
        coordinateText.draw(at: CGPoint(x: box.minX + 8, y: box.minY + 4), withAttributes: coordinateAttributes)
    }

    // MARK: - 事件

    override func mouseMoved(with event: NSEvent) {
        mousePoint = convert(event.locationInWindow, from: nil)
        needsDisplay = true
    }

    override func mouseEntered(with event: NSEvent) {
        mousePoint = convert(event.locationInWindow, from: nil)
        needsDisplay = true
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        mousePoint = point
        guard let color = pixelColor(in: baseImage, at: point, viewSize: bounds.size) else { return }
        let text = picker?.format.string(for: color) ?? hexString(from: color)
        if copyTextToPasteboard(text) {
            Toast.show("已复制 \(text)")
        }
        needsDisplay = true
    }

    override func rightMouseDown(with event: NSEvent) {
        picker?.close()
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 {
            picker?.close()
        }
    }

    override func flagsChanged(with event: NSEvent) {
        picker?.setFormat(event.modifierFlags.contains(.shift) ? .rgb : .hex)
        needsDisplay = true
    }
}

extension ColorPicker {
    /// 按住 Shift 时显示 RGB，松开恢复 HEX。
    func setFormat(_ newFormat: ColorFormat) {
        guard isActive, format != newFormat else { return }
        format = newFormat
    }
}
