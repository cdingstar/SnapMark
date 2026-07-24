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

@MainActor
final class ScreenRecordingService {
    private let recordingBackgroundColor = CGColor(gray: 0, alpha: 1)
    private var session: ScreenRecordingSession?
    private var isStarting = false

    var onUnexpectedStop: ((Error) -> Void)?

    var isRecording: Bool {
        isStarting || session != nil
    }

    var outputURL: URL? {
        session?.outputURL
    }

    private var currentOptions: ScreenRecordingOptions {
        ScreenRecordingOptions(
            recordsSystemAudio: AppSettings.shared.recordSystemAudio,
            recordsMicrophoneAudio: AppSettings.shared.recordMicrophoneAudio
        )
    }

    func startFullScreenRecording() async throws -> URL {
        guard let screen = NSScreen.main ?? NSScreen.screens.first else {
            throw ScreenRecordingError.displayUnavailable
        }
        guard let region = ScreenCaptureRegion(appKitRect: screen.frame, screen: screen) else {
            throw ScreenRecordingError.displayUnavailable
        }
        return try await startRegionRecording(region: region)
    }

    func startRegionRecording(region: ScreenCaptureRegion) async throws -> URL {
        guard !isRecording else { throw ScreenRecordingError.alreadyRecording }
        isStarting = true
        defer { isStarting = false }

        guard let displayID = displayID(for: region.appKitRect) else {
            throw ScreenRecordingError.displayUnavailable
        }

        let content = try await shareableContent()
        guard let display = content.displays.first(where: { $0.displayID == displayID }) else {
            throw ScreenRecordingError.displayUnavailable
        }

        let outputURL = AutoSaveStore.newRecordingURL()
        let options = currentOptions
        let configuration = streamConfiguration(
            width: Int(region.pixelSize.width),
            height: Int(region.pixelSize.height),
            sourceRect: region.coreGraphicsRect,
            options: options,
            capturesSingleWindow: false
        )
        let filter: SCContentFilter
        if let currentApp = content.applications.first(where: { $0.processID == getpid() }) {
            filter = SCContentFilter(display: display, excludingApplications: [currentApp], exceptingWindows: [])
        } else {
            filter = SCContentFilter(display: display, excludingWindows: [])
        }
        return try await startSession(
            filter: filter,
            configuration: configuration,
            outputSize: region.appKitRect.size,
            outputURL: outputURL,
            options: options
        )
    }

    func startWindowRecording(target: WindowTarget) async throws -> URL {
        guard !isRecording else { throw ScreenRecordingError.alreadyRecording }
        isStarting = true
        defer { isStarting = false }

        let content = try await shareableContent()
        guard let window = shareableWindow(for: target, in: content) else {
            throw ScreenRecordingError.windowUnavailable
        }

        let outputURL = AutoSaveStore.newRecordingURL()
        let options = currentOptions
        let filter = SCContentFilter(desktopIndependentWindow: window)
        let dimensions = recordingPixelDimensions(for: filter, window: window, fallbackTarget: target)
        let configuration = streamConfiguration(
            width: Int(dimensions.pixelSize.width.rounded()),
            height: Int(dimensions.pixelSize.height.rounded()),
            sourceRect: nil,
            options: options,
            capturesSingleWindow: true
        )
        return try await startSession(
            filter: filter,
            configuration: configuration,
            outputSize: dimensions.displaySize,
            outputURL: outputURL,
            options: options
        )
    }

    func stopRecording() async throws -> URL {
        guard let activeSession = session else { throw ScreenRecordingError.noActiveRecording }
        defer {
            if session === activeSession {
                session = nil
            }
        }

        do {
            return try await activeSession.stop()
        } catch {
            try? FileManager.default.removeItem(at: activeSession.outputURL)
            throw error
        }
    }

    private func startSession(
        filter: SCContentFilter,
        configuration: SCStreamConfiguration,
        outputSize: CGSize,
        outputURL: URL,
        options: ScreenRecordingOptions
    ) async throws -> URL {
        do {
            let newSession = try ScreenRecordingSession(
                filter: filter,
                configuration: configuration,
                outputSize: outputSize,
                outputURL: outputURL,
                options: options
            )
            newSession.onUnexpectedStop = { [weak self, weak newSession] error in
                Task { @MainActor in
                    guard let self, let newSession, self.session === newSession else { return }
                    self.session = nil
                    try? FileManager.default.removeItem(at: outputURL)
                    self.onUnexpectedStop?(error)
                }
            }
            session = newSession
            try await newSession.start()
            return outputURL
        } catch {
            session = nil
            try? FileManager.default.removeItem(at: outputURL)
            throw error
        }
    }

    private func streamConfiguration(
        width rawWidth: Int,
        height rawHeight: Int,
        sourceRect: CGRect?,
        options: ScreenRecordingOptions,
        capturesSingleWindow: Bool
    ) -> SCStreamConfiguration {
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
        if capturesSingleWindow {
            configuration.scalesToFit = true
            if #available(macOS 14.0, *) {
                configuration.preservesAspectRatio = false
                configuration.shouldBeOpaque = true
                configuration.ignoreShadowsSingleWindow = true
                configuration.ignoreGlobalClipSingleWindow = true
            }
        }
        if #available(macOS 13.0, *) {
            configuration.capturesAudio = options.recordsSystemAudio
            configuration.excludesCurrentProcessAudio = true
        }
        return configuration
    }

    private func exactVideoDimension(_ value: Int) -> Int {
        let bounded = max(4, value)
        return bounded.isMultiple(of: 2) ? bounded : bounded + 1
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
        let selectedSize = fallbackTarget.appKitBounds.size
        if #available(macOS 14.0, *) {
            let scale = CGFloat(filter.pointPixelScale)
            if scale > 0, selectedSize.width > 0, selectedSize.height > 0 {
                return RecordingDimensions(
                    pixelSize: CGSize(width: selectedSize.width * scale, height: selectedSize.height * scale),
                    displaySize: selectedSize
                )
            }
        }

        if selectedSize.width > 0, selectedSize.height > 0 {
            let scale = backingScale(for: appKitRect(fromShareableWindowFrame: window.frame))
            return RecordingDimensions(
                pixelSize: CGSize(width: selectedSize.width * scale, height: selectedSize.height * scale),
                displaySize: selectedSize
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

private struct ScreenRecordingOptions {
    let recordsSystemAudio: Bool
    let recordsMicrophoneAudio: Bool
}

private final class ScreenRecordingSession: NSObject, SCStreamOutput, SCStreamDelegate, AVCaptureAudioDataOutputSampleBufferDelegate, @unchecked Sendable {
    let outputURL: URL

    var onUnexpectedStop: ((Error) -> Void)?

    private var stream: SCStream!
    private let writer: AVAssetWriter
    private let videoInput: AVAssetWriterInput
    private let systemAudioInput: AVAssetWriterInput?
    private let microphoneAudioInput: AVAssetWriterInput?
    private let pixelBufferAdaptor: AVAssetWriterInputPixelBufferAdaptor
    private let ciContext = CIContext(options: [.cacheIntermediates: false])
    private let outputWidth: Int
    private let outputHeight: Int
    private let displayWidth: Int
    private let displayHeight: Int
    private let sampleQueue = DispatchQueue(label: "dev.snapmark.screen-recording.samples")
    private var hasStartedWriting = false
    private var hasRecordedFrames = false
    private var isStopping = false
    private var captureResourcesReleased = false
    private var screenOutputAttached = false
    private var audioOutputAttached = false
    private var microphoneSession: AVCaptureSession?

    init(filter: SCContentFilter, configuration: SCStreamConfiguration, outputSize: CGSize, outputURL: URL, options: ScreenRecordingOptions) throws {
        self.outputURL = outputURL
        displayWidth = max(4, Int(outputSize.width.rounded()))
        displayHeight = max(4, Int(outputSize.height.rounded()))
        outputWidth = Self.exactVideoDimension(displayWidth)
        outputHeight = Self.exactVideoDimension(displayHeight)
        writer = try AVAssetWriter(outputURL: outputURL, fileType: .mp4)

        let settings = Self.videoOutputSettings(
            width: outputWidth,
            height: outputHeight,
            cleanApertureWidth: displayWidth,
            cleanApertureHeight: displayHeight
        )
        videoInput = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
        videoInput.expectsMediaDataInRealTime = true
        videoInput.transform = .identity

        guard writer.canAdd(videoInput) else {
            throw ScreenRecordingError.writerInputUnavailable
        }
        writer.add(videoInput)

        if options.recordsSystemAudio {
            let input = Self.audioInput()
            guard writer.canAdd(input) else { throw ScreenRecordingError.writerInputUnavailable }
            writer.add(input)
            systemAudioInput = input
        } else {
            systemAudioInput = nil
        }

        if options.recordsMicrophoneAudio {
            let input = Self.audioInput()
            guard writer.canAdd(input) else { throw ScreenRecordingError.writerInputUnavailable }
            writer.add(input)
            microphoneAudioInput = input
        } else {
            microphoneAudioInput = nil
        }

        pixelBufferAdaptor = AVAssetWriterInputPixelBufferAdaptor(
            assetWriterInput: videoInput,
            sourcePixelBufferAttributes: [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                kCVPixelBufferWidthKey as String: outputWidth,
                kCVPixelBufferHeightKey as String: outputHeight,
                kCVPixelBufferIOSurfacePropertiesKey as String: [:]
            ]
        )

        stream = nil

        super.init()

        stream = SCStream(filter: filter, configuration: configuration, delegate: self)

        do {
            try stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: sampleQueue)
            screenOutputAttached = true
            if options.recordsSystemAudio {
                try stream.addStreamOutput(self, type: .audio, sampleHandlerQueue: sampleQueue)
                audioOutputAttached = true
            }
            if options.recordsMicrophoneAudio {
                microphoneSession = Self.makeMicrophoneSession(delegate: self, queue: sampleQueue)
            }
        } catch {
            releaseCaptureResources()
            writer.cancelWriting()
            throw error
        }
    }

    private static func videoOutputSettings(
        width: Int,
        height: Int,
        cleanApertureWidth: Int,
        cleanApertureHeight: Int
    ) -> [String: Any] {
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
                AVVideoCleanApertureWidthKey: cleanApertureWidth,
                AVVideoCleanApertureHeightKey: cleanApertureHeight,
                AVVideoCleanApertureHorizontalOffsetKey: 0,
                AVVideoCleanApertureVerticalOffsetKey: 0
            ]
        ]
    }

    private static func exactVideoDimension(_ value: Int) -> Int {
        let bounded = max(4, value)
        return bounded.isMultiple(of: 2) ? bounded : bounded + 1
    }

    private static func audioInput() -> AVAssetWriterInput {
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVNumberOfChannelsKey: 2,
            AVSampleRateKey: 44_100,
            AVEncoderBitRateKey: 128_000
        ]
        let input = AVAssetWriterInput(mediaType: .audio, outputSettings: settings)
        input.expectsMediaDataInRealTime = true
        return input
    }

    private static func makeMicrophoneSession(delegate: AVCaptureAudioDataOutputSampleBufferDelegate, queue: DispatchQueue) -> AVCaptureSession? {
        let session = AVCaptureSession()
        guard
            let device = AVCaptureDevice.default(for: .audio),
            let input = try? AVCaptureDeviceInput(device: device),
            session.canAddInput(input)
        else {
            return nil
        }
        session.addInput(input)

        let output = AVCaptureAudioDataOutput()
        output.setSampleBufferDelegate(delegate, queue: queue)
        guard session.canAddOutput(output) else { return nil }
        session.addOutput(output)
        return session
    }

    func start() async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            stream.startCapture { error in
                if let error {
                    self.sampleQueue.async {
                        self.releaseCaptureResources()
                        self.writer.cancelWriting()
                        continuation.resume(throwing: error)
                    }
                } else {
                    self.microphoneSession?.startRunning()
                    continuation.resume(returning: ())
                }
            }
        }
    }

    func stop() async throws -> URL {
        try await withCheckedThrowingContinuation { continuation in
            sampleQueue.async {
                if self.hasRecordedFrames {
                    self.performStop(continuation: continuation)
                } else {
                    self.sampleQueue.asyncAfter(deadline: .now() + 0.6) {
                        self.performStop(continuation: continuation)
                    }
                }
            }
        }
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard sampleBuffer.isValid else { return }
        if type == .audio {
            appendAudioSampleBuffer(sampleBuffer, to: systemAudioInput)
            return
        }

        guard type == .screen, frameIsComplete(sampleBuffer) else { return }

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

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        appendAudioSampleBuffer(sampleBuffer, to: microphoneAudioInput)
    }

    private func appendAudioSampleBuffer(_ sampleBuffer: CMSampleBuffer, to input: AVAssetWriterInput?) {
        guard !isStopping, hasStartedWriting, let input, input.isReadyForMoreMediaData else { return }
        input.append(sampleBuffer)
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        sampleQueue.async {
            guard !self.isStopping else { return }
            self.isStopping = true
            let callback = self.onUnexpectedStop
            self.releaseCaptureResources()
            self.writer.cancelWriting()
            callback?(ScreenRecordingError.streamStopped(error))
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
        let transform = CGAffineTransform(
            scaleX: targetWidth / sourceWidth,
            y: targetHeight / sourceHeight
        )

        let targetRect = CGRect(x: 0, y: 0, width: targetWidth, height: targetHeight)
        let image = CIImage(cvPixelBuffer: sourceBuffer)
            .transformed(by: transform)
            .cropped(to: targetRect)

        ciContext.render(
            image,
            to: outputBuffer,
            bounds: targetRect,
            colorSpace: CGColorSpaceCreateDeviceRGB()
        )
        return outputBuffer
    }

    private func finishWriting(stopError: Error?, continuation: CheckedContinuation<URL, Error>) {
        if let stopError, !Self.isBenignStopError(stopError) {
            writer.cancelWriting()
            continuation.resume(throwing: ScreenRecordingError.streamStopped(stopError))
            return
        }

        guard hasStartedWriting, hasRecordedFrames else {
            writer.cancelWriting()
            continuation.resume(throwing: ScreenRecordingError.noFramesRecorded)
            return
        }

        videoInput.markAsFinished()
        systemAudioInput?.markAsFinished()
        microphoneAudioInput?.markAsFinished()
        writer.finishWriting { [writer, outputURL] in
            if writer.status == .completed {
                continuation.resume(returning: outputURL)
            } else {
                continuation.resume(throwing: writer.error ?? ScreenRecordingError.writerFailed)
            }
        }
    }

    private static func isBenignStopError(_ error: Error) -> Bool {
        let message = error.localizedDescription.lowercased()
        return message.contains("already stopped") || message.contains("does not exist")
    }

    private func performStop(continuation: CheckedContinuation<URL, Error>) {
        guard !isStopping else {
            releaseCaptureResources()
            finishWriting(stopError: nil, continuation: continuation)
            return
        }
        isStopping = true
        microphoneSession?.stopRunning()
        stream.stopCapture { stopError in
            self.sampleQueue.async {
                self.releaseCaptureResources()
                self.finishWriting(stopError: stopError, continuation: continuation)
            }
        }
    }

    private func releaseCaptureResources() {
        guard !captureResourcesReleased else { return }
        captureResourcesReleased = true

        microphoneSession?.stopRunning()
        microphoneSession = nil

        if screenOutputAttached {
            try? stream.removeStreamOutput(self, type: .screen)
            screenOutputAttached = false
        }
        if audioOutputAttached {
            try? stream.removeStreamOutput(self, type: .audio)
            audioOutputAttached = false
        }
        onUnexpectedStop = nil
    }
}
