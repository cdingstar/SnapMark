import AppKit

final class RecordingOverlayWindowController {
    private let borderView = RecordingBorderView()
    private let hudView = RecordingHUDView()
    private let borderWindow: NSWindow
    private let hudWindow: NSWindow
    private let startedAt = Date()
    private let trackedWindowID: CGWindowID?
    private var timer: Timer?

    var onStop: (() -> Void)?
    var onToggleMicrophone: (() -> Void)?
    var onToggleAllAudio: (() -> Void)?

    init(targetRect: CGRect, trackedWindowID: CGWindowID? = nil) {
        self.trackedWindowID = trackedWindowID

        borderWindow = Self.makeBorderWindow(frame: Self.borderFrame(for: targetRect))
        borderWindow.contentView = borderView
        borderView.targetRect = Self.localTargetRect(for: targetRect, in: borderWindow.frame)

        hudWindow = Self.makeHUDWindow(frame: Self.hudFrame(for: targetRect))
        hudWindow.contentView = hudView
        hudView.onStop = { [weak self] in
            self?.onStop?()
        }
        hudView.audioButton.onToggleMicrophone = { [weak self] in
            self?.onToggleMicrophone?()
        }
        hudView.audioButton.onToggleAllAudio = { [weak self] in
            self?.onToggleAllAudio?()
        }
    }

    func updateAudio(microphone: Bool, system: Bool, microphoneUnavailable: Bool) {
        hudView.audioButton.updateAudio(microphone: microphone, system: system, microphoneUnavailable: microphoneUnavailable)
    }

    func show() {
        updateElapsed()
        borderWindow.orderFrontRegardless()
        hudWindow.orderFrontRegardless()
        timer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            self?.tick()
        }
        if let timer {
            RunLoop.main.add(timer, forMode: .common)
        }
    }

    func close() {
        timer?.invalidate()
        timer = nil
        hudView.audioButton.cancelPendingClick()
        onToggleMicrophone = nil
        onToggleAllAudio = nil
        hudView.onStop = nil
        onStop = nil
        borderWindow.orderOut(nil)
        hudWindow.orderOut(nil)
        borderWindow.contentView = nil
        hudWindow.contentView = nil
        borderWindow.close()
        hudWindow.close()
    }

    private func tick() {
        updateTrackedWindowFrame()
        updateElapsed()
    }

    private func updateTrackedWindowFrame() {
        guard let trackedWindowID else { return }
        guard let target = WindowInspector.visibleWindowTargets().first(where: { $0.windowID == trackedWindowID }) else {
            return
        }

        let frame = Self.borderFrame(for: target.appKitBounds)
        if borderWindow.frame != frame {
            borderWindow.setFrame(frame, display: true)
        }
        borderView.targetRect = Self.localTargetRect(for: target.appKitBounds, in: frame)
        borderView.needsDisplay = true

        let hudFrame = Self.hudFrame(for: target.appKitBounds)
        if hudWindow.frame != hudFrame {
            hudWindow.setFrame(hudFrame, display: true)
        }
    }

    private func updateElapsed() {
        let elapsed = max(0, Int(Date().timeIntervalSince(startedAt).rounded(.down)))
        hudView.elapsedText = Self.elapsedText(seconds: elapsed)
    }

    private static func makeBorderWindow(frame: CGRect) -> NSWindow {
        let window = NSWindow(
            contentRect: frame,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.level = .screenSaver
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        window.isReleasedWhenClosed = false
        window.ignoresMouseEvents = true
        return window
    }

    private static func makeHUDWindow(frame: CGRect) -> NSWindow {
        let window = NSWindow(
            contentRect: frame,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = true
        window.level = .screenSaver
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        window.isReleasedWhenClosed = false
        window.ignoresMouseEvents = false
        return window
    }

    private static func borderFrame(for targetRect: CGRect) -> CGRect {
        let padding: CGFloat = 8
        return targetRect.insetBy(dx: -padding, dy: -padding).integral
    }

    private static func hudFrame(for targetRect: CGRect) -> CGRect {
        let size = hudSize(for: targetRect)
        let visibleFrame = bestScreen(for: targetRect)?.visibleFrame ?? NSScreen.main?.visibleFrame ?? targetRect
        let edgeInset: CGFloat = 0

        let outsideRight = CGRect(
            x: targetRect.maxX,
            y: targetRect.maxY - size.height,
            width: size.width,
            height: size.height
        )
        if visibleFrame.contains(outsideRight) {
            return outsideRight.integral
        }

        let outsideLeft = CGRect(
            x: targetRect.minX - size.width,
            y: targetRect.maxY - size.height,
            width: size.width,
            height: size.height
        )
        if visibleFrame.contains(outsideLeft) {
            return outsideLeft.integral
        }

        let insideTopRight = CGRect(
            x: min(targetRect.maxX - size.width + edgeInset, visibleFrame.maxX - size.width),
            y: min(targetRect.maxY - size.height + edgeInset, visibleFrame.maxY - size.height),
            width: size.width,
            height: size.height
        )
        if visibleFrame.contains(insideTopRight) {
            return insideTopRight.integral
        }

        let fallback = CGRect(
            x: visibleFrame.maxX - size.width,
            y: visibleFrame.maxY - size.height,
            width: size.width,
            height: size.height
        )
        return fallback.integral
    }

    private static func hudSize(for targetRect: CGRect) -> CGSize {
        CGSize(width: 166, height: 42)
    }

    private static func localTargetRect(for targetRect: CGRect, in windowFrame: CGRect) -> CGRect {
        CGRect(
            x: targetRect.minX - windowFrame.minX,
            y: targetRect.minY - windowFrame.minY,
            width: targetRect.width,
            height: targetRect.height
        )
    }

    private static func bestScreen(for rect: CGRect) -> NSScreen? {
        NSScreen.screens.max { lhs, rhs in
            intersectionArea(lhs.frame, rect) < intersectionArea(rhs.frame, rect)
        }
    }

    private static func intersectionArea(_ lhs: CGRect, _ rhs: CGRect) -> CGFloat {
        let intersection = lhs.intersection(rhs)
        guard !intersection.isNull else { return 0 }
        return intersection.width * intersection.height
    }

    private static func elapsedText(seconds: Int) -> String {
        "\(seconds)s"
    }
}

private final class RecordingBorderView: NSView {
    var targetRect: CGRect = .zero

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.backgroundColor = NSColor.clear.cgColor
    }

    required init?(coder: NSCoder) { nil }

    override var isFlipped: Bool { false }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)

        let borderRect = targetRect.insetBy(dx: -2, dy: -2)
        NSColor.white.setStroke()
        let path = NSBezierPath(roundedRect: borderRect, xRadius: 4, yRadius: 4)
        path.lineWidth = 3
        path.stroke()

        NSColor.white.withAlphaComponent(0.28).setStroke()
        let outerPath = NSBezierPath(roundedRect: borderRect.insetBy(dx: -4, dy: -4), xRadius: 7, yRadius: 7)
        outerPath.lineWidth = 2
        outerPath.stroke()
    }
}

private final class RecordingHUDView: NSView {
    var elapsedText = "0s" {
        didSet {
            updateStopButtonTitle()
        }
    }
    var onStop: (() -> Void)?

    let audioButton = RecordingAudioButton(frame: .zero)
    private let stopButton = NSButton(title: L10n.text(.recordingOverlayStop), target: nil, action: nil)

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.withAlphaComponent(0.55).cgColor
        layer?.cornerRadius = 9
        layer?.masksToBounds = true
        setupHUD()
    }

    required init?(coder: NSCoder) { nil }

    private func setupHUD() {
        stopButton.target = self
        stopButton.action = #selector(stopPressed)
        stopButton.isBordered = false
        stopButton.bezelStyle = .regularSquare
        stopButton.controlSize = .regular
        stopButton.font = .monospacedDigitSystemFont(ofSize: 14, weight: .heavy)
        stopButton.contentTintColor = .white
        stopButton.wantsLayer = true
        stopButton.layer?.backgroundColor = NSColor.systemRed.cgColor
        stopButton.layer?.cornerRadius = 8
        stopButton.layer?.masksToBounds = true
        stopButton.translatesAutoresizingMaskIntoConstraints = false
        updateStopButtonTitle()

        audioButton.translatesAutoresizingMaskIntoConstraints = false
        addSubview(audioButton)
        addSubview(stopButton)

        NSLayoutConstraint.activate([
            audioButton.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 4),
            audioButton.widthAnchor.constraint(equalToConstant: 54),
            audioButton.topAnchor.constraint(equalTo: stopButton.topAnchor),
            audioButton.bottomAnchor.constraint(equalTo: stopButton.bottomAnchor),
            stopButton.leadingAnchor.constraint(equalTo: audioButton.trailingAnchor, constant: 4),
            stopButton.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -4),
            stopButton.topAnchor.constraint(equalTo: topAnchor, constant: 4),
            stopButton.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -4)
        ])
    }

    private func updateStopButtonTitle() {
        let font = NSFont.safeMonospacedDigitSystemFont(ofSize: 14, weight: .heavy)
        stopButton.attributedTitle = NSAttributedString(
            string: "\(elapsedText) \(L10n.text(.recordingOverlayStop))",
            attributes: [
                .font: font,
                .foregroundColor: NSColor.white
            ]
        )
    }

    @objc private func stopPressed() {
        audioButton.cancelPendingClick()
        UserActionLogger.shared.log("recording_stop_button_pressed", category: "recording")
        onStop?()
    }
}

private final class RecordingAudioButton: NSButton {
    var onToggleMicrophone: (() -> Void)?
    var onToggleAllAudio: (() -> Void)?
    private var pendingClick: DispatchWorkItem?
    private var isDoubleClick = false

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        identifier = NSUserInterfaceItemIdentifier("recordingAudioButton")
        target = self
        action = #selector(audioPressed)
        title = ""
        imagePosition = .imageOnly
        isBordered = false
        wantsLayer = true
        layer?.backgroundColor = NSColor(white: 0.1, alpha: 0.92).cgColor
        layer?.cornerRadius = 8
        layer?.borderColor = NSColor.white.withAlphaComponent(0.28).cgColor
        layer?.borderWidth = 1
    }

    required init?(coder: NSCoder) { nil }

    func updateAudio(microphone: Bool, system: Bool, microphoneUnavailable: Bool) {
        let micOn = microphone && !microphoneUnavailable
        let mic = NSImage(systemSymbolName: micOn ? "mic.fill" : "mic.slash.fill", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 16, weight: .semibold))
        let speaker = NSImage(systemSymbolName: system ? "speaker.wave.2.fill" : "speaker.slash.fill", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 11, weight: .semibold))
        let icon = NSImage(size: NSSize(width: 46, height: 28), flipped: false) { _ in
            for (symbol, center) in [(mic, NSPoint(x: 12, y: 14)), (speaker, NSPoint(x: 35, y: 12))] {
                guard let symbol else { continue }
                let origin = NSPoint(x: center.x - symbol.size.width / 2, y: center.y - symbol.size.height / 2)
                symbol.draw(at: origin, from: .zero, operation: .sourceOver, fraction: 1)
            }
            return true
        }
        icon.isTemplate = true
        image = icon
        switch (micOn, system) {
        case (true, true): contentTintColor = .systemGreen
        case (false, true): contentTintColor = .systemYellow
        case (true, false): contentTintColor = .systemCyan
        case (false, false): contentTintColor = .lightGray
        }
        if microphoneUnavailable { contentTintColor = .systemOrange }

        let micStatus = microphoneUnavailable ? L10n.text(.recordingMicUnavailable) : L10n.text(micOn ? .recordingMicOn : .recordingMicOff)
        let status = micStatus + " · " + L10n.text(system ? .recordingSystemOn : .recordingSystemOff)
        let help = L10n.text(.recordingAudioControls)
        toolTip = status + "\n" + help
        setAccessibilityLabel(status)
        setAccessibilityHelp(help)
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        // Cancel on the second press, before AppKit starts tracking a possible long hold.
        isDoubleClick = event.clickCount >= 2 && pendingClick != nil
        if isDoubleClick { cancelPendingClick() }
        defer { isDoubleClick = false }
        super.mouseDown(with: event)
    }

    @objc private func audioPressed() {
        if isDoubleClick {
            onToggleAllAudio?()
            return
        }
        cancelPendingClick()
        let click = DispatchWorkItem { [weak self] in
            self?.pendingClick = nil
            self?.onToggleMicrophone?()
        }
        pendingClick = click
        DispatchQueue.main.asyncAfter(deadline: .now() + NSEvent.doubleClickInterval, execute: click)
    }

    func cancelPendingClick() {
        pendingClick?.cancel()
        pendingClick = nil
    }
}
