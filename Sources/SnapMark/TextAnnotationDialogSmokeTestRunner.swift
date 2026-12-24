import AppKit

@MainActor
enum TextAnnotationDialogSmokeTestRunner {
    static func run() -> Int32 {
        let delegate = AppDelegate()
        delegate.configureMainMenu()
        NSApp.finishLaunching()
        NSApp.setActivationPolicy(.regular)

        NSApp.deactivate()
        let focusDialog = TextAnnotationDialogController()
        var receivedKeyboardFocus = false
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
            guard let window = focusDialog.window,
                  let textView = window.contentView.flatMap({ descendants(of: $0).compactMap { $0 as? NSTextView }.first }) else {
                NSApp.stopModal(withCode: .cancel)
                return
            }
            receivedKeyboardFocus = NSApp.isActive && window.isKeyWindow && window.firstResponder === textView
            if !receivedKeyboardFocus {
                fputs("text-annotation-dialog-focus active=\(NSApp.isActive) key=\(window.isKeyWindow) first=\(window.firstResponder === textView)\n", stderr)
            }
            NSApp.stopModal(withCode: .cancel)
        }
        _ = focusDialog.runModal()
        guard receivedKeyboardFocus else { return fail("inactive-app-dialog-keyboard-focus") }

        let initialText = "\u{6587}\u{5b57} Existing"
        let dialog = TextAnnotationDialogController(defaultText: initialText)
        guard let window = dialog.window, let contentView = window.contentView else {
            return fail("dialog-window")
        }
        defer { window.orderOut(nil) }
        contentView.layoutSubtreeIfNeeded()
        guard let textView = descendants(of: contentView).compactMap({ $0 as? NSTextView }).first,
              let scrollView = textView.enclosingScrollView else {
            return fail("text-view")
        }
        guard textView.frame.width >= scrollView.contentSize.width - 1,
              textView.frame.height >= scrollView.contentSize.height,
              textView.isEditable,
              textView.isSelectable,
              textView.string == initialText,
              hasVisibleGlyphs(textView) else {
            return fail("initial-text-not-visible")
        }

        window.makeKeyAndOrderFront(nil)
        let modalSession = NSApp.beginModalSession(for: window)
        defer { NSApp.endModalSession(modalSession) }
        _ = NSApp.runModalSession(modalSession)
        guard window.makeFirstResponder(textView) else { return fail("input-focus") }
        textView.setSelectedRange(NSRange(location: textView.string.utf16.count, length: 0))
        let input = "\nTyped \u{6587}\u{5b57}"
        textView.insertText(input, replacementRange: textView.selectedRange())
        let typedText = initialText + input
        guard textView.string == typedText,
              hasVisibleGlyphs(textView),
              hasPreview(typedText, in: contentView) else {
            return fail("typed-text-and-preview")
        }

        let pasteboard = NSPasteboard.general
        let savedItems = (pasteboard.pasteboardItems ?? []).map { item in
            let savedItem = NSPasteboardItem()
            for type in item.types {
                if let data = item.data(forType: type) {
                    savedItem.setData(data, forType: type)
                }
            }
            return savedItem
        }
        defer {
            pasteboard.clearContents()
            pasteboard.writeObjects(savedItems)
        }

        textView.selectAll(nil)
        NSApp.mainMenu?.update()
        guard let copyEvent = commandEvent("c", keyCode: 8, window: window) else { return fail("copy-key-event") }
        let copyHandled = NSApp.mainMenu?.performKeyEquivalent(with: copyEvent) == true
        guard copyHandled, pasteboard.string(forType: .string) == typedText else {
            return fail("command-c-text modal=\(NSApp.modalWindow === window) handled=\(copyHandled)")
        }

        let pastedText = "\u{6587}\u{5b57} Paste\nSecond line"
        pasteboard.clearContents()
        pasteboard.setString(pastedText, forType: .string)
        NSApp.mainMenu?.update()
        guard let pasteEvent = commandEvent("v", keyCode: 9, window: window),
              NSApp.mainMenu?.performKeyEquivalent(with: pasteEvent) == true,
              textView.string == pastedText,
              hasVisibleGlyphs(textView),
              hasPreview(pastedText, in: contentView) else {
            return fail("command-v-text-and-preview")
        }

        textView.selectAll(nil)
        textView.insertText(String(repeating: "\u{6587}\u{5b57} Line\n", count: 30), replacementRange: textView.selectedRange())
        guard textView.frame.height > scrollView.contentSize.height,
              textView.frame.width <= scrollView.contentSize.width + 1 else {
            return fail("multiline-scroll-layout")
        }
        print("text-annotation-dialog-smoke-ok focus=active input=visible preview=synced copy=text paste=multiline scroll=vertical")
        return 0
    }

    private static func descendants(of view: NSView) -> [NSView] {
        view.subviews.flatMap { [$0] + descendants(of: $0) }
    }

    private static func hasPreview(_ text: String, in view: NSView) -> Bool {
        descendants(of: view).compactMap { $0 as? NSTextField }
            .contains { $0.stringValue == String(text.prefix(8)) }
    }

    private static func hasVisibleGlyphs(_ textView: NSTextView) -> Bool {
        guard let layoutManager = textView.layoutManager, let container = textView.textContainer else { return false }
        layoutManager.ensureLayout(for: container)
        let glyphRange = layoutManager.glyphRange(for: container)
        let bounds = layoutManager.boundingRect(forGlyphRange: glyphRange, in: container)
            .offsetBy(dx: textView.textContainerOrigin.x, dy: textView.textContainerOrigin.y)
        return glyphRange.length > 0 && bounds.width > 0 && bounds.intersects(textView.visibleRect)
    }

    private static func commandEvent(_ character: String, keyCode: UInt16, window: NSWindow) -> NSEvent? {
        NSEvent.keyEvent(
            with: .keyDown,
            location: .zero,
            modifierFlags: .command,
            timestamp: 0,
            windowNumber: window.windowNumber,
            context: nil,
            characters: character,
            charactersIgnoringModifiers: character,
            isARepeat: false,
            keyCode: keyCode
        )
    }

    private static func fail(_ reason: String) -> Int32 {
        fputs("text-annotation-dialog-smoke-failed \(reason)\n", stderr)
        return 1
    }
}
