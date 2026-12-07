//
//  ScrollCapture.swift
//  PinShot
//
//  滚动长截图：框好区域后自己滚动页面，程序自动识别滚动位移并把新增部分接到长图上。
//  可选「自动滚动」会用 CGEvent 发滚轮事件（需要辅助功能权限）。
//

import Cocoa
import ApplicationServices

// MARK: - 灰度缩略帧与位移匹配

struct GrayFrame {
    let width: Int
    let height: Int
    let pixels: [UInt8]
}

enum ScrollMatcher {
    static func grayFrame(from image: CGImage, targetWidth: Int = 200) -> GrayFrame? {
        let width = max(16, targetWidth)
        let height = max(16, Int(CGFloat(image.height) * CGFloat(width) / CGFloat(image.width)))
        let capacity = width * height
        let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: capacity)
        defer { buffer.deallocate() }

        guard let context = CGContext(
            data: buffer,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width,
            space: CGColorSpaceCreateDeviceGray(),
            bitmapInfo: CGImageAlphaInfo.none.rawValue
        ) else { return nil }
        context.interpolationQuality = .low
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        let pixels = Array(UnsafeBufferPointer(start: buffer, count: capacity))
        return GrayFrame(width: width, height: height, pixels: pixels)
    }

    /// 返回 current 相对 previous 向下滚动的缩略图行数；nil 表示没有滚动或匹配失败。
    static func verticalOffset(previous: GrayFrame, current: GrayFrame) -> Int? {
        let width = min(previous.width, current.width)
        let height = min(previous.height, current.height)
        let sampleRows = max(24, height / 4)
        let maxOffset = height - sampleRows
        guard maxOffset > 4 else { return nil }

        var bestOffset = 0
        var bestScore = Double.greatestFiniteMagnitude
        var secondBest = Double.greatestFiniteMagnitude
        var offset = 0
        while offset <= maxOffset {
            var sum = 0
            var count = 0
            var y = 0
            while y < sampleRows {
                let previousRow = y + offset
                let currentRow = y
                let previousBase = previousRow * previous.width
                let currentBase = currentRow * current.width
                var x = 0
                while x < width {
                    sum += abs(Int(previous.pixels[previousBase + x]) - Int(current.pixels[currentBase + x]))
                    count += 1
                    x += 2
                }
                y += 2
            }
            if count > 0 {
                let score = Double(sum) / Double(count)
                if score < bestScore {
                    secondBest = bestScore
                    bestScore = score
                    bestOffset = offset
                } else if score < secondBest {
                    secondBest = score
                }
            }
            offset += 2
        }
        guard bestOffset > 0 else { return nil }
        guard bestScore < 14 else { return nil }
        // 太接近次优说明画面里没有可识别的唯一纹理，宁可跳过。
        guard secondBest > bestScore + 1.5 else { return nil }
        return bestOffset
    }
}

// MARK: - 拼图器

final class ScrollStitcher {
    let width: Int
    let maxHeight: Int
    private let context: CGContext
    private(set) var filledHeight = 0
    private(set) var hitLimit = false

    init?(width: Int, maxHeight: Int) {
        guard width > 0, maxHeight > width else { return nil }
        self.width = width
        self.maxHeight = maxHeight
        guard let context = CGContext(
            data: nil,
            width: width,
            height: maxHeight,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        self.context = context
    }

    func appendInitial(_ image: CGImage) -> Bool {
        guard filledHeight == 0 else { return false }
        let height = min(image.height, maxHeight)
        context.draw(image, in: CGRect(x: 0, y: maxHeight - height, width: width, height: height))
        filledHeight = height
        return true
    }

    /// 把当前帧的末尾 rows 行接到长图底部。
    func appendBottom(of image: CGImage, rows: Int) -> Bool {
        guard rows > 0 else { return false }
        let clampedRows = min(rows, image.height, maxHeight - filledHeight)
        guard clampedRows > 0 else {
            hitLimit = true
            return false
        }
        let cropRect = CGRect(x: 0, y: image.height - clampedRows, width: image.width, height: clampedRows)
        guard let bottom = image.cropping(to: cropRect) else { return false }
        context.draw(
            bottom,
            in: CGRect(x: 0, y: maxHeight - filledHeight - clampedRows, width: width, height: clampedRows)
        )
        filledHeight += clampedRows
        return true
    }

    func result() -> CGImage? {
        guard filledHeight > 0 else { return nil }
        let rect = CGRect(x: 0, y: maxHeight - filledHeight, width: width, height: filledHeight)
        return context.makeImage()?.cropping(to: rect)
    }
}

// MARK: - 运行器

final class ScrollCaptureRunner {
    static let shared = ScrollCaptureRunner()

    private var screen: NSScreen?
    private var displayID: CGDirectDisplayID = 0
    private var pixelRect: CGRect = .zero
    private var stitcher: ScrollStitcher?
    private var previousFrame: GrayFrame?
    private var lastFullFrame: CGImage?
    private var timer: Timer?
    private var isCapturing = false
    private var isRunning = false
    private var isAutoScrolling = false
    private var autoScrollTimer: Timer?
    private var controlBar: ScrollControlBar?
    private var anchor: NSRect = .zero
    private var frameCount = 0
    private var skipCount = 0

    private init() {}

    func start(screen: NSScreen, pixelRect: CGRect, firstFrame: CGImage, anchor: NSRect) {
        guard !isRunning else { return }
        let width = Int(pixelRect.width)
        let maxHeight = min(20000, max(firstFrame.height + 200, 16000))
        guard let stitcher = ScrollStitcher(width: width, maxHeight: maxHeight),
              stitcher.appendInitial(firstFrame) else {
            Toast.show("滚动截图初始化失败")
            return
        }

        self.screen = screen
        self.pixelRect = pixelRect
        self.anchor = anchor
        self.stitcher = stitcher
        self.lastFullFrame = firstFrame
        self.previousFrame = ScrollMatcher.grayFrame(from: firstFrame)
        self.frameCount = 1
        self.skipCount = 0
        self.isRunning = true

        if let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber,
           let id = CGDirectDisplayID(exactly: number.uint32Value) {
            displayID = id
        }

        let bar = ScrollControlBar(anchor: anchor)
        bar.onFinish = { [weak self] in self?.finish() }
        bar.onCancel = { [weak self] in self?.cancel() }
        bar.onToggleAutoScroll = { [weak self] in self?.toggleAutoScroll() }
        controlBar = bar
        updateStatus()
        bar.orderFrontRegardless()

        let timer = Timer(timeInterval: 0.45, repeats: true) { [weak self] _ in
            self?.captureNextFrame()
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer

        Toast.show("已进入滚动截图：滚动页面，新增部分会自动接上", duration: 3)
    }

    private func captureNextFrame() {
        guard isRunning, !isCapturing else { return }
        isCapturing = true
        Task {
            do {
                let image = try await ScreenCapturer.shared.captureDisplay(id: displayID)
                await MainActor.run {
                    self.process(image: image)
                    self.isCapturing = false
                }
            } catch {
                await MainActor.run {
                    self.isCapturing = false
                    self.skipCount += 1
                    if self.skipCount > 6 {
                        self.updateStatus()
                    }
                }
            }
        }
    }

    private func process(image: CGImage) {
        guard isRunning, let stitcher else { return }
        guard let cropped = image.cropping(to: pixelRect) else { return }
        lastFullFrame = cropped
        guard let current = ScrollMatcher.grayFrame(from: cropped) else { return }

        defer { previousFrame = current }

        guard let previous = previousFrame else { return }
        guard let thumbnailOffset = ScrollMatcher.verticalOffset(previous: previous, current: current) else {
            return
        }
        let ratio = CGFloat(cropped.height) / CGFloat(max(1, current.height))
        let rows = Int((CGFloat(thumbnailOffset) * ratio).rounded())
        guard rows > 2 else { return }
        if stitcher.appendBottom(of: cropped, rows: rows) {
            frameCount += 1
            skipCount = 0
        }
        updateStatus()
    }

    private func updateStatus() {
        guard let stitcher else { return }
        var text = "已接 \(frameCount) 段 · 高度 \(stitcher.filledHeight) px"
        if stitcher.hitLimit {
            text += " · 已达上限"
        }
        if skipCount > 3 {
            text += " · 未识别到滚动"
        }
        controlBar?.updateStatus(text)
    }

    private func toggleAutoScroll() {
        guard !isAutoScrolling else {
            stopAutoScroll()
            controlBar?.setAutoScroll(false)
            return
        }
        guard AXIsProcessTrusted() else {
            let alert = NSAlert()
            alert.messageText = "自动滚动需要「辅助功能」权限"
            alert.informativeText = "手动滚动页面同样可以拼接。若想让程序自己滚动，请在「系统设置 → 隐私与安全性 → 辅助功能」里勾选 PinShot。"
            alert.addButton(withTitle: "打开系统设置")
            alert.addButton(withTitle: "手动滚动")
            if alert.runModal() == .alertFirstButtonReturn {
                NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
            }
            return
        }
        startAutoScroll()
        controlBar?.setAutoScroll(true)
    }

    private func startAutoScroll() {
        guard let screen, let timer = timer else { return }
        isAutoScrolling = true
        _ = timer
        let scrollTimer = Timer(timeInterval: 0.9, repeats: true) { [weak self] _ in
            self?.sendScrollEvent()
        }
        RunLoop.main.add(scrollTimer, forMode: .common)
        autoScrollTimer = scrollTimer
        sendScrollEvent()
        _ = screen
    }

    private func stopAutoScroll() {
        autoScrollTimer?.invalidate()
        autoScrollTimer = nil
        isAutoScrolling = false
    }

    private func sendScrollEvent() {
        guard let screen else { return }
        let cocoaCenter = CGPoint(x: anchor.midX, y: anchor.midY)
        let cgPoint = CGPoint(x: cocoaCenter.x, y: screen.frame.maxY - (cocoaCenter.y - screen.frame.minY))
        guard let event = CGEvent(
            scrollWheelEvent2Source: nil,
            units: .pixel,
            wheelCount: 1,
            wheel1: -220,
            wheel2: 0,
            wheel3: 0
        ) else { return }
        event.location = cgPoint
        event.post(tap: .cghidEventTap)
    }

    private func finish() {
        guard isRunning, let stitcher else { return }
        let image = stitcher.result()
        stopAutoScroll()
        stopCapture()
        guard let image else {
            Toast.show("没有可保存的长图")
            return
        }
        ScrollResultWindowController.shared.show(image: image)
    }

    private func cancel() {
        stopAutoScroll()
        stopCapture()
        Toast.show("已取消滚动截图")
    }

    private func stopCapture() {
        isRunning = false
        timer?.invalidate()
        timer = nil
        isCapturing = false
        controlBar?.orderOut(nil)
        controlBar?.close()
        controlBar = nil
        stitcher = nil
        previousFrame = nil
        lastFullFrame = nil
    }

    var isActive: Bool { isRunning }
}

// MARK: - 滚动控制条

final class ScrollControlBar: NSPanel {
    var onFinish: (() -> Void)?
    var onCancel: (() -> Void)?
    var onToggleAutoScroll: (() -> Void)?

    private var statusLabel: NSTextField?
    private var autoButton: NSButton?

    init(anchor: NSRect) {
        let size = NSSize(width: 460, height: 46)
        var origin = NSPoint(x: anchor.midX - size.width / 2, y: anchor.minY - size.height - 14)
        let screen = NSScreen.screens.first { $0.frame.intersects(anchor) } ?? NSScreen.main
        if let visible = screen?.visibleFrame, origin.y < visible.minY + 8 {
            origin.y = anchor.maxY + 14
        }
        super.init(
            contentRect: NSRect(origin: origin, size: size),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        level = .floating
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        isFloatingPanel = true
        hidesOnDeactivate = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        isReleasedWhenClosed = false

        let content = NSView(frame: NSRect(origin: .zero, size: size))
        content.wantsLayer = true
        content.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.84).cgColor
        content.layer?.cornerRadius = 12
        content.layer?.borderWidth = 0.5
        content.layer?.borderColor = NSColor.white.withAlphaComponent(0.16).cgColor

        let label = NSTextField(labelWithString: "已接 1 段")
        label.font = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium)
        label.textColor = NSColor.white.withAlphaComponent(0.9)
        label.frame = NSRect(x: 14, y: 14, width: 200, height: 18)
        content.addSubview(label)
        statusLabel = label

        let auto = NSButton(title: "自动滚动", target: self, action: #selector(toggleAuto))
        auto.bezelStyle = .inline
        auto.font = NSFont.systemFont(ofSize: 11)
        auto.frame = NSRect(x: 214, y: 10, width: 82, height: 24)
        content.addSubview(auto)
        autoButton = auto

        let finish = NSButton(title: "完成", target: self, action: #selector(finishTapped))
        finish.bezelStyle = .rounded
        finish.controlSize = .small
        finish.keyEquivalent = "\r"
        finish.frame = NSRect(x: 304, y: 8, width: 66, height: 28)
        content.addSubview(finish)

        let cancel = NSButton(title: "取消", target: self, action: #selector(cancelTapped))
        cancel.bezelStyle = .rounded
        cancel.controlSize = .small
        cancel.frame = NSRect(x: 378, y: 8, width: 66, height: 28)
        content.addSubview(cancel)

        contentView = content
    }

    override var canBecomeKey: Bool { true }

    func updateStatus(_ text: String) {
        statusLabel?.stringValue = text
    }

    func setAutoScroll(_ enabled: Bool) {
        autoButton?.state = enabled ? .on : .off
        autoButton?.title = enabled ? "滚动中…" : "自动滚动"
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 {
            onCancel?()
        }
    }

    @objc private func toggleAuto() { onToggleAutoScroll?() }
    @objc private func finishTapped() { onFinish?() }
    @objc private func cancelTapped() { onCancel?() }
}

// MARK: - 结果窗口

final class ScrollResultWindowController: NSObject {
    static let shared = ScrollResultWindowController()

    private var window: NSWindow?
    private var currentImage: CGImage?
    private var imageView: NSImageView?

    private override init() { super.init() }

    func show(image: CGImage) {
        currentImage = image
        let size = NSSize(width: 760, height: 600)
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "滚动截图 · \(image.width) × \(image.height) px"
        window.isReleasedWhenClosed = false
        window.center()

        let content = NSView(frame: NSRect(origin: .zero, size: size))
        window.contentView = content

        let scroll = NSScrollView(frame: NSRect(x: 0, y: 48, width: size.width, height: size.height - 48))
        scroll.autoresizingMask = [.width, .height]
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = true
        scroll.drawsBackground = true
        scroll.backgroundColor = .windowBackgroundColor

        let imageView = NSImageView(frame: NSRect(origin: .zero, size: size))
        imageView.imageScaling = .scaleProportionallyUpOrDown
        imageView.image = NSImage(cgImage: image, size: NSSize(width: image.width / 2, height: image.height / 2))
        imageView.frame = NSRect(x: 0, y: 0, width: max(320, image.width / 2), height: max(200, image.height / 2))
        scroll.documentView = imageView
        content.addSubview(scroll)
        self.imageView = imageView

        let copy = NSButton(title: "复制", target: self, action: #selector(copyImage))
        copy.bezelStyle = .rounded
        copy.frame = NSRect(x: 16, y: 10, width: 84, height: 28)
        content.addSubview(copy)

        let save = NSButton(title: "保存 PNG", target: self, action: #selector(saveImage))
        save.bezelStyle = .rounded
        save.frame = NSRect(x: 108, y: 10, width: 96, height: 28)
        content.addSubview(save)

        let ocr = NSButton(title: "提取文字", target: self, action: #selector(extractText))
        ocr.bezelStyle = .rounded
        ocr.frame = NSRect(x: 212, y: 10, width: 96, height: 28)
        content.addSubview(ocr)

        let pin = NSButton(title: "钉图", target: self, action: #selector(pinImage))
        pin.bezelStyle = .rounded
        pin.frame = NSRect(x: 316, y: 10, width: 84, height: 28)
        content.addSubview(pin)

        let close = NSButton(title: "关闭", target: self, action: #selector(closeWindow))
        close.bezelStyle = .rounded
        close.frame = NSRect(x: size.width - 100, y: 10, width: 84, height: 28)
        close.autoresizingMask = [.minXMargin]
        content.addSubview(close)

        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        self.window = window
        Toast.show("已生成长图 \(image.width) × \(image.height) px")
    }

    @objc private func copyImage() {
        guard let currentImage else { return }
        if copyImageToPasteboard(currentImage) { Toast.show("长图已复制") }
    }

    @objc private func saveImage() {
        guard let currentImage else { return }
        do {
            let url = try ImageFile.save(currentImage, to: Prefs.shared.saveDirectory, name: "Scroll_\(ImageFile.timestampedName())")
            Toast.show("已保存到 \(url.path)")
        } catch {
            Toast.show("保存失败：\(error.localizedDescription)")
        }
    }

    @objc private func extractText() {
        guard let currentImage, let window else { return }
        OCRPanelController.shared.show(image: currentImage, anchor: window.frame)
    }

    @objc private func pinImage() {
        guard let currentImage else { return }
        PinController.shared.pin(image: currentImage, at: nil)
        Toast.show("长图已钉在桌面")
    }

    @objc private func closeWindow() {
        window?.orderOut(nil)
    }
}
