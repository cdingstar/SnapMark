import AppKit
import AVFoundation
import CoreMedia
import CoreImage
import ScreenCaptureKit

enum ScreenRecordingError: LocalizedError {
    case alreadyRecording
    case noActiveRecording
    case displayUnavailable
    case windowUnavailable
    case streamOutputUnavailable
    case writerInputUnavailable
    case writerFailed
    case noFramesRecorded
    case streamStopped(Error)

    var errorDescription: String? {
        switch self {
        case .alreadyRecording:
            return "A recording is already running."
        case .noActiveRecording:
            return "There is no active recording to stop."
        case .displayUnavailable:
            return "The selected display is no longer available."
        case .windowUnavailable:
            return "The selected window is no longer available."
        case .streamOutputUnavailable:
            return "ScreenCaptureKit could not attach the video output."
        case .writerInputUnavailable:
            return "AVFoundation could not create the video writer input."
        case .writerFailed:
            return "AVFoundation could not write the recording file."
        case .noFramesRecorded:
            return "No video frames were recorded."
        case .streamStopped(let error):
            return error.localizedDescription
        }
    }
}

final class ScreenRecordingService {
    private let recordingBackgroundColor = CGColor(gray: 0, alpha: 1)
    private var session: ScreenRecordingSession?

    var isRecording: Bool {
        session != nil
    }

    var outputURL: URL? {
        session?.outputURL
    }

    func startRegionRecording(region: ScreenCaptureRegion) async throws -> URL {
        guard session == nil else { throw ScreenRecordingError.alreadyRecording }
        guard let displayID = displayID(for: region.appKitRect) else {
            throw ScreenRecordingError.displayUnavailable
        }

        let content = try await shareableContent()
        guard let display = content.displays.first(where: { $0.displayID == displayID }) else {
            throw ScreenRecordingError.displayUnavailable
        }

        let outputURL = AutoSaveStore.newRecordingURL()
        let configuration = streamConfiguration(
            width: Int(region.pixelSize.width),
            height: Int(region.pixelSize.height),
            sourceRect: region.coreGraphicsRect
        )
        let filter: SCContentFilter
        if let currentApp = content.applications.first(where: { $0.processID == getpid() }) {
            filter = SCContentFilter(display: display, excludingApplications: [currentApp], exceptingWindows: [])
        } else {
            filter = SCContentFilter(display: display, excludingWindows: [])
        }
        let newSession = try ScreenRecordingSession(
            filter: filter,
            configuration: configuration,
            outputSize: region.appKitRect.size,
            outputURL: outputURL
        )
        session = newSession

        do {
            try await newSession.start()
            return outputURL
        } catch {
            session = nil
            try? FileManager.default.removeItem(at: outputURL)
            throw error
        }
    }

    func startWindowRecording(target: WindowTarget) async throws -> URL {
        guard session == nil else { throw ScreenRecordingError.alreadyRecording }

        let content = try await shareableContent()
        guard let window = shareableWindow(for: target, in: content) else {
            throw ScreenRecordingError.windowUnavailable
        }

        let outputURL = AutoSaveStore.newRecordingURL()
        let filter = SCContentFilter(desktopIndependentWindow: window)
        let dimensions = recordingPixelDimensions(for: filter, window: window, fallbackTarget: target)
        let configuration = streamConfiguration(
            width: Int(dimensions.pixelSize.width.rounded()),
            height: Int(dimensions.pixelSize.height.rounded()),
            sourceRect: nil
        )
        let newSession = try ScreenRecordingSession(
            filter: filter,
            configuration: configuration,
            outputSize: dimensions.displaySize,
            outputURL: outputURL
        )
        session = newSession

        do {
            try await newSession.start()
            return outputURL
        } catch {
            session = nil
            try? FileManager.default.removeItem(at: outputURL)
            throw error
        }
    }

    func stopRecording() async throws -> URL {
        guard let activeSession = session else { throw ScreenRecordingError.noActiveRecording }
        session = nil

        do {
            return try await activeSession.stop()
        } catch {
            try? FileManager.default.removeItem(at: activeSession.outputURL)
            throw error
        }
    }

    private func streamConfiguration(width rawWidth: Int, height rawHeight: Int, sourceRect: CGRect?) -> SCStreamConfiguration {
        let configuration = SCStreamConfiguration()
        configuration.width = exactVideoDimension(rawWidth)
        configuration.height = exactVideoDimension(rawHeight)
        configuration.minimumFrameInterval = CMTime(value: 1, timescale: 30)
        configuration.queueDepth = 5
        configuration.pixelFormat = kCVPixelFormatType_32BGRA
        configuration.showsCursor = true
        configuration.backgroundColor = recordingBackgroundColor
        if let sourceRect {
            configuration.sourceRect = sourceRect
        }
        if #available(macOS 13.0, *) {
            configuration.capturesAudio = false
        }
        return configuration
    }

    private func exactVideoDimension(_ value: Int) -> Int {
        max(4, value)
    }

    private func displayID(for rect: CGRect) -> CGDirectDisplayID? {
        NSScreen.screens
            .max { lhs, rhs in
                intersectionArea(lhs.frame, rect) < intersectionArea(rhs.frame, rect)
            }
            .flatMap(displayID(for:))
    }

    private func displayID(for screen: NSScreen) -> CGDirectDisplayID? {
        let key = NSDeviceDescriptionKey("NSScreenNumber")
        guard let screenNumber = screen.deviceDescription[key] as? NSNumber else { return nil }
        return CGDirectDisplayID(screenNumber.uint32Value)
    }

    private func intersectionArea(_ lhs: CGRect, _ rhs: CGRect) -> CGFloat {
        let intersection = lhs.intersection(rhs)
        guard !intersection.isNull else { return 0 }
        return intersection.width * intersection.height
    }

    private func shareableContent() async throws -> SCShareableContent {
        try await withCheckedThrowingContinuation { continuation in
            SCShareableContent.getWithCompletionHandler { content, error in
                if let content {
                    continuation.resume(returning: content)
                } else {
                    continuation.resume(throwing: error ?? ScreenRecordingError.streamOutputUnavailable)
                }
            }
        }
    }

    private func shareableWindow(for target: WindowTarget, in content: SCShareableContent) -> SCWindow? {
        if let exactWindow = content.windows.first(where: { $0.windowID == target.windowID }) {
            return exactWindow
        }

        let candidates = content.windows.filter { window in
            guard let app = window.owningApplication else { return false }
            return app.processID == target.ownerPID || app.applicationName == target.ownerName
        }

        return candidates.max { lhs, rhs in
            let lhsArea = intersectionArea(appKitRect(fromShareableWindowFrame: lhs.frame), target.appKitBounds)
            let rhsArea = intersectionArea(appKitRect(fromShareableWindowFrame: rhs.frame), target.appKitBounds)
            return lhsArea < rhsArea
        }
    }

    private func recordingPixelDimensions(for filter: SCContentFilter, window: SCWindow, fallbackTarget: WindowTarget) -> RecordingDimensions {
        if #available(macOS 14.0, *) {
            let scale = CGFloat(filter.pointPixelScale)
            let size = filter.contentRect.size
            if scale > 0, size.width > 0, size.height > 0 {
                return RecordingDimensions(
                    pixelSize: CGSize(width: size.width * scale, height: size.height * scale),
                    displaySize: size
                )
            }
        }

        if window.frame.width > 0, window.frame.height > 0 {
            let scale = backingScale(for: appKitRect(fromShareableWindowFrame: window.frame))
            return RecordingDimensions(
                pixelSize: CGSize(width: window.frame.width * scale, height: window.frame.height * scale),
                displaySize: window.frame.size
            )
        }

        let scale = backingScale(for: fallbackTarget.appKitBounds)
        return RecordingDimensions(
            pixelSize: CGSize(width: fallbackTarget.appKitBounds.width * scale, height: fallbackTarget.appKitBounds.height * scale),
            displaySize: fallbackTarget.appKitBounds.size
        )
    }

    private func backingScale(for rect: CGRect) -> CGFloat {
        NSScreen.screens
            .max { lhs, rhs in
                intersectionArea(lhs.frame, rect) < intersectionArea(rhs.frame, rect)
            }?
            .backingScaleFactor ?? 1
    }

    private func appKitRect(fromShareableWindowFrame frame: CGRect) -> CGRect {
        guard !NSScreen.screens.isEmpty else { return frame }

        var bestRect = frame
        var bestArea: CGFloat = -1

        for screen in NSScreen.screens {
            let candidate = CGRect(
                x: frame.minX,
                y: screen.frame.maxY - frame.maxY,
                width: frame.width,
                height: frame.height
            )
            let area = intersectionArea(candidate, screen.frame)
            if area > bestArea {
                bestArea = area
                bestRect = candidate
            }
        }

        return bestRect
    }
}

private struct RecordingDimensions {
    let pixelSize: CGSize
    let displaySize: CGSize
}

private final class ScreenRecordingSession: NSObject, SCStreamOutput, SCStreamDelegate {
    let outputURL: URL

    private let stream: SCStream
    private let writer: AVAssetWriter
    private let videoInput: AVAssetWriterInput
    private let pixelBufferAdaptor: AVAssetWriterInputPixelBufferAdaptor
    private let ciContext = CIContext(options: [.cacheIntermediates: false])
    private let outputWidth: Int
    private let outputHeight: Int
    private let sampleQueue = DispatchQueue(label: "dev.snapmark.screen-recording.samples")
    private var hasStartedWriting = false
    private var hasRecordedFrames = false
    private var isStopping = false

    init(filter: SCContentFilter, configuration: SCStreamConfiguration, outputSize: CGSize, outputURL: URL) throws {
        self.outputURL = outputURL
        outputWidth = Self.exactVideoDimension(Int(outputSize.width.rounded()))
        outputHeight = Self.exactVideoDimension(Int(outputSize.height.rounded()))
        writer = try AVAssetWriter(outputURL: outputURL, fileType: .mp4)

        let settings = Self.videoOutputSettings(
            width: outputWidth,
            height: outputHeight
        )
        videoInput = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
        videoInput.expectsMediaDataInRealTime = true
        videoInput.transform = .identity

        guard writer.canAdd(videoInput) else {
            throw ScreenRecordingError.writerInputUnavailable
        }
        writer.add(videoInput)

        pixelBufferAdaptor = AVAssetWriterInputPixelBufferAdaptor(
            assetWriterInput: videoInput,
            sourcePixelBufferAttributes: [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                kCVPixelBufferWidthKey as String: outputWidth,
                kCVPixelBufferHeightKey as String: outputHeight,
                kCVPixelBufferIOSurfacePropertiesKey as String: [:]
            ]
        )

        stream = SCStream(filter: filter, configuration: configuration, delegate: nil)

        super.init()

        try stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: sampleQueue)
    }

    private static func videoOutputSettings(width: Int, height: Int) -> [String: Any] {
        [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height,
            AVVideoScalingModeKey: AVVideoScalingModeResizeAspect,
            AVVideoPixelAspectRatioKey: [
                AVVideoPixelAspectRatioHorizontalSpacingKey: 1,
                AVVideoPixelAspectRatioVerticalSpacingKey: 1
            ],
            AVVideoCleanApertureKey: [
                AVVideoCleanApertureWidthKey: width,
                AVVideoCleanApertureHeightKey: height,
                AVVideoCleanApertureHorizontalOffsetKey: 0,
                AVVideoCleanApertureVerticalOffsetKey: 0
            ]
        ]
    }

    private static func exactVideoDimension(_ value: Int) -> Int {
        max(4, value)
    }

    func start() async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            stream.startCapture { error in
                if let error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume(returning: ())
                }
            }
        }
    }

    func stop() async throws -> URL {
        try await withCheckedThrowingContinuation { continuation in
            sampleQueue.async {
                self.isStopping = true
                self.stream.stopCapture { stopError in
                    self.sampleQueue.async {
                        self.finishWriting(stopError: stopError, continuation: continuation)
                    }
                }
            }
        }
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen, sampleBuffer.isValid, frameIsComplete(sampleBuffer) else { return }

        guard !isStopping else { return }

        let presentationTime = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
        if !hasStartedWriting {
            guard writer.startWriting() else { return }
            writer.startSession(atSourceTime: presentationTime)
            hasStartedWriting = true
        }

        guard videoInput.isReadyForMoreMediaData else { return }

        guard
            let sourceBuffer = CMSampleBufferGetImageBuffer(sampleBuffer),
            let outputBuffer = makeOutputPixelBuffer(from: sourceBuffer)
        else {
            return
        }

        if pixelBufferAdaptor.append(outputBuffer, withPresentationTime: presentationTime) {
            hasRecordedFrames = true
        }
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        sampleQueue.async {
            self.isStopping = true
        }
    }

    private func frameIsComplete(_ sampleBuffer: CMSampleBuffer) -> Bool {
        guard
            let attachments = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]],
            let statusRawValue = attachments.first?[SCStreamFrameInfo.status] as? Int,
            let status = SCFrameStatus(rawValue: statusRawValue)
        else {
            return true
        }

        return status == .complete || status == .started
    }

    private func makeOutputPixelBuffer(from sourceBuffer: CVPixelBuffer) -> CVPixelBuffer? {
        guard let pool = pixelBufferAdaptor.pixelBufferPool else { return nil }

        var outputBuffer: CVPixelBuffer?
        guard CVPixelBufferPoolCreatePixelBuffer(nil, pool, &outputBuffer) == kCVReturnSuccess, let outputBuffer else {
            return nil
        }

        let sourceWidth = CGFloat(CVPixelBufferGetWidth(sourceBuffer))
        let sourceHeight = CGFloat(CVPixelBufferGetHeight(sourceBuffer))
        guard sourceWidth > 0, sourceHeight > 0 else { return nil }

        let targetWidth = CGFloat(outputWidth)
        let targetHeight = CGFloat(outputHeight)
        let scale = min(targetWidth / sourceWidth, targetHeight / sourceHeight)
        let scaledWidth = sourceWidth * scale
        let scaledHeight = sourceHeight * scale
        let translation = CGAffineTransform(
            translationX: (targetWidth - scaledWidth) / 2,
            y: (targetHeight - scaledHeight) / 2
        )
        let transform = CGAffineTransform(scaleX: scale, y: scale).concatenating(translation)

        let targetRect = CGRect(x: 0, y: 0, width: targetWidth, height: targetHeight)
        let image = CIImage(cvPixelBuffer: sourceBuffer)
            .transformed(by: transform)
            .cropped(to: targetRect)
        let background = CIImage(color: .black).cropped(to: targetRect)
        let composed = image.composited(over: background)

        ciContext.render(
            composed,
            to: outputBuffer,
            bounds: targetRect,
            colorSpace: CGColorSpaceCreateDeviceRGB()
        )
        return outputBuffer
    }

    private func finishWriting(stopError: Error?, continuation: CheckedContinuation<URL, Error>) {
        if let stopError {
            continuation.resume(throwing: ScreenRecordingError.streamStopped(stopError))
            return
        }

        guard hasStartedWriting, hasRecordedFrames else {
            writer.cancelWriting()
            continuation.resume(throwing: ScreenRecordingError.noFramesRecorded)
            return
        }

        videoInput.markAsFinished()
        writer.finishWriting { [writer, outputURL] in
            if writer.status == .completed {
                continuation.resume(returning: outputURL)
            } else {
                continuation.resume(throwing: writer.error ?? ScreenRecordingError.writerFailed)
            }
        }
    }
}
