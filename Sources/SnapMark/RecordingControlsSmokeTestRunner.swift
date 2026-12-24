import AppKit

@MainActor
enum RecordingControlsSmokeTestRunner {
    static func run() async throws {
        try RecordingSpeakerSmokeTest.run()
        let screen = NSScreen.main?.visibleFrame ?? .zero
        let overlay = RecordingOverlayWindowController(targetRect: screen)
        var singles = 0
        var doubles = 0
        var stops = 0
        overlay.onToggleMicrophone = { singles += 1 }
        overlay.onToggleAllAudio = { doubles += 1 }
        overlay.onStop = { stops += 1 }
        overlay.updateAudio(microphone: true, system: true, microphoneUnavailable: false)
        overlay.show()

        let controls = NSApp.windows.compactMap(\.contentView).flatMap(\.subviews).compactMap { $0 as? NSButton }
        guard let button = controls.first(where: { $0.identifier?.rawValue == "recordingAudioButton" }),
              let window = button.window, let view = button.superview,
              let stop = view.subviews.compactMap({ $0 as? NSButton }).first(where: { $0 !== button }) else {
            throw failure("Missing recording controls")
        }
        view.layoutSubtreeIfNeeded()
        guard screen.contains(window.frame), button.frame.width >= 44, stop.frame.width >= 100,
              button.frame.maxX < stop.frame.minX else { throw failure("HUD controls clipped or overlapped") }

        var tips = Set<String>()
        for mic in [true, false] {
            for system in [true, false] {
                overlay.updateAudio(microphone: mic, system: system, microphoneUnavailable: false)
                guard let tip = button.toolTip, button.image != nil, tips.insert(tip).inserted else {
                    throw failure("Missing or indistinguishable audio state")
                }
                var options = ScreenRecordingOptions(recordsSystemAudio: system, recordsMicrophoneAudio: mic)
                options.toggleAll()
                let turnOn = !mic && !system
                guard options.recordsMicrophoneAudio == turnOn, options.recordsSystemAudio == turnOn else {
                    throw failure("Incorrect double-click state")
                }
            }
        }

        func click(_ count: Int) throws {
            let center = view.convert(NSPoint(x: button.frame.midX, y: button.frame.midY), to: nil)
            func mouse(_ type: NSEvent.EventType) -> NSEvent? {
                NSEvent.mouseEvent(with: type, location: center, modifierFlags: [],
                                   timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                                   context: nil, eventNumber: count, clickCount: count, pressure: 1)
            }
            guard let down = mouse(.leftMouseDown), let up = mouse(.leftMouseUp) else { throw failure("Mouse event") }
            NSApp.postEvent(up, atStart: true)
            window.sendEvent(down)
        }
        let interval = Duration.seconds(NSEvent.doubleClickInterval + 0.12)
        try click(1)
        try await Task.sleep(for: interval)
        guard singles == 1, doubles == 0 else { throw failure("Single click should only toggle the microphone") }
        try click(1)
        try click(2)
        try await Task.sleep(for: interval)
        guard singles == 1, doubles == 1, stops == 0 else { throw failure("Double click triggered extra actions") }
        try click(1)
        stop.performClick(nil)
        overlay.close()
        try await Task.sleep(for: interval)
        guard singles == 1, doubles == 1, stops == 1 else { throw failure("Stop left a pending audio action") }
    }

    private static func failure(_ message: String) -> NSError {
        NSError(domain: "SnapMarkRecordingControls", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
    }
}
