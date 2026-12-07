//
//  ScreenRecorder.swift
//  PinShot
//
//  选区录屏：ScreenCaptureKit 取帧 → AVAssetWriter 编码 H.264 MP4，含鼠标指针。
//

import Cocoa
import AVFoundation
import ScreenCaptureKit

final class ScreenRecorder: NSObject, SCStreamOutput, SCStreamDelegate {
    static let shared = ScreenRecorder()

    private var stream: SCStream?
    private let sampleQueue = DispatchQueue(label: "com.hruiccc.pinshot.recorder")
    private var writer: AVAssetWriter?
    private var videoInput: AVAssetWriterInput?
    private var adaptor: AVAssetWriterInputPixelBufferAdaptor?
    private var startTime: CMTime?
    private var pausedTotal: CMTime = .zero
    private var pauseBegan: CMTime?
    private var paused = false
    private var pausedUI = false
    private var isRecording = false
    private var outputURL: URL?
    private var controlBar: RecordControlBar?
    private var tickTimer: Timer?
    private var startedAt: Date?
    private var pausedSeconds: TimeInterval = 0
    private var pauseStartedAt: Date?
    private var frameCount = 0
    private var screenFrame: NSRect = .zero

    private override init() { super.init() }

    var isActive: Bool { isRecording }

    // MARK: - 开始

    func start(screen: NSScreen, rectInScreen: CGRect, anchor: NSRect) {
        guard !isRecording else { return }
        guard ScreenCapturer.hasPermission else {
            Toast.show("录制需要屏幕录制权限")
            return
        }
        screenFrame = screen.frame
        Toast.show("正在准备录制…", duration: 1)

        Task {
            do {
                let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
                guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber,
                      let displayID = CGDirectDisplayID(exactly: number.uint32Value),
                      let display = content.displays.first(where: { $0.displayID == displayID }) else {
                    throw SnipError.captureFailed("找不到显示器")
                }

                let scale = CGFloat(display.width) / screen.frame.width
                var pixelRect = CGRect(
                    x: rectInScreen.minX * scale,
                    y: rectInScreen.minY * scale,
                    width: rectInScreen.width * scale,
                    height: rectInScreen.height * scale
                ).integral
                let width = max(2, Int(pixelRect.width) & ~1)
                let height = max(2, Int(pixelRect.height) & ~1)
                pixelRect.size = CGSize(width: width, height: height)

                let configuration = SCStreamConfiguration()
                configuration.sourceRect = pixelRect
                configuration.width = width
                configuration.height = height
                configuration.showsCursor = true
                configuration.minimumFrameInterval = CMTime(value: 1, timescale: 30)
                configuration.pixelFormat = kCVPixelFormatType_32BGRA
                configuration.scalesToFit = false
                configuration.queueDepth = 4
                configuration.captureResolution = .best

                let filter = SCContentFilter(display: display, excludingWindows: [])
                let stream = SCStream(filter: filter, configuration: configuration, delegate: self)
                try stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: sampleQueue)

                let url = self.makeOutputURL()
                let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
                let settings: [String: Any] = [
                    AVVideoCodecKey: AVVideoCodecType.h264,
                    AVVideoWidthKey: width,
                    AVVideoHeightKey: height,
                    AVVideoCompressionPropertiesKey: [
                        AVVideoAverageBitRateKey: max(2_000_000, width * height * 4),
                        AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel,
                        AVVideoExpectedSourceFrameRateKey: 30,
                    ],
                ]
                let input = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
                input.expectsMediaDataInRealTime = true
                let adaptor = AVAssetWriterInputPixelBufferAdaptor(
                    assetWriterInput: input,
                    sourcePixelBufferAttributes: [
                        kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                        kCVPixelBufferWidthKey as String: width,
                        kCVPixelBufferHeightKey as String: height,
                    ]
                )
                guard writer.canAdd(input) else {
                    throw SnipError.captureFailed("无法初始化视频编码")
                }
                writer.add(input)
                writer.startWriting()
                writer.startSession(atSourceTime: .zero)

                self.sampleQueue.sync {
                    self.writer = writer
                    self.videoInput = input
                    self.adaptor = adaptor
                    self.outputURL = url
                    self.startTime = nil
                    self.pausedTotal = .zero
                    self.pauseBegan = nil
                    self.paused = false
                    self.isRecording = true
                    self.frameCount = 0
                }

                try await stream.startCapture()
                await MainActor.run {
                    self.stream = stream
                    self.startedAt = Date()
                    self.pausedSeconds = 0
                    self.pauseStartedAt = nil
                    let bar = RecordControlBar(anchor: anchor)
                    bar.onStop = { [weak self] in self?.stop() }
                    bar.onTogglePause = { [weak self] in self?.togglePause() }
                    self.controlBar = bar
                    bar.orderFrontRegardless()
                    self.tickTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
                        self?.updateTick()
                    }
                    RunLoop.main.add(self.tickTimer!, forMode: .common)
                    Toast.show("开始录制 · 再按 ⌘⇧R 或点控制条停止", duration: 2)
                }
            } catch {
                await MainActor.run {
                    self.cleanupAfterFailure()
                    Toast.show("录制失败：\(error.localizedDescription)", duration: 3)
                }
            }
        }
    }

    private func makeOutputURL() -> URL {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd_HH-mm-ss-SSS"
        let directory = Prefs.shared.saveDirectory
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory.appendingPathComponent("Record_\(formatter.string(from: Date())).mp4")
    }

    // MARK: - 帧

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen, isRecording else { return }
        guard CMSampleBufferIsValid(sampleBuffer),
              let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }

        let sampleTime = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)

        if startTime == nil {
            startTime = sampleTime
        }
        guard let startTime else { return }

        if paused {
            if pauseBegan == nil { pauseBegan = sampleTime }
            return
        }
        if let began = pauseBegan {
            pausedTotal = CMTimeAdd(pausedTotal, CMTimeSubtract(sampleTime, began))
            pauseBegan = nil
        }

        guard let adaptor, let input = adaptor.assetWriterInput as AVAssetWriterInput? else { return }
        guard input.isReadyForMoreMediaData else { return }

        var outputTime = CMTimeSubtract(CMTimeSubtract(sampleTime, startTime), pausedTotal)
        if outputTime.value < 0 { outputTime = .zero }

        adaptor.append(pixelBuffer, withPresentationTime: outputTime)
        frameCount += 1
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        NSLog("PinShot: SCStream 停止：\(error.localizedDescription)")
        DispatchQueue.main.async {
            if self.isRecording {
                self.stop()
            }
        }
    }

    // MARK: - 暂停 / 停止

    func togglePause() {
        guard isRecording else { return }
        let newValue = !pausedUI
        pausedUI = newValue
        sampleQueue.sync { self.paused = newValue }
        if newValue {
            pauseStartedAt = Date()
            controlBar?.setPaused(true)
            Toast.show("已暂停录制")
        } else {
            if let began = pauseStartedAt {
                pausedSeconds += Date().timeIntervalSince(began)
            }
            pauseStartedAt = nil
            controlBar?.setPaused(false)
        }
    }

    private func updateTick() {
        guard isRecording, let startedAt else { return }
        var elapsed = Date().timeIntervalSince(startedAt)
        elapsed -= pausedSeconds
        if let pauseStartedAt, paused {
            elapsed -= Date().timeIntervalSince(pauseStartedAt)
        }
        controlBar?.updateElapsed(max(0, elapsed))
    }

    func stop() {
        guard isRecording else { return }
        sampleQueue.sync { self.isRecording = false }
        tickTimer?.invalidate()
        tickTimer = nil
        controlBar?.orderOut(nil)
        controlBar?.close()
        controlBar = nil

        let stream = self.stream
        self.stream = nil
        stream?.stopCapture { _ in }

        guard let url = outputURL else { return }
        sampleQueue.async {
            guard let writer = self.writer, let input = self.videoInput else { return }
            input.markAsFinished()
            writer.finishWriting {
                let finalURL = url
                DispatchQueue.main.async {
                    if writer.status == .completed {
                        Toast.show("录制完成：\(finalURL.lastPathComponent)", duration: 3)
                    } else {
                        Toast.show("录制保存失败：\(writer.error?.localizedDescription ?? "未知错误")", duration: 3)
                    }
                    self.cleanup()
                }
            }
        }
    }

    private func cleanup() {
        pausedUI = false
        writer = nil
        videoInput = nil
        adaptor = nil
        outputURL = nil
        startTime = nil
        pausedTotal = .zero
        pauseBegan = nil
        paused = false
        frameCount = 0
        startedAt = nil
        pausedSeconds = 0
        pauseStartedAt = nil
    }

    private func cleanupAfterFailure() {
        cleanup()
        controlBar?.close()
        controlBar = nil
        tickTimer?.invalidate()
        tickTimer = nil
    }
}

// MARK: - 录制控制条

final class RecordControlBar: NSPanel {
    var onStop: (() -> Void)?
    var onTogglePause: (() -> Void)?

    private var timeLabel: NSTextField?
    private var pauseButton: NSButton?
    private var dot: NSView?

    init(anchor: NSRect) {
        let size = NSSize(width: 320, height: 46)
        var origin = NSPoint(x: anchor.midX - size.width / 2, y: anchor.minY - size.height - 14)
        let screen = NSScreen.screens.first { $0.frame.intersects(anchor) } ?? NSScreen.main
        if let visible = screen?.visibleFrame, origin.y < visible.minY + 8 {
            origin.y = anchor.maxY + 14
        }
        super.init(
            contentRect: NSRect(origin: origin, size: size),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        level = .floating
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        isFloatingPanel = true
        hidesOnDeactivate = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        isReleasedWhenClosed = false

        let content = NSView(frame: NSRect(origin: .zero, size: size))
        content.wantsLayer = true
        content.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.84).cgColor
        content.layer?.cornerRadius = 12
        content.layer?.borderWidth = 0.5
        content.layer?.borderColor = NSColor.white.withAlphaComponent(0.16).cgColor

        let dot = NSView(frame: NSRect(x: 16, y: 19, width: 9, height: 9))
        dot.wantsLayer = true
        dot.layer?.backgroundColor = NSColor.systemRed.cgColor
        dot.layer?.cornerRadius = 4.5
        content.addSubview(dot)
        self.dot = dot

        let label = NSTextField(labelWithString: "00:00")
        label.font = NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .semibold)
        label.textColor = .white
        label.frame = NSRect(x: 32, y: 14, width: 80, height: 18)
        content.addSubview(label)
        timeLabel = label

        let pause = NSButton(title: "暂停", target: self, action: #selector(pauseTapped))
        pause.bezelStyle = .rounded
        pause.controlSize = .small
        pause.frame = NSRect(x: 150, y: 8, width: 64, height: 28)
        content.addSubview(pause)
        pauseButton = pause

        let stop = NSButton(title: "停止", target: self, action: #selector(stopTapped))
        stop.bezelStyle = .rounded
        stop.controlSize = .small
        stop.frame = NSRect(x: 220, y: 8, width: 64, height: 28)
        content.addSubview(stop)

        contentView = content
    }

    override var canBecomeKey: Bool { true }

    func updateElapsed(_ seconds: TimeInterval) {
        let total = Int(seconds.rounded())
        let minutes = total / 60
        let secs = total % 60
        timeLabel?.stringValue = String(format: "%02d:%02d", minutes, secs)
    }

    func setPaused(_ isPaused: Bool) {
        pauseButton?.title = isPaused ? "继续" : "暂停"
        dot?.layer?.backgroundColor = isPaused
            ? NSColor.systemOrange.cgColor
            : NSColor.systemRed.cgColor
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 {
            onStop?()
        }
    }

    @objc private func pauseTapped() { onTogglePause?() }
    @objc private func stopTapped() { onStop?() }
}
