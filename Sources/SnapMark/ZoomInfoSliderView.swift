import AppKit

final class ZoomInfoSliderView: NSView, NSPopoverDelegate {
    let slider: NSSlider
    var onZoomChanged: ((CGFloat) -> Void)?

    private let button = NSButton(title: "", target: nil, action: nil)
    private let detailLabel = NSTextField(labelWithString: "")
    private let popover = NSPopover()

    init(value: CGFloat, minValue: CGFloat, maxValue: CGFloat) {
        slider = NSSlider(
            frame: CGRect(x: 0, y: 0, width: 28, height: 156)
        )
        slider.minValue = Double(minValue)
        slider.maxValue = Double(maxValue)
        slider.doubleValue = Double(value)
        super.init(frame: .zero)
        buildButton()
        buildPopover()
    }

    required init?(coder: NSCoder) {
        nil
    }

    func update(zoomText: String, imageSizeText: String, zoomScale: CGFloat) {
        let percentage = zoomText.split(separator: " ").first.map(String.init) ?? zoomText
        button.title = percentage
        detailLabel.stringValue = "\(percentage) (\(imageSizeText.replacingOccurrences(of: " px", with: "")))"
        slider.doubleValue = Double(zoomScale)
    }

    private func buildButton() {
        button.target = self
        button.action = #selector(togglePopover)
        button.bezelStyle = .texturedRounded
        button.controlSize = .small
        button.font = .monospacedDigitSystemFont(ofSize: 12, weight: .semibold)
        button.image = NSImage(systemSymbolName: "chevron.down", accessibilityDescription: nil)
        button.imagePosition = .imageTrailing
        button.translatesAutoresizingMaskIntoConstraints = false
        addSubview(button)

        NSLayoutConstraint.activate([
            button.leadingAnchor.constraint(equalTo: leadingAnchor),
            button.trailingAnchor.constraint(equalTo: trailingAnchor),
            button.topAnchor.constraint(equalTo: topAnchor),
            button.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])
    }

    private func buildPopover() {
        detailLabel.font = .monospacedDigitSystemFont(ofSize: 12, weight: .medium)
        detailLabel.textColor = .labelColor
        detailLabel.alignment = .center
        detailLabel.lineBreakMode = .byClipping
        detailLabel.translatesAutoresizingMaskIntoConstraints = false

        slider.target = self
        slider.action = #selector(sliderChanged)
        slider.controlSize = .small
        slider.translatesAutoresizingMaskIntoConstraints = false

        let contentView = NSView(frame: CGRect(x: 0, y: 0, width: 190, height: 210))
        contentView.addSubview(detailLabel)
        contentView.addSubview(slider)
        NSLayoutConstraint.activate([
            detailLabel.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 10),
            detailLabel.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -10),
            detailLabel.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 12),

            slider.topAnchor.constraint(equalTo: detailLabel.bottomAnchor, constant: 10),
            slider.centerXAnchor.constraint(equalTo: contentView.centerXAnchor),
            slider.widthAnchor.constraint(equalToConstant: 28),
            slider.heightAnchor.constraint(equalToConstant: 156),
            slider.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -10)
        ])

        let contentController = NSViewController()
        contentController.view = contentView
        popover.behavior = .transient
        popover.contentSize = contentView.frame.size
        popover.contentViewController = contentController
        popover.delegate = self
    }

    @objc private func togglePopover() {
        if popover.isShown {
            popover.performClose(nil)
        } else {
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        }
    }

    @objc private func sliderChanged(_ sender: NSSlider) {
        onZoomChanged?(CGFloat(sender.doubleValue))
    }
}
