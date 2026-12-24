import AppKit

private final class PinnedImagePanel: NSPanel {
    override var canBecomeKey: Bool { true }

    override var canBecomeMain: Bool { true }

    override func performClose(_ sender: Any?) {
        close()
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if event.type == .keyDown,
           modifiers == .command,
           event.charactersIgnoringModifiers?.lowercased() == "w" {
            performClose(nil)
            return true
        }
        return super.performKeyEquivalent(with: event)
    }
}

@MainActor
final class PinnedImageWindowController: NSWindowController, NSWindowDelegate {
    private let image: NSImage
    private let content: PinnedImageContentView
    private let copyMenuItem = NSMenuItem()
    private let closeMenuItem = NSMenuItem()

    var onClose: (() -> Void)?

    init(image: NSImage, frame: CGRect? = nil) {
        self.image = image
        content = PinnedImageContentView(image: image)

        let initialFrame = frame ?? Self.initialFrame(for: image)
        let window = PinnedImagePanel(
            contentRect: initialFrame,
            styleMask: [.borderless, .closable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.contentView = content
        window.level = .floating
        window.isFloatingPanel = true
        window.hidesOnDeactivate = false
        window.becomesKeyOnlyIfNeeded = false
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = true
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        window.contentAspectRatio = initialFrame.size
        window.minSize = Self.minimumWindowSize(for: initialFrame.size)

        super.init(window: window)

        window.delegate = self
        content.onClose = { [weak self] in
            self?.close()
        }
        configureContextMenu()
        applyLanguage()
    }

    required init?(coder: NSCoder) {
        nil
    }

    func show() {
        window?.makeKeyAndOrderFront(nil)
    }

    func applyLanguage() {
        content.closeButton.toolTip = L10n.text(.menuCloseWindow)
        copyMenuItem.title = L10n.text(.toolbarCopy)
        closeMenuItem.title = L10n.text(.menuCloseWindow)
    }

    func windowWillClose(_ notification: Notification) {
        window?.delegate = nil
        content.onClose = nil
        onClose?()
        onClose = nil
    }

    @objc private func copyImage() {
        _ = EditorClipboard.write(image, source: "pin")
        UserActionLogger.shared.log("pinned_image_copied", category: "clipboard", result: "completed")
    }

    @objc private func closePinnedImage() {
        UserActionLogger.shared.log("pinned_image_closed", category: "editor")
        close()
    }

    private func configureContextMenu() {
        let menu = NSMenu()
        copyMenuItem.target = self
        copyMenuItem.action = #selector(copyImage)
        menu.addItem(copyMenuItem)
        menu.addItem(NSMenuItem.separator())
        closeMenuItem.target = self
        closeMenuItem.action = #selector(closePinnedImage)
        menu.addItem(closeMenuItem)
        content.menu = menu
    }

    private static func initialFrame(for image: NSImage) -> CGRect {
        let sourceSize = image.snapMarkPixelSize
        let cursor = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(cursor) } ?? NSScreen.main ?? NSScreen.screens.first
        let visibleFrame = screen?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1280, height: 800)
        let width = max(1, sourceSize.width)
        let height = max(1, sourceSize.height)
        let maximumScale = min(
            1,
            visibleFrame.width * 0.62 / width,
            visibleFrame.height * 0.62 / height
        )
        let minimumScale = min(1, 120 / max(width, height))
        let scale = max(minimumScale, maximumScale)
        let size = CGSize(width: width * scale, height: height * scale)
        let preferredOrigin = CGPoint(x: cursor.x - size.width / 2, y: cursor.y - size.height / 2)
        let origin = CGPoint(
            x: min(max(preferredOrigin.x, visibleFrame.minX), max(visibleFrame.minX, visibleFrame.maxX - size.width)),
            y: min(max(preferredOrigin.y, visibleFrame.minY), max(visibleFrame.minY, visibleFrame.maxY - size.height))
        )
        return CGRect(origin: origin, size: size)
    }

    private static func minimumWindowSize(for aspectSize: CGSize) -> CGSize {
        let width = max(1, aspectSize.width)
        let height = max(1, aspectSize.height)
        let scale = min(1, 100 / max(width, height))
        return CGSize(width: width * scale, height: height * scale)
    }
}

private final class PinnedImageContentView: NSView {
    let closeButton: NSButton
    var onClose: (() -> Void)?

    private let imageView: NSImageView
    private var trackingAreaReference: NSTrackingArea?

    init(image: NSImage) {
        imageView = NSImageView(image: image)
        imageView.imageScaling = .scaleProportionallyUpOrDown
        imageView.imageAlignment = .alignCenter
        imageView.translatesAutoresizingMaskIntoConstraints = false

        closeButton = NSButton()
        closeButton.bezelStyle = .circular
        closeButton.controlSize = .small
        closeButton.image = NSImage(systemSymbolName: "xmark", accessibilityDescription: nil)
        closeButton.imagePosition = .imageOnly
        closeButton.alphaValue = 0
        closeButton.translatesAutoresizingMaskIntoConstraints = false

        super.init(frame: .zero)

        wantsLayer = true
        layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor
        layer?.borderColor = NSColor.separatorColor.cgColor
        layer?.borderWidth = 1
        layer?.cornerRadius = 4
        layer?.masksToBounds = true

        addSubview(imageView)
        addSubview(closeButton)
        closeButton.target = self
        closeButton.action = #selector(closePinnedImage)

        NSLayoutConstraint.activate([
            imageView.leadingAnchor.constraint(equalTo: leadingAnchor),
            imageView.trailingAnchor.constraint(equalTo: trailingAnchor),
            imageView.topAnchor.constraint(equalTo: topAnchor),
            imageView.bottomAnchor.constraint(equalTo: bottomAnchor),
            closeButton.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
            closeButton.topAnchor.constraint(equalTo: topAnchor, constant: 6),
            closeButton.widthAnchor.constraint(equalToConstant: 22),
            closeButton.heightAnchor.constraint(equalToConstant: 22)
        ])
    }

    required init?(coder: NSCoder) {
        nil
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingAreaReference {
            removeTrackingArea(trackingAreaReference)
        }
        let trackingArea = NSTrackingArea(
            rect: bounds,
            options: [.activeAlways, .mouseEnteredAndExited, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(trackingArea)
        trackingAreaReference = trackingArea
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard bounds.contains(point) else { return nil }
        if closeButton.frame.contains(point) {
            return closeButton
        }
        return self
    }

    override func mouseEntered(with event: NSEvent) {
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.12
            closeButton.animator().alphaValue = 0.92
        }
    }

    override func mouseExited(with event: NSEvent) {
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.12
            closeButton.animator().alphaValue = 0
        }
    }

    override func mouseDown(with event: NSEvent) {
        window?.performDrag(with: event)
    }

    @objc private func closePinnedImage() {
        onClose?()
    }
}
