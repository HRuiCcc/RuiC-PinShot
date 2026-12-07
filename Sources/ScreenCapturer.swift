//
//  ScreenCapturer.swift
//  PinShot
//
//  ScreenCaptureKit 抓屏（系统框架，不打包任何第三方库）。
//

import Cocoa
import ScreenCaptureKit

final class ScreenCapturer {
    static let shared = ScreenCapturer()

    private init() {}

    static var hasPermission: Bool {
        CGPreflightScreenCaptureAccess()
    }

    /// 弹一次系统权限请求（只在被拒绝时调用）。
    static func requestPermission() {
        CGRequestScreenCaptureAccess()
    }

    /// 抓取所有显示器的当前画面。key = CGDirectDisplayID。
    func captureAllDisplays() async throws -> [CGDirectDisplayID: CGImage] {
        let content: SCShareableContent
        do {
            content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        } catch {
            throw SnipError.captureFailed(error.localizedDescription)
        }

        var result: [CGDirectDisplayID: CGImage] = [:]
        for display in content.displays {
            do {
                let image = try await capture(display: display)
                result[display.displayID] = image
            } catch {
                NSLog("PinShot: 显示器 \(display.displayID) 抓取失败：\(error.localizedDescription)")
            }
        }
        guard !result.isEmpty else {
            throw SnipError.captureFailed("没有可用的显示器画面")
        }
        return result
    }

    /// 抓取单块显示器（滚动截图用）。
    func captureDisplay(id: CGDirectDisplayID) async throws -> CGImage {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        guard let display = content.displays.first(where: { $0.displayID == id }) else {
            throw SnipError.captureFailed("找不到显示器 \(id)")
        }
        return try await capture(display: display)
    }

    private func capture(display: SCDisplay) async throws -> CGImage {
        // SCDisplay.width / height 已经是像素尺寸；用物理像素兜底，避免高分屏糊。
        let pixelWidth = CGDisplayPixelsWide(display.displayID)
        let pixelHeight = CGDisplayPixelsHigh(display.displayID)
        let width = max(display.width, pixelWidth > 0 ? pixelWidth : display.width)
        let height = max(display.height, pixelHeight > 0 ? pixelHeight : display.height)

        let configuration = SCStreamConfiguration()
        configuration.width = width
        configuration.height = height
        configuration.showsCursor = false
        configuration.captureResolution = .best
        configuration.scalesToFit = false
        configuration.preservesAspectRatio = true

        // 不排除任何窗口：钉在桌面上的截图会一起被截进来，这正是「继续截」需要的效果。
        let filter = SCContentFilter(display: display, excludingWindows: [])
        return try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration)
    }
}
