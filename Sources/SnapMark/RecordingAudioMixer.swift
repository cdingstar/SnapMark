import AVFoundation

struct RecordingAudioGate {
    private(set) var authorization: AVAuthorizationStatus?
    private var allowedFrom: CMTime?
    private var microphoneAllowedFrom: CMTime?
    private var systemAllowedFrom: CMTime?

    var microphoneEnabled: Bool { microphoneAllowedFrom != nil }
    var systemEnabled: Bool { systemAllowedFrom != nil }

    mutating func setSystemAudio(_ enabled: Bool, at time: CMTime) {
        guard enabled != systemEnabled else { return }
        systemAllowedFrom = enabled ? time : nil
    }

    func allowsSystemAudio(at time: CMTime) -> Bool {
        guard let systemAllowedFrom else { return false }
        return time >= systemAllowedFrom && allowsAudio(at: time)
    }

    mutating func update(microphoneEnabled: Bool, authorization: AVAuthorizationStatus, at time: CMTime) {
        microphoneAllowedFrom = microphoneEnabled ? time : nil
        self.authorization = authorization
        if microphoneEnabled && authorization != .authorized {
            allowedFrom = nil
        } else if allowedFrom == nil {
            allowedFrom = time
        }
    }

    func allowsMicrophone(at time: CMTime) -> Bool {
        guard let microphoneAllowedFrom else { return false }
        return time >= microphoneAllowedFrom && allowsAudio(at: time)
    }

    // A late callback can still contain sound from before permission was granted.
    func allowsAudio(at time: CMTime) -> Bool {
        guard let allowedFrom else { return false }
        return time >= allowedFrom
    }
}

// Both capture callbacks run on the recording sample queue. Mix by presentation
// time so a delayed microphone callback doesn't shift the voice behind the video.
final class RecordingAudioMixer {
    static let sampleRate = 48_000
    let input = AVAssetWriterInput(mediaType: .audio, outputSettings: [
        AVFormatIDKey: kAudioFormatMPEG4AAC,
        AVNumberOfChannelsKey: 2,
        AVSampleRateKey: sampleRate,
        AVEncoderBitRateKey: 128_000
    ])

    private let stereo = AVAudioFormat(standardFormatWithSampleRate: Double(sampleRate), channels: 2)!
    private let blockSize = sampleRate / 10
    private var blocks: [Int: AVAudioPCMBuffer] = [:]
    private var writtenThrough: Int?

    init() {
        input.expectsMediaDataInRealTime = true
    }

    func append(_ sample: CMSampleBuffer, at time: CMTime) throws {
        guard time.isNumeric, let description = sample.formatDescription else {
            throw ScreenRecordingError.writerInputUnavailable
        }
        let format = AVAudioFormat(cmAudioFormatDescription: description)
        guard format.sampleRate == stereo.sampleRate, format.commonFormat == .pcmFormatFloat32 else {
            throw ScreenRecordingError.writerInputUnavailable
        }

        let start = Int(time.convertScale(CMTimeScale(Self.sampleRate), method: .roundHalfAwayFromZero).value)
        try sample.withAudioBufferList { list, _ in
            guard let pcm = AVAudioPCMBuffer(pcmFormat: format, bufferListNoCopy: list.unsafePointer),
                  pcm.frameLength >= sample.numSamples,
                  let source = pcm.floatChannelData else { throw ScreenRecordingError.writerInputUnavailable }
            var frame = max(start, writtenThrough ?? 0)
            while frame < start + sample.numSamples {
                let base = frame - frame % blockSize
                let offset = frame - base
                let count = min(blockSize - offset, start + sample.numSamples - frame)
                if blocks[base] == nil {
                    blocks[base] = try emptyBlock()
                }
                let buffer = blocks[base]!
                buffer.frameLength = max(buffer.frameLength, AVAudioFrameCount(offset + count))
                for channel in 0..<2 {
                    let src = source[channel % Int(format.channelCount)]
                    let dst = buffer.floatChannelData![channel] + offset
                    for i in 0..<count {
                        let value = dst[i] + src[(frame - start + i) * pcm.stride]
                        dst[i] = max(-1, min(1, value))
                    }
                }
                frame += count
            }
        }

        // Allow 200 ms of skew without waiting indefinitely for an idle source.
        try flush(through: start + sample.numSamples - 2 * blockSize)
        if blocks.count > 10 {
            // Bound the queue to one second if the encoder stalls.
            let oldest = blocks.keys.min()!
            blocks.removeValue(forKey: oldest)
            writtenThrough = oldest + blockSize
            throw ScreenRecordingError.writerFailed
        }
    }

    // AAC encoders can collapse gaps between packets. Keep the audio timeline
    // moving with the video during mute, without adding a track to silent videos.
    func advance(to time: CMTime) throws {
        guard writtenThrough != nil || !blocks.isEmpty else { return }
        let frame = time.convertScale(CMTimeScale(Self.sampleRate), method: .roundHalfAwayFromZero).value
        try flush(through: Int(frame) - 2 * blockSize)
    }

    private func emptyBlock() throws -> AVAudioPCMBuffer {
        guard let buffer = AVAudioPCMBuffer(pcmFormat: stereo, frameCapacity: AVAudioFrameCount(blockSize)) else {
            throw ScreenRecordingError.writerInputUnavailable
        }
        for channel in 0..<2 {
            buffer.floatChannelData![channel].initialize(repeating: 0, count: blockSize)
        }
        return buffer
    }

    func finish() async throws {
        defer { input.markAsFinished() }
        // After capture stops there is no next packet to retry a busy encoder.
        let deadline = ContinuousClock.now + .seconds(1)
        while true {
            try flush(through: .max)
            if blocks.isEmpty { return }
            guard ContinuousClock.now < deadline else { throw ScreenRecordingError.writerFailed }
            try await Task.sleep(for: .milliseconds(10))
        }
    }

    private func flush(through end: Int) throws {
        guard var base = writtenThrough ?? blocks.keys.min() else { return }
        while base + blockSize <= end {
            if end == .max && blocks.isEmpty { return }
            guard input.isReadyForMoreMediaData else { return }
            let buffer = try blocks.removeValue(forKey: base) ?? emptyBlock()
            if end != .max || !blocks.isEmpty { buffer.frameLength = buffer.frameCapacity }
            let time = CMTime(value: Int64(base), timescale: CMTimeScale(Self.sampleRate))
            let sample = try Self.sampleBuffer(from: buffer, at: time)
            guard input.append(sample) else { throw ScreenRecordingError.writerFailed }
            base += blockSize
            writtenThrough = base
        }
    }

    static func sampleBuffer(from buffer: AVAudioPCMBuffer, at time: CMTime) throws -> CMSampleBuffer {
        let timing = CMSampleTimingInfo(
            duration: CMTime(value: 1, timescale: CMTimeScale(Self.sampleRate)),
            presentationTimeStamp: time, decodeTimeStamp: .invalid
        )
        let sample = try CMSampleBuffer(
            dataBuffer: nil, formatDescription: buffer.format.formatDescription,
            numSamples: Int(buffer.frameLength), sampleTimings: [timing], sampleSizes: []
        )
        try sample.setDataBuffer(fromAudioBufferList: buffer.audioBufferList)
        return sample
    }
}
