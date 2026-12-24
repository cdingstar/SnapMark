import AppKit

@MainActor
final class OCRTranslationController: NSObject {
    private weak var editor: EditorWindowController?
    private weak var alert: NSAlert?
    private weak var textView: NSTextView?
    private let sourceText: String
    private let direction: TranslationDirection
    private let translate: (String, TranslationDirection) async throws -> String
    private var task: Task<Void, Never>?
    private var didTranslate = false

    init(
        editor: EditorWindowController,
        alert: NSAlert,
        textView: NSTextView,
        sourceText: String,
        direction: TranslationDirection,
        translate: @escaping (String, TranslationDirection) async throws -> String
    ) {
        self.editor = editor
        self.alert = alert
        self.textView = textView
        self.sourceText = sourceText
        self.direction = direction
        self.translate = translate
    }

    @objc func run(_ sender: NSButton) {
        guard task == nil, !didTranslate, let editor, let alert else { return }
        editor.ocrResultCountdownTimer?.invalidate()
        editor.ocrResultCountdownTimer = nil
        editor.ocrResultDeadline = nil
        sender.isEnabled = false
        alert.buttons.first?.isEnabled = false
        alert.informativeText = L10n.text(.ocrTranslating)

        task = Task { [weak self] in
            guard let self else { return }
            do {
                let result = try await translate(sourceText, direction)
                guard !Task.isCancelled, editor.ocrTranslationController === self,
                      editor.ocrResultAlert === alert else { return }
                textView?.string = result
                textView?.scrollRangeToVisible(NSRange(location: 0, length: 0))
                didTranslate = true
                alert.informativeText = L10n.text(.ocrTranslationComplete)
            } catch {
                guard !Task.isCancelled, editor.ocrTranslationController === self,
                      editor.ocrResultAlert === alert else { return }
                let key: L10n.Key
                switch error {
                case TranslationError.quotaExceeded:
                    key = .ocrTranslationQuotaExceeded
                case TranslationError.invalidResponse:
                    key = .ocrTranslationInvalidResponse
                default:
                    key = .ocrTranslationUnavailable
                }
                alert.informativeText = "\(L10n.text(.ocrTranslationFailed))\n\(L10n.text(key))"
                sender.isEnabled = true
            }
            alert.buttons.first?.isEnabled = true
            task = nil
            NSAccessibility.post(element: alert.window, notification: .layoutChanged)
        }
    }

    func cancel() {
        task?.cancel()
        task = nil
    }
}
