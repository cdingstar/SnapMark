import AppKit
import UniformTypeIdentifiers

extension EditorWindowController {
    @objc func undo() {
        let changed = canvasView.undoLastAnnotation()
        UserActionLogger.shared.log("undo", category: "editor", result: changed ? "completed" : "no_change")
        presentActionTip(L10n.text(changed ? .actionUndoConfirmation : .actionNothingToUndo))
    }

    @objc func redo() {
        let changed = canvasView.redoLastAnnotationChange()
        UserActionLogger.shared.log("redo", category: "editor", result: changed ? "completed" : "no_change")
        presentActionTip(L10n.text(changed ? .actionRedoConfirmation : .actionNothingToRedo))
    }

    @objc func runOCR() {
        guard !isOCRRunning else { return }
        UserActionLogger.shared.log("ocr_started", category: "editor")
        let image = canvasView.renderedImage()
        guard let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            UserActionLogger.shared.log("ocr_failed", category: "editor", result: "failed")
            presentOCRFailure(CocoaError(.fileReadCorruptFile))
            return
        }
        isOCRRunning = true
        presentActionTip(L10n.text(.ocrRecognizing))
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let result = Result { try OCRService.recognizeText(in: cgImage) }
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.isOCRRunning = false
                guard self.window?.isVisible == true else { return }
                switch result {
                case .success(let text):
                    UserActionLogger.shared.log(
                        "ocr_completed",
                        category: "editor",
                        result: "completed",
                        details: ["has_text": String(!text.isEmpty)]
                    )
                    self.presentOCRResult(text)
                case .failure(let error):
                    let nsError = error as NSError
                    UserActionLogger.shared.log(
                        "ocr_failed", category: "editor", result: "failed",
                        details: ["error_domain": nsError.domain, "error_code": String(nsError.code)]
                    )
                    self.presentOCRFailure(error)
                }
            }
        }
    }

    @objc func sampleScreenColor() {
        UserActionLogger.shared.log("color_sampler_opened", category: "editor")
        NSColorSampler().show { [weak self] color in
            guard let self, let color else { return }
            self.canvasView.annotationColor = color
            self.annotationColorControl?.color = color
            self.presentActionTip(L10n.text(.actionColorPickedConfirmation))
            UserActionLogger.shared.log("screen_color_selected", category: "editor", result: "completed")
        }
    }

    @objc func deleteImage() {
        UserActionLogger.shared.log("delete_capture_confirmation_opened", category: "editor")
        guard let window else { return }
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = L10n.text(.deleteCaptureTitle)
        alert.informativeText = L10n.text(.deleteCaptureMessage)
        alert.addButton(withTitle: L10n.text(.moveToTrash))
        alert.addButton(withTitle: L10n.text(.cancel))
        alert.beginSheetModal(for: window) { [weak self] response in
            guard response == .alertFirstButtonReturn else { return }
            UserActionLogger.shared.log("delete_capture_confirmed", category: "editor")
            self?.deleteCurrentCapture(moveToTrash: true)
        }
    }

    @objc func copyImage() {
        let result = canvasView.renderedImageForCopy()
        guard EditorClipboard.write(result.image, captureID: imageTraceCaptureID, source: "editor") else { return }
        UserActionLogger.shared.log(
            "image_copied",
            category: "clipboard",
            result: "completed",
            details: ["scope": result.copiedSelection ? "selection" : "whole_image"]
        )
        presentActionTip(
            result.copiedSelection
                ? L10n.text(.copySelectionConfirmation)
                : L10n.text(.copyWholeImageConfirmation)
        )
    }

    @objc func pinImage() {
        UserActionLogger.shared.log("pin_image", category: "editor")
        guard let onPin, let sourceFrame = window?.frame else {
            NSSound.beep()
            return
        }
        onPin(canvasView.renderedImage(), sourceFrame)
        close()
    }

    @objc func pasteImage() {
        ClipboardImageTrace.shared.observePasteboard(action: "editor_paste_requested", details: ["scope": "local"])
        let result = canvasView.pasteImage()
        UserActionLogger.shared.log(
            "image_pasted",
            category: "clipboard",
            result: String(describing: result)
        )
        switch result {
        case .pasted:
            presentActionTip(L10n.text(.pasteSelectionConfirmation))
        case .skippedFullImage:
            presentActionTip(L10n.text(.pasteFullImageSkipped))
        case .noImage:
            presentActionTip(L10n.text(.pasteNoImage))
        case .imageTooLarge:
            presentActionTip(L10n.text(.pasteImageTooLarge))
        }
    }

    @objc func saveImage() {
        UserActionLogger.shared.log("save_as_opened", category: "file")
        guard let window else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        panel.nameFieldStringValue = currentSaveURL.lastPathComponent
        panel.directoryURL = currentSaveURL.deletingLastPathComponent()

        panel.beginSheetModal(for: window) { [weak self] response in
            guard response == .OK, let url = panel.url, let self else { return }
            do {
                try AutoSaveStore.save(self.canvasView.renderedImage(), to: url)
                UserActionLogger.shared.log("image_saved", category: "file", result: "completed")
                self.presentActionTip(L10n.text(.actionSavedConfirmation))
            } catch {
                UserActionLogger.shared.log("image_save_failed", category: "file", result: "failed")
                self.presentSaveError(error)
            }
        }
    }

    @objc func shareImage(_ sender: Any?) {
        UserActionLogger.shared.log("share_picker_opened", category: "share")
        let image = canvasView.renderedImage()
        let picker = NSSharingServicePicker(items: [image])
        guard let anchorView = sender as? NSView ?? window?.contentView else { return }
        picker.show(relativeTo: anchorView.bounds, of: anchorView, preferredEdge: .minY)
        presentActionTip(L10n.text(.actionShareOpenedConfirmation))
    }

    func deleteCurrentCapture(moveToTrash: Bool) {
        autosaveWorkItem?.cancel()
        autosaveWorkItem = nil

        do {
            try EditorCaptureDeletion.delete(
                urls: [originalSaveURL, editedSaveURL].compactMap { $0 },
                moveToTrash: moveToTrash
            )
            savesEditsOnClose = false
            onDelete?()
            onDelete = nil
            close()
            UserActionLogger.shared.log("capture_deleted", category: "file", result: "completed")
        } catch {
            UserActionLogger.shared.log("capture_delete_failed", category: "file", result: "failed")
            presentDeleteError(error)
        }
    }

    func handleAnnotationsChanged() {
        markUserEdits()
        scheduleAutosave()
    }

    func markUserEdits() {
        guard !hasUserEdits else { return }
        hasUserEdits = true
        editedSaveURL = AutoSaveStore.newCaptureURL()
    }

    func editedAutoSaveURL() -> URL {
        if let editedSaveURL {
            return editedSaveURL
        }

        let url = AutoSaveStore.newCaptureURL()
        editedSaveURL = url
        return url
    }

    func saveEditedImageIfNeeded() {
        guard hasUserEdits else { return }
        try? AutoSaveStore.save(canvasView.renderedImage(), to: editedAutoSaveURL())
    }

    func scheduleAutosave() {
        autosaveWorkItem?.cancel()
        let targetURL = editedAutoSaveURL()

        let workItem = DispatchWorkItem { [weak self] in
            guard let self else { return }
            do {
                try AutoSaveStore.save(self.canvasView.renderedImage(), to: targetURL)
            } catch {
                self.presentSaveError(error)
            }
        }
        autosaveWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.7, execute: workItem)
    }

    func releaseWindowResources() {
        guard !didReleaseWindowResources else { return }
        didReleaseWindowResources = true

        NotificationCenter.default.removeObserver(
            self,
            name: NSView.boundsDidChangeNotification,
            object: scrollView.contentView
        )
        canvasView.onAnnotationsChanged = nil
        canvasView.onResetRequested = nil
        canvasView.onPasteRequested = nil
        onPin = nil
        onDelete = nil
        canvasView.releaseResources()
        scrollView.documentView = nil
        scrollView.contentView.documentView = nil
        window?.toolbar = nil
        window?.contentView = nil
        window?.delegate = nil
        toolControl = nil
        annotationColorControl = nil
        penSizeMenu = nil
        zoomInfoControl = nil
        fitZoomButton = nil
        actionTipDismissWorkItem?.cancel()
        actionTipDismissWorkItem = nil
        actionTipPopover?.close()
        actionTipPopover = nil
        dismissOCRResultAlert()
    }

    func presentActionTip(_ message: String) {
        actionTipDismissWorkItem?.cancel()
        actionTipPopover?.close()

        let label = NSTextField(labelWithString: message)
        label.font = .systemFont(ofSize: 13, weight: .medium)
        label.alignment = .center
        label.lineBreakMode = .byClipping
        label.translatesAutoresizingMaskIntoConstraints = false

        let contentView = NSView(frame: CGRect(x: 0, y: 0, width: 280, height: 44))
        contentView.addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 12),
            label.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -12),
            label.centerYAnchor.constraint(equalTo: contentView.centerYAnchor)
        ])

        let controller = NSViewController()
        controller.view = contentView
        let popover = NSPopover()
        popover.behavior = .transient
        popover.contentSize = contentView.frame.size
        popover.contentViewController = controller

        if let anchorView = window?.contentView {
            let anchorRect = CGRect(x: anchorView.bounds.midX, y: anchorView.bounds.maxY - 1, width: 1, height: 1)
            popover.show(relativeTo: anchorRect, of: anchorView, preferredEdge: .minY)
        }
        actionTipPopover = popover

        let dismissWorkItem = DispatchWorkItem { [weak self, weak popover] in
            popover?.performClose(nil)
            if self?.actionTipPopover === popover {
                self?.actionTipPopover = nil
                self?.actionTipDismissWorkItem = nil
            }
        }
        actionTipDismissWorkItem = dismissWorkItem
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.4, execute: dismissWorkItem)
    }

    func presentOCRFailure(_ error: Error) {
        guard let window else { return }
        dismissOCRResultAlert()
        let alert = NSAlert(error: error)
        alert.messageText = L10n.text(.ocrFailureTitle)
        alert.informativeText = L10n.format(.ocrFailureMessage, error.localizedDescription)
        alert.beginSheetModal(for: window)
    }

    func presentOCRResult(
        _ text: String,
        autoCloseAfter: TimeInterval = 5,
        pasteboard: NSPasteboard = .general,
        translate: @escaping (String, TranslationDirection) async throws -> String = {
            try await TranslationService.translate($0, direction: $1)
        }
    ) {
        guard let window else { return }
        dismissOCRResultAlert()

        let result = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let alert = NSAlert()
        alert.messageText = L10n.text(.ocrResultTitle)
        alert.addButton(withTitle: L10n.text(.toolbarCopy))
        alert.addButton(withTitle: L10n.text(.ok))

        let scrollView = NSScrollView(frame: CGRect(x: 0, y: 0, width: 420, height: 220))
        scrollView.hasVerticalScroller = true
        scrollView.borderType = .bezelBorder

        let textView = NSTextView(frame: scrollView.bounds)
        textView.isEditable = false
        textView.font = .monospacedSystemFont(ofSize: 13, weight: .regular)
        textView.string = result
        scrollView.documentView = textView
        alert.accessoryView = scrollView

        if let direction = try? TranslationService.direction(for: result) {
            let button = alert.addButton(withTitle: L10n.text(
                direction == .chineseToEnglish ? .ocrTranslateToEnglish : .ocrTranslateToChinese
            ))
            button.identifier = NSUserInterfaceItemIdentifier("ocr-translate")
            button.keyEquivalent = "t"
            button.keyEquivalentModifierMask = [.command]
            button.toolTip = L10n.text(.ocrTranslationNotice)
            ocrTranslationController = OCRTranslationController(
                editor: self, alert: alert, textView: textView,
                sourceText: result, direction: direction, translate: translate
            )
        }

        let duration = max(0.01, autoCloseAfter)
        ocrResultAlert = alert
        ocrResultBaseMessage = result.isEmpty ? L10n.text(.ocrEmptyMessage) : L10n.text(.ocrResultMessage)
        if ocrTranslationController != nil {
            ocrResultBaseMessage = "\(ocrResultBaseMessage ?? "")\n\(L10n.text(.ocrTranslationNotice))"
        }
        ocrResultDeadline = Date().addingTimeInterval(duration)
        updateOCRResultCountdown()

        alert.beginSheetModal(for: window) { [weak self, weak alert] response in
            guard let self, let alert, self.ocrResultAlert === alert else { return }
            self.ocrResultCountdownTimer?.invalidate()
            self.ocrResultCountdownTimer = nil
            self.ocrResultDeadline = nil
            self.ocrResultBaseMessage = nil
            self.ocrResultAlert = nil
            self.ocrTranslationController?.cancel()
            self.ocrTranslationController = nil

            if response == .alertFirstButtonReturn {
                let result = textView.string
                pasteboard.clearContents()
                pasteboard.setString(result, forType: .string)
            }
        }

        if let translation = ocrTranslationController, let button = alert.buttons.last {
            button.target = translation
            button.action = #selector(OCRTranslationController.run(_:))
        }

        let timer = Timer(timeInterval: min(1, duration), repeats: true) { [weak self] _ in
            self?.updateOCRResultCountdown()
        }
        ocrResultCountdownTimer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    private func updateOCRResultCountdown() {
        guard
            let alert = ocrResultAlert,
            let deadline = ocrResultDeadline,
            let baseMessage = ocrResultBaseMessage
        else {
            return
        }

        let remainingSeconds = Int(ceil(deadline.timeIntervalSinceNow))
        guard remainingSeconds > 0 else {
            dismissOCRResultAlert()
            return
        }

        alert.informativeText = "\(baseMessage)\n\(L10n.format(.ocrAutoCloseCountdownFormat, remainingSeconds))"
    }

    func dismissOCRResultAlert() {
        ocrTranslationController?.cancel()
        ocrTranslationController = nil
        ocrResultCountdownTimer?.invalidate()
        ocrResultCountdownTimer = nil
        ocrResultDeadline = nil
        ocrResultBaseMessage = nil

        guard let alert = ocrResultAlert else { return }
        if let parent = alert.window.sheetParent {
            parent.endSheet(alert.window, returnCode: .cancel)
        } else if NSApp.modalWindow === alert.window {
            NSApp.abortModal()
            alert.window.close()
        } else {
            alert.window.close()
            ocrResultAlert = nil
        }
    }

    func presentSaveError(_ error: Error) {
        let alert = NSAlert(error: error)
        alert.messageText = L10n.text(.saveFailed)
        if let window {
            alert.beginSheetModal(for: window)
        } else {
            alert.runModal()
        }
    }

    private func presentDeleteError(_ error: Error) {
        let alert = NSAlert(error: error)
        alert.messageText = L10n.text(.deleteFailed)
        if let window {
            alert.beginSheetModal(for: window)
        } else {
            alert.runModal()
        }
    }
}
