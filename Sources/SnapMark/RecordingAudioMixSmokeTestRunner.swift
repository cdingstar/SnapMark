import AVFoundation

enum RecordingAudioMixSmokeTestRunner {
    static func run() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).mp4")
        defer { try? FileManager.default.removeItem(at: url) }

        let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        let mixer = RecordingAudioMixer()
        let video = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: 64, AVVideoHeightKey: 64
        ])
        video.expectsMediaDataInRealTime = true
        let frames = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: video, sourcePixelBufferAttributes: nil)
        var pixelBuffer: CVPixelBuffer?
        guard CVPixelBufferCreate(nil, 64, 64, kCVPixelFormatType_32BGRA, nil, &pixelBuffer) == kCVReturnSuccess,
              let frame = pixelBuffer, writer.canAdd(video) else { throw ScreenRecordingError.writerInputUnavailable }
        CVPixelBufferLockBaseAddress(frame, [])
        memset(CVPixelBufferGetBaseAddress(frame)!, 0, CVPixelBufferGetDataSize(frame))
        CVPixelBufferUnlockBaseAddress(frame, [])
        writer.add(video)
        guard writer.canAdd(mixer.input) else { throw ScreenRecordingError.writerInputUnavailable }
        writer.add(mixer.input)
        guard writer.startWriting() else { throw writer.error ?? ScreenRecordingError.writerFailed }
        defer { if writer.status == .writing { writer.cancelWriting() } }
        let start = CMTime(value: 1_037, timescale: 1_000)
        writer.startSession(atSourceTime: start)

        var gate = RecordingAudioGate()
        gate.setSystemAudio(true, at: start)
        for status in [AVAuthorizationStatus.denied, .restricted, .notDetermined] {
            gate.update(microphoneEnabled: true, authorization: status, at: start)
            guard !gate.allowsAudio(at: start) else { throw failure("Audio leaked without permission") }
        }
        // Exercise permission, independent sources, a mid-recording mute and resumption.
        let system = try tone(hertz: 500, channels: 2)
        let microphone = try tone(hertz: 1_000, channels: 1)
        for packet in 0..<84 {
            let time = start + CMTime(value: Int64(packet), timescale: 50)
            if packet.isMultiple(of: 10) {
                guard video.isReadyForMoreMediaData, frames.append(frame, withPresentationTime: time) else {
                    throw writer.error ?? ScreenRecordingError.writerFailed
                }
                try mixer.advance(to: time)
            }
            if packet == 10 {
                gate.update(microphoneEnabled: true, authorization: .authorized, at: time)
                guard gate.allowsAudio(at: time), !gate.allowsAudio(at: time - CMTime(value: 1, timescale: 50)) else {
                    throw failure("Audio should start at the grant timestamp")
                }
            }
            if packet == 30 { gate.setSystemAudio(false, at: time) }
            if packet == 45 { gate.update(microphoneEnabled: false, authorization: .authorized, at: time) }
            if packet == 65 {
                gate.setSystemAudio(true, at: time)
                gate.update(microphoneEnabled: true, authorization: .authorized, at: time)
                let staleTime = time - CMTime(value: 1, timescale: 50)
                guard !gate.allowsSystemAudio(at: staleTime), !gate.allowsMicrophone(at: staleTime) else {
                    throw failure("A delayed muted sample entered the mix")
                }
            }
            if gate.allowsSystemAudio(at: time) {
                try mixer.append(RecordingAudioMixer.sampleBuffer(from: system, at: time), at: time)
            }
            // Deliver the microphone packets 80 ms late, keeping their original timestamps.
            let micTime = time - CMTime(value: 4, timescale: 50)
            if packet >= 24 && gate.allowsMicrophone(at: micTime) {
                try mixer.append(RecordingAudioMixer.sampleBuffer(from: microphone, at: micTime), at: micTime)
            }
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        video.markAsFinished()
        try await mixer.finish()
        await writer.finishWriting()
        guard writer.status == .completed else { throw writer.error ?? ScreenRecordingError.writerFailed }

        let end = start + CMTime(value: 8, timescale: 5)
        gate.update(microphoneEnabled: true, authorization: .denied, at: end)
        guard !gate.allowsAudio(at: end) else { throw failure("Audio continued after permission was revoked") }
        gate.update(microphoneEnabled: false, authorization: .denied, at: end)
        guard !gate.microphoneEnabled, gate.allowsAudio(at: end) else { throw failure("System-only audio was blocked") }
        try await validateRecording(at: url)
    }

    private static func validateRecording(at url: URL) async throws {
        let asset = AVURLAsset(url: url)
        guard let video = try await asset.loadTracks(withMediaType: .video).first,
              try await video.load(.timeRange).duration.seconds >= 1.59 else {
            throw failure("Video did not cover the permission wait")
        }
        let tracks = try await asset.loadTracks(withMediaType: .audio)
        guard tracks.count == 1, let track = tracks.first,
              let format = try await track.load(.formatDescriptions).first?.audioStreamBasicDescription,
              format.mFormatID == kAudioFormatMPEG4AAC, format.mChannelsPerFrame == 2 else {
            throw failure("Expected stereo AAC")
        }
        let reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM, AVLinearPCMIsFloatKey: true,
            AVLinearPCMBitDepthKey: 32, AVLinearPCMIsNonInterleaved: false, AVLinearPCMIsBigEndianKey: false
        ])
        reader.add(output)
        guard reader.startReading() else { throw reader.error ?? failure("Cannot decode AAC") }

        // An empty edit before the first audio packet represents silence on the video timeline.
        let rate = format.mSampleRate
        var pcm = [Float](repeating: 0, count: Int(rate) * 4)
        while let sample = output.copyNextSampleBuffer() {
            let start = Int((sample.presentationTimeStamp.seconds * rate).rounded()) * 2
            guard let data = sample.dataBuffer, start >= 0, start + sample.numSamples * 2 <= pcm.count else { continue }
            let status = pcm.withUnsafeMutableBufferPointer { buffer in
                CMBlockBufferCopyDataBytes(data, atOffset: 0, dataLength: sample.numSamples * 2 * MemoryLayout<Float>.size,
                                           destination: buffer.baseAddress! + start)
            }
            guard status == noErr else { throw failure("Cannot copy decoded audio") }
        }
        guard reader.status == .completed else { throw reader.error ?? failure("Cannot read mixed audio") }

        for channel in 0..<2 {
            for (offset, hasSystem, hasMic) in [(0.06, false, false), (0.26, true, false), (0.46, true, true),
                                               (0.70, false, true), (1.04, false, false), (1.41, true, true)] {
                // Measure both frequencies independently of the AAC encoder's phase delay.
                func amplitude(_ hertz: Double) -> Double {
                    let count = Int(0.08 * rate)
                    var real = 0.0, imaginary = 0.0
                    for i in 0..<count {
                        let sample = Double(pcm[2 * (Int(offset * rate) + i) + channel])
                        let angle = 2 * Double.pi * hertz * Double(i) / rate
                        real += sample * cos(angle)
                        imaginary += sample * sin(angle)
                    }
                    return 2 * hypot(real, imaginary) / Double(count)
                }
                let systemLevel = amplitude(500), micLevel = amplitude(1_000)
                guard (systemLevel > 0.04) == hasSystem, (micLevel > 0.04) == hasMic else {
                    throw failure("Channel \(channel) at \(offset)s had system=\(systemLevel) mic=\(micLevel)")
                }
            }
        }
    }

    private static func tone(hertz: Double, channels: AVAudioChannelCount) throws -> AVAudioPCMBuffer {
        guard let format = AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: channels),
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 960),
              let samples = buffer.floatChannelData else { throw failure("Could not create a test tone") }
        buffer.frameLength = buffer.frameCapacity
        for channel in 0..<Int(channels) {
            for i in 0..<Int(buffer.frameLength) {
                samples[channel][i] = 0.4 * Float(sin(2 * Double.pi * hertz * Double(i) / format.sampleRate))
            }
        }
        return buffer
    }

    private static func failure(_ message: String) -> NSError {
        NSError(domain: "SnapMarkAudioMixSmoke", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
    }
}
