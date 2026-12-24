import AppKit
import AVFoundation
import CoreGraphics

struct RecordingSmokeTestRunner {
    private let checkAudio: Bool
    private var logPrefix: String { checkAudio ? "audio-recording-smoke" : "recording-smoke" }

    static func run(checkAudio: Bool = false) -> Never {
        DispatchQueue.main.async {
            Task {
                await RecordingSmokeTestRunner(checkAudio: checkAudio).runTests()
                exit(0)
            }
        }
        NSApplication.shared.run()
        exit(2)
    }

    @MainActor
    private func runTests() async {
        if !CGPreflightScreenCaptureAccess() {
            NSApp.activate(ignoringOtherApps: true)
            log("requesting-screen-access")
            _ = CGRequestScreenCaptureAccess()
            try? await Task.sleep(nanoseconds: 1_500_000_000)

            if !CGPreflightScreenCaptureAccess() {
                log("fail screen-access-missing")
                exit(10)
            }

            log("screen-access-ok")
        }

        do {
            let directory = FileManager.default.temporaryDirectory
                .appendingPathComponent("SnapMark-audio-smoke-\(UUID().uuidString)", isDirectory: true)
            let defaults = UserDefaults.standard
            let original = defaults.volatileDomain(forName: UserDefaults.argumentDomain)
            var arguments = original
            let microphoneOnly = checkAudio && CommandLine.arguments.contains("--microphone-only")
            if microphoneOnly {
                arguments["recordSystemAudio"] = false
            } else {
                arguments["recordMicrophoneAudio"] = false
            }
            if checkAudio {
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                arguments["saveDirectory"] = directory.path
            }
            defaults.setVolatileDomain(arguments, forName: UserDefaults.argumentDomain)
            defer {
                defaults.setVolatileDomain(original, forName: UserDefaults.argumentDomain)
                if checkAudio { try? FileManager.default.removeItem(at: directory) }
            }

            let regionURL = try await recordRegion(using: ScreenRecordingService())
            log("region-ok \(regionURL.path) \(fileSize(regionURL))")
            if microphoneOnly {
                log("microphone-only-ok")
                return
            }
            try? await Task.sleep(nanoseconds: 500_000_000)

            let windowURL = try await recordWindow(using: ScreenRecordingService())
            log("window-ok \(windowURL.path) \(fileSize(windowURL))")
            try? await Task.sleep(nanoseconds: 500_000_000)

            let fullScreenURL = try await recordFullScreen(using: ScreenRecordingService())
            log("fullscreen-ok \(fullScreenURL.path) \(fileSize(fullScreenURL))")
            if checkAudio { log("ok") }
        } catch {
            log("fail \(error.localizedDescription)")
            exit(1)
        }
    }

    @MainActor
    private func recordFullScreen(using service: ScreenRecordingService) async throws -> URL {
        guard let screen = NSScreen.main ?? NSScreen.screens.first else {
            throw ScreenRecordingError.displayUnavailable
        }
        _ = try await service.startFullScreenRecording()
        return try await finishRecording(using: service, expectedSize: screen.frame.size)
    }

    @MainActor
    private func recordRegion(using service: ScreenRecordingService) async throws -> URL {
        guard let screen = NSScreen.main ?? NSScreen.screens.first else {
            throw ScreenRecordingError.displayUnavailable
        }

        let rect = CGRect(
            x: screen.frame.midX - 160,
            y: screen.frame.midY - 90,
            width: 320,
            height: 180
        )
        guard let region = ScreenCaptureRegion(appKitRect: rect, screen: screen) else {
            throw ScreenRecordingError.displayUnavailable
        }

        _ = try await service.startRegionRecording(region: region)
        return try await finishRecording(using: service, expectedSize: region.appKitRect.size)
    }

    @MainActor
    private func recordWindow(using service: ScreenRecordingService) async throws -> URL {
        let window = NSWindow(
            contentRect: CGRect(x: 120, y: 120, width: 420, height: 260),
            styleMask: [.titled],
            backing: .buffered,
            defer: false
        )
        window.title = "SnapMark Recording Smoke Test"
        window.backgroundColor = .systemBlue
        window.level = .normal
        window.isReleasedWhenClosed = false
        defer { window.close() }

        let label = NSTextField(labelWithString: "SnapMark Window Recording Test")
        label.font = .systemFont(ofSize: 24, weight: .bold)
        label.textColor = .white
        label.alignment = .center
        label.translatesAutoresizingMaskIntoConstraints = false

        let contentView = NSView()
        contentView.wantsLayer = true
        contentView.layer?.backgroundColor = NSColor.systemBlue.cgColor
        contentView.addSubview(label)
        window.contentView = contentView
        NSLayoutConstraint.activate([
            label.centerXAnchor.constraint(equalTo: contentView.centerXAnchor),
            label.centerYAnchor.constraint(equalTo: contentView.centerYAnchor)
        ])

        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        try await Task.sleep(nanoseconds: 600_000_000)

        guard let target = WindowInspector.visibleWindowTarget(windowID: CGWindowID(window.windowNumber)) else {
            throw ScreenRecordingError.windowUnavailable
        }
        log("window-target \(target.windowID) \(target.ownerName) \(target.appKitBounds)")

        _ = try await service.startWindowRecording(target: target)
        return try await finishRecording(using: service, expectedSize: target.appKitBounds.size, inWindow: true)
    }

    @MainActor
    private func finishRecording(using service: ScreenRecordingService, expectedSize: CGSize, inWindow: Bool = false) async throws -> URL {
        if checkAudio {
            try await AudioRecordingSmokeTestRunner.playSignal(inWindow: inWindow)
        } else {
            try await Task.sleep(nanoseconds: 1_600_000_000)
        }
        let url = try await service.stopRecording()
        guard !service.audioIncomplete else { throw ScreenRecordingError.writerFailed }
        try await validateRecording(at: url, expectedSize: expectedSize)
        if checkAudio {
            let count = try await AudioRecordingSmokeTestRunner.audibleSampleCount(at: url)
            log("audio-ok audibleSamples=\(count)")
        }
        return url
    }

    private func validateRecording(at url: URL, expectedSize: CGSize) async throws {
        let size = fileSize(url)
        guard size > 10_000 else {
            throw ScreenRecordingError.noFramesRecorded
        }

        let asset = AVURLAsset(url: url)
        guard let videoTrack = try await asset.loadTracks(withMediaType: .video).first else {
            throw ScreenRecordingError.writerFailed
        }
        let actualSize = try await videoTrack.load(.naturalSize)
        guard abs(actualSize.width - expectedSize.width) < 0.5,
              abs(actualSize.height - expectedSize.height) < 0.5 else {
            throw NSError(
                domain: "SnapMarkRecordingSmoke",
                code: 2,
                userInfo: [
                    NSLocalizedDescriptionKey:
                        "Unexpected video size \(Int(actualSize.width))x\(Int(actualSize.height)); expected \(Int(expectedSize.width))x\(Int(expectedSize.height))."
                ]
            )
        }
        log("size-ok \(Int(actualSize.width))x\(Int(actualSize.height))")
    }

    private func fileSize(_ url: URL) -> UInt64 {
        let attributes = try? FileManager.default.attributesOfItem(atPath: url.path)
        return attributes?[.size] as? UInt64 ?? 0
    }

    private func log(_ detail: String) {
        let message = "\(logPrefix)-\(detail)"
        print(message)
        let line = "\(Date()) \(message)\n"
        let url = URL(fileURLWithPath: "/tmp/SnapMark-\(logPrefix).log")
        if let data = line.data(using: .utf8) {
            if FileManager.default.fileExists(atPath: url.path),
               let handle = try? FileHandle(forWritingTo: url) {
                _ = try? handle.seekToEnd()
                try? handle.write(contentsOf: data)
                try? handle.close()
            } else {
                try? data.write(to: url, options: .atomic)
            }
        }
    }
}
