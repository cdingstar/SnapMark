import AppKit
import AVFoundation
import CoreGraphics

enum AudioRecordingSmokeTestRunner {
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
            log("audio-recording-smoke-requesting-screen-access")
            _ = CGRequestScreenCaptureAccess()
            try? await Task.sleep(nanoseconds: 1_500_000_000)

            if !CGPreflightScreenCaptureAccess() {
                log("audio-recording-smoke-fail screen-access-missing")
                exit(10)
            }

            log("audio-recording-smoke-screen-access-ok")
        }

        let previousSystemAudio = AppSettings.shared.recordSystemAudio
        let previousMicrophoneAudio = AppSettings.shared.recordMicrophoneAudio
        AppSettings.shared.recordSystemAudio = true
        AppSettings.shared.recordMicrophoneAudio = true

        do {
            let url = try await recordWithSystemSound()
            let summary = try await mediaSummary(for: url)
            guard summary.videoTrackCount > 0 else {
                throw AudioSmokeError.noVideoTrack
            }
            guard summary.audioTrackCount > 0 else {
                throw AudioSmokeError.noAudioTrack
            }
            log("audio-recording-smoke-ok \(url.path) videoTracks=\(summary.videoTrackCount) audioTracks=\(summary.audioTrackCount) duration=\(String(format: "%.2f", summary.durationSeconds))")
            AppSettings.shared.recordSystemAudio = previousSystemAudio
            AppSettings.shared.recordMicrophoneAudio = previousMicrophoneAudio
            exit(0)
        } catch {
            AppSettings.shared.recordSystemAudio = previousSystemAudio
            AppSettings.shared.recordMicrophoneAudio = previousMicrophoneAudio
            log("audio-recording-smoke-fail \(error.localizedDescription)")
            exit(1)
        }
    }

    @MainActor
    private static func recordWithSystemSound() async throws -> URL {
        guard let screen = NSScreen.main ?? NSScreen.screens.first else {
            throw ScreenRecordingError.displayUnavailable
        }
        let rect = CGRect(
            x: screen.frame.midX - 220,
            y: screen.frame.midY - 120,
            width: 440,
            height: 240
        )
        guard let region = ScreenCaptureRegion(appKitRect: rect, screen: screen) else {
            throw ScreenRecordingError.displayUnavailable
        }

        let service = ScreenRecordingService()
        _ = try await service.startRegionRecording(region: region)
        let soundProcess = playSystemSoundLoop()
        try await Task.sleep(nanoseconds: 2_800_000_000)
        soundProcess?.terminate()
        let url = try await service.stopRecording()
        try validateFile(at: url)
        return url
    }

    private static func playSystemSoundLoop() -> Process? {
        let candidates = [
            "/System/Library/Sounds/Ping.aiff",
            "/System/Library/Sounds/Glass.aiff",
            "/System/Library/Sounds/Funk.aiff"
        ]
        guard let soundPath = candidates.first(where: { FileManager.default.fileExists(atPath: $0) }) else {
            return nil
        }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/zsh")
        process.arguments = [
            "-lc",
            "for i in 1 2 3 4 5 6; do /usr/bin/afplay \(shellQuoted(soundPath)); done"
        ]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
            return process
        } catch {
            return nil
        }
    }

    private static func shellQuoted(_ value: String) -> String {
        "'\(value.replacingOccurrences(of: "'", with: "'\\''"))'"
    }

    private static func validateFile(at url: URL) throws {
        let attributes = try? FileManager.default.attributesOfItem(atPath: url.path)
        let size = attributes?[.size] as? UInt64 ?? 0
        guard size > 10_000 else {
            throw ScreenRecordingError.noFramesRecorded
        }
    }

    private static func mediaSummary(for url: URL) async throws -> AudioSmokeMediaSummary {
        let asset = AVURLAsset(url: url)
        let videoTracks = try await asset.loadTracks(withMediaType: .video)
        let audioTracks = try await asset.loadTracks(withMediaType: .audio)
        let duration = try await asset.load(.duration)
        return AudioSmokeMediaSummary(
            videoTrackCount: videoTracks.count,
            audioTrackCount: audioTracks.count,
            durationSeconds: duration.seconds
        )
    }

    private static func log(_ message: String) {
        print(message)
        let line = "\(Date()) \(message)\n"
        let url = URL(fileURLWithPath: "/tmp/SnapMark-audio-recording-smoke.log")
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

private struct AudioSmokeMediaSummary {
    let videoTrackCount: Int
    let audioTrackCount: Int
    let durationSeconds: Double
}

private enum AudioSmokeError: LocalizedError {
    case noVideoTrack
    case noAudioTrack

    var errorDescription: String? {
        switch self {
        case .noVideoTrack:
            return "Recorded MP4 has no video track."
        case .noAudioTrack:
            return "Recorded MP4 has no audio track."
        }
    }
}
