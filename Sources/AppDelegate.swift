//
//  AppDelegate.swift
//  PinShot
//
//  菜单栏应用：不占 Dock、不联网、常驻内存很小。
//

import Cocoa
import Carbon.HIToolbox

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem?
    private var edgeRulerItem: NSMenuItem?
    private var crosshairItem: NSMenuItem?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        setupStatusItem()
        registerHotKeys()

        // 第一次打开时静默提示权限状态，不主动打断。
        if !ScreenCapturer.hasPermission {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                Toast.show("首次使用请授予「屏幕录制」权限（菜单 → 截图会引导）", duration: 3.2)
            }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        HotKeyManager.shared.unregisterAll()
    }

    // MARK: - 菜单栏

    private func setupStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = item.button {
            button.image = tintedSymbol("crop", size: 17, color: .labelColor)
            button.image?.isTemplate = true
            button.toolTip = "PinShot · ⌘⇧1 截图"
        }
        item.menu = buildMenu()
        statusItem = item
    }

    private func menuItem(
        _ title: String,
        _ action: Selector,
        key: String = "",
        modifiers: NSEvent.ModifierFlags = []
    ) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = self
        item.keyEquivalentModifierMask = modifiers
        return item
    }

    private func buildMenu() -> NSMenu {
        let menu = NSMenu()
        menu.addItem(menuItem("截图", #selector(capture), key: "1", modifiers: [.command, .shift]))
        menu.addItem(menuItem("截图并提取文字", #selector(captureOCR), key: "o", modifiers: [.command, .shift]))
        menu.addItem(menuItem("截图并复制文字", #selector(captureOCRCopy), key: "o", modifiers: [.command, .option]))
        menu.addItem(menuItem("录制选区", #selector(recordSelection), key: "r", modifiers: [.command, .shift]))
        menu.addItem(menuItem("快速保存鼠标下的窗口", #selector(quickSave), key: "1", modifiers: [.command, .option]))
        menu.addItem(.separator())

        menu.addItem(menuItem("钉住剪贴板内容", #selector(pinClipboard), key: "2", modifiers: [.command, .shift]))
        let toggle = menuItem("显示 / 隐藏所有钉图", #selector(togglePins), key: "h", modifiers: [.command, .shift])
        menu.addItem(toggle)
        menu.addItem(menuItem("关闭所有钉图", #selector(closePins)))
        menu.addItem(.separator())

        menu.addItem(menuItem("取色器", #selector(showColorPicker), key: "c", modifiers: [.command, .option]))
        menu.addItem(menuItem("屏幕标尺", #selector(showRuler), key: "r", modifiers: [.command, .option]))
        let edge = menuItem("边缘标尺", #selector(toggleEdgeRuler))
        menu.addItem(edge)
        edgeRulerItem = edge
        let crosshair = menuItem("十字准星", #selector(toggleCrosshair))
        menu.addItem(crosshair)
        crosshairItem = crosshair
        menu.addItem(.separator())

        menu.addItem(menuItem("设置…", #selector(openSettings), key: ",", modifiers: [.command]))
        menu.addItem(menuItem("关于 PinShot", #selector(showAbout)))
        menu.addItem(menuItem("退出", #selector(quit), key: "q", modifiers: [.command]))
        return menu
    }

    // MARK: - 热键

    private func registerHotKeys() {
        let manager = HotKeyManager.shared
        manager.unregisterAll()

        manager.register(keyCode: kVK_ANSI_1, modifiers: cmdKey | shiftKey) {
            CaptureSession.begin()
        }
        manager.register(keyCode: kVK_ANSI_2, modifiers: cmdKey | shiftKey) {
            self.pinClipboard()
        }
        manager.register(keyCode: kVK_ANSI_O, modifiers: cmdKey | shiftKey) {
            CaptureSession.begin(purpose: .ocr)
        }
        manager.register(keyCode: kVK_ANSI_H, modifiers: cmdKey | shiftKey) {
            PinController.shared.toggleVisibility()
        }
        manager.register(keyCode: kVK_ANSI_1, modifiers: cmdKey | optionKey) {
            self.quickSave()
        }
        manager.register(keyCode: kVK_ANSI_C, modifiers: cmdKey | optionKey) {
            self.showColorPicker()
        }
        manager.register(keyCode: kVK_ANSI_R, modifiers: cmdKey | optionKey) {
            self.showRuler()
        }
        manager.register(keyCode: kVK_ANSI_O, modifiers: cmdKey | optionKey) {
            CaptureSession.begin(purpose: .ocrCopy)
        }

        if Prefs.shared.useFunctionKeys {
            manager.register(keyCode: kVK_F1, modifiers: 0) {
                CaptureSession.begin()
            }
            manager.register(keyCode: kVK_F3, modifiers: 0) {
                self.pinClipboard()
            }
            manager.register(keyCode: kVK_F4, modifiers: 0) {
                CaptureSession.begin(purpose: .ocr)
            }
        }
        reregisterMenuHotKeys()
    }

    func reregisterHotKeys() {
        registerHotKeys()
    }

    private func reregisterMenuHotKeys() {
        // 菜单里的快捷键只是展示与兜底，全局热键由 Carbon 负责。
    }

    // MARK: - 截图动作

    @objc private func capture() {
        CaptureSession.begin()
    }

    @objc private func captureOCR() {
        CaptureSession.begin(purpose: .ocr)
    }

    @objc private func captureOCRCopy() {
        CaptureSession.begin(purpose: .ocrCopy)
    }

    @objc private func recordSelection() {
        CaptureSession.begin(purpose: .record)
    }

    @objc private func quickSave() {
        guard ScreenCapturer.hasPermission else {
            CaptureSession.begin()
            return
        }
        let mouse = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(mouse) }) ?? NSScreen.main else {
            return
        }
        RulerController.shared.suspendDecorations()
        Task {
            do {
                let images = try await ScreenCapturer.shared.captureAllDisplays()
                await MainActor.run {
                    RulerController.shared.resumeDecorations()
                    guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber,
                          let displayID = CGDirectDisplayID(exactly: number.uint32Value),
                          let image = images[displayID] else {
                        Toast.show("抓屏失败")
                        return
                    }
                    let scale = CGFloat(image.width) / screen.frame.width
                    var rect = CGRect(origin: .zero, size: screen.frame.size)
                    if let windowRect = WindowFinder.windowRectUnderMouse(), screen.frame.contains(windowRect.center) {
                        rect = CGRect(
                            x: windowRect.minX - screen.frame.minX,
                            y: screen.frame.height - (windowRect.maxY - screen.frame.minY),
                            width: windowRect.width,
                            height: windowRect.height
                        )
                    }
                    let pixelRect = CGRect(
                        x: rect.minX * scale,
                        y: rect.minY * scale,
                        width: rect.width * scale,
                        height: rect.height * scale
                    ).integral
                    guard let cropped = image.cropping(to: pixelRect) else {
                        Toast.show("裁剪失败")
                        return
                    }
                    do {
                        let url = try ImageFile.save(cropped, to: Prefs.shared.saveDirectory)
                        Toast.show("已保存 \(url.lastPathComponent)", duration: 2.2)
                    } catch {
                        Toast.show("保存失败：\(error.localizedDescription)")
                    }
                }
            } catch {
                await MainActor.run {
                    RulerController.shared.resumeDecorations()
                    Toast.show((error as? LocalizedError)?.errorDescription ?? error.localizedDescription, duration: 3)
                }
            }
        }
    }

    @objc private func pinClipboard() {
        let pasteboard = NSPasteboard.general

        if let data = pasteboard.data(forType: .png),
           let rep = NSBitmapImageRep(data: data),
           let image = rep.cgImage {
            PinController.shared.pin(image: image, at: nil)
            return
        }
        if let data = pasteboard.data(forType: .tiff),
           let rep = NSBitmapImageRep(data: data),
           let image = rep.cgImage {
            PinController.shared.pin(image: image, at: nil)
            return
        }
        if let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL],
           let first = urls.first,
           let image = NSImage(contentsOf: first) {
            var rect = NSRect(origin: .zero, size: image.size)
            if let cg = image.cgImage(forProposedRect: &rect, context: nil, hints: nil) {
                PinController.shared.pin(image: cg, at: nil)
                return
            }
        }
        if let text = pasteboard.string(forType: .string), !text.isEmpty {
            if let image = TextImageRenderer.render(text: text) {
                PinController.shared.pin(image: image, at: nil)
            } else {
                Toast.show("无法把这段文字变成钉图")
            }
            return
        }
        Toast.show("剪贴板里没有图片或文字")
    }

    @objc private func togglePins() {
        PinController.shared.toggleVisibility()
    }

    @objc private func closePins() {
        PinController.shared.closeAll()
    }

    // MARK: - 工具

    @objc private func showColorPicker() {
        if ColorPicker.shared.isActive {
            ColorPicker.shared.close()
        } else {
            ColorPicker.shared.show()
        }
    }

    @objc private func showRuler() {
        RulerController.shared.showRuler()
    }

    @objc private func toggleEdgeRuler() {
        RulerController.shared.toggleEdgeRuler()
        edgeRulerItem?.state = RulerController.shared.isEdgeRulerVisible ? .on : .off
        crosshairItem?.state = RulerController.shared.isCrosshairVisible ? .on : .off
    }

    @objc private func toggleCrosshair() {
        RulerController.shared.toggleCrosshair()
        edgeRulerItem?.state = RulerController.shared.isEdgeRulerVisible ? .on : .off
        crosshairItem?.state = RulerController.shared.isCrosshairVisible ? .on : .off
    }

    @objc private func openSettings() {
        SettingsWindowController.shared.show()
    }

    @objc private func showAbout() {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = AppInfo.name
        alert.informativeText = """
        轻量截图 · 钉图 · 取字

        截图 ⌘⇧1   取字 ⌘⇧O
        钉剪贴板 ⌘⇧2   显隐钉图 ⌘⇧H
        快速保存 ⌘⌥1   取色 ⌘⌥C   标尺 ⌘⌥R

        抓屏：ScreenCaptureKit
        取字：Vision（本机运行，不联网）
        版本 1.0.0 · MIT
        """
        alert.addButton(withTitle: "好")
        alert.runModal()
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }

    // MARK: - 调试入口（--demo xxx，正常使用不会触发）

    func runDemo(_ name: String) {
        switch name {
        case "capture":
            CaptureSession.begin()
        case "ocr":
            CaptureSession.begin(purpose: .ocr)
        case "record":
            CaptureSession.begin(purpose: .record)
        case "pin":
            pinClipboard()
        case "ruler":
            showRuler()
        case "color":
            showColorPicker()
        case "settings":
            openSettings()
        case "ocrpanel":
            if let image = SelfTest.makeTestImage() {
                OCRPanelController.shared.show(image: image, anchor: NSScreen.main?.visibleFrame ?? .zero)
            }
        case "autoshot":
            RulerController.shared.suspendDecorations()
            Task {
                do {
                    let images = try await ScreenCapturer.shared.captureAllDisplays()
                    let first = images.values.first
                    DispatchQueue.main.async {
                        RulerController.shared.resumeDecorations()
                        if let first, let data = pngData(from: first) {
                            try? data.write(to: URL(fileURLWithPath: "/tmp/pinshot-capture.png"))
                            try? "OK \(first.width)x\(first.height)".write(
                                to: URL(fileURLWithPath: "/tmp/pinshot-capture.log"),
                                atomically: true,
                                encoding: .utf8
                            )
                        } else {
                            try? "EMPTY".write(to: URL(fileURLWithPath: "/tmp/pinshot-capture.log"),
                                               atomically: true, encoding: .utf8)
                        }
                    }
                } catch {
                    let message = "FAIL \(error.localizedDescription)"
                    try? message.write(to: URL(fileURLWithPath: "/tmp/pinshot-capture.log"),
                                       atomically: true, encoding: .utf8)
                }
            }
        default:
            break
        }
    }
}
