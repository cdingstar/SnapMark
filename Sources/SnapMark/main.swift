import AppKit

UserDefaults.standard.set(180, forKey: "NSInitialToolTipDelay")

let app = NSApplication.shared
let smokeTestFlagPath = "/tmp/SnapMark-run-recording-smoke"

if ProcessInfo.processInfo.arguments.contains("--recording-smoke-test")
    || FileManager.default.fileExists(atPath: smokeTestFlagPath) {
    try? FileManager.default.removeItem(atPath: smokeTestFlagPath)
    app.setActivationPolicy(.accessory)
    RecordingSmokeTestRunner.run()
}

let delegate = AppDelegate()

app.delegate = delegate
app.setActivationPolicy(.accessory)
ProcessInfo.processInfo.disableAutomaticTermination("SnapMark stays available from the menu bar between captures.")
app.run()
