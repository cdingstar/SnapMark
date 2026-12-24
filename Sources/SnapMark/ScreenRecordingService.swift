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
    private(set) var audioIncomplete = false

    var onUnexpectedStop: ((Error) -> Void)?
    var onMicrophoneUnavailable: (() -> Void)?
    var onAudioChanged: (() -> Void)?
    private(set) var microphoneUnavailable = false
    private(set) var audioOptions = ScreenRecordingOptions(recordsSystemAudio: false, recordsMicrophoneAudio: false)

    var awaitingMicrophoneAccess: Bool {
        audioOptions.recordsMicrophoneAudio && AVCaptureDevice.authorizationStatus(for: .audio) != .authorized
    }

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
            outputURL: outputURL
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
            outputURL: outputURL
        )
    }

    func updateMicrophone(enabled: Bool) {
        var options = audioOptions
        options.recordsMicrophoneAudio = enabled
        applyAudio(options)
    }

    func applyAudio(_ options: ScreenRecordingOptions) {
        guard let session else { return }
        if options.recordsMicrophoneAudio != audioOptions.recordsMicrophoneAudio {
            microphoneUnavailable = false
        }
        audioOptions = options
        session.updateAudio(options)
        onAudioChanged?()
    }

    func stopRecording() async throws -> URL {
        guard let activeSession = session else { throw ScreenRecordingError.noActiveRecording }
        defer {
            if session === activeSession {
                session = nil
            }
        }

        do {
            let url = try await activeSession.stop()
            audioIncomplete = activeSession.audioIncomplete
            return url
        } catch {
            try? FileManager.default.removeItem(at: activeSession.outputURL)
            throw error
        }
    }

    private func startSession(
        filter: SCContentFilter,
        configuration: SCStreamConfiguration,
        outputSize: CGSize,
        outputURL: URL
    ) async throws -> URL {
        do {
            let newSession = try ScreenRecordingSession(
                filter: filter,
                configuration: configuration,
                outputSize: outputSize,
                outputURL: outputURL
            )
            newSession.onUnexpectedStop = { [weak self, weak newSession] error in
                Task { @MainActor in
                    guard let self, let newSession, self.session === newSession else { return }
                    self.session = nil
                    try? FileManager.default.removeItem(at: outputURL)
                    self.onUnexpectedStop?(error)
                }
            }
            newSession.onMicrophoneStatus = { [weak self, weak newSession] available, warn in
                Task { @MainActor in
                    guard let self, let newSession, self.session === newSession, self.audioOptions.recordsMicrophoneAudio else { return }
                    self.microphoneUnavailable = !available
                    self.onAudioChanged?()
                    if warn { self.onMicrophoneUnavailable?() }
                }
            }
            session = newSession
            try await newSession.start()
            microphoneUnavailable = false
            applyAudio(currentOptions)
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
            configuration.excludesCurrentProcessAudio = !capturesSingleWindow
            configuration.sampleRate = RecordingAudioMixer.sampleRate
            configuration.channelCount = 2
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

struct ScreenRecordingOptions {
    var recordsSystemAudio: Bool
    var recordsMicrophoneAudio: Bool

    mutating func toggleAll() {
        let enable = !recordsMicrophoneAudio && !recordsSystemAudio
        recordsMicrophoneAudio = enable
        recordsSystemAudio = enable
    }
}

private final class ScreenRecordingSession: NSObject, SCStreamOutput, SCStreamDelegate, AVCaptureAudioDataOutputSampleBufferDelegate, @unchecked Sendable {
    let outputURL: URL

    var onUnexpectedStop: ((Error) -> Void)?
    var onMicrophoneStatus: ((Bool, Bool) -> Void)?

    private var stream: SCStream!
    private let configuration: SCStreamConfiguration
    private var updatingSystemAudio = false
    private let writer: AVAssetWriter
    private let videoInput: AVAssetWriterInput
    private let audioMixer = RecordingAudioMixer()
    private var audioGate = RecordingAudioGate()
    private(set) var audioIncomplete = false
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
    private var microphoneMonitor: DispatchSourceTimer?
    private let microphoneQueue = DispatchQueue(label: "dev.snapmark.screen-recording.microphone")

    init(filter: SCContentFilter, configuration: SCStreamConfiguration, outputSize: CGSize, outputURL: URL) throws {
        self.configuration = configuration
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

        // AVAssetWriter inputs must be registered before the first video frame,
        // including when the user switches the microphone on later.
        guard writer.canAdd(audioMixer.input) else { throw ScreenRecordingError.writerInputUnavailable }
        writer.add(audioMixer.input)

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
            try stream.addStreamOutput(self, type: .audio, sampleHandlerQueue: sampleQueue)
            audioOutputAttached = true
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
        output.audioSettings = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: RecordingAudioMixer.sampleRate,
            AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 32,
            AVLinearPCMIsFloatKey: true,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: true
        ]
        output.setSampleBufferDelegate(delegate, queue: queue)
        guard session.canAddOutput(output) else { return nil }
        session.addOutput(output)
        return session
    }

    func updateAudio(_ options: ScreenRecordingOptions) {
        sampleQueue.async { [self] in
            guard !self.isStopping, !self.captureResourcesReleased else { return }
            self.audioGate.setSystemAudio(options.recordsSystemAudio, at: self.streamTime)
            self.updateSystemCapture()
            if !options.recordsMicrophoneAudio {
                self.stopMicrophone()
                self.audioGate.update(microphoneEnabled: false, authorization: .notDetermined, at: self.streamTime)
                return
            }
            guard self.microphoneMonitor == nil else { return }
            // A user who previously denied access can grant it in System Settings.
            let monitor = DispatchSource.makeTimerSource(queue: self.sampleQueue)
            monitor.setEventHandler { [weak self] in self?.refreshMicrophoneAccess() }
            monitor.schedule(deadline: .now() + 1, repeating: 1)
            self.microphoneMonitor = monitor
            monitor.resume()
            self.refreshMicrophoneAccess()
        }
    }

    // The sample gate closes immediately. Serialize stream changes so a rapid
    // second toggle always wins, even if ScreenCaptureKit is still updating.
    private func updateSystemCapture() {
        guard !updatingSystemAudio, configuration.capturesAudio != audioGate.systemEnabled else { return }
        updatingSystemAudio = true
        configuration.capturesAudio = audioGate.systemEnabled
        stream.updateConfiguration(configuration) { [weak self] error in
            self?.sampleQueue.async { [weak self] in
                guard let self, !self.isStopping, !self.captureResourcesReleased else { return }
                self.updatingSystemAudio = false
                if error != nil {
                    self.configuration.capturesAudio.toggle()
                    self.audioIncomplete = true
                } else {
                    self.updateSystemCapture()
                }
            }
        }
    }

    private var streamTime: CMTime {
        (stream.synchronizationClock ?? .hostTimeClock).time
    }

    private func refreshMicrophoneAccess() {
        guard !isStopping, !captureResourcesReleased, microphoneMonitor != nil else { return }
        let status = AVCaptureDevice.authorizationStatus(for: .audio)
        guard !audioGate.microphoneEnabled || status != audioGate.authorization else { return }
        audioGate.update(microphoneEnabled: true, authorization: status, at: streamTime)
        detachMicrophone()
        switch status {
        case .notDetermined:
            onMicrophoneStatus?(false, false)
            AVCaptureDevice.requestAccess(for: .audio) { [weak self] _ in
                self?.sampleQueue.async { [weak self] in self?.refreshMicrophoneAccess() }
            }
        case .authorized:
            guard let mic = Self.makeMicrophoneSession(delegate: self, queue: sampleQueue) else {
                onMicrophoneStatus?(false, true)
                return
            }
            microphoneSession = mic
            microphoneQueue.async { [weak self] in
                mic.startRunning()
                let running = mic.isRunning
                self?.sampleQueue.async { [weak self] in
                    guard let self, self.microphoneSession === mic else { return }
                    self.onMicrophoneStatus?(running, !running)
                }
            }
        default:
            onMicrophoneStatus?(false, true)
        }
    }

    private func detachMicrophone() {
        guard let mic = microphoneSession else { return }
        microphoneSession = nil
        microphoneQueue.async { mic.stopRunning() }
    }

    private func stopMicrophone() {
        microphoneMonitor?.cancel()
        microphoneMonitor = nil
        detachMicrophone()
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
                    continuation.resume(returning: ())
                }
            }
        }
    }

    func stop() async throws -> URL {
        try await withCheckedThrowingContinuation { continuation in
            sampleQueue.async {
                self.stopMicrophone()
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
            guard audioGate.allowsSystemAudio(at: sampleBuffer.presentationTimeStamp) else { return }
            appendAudioSampleBuffer(sampleBuffer, at: sampleBuffer.presentationTimeStamp)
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
            do {
                try audioMixer.advance(to: presentationTime)
            } catch {
                audioIncomplete = true
            }
        }
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard hasStartedWriting, !isStopping, microphoneSession?.outputs.contains(where: { $0 === output }) == true else { return }
        let micClock = microphoneSession?.synchronizationClock ?? .hostTimeClock
        let screenClock = stream.synchronizationClock ?? .hostTimeClock
        let time = micClock.convertTime(sampleBuffer.presentationTimeStamp, to: screenClock)
        guard audioGate.allowsMicrophone(at: time) else { return }
        appendAudioSampleBuffer(sampleBuffer, at: time)
    }

    private func appendAudioSampleBuffer(_ sampleBuffer: CMSampleBuffer, at time: CMTime) {
        guard !isStopping, hasStartedWriting, writer.status == .writing else { return }
        do {
            try audioMixer.append(sampleBuffer, at: time)
        } catch {
            // A bad audio packet must not discard the video or mute the other source.
            audioIncomplete = true
        }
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

        guard writer.status == .writing else {
            continuation.resume(throwing: writer.error ?? ScreenRecordingError.writerFailed)
            return
        }
        videoInput.markAsFinished()
        Task {
            do {
                try await audioMixer.finish()
            } catch {
                audioIncomplete = true
            }
            await writer.finishWriting()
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

        stopMicrophone()

        if screenOutputAttached {
            try? stream.removeStreamOutput(self, type: .screen)
            screenOutputAttached = false
        }
        if audioOutputAttached {
            try? stream.removeStreamOutput(self, type: .audio)
            audioOutputAttached = false
        }
        onUnexpectedStop = nil
        onMicrophoneStatus = nil
    }
}
