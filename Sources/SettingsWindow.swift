//
//  SettingsWindow.swift
//  PinShot
//
//  极简设置：保存位置、F 键热键、钉图不透明度、权限状态。
//

import Cocoa

final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}

final class SettingsWindowController: NSObject, NSWindowDelegate {
    static let shared = SettingsWindowController()

    private var window: NSWindow?
    private var pathValueLabel: NSTextField?
    private var fKeyCheckbox: NSButton?
    private var opacitySlider: NSSlider?
    private var opacityValueLabel: NSTextField?
    private var permissionLabel: NSTextField?

    private override init() { super.init() }

    func show() {
        NSApp.activate(ignoringOtherApps: true)
        if window == nil { buildWindow() }
        refresh()
        window?.makeKeyAndOrderFront(nil)
    }

    private func buildWindow() {
        let size = NSSize(width: 540, height: 552)
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = "PinShot 设置"
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.center()

        let content = FlippedView(frame: NSRect(origin: .zero, size: size))
        window.contentView = content

        var y: CGFloat = 20

        func addLabel(_ text: String, size fontSize: CGFloat, color: NSColor = .labelColor, weight: NSFont.Weight = .regular, height: CGFloat = 18) -> NSTextField {
            let label = NSTextField(labelWithString: text)
            label.font = NSFont.systemFont(ofSize: fontSize, weight: weight)
            label.textColor = color
            label.frame = NSRect(x: 24, y: y, width: size.width - 48, height: height)
            content.addSubview(label)
            y += height
            return label
        }

        func addSeparator() {
            y += 8
            let line = NSBox(frame: NSRect(x: 24, y: y, width: size.width - 48, height: 1))
            line.boxType = .separator
            content.addSubview(line)
            y += 12
        }

        addLabel("保存", size: 15, weight: .semibold, height: 22)
        let pathLabel = NSTextField(labelWithString: "")
        pathLabel.font = NSFont.systemFont(ofSize: 11)
        pathLabel.textColor = .secondaryLabelColor
        pathLabel.lineBreakMode = .byTruncatingMiddle
        pathLabel.frame = NSRect(x: 24, y: y, width: size.width - 48, height: 18)
        content.addSubview(pathLabel)
        pathValueLabel = pathLabel
        y += 26

        let chooseButton = NSButton(title: "选择文件夹…", target: self, action: #selector(chooseDirectory))
        chooseButton.bezelStyle = .rounded
        chooseButton.frame = NSRect(x: 24, y: y, width: 120, height: 28)
        content.addSubview(chooseButton)

        let openButton = NSButton(title: "在访达中打开", target: self, action: #selector(openDirectory))
        openButton.bezelStyle = .rounded
        openButton.frame = NSRect(x: 152, y: y, width: 120, height: 28)
        content.addSubview(openButton)
        y += 40

        addSeparator()

        addLabel("热键", size: 15, weight: .semibold, height: 22)
        let checkbox = NSButton(checkboxWithTitle: "启用 F1 / F3 / F4 热键", target: self, action: #selector(toggleFunctionKeys))
        checkbox.font = NSFont.systemFont(ofSize: 13)
        checkbox.frame = NSRect(x: 24, y: y, width: size.width - 48, height: 20)
        content.addSubview(checkbox)
        fKeyCheckbox = checkbox
        y += 22

        addLabel("F 键会接管键盘上的亮度 / 调度中心键，默认关闭，用 ⌘⇧1 / ⌘⇧2 / ⌘⇧O 即可。",
                 size: 11, color: .secondaryLabelColor, height: 30)
        y += 8

        addSeparator()

        addLabel("钉图", size: 15, weight: .semibold, height: 22)
        let opacityTitle = addLabel("新钉图的不透明度", size: 12, height: 20)
        _ = opacityTitle

        let slider = NSSlider(value: 100, minValue: 40, maxValue: 100, target: self, action: #selector(opacityChanged))
        slider.frame = NSRect(x: 24, y: y, width: size.width - 120, height: 24)
        content.addSubview(slider)
        opacitySlider = slider

        let valueLabel = NSTextField(labelWithString: "100%")
        valueLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)
        valueLabel.textColor = .secondaryLabelColor
        valueLabel.frame = NSRect(x: size.width - 84, y: y + 3, width: 60, height: 18)
        content.addSubview(valueLabel)
        opacityValueLabel = valueLabel
        y += 34

        addSeparator()

        addLabel("权限", size: 15, weight: .semibold, height: 22)
        let permission = NSTextField(labelWithString: "")
        permission.font = NSFont.systemFont(ofSize: 12)
        permission.frame = NSRect(x: 24, y: y, width: size.width - 200, height: 20)
        content.addSubview(permission)
        permissionLabel = permission

        let permissionButton = NSButton(title: "打开系统设置", target: self, action: #selector(openPermission))
        permissionButton.bezelStyle = .rounded
        permissionButton.frame = NSRect(x: size.width - 168, y: y - 3, width: 144, height: 28)
        content.addSubview(permissionButton)
        y += 36

        addSeparator()

        addLabel("快捷键", size: 15, weight: .semibold, height: 22)
        let shortcuts = """
        截图  ⌘⇧1        截图并取字  ⌘⇧O
        钉剪贴板  ⌘⇧2     显隐全部钉图  ⌘⇧H
        快速保存窗口  ⌘⌥1   取色器  ⌘⌥C
        屏幕标尺  ⌘⌥R

        截图界面内：⏎ 复制 · ⌘S 保存 · ⌘T 钉图 · ⌘O 取字
        ⌘Z 撤销标注 · ⌘L 滚动截图 · C 复制光标处颜色
        """
        let shortcutLabel = NSTextField(labelWithString: shortcuts)
        shortcutLabel.font = NSFont.monospacedSystemFont(ofSize: 11, weight: .regular)
        shortcutLabel.textColor = .secondaryLabelColor
        shortcutLabel.maximumNumberOfLines = 0
        shortcutLabel.frame = NSRect(x: 24, y: y, width: size.width - 48, height: 84)
        content.addSubview(shortcutLabel)
        y += 92

        let close = NSButton(title: "完成", target: self, action: #selector(closeWindow))
        close.bezelStyle = .rounded
        close.keyEquivalent = "\r"
        close.frame = NSRect(x: size.width - 108, y: size.height - 44, width: 84, height: 28)
        content.addSubview(close)

        window.contentView = content
        self.window = window
    }

    private func refresh() {
        pathValueLabel?.stringValue = Prefs.shared.saveDirectory.path
        fKeyCheckbox?.state = Prefs.shared.useFunctionKeys ? .on : .off
        let percent = Int(Prefs.shared.pinOpacity * 100)
        opacitySlider?.doubleValue = Double(percent)
        opacityValueLabel?.stringValue = "\(percent)%"
        let granted = ScreenCapturer.hasPermission
        permissionLabel?.stringValue = granted ? "屏幕录制权限：已授权" : "屏幕录制权限：未授权"
        permissionLabel?.textColor = granted ? .systemGreen : .systemOrange
    }

    @objc private func chooseDirectory() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.directoryURL = Prefs.shared.saveDirectory
        panel.prompt = "选择"
        panel.begin { [weak self] response in
            guard response == .OK, let url = panel.url else { return }
            Prefs.shared.saveDirectory = url
            self?.refresh()
        }
    }

    @objc private func openDirectory() {
        NSWorkspace.shared.open(Prefs.shared.saveDirectory)
    }

    @objc private func toggleFunctionKeys() {
        Prefs.shared.useFunctionKeys = (fKeyCheckbox?.state == .on)
        (NSApp.delegate as? AppDelegate)?.reregisterHotKeys()
        Toast.show(Prefs.shared.useFunctionKeys ? "已启用 F1 / F3 / F4" : "已关闭 F 键热键")
    }

    @objc private func opacityChanged() {
        let percent = Int(opacitySlider?.doubleValue ?? 100)
        opacityValueLabel?.stringValue = "\(percent)%"
        Prefs.shared.pinOpacity = CGFloat(percent) / 100
    }

    @objc private func openPermission() {
        SystemSettings.openScreenRecording()
    }

    @objc private func closeWindow() {
        window?.orderOut(nil)
    }

    func windowWillClose(_ notification: Notification) {
        // 保留窗口实例，下次打开更快。
    }
}
