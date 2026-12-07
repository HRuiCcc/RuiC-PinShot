//
//  CaptureToolbar.swift
//  PinShot
//
//  选区下方的浮动工具条。
//

import Cocoa

func tintedSymbol(_ name: String, size: CGFloat = 17, color: NSColor, weight: NSFont.Weight = .medium) -> NSImage? {
    guard let base = NSImage(systemSymbolName: name, accessibilityDescription: name) else { return nil }
    let config = NSImage.SymbolConfiguration(pointSize: size, weight: weight)
    guard let symbol = base.withSymbolConfiguration(config) else { return nil }
    return NSImage(size: NSSize(width: size + 2, height: size + 2), flipped: false) { rect in
        symbol.draw(in: rect)
        color.set()
        rect.fill(using: .sourceAtop)
        return true
    }
}

final class ToolButton: NSView {
    let symbolName: String
    let labelText: String
    var onClick: (() -> Void)?

    var isActive: Bool = false { didSet { needsDisplay = true } }
    var tint: NSColor = .white { didSet { needsDisplay = true } }
    var isEnabled: Bool = true {
        didSet {
            alphaValue = isEnabled ? 1 : 0.35
            needsDisplay = true
        }
    }

    private var isHovered = false { didSet { needsDisplay = true } }

    init(symbol: String, tooltip: String, onClick: @escaping () -> Void) {
        self.symbolName = symbol
        self.labelText = tooltip
        self.onClick = onClick
        super.init(frame: .zero)
        self.toolTip = tooltip
        wantsLayer = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        let background = NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: 6, yRadius: 6)
        if isActive {
            NSColor.controlAccentColor.withAlphaComponent(0.55).setFill()
            background.fill()
        } else if isHovered && isEnabled {
            NSColor.white.withAlphaComponent(0.13).setFill()
            background.fill()
        }
        guard let icon = tintedSymbol(symbolName, size: 16, color: tint) else {
            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 11, weight: .semibold),
                .foregroundColor: NSColor.white,
            ]
            let size = labelText.size(withAttributes: attrs)
            labelText.draw(at: NSPoint(x: (bounds.width - size.width) / 2, y: (bounds.height - size.height) / 2),
                           withAttributes: attrs)
            return
        }
        let iconSize = NSSize(width: 18, height: 18)
        icon.draw(in: NSRect(x: (bounds.width - iconSize.width) / 2,
                             y: (bounds.height - iconSize.height) / 2,
                             width: iconSize.width,
                             height: iconSize.height))
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        ))
    }

    override func mouseEntered(with event: NSEvent) { isHovered = true }
    override func mouseExited(with event: NSEvent) { isHovered = false }

    override func mouseDown(with event: NSEvent) {
        guard isEnabled else { return }
        onClick?()
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .pointingHand)
    }
}

final class CaptureToolbar: NSView {
    weak var overlay: CaptureOverlayView?

    private(set) var preferredSize: NSSize = .zero
    private var buttons: [ToolButton] = []
    private var separator: NSView!
    private var colorButton: ToolButton?
    private var undoButton: ToolButton?
    private var toolButtons: [(CaptureTool, ToolButton)] = []

    init(overlay: CaptureOverlayView) {
        self.overlay = overlay
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.withAlphaComponent(0.80).cgColor
        layer?.cornerRadius = 10
        layer?.borderWidth = 0.5
        layer?.borderColor = NSColor.white.withAlphaComponent(0.18).cgColor
        layer?.masksToBounds = false
        layer?.shadowColor = NSColor.black.cgColor
        layer?.shadowOpacity = 0.35
        layer?.shadowRadius = 10
        layer?.shadowOffset = CGSize(width: 0, height: -2)

        buildButtons()
        layoutButtons()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var isFlipped: Bool { true }

    private func buildButtons() {
        let specs: [(String, String, () -> Void)] = [
            ("doc.on.doc", "复制  ⏎", { [weak self] in self?.overlay?.finish(.copy) }),
            ("square.and.arrow.down", "保存  ⌘S", { [weak self] in self?.overlay?.finish(.save) }),
            ("pin.fill", "钉在桌面  ⌘T", { [weak self] in self?.overlay?.finish(.pin) }),
            ("text.viewfinder", "提取文字  ⌘O", { [weak self] in self?.overlay?.finish(.ocr) }),
            ("arrow.down.to.line", "滚动长截图  ⌘L", { [weak self] in self?.overlay?.startScrollCapture() }),
            ("record.circle", "录制选区  ⌘R", { [weak self] in self?.overlay?.startRecording() }),
        ]
        for (symbol, tooltip, action) in specs {
            let button = ToolButton(symbol: symbol, tooltip: tooltip, onClick: action)
            addSubview(button)
            buttons.append(button)
        }

        separator = NSView()
        separator.wantsLayer = true
        separator.layer?.backgroundColor = NSColor.white.withAlphaComponent(0.16).cgColor
        addSubview(separator)

        let annotationSpecs: [(String, String, CaptureTool)] = [
            ("rectangle", "矩形", .rectangle),
            ("circle", "椭圆", .ellipse),
            ("arrow.up.right", "箭头", .arrow),
            ("textformat", "文字", .text),
            ("lock.rectangle.on.rectangle", "马赛克", .mosaic),
        ]
        for (symbol, tooltip, captureTool) in annotationSpecs {
            let button = ToolButton(symbol: symbol, tooltip: tooltip) { [weak self] in
                self?.overlay?.selectTool(captureTool)
            }
            addSubview(button)
            buttons.append(button)
            toolButtons.append((captureTool, button))
        }

        let undo = ToolButton(symbol: "arrow.uturn.backward", tooltip: "撤销  ⌘Z", onClick: { [weak self] in
            self?.overlay?.undoLastAnnotation()
        })
        addSubview(undo)
        buttons.append(undo)
        undoButton = undo

        let color = ToolButton(symbol: "circle.fill", tooltip: "换颜色", onClick: { [weak self] in
            self?.overlay?.cycleAnnotationColor()
        })
        color.tint = AnnotationPalette.colors[0]
        addSubview(color)
        buttons.append(color)
        colorButton = color

        let cancel = ToolButton(symbol: "xmark", tooltip: "取消  Esc", onClick: { [weak self] in
            self?.overlay?.cancelCapture()
        })
        addSubview(cancel)
        buttons.append(cancel)
    }

    private func layoutButtons() {
        let buttonSize: CGFloat = 30
        let gap: CGFloat = 2
        let padding: CGFloat = 6
        let separatorWidth: CGFloat = 9

        var x = padding
        for (index, button) in buttons.enumerated() {
            if index == 6 {
                separator.frame = NSRect(x: x + 3, y: 11, width: 1, height: 20)
                x += separatorWidth
            }
            button.frame = NSRect(x: x, y: (42 - buttonSize) / 2, width: buttonSize, height: buttonSize)
            x += buttonSize + gap
        }
        let width = x - gap + padding
        preferredSize = NSSize(width: width, height: 42)
        frame.size = preferredSize
    }

    func refresh(tool: CaptureTool, color: NSColor, undoEnabled: Bool) {
        for (candidate, button) in toolButtons {
            button.isActive = (tool == candidate)
        }
        colorButton?.tint = color
        undoButton?.isEnabled = undoEnabled
    }

    func position(below selection: CGRect, in bounds: CGRect) {
        var x = selection.midX - preferredSize.width / 2
        var y = selection.maxY + 10
        if y + preferredSize.height > bounds.maxY - 8 {
            y = selection.minY - preferredSize.height - 10
        }
        x = clamp(x, 8, max(8, bounds.maxX - preferredSize.width - 8))
        y = clamp(y, 8, max(8, bounds.maxY - preferredSize.height - 8))
        frame = NSRect(x: x, y: y, width: preferredSize.width, height: preferredSize.height)
    }
}
