import CoreAudio
import Foundation

@MainActor
final class RecordingSpeakerControl {
    struct Output: Equatable {
        let device: AudioDeviceID
        let muted: Bool
    }

    private let read: () -> Output?
    private let write: (AudioDeviceID, Bool) -> Bool
    private let observe: (AudioDeviceID, @escaping () -> Void) -> () -> Void
    private var changedOutput: Output?
    private var stopObserving: (() -> Void)?

    convenience init() {
        self.init(read: SystemOutput.current, write: SystemOutput.setMuted, observe: SystemOutput.observe)
    }

    init(read: @escaping () -> Output?, write: @escaping (AudioDeviceID, Bool) -> Bool,
         observe: @escaping (AudioDeviceID, @escaping () -> Void) -> () -> Void) {
        self.read = read
        self.write = write
        self.observe = observe
    }

    deinit { stopObserving?() }

    func setMuted(_ muted: Bool) -> Bool {
        guard let current = read() else { return false }
        if current != changedOutput { forgetChange() }
        guard current.muted != muted else { return true }
        guard write(current.device, muted) else { return false }

        // Mute is binary. A second change on the same output returns it to its original state.
        if changedOutput != nil {
            forgetChange()
        } else {
            changedOutput = Output(device: current.device, muted: muted)
            stopObserving = observe(current.device) { [weak self] in
                guard let self, self.read() != self.changedOutput else { return }
                self.forgetChange()
            }
        }
        return true
    }

    func restore() {
        defer { forgetChange() }
        guard let changedOutput, read() == changedOutput else { return }
        _ = write(changedOutput.device, !changedOutput.muted)
    }

    private func forgetChange() {
        changedOutput = nil
        stopObserving?()
        stopObserving = nil
    }
}

private enum SystemOutput {
    static let system = AudioObjectID(kAudioObjectSystemObject)
    static let deviceAddress = AudioObjectPropertyAddress(
        mSelector: kAudioHardwarePropertyDefaultOutputDevice, mScope: kAudioObjectPropertyScopeGlobal,
        mElement: kAudioObjectPropertyElementMain
    )
    static let muteAddress = AudioObjectPropertyAddress(
        mSelector: kAudioDevicePropertyMute, mScope: kAudioObjectPropertyScopeOutput,
        mElement: kAudioObjectPropertyElementMain
    )

    static func current() -> RecordingSpeakerControl.Output? {
        guard let device = value(system, deviceAddress), device != kAudioObjectUnknown,
              let mute = value(device, muteAddress) else { return nil }
        return .init(device: device, muted: mute != 0)
    }

    static func value(_ object: AudioObjectID, _ property: AudioObjectPropertyAddress) -> UInt32? {
        var address = property
        var result: UInt32 = 0
        var size = UInt32(MemoryLayout.size(ofValue: result))
        guard AudioObjectGetPropertyData(object, &address, 0, nil, &size, &result) == noErr else { return nil }
        return result
    }

    static func setMuted(_ device: AudioDeviceID, _ muted: Bool) -> Bool {
        var address = muteAddress
        var writable = DarwinBoolean(false)
        guard AudioObjectIsPropertySettable(device, &address, &writable) == noErr, writable.boolValue,
              value(system, deviceAddress) == device else { return false }
        var mute: UInt32 = muted ? 1 : 0
        return AudioObjectSetPropertyData(device, &address, 0, nil, UInt32(MemoryLayout.size(ofValue: mute)), &mute) == noErr
    }

    static func observe(_ device: AudioDeviceID, change: @escaping () -> Void) -> () -> Void {
        let listener: AudioObjectPropertyListenerBlock = { _, _ in change() }
        var output = deviceAddress
        var mute = muteAddress
        AudioObjectAddPropertyListenerBlock(system, &output, .main, listener)
        AudioObjectAddPropertyListenerBlock(device, &mute, .main, listener)
        return {
            AudioObjectRemovePropertyListenerBlock(system, &output, .main, listener)
            AudioObjectRemovePropertyListenerBlock(device, &mute, .main, listener)
        }
    }
}
