import AppKit

UserDefaults.standard.set(180, forKey: "NSInitialToolTipDelay")

let app = NSApplication.shared
let smokeTestFlagPath = "/tmp/SnapMark-run-recording-smoke"
let scrollingSmokeTestFlagPath = "/tmp/SnapMark-run-scrolling-smoke"
let audioRecordingSmokeTestFlagPath = "/tmp/SnapMark-run-audio-recording-smoke"

if ProcessInfo.processInfo.arguments.contains("--editor-copy-paste-smoke-test") {
    let result = MainActor.assumeIsolated {
        EditorCopyPasteSmokeTestRunner.run()
    }
    exit(result)
}

if ProcessInfo.processInfo.arguments.contains("--editor-actions-smoke-test") {
    let result = MainActor.assumeIsolated {
        EditorActionsSmokeTestRunner.run()
    }
    exit(result)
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
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    ProcessInfo.processInfo.disableAutomaticTermination("SnapMark stays available from the menu bar between captures.")
    app.run()
}
