//
//  OCRPanel.swift
//  PinShot
//
//  取字结果面板：可编辑、可复制、表格按行近似保留。
//

import Cocoa

final class OCRPanelController: NSObject {
    static let shared = OCRPanelController()

    private var panel: NSPanel?
    private var textView: NSTextView?
    private var statusLabel: NSTextField?
    private var copyButton: NSButton?
    private var elapsed: TimeInterval = 0
    private var recognizedCount = 0

    private override init() {
        super.init()
    }

    func show(image: CGImage, anchor: NSRect) {
        let panel = ensurePanel()
        position(panel: panel, near: anchor)
        textView?.string = ""
        statusLabel?.stringValue = "正在识别…"
        copyButton?.isEnabled = false
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)

        let started = Date()
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let text = OCRService.shared.recognizeText(in: image)
            DispatchQueue.main.async {
                self?.present(text: text, elapsed: Date().timeIntervalSince(started))
            }
        }
    }

    private func present(text: String, elapsed: TimeInterval) {
        self.elapsed = elapsed
        recognizedCount = text.replacingOccurrences(of: "\n", with: "").count
        textView?.string = text
        if text.isEmpty {
            statusLabel?.stringValue = "没有识别到文字，试试重新框选"
            copyButton?.isEnabled = false
        } else {
            statusLabel?.stringValue = String(
                format: "识别完成 · %.2f 秒 · %d 字 · 可编辑后复制",
                elapsed, recognizedCount
            )
            copyButton?.isEnabled = true
        }
        textView?.scrollRangeToVisible(NSRange(location: 0, length: 0))
    }

    private func ensurePanel() -> NSPanel {
        if let panel { return panel }

        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 480, height: 400),
            styleMask: [.titled, .closable, .resizable, .utilityWindow, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        panel.title = "提取文字"
        panel.titlebarAppearsTransparent = false
        panel.isReleasedWhenClosed = false
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.minSize = NSSize(width: 360, height: 240)
        panel.level = .floating

        let content = NSView(frame: panel.contentView?.bounds ?? .zero)
        content.autoresizingMask = [.width, .height]
        panel.contentView = content

        let status = NSTextField(labelWithString: "正在识别…")
        status.font = NSFont.systemFont(ofSize: 12)
        status.textColor = .secondaryLabelColor
        status.frame = NSRect(x: 16, y: 364, width: 448, height: 18)
        status.autoresizingMask = [.width, .minYMargin]
        content.addSubview(status)

        let scroll = NSScrollView(frame: NSRect(x: 12, y: 52, width: 456, height: 306))
        scroll.autoresizingMask = [.width, .height]
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = false
        scroll.autohidesScrollers = true
        scroll.borderType = .noBorder
        scroll.drawsBackground = false

        let textView = NSTextView(frame: scroll.bounds)
        textView.isEditable = true
        textView.isSelectable = true
        textView.isRichText = false
        textView.font = NSFont.systemFont(ofSize: 13)
        textView.textContainerInset = NSSize(width: 8, height: 8)
        textView.autoresizingMask = [.width]
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.textContainer?.widthTracksTextView = true
        textView.textContainer?.containerSize = NSSize(width: scroll.bounds.width, height: .greatestFiniteMagnitude)
        textView.backgroundColor = .textBackgroundColor
        textView.drawsBackground = true
        scroll.documentView = textView
        content.addSubview(scroll)

        let copy = NSButton(title: "复制全部", target: self, action: #selector(copyAll))
        copy.bezelStyle = .rounded
        copy.frame = NSRect(x: 12, y: 14, width: 96, height: 28)
        copy.autoresizingMask = [.maxXMargin, .maxYMargin]
        copy.isEnabled = false
        content.addSubview(copy)

        let copyAndClose = NSButton(title: "复制并关闭", target: self, action: #selector(copyAndClose))
        copyAndClose.bezelStyle = .rounded
        copyAndClose.frame = NSRect(x: 116, y: 14, width: 108, height: 28)
        copyAndClose.autoresizingMask = [.maxXMargin, .maxYMargin]
        content.addSubview(copyAndClose)

        let close = NSButton(title: "关闭", target: self, action: #selector(closePanel))
        close.bezelStyle = .rounded
        close.frame = NSRect(x: 372, y: 14, width: 96, height: 28)
        close.autoresizingMask = [.minXMargin, .maxYMargin]
        content.addSubview(close)

        self.panel = panel
        self.textView = textView
        self.statusLabel = status
        self.copyButton = copy
        return panel
    }

    private func position(panel: NSPanel, near anchor: NSRect) {
        let screen = NSScreen.screens.first { $0.frame.intersects(anchor) } ?? NSScreen.main
        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let size = panel.frame.size
        var origin = CGPoint(x: anchor.maxX + 18, y: anchor.maxY - size.height)
        if origin.x + size.width > visible.maxX - 8 {
            origin.x = anchor.minX - size.width - 18
        }
        if origin.x < visible.minX + 8 {
            origin.x = visible.midX - size.width / 2
        }
        origin.y = clamp(origin.y, visible.minY + 8, visible.maxY - size.height - 8)
        panel.setFrameOrigin(origin)
    }

    @objc private func copyAll() {
        guard let textView else { return }
        if copyTextToPasteboard(textView.string) {
            Toast.show("已复制 \(textView.string.count) 个字符")
        }
    }

    @objc private func copyAndClose() {
        copyAll()
        closePanel()
    }

    @objc private func closePanel() {
        panel?.orderOut(nil)
    }
}
