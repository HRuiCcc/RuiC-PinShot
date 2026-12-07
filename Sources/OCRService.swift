//
//  OCRService.swift
//  PinShot
//
//  Vision 文本识别：系统自带，支持中英文，模型无需下载。
//

import Cocoa
import Vision

final class OCRService {
    static let shared = OCRService()

    private init() {}

    /// 识别图片中的文字，按视觉行组织，保留表格的大致行结构。
    func recognizeText(in image: CGImage) -> String {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true

        let preferred = Locale.preferredLanguages
        let supportsChinese = preferred.contains { $0.hasPrefix("zh") }
        var languages = ["zh-Hans", "en-US"]
        if !supportsChinese { languages.reverse() }
        if let supported = try? request.supportedRecognitionLanguages() {
            let filtered = languages.filter { supported.contains($0) }
            if !filtered.isEmpty { request.recognitionLanguages = filtered }
        }

        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        do {
            try handler.perform([request])
        } catch {
            NSLog("PinShot: OCR 失败：\(error.localizedDescription)")
            return ""
        }

        let observations = request.results ?? []
        guard !observations.isEmpty else { return "" }
        return Self.composeLines(from: observations)
    }

    /// 把 Vision 的文本框按行重组：同一水平带内的片段按 x 排序后拼接。
    /// 中文之间不加空格，英文单词之间补空格。
    static func composeLines(from observations: [VNRecognizedTextObservation]) -> String {
        struct Piece {
            let text: String
            let box: CGRect
            let height: CGFloat
        }

        var pieces: [Piece] = []
        for observation in observations {
            guard let candidate = observation.topCandidates(1).first else { continue }
            let text = candidate.string.trimmingCharacters(in: .whitespacesAndNewlines)
            if text.isEmpty { continue }
            pieces.append(Piece(text: text, box: observation.boundingBox, height: observation.boundingBox.height))
        }
        guard !pieces.isEmpty else { return "" }

        // 以平均字高的一半作为「同一行」的容差。
        let averageHeight = pieces.reduce(CGFloat(0)) { $0 + $1.height } / CGFloat(pieces.count)
        let tolerance = max(averageHeight * 0.55, 0.004)

        // 自上而下排序（boundingBox 原点在左下，y 越大越靠上）。
        pieces.sort { lhs, rhs in
            abs(lhs.box.midY - rhs.box.midY) > tolerance
                ? lhs.box.midY > rhs.box.midY
                : lhs.box.minX < rhs.box.minX
        }

        var lines: [[Piece]] = []
        for piece in pieces {
            if var last = lines.last,
               let reference = last.first,
               abs(reference.box.midY - piece.box.midY) <= tolerance {
                last.append(piece)
                lines[lines.count - 1] = last
            } else {
                lines.append([piece])
            }
        }

        let cjk = CharacterSet(charactersIn: "\u{4E00}"..."\u{9FFF}")
            .union(CharacterSet(charactersIn: "\u{3000}"..."\u{303F}"))
            .union(CharacterSet(charactersIn: "\u{FF00}"..."\u{FFEF}"))

        var output: [String] = []
        for line in lines {
            let sorted = line.sorted { $0.box.minX < $1.box.minX }
            var text = ""
            for piece in sorted {
                if let lastChar = text.last, let firstChar = piece.text.first {
                    let needsSpace = !cjk.contains(lastChar.unicodeScalars.first!)
                        && !cjk.contains(firstChar.unicodeScalars.first!)
                    if needsSpace { text.append(" ") }
                }
                text.append(piece.text)
            }
            if !text.isEmpty { output.append(text) }
        }
        return output.joined(separator: "\n")
    }
}
