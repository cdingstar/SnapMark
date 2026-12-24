import AppKit
import UniformTypeIdentifiers

final class CaptureHistoryWindowController: NSWindowController, NSWindowDelegate {
    var onOpenImage: ((NSImage) -> Void)?
    var onClose: (() -> Void)?

    private let stackView = NSStackView()
    private var didReleaseResources = false

    init() {
        let window = NSWindow(
            contentRect: CGRect(x: 0, y: 0, width: 620, height: 520),
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = L10n.text(.historyTitle)
        window.minSize = CGSize(width: 520, height: 360)
        super.init(window: window)
        window.delegate = self
        buildContent()
        reload()
    }

    required init?(coder: NSCoder) {
        nil
    }

    func windowWillClose(_ notification: Notification) {
        let callback = onClose
        onClose = nil
        releaseResources()
        callback?()
    }

    private func releaseResources() {
        guard !didReleaseResources else { return }
        didReleaseResources = true
        onOpenImage = nil
        stackView.arrangedSubviews.forEach {
            stackView.removeArrangedSubview($0)
            $0.removeFromSuperview()
        }
        window?.contentView = nil
        window?.delegate = nil
    }

    private func buildContent() {
        guard let window else { return }
        let scrollView = NSScrollView()
        scrollView.hasVerticalScroller = true
        scrollView.drawsBackground = false

        stackView.orientation = .vertical
        stackView.alignment = .leading
        stackView.spacing = 10
        stackView.translatesAutoresizingMaskIntoConstraints = false

        let contentView = NSView()
        contentView.addSubview(stackView)
        NSLayoutConstraint.activate([
            stackView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 16),
            stackView.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -16),
            stackView.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 16),
            stackView.bottomAnchor.constraint(lessThanOrEqualTo: contentView.bottomAnchor, constant: -16),
            contentView.widthAnchor.constraint(equalToConstant: 600)
        ])
        scrollView.documentView = contentView
        window.contentView = scrollView
    }

    private func reload() {
        stackView.subviews.forEach { $0.removeFromSuperview() }
        let items = CaptureHistoryStore.loadItems()
        guard !items.isEmpty else {
            let label = NSTextField(labelWithString: L10n.text(.historyEmpty))
            label.textColor = .secondaryLabelColor
            stackView.addArrangedSubview(label)
            return
        }

        for item in items {
            stackView.addArrangedSubview(row(for: item))
        }
    }

    private func row(for item: CaptureHistoryItem) -> NSView {
        let image = NSImage(contentsOf: item.url) ?? NSImage(size: CGSize(width: 96, height: 64))
        let imageView = NSImageView(image: image)
        imageView.imageScaling = .scaleProportionallyUpOrDown
        imageView.translatesAutoresizingMaskIntoConstraints = false
        imageView.widthAnchor.constraint(equalToConstant: 112).isActive = true
        imageView.heightAnchor.constraint(equalToConstant: 72).isActive = true

        let title = NSTextField(labelWithString: item.url.lastPathComponent)
        title.lineBreakMode = .byTruncatingMiddle
        title.font = .systemFont(ofSize: 13, weight: .semibold)
        title.widthAnchor.constraint(equalToConstant: 220).isActive = true

        let openButton = button(title: L10n.text(.historyOpen), action: #selector(openItem(_:)), item: item)
        let copyButton = button(title: L10n.text(.historyCopy), action: #selector(copyItem(_:)), item: item)
        let saveButton = button(title: L10n.text(.historySaveAs), action: #selector(saveItemAs(_:)), item: item)
        let deleteButton = button(title: L10n.text(.historyDelete), action: #selector(deleteItem(_:)), item: item)

        let buttons = NSStackView(views: [openButton, copyButton, saveButton, deleteButton])
        buttons.orientation = .horizontal
        buttons.spacing = 6

        let textStack = NSStackView(views: [title, buttons])
        textStack.orientation = .vertical
        textStack.alignment = .leading
        textStack.spacing = 8

        let row = NSStackView(views: [imageView, textStack])
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 12
        return row
    }

    private func button(title: String, action: Selector, item: CaptureHistoryItem) -> NSButton {
        let button = NSButton(title: title, target: self, action: action)
        button.bezelStyle = .rounded
        button.controlSize = .small
        button.toolTip = item.id
        return button
    }

    private func item(for sender: NSButton) -> CaptureHistoryItem? {
        guard let id = sender.toolTip else { return nil }
        return CaptureHistoryStore.loadItems().first { $0.id == id }
    }

    @objc private func openItem(_ sender: NSButton) {
        UserActionLogger.shared.log("history_item_opened", category: "history")
        guard let item = item(for: sender), let image = NSImage(contentsOf: item.url) else { return }
        onOpenImage?(image)
    }

    @objc private func copyItem(_ sender: NSButton) {
        guard let item = item(for: sender), let image = NSImage(contentsOf: item.url), EditorClipboard.write(image, source: "history") else { return }
        UserActionLogger.shared.log("history_item_copied", category: "history", result: "completed")
    }

    @objc private func saveItemAs(_ sender: NSButton) {
        UserActionLogger.shared.log("history_save_as_opened", category: "history")
        guard let item = item(for: sender), let window else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        panel.nameFieldStringValue = item.url.lastPathComponent
        panel.beginSheetModal(for: window) { response in
            guard response == .OK, let url = panel.url else { return }
            try? FileManager.default.copyItem(at: item.url, to: url)
            UserActionLogger.shared.log("history_item_saved", category: "history", result: "completed")
        }
    }

    @objc private func deleteItem(_ sender: NSButton) {
        guard let item = item(for: sender) else { return }
        CaptureHistoryStore.delete(item)
        UserActionLogger.shared.log("history_item_deleted", category: "history", result: "completed")
        reload()
    }
}
