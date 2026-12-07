//
//  CaptureSession.swift
//  PinShot
//
//  一次截图会话：抓屏 → 铺满每块屏幕的遮罩 → 选区 → 复制/保存/钉图/取字。
//

import Cocoa

enum CapturePurpose {
    case normal
    case ocr        // 截图后直接进入取字
    case ocrCopy    // 截图后直接复制文字，不弹面板
    case record     // 选区后直接开始录制
}

enum FinishAction {
    case copy
    case save
    case pin
    case ocr
    case ocrCopy
}

final class CaptureSession {
    static private(set) var active: CaptureSession?
    static private(set) var isBusy = false

    static var isCapturing: Bool { active != nil || isBusy }

    let purpose: CapturePurpose
    private let images: [CGDirectDisplayID: CGImage]
    private var overlays: [ScreenOverlayWindow] = []

    private init(purpose: CapturePurpose, images: [CGDirectDisplayID: CGImage]) {
        self.purpose = purpose
        self.images = images
    }

    // MARK: - 入口

    static func begin(purpose: CapturePurpose = .normal) {
        guard !isCapturing else { return }

        guard ScreenCapturer.hasPermission else {
            if CGRequestScreenCaptureAccess() {
                beginAfterPermission(purpose: purpose)
            } else {
                presentPermissionAlert()
            }
            return
        }
        beginAfterPermission(purpose: purpose)
    }

    private static func beginAfterPermission(purpose: CapturePurpose) {
        isBusy = true
        RulerController.shared.suspendDecorations()
        Task {
            do {
                let images = try await ScreenCapturer.shared.captureAllDisplays()
                await MainActor.run {
                    isBusy = false
                    let session = CaptureSession(purpose: purpose, images: images)
                    active = session
                    session.presentOverlays()
                }
            } catch {
                await MainActor.run {
                    isBusy = false
                    RulerController.shared.resumeDecorations()
                    presentError(error)
                }
            }
        }
    }

    private static func presentPermissionAlert() {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "需要「屏幕录制」权限"
        alert.informativeText = "PinShot 用系统框架抓取屏幕，第一次使用需要在「系统设置 → 隐私与安全性 → 屏幕录制」里勾选本应用，然后重新启动应用。"
        alert.addButton(withTitle: "打开系统设置")
        alert.addButton(withTitle: "稍后")
        if alert.runModal() == .alertFirstButtonReturn {
            SystemSettings.openScreenRecording()
        }
    }

    private static func presentError(_ error: Error) {
        let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        if message.contains("TCC") || message.contains("权限") || message.contains("capture") {
            Toast.show("截图失败：如果刚授予屏幕录制权限，请退出并重新打开 PinShot", duration: 4)
        } else {
            Toast.show(message, duration: 3)
        }
    }

    // MARK: - 遮罩

    private func presentOverlays() {
        NSApp.activate(ignoringOtherApps: true)
        let mouseLocation = NSEvent.mouseLocation
        var keyWindow: NSWindow?

        for screen in NSScreen.screens {
            guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber,
                  let displayID = CGDirectDisplayID(exactly: number.uint32Value),
                  let image = images[displayID] else { continue }

            let window = ScreenOverlayWindow(
                contentRect: screen.frame,
                styleMask: [.borderless],
                backing: .buffered,
                defer: false
            )
            window.setFrame(screen.frame, display: false)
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

            let view = CaptureOverlayView(frame: container.bounds,
                                          screen: screen,
                                          baseImage: image,
                                          session: self)
            view.autoresizingMask = [.width, .height]
            container.addSubview(view)
            window.contentView = container
            overlays.append(window)
            window.orderFrontRegardless()

            if screen.frame.contains(mouseLocation), keyWindow == nil {
                keyWindow = window
            }
        }

        (keyWindow ?? overlays.first)?.makeKeyAndOrderFront(nil)
        (keyWindow ?? overlays.first)?.makeFirstResponder((keyWindow ?? overlays.first)?.contentView)
    }

    // MARK: - 完成 / 取消

    /// 选区在 Cocoa 全局坐标里的位置，用于钉图定位。
    func screenRect(forViewRect rect: CGRect, in view: CaptureOverlayView) -> NSRect {
        let frame = view.window?.frame ?? view.screen.frame
        return NSRect(
            x: frame.minX + rect.minX,
            y: frame.minY + (frame.height - rect.maxY),
            width: rect.width,
            height: rect.height
        )
    }

    func complete(image: CGImage, action: FinishAction, anchor: NSRect, screen: NSScreen) {
        closeOverlays()
        CaptureSession.active = nil
        RulerController.shared.resumeDecorations()

        switch action {
        case .copy:
            if copyImageToPasteboard(image) {
                Toast.show("已复制到剪贴板")
            }
        case .save:
            do {
                let url = try ImageFile.save(image, to: Prefs.shared.saveDirectory)
                Toast.show("已保存到 \(url.path)")
            } catch {
                Toast.show("保存失败：\(error.localizedDescription)", duration: 2.6)
            }
        case .pin:
            PinController.shared.pin(image: image, at: anchor)
        case .ocr:
            if copiesOCRText {
                recognizeAndCopy(image)
            } else {
                OCRPanelController.shared.show(image: image, anchor: anchor)
            }
        case .ocrCopy:
            recognizeAndCopy(image)
        }
    }

    func cancel() {
        closeOverlays()
        CaptureSession.active = nil
        RulerController.shared.resumeDecorations()
    }

    private func closeOverlays() {
        for window in overlays {
            window.orderOut(nil)
            window.close()
        }
        overlays.removeAll()
    }

    /// 供遮罩判断是否自动进入取字流程。
    var autoOCRAction: FinishAction? {
        switch purpose {
        case .normal, .record: return nil
        case .ocr, .ocrCopy: return .ocr
        }
    }

    private var copiesOCRText: Bool {
        if case .ocrCopy = purpose { return true }
        return false
    }

    private func recognizeAndCopy(_ image: CGImage) {
        Toast.show("正在识别文字…", duration: 1)
        DispatchQueue.global(qos: .userInitiated).async {
            let text = OCRService.shared.recognizeText(in: image)
            DispatchQueue.main.async {
                guard !text.isEmpty else {
                    Toast.show("没有识别到文字", duration: 2.2)
                    return
                }
                if copyTextToPasteboard(text) {
                    Toast.show("已复制识别到的文字（\(text.count) 字）")
                }
            }
        }
    }

    // MARK: - 滚动长截图 / 录制

    func startScrollCapture(screen: NSScreen, viewRect: CGRect, anchor: NSRect, overlayView: CaptureOverlayView) {
        let scale = CGFloat(overlayView.baseImage.width) / overlayView.bounds.width
        let pixelRect = CGRect(
            x: viewRect.minX * scale,
            y: viewRect.minY * scale,
            width: viewRect.width * scale,
            height: viewRect.height * scale
        ).integral
        guard let first = overlayView.baseImage.cropping(to: pixelRect) else {
            Toast.show("无法获取选区画面")
            return
        }
        closeOverlays()
        CaptureSession.active = nil
        RulerController.shared.resumeDecorations()
        ScrollCaptureRunner.shared.start(screen: screen, pixelRect: pixelRect, firstFrame: first, anchor: anchor)
    }

    func startRecording(screen: NSScreen, viewRect: CGRect, anchor: NSRect) {
        closeOverlays()
        CaptureSession.active = nil
        RulerController.shared.resumeDecorations()
        ScreenRecorder.shared.start(screen: screen, rectInScreen: viewRect, anchor: anchor)
    }
}

final class ScreenOverlayWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}
