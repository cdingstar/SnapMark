import Foundation

enum RecordingSpeakerSmokeTest {
    @MainActor
    static func run() throws {
        typealias Output = RecordingSpeakerControl.Output
        let playing = Output(device: 1, muted: false)
        let silent = Output(device: 1, muted: true)
        var current: Output? = playing
        var writes: [Output] = []
        var changed: (() -> Void)?
        var writable = true
        let control = RecordingSpeakerControl(read: { current }, write: { device, muted in
            guard writable else { return false }
            let result = Output(device: device, muted: muted)
            writes.append(result)
            current = result
            return true
        }, observe: { _, callback in
            changed = callback
            return { changed = nil }
        })

        func check(_ condition: Bool, _ message: String) throws {
            guard condition else {
                throw NSError(domain: "SnapMarkRecordingSpeaker", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
            }
        }

        try check(control.setMuted(true) && current == silent, "Failed to mute the output")
        changed?()
        control.restore()
        control.restore()
        try check(writes == [silent, playing] && changed == nil, "Expected one unmute on stop")

        current = silent
        try check(control.setMuted(true) && writes.count == 2, "Already muted output was changed")
        try check(control.setMuted(false) && current == playing, "Explicit unmute failed")
        control.restore()
        try check(current == silent && writes.count == 4, "Previously muted output was not restored")

        try check(control.setMuted(false) && control.setMuted(true), "Double toggle failed")
        control.restore()
        try check(writes.count == 6 && current == silent, "Stop changed an already restored output")

        try check(control.setMuted(false), "Could not begin manual change check")
        current = silent
        changed?()
        current = playing
        control.restore()
        try check(writes.count == 7 && changed == nil, "Manual changes should take precedence")

        try check(control.setMuted(true), "Could not begin output switch check")
        current = Output(device: 2, muted: true)
        control.restore()
        try check(writes.count == 8 && changed == nil, "Stop altered a different device")

        writable = false
        try check(!control.setMuted(false), "Read-only output accepted a change")
        current = nil
        try check(!control.setMuted(true), "Missing output accepted a change")
        control.restore()
        try check(writes.count == 8 && changed == nil, "Unsupported output left a restore pending")
    }
}
