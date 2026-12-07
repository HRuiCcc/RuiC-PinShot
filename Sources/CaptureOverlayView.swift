//
//  CaptureOverlayView.swift
//  PinShot
//
//  全屏冻结画面 + 选区 + 标注 + 十字线 + 窗口拾取。
//

import Cocoa

enum CaptureTool: Equatable {
    case none
    case rectangle
    case ellipse
    case arrow
    case text
    case mosaic
}

final class CaptureOverlayView: NSView, NSTextFieldDelegate {
    private enum DragMode {
        case none
        case creating
        case moving
        case resizing(ResizeHandle)
        case drawing
    }

    private enum ResizeHandle {
        case topLeft, top, topRight, left, right, bottomLeft, bottom, bottomRight
    }

    private enum Phase {
        case idle
        case selecting
        case selected
    }

    // MARK: - 数据

    let screen: NSScreen
    let baseImage: CGImage
    private weak var session: CaptureSession?

    private var phase: Phase = .idle
    private var selection: CGRect = .zero
    private var dragMode: DragMode = .none
    private var dragStart: CGPoint = .zero
    private var baseSelection: CGRect = .zero
    private var mousePoint: CGPoint?
    private var candidateRects: [CGRect] = []
    private var candidateIndex = 0
    private var candidatesAtMouseDown: [CGRect] = []
    private var lastScrollSwitch: TimeInterval = 0

    private var annotations: [Annotation] = []
    private var currentAnnotation: Annotation?
    private var tool: CaptureTool = .none
    private var colorIndex = 0
    private var annotationColor: NSColor { AnnotationPalette.colors[colorIndex] }
    private var editingField: NSTextField?

    private var toolbar: CaptureToolbar?
    private var pixelatedPreview: CGImage?

    private var backingScale: CGFloat { window?.backingScaleFactor ?? 2 }

    // MARK: - 初始化

    init(frame: NSRect, screen: NSScreen, baseImage: CGImage, session: CaptureSession) {
        self.screen = screen
        self.baseImage = baseImage
        self.session = session
        super.init(frame: frame)
        wantsLayer = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(
            rect: bounds,
            options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        ))
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .crosshair)
    }

    // MARK: - 绘制

    override func draw(_ dirtyRect: NSRect) {
        let hasSelection = phase != .idle && selection.width > 0.5 && selection.height > 0.5

        if let context = NSGraphicsContext.current?.cgContext {
            context.setShouldAntialias(true)
        }

        // 1. 暗色遮罩（选区挖空）
        let dim = NSBezierPath(rect: bounds)
        if hasSelection {
            dim.append(NSBezierPath(rect: selection))
            dim.windingRule = .evenOdd
        }
        NSColor.black.withAlphaComponent(0.46).setFill()
        dim.fill()

        // 2. 窗口候选高亮
        if !hasSelection && !candidateRects.isEmpty && candidateIndex < candidateRects.count {
            let rect = candidateRects[candidateIndex]
            NSColor.controlAccentColor.withAlphaComponent(0.18).setFill()
            NSBezierPath(rect: rect).fill()
            NSColor.controlAccentColor.withAlphaComponent(0.85).setStroke()
            let border = NSBezierPath(rect: rect.insetBy(dx: 0.5, dy: 0.5))
            border.lineWidth = 1.5
            border.stroke()
        }

        // 3. 标注（先画，选区框压在它上面）
        for annotation in annotations {
            AnnotationRenderer.draw(annotation, flipHeight: nil, scale: 1, canvasRect: bounds, pixelated: pixelatedImageIfNeeded())
        }
        if let current = currentAnnotation {
            AnnotationRenderer.draw(current, flipHeight: nil, scale: 1, canvasRect: bounds, pixelated: pixelatedImageIfNeeded())
        }

        // 4. 选区边框与手柄
        if hasSelection {
            NSColor.white.withAlphaComponent(0.92).setStroke()
            let border = NSBezierPath(rect: selection.insetBy(dx: 0.5, dy: 0.5))
            border.lineWidth = 1
            border.stroke()
            drawHandles()
            drawSizeLabel()
        }

        // 5. 十字线
        if let point = mousePoint, phase != .selected || tool != .none {
            NSColor.white.withAlphaComponent(0.55).setStroke()
            let crosshair = NSBezierPath()
            crosshair.move(to: CGPoint(x: 0, y: point.y))
            crosshair.line(to: CGPoint(x: bounds.width, y: point.y))
            crosshair.move(to: CGPoint(x: point.x, y: 0))
            crosshair.line(to: CGPoint(x: point.x, y: bounds.height))
            crosshair.lineWidth = 0.5
            crosshair.stroke()
        }

        // 6. 等待提示
        if phase == .idle {
            drawHint()
        }
    }

    private func drawHandles() {
        let handles: [CGPoint] = [
            CGPoint(x: selection.minX, y: selection.minY),
            CGPoint(x: selection.midX, y: selection.minY),
            CGPoint(x: selection.maxX, y: selection.minY),
            CGPoint(x: selection.minX, y: selection.midY),
            CGPoint(x: selection.maxX, y: selection.midY),
            CGPoint(x: selection.minX, y: selection.maxY),
            CGPoint(x: selection.midX, y: selection.maxY),
            CGPoint(x: selection.maxX, y: selection.maxY),
        ]
        NSColor.white.setFill()
        for point in handles {
            let rect = NSRect(x: point.x - 3, y: point.y - 3, width: 6, height: 6)
            NSBezierPath(rect: rect).fill()
            NSColor.black.withAlphaComponent(0.5).setStroke()
            let border = NSBezierPath(rect: rect)
            border.lineWidth = 0.5
            border.stroke()
            NSColor.white.setFill()
        }
    }

    private func drawSizeLabel() {
        let factor = CGFloat(baseImage.width) / max(bounds.width, 1)
        let pixelWidth = Int((selection.width * factor).rounded())
        let pixelHeight = Int((selection.height * factor).rounded())
        let text = "\(pixelWidth) × \(pixelHeight)"
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .semibold),
            .foregroundColor: NSColor.white,
        ]
        let size = text.size(withAttributes: attributes)
        var origin = CGPoint(x: selection.minX, y: selection.minY - size.height - 8)
        if origin.y < 2 {
            origin.y = selection.minY + 8
        }
        let background = NSRect(x: origin.x - 6, y: origin.y - 4, width: size.width + 12, height: size.height + 8)
        NSColor.black.withAlphaComponent(0.72).setFill()
        NSBezierPath(roundedRect: background, xRadius: 4, yRadius: 4).fill()
        text.draw(at: origin, withAttributes: attributes)
    }

    private func drawHint() {
        let text = "拖动框选 · 单击选窗口 · 滚轮切换窗口 · Esc 取消"
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 12, weight: .medium),
            .foregroundColor: NSColor.white.withAlphaComponent(0.92),
        ]
        let size = text.size(withAttributes: attributes)
        let rect = NSRect(x: bounds.midX - size.width / 2 - 14,
                          y: 28,
                          width: size.width + 28,
                          height: size.height + 14)
        NSColor.black.withAlphaComponent(0.55).setFill()
        NSBezierPath(roundedRect: rect, xRadius: rect.height / 2, yRadius: rect.height / 2).fill()
        text.draw(at: CGPoint(x: rect.minX + 14, y: rect.minY + 7), withAttributes: attributes)
    }

    private func pixelatedImageIfNeeded() -> CGImage? {
        let needsMosaic = annotations.contains {
            if case .mosaic = $0.kind { return true }
            return false
        } || {
            if let current = currentAnnotation, case .mosaic = current.kind { return true }
            return false
        }()
        guard needsMosaic else { return nil }
        if let cached = pixelatedPreview { return cached }
        let image = ImageEffects.pixelated(baseImage, blockSize: 14 * backingScale)
        pixelatedPreview = image
        return image
    }

    // MARK: - 鼠标

    override func otherMouseDown(with event: NSEvent) {
        if event.buttonNumber == 2, phase == .selected {
            finish(.pin)
        }
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeKey()
        let point = convert(event.locationInWindow, from: nil)
        mousePoint = point

        if editingField != nil, let field = editingField, !field.frame.contains(point) {
            commitTextEntry()
        }

        switch phase {
        case .idle:
            beginSelection(at: point)

        case .selected:
            if let handle = resizeHandle(at: point) {
                dragMode = .resizing(handle)
                dragStart = point
                baseSelection = selection
                return
            }
            if selection.contains(point) {
                if tool == .none {
                    dragMode = .moving
                    dragStart = point
                    baseSelection = selection
                } else if tool == .text {
                    beginTextEntry(at: point)
                } else {
                    dragStart = point
                    dragMode = .drawing
                    currentAnnotation = makeAnnotation(from: point, to: point)
                }
                return
            }
            // 选区外重新框选
            annotations.removeAll()
            toolbar?.removeFromSuperview()
            toolbar = nil
            dragMode = .creating
            dragStart = point
            selection = CGRect(origin: point, size: .zero)
            phase = .selecting
            needsDisplay = true

        case .selecting:
            beginSelection(at: point)
        }
    }

    private func beginSelection(at point: CGPoint) {
        phase = .selecting
        dragMode = .creating
        dragStart = point
        selection = CGRect(origin: point, size: .zero)
        candidatesAtMouseDown = windowRects(under: point)
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        mousePoint = point

        switch dragMode {
        case .creating:
            selection = CGRect(
                x: min(dragStart.x, point.x),
                y: min(dragStart.y, point.y),
                width: abs(point.x - dragStart.x),
                height: abs(point.y - dragStart.y)
            ).intersection(bounds)

        case .moving:
            var rect = baseSelection.offsetBy(dx: point.x - dragStart.x, dy: point.y - dragStart.y)
            rect.origin.x = clamp(rect.origin.x, 0, bounds.width - rect.width)
            rect.origin.y = clamp(rect.origin.y, 0, bounds.height - rect.height)
            selection = rect
            updateToolbarPosition()

        case .resizing(let handle):
            selection = resized(handle: handle, base: baseSelection, to: point)
            updateToolbarPosition()

        case .drawing:
            currentAnnotation = makeAnnotation(from: dragStart, to: point)

        case .none:
            break
        }
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)

        switch dragMode {
        case .creating:
            if selection.width < 3 || selection.height < 3 {
                if let candidate = candidatesAtMouseDown.first {
                    selection = candidate
                    phase = .selected
                    dragMode = .none
                    showToolbar()
                    needsDisplay = true
                    return
                }
                cancelCapture()
                return
            }
            phase = .selected
            showToolbar()

        case .moving, .resizing:
            break

        case .drawing:
            if let annotation = currentAnnotation {
                if annotation.bounds.width > 2 || annotation.bounds.height > 2 || isTextAnnotation(annotation) {
                    if case .mosaic = annotation.kind {
                        if annotation.bounds.width > 4 && annotation.bounds.height > 4 {
                            annotations.append(annotation)
                        }
                    } else {
                        annotations.append(annotation)
                    }
                }
            }
            currentAnnotation = nil
            toolbar?.refresh(tool: tool, color: annotationColor, undoEnabled: !annotations.isEmpty)

        case .none:
            break
        }

        dragMode = .none
        candidateRects = []
        candidateIndex = 0
        needsDisplay = true
        window?.makeFirstResponder(self)

        if phase == .selected {
            if let action = session?.autoOCRAction {
                finish(action)
            } else if session?.purpose == .record {
                startRecording()
            }
        }
        _ = point
    }

    override func mouseMoved(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if let old = mousePoint, abs(old.x - point.x) < 1, abs(old.y - point.y) < 1 { return }
        mousePoint = point
        if phase == .idle {
            candidateRects = windowRects(under: point)
            if !candidateRects.isEmpty {
                candidateIndex = clamp(candidateIndex, 0, candidateRects.count - 1)
            } else {
                candidateIndex = 0
            }
        }
        needsDisplay = true
    }

    override func scrollWheel(with event: NSEvent) {
        guard phase != .selected else { return }
        let now = ProcessInfo.processInfo.systemUptime
        guard now - lastScrollSwitch > 0.16 else { return }
        let point = mousePoint ?? CGPoint(x: bounds.midX, y: bounds.midY)
        if candidateRects.isEmpty {
            candidateRects = windowRects(under: point)
        }
        guard !candidateRects.isEmpty else { return }
        if event.scrollingDeltaY < 0 {
            candidateIndex = (candidateIndex + 1) % candidateRects.count
        } else if event.scrollingDeltaY > 0 {
            candidateIndex = (candidateIndex - 1 + candidateRects.count) % candidateRects.count
        } else {
            return
        }
        lastScrollSwitch = now
        selection = candidateRects[candidateIndex]
        phase = .selected
        dragMode = .none
        showToolbar()
        needsDisplay = true
    }

    // MARK: - 键盘

    override func keyDown(with event: NSEvent) {
        let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask)

        if modifiers.contains(.command), let characters = event.charactersIgnoringModifiers?.lowercased() {
            switch characters {
            case "s": finish(.save); return
            case "t": finish(.pin); return
            case "o": finish(.ocr); return
            case "c":
                if modifiers.contains(.shift) {
                    finish(.ocrCopy)
                } else {
                    finish(.copy)
                }
                return
            case "z": undoLastAnnotation(); return
            case "l": startScrollCapture(); return
            case "r": startRecording(); return
            default: break
            }
        }

        switch event.keyCode {
        case 53: // Esc
            if editingField != nil {
                cancelTextEntry()
            } else {
                cancelCapture()
            }
        case 36, 76: // Return
            if phase == .selected { finish(.copy) }
        case 51, 117: // Delete
            if phase == .selected {
                annotations.removeAll()
                toolbar?.refresh(tool: tool, color: annotationColor, undoEnabled: false)
                needsDisplay = true
            }
        case 123: moveSelection(dx: -step(for: modifiers), dy: 0)
        case 124: moveSelection(dx: step(for: modifiers), dy: 0)
        case 125: moveSelection(dx: 0, dy: step(for: modifiers))
        case 126: moveSelection(dx: 0, dy: -step(for: modifiers))
        case 8: // C
            if phase == .selected, let color = colorUnderMouse() {
                copyTextToPasteboard(color)
                Toast.show("已复制颜色 \(color)")
            }
        case 13: // W
            moveSelection(dx: 0, dy: -step(for: modifiers))
        case 1: // S
            moveSelection(dx: 0, dy: step(for: modifiers))
        case 0: // A
            moveSelection(dx: -step(for: modifiers), dy: 0)
        case 2: // D
            moveSelection(dx: step(for: modifiers), dy: 0)
        default:
            super.keyDown(with: event)
        }
    }

    private func step(for modifiers: NSEvent.ModifierFlags) -> CGFloat {
        modifiers.contains(.shift) ? 10 : 1
    }

    private func moveSelection(dx: CGFloat, dy: CGFloat) {
        guard phase == .selected else { return }
        var rect = selection.offsetBy(dx: dx, dy: dy)
        rect.origin.x = clamp(rect.origin.x, 0, bounds.width - rect.width)
        rect.origin.y = clamp(rect.origin.y, 0, bounds.height - rect.height)
        selection = rect
        updateToolbarPosition()
        needsDisplay = true
    }

    // MARK: - 选区辅助

    private func resizeHandle(at point: CGPoint) -> ResizeHandle? {
        guard phase == .selected else { return nil }
        let tolerance: CGFloat = 6
        let points: [(ResizeHandle, CGPoint)] = [
            (.topLeft, CGPoint(x: selection.minX, y: selection.minY)),
            (.topRight, CGPoint(x: selection.maxX, y: selection.minY)),
            (.bottomLeft, CGPoint(x: selection.minX, y: selection.maxY)),
            (.bottomRight, CGPoint(x: selection.maxX, y: selection.maxY)),
            (.top, CGPoint(x: selection.midX, y: selection.minY)),
            (.bottom, CGPoint(x: selection.midX, y: selection.maxY)),
            (.left, CGPoint(x: selection.minX, y: selection.midY)),
            (.right, CGPoint(x: selection.maxX, y: selection.midY)),
        ]
        for (handle, handlePoint) in points
        where abs(handlePoint.x - point.x) <= tolerance && abs(handlePoint.y - point.y) <= tolerance {
            return handle
        }
        return nil
    }

    private func resized(handle: ResizeHandle, base: CGRect, to point: CGPoint) -> CGRect {
        var minX = base.minX, minY = base.minY, maxX = base.maxX, maxY = base.maxY
        let p = CGPoint(x: clamp(point.x, 0, bounds.width), y: clamp(point.y, 0, bounds.height))

        switch handle {
        case .topLeft: minX = p.x; minY = p.y
        case .top: minY = p.y
        case .topRight: maxX = p.x; minY = p.y
        case .left: minX = p.x
        case .right: maxX = p.x
        case .bottomLeft: minX = p.x; maxY = p.y
        case .bottom: maxY = p.y
        case .bottomRight: maxX = p.x; maxY = p.y
        }

        let minimum: CGFloat = 24
        if maxX - minX < minimum {
            if [.topLeft, .left, .bottomLeft].contains(where: { $0 == handle }) {
                minX = maxX - minimum
            } else {
                maxX = minX + minimum
            }
        }
        if maxY - minY < minimum {
            if [.topLeft, .top, .topRight].contains(where: { $0 == handle }) {
                minY = maxY - minimum
            } else {
                maxY = minY + minimum
            }
        }

        return CGRect(
            x: max(0, min(minX, maxX)),
            y: max(0, min(minY, maxY)),
            width: abs(maxX - minX),
            height: abs(maxY - minY)
        ).intersection(bounds)
    }

    private func isTextAnnotation(_ annotation: Annotation) -> Bool {
        if case .text = annotation.kind { return true }
        return false
    }

    // MARK: - 窗口拾取

    private func windowRects(under point: CGPoint) -> [CGRect] {
        guard let mainHeight = NSScreen.screens.first?.frame.height,
              let frame = window?.frame else { return [] }
        guard let list = CGWindowListCopyWindowInfo(
            [.optionOnScreenOnly, .excludeDesktopElements],
            kCGNullWindowID
        ) as? [[String: Any]] else { return [] }

        let myPID = ProcessInfo.processInfo.processIdentifier
        var rects: [CGRect] = []
        for info in list {
            if let layer = info[kCGWindowLayer as String] as? Int, layer != 0 { continue }
            if let pid = info[kCGWindowOwnerPID as String] as? Int, pid == Int(myPID) { continue }
            guard let dict = info[kCGWindowBounds as String] as? [String: Any],
                  let global = CGRect(dictionaryRepresentation: dict as CFDictionary) else { continue }
            let local = CGRect(
                x: global.minX - frame.minX,
                y: global.minY + frame.minY + frame.height - mainHeight,
                width: global.width,
                height: global.height
            )
            if local.contains(point), local.width > 24, local.height > 24 {
                rects.append(local.intersection(bounds))
            }
        }
        return rects
    }

    // MARK: - 工具条 / 工具

    private func showToolbar() {
        if toolbar == nil {
            let bar = CaptureToolbar(overlay: self)
            addSubview(bar)
            toolbar = bar
        }
        toolbar?.refresh(tool: tool, color: annotationColor, undoEnabled: !annotations.isEmpty)
        updateToolbarPosition()
    }

    private func updateToolbarPosition() {
        guard let toolbar else { return }
        toolbar.position(below: selection, in: bounds)
    }

    func selectTool(_ newTool: CaptureTool) {
        tool = (tool == newTool) ? .none : newTool
        toolbar?.refresh(tool: tool, color: annotationColor, undoEnabled: !annotations.isEmpty)
        window?.makeFirstResponder(self)
        needsDisplay = true
    }

    func cycleAnnotationColor() {
        colorIndex = (colorIndex + 1) % AnnotationPalette.colors.count
        toolbar?.refresh(tool: tool, color: annotationColor, undoEnabled: !annotations.isEmpty)
        editingField?.textColor = annotationColor
        needsDisplay = true
    }

    func undoLastAnnotation() {
        guard !annotations.isEmpty else { return }
        annotations.removeLast()
        toolbar?.refresh(tool: tool, color: annotationColor, undoEnabled: !annotations.isEmpty)
        needsDisplay = true
    }

    private func makeAnnotation(from: CGPoint, to: CGPoint) -> Annotation {
        let rect = CGRect(
            x: min(from.x, to.x),
            y: min(from.y, to.y),
            width: abs(to.x - from.x),
            height: abs(to.y - from.y)
        )
        let kind: AnnotationKind
        switch tool {
        case .rectangle: kind = .rectangle(rect)
        case .ellipse: kind = .ellipse(rect)
        case .arrow: kind = .arrow(from: from, to: to)
        case .mosaic: kind = .mosaic(rect)
        case .text, .none: kind = .rectangle(rect)
        }
        return Annotation(kind: kind, color: annotationColor)
    }

    // MARK: - 文字输入

    private func beginTextEntry(at point: CGPoint) {
        if editingField != nil { commitTextEntry() }
        let field = NSTextField(frame: NSRect(x: point.x, y: point.y - 14, width: 260, height: 28))
        field.font = NSFont.systemFont(ofSize: 17, weight: .semibold)
        field.textColor = annotationColor
        field.backgroundColor = NSColor.black.withAlphaComponent(0.35)
        field.drawsBackground = true
        field.isBordered = false
        field.focusRingType = .none
        field.placeholderString = "输入文字，回车确认"
        field.delegate = self
        field.lineBreakMode = .byClipping
        addSubview(field)
        editingField = field
        window?.makeFirstResponder(field)
    }

    private func commitTextEntry() {
        guard let field = editingField else { return }
        let text = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let origin = CGPoint(x: field.frame.minX + 4, y: field.frame.minY + 5)
        field.removeFromSuperview()
        editingField = nil
        if !text.isEmpty {
            annotations.append(Annotation(kind: .text(text, topLeft: origin), color: annotationColor))
            toolbar?.refresh(tool: tool, color: annotationColor, undoEnabled: !annotations.isEmpty)
        } else {
            toolbar?.refresh(tool: tool, color: annotationColor, undoEnabled: !annotations.isEmpty)
        }
        window?.makeFirstResponder(self)
        needsDisplay = true
    }

    private func cancelTextEntry() {
        editingField?.removeFromSuperview()
        editingField = nil
        window?.makeFirstResponder(self)
        needsDisplay = true
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        if commandSelector == #selector(NSResponder.insertNewline(_:)) {
            commitTextEntry()
            return true
        }
        if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
            cancelTextEntry()
            return true
        }
        return false
    }

    // MARK: - 取色

    private func colorUnderMouse() -> String? {
        guard let point = mousePoint,
              let color = pixelColor(in: baseImage, at: point, viewSize: bounds.size) else { return nil }
        return hexString(from: color)
    }

    // MARK: - 完成

    func finish(_ action: FinishAction) {
        if editingField != nil { commitTextEntry() }
        guard let image = composeImage() else {
            Toast.show("选区太小，无法截图")
            return
        }
        let anchor = session?.screenRect(forViewRect: selection, in: self) ?? .zero
        session?.complete(image: image, action: action, anchor: anchor, screen: screen)
    }

    func cancelCapture() {
        session?.cancel()
    }

    func startScrollCapture() {
        guard phase == .selected else { return }
        if editingField != nil { commitTextEntry() }
        let anchor = session?.screenRect(forViewRect: selection, in: self) ?? .zero
        let sourceRect = selection
        session?.startScrollCapture(
            screen: screen,
            viewRect: sourceRect,
            anchor: anchor,
            overlayView: self
        )
    }

    func startRecording() {
        guard phase == .selected else { return }
        if editingField != nil { commitTextEntry() }
        let anchor = session?.screenRect(forViewRect: selection, in: self) ?? .zero
        let rect = selection
        session?.startRecording(screen: screen, viewRect: rect, anchor: anchor)
    }

    /// 把选区里的画面（含标注）合成为一张图。
    func composeImage() -> CGImage? {
        guard selection.width >= 1, selection.height >= 1 else { return nil }
        let scaleX = CGFloat(baseImage.width) / bounds.width
        let scaleY = CGFloat(baseImage.height) / bounds.height
        let pixelRect = CGRect(
            x: selection.minX * scaleX,
            y: selection.minY * scaleY,
            width: selection.width * scaleX,
            height: selection.height * scaleY
        ).integral

        guard let cropped = baseImage.cropping(to: pixelRect) else { return nil }
        if annotations.isEmpty { return cropped }

        let width = cropped.width
        let height = cropped.height
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: width,
            pixelsHigh: height,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else { return cropped }
        rep.size = NSSize(width: width, height: height)

        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        guard let context = NSGraphicsContext(bitmapImageRep: rep) else { return cropped }
        NSGraphicsContext.current = context
        context.imageInterpolation = .high

        NSImage(cgImage: cropped, size: NSSize(width: width, height: height))
            .draw(in: NSRect(x: 0, y: 0, width: width, height: height))

        var mosaicImage: CGImage?
        let hasMosaic = annotations.contains {
            if case .mosaic = $0.kind { return true }
            return false
        }
        if hasMosaic {
            mosaicImage = ImageEffects.pixelated(cropped, blockSize: 14 * scaleX)
        }

        for annotation in annotations {
            let mapped = map(annotation, offset: selection.origin, scale: scaleX)
            AnnotationRenderer.draw(
                mapped,
                flipHeight: CGFloat(height),
                scale: scaleX,
                canvasRect: CGRect(x: 0, y: 0, width: width, height: height),
                pixelated: mosaicImage
            )
        }
        return rep.cgImage ?? cropped
    }

    private func map(_ annotation: Annotation, offset: CGPoint, scale: CGFloat) -> Annotation {
        func point(_ p: CGPoint) -> CGPoint {
            CGPoint(x: (p.x - offset.x) * scale, y: (p.y - offset.y) * scale)
        }
        func rect(_ r: CGRect) -> CGRect {
            CGRect(x: (r.minX - offset.x) * scale, y: (r.minY - offset.y) * scale,
                   width: r.width * scale, height: r.height * scale)
        }
        var result = annotation
        switch annotation.kind {
        case .rectangle(let r): result.kind = .rectangle(rect(r))
        case .ellipse(let r): result.kind = .ellipse(rect(r))
        case .arrow(let from, let to): result.kind = .arrow(from: point(from), to: point(to))
        case .text(let text, let origin): result.kind = .text(text, topLeft: point(origin))
        case .mosaic(let r): result.kind = .mosaic(rect(r))
        }
        return result
    }
}
