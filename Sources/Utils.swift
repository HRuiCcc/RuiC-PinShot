//
//  Utils.swift
//  PinShot
//
//  通用工具：几何、图片、剪贴板、保存、轻提示。
//

import Cocoa
import UniformTypeIdentifiers

enum AppInfo {
    static let name = "PinShot"
    static let bundleID = "com.hruiccc.pinshot"
    /// 内存中不存在任何后台渲染进程，全部由系统框架完成。
    static let tagline = "轻量截图 · 钉图 · 取字"
}

func clamp<T: Comparable>(_ value: T, _ lower: T, _ upper: T) -> T {
    min(max(value, lower), upper)
}

extension CGRect {
    var center: CGPoint { CGPoint(x: midX, y: midY) }

    /// 把矩形限制在 bounds 内（尽量保持尺寸）。
    func clampedInside(_ bounds: CGRect) -> CGRect {
        var r = self
        if r.width > bounds.width { r.size.width = bounds.width }
        if r.height > bounds.height { r.size.height = bounds.height }
        r.origin.x = clamp(r.origin.x, bounds.minX, bounds.maxX - r.width)
        r.origin.y = clamp(r.origin.y, bounds.minY, bounds.maxY - r.height)
        return r
    }
}

/// 屏幕点尺寸 → 图片像素尺寸的缩放系数。
extension CGImage {
    func scaleFactor(forPointSize size: CGSize) -> CGFloat {
        guard size.width > 0 else { return 1 }
        return CGFloat(width) / size.width
    }
}

func makeNSImage(_ cgImage: CGImage, pointSize: CGSize) -> NSImage {
    NSImage(cgImage: cgImage, size: pointSize)
}

func pngData(from image: CGImage) -> Data? {
    let rep = NSBitmapImageRep(cgImage: image)
    rep.size = NSSize(width: image.width, height: image.height)
    return rep.representation(using: .png, properties: [:])
}

@discardableResult
func copyImageToPasteboard(_ image: CGImage) -> Bool {
    let pasteboard = NSPasteboard.general
    pasteboard.clearContents()
    var wrote = false
    if let data = pngData(from: image) {
        wrote = pasteboard.setData(data, forType: .png) || wrote
    }
    let nsImage = NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height))
    wrote = pasteboard.writeObjects([nsImage]) || wrote
    return wrote
}

@discardableResult
func copyTextToPasteboard(_ text: String) -> Bool {
    let pasteboard = NSPasteboard.general
    pasteboard.clearContents()
    return pasteboard.setString(text, forType: .string)
}

enum ImageFile {
    static func timestampedName(prefix: String = "Snip") -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd_HH-mm-ss-SSS"
        return "\(prefix)_\(formatter.string(from: Date())).png"
    }

    /// 保存 PNG，返回最终路径。
    @discardableResult
    static func save(_ image: CGImage, to directory: URL, name: String? = nil) throws -> URL {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let fileName = name ?? timestampedName()
        var url = directory.appendingPathComponent(fileName)
        var index = 2
        while FileManager.default.fileExists(atPath: url.path) {
            let base = fileName.replacingOccurrences(of: ".png", with: "")
            url = directory.appendingPathComponent("\(base)_\(index).png")
            index += 1
        }
        guard let data = pngData(from: image) else { throw SnipError.imageEncodeFailed }
        try data.write(to: url)
        return url
    }
}

enum SnipError: LocalizedError {
    case noScreenRecordingPermission
    case captureFailed(String)
    case imageEncodeFailed
    case emptySelection

    var errorDescription: String? {
        switch self {
        case .noScreenRecordingPermission:
            return "需要「屏幕录制」权限才能截图"
        case .captureFailed(let message):
            return "截图失败：\(message)"
        case .imageEncodeFailed:
            return "图片编码失败"
        case .emptySelection:
            return "选区太小"
        }
    }
}

// MARK: - 轻提示（Toast）

/// 一个不抢焦点的小提示窗，1.8 秒后自动消失。
final class Toast {
    private static var current: Toast?
    private var panel: NSPanel
    private var dismissWorkItem: DispatchWorkItem?

    static func show(_ text: String, duration: TimeInterval = 1.8) {
        DispatchQueue.main.async {
            current?.close()
            let toast = Toast(text: text)
            current = toast
            toast.scheduleDismiss(after: duration)
        }
    }

    private init(text: String) {
        let label = NSTextField(labelWithString: text)
        label.font = NSFont.systemFont(ofSize: 13, weight: .medium)
        label.textColor = .white
        label.alignment = .center
        label.maximumNumberOfLines = 3
        label.lineBreakMode = .byTruncatingMiddle
        label.translatesAutoresizingMaskIntoConstraints = false

        let padding: CGFloat = 16
        let maxWidth: CGFloat = 520
        let fitted = label.sizeThatFits(NSSize(width: maxWidth - padding * 2, height: .greatestFiniteMagnitude))
        let width = min(maxWidth, max(120, fitted.width + padding * 2))
        let height = max(34, fitted.height + 18)

        let container = NSView(frame: NSRect(x: 0, y: 0, width: width, height: height))
        container.wantsLayer = true
        container.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.82).cgColor
        container.layer?.cornerRadius = 10
        label.frame = NSRect(x: padding, y: 9, width: width - padding * 2, height: height - 18)
        container.addSubview(label)

        let size = NSSize(width: width, height: height)
        let screen = NSScreen.main ?? NSScreen.screens.first
        let screenFrame = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let origin = NSPoint(
            x: screenFrame.midX - size.width / 2,
            y: screenFrame.minY + 96
        )
        panel = NSPanel(
            contentRect: NSRect(origin: origin, size: size),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.contentView = container
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.screenSaver.rawValue + 1)
        panel.ignoresMouseEvents = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.orderFrontRegardless()
    }

    private func scheduleDismiss(after duration: TimeInterval) {
        let item = DispatchWorkItem { [weak self] in self?.close() }
        dismissWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + duration, execute: item)
    }

    func close() {
        dismissWorkItem?.cancel()
        dismissWorkItem = nil
        panel.orderOut(nil)
        panel.close()
        if Toast.current === self { Toast.current = nil }
    }
}

// MARK: - 系统设置跳转

enum SystemSettings {
    static func openScreenRecording() {
        let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!
        NSWorkspace.shared.open(url)
    }
}

// MARK: - 像素取色

/// 从 picture 的 view 坐标取颜色（图片可能是 Retina 2x）。
func pixelColor(in image: CGImage, at point: CGPoint, viewSize: CGSize) -> NSColor? {
    guard viewSize.width > 0, viewSize.height > 0 else { return nil }
    let scaleX = CGFloat(image.width) / viewSize.width
    let scaleY = CGFloat(image.height) / viewSize.height
    let pixelX = Int(clamp(point.x * scaleX, 0, CGFloat(image.width - 1)))
    let pixelY = Int(clamp(point.y * scaleY, 0, CGFloat(image.height - 1)))

    guard let context = CGContext(
        data: nil,
        width: 1,
        height: 1,
        bitsPerComponent: 8,
        bytesPerRow: 4,
        space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else { return nil }

    context.translateBy(x: -CGFloat(pixelX), y: CGFloat(pixelY) - CGFloat(image.height) + 1)
    context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
    guard let data = context.data else { return nil }
    let bytes = data.bindMemory(to: UInt8.self, capacity: 4)
    return NSColor(
        srgbRed: CGFloat(bytes[0]) / 255,
        green: CGFloat(bytes[1]) / 255,
        blue: CGFloat(bytes[2]) / 255,
        alpha: CGFloat(bytes[3]) / 255
    )
}

func hexString(from color: NSColor) -> String {
    let rgb = color.usingColorSpace(.sRGB) ?? color
    return String(
        format: "#%02X%02X%02X",
        Int(round(clamp(rgb.redComponent, 0, 1) * 255)),
        Int(round(clamp(rgb.greenComponent, 0, 1) * 255)),
        Int(round(clamp(rgb.blueComponent, 0, 1) * 255))
    )
}

func rgbString(from color: NSColor) -> String {
    let rgb = color.usingColorSpace(.sRGB) ?? color
    return String(
        format: "RGB(%d, %d, %d)",
        Int(round(clamp(rgb.redComponent, 0, 1) * 255)),
        Int(round(clamp(rgb.greenComponent, 0, 1) * 255)),
        Int(round(clamp(rgb.blueComponent, 0, 1) * 255))
    )
}

// MARK: - 文本转图片（文字钉图）

enum TextImageRenderer {
    static func render(text: String, width: CGFloat = 420) -> CGImage? {
        let font = NSFont.systemFont(ofSize: 13)
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = .byWordWrapping
        let attributes: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: NSColor.black,
            .paragraphStyle: paragraph,
        ]
        let attributed = NSAttributedString(string: text, attributes: attributes)
        let contentWidth = width - 24
        let bounding = attributed.boundingRect(
            with: NSSize(width: contentWidth, height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading]
        )
        let textHeight = ceil(bounding.height)
        let height = max(56, textHeight + 24)

        let scale: CGFloat = 2
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: Int(width * scale),
            pixelsHigh: Int(height * scale),
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else { return nil }
        rep.size = NSSize(width: width, height: height)

        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        guard let context = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
        NSGraphicsContext.current = context
        NSColor.white.setFill()
        NSRect(x: 0, y: 0, width: width, height: height).fill()
        attributed.draw(
            with: NSRect(x: 12, y: height - textHeight - 12, width: contentWidth, height: textHeight),
            options: [.usesLineFragmentOrigin, .usesFontLeading]
        )
        return rep.cgImage
    }
}
