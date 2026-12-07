#!/usr/bin/env swift
//
// 生成 PinShot 的应用图标（1024×1024 PNG）。
// 用法：swift tools/make_icon.swift Resources/AppIcon-1024.png
//

import Cocoa

let size = 1024
let canvas = CGSize(width: size, height: size)

guard let context = CGContext(
    data: nil,
    width: size,
    height: size,
    bitsPerComponent: 8,
    bytesPerRow: 0,
    space: CGColorSpaceCreateDeviceRGB(),
    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
) else {
    fputs("无法创建画布\n", stderr)
    exit(1)
}

context.setAllowsAntialiasing(true)

// 背景：深色圆角方块（macOS 图标安全区）
let background = CGRect(x: 72, y: 72, width: 880, height: 880)
let backgroundPath = CGPath(roundedRect: background, cornerWidth: 200, cornerHeight: 200, transform: nil)
context.addPath(backgroundPath)
context.clip()

let gradient = CGGradient(
    colorsSpace: CGColorSpaceCreateDeviceRGB(),
    colors: [
        CGColor(srgbRed: 0.055, green: 0.075, blue: 0.11, alpha: 1),
        CGColor(srgbRed: 0.13, green: 0.17, blue: 0.24, alpha: 1),
    ] as CFArray,
    locations: [0, 1]
)!
context.drawLinearGradient(
    gradient,
    start: CGPoint(x: 120, y: 940),
    end: CGPoint(x: 900, y: 120),
    options: []
)

// 取景框四角
let inset: CGFloat = 250
let arm: CGFloat = 170
let top = CGFloat(size) - inset
let right = CGFloat(size) - inset
let lineWidth: CGFloat = 46

context.setStrokeColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.94))
context.setLineWidth(lineWidth)
context.setLineCap(.round)
context.setLineJoin(.round)

let corners: [(CGPoint, CGPoint, CGPoint)] = [
    (CGPoint(x: inset, y: top - arm), CGPoint(x: inset, y: top), CGPoint(x: inset + arm, y: top)),
    (CGPoint(x: right - arm, y: top), CGPoint(x: right, y: top), CGPoint(x: right, y: top - arm)),
    (CGPoint(x: inset, y: inset + arm), CGPoint(x: inset, y: inset), CGPoint(x: inset + arm, y: inset)),
    (CGPoint(x: right - arm, y: inset), CGPoint(x: right, y: inset), CGPoint(x: right, y: inset + arm)),
]
for (first, corner, last) in corners {
    context.move(to: first)
    context.addLine(to: corner)
    context.addLine(to: last)
    context.strokePath()
}

// 中间一条细的取景横线（选区基线）
context.setStrokeColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.30))
context.setLineWidth(10)
context.move(to: CGPoint(x: inset + arm + 40, y: 512))
context.addLine(to: CGPoint(x: right - arm - 40, y: 512))
context.strokePath()

// 图钉：红头 + 灰针，落在右下角
let pinCenter = CGPoint(x: 660, y: 360)
let pinRadius: CGFloat = 86

let pinGradient = CGGradient(
    colorsSpace: CGColorSpaceCreateDeviceRGB(),
    colors: [
        CGColor(srgbRed: 1.0, green: 0.36, blue: 0.30, alpha: 1),
        CGColor(srgbRed: 0.86, green: 0.16, blue: 0.14, alpha: 1),
    ] as CFArray,
    locations: [0, 1]
)!
context.saveGState()
context.addEllipse(in: CGRect(
    x: pinCenter.x - pinRadius,
    y: pinCenter.y - pinRadius,
    width: pinRadius * 2,
    height: pinRadius * 2
))
context.clip()
context.drawLinearGradient(
    pinGradient,
    start: CGPoint(x: pinCenter.x - pinRadius, y: pinCenter.y + pinRadius),
    end: CGPoint(x: pinCenter.x + pinRadius, y: pinCenter.y - pinRadius),
    options: []
)
context.restoreGState()

// 针
context.setStrokeColor(CGColor(srgbRed: 0.72, green: 0.76, blue: 0.82, alpha: 1))
context.setLineWidth(34)
context.setLineCap(.round)
context.move(to: CGPoint(x: pinCenter.x, y: pinCenter.y - pinRadius + 12))
context.addLine(to: CGPoint(x: pinCenter.x - 34, y: pinCenter.y - pinRadius - 84))
context.strokePath()

// 高光
context.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.35))
context.fillEllipse(in: CGRect(
    x: pinCenter.x - 46,
    y: pinCenter.y + 14,
    width: 34,
    height: 26
))

// 导出 PNG
guard let image = context.makeImage() else {
    fputs("无法生成图像\n", stderr)
    exit(1)
}
let outputPath = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "AppIcon-1024.png"
let rep = NSBitmapImageRep(cgImage: image)
rep.size = NSSize(width: canvas.width, height: canvas.height)
guard let data = rep.representation(using: .png, properties: [:]) else {
    fputs("PNG 编码失败\n", stderr)
    exit(1)
}
do {
    try data.write(to: URL(fileURLWithPath: outputPath))
    print("已生成 \(outputPath)")
} catch {
    fputs("写入失败：\(error)\n", stderr)
    exit(1)
}
