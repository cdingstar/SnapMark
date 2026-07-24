import AppKit
import UniformTypeIdentifiers

extension EditorWindowController {
    @objc func undo() {
        canvasView.undoLastAnnotation()
    }

    @objc func redo() {
        canvasView.redoLastAnnotationChange()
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
        }
    }

    @objc func copyImage() {
        guard let data = canvasView.renderedImage().pngData else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setData(data, forType: .png)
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
            } catch {
                self.presentSaveError(error)
            }
        }
    }

    @objc func shareImage(_ sender: NSButton) {
        guard let url = AutoSaveStore.writeTemporaryImage(canvasView.renderedImage()) else {
            presentSaveError(CocoaError(.fileWriteUnknown))
            return
        }

        let picker = NSSharingServicePicker(items: [url])
        picker.show(relativeTo: sender.bounds, of: sender, preferredEdge: .minY)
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
    }

    private func presentOCRResult(_ text: String) {
        let result = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let alert = NSAlert()
        alert.messageText = L10n.text(.ocrResultTitle)
        alert.informativeText = result.isEmpty ? L10n.text(.ocrEmptyMessage) : L10n.text(.ocrResultMessage)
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

        let response = alert.runModal()
        if response == .alertFirstButtonReturn {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(result, forType: .string)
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
}
