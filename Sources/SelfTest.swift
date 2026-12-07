//
//  SelfTest.swift
//  PinShot
//
//  无界面自检：验证 OCR、像素化、屏幕信息与权限。构建脚本会跑一遍。
//

import Cocoa

enum SelfTest {
    static func run() {
        print("== PinShot 自检 ==")

        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "dev"
        print("版本: \(version)")

        print("显示器:")
        for screen in NSScreen.screens {
            print("  - \(screen.localizedName) \(Int(screen.frame.width))×\(Int(screen.frame.height)) 点 @\(screen.backingScaleFactor)x")
        }
        print("屏幕录制权限: \(ScreenCapturer.hasPermission ? "已授权" : "未授权（首次运行需在系统设置里勾选）")")

        guard let image = makeTestImage() else {
            print("❌ 生成测试图片失败")
            exit(1)
        }

        var recognized = ""
        let semaphore = DispatchSemaphore(value: 0)
        DispatchQueue.global(qos: .userInitiated).async {
            recognized = OCRService.shared.recognizeText(in: image)
            semaphore.signal()
        }
        if semaphore.wait(timeout: .now() + 40) == .timedOut {
            print("❌ OCR 超时")
            exit(1)
        }

        print("OCR 结果:")
        print(recognized.isEmpty ? "  （空）" : recognized)
        var passed = recognized.contains("Hello") && recognized.contains("世界")
        print(passed ? "✅ OCR 通过" : "❌ OCR 未通过")

        if let pixelated = ImageEffects.pixelated(image, blockSize: 12) {
            print("✅ 像素化（马赛克）通过 \(pixelated.width)×\(pixelated.height)")
        } else {
            print("❌ 像素化失败")
            passed = false
        }

        let png = pngData(from: image)
        if let png, png.count > 100 {
            print("✅ PNG 编码通过 \(png.count) 字节")
        } else {
            print("❌ PNG 编码失败")
            passed = false
        }

        if let textImage = TextImageRenderer.render(text: "剪贴板文字钉图测试\n第二行：PinShot") {
            print("✅ 文字转钉图通过 \(textImage.width)×\(textImage.height)")
        } else {
            print("❌ 文字转钉图失败")
            passed = false
        }

        if let color = pixelColor(in: image, at: CGPoint(x: 4, y: 4), viewSize: CGSize(width: image.width, height: image.height)) {
            print("✅ 取色通过 \(hexString(from: color))")
        } else {
            print("❌ 取色失败")
            passed = false
        }

        print(passed ? "自检全部通过 ✅" : "自检存在失败项 ❌")
        exit(passed ? 0 : 1)
    }

    static func makeTestImage() -> CGImage? {
        let size = NSSize(width: 900, height: 240)
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: Int(size.width),
            pixelsHigh: Int(size.height),
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else { return nil }
        rep.size = size

        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        guard let context = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
        NSGraphicsContext.current = context

        NSColor.white.setFill()
        NSRect(origin: .zero, size: size).fill()

        let text = "PinShot 世界 Hello World 2026"
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 42, weight: .semibold),
            .foregroundColor: NSColor.black,
        ]
        (text as NSString).draw(at: NSPoint(x: 40, y: 96), withAttributes: attributes)

        return rep.cgImage
    }
}
