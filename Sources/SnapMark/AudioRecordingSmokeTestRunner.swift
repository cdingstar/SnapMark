import AVFoundation
import CoreMedia

enum AudioRecordingSmokeTestRunner {
    static func run() -> Never {
        RecordingSmokeTestRunner.run(checkAudio: true)
    }

    @MainActor
    static func playSignal(inWindow: Bool) async throws {
        // Let the video writer start before playing the short test sound.
        try await Task.sleep(nanoseconds: 300_000_000)
        let sound = URL(fileURLWithPath: "/System/Library/Sounds/Ping.aiff")
        if inWindow {
            // The single-window filter captures the window owner's audio.
            let player = try AVAudioPlayer(contentsOf: sound)
            player.volume = 0.06
            guard player.play() else { throw AudioSmokeError.playbackFailed }
            defer { player.stop() }
            try await Task.sleep(nanoseconds: 1_700_000_000)
        } else {
            // Region and full-screen filters exclude SnapMark itself.
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/afplay")
            process.arguments = ["-v", "0.06", sound.path]
            try process.run()
            defer { if process.isRunning { process.terminate() } }
            try await Task.sleep(nanoseconds: 1_700_000_000)
            guard process.isRunning || process.terminationStatus == 0 else { throw AudioSmokeError.playbackFailed }
        }
    }

    static func audibleSampleCount(at url: URL) async throws -> Int {
        let asset = AVURLAsset(url: url)
        let audioTracks = try await asset.loadTracks(withMediaType: .audio)
        guard audioTracks.count == 1, let track = audioTracks.first else {
            throw AudioSmokeError.trackCount(audioTracks.count)
        }

        let reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVLinearPCMBitDepthKey: 16,
            AVLinearPCMIsFloatKey: false,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: false
        ])
        reader.add(output)
        guard reader.startReading() else { throw reader.error ?? AudioSmokeError.decodeFailed }

        var audibleSamples = 0
        while let sample = output.copyNextSampleBuffer() {
            guard let block = CMSampleBufferGetDataBuffer(sample) else { throw AudioSmokeError.decodeFailed }
            let length = CMBlockBufferGetDataLength(block)
            guard length.isMultiple(of: MemoryLayout<Int16>.size) else { throw AudioSmokeError.decodeFailed }
            var pcm = [Int16](repeating: 0, count: length / MemoryLayout<Int16>.size)
            guard CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: length, destination: &pcm) == noErr else {
                throw AudioSmokeError.decodeFailed
            }
            // Count samples above -60 dBFS to reject silence and isolated clicks.
            for value in pcm where value.magnitude > 32 {
                audibleSamples += 1
            }
        }
        guard reader.status == .completed else { throw reader.error ?? AudioSmokeError.decodeFailed }
        guard audibleSamples >= 1_000 else { throw AudioSmokeError.silentTrack }
        return audibleSamples
    }
}

private enum AudioSmokeError: LocalizedError {
    case playbackFailed
    case trackCount(Int)
    case decodeFailed
    case silentTrack

    var errorDescription: String? {
        switch self {
        case .playbackFailed:
            return "Could not play the test sound."
        case .trackCount(let count):
            return "Expected one mixed MP4 audio track, found \(count)."
        case .decodeFailed:
            return "Could not decode the recorded audio."
        case .silentTrack:
            return "The recorded MP4 has no audible test signal."
        }
    }
}
