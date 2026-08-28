import AppKit
import UniformTypeIdentifiers

extension EditorWindowController {
    @objc func undo() {
        presentActionTip(
            L10n.text(canvasView.undoLastAnnotation() ? .actionUndoConfirmation : .actionNothingToUndo)
        )
    }

    @objc func redo() {
        presentActionTip(
            L10n.text(canvasView.redoLastAnnotationChange() ? .actionRedoConfirmation : .actionNothingToRedo)
        )
    }

    @objc func runOCR() {
        let image = canvasView.renderedImage()
        Task {
            do {
                let text = try OCRService.recognizeText(in: image)
                DispatchQueue.main.async { [weak self] in
                    self?.presentOCRResult(text)
                }
            } catch {
                DispatchQueue.main.async { [weak self] in
                    self?.presentOCRResult("")
                }
            }
        }
    }

    @objc func sampleScreenColor() {
        NSColorSampler().show { [weak self] color in
            guard let self, let color else { return }
            self.canvasView.annotationColor = color
            self.annotationColorControl?.color = color
            self.presentActionTip(L10n.text(.actionColorPickedConfirmation))
        }
    }

    @objc func deleteImage() {
        guard let window else { return }
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = L10n.text(.deleteCaptureTitle)
        alert.informativeText = L10n.text(.deleteCaptureMessage)
        alert.addButton(withTitle: L10n.text(.moveToTrash))
        alert.addButton(withTitle: L10n.text(.cancel))
        alert.beginSheetModal(for: window) { [weak self] response in
            guard response == .alertFirstButtonReturn else { return }
            self?.deleteCurrentCapture(moveToTrash: true)
        }
    }

    @objc func copyImage() {
        let result = canvasView.renderedImageForCopy()
        guard EditorClipboard.write(result.image) else { return }
        presentActionTip(
            result.copiedSelection
                ? L10n.text(.copySelectionConfirmation)
                : L10n.text(.copyWholeImageConfirmation)
        )
    }

    @objc func pinImage() {
        guard let onPin, let sourceFrame = window?.frame else {
            NSSound.beep()
            return
        }
        onPin(canvasView.renderedImage(), sourceFrame)
        close()
    }

    @objc func pasteImage() {
        switch canvasView.pasteImage() {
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
        guard let window else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        panel.nameFieldStringValue = currentSaveURL.lastPathComponent
        panel.directoryURL = currentSaveURL.deletingLastPathComponent()

        panel.beginSheetModal(for: window) { [weak self] response in
            guard response == .OK, let url = panel.url, let self else { return }
            do {
                try AutoSaveStore.save(self.canvasView.renderedImage(), to: url)
                self.presentActionTip(L10n.text(.actionSavedConfirmation))
            } catch {
                self.presentSaveError(error)
            }
        }
    }

    @objc func shareImage(_ sender: Any?) {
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
        } catch {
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

    func presentOCRResult(
        _ text: String,
        autoCloseAfter: TimeInterval = 5,
        pasteboard: NSPasteboard = .general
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

        let duration = max(0.01, autoCloseAfter)
        ocrResultAlert = alert
        ocrResultBaseMessage = result.isEmpty ? L10n.text(.ocrEmptyMessage) : L10n.text(.ocrResultMessage)
        ocrResultDeadline = Date().addingTimeInterval(duration)
        updateOCRResultCountdown()

        alert.beginSheetModal(for: window) { [weak self, weak alert] response in
            guard let self, let alert, self.ocrResultAlert === alert else { return }
            self.ocrResultCountdownTimer?.invalidate()
            self.ocrResultCountdownTimer = nil
            self.ocrResultDeadline = nil
            self.ocrResultBaseMessage = nil
            self.ocrResultAlert = nil

            if response == .alertFirstButtonReturn {
                pasteboard.clearContents()
                pasteboard.setString(result, forType: .string)
            }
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
