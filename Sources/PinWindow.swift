//
//  PinWindow.swift
//  PinShot
//
//  钉图：无边框、置顶、可拖动、滚轮缩放、双击关闭。
//  钉图是普通屏幕窗口，所以之后任何一次截图都能把它截进去。
//

import Cocoa
import UniformTypeIdentifiers

final class PinWindow: NSWindow {
    let pinImage: CGImage
    let basePointSize: NSSize
    var zoom: CGFloat = 1

    init(image: CGImage, anchor: NSRect?) {
        self.pinImage = image
        let screen = anchor.flatMap { rect in
            NSScreen.screens.first { $0.frame.intersects(rect) }
        } ?? NSScreen.main
        let scale = max(screen?.backingScaleFactor ?? 2, 1)
        let size = NSSize(
            width: max(24, CGFloat(image.width) / scale),
            height: max(24, CGFloat(image.height) / scale)
        )
        self.basePointSize = size

        let origin: CGPoint
        if let anchor {
            origin = anchor.origin
        } else {
            let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
            origin = CGPoint(x: visible.midX - size.width / 2, y: visible.midY - size.height / 2)
        }

        super.init(
            contentRect: NSRect(origin: origin, size: size),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        level = .floating
        isReleasedWhenClosed = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        animationBehavior = .none
        isMovableByWindowBackground = false
        acceptsMouseMovedEvents = true

        let view = PinView(frame: NSRect(origin: .zero, size: size), image: image)
        view.pinWindow = self
        contentView = view
        makeFirstResponder(view)
    }

    override var canBecomeKey: Bool { true }

    func applyZoom() {
        let center = frame.center
        let newSize = NSSize(
            width: max(24, basePointSize.width * zoom),
            height: max(24, basePointSize.height * zoom)
        )
        setFrame(
            NSRect(
                x: center.x - newSize.width / 2,
                y: center.y - newSize.height / 2,
                width: newSize.width,
                height: newSize.height
            ),
            display: true
        )
    }
}

final class PinView: NSView {
    let image: CGImage
    weak var pinWindow: PinWindow?

    private var dragStartMouse: NSPoint = .zero
    private var dragStartOrigin: NSPoint = .zero
    private var isDragging = false

    init(frame: NSRect, image: CGImage) {
        self.image = image
        super.init(frame: frame)
        wantsLayer = true
        toolTip = "\(image.width) × \(image.height) 像素 · 拖动移动 · 滚轮缩放 · 双击关闭"
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var acceptsFirstResponder: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        let imageRect = bounds.insetBy(dx: 1, dy: 1)
        guard imageRect.width > 0, imageRect.height > 0 else { return }
        let clip = NSBezierPath(roundedRect: imageRect, xRadius: 3, yRadius: 3)
        clip.addClip()

        NSImage(cgImage: image, size: imageRect.size).draw(in: imageRect)

        NSColor.white.withAlphaComponent(0.30).setStroke()
        let border = NSBezierPath(
            roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5),
            xRadius: 3.5,
            yRadius: 3.5
        )
        border.lineWidth = 1
        border.stroke()
    }

    // MARK: - 拖动 / 双击

    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2 {
            window?.close()
            return
        }
        window?.makeKey()
        isDragging = false
        dragStartMouse = NSEvent.mouseLocation
        dragStartOrigin = window?.frame.origin ?? .zero
    }

    override func mouseDragged(with event: NSEvent) {
        guard let window else { return }
        let current = NSEvent.mouseLocation
        let deltaX = current.x - dragStartMouse.x
        let deltaY = current.y - dragStartMouse.y
        if abs(deltaX) > 1 || abs(deltaY) > 1 { isDragging = true }
        window.setFrameOrigin(NSPoint(x: dragStartOrigin.x + deltaX, y: dragStartOrigin.y + deltaY))
    }

    override func mouseUp(with event: NSEvent) {
        isDragging = false
    }

    // MARK: - 滚轮缩放

    override func scrollWheel(with event: NSEvent) {
        guard let pinWindow else { return }
        let delta = event.scrollingDeltaY
        guard delta != 0 else { return }
        let factor = 1 + delta * 0.02
        pinWindow.zoom = clamp(pinWindow.zoom * factor, 0.15, 8)
        pinWindow.applyZoom()
    }

    // MARK: - 键盘

    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 53: // Esc
            window?.close()
        case 36, 76: // Return
            copyImage()
        default:
            super.keyDown(with: event)
        }
    }

    // MARK: - 菜单

    override func menu(for event: NSEvent) -> NSMenu? {
        let menu = NSMenu()

        let copy = NSMenuItem(title: "复制图片", action: #selector(copyImage), keyEquivalent: "c")
        copy.target = self
        menu.addItem(copy)

        let save = NSMenuItem(title: "保存为 PNG…", action: #selector(saveImage), keyEquivalent: "s")
        save.target = self
        menu.addItem(save)

        let ocr = NSMenuItem(title: "提取文字", action: #selector(extractText), keyEquivalent: "o")
        ocr.target = self
        menu.addItem(ocr)

        menu.addItem(.separator())

        let reset = NSMenuItem(title: "缩放重置 100%", action: #selector(resetZoom), keyEquivalent: "0")
        reset.target = self
        menu.addItem(reset)

        let opacityMenu = NSMenu()
        for value in [1.0, 0.85, 0.7, 0.5] {
            let item = NSMenuItem(title: "\(Int(value * 100))%", action: #selector(setOpacity(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = value
            opacityMenu.addItem(item)
        }
        let opacityItem = NSMenuItem(title: "不透明度", action: nil, keyEquivalent: "")
        opacityItem.submenu = opacityMenu
        menu.addItem(opacityItem)

        menu.addItem(.separator())

        let close = NSMenuItem(title: "关闭", action: #selector(closePin), keyEquivalent: "")
        close.target = self
        menu.addItem(close)

        return menu
    }

    @objc private func copyImage() {
        if copyImageToPasteboard(image) {
            Toast.show("已复制钉图")
        }
    }

    @objc private func saveImage() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        panel.nameFieldStringValue = ImageFile.timestampedName()
        panel.canCreateDirectories = true
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            guard let data = pngData(from: self.image) else { return }
            do {
                try data.write(to: url)
                Toast.show("已保存到 \(url.path)")
            } catch {
                Toast.show("保存失败：\(error.localizedDescription)")
            }
        }
    }

    @objc private func extractText() {
        guard let frame = window?.frame else { return }
        OCRPanelController.shared.show(image: image, anchor: frame)
    }

    @objc private func resetZoom() {
        pinWindow?.zoom = 1
        pinWindow?.applyZoom()
    }

    @objc private func setOpacity(_ sender: NSMenuItem) {
        if let value = sender.representedObject as? Double {
            window?.alphaValue = value
        }
    }

    @objc private func closePin() {
        window?.close()
    }
}

final class PinController: NSObject, NSWindowDelegate {
    static let shared = PinController()

    private(set) var pins: [PinWindow] = []
    private var isHidden = false

    private override init() {
        super.init()
    }

    func pin(image: CGImage, at anchor: NSRect?) {
        let window = PinWindow(image: image, anchor: anchor)
        window.delegate = self
        window.alphaValue = Prefs.shared.pinOpacity
        pins.append(window)
        if isHidden {
            isHidden = false
        }
        window.orderFrontRegardless()
    }

    func toggleVisibility() {
        guard !pins.isEmpty else {
            Toast.show("还没有钉图")
            return
        }
        isHidden.toggle()
        for pin in pins {
            if isHidden {
                pin.orderOut(nil)
            } else {
                pin.orderFrontRegardless()
            }
        }
        Toast.show(isHidden ? "已隐藏全部钉图（⌘⇧H 恢复）" : "已显示全部钉图")
    }

    func closeAll() {
        pins.forEach { $0.orderOut(nil); $0.close() }
        pins.removeAll()
        isHidden = false
        Toast.show("已关闭全部钉图")
    }

    var count: Int { pins.count }

    func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? PinWindow else { return }
        pins.removeAll { $0 === window }
    }
}
