import AppKit

final class DelayedCaptureController {
    private let window: NSPanel
    private let label = NSTextField(labelWithString: "")
    private let cancelButton = NSButton(title: "", target: nil, action: nil)
    private var remainingSeconds: Int
    private var timer: Timer?
    private var didFinish = false

    var onComplete: (() -> Void)?
    var onCancel: (() -> Void)?

    init(seconds: Int) {
        remainingSeconds = max(1, seconds)

        let frame = Self.windowFrame()
        window = NSPanel(
            contentRect: frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = true
        window.level = .floating
        window.isFloatingPanel = true
        window.hidesOnDeactivate = false
        window.becomesKeyOnlyIfNeeded = true
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        window.isReleasedWhenClosed = false

        let contentView = CountdownBackgroundView()
        contentView.addSubview(label)
        contentView.addSubview(cancelButton)
        window.contentView = contentView

        label.font = .monospacedDigitSystemFont(ofSize: 18, weight: .semibold)
        label.textColor = .labelColor
        label.alignment = .center
        label.translatesAutoresizingMaskIntoConstraints = false

        cancelButton.title = L10n.text(.cancel)
        cancelButton.bezelStyle = .rounded
        cancelButton.controlSize = .small
        cancelButton.target = self
        cancelButton.action = #selector(cancel)
        cancelButton.translatesAutoresizingMaskIntoConstraints = false

        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 14),
            label.trailingAnchor.constraint(equalTo: cancelButton.leadingAnchor, constant: -10),
            label.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
            cancelButton.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -12),
            cancelButton.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
            cancelButton.widthAnchor.constraint(equalToConstant: 72)
        ])

        updateLabel()
    }

    func show() {
        window.orderFrontRegardless()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            self?.tick()
        }
        if let timer {
            RunLoop.main.add(timer, forMode: .common)
        }
    }

    func close() {
        timer?.invalidate()
        timer = nil
        onComplete = nil
        onCancel = nil
        cancelButton.target = nil
        cancelButton.action = nil
        window.orderOut(nil)
        window.contentView = nil
        window.close()
    }

    @objc private func cancel() {
        UserActionLogger.shared.log("delayed_capture_cancelled", category: "capture", result: "cancelled")
        guard !didFinish else { return }
        didFinish = true
        let callback = onCancel
        close()
        callback?()
    }

    private func tick() {
        guard !didFinish else { return }
        remainingSeconds -= 1
        if remainingSeconds <= 0 {
            didFinish = true
            let callback = onComplete
            close()
            callback?()
        } else {
            updateLabel()
        }
    }

    private func updateLabel() {
        label.stringValue = L10n.format(.delayedCaptureTitleFormat, remainingSeconds)
    }

    private static func windowFrame() -> CGRect {
        let visibleFrame = NSScreen.main?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1280, height: 800)
        let size = CGSize(width: 260, height: 52)
        return CGRect(
            x: visibleFrame.midX - size.width / 2,
            y: visibleFrame.maxY - size.height - 16,
            width: size.width,
            height: size.height
        )
    }
}

private final class CountdownBackgroundView: NSView {
    override var isFlipped: Bool {
        true
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)

        let rect = bounds.insetBy(dx: 0.75, dy: 0.75)
        let path = NSBezierPath(roundedRect: rect, xRadius: 10, yRadius: 10)
        NSColor.controlBackgroundColor.withAlphaComponent(0.94).setFill()
        path.fill()

        NSColor.controlAccentColor.withAlphaComponent(0.62).setStroke()
        path.lineWidth = 1.5
        path.stroke()
    }
}
