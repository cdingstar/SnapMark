import AppKit

extension EditorWindowController {
    func toolbarGroupView(containing contentView: NSView, horizontalPadding: CGFloat = 6) -> NSView {
        let container = NSView()
        container.translatesAutoresizingMaskIntoConstraints = false
        contentView.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(contentView)
        NSLayoutConstraint.activate([
            container.heightAnchor.constraint(equalToConstant: 30),
            contentView.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: horizontalPadding),
            contentView.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -horizontalPadding),
            contentView.centerYAnchor.constraint(equalTo: container.centerYAnchor)
        ])
        return container
    }

    func toolbarIconButton(role: ToolbarActionButtonRole, symbolName: String, action: Selector) -> NSButton {
        let title = role.localizedTitle
        let button = NSButton(title: "", target: self, action: action)
        button.identifier = role.viewIdentifier
        button.image = NSImage(systemSymbolName: symbolName, accessibilityDescription: title)
        button.imagePosition = .imageOnly
        button.bezelStyle = .texturedRounded
        button.controlSize = .small
        button.toolTip = role.localizedToolTip
        button.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            button.widthAnchor.constraint(equalToConstant: 28),
            button.heightAnchor.constraint(equalToConstant: 24)
        ])
        return button
    }

    func toolbarDragExportButton() -> DragExportButton {
        let button = dragExportButton(title: "")
        button.imagePosition = .imageOnly
        button.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            button.widthAnchor.constraint(equalToConstant: 28),
            button.heightAnchor.constraint(equalToConstant: 24)
        ])
        return button
    }

    func refreshActionButtonToolTips(in rootView: NSView?) {
        guard let rootView else { return }
        for role in ToolbarActionButtonRole.allCases {
            rootView.descendant(with: role.viewIdentifier)?.toolTip = role.localizedToolTip
        }
    }

    func makeActionsOverflowMenuItem() -> NSMenuItem {
        let parent = NSMenuItem(title: L10n.text(.toolbarActions), action: nil, keyEquivalent: "")
        let submenu = NSMenu(title: L10n.text(.toolbarActions))

        for role in ToolbarActionButtonRole.allCases {
            if role == .delete || role == .copy || role == .pin {
                submenu.addItem(.separator())
            }
            if role == .dragCopy {
                let item = NSMenuItem(title: role.localizedTitle, action: nil, keyEquivalent: "")
                let button = dragExportButton(title: role.localizedTitle)
                button.frame = CGRect(x: 0, y: 0, width: 190, height: 28)
                button.imagePosition = .imageLeading
                item.view = button
                submenu.addItem(item)
                continue
            }
            let item = NSMenuItem(
                title: role.localizedTitle,
                action: actionSelector(for: role),
                keyEquivalent: ""
            )
            item.target = self
            item.image = NSImage(systemSymbolName: role.symbolName, accessibilityDescription: role.localizedTitle)
            item.toolTip = role.localizedToolTip
            submenu.addItem(item)
        }

        parent.submenu = submenu
        return parent
    }

    private func actionSelector(for role: ToolbarActionButtonRole) -> Selector {
        switch role {
        case .undo:
            return #selector(undo)
        case .redo:
            return #selector(redo)
        case .ocr:
            return #selector(runOCR)
        case .eyedropper:
            return #selector(sampleScreenColor)
        case .delete:
            return #selector(deleteImage)
        case .copy:
            return #selector(copyImage)
        case .save:
            return #selector(saveImage)
        case .dragCopy:
            return #selector(copyImage)
        case .pin:
            return #selector(pinImage)
        case .share:
            return #selector(shareImage(_:))
        }
    }

    func lockToolbarItem(_ item: NSToolbarItem, width: CGFloat) {
        guard let view = item.view else { return }
        view.translatesAutoresizingMaskIntoConstraints = false
        view.widthAnchor.constraint(equalToConstant: width).isActive = true
    }

    private func dragExportButton(title: String) -> DragExportButton {
        let role = ToolbarActionButtonRole.dragCopy
        let button = DragExportButton(title: title, target: nil, action: nil)
        button.identifier = role.viewIdentifier
        button.image = NSImage(systemSymbolName: role.symbolName, accessibilityDescription: role.localizedTitle)
        button.bezelStyle = .texturedRounded
        button.controlSize = .small
        button.toolTip = role.localizedToolTip
        button.imageProvider = { [weak self] in self?.canvasView.renderedImage() }
        return button
    }
}

extension NSToolbarItem.Identifier {
    static let imageSize = NSToolbarItem.Identifier("SnapMark.ImageSize")
    static let tools = NSToolbarItem.Identifier("SnapMark.Tools")
    static let color = NSToolbarItem.Identifier("SnapMark.Color")
    static let actions = NSToolbarItem.Identifier("SnapMark.Actions")
    static let toolbarGroupSeparatorOne = NSToolbarItem.Identifier("SnapMark.ToolbarGroupSeparator.One")
    static let toolbarGroupSeparatorTwo = NSToolbarItem.Identifier("SnapMark.ToolbarGroupSeparator.Two")
    static let toolbarGroupSeparatorThree = NSToolbarItem.Identifier("SnapMark.ToolbarGroupSeparator.Three")
}

enum ToolbarActionButtonRole: String, CaseIterable {
    case undo
    case redo
    case ocr
    case eyedropper
    case delete
    case copy
    case save
    case dragCopy
    case pin
    case share

    var viewIdentifier: NSUserInterfaceItemIdentifier {
        NSUserInterfaceItemIdentifier("SnapMark.ActionButton.\(rawValue)")
    }

    var localizedTitle: String {
        switch self {
        case .undo:
            return L10n.text(.toolbarUndo)
        case .redo:
            return L10n.text(.toolbarRedo)
        case .ocr:
            return L10n.text(.toolbarOCR)
        case .eyedropper:
            return L10n.text(.toolbarEyedropper)
        case .delete:
            return L10n.text(.toolbarDelete)
        case .pin:
            return L10n.text(.toolbarPin)
        case .copy:
            return L10n.text(.toolbarCopy)
        case .save:
            return L10n.text(.toolbarSave)
        case .dragCopy:
            return L10n.text(.toolbarDragCopy)
        case .share:
            return L10n.text(.toolbarShare)
        }
    }

    var localizedToolTip: String {
        switch self {
        case .undo:
            return L10n.text(.toolbarUndoTooltip)
        case .redo:
            return L10n.text(.toolbarRedoTooltip)
        case .ocr:
            return L10n.text(.toolbarOCRTooltip)
        case .eyedropper:
            return L10n.text(.toolbarEyedropperTooltip)
        case .delete:
            return L10n.text(.toolbarDeleteTooltip)
        case .pin:
            return L10n.text(.toolbarPinTooltip)
        case .copy:
            return L10n.text(.toolbarCopyTooltip)
        case .save:
            return L10n.text(.toolbarSaveTooltip)
        case .dragCopy:
            return L10n.text(.toolbarDragCopyTooltip)
        case .share:
            return L10n.text(.toolbarShareTooltip)
        }
    }

    var symbolName: String {
        switch self {
        case .undo:
            return "arrow.uturn.backward"
        case .redo:
            return "arrow.uturn.forward"
        case .ocr:
            return "text.viewfinder"
        case .eyedropper:
            return "eyedropper"
        case .delete:
            return "trash"
        case .pin:
            return "pin.fill"
        case .copy:
            return "doc.on.doc"
        case .save:
            return "square.and.arrow.down"
        case .dragCopy:
            return "hand.draw"
        case .share:
            return "square.and.arrow.up"
        }
    }
}

final class ToolbarGroupSeparatorView: NSView {
    override var isOpaque: Bool {
        false
    }

    override var intrinsicContentSize: NSSize {
        NSSize(width: 14, height: 30)
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        let path = NSBezierPath()
        path.move(to: NSPoint(x: bounds.midX, y: 6))
        path.line(to: NSPoint(x: bounds.midX, y: bounds.maxY - 6))
        separatorColor.setStroke()
        path.lineWidth = 1
        path.stroke()
    }

    private var separatorColor: NSColor {
        isDarkAppearance ? NSColor.white.withAlphaComponent(0.18) : NSColor.black.withAlphaComponent(0.14)
    }

    private var isDarkAppearance: Bool {
        effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
    }
}

private extension NSView {
    func descendant(with identifier: NSUserInterfaceItemIdentifier) -> NSView? {
        if self.identifier == identifier {
            return self
        }

        for subview in subviews {
            if let match = subview.descendant(with: identifier) {
                return match
            }
        }

        return nil
    }
}
