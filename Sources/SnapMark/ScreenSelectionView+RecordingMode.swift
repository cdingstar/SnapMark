import AppKit

extension ScreenSelectionView {
    var allowsRegionSelection: Bool {
        mode != .windowRecording && mode != .scrollingWindowCapture
    }

    var allowsWindowSelection: Bool {
        mode != .regionRecording
    }

    func drawModeHint() {
        guard mode != .capture else { return }

        let text: String
        switch mode {
        case .capture:
            return
        case .regionRecording:
            text = L10n.text(.selectionRegionRecordingHint)
        case .windowRecording:
            text = L10n.text(.selectionWindowRecordingHint)
        case .scrollingWindowCapture:
            text = L10n.text(.selectionScrollingWindowHint)
        }

        let font = NSFont.systemFont(ofSize: 14, weight: .semibold)
        let attributes: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: NSColor.white
        ]
        let size = text.size(withAttributes: attributes)
        drawLabel(
            text,
            attributes: attributes,
            preferredOrigin: CGPoint(
                x: (bounds.width - size.width - 16) / 2,
                y: bounds.height - size.height - 48
            )
        )
    }
}
