import AppKit

UserDefaults.standard.set(180, forKey: "NSInitialToolTipDelay")

let app = NSApplication.shared
let smokeTestFlagPath = "/tmp/SnapMark-run-recording-smoke"
let scrollingSmokeTestFlagPath = "/tmp/SnapMark-run-scrolling-smoke"
let audioRecordingSmokeTestFlagPath = "/tmp/SnapMark-run-audio-recording-smoke"

if ProcessInfo.processInfo.arguments.contains("--fullscreen-space-smoke-test") {
    exit(MainActor.assumeIsolated { FullscreenSpaceSmokeTestRunner.run() })
}

if ProcessInfo.processInfo.arguments.contains("--desktop-capture-smoke-test") {
    let withExistingWindow = ProcessInfo.processInfo.arguments.contains("--with-existing-window")
    exit(MainActor.assumeIsolated {
        FullscreenSpaceSmokeTestRunner.run(fullScreen: false, withExistingWindow: withExistingWindow)
    })
}

if let index = ProcessInfo.processInfo.arguments.firstIndex(of: "--fullscreen-space-smoke-host"),
   ProcessInfo.processInfo.arguments.indices.contains(index + 1) {
    let directory = URL(fileURLWithPath: ProcessInfo.processInfo.arguments[index + 1])
    exit(MainActor.assumeIsolated { FullscreenSpaceSmokeTestRunner.run(hostDirectory: directory) })
}

if let index = ProcessInfo.processInfo.arguments.firstIndex(of: "--desktop-capture-smoke-host"),
   ProcessInfo.processInfo.arguments.indices.contains(index + 1) {
    let directory = URL(fileURLWithPath: ProcessInfo.processInfo.arguments[index + 1])
    exit(MainActor.assumeIsolated { FullscreenSpaceSmokeTestRunner.run(hostDirectory: directory, fullScreen: false) })
}

if ProcessInfo.processInfo.arguments.contains("--user-action-log-smoke-test") {
    exit(UserActionLoggerSmokeTestRunner.run())
}

if ProcessInfo.processInfo.arguments.contains("--clipboard-smoke-test") {
    exit(MainActor.assumeIsolated { ClipboardSmokeTestRunner.run() })
}

if ProcessInfo.processInfo.arguments.contains("--clipboard-image-trace-smoke-test") {
    exit(MainActor.assumeIsolated { ClipboardImageTraceSmokeTestRunner.run() })
}

if ProcessInfo.processInfo.arguments.contains("--clipboard-rollback-recovery-smoke-test") {
    exit(MainActor.assumeIsolated { ClipboardRollbackRecoverySmokeTestRunner.run() })
}

if ProcessInfo.processInfo.arguments.contains("--capture-clipboard-smoke-test") {
    exit(MainActor.assumeIsolated { CaptureClipboardSmokeTestRunner.run() })
}

if let index = ProcessInfo.processInfo.arguments.firstIndex(of: "--capture-clipboard-smoke-reader"),
   ProcessInfo.processInfo.arguments.indices.contains(index + 1) {
    let directory = URL(fileURLWithPath: ProcessInfo.processInfo.arguments[index + 1])
    exit(MainActor.assumeIsolated { CaptureClipboardSmokeTestRunner.runReader(directory: directory) })
}

if ProcessInfo.processInfo.arguments.contains("--editor-copy-paste-smoke-test") {
    let result = MainActor.assumeIsolated {
        EditorCopyPasteSmokeTestRunner.run()
    }
    exit(result)
}

if ProcessInfo.processInfo.arguments.contains("--text-annotation-dialog-smoke-test") {
    let result = MainActor.assumeIsolated {
        TextAnnotationDialogSmokeTestRunner.run()
    }
    exit(result)
}

if ProcessInfo.processInfo.arguments.contains("--editor-hand-selection-smoke-test") {
    let result = MainActor.assumeIsolated {
        EditorHandSelectionSmokeTestRunner.run()
    }
    exit(result)
}

if ProcessInfo.processInfo.arguments.contains("--editor-actions-smoke-test") {
    let result = MainActor.assumeIsolated {
        EditorActionsSmokeTestRunner.run()
    }
    exit(result)
}

if ProcessInfo.processInfo.arguments.contains("--translation-smoke-test") {
    exit(MainActor.assumeIsolated { TranslationSmokeTestRunner.run() })
}

if ProcessInfo.processInfo.arguments.contains("--ocr-smoke-test") {
    let result = MainActor.assumeIsolated {
        OCRSmokeTestRunner.run()
    }
    exit(result)
}

if ProcessInfo.processInfo.arguments.contains("--recording-controls-smoke-test") {
    app.setActivationPolicy(.accessory)
    Task { @MainActor in
        do {
            try await RecordingControlsSmokeTestRunner.run()
            print("recording-controls-smoke-ok")
            exit(0)
        } catch {
            print("recording-controls-smoke-fail \(error)")
            exit(1)
        }
    }
    app.run()
}

if ProcessInfo.processInfo.arguments.contains("--audio-mix-smoke-test") {
    Task {
        do {
            try await RecordingAudioMixSmokeTestRunner.run()
            print("audio-mix-smoke-ok")
            exit(0)
        } catch {
            print("audio-mix-smoke-fail \(error)")
            exit(1)
        }
    }
    app.run()
}

if ProcessInfo.processInfo.arguments.contains("--recording-smoke-test")
    || FileManager.default.fileExists(atPath: smokeTestFlagPath) {
    try? FileManager.default.removeItem(atPath: smokeTestFlagPath)
    app.setActivationPolicy(.accessory)
    RecordingSmokeTestRunner.run()
}

if ProcessInfo.processInfo.arguments.contains("--scrolling-smoke-test")
    || FileManager.default.fileExists(atPath: scrollingSmokeTestFlagPath) {
    try? FileManager.default.removeItem(atPath: scrollingSmokeTestFlagPath)
    app.setActivationPolicy(.regular)
    ScrollingSmokeTestRunner.run()
}

if ProcessInfo.processInfo.arguments.contains("--audio-recording-smoke-test")
    || FileManager.default.fileExists(atPath: audioRecordingSmokeTestFlagPath) {
    try? FileManager.default.removeItem(atPath: audioRecordingSmokeTestFlagPath)
    app.setActivationPolicy(.accessory)
    AudioRecordingSmokeTestRunner.run()
}

MainActor.assumeIsolated {
    UserActionLogger.shared.startSession()
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    ProcessInfo.processInfo.disableAutomaticTermination("SnapMark stays available from the menu bar between captures.")
    app.run()
}
