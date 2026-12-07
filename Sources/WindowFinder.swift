//
//  WindowFinder.swift
//  PinShot
//
//  根据鼠标位置找桌面上的窗口（用于滚轮选窗口、快速保存窗口）。
//

import Cocoa

enum WindowFinder {
    /// 鼠标下最上层的普通窗口，返回 Cocoa 全局坐标。
    static func windowRect(under point: NSPoint) -> NSRect? {
        guard let mainHeight = NSScreen.screens.first?.frame.height else { return nil }
        guard let list = CGWindowListCopyWindowInfo(
            [.optionOnScreenOnly, .excludeDesktopElements],
            kCGNullWindowID
        ) as? [[String: Any]] else { return nil }

        let myPID = ProcessInfo.processInfo.processIdentifier
        for info in list {
            if let layer = info[kCGWindowLayer as String] as? Int, layer != 0 { continue }
            if let pid = info[kCGWindowOwnerPID as String] as? Int, pid == Int(myPID) { continue }
            guard let dict = info[kCGWindowBounds as String] as? [String: Any],
                  let global = CGRect(dictionaryRepresentation: dict as CFDictionary) else { continue }
            let cocoa = NSRect(
                x: global.minX,
                y: mainHeight - global.maxY,
                width: global.width,
                height: global.height
            )
            if cocoa.contains(point), cocoa.width > 24, cocoa.height > 24 {
                return cocoa
            }
        }
        return nil
    }

    static func windowRectUnderMouse() -> NSRect? {
        windowRect(under: NSEvent.mouseLocation)
    }
}
