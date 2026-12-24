import AppKit

@MainActor
enum EditorActionsSmokeTestRunner {
    static func run() -> Int32 {
        let fileManager = FileManager.default
        let directory = fileManager.temporaryDirectory
            .appendingPathComponent("SnapMark-editor-actions-\(UUID().uuidString)", isDirectory: true)
        do {
            try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        } catch {
            return fail("temporary-directory")
        }
        defer { try? fileManager.removeItem(at: directory) }

        let image = makeTestImage(size: CGSize(width: 128, height: 84))
        guard testUndoRedo(with: image) else { return fail("undo-redo") }
        guard testCaptureWindowPlacement(with: image, directory: directory) else { return fail("editor-placement") }

        let pasteboard = NSPasteboard.withUniqueName()
        guard EditorClipboard.write(image, to: pasteboard), pasteboard.data(forType: .png) != nil else {
            return fail("copy")
        }

        let savedURL = directory.appendingPathComponent("saved.png")
        do {
            try AutoSaveStore.save(image, to: savedURL)
        } catch {
            return fail("save")
        }
        guard NSImage(contentsOf: savedURL)?.snapMarkPixelSize == image.snapMarkPixelSize else {
            return fail("save-pixels")
        }

        guard let dragURL = AutoSaveStore.writeTemporaryImage(image) else {
            return fail("drag-copy-file")
        }
        defer { try? fileManager.removeItem(at: dragURL) }
        guard NSImage(contentsOf: dragURL)?.snapMarkPixelSize == image.snapMarkPixelSize else {
            return fail("drag-copy-pixels")
        }

        _ = NSSharingServicePicker(items: [image])
        _ = NSColorSampler()
        do {
            _ = try OCRService.recognizeText(in: image)
        } catch {
            return fail("ocr")
        }
        guard testOCRResultLifecycle(with: image, directory: directory) else { return fail("ocr-result-lifecycle") }

        let expectedPinnedFrame = CGRect(x: 170, y: 140, width: 520, height: 340)
        let pinned = PinnedImageWindowController(image: image, frame: expectedPinnedFrame)
        guard
            pinned.window?.level == .floating,
            pinned.window?.collectionBehavior.contains(.canJoinAllSpaces) == true,
            pinned.window?.frame == expectedPinnedFrame,
            pinned.window?.canBecomeKey == true,
            pinned.window?.styleMask.contains(.closable) == true
        else {
            return fail("pin")
        }
        var pinnedDidClose = false
        pinned.onClose = { pinnedDidClose = true }
        pinned.show()
        guard
            pinned.window?.frame == expectedPinnedFrame,
            let window = pinned.window,
            let closeEvent = NSEvent.keyEvent(
                with: .keyDown,
                location: .zero,
                modifierFlags: .command,
                timestamp: 0,
                windowNumber: window.windowNumber,
                context: nil,
                characters: "w",
                charactersIgnoringModifiers: "w",
                isARepeat: false,
                keyCode: 13
            ),
            window.performKeyEquivalent(with: closeEvent)
        else {
            return fail("pin-command-w")
        }
        RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        guard pinnedDidClose, pinned.window?.isVisible == false else {
            return fail("pin-close-lifecycle")
        }

        let originalURL = directory.appendingPathComponent("original.png")
        let editedURL = directory.appendingPathComponent("edited.png")
        let controller = EditorWindowController(image: image, originalSaveURL: originalURL)
        controller.editedSaveURL = editedURL
        controller.hasUserEdits = true
        do {
            try AutoSaveStore.save(image, to: editedURL)
        } catch {
            return fail("edited-save")
        }

        guard validateToolbarActions(controller) else { return fail("toolbar-actions") }

        var deletedHistory = false
        controller.onDelete = { deletedHistory = true }
        controller.deleteCurrentCapture(moveToTrash: false)
        guard
            deletedHistory,
            !fileManager.fileExists(atPath: originalURL.path),
            !fileManager.fileExists(atPath: editedURL.path),
            controller.savesEditsOnClose == false
        else {
            return fail("delete")
        }

        print("editor-actions-smoke-ok actions=undo,redo,ocr,ocr-auto-close,ocr-copy-close,eyedropper,delete,copy,save,drag-copy,pin,share")
        return 0
    }

    private static func testCaptureWindowPlacement(with image: NSImage, directory: URL) -> Bool {
        guard !NSScreen.screens.isEmpty else { return false }
        for (index, screen) in NSScreen.screens.enumerated() {
            let url = directory.appendingPathComponent("placement-\(index).png")
            let controller = EditorWindowController(image: image, originalSaveURL: url, screen: screen)
            defer { controller.closeForExit() }
            guard let window = controller.window else { return false }
            let behavior = window.collectionBehavior
            guard
                behavior.contains(.moveToActiveSpace),
                behavior.contains(.fullScreenAuxiliary),
                behavior.contains(.canJoinAllApplications),
                !behavior.contains(.canJoinAllSpaces),
                abs(window.frame.midX - screen.visibleFrame.midX) <= 1,
                abs(window.frame.midY - screen.visibleFrame.midY) <= 1
            else {
                return false
            }
            controller.showWindow(nil)
            RunLoop.current.run(until: Date().addingTimeInterval(0.05))
            guard screen.frame.contains(CGPoint(x: window.frame.midX, y: window.frame.midY)),
                  window.firstResponder === controller.canvasView else {
                return false
            }
            var movedFrame = window.frame
            movedFrame.origin.x += 16
            movedFrame.origin.y -= 12
            window.setFrame(movedFrame, display: false)
            movedFrame = window.frame
            controller.showWindow(nil)
            guard window.frame == movedFrame else { return false }
        }
        print("editor-placement-smoke-ok displays=\(NSScreen.screens.count)")
        return true
    }

    private static func testOCRResultLifecycle(with image: NSImage, directory: URL) -> Bool {
        let autoCloseURL = directory.appendingPathComponent("ocr-auto-close.png")
        let autoCloseController = EditorWindowController(image: image, originalSaveURL: autoCloseURL)
        autoCloseController.showWindow(nil)
        autoCloseController.presentOCRResult("auto close", autoCloseAfter: 0.05, pasteboard: .withUniqueName())
        guard autoCloseController.ocrResultAlert != nil else { return false }
        RunLoop.current.run(until: Date().addingTimeInterval(0.15))
        guard
            autoCloseController.ocrResultAlert == nil,
            autoCloseController.window?.attachedSheet == nil
        else {
            return false
        }
        autoCloseController.closeForExit()

        let copyPasteboard = NSPasteboard.withUniqueName()
        let copyURL = directory.appendingPathComponent("ocr-copy.png")
        let copyController = EditorWindowController(image: image, originalSaveURL: copyURL)
        copyController.showWindow(nil)
        copyController.presentOCRResult("copied OCR text", autoCloseAfter: 5, pasteboard: copyPasteboard)
        guard let copyButton = copyController.ocrResultAlert?.buttons.first else { return false }
        copyButton.performClick(nil)
        RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        let copiedAndClosed = copyPasteboard.string(forType: .string) == "copied OCR text"
            && copyController.ocrResultAlert == nil
            && copyController.window?.attachedSheet == nil
        copyController.closeForExit()
        return copiedAndClosed
    }

    private static func testUndoRedo(with image: NSImage) -> Bool {
        let canvas = EditorCanvasView(image: image)
        canvas.annotations = [
            Annotation(
                tool: .arrow,
                start: CGPoint(x: 8, y: 8),
                end: CGPoint(x: 54, y: 34)
            )
        ]
        guard canvas.undoLastAnnotation(), canvas.annotations.isEmpty else { return false }
        return canvas.redoLastAnnotationChange() && canvas.annotations.count == 1
    }

    private static func validateToolbarActions(_ controller: EditorWindowController) -> Bool {
        guard
            let toolbar = controller.window?.toolbar,
            let item = controller.window?.toolbar?.items.first(where: { $0.itemIdentifier == .actions }),
            let rootView = item.view,
            let menuItems = item.menuFormRepresentation?.submenu?.items.filter({ !$0.isSeparatorItem })
        else {
            return false
        }

        let roles = ToolbarActionButtonRole.allCases
        let expectedIdentifiers: [NSToolbarItem.Identifier] = [
            .imageSize,
            .toolbarGroupSeparatorOne,
            .tools,
            .toolbarGroupSeparatorTwo,
            .color,
            .toolbarGroupSeparatorThree,
            .flexibleSpace,
            .actions
        ]
        guard
            controller.window?.title == "SnapMark",
            controller.window?.titleVisibility == .visible,
            controller.window?.toolbarStyle == .expanded,
            controller.window?.minSize.width == 760,
            toolbar.items.map(\.itemIdentifier) == expectedIdentifiers,
            item.visibilityPriority == .standard,
            roles.allSatisfy({ descendant(in: rootView, identifier: $0.viewIdentifier) != nil }),
            descendant(in: rootView, identifier: ToolbarActionButtonRole.dragCopy.viewIdentifier) is DragExportButton,
            menuItems.map(\.title) == roles.map(\.localizedTitle)
        else {
            return false
        }


        for (role, menuItem) in zip(roles, menuItems) {
            if role == .dragCopy {
                guard menuItem.view is DragExportButton else { return false }
            } else {
                guard menuItem.target === controller, menuItem.action != nil else { return false }
            }
        }

        guard validateAdaptiveToolbarVisibility(controller, toolbar: toolbar) else { return false }

        return true
    }

    private static func validateAdaptiveToolbarVisibility(
        _ controller: EditorWindowController,
        toolbar: NSToolbar
    ) -> Bool {
        guard let window = controller.window else { return false }
        window.orderFront(nil)
        defer { window.orderOut(nil) }
        window.setContentSize(CGSize(width: 1360, height: 520))
        window.layoutIfNeeded()
        window.displayIfNeeded()
        RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        let fullIdentifiers = toolbar.visibleItems?.map(\.itemIdentifier) ?? []
        guard fullIdentifiers.contains(.actions) else {
            fputs(
                "editor-actions-smoke-full-visible frame=\(window.frame.width) content=\(window.contentView?.bounds.width ?? 0) items=\(fullIdentifiers.map(\.rawValue).joined(separator: ","))\n",
                stderr
            )
            return false
        }

        window.setContentSize(CGSize(width: 760, height: 360))
        window.layoutIfNeeded()
        window.displayIfNeeded()
        RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        let compactIdentifiers = toolbar.visibleItems?.map(\.itemIdentifier) ?? []
        let requiredCompactIdentifiers: [NSToolbarItem.Identifier] = [
            .imageSize,
            .toolbarGroupSeparatorOne,
            .tools,
            .toolbarGroupSeparatorTwo,
            .color
        ]
        guard
            requiredCompactIdentifiers.allSatisfy(compactIdentifiers.contains),
            !compactIdentifiers.contains(.actions)
        else {
            fputs("editor-actions-smoke-compact-visible \(compactIdentifiers.map(\.rawValue).joined(separator: ","))\n", stderr)
            return false
        }
        return true
    }

    private static func descendant(in view: NSView, identifier: NSUserInterfaceItemIdentifier) -> NSView? {
        if view.identifier == identifier { return view }
        for subview in view.subviews {
            if let match = descendant(in: subview, identifier: identifier) {
                return match
            }
        }
        return nil
    }

    private static func makeTestImage(size: CGSize) -> NSImage {
        let image = NSImage(size: size)
        image.lockFocus()
        NSColor(calibratedRed: 0.14, green: 0.48, blue: 0.76, alpha: 1).setFill()
        CGRect(origin: .zero, size: size).fill()
        image.unlockFocus()
        return image
    }

    private static func fail(_ reason: String) -> Int32 {
        fputs("editor-actions-smoke-failed \(reason)\n", stderr)
        return 1
    }
}
