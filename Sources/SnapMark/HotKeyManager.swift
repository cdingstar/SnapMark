import AppKit
import Carbon.HIToolbox

enum HotKeyRegistrationResult: Equatable {
    case registered
    case failed(OSStatus)
    case unresponsive

    var isRegistered: Bool {
        self == .registered
    }

    var status: OSStatus? {
        switch self {
        case .registered:
            return nil
        case .failed(let status):
            return status
        case .unresponsive:
            return nil
        }
    }

    var isOccupied: Bool {
        guard let status else { return false }
        return status == eventHotKeyExistsErr
    }
}

final class HotKeyManager {
    typealias Handler = () -> Void

    private static let signature: OSType = {
        var result: UInt32 = 0
        for scalar in "SNPM".unicodeScalars {
            result = (result << 8) + scalar.value
        }
        return OSType(result)
    }()

    private var hotKeyRefs: [UInt32: EventHotKeyRef?] = [:]
    private var exclusiveRegionShortcut: KeyboardShortcut?
    private var eventHandler: EventHandlerRef?
    private var handlers: [UInt32: Handler] = [:]

    deinit {
        hotKeyRefs.values.forEach { ref in
            if let ref {
                UnregisterEventHotKey(ref)
            }
        }

        if let eventHandler {
            RemoveEventHandler(eventHandler)
        }
    }

    func register(regionShortcut: KeyboardShortcut, region: @escaping Handler) -> HotKeyRegistrationResult {
        handlers[1] = region

        installHandlerIfNeeded()
        return updateRegionShortcut(regionShortcut)
    }

    func updateRegionShortcut(_ shortcut: KeyboardShortcut) -> HotKeyRegistrationResult {
        unregisterHotKey(id: 1)
        let status = registerHotKey(
            id: 1,
            shortcut: shortcut,
            options: UInt32(kEventHotKeyExclusive)
        )
        exclusiveRegionShortcut = status == noErr ? shortcut : nil
        return status == noErr ? .registered : .failed(status)
    }

    func hasExclusiveRegionShortcut(_ shortcut: KeyboardShortcut) -> Bool {
        exclusiveRegionShortcut == shortcut && hotKeyRefs[1] != nil
    }

    func unregisterRegionShortcut() {
        unregisterHotKey(id: 1)
    }

    func registerRecordingStopShortcut(_ stop: @escaping Handler) -> HotKeyRegistrationResult {
        handlers[2] = stop
        installHandlerIfNeeded()
        unregisterHotKey(id: 2)
        let status = registerHotKey(id: 2, shortcut: .recordingStopEsc, options: 0)
        return status == noErr ? .registered : .failed(status)
    }

    func unregisterRecordingStopShortcut() {
        unregisterHotKey(id: 2)
    }

    private func installHandlerIfNeeded() {
        guard eventHandler == nil else { return }

        var eventSpec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let selfPointer = Unmanaged.passUnretained(self).toOpaque()

        InstallEventHandler(
            GetApplicationEventTarget(),
            { _, eventRef, userData in
                guard let eventRef, let userData else { return noErr }

                var hotKeyID = EventHotKeyID()
                let status = GetEventParameter(
                    eventRef,
                    EventParamName(kEventParamDirectObject),
                    EventParamType(typeEventHotKeyID),
                    nil,
                    MemoryLayout<EventHotKeyID>.size,
                    nil,
                    &hotKeyID
                )

                guard status == noErr else { return status }

                let manager = Unmanaged<HotKeyManager>.fromOpaque(userData).takeUnretainedValue()
                if Thread.isMainThread {
                    manager.handlers[hotKeyID.id]?()
                } else {
                    DispatchQueue.main.async {
                        manager.handlers[hotKeyID.id]?()
                    }
                }

                return noErr
            },
            1,
            &eventSpec,
            selfPointer,
            &eventHandler
        )
    }

    private func unregisterHotKey(id: UInt32) {
        if let ref = hotKeyRefs[id], let ref {
            UnregisterEventHotKey(ref)
        }
        hotKeyRefs.removeValue(forKey: id)
        if id == 1 {
            exclusiveRegionShortcut = nil
        }
    }

    private func registerHotKey(id: UInt32, shortcut: KeyboardShortcut, options: UInt32) -> OSStatus {
        let hotKeyID = EventHotKeyID(signature: HotKeyManager.signature, id: id)
        var ref: EventHotKeyRef?
        let status = RegisterEventHotKey(
            shortcut.keyCode,
            shortcut.carbonModifiers,
            hotKeyID,
            GetApplicationEventTarget(),
            options,
            &ref
        )

        if status == noErr {
            hotKeyRefs[id] = ref
        }

        return status
    }
}
