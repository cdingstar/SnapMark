import AppKit
import AVFoundation
import CoreGraphics

enum RecordingSmokeTestRunner {
    static func run() -> Never {
        DispatchQueue.main.async {
            Task {
                await runTests()
            }
        }
        NSApplication.shared.run()
        exit(2)
    }

    @MainActor
    private static func runTests() async {
        if !CGPreflightScreenCaptureAccess() {
            NSApp.activate(ignoringOtherApps: true)
            log("recording-smoke-requesting-screen-access")
            _ = CGRequestScreenCaptureAccess()
            try? await Task.sleep(nanoseconds: 1_500_000_000)

            if !CGPreflightScreenCaptureAccess() {
                log("recording-smoke-fail screen-access-missing")
                exit(10)
            }

            log("recording-smoke-screen-access-ok")
        }

        do {
            let regionURL = try await recordRegion(using: ScreenRecordingService())
            log("recording-smoke-region-ok \(regionURL.path) \(fileSize(regionURL))")
            try? await Task.sleep(nanoseconds: 500_000_000)

            let windowURL = try await recordWindow(using: ScreenRecordingService())
            log("recording-smoke-window-ok \(windowURL.path) \(fileSize(windowURL))")
            try? await Task.sleep(nanoseconds: 500_000_000)

            let fullScreenURL = try await recordFullScreen(using: ScreenRecordingService())
            log("recording-smoke-fullscreen-ok \(fullScreenURL.path) \(fileSize(fullScreenURL))")
            exit(0)
        } catch {
            log("recording-smoke-fail \(error.localizedDescription)")
            exit(1)
        }
    }

    @MainActor
    private static func recordFullScreen(using service: ScreenRecordingService) async throws -> URL {
        guard let screen = NSScreen.main ?? NSScreen.screens.first else {
            throw ScreenRecordingError.displayUnavailable
        }
        _ = try await service.startFullScreenRecording()
        try await Task.sleep(nanoseconds: 1_600_000_000)
        let url = try await service.stopRecording()
        try await validateRecording(at: url, expectedSize: screen.frame.size)
        return url
    }

    @MainActor
    private static func recordRegion(using service: ScreenRecordingService) async throws -> URL {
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
        try await Task.sleep(nanoseconds: 1_600_000_000)
        let url = try await service.stopRecording()
        try await validateRecording(at: url, expectedSize: region.appKitRect.size)
        return url
    }

    @MainActor
    private static func recordWindow(using service: ScreenRecordingService) async throws -> URL {
        let window = NSWindow(
            contentRect: CGRect(x: 120, y: 120, width: 420, height: 260),
            styleMask: [.titled],
            backing: .buffered,
            defer: false
        )
        window.title = "SnapMark Recording Smoke Test"
        window.backgroundColor = .systemBlue
        window.level = .floating
        window.isReleasedWhenClosed = false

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

        let targets = WindowInspector.visibleWindowTargets()
        let target = targets.first(where: { target in
            target.ownerPID == getpid()
                && target.appKitBounds.width >= 300
                && target.appKitBounds.height >= 160
        }) ?? targets.first(where: { target in
            target.appKitBounds.width >= 300
                && target.appKitBounds.height >= 160
                && target.ownerName != "Window Server"
                && target.ownerName != "Dock"
        })
        guard let target else {
            window.close()
            throw ScreenRecordingError.windowUnavailable
        }
        log("recording-smoke-window-target \(target.windowID) \(target.ownerName) \(target.appKitBounds)")

        _ = try await service.startWindowRecording(target: target)
        try await Task.sleep(nanoseconds: 1_600_000_000)
        let url = try await service.stopRecording()
        window.close()
        try await validateRecording(at: url, expectedSize: target.appKitBounds.size)
        return url
    }

    private static func validateRecording(at url: URL, expectedSize: CGSize) async throws {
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
        log("recording-smoke-size-ok \(Int(actualSize.width))x\(Int(actualSize.height))")
    }

    private static func fileSize(_ url: URL) -> UInt64 {
        let attributes = try? FileManager.default.attributesOfItem(atPath: url.path)
        return attributes?[.size] as? UInt64 ?? 0
    }

    private static func log(_ message: String) {
        print(message)
        let line = "\(Date()) \(message)\n"
        let url = URL(fileURLWithPath: "/tmp/SnapMark-recording-smoke.log")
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
