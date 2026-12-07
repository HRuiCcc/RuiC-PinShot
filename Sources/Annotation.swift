//
//  Annotation.swift
//  PinShot
//
//  截图上的标注：矩形、椭圆、箭头、文字、马赛克。
//  同一套绘制代码既用于屏幕实时预览（flipped 坐标系），也用于导出渲染（左下原点）。
//

import Cocoa

enum AnnotationKind {
    case rectangle(CGRect)
    case ellipse(CGRect)
    case arrow(from: CGPoint, to: CGPoint)
    case text(String, topLeft: CGPoint)
    case mosaic(CGRect)
}

struct Annotation {
    var kind: AnnotationKind
    var color: NSColor
    var lineWidth: CGFloat = 2.5
    var fontSize: CGFloat = 17

    /// 标注占据的区域（用于命中测试与撤销范围）。
    var bounds: CGRect {
        switch kind {
        case .rectangle(let rect), .ellipse(let rect), .mosaic(let rect):
            return rect.insetBy(dx: -lineWidth, dy: -lineWidth)
        case .arrow(let from, let to):
            return CGRect(x: min(from.x, to.x), y: min(from.y, to.y),
                          width: abs(to.x - from.x), height: abs(to.y - from.y))
                .insetBy(dx: -lineWidth * 2, dy: -lineWidth * 2)
        case .text(_, let point):
            return CGRect(x: point.x, y: point.y, width: 1, height: fontSize * 1.4)
        }
    }
}

enum AnnotationPalette {
    static let colors: [NSColor] = [
        NSColor(srgbRed: 1.00, green: 0.27, blue: 0.23, alpha: 1), // 红
        NSColor(srgbRed: 1.00, green: 0.84, blue: 0.25, alpha: 1), // 黄
        NSColor(srgbRed: 0.30, green: 0.85, blue: 0.45, alpha: 1), // 绿
        NSColor(srgbRed: 0.25, green: 0.60, blue: 1.00, alpha: 1), // 蓝
        NSColor.white,                                             // 白
    ]
}

enum AnnotationRenderer {
    private static func convert(_ point: CGPoint, flipHeight: CGFloat?) -> CGPoint {
        guard let height = flipHeight else { return point }
        return CGPoint(x: point.x, y: height - point.y)
    }

    private static func convert(_ rect: CGRect, flipHeight: CGFloat?) -> CGRect {
        guard let height = flipHeight else { return rect }
        return CGRect(x: rect.minX, y: height - rect.maxY, width: rect.width, height: rect.height)
    }

    /// - Parameters:
    ///   - flipHeight: nil 表示当前已经是 flipped 坐标系（屏幕预览）；否则为画布高度（导出渲染）。
    ///   - scale: 点 → 像素的倍率。
    ///   - canvasRect: 画布尺寸（马赛克需要整图铺底）。
    ///   - pixelated: 预先像素化的整图（懒加载）。
    static func draw(
        _ annotation: Annotation,
        flipHeight: CGFloat?,
        scale: CGFloat,
        canvasRect: CGRect,
        pixelated: CGImage?
    ) {
        guard let context = NSGraphicsContext.current else { return }
        context.saveGraphicsState()
        defer { context.restoreGraphicsState() }

        let lineWidth = annotation.lineWidth * scale
        annotation.color.setStroke()

        switch annotation.kind {
        case .rectangle(let rect):
            let path = NSBezierPath(roundedRect: convert(rect, flipHeight: flipHeight), xRadius: 0, yRadius: 0)
            path.lineWidth = lineWidth
            path.stroke()

        case .ellipse(let rect):
            let path = NSBezierPath(ovalIn: convert(rect, flipHeight: flipHeight))
            path.lineWidth = lineWidth
            path.stroke()

        case .arrow(let from, let to):
            let start = convert(from, flipHeight: flipHeight)
            let end = convert(to, flipHeight: flipHeight)
            let path = NSBezierPath()
            path.move(to: start)
            path.line(to: end)
            path.lineWidth = lineWidth
            path.lineCapStyle = .round
            path.stroke()

            let angle = atan2(end.y - start.y, end.x - start.x)
            let headLength = max(14 * scale, lineWidth * 5.5)
            let headWidth = headLength * 0.78
            let perpendicular = CGPoint(x: -sin(angle), y: cos(angle))
            let tip = end
            let base = CGPoint(
                x: end.x - cos(angle) * headLength,
                y: end.y - sin(angle) * headLength
            )
            let left = CGPoint(
                x: base.x + perpendicular.x * headWidth / 2,
                y: base.y + perpendicular.y * headWidth / 2
            )
            let right = CGPoint(
                x: base.x - perpendicular.x * headWidth / 2,
                y: base.y - perpendicular.y * headWidth / 2
            )
            let head = NSBezierPath()
            head.move(to: tip)
            head.line(to: left)
            head.line(to: right)
            head.close()
            annotation.color.setFill()
            head.fill()

        case .text(let text, let topLeft):
            let paragraph = NSMutableParagraphStyle()
            paragraph.alignment = .left
            let fontSize = annotation.fontSize * scale
            let shadow = NSShadow()
            shadow.shadowColor = NSColor.black.withAlphaComponent(0.55)
            shadow.shadowBlurRadius = 2 * scale
            shadow.shadowOffset = NSSize(width: 0, height: -1 * scale)
            let attributes: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: fontSize, weight: .semibold),
                .foregroundColor: annotation.color,
                .paragraphStyle: paragraph,
                .shadow: shadow,
            ]
            let attributed = NSAttributedString(string: text, attributes: attributes)
            let size = attributed.size()
            let origin = convert(topLeft, flipHeight: flipHeight)
            let drawPoint: CGPoint
            if flipHeight == nil {
                drawPoint = origin
            } else {
                drawPoint = CGPoint(x: origin.x, y: origin.y - size.height)
            }
            attributed.draw(at: drawPoint)

        case .mosaic(let rect):
            guard let pixelated else { break }
            let target = convert(rect, flipHeight: flipHeight)
            context.cgContext.saveGState()
            context.cgContext.clip(to: target)
            NSImage(cgImage: pixelated, size: canvasRect.size).draw(in: canvasRect)
            context.cgContext.restoreGState()
        }
    }
}

enum ImageEffects {
    /// 像素化整图（CIPixellate），用于马赛克预览与导出。
    static func pixelated(_ image: CGImage, blockSize: CGFloat = 14) -> CGImage? {
        let input = CIImage(cgImage: image)
        guard let filter = CIFilter(name: "CIPixellate") else { return nil }
        filter.setValue(input, forKey: kCIInputImageKey)
        filter.setValue(blockSize, forKey: kCIInputScaleKey)
        guard let output = filter.outputImage else { return nil }
        let context = CIContext(options: [.useSoftwareRenderer: false])
        return context.createCGImage(output, from: input.extent)
    }
}
