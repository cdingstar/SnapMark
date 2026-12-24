import AppKit

final class EditorWindow: NSPanel {
    override var canBecomeKey: Bool { true }

    override var canBecomeMain: Bool { true }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        // The source app keeps its menu bar while this panel receives keyboard input.
        if NSApp.mainMenu?.performKeyEquivalent(with: event) == true {
            return true
        }
        return super.performKeyEquivalent(with: event)
    }
}
