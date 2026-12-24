import AppKit
import CoreGraphics

enum ScrollingSmokeTestRunner {
    static func run() -> Never {
        DispatchQueue.main.async {
            Task {
                await runTests()
            }
        }
        NSApplication.shared.run()
        exit(2)
    }

    @MainActor
    private static func runTests() async {
        if !CGPreflightScreenCaptureAccess() {
            NSApp.activate(ignoringOtherApps: true)
            log("scrolling-smoke-requesting-screen-access")
            _ = CGRequestScreenCaptureAccess()
            try? await Task.sleep(nanoseconds: 1_500_000_000)

            if !CGPreflightScreenCaptureAccess() {
                log("scrolling-smoke-fail screen-access-missing")
                exit(10)
            }

            log("scrolling-smoke-screen-access-ok")
        }

        do {
            let window = makeScrollWindow()
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            try await Task.sleep(nanoseconds: 700_000_000)

            guard
                let screen = window.screen ?? NSScreen.main,
                let scrollView = window.contentView?.subviews.first as? NSScrollView
            else {
                throw SmokeError.windowUnavailable
            }

            let visibleRectInWindow = scrollView.convert(scrollView.bounds, to: nil)
            let visibleRectOnScreen = window.convertToScreen(visibleRectInWindow).insetBy(dx: 4, dy: 4)
            guard let region = ScreenCaptureRegion(appKitRect: visibleRectOnScreen, screen: screen) else {
                throw SmokeError.regionUnavailable
            }

            let service = ScrollingCaptureService(captureService: ScreenCaptureService())
            guard let stitchedImage = await service.capture(region: region) else {
                throw SmokeError.captureUnavailable
            }

            let pixelSize = stitchedImage.snapMarkPixelSize
            guard pixelSize.width == region.pixelSize.width else {
                throw SmokeError.invalidImageSize("width \(Int(pixelSize.width)) != \(Int(region.pixelSize.width))")
            }
            guard pixelSize.height > region.pixelSize.height * 1.5 else {
                throw SmokeError.invalidImageSize("height \(Int(pixelSize.height)) <= visible \(Int(region.pixelSize.height))")
            }

            let outputURL = AutoSaveStore.newCaptureURL()
            try AutoSaveStore.save(stitchedImage, to: outputURL)
            log("scrolling-smoke-ok \(outputURL.path) \(Int(pixelSize.width))x\(Int(pixelSize.height)) visible=\(Int(region.pixelSize.width))x\(Int(region.pixelSize.height))")
            window.close()
            exit(0)
        } catch {
            log("scrolling-smoke-fail \(error.localizedDescription)")
            exit(1)
        }
    }

    @MainActor
    private static func makeScrollWindow() -> NSWindow {
        let screenFrame = NSScreen.main?.visibleFrame ?? CGRect(x: 80, y: 80, width: 1200, height: 800)
        let windowRect = CGRect(
            x: screenFrame.minX + 120,
            y: screenFrame.maxY - 500,
            width: 420,
            height: 360
        )
        let window = ScrollingSmokeWindow(
            contentRect: windowRect,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.title = "SnapMark Scrolling Smoke Test"
        window.level = .floating
        window.isReleasedWhenClosed = false
        window.backgroundColor = .white

        let scrollView = NSScrollView(frame: CGRect(origin: .zero, size: windowRect.size))
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = false
        scrollView.drawsBackground = true
        scrollView.backgroundColor = .white
        scrollView.autoresizingMask = [.width, .height]

        let documentView = ScrollingSmokeDocumentView(frame: CGRect(x: 0, y: 0, width: windowRect.width, height: 2_200))
        scrollView.documentView = documentView
        scrollView.contentView.scroll(to: .zero)
        scrollView.reflectScrolledClipView(scrollView.contentView)

        let contentView = NSView(frame: CGRect(origin: .zero, size: windowRect.size))
        contentView.addSubview(scrollView)
        window.contentView = contentView
        return window
    }

    private static func log(_ message: String) {
        print(message)
        let line = "\(Date()) \(message)\n"
        let url = URL(fileURLWithPath: "/tmp/SnapMark-scrolling-smoke.log")
        if let data = line.data(using: .utf8) {
            if FileManager.default.fileExists(atPath: url.path),
               let handle = try? FileHandle(forWritingTo: url) {
                _ = try? handle.seekToEnd()
                try? handle.write(contentsOf: data)
                try? handle.close()
            } else {
                try? data.write(to: url, options: .atomic)
            }
        }
    }
}

private final class ScrollingSmokeWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

private final class ScrollingSmokeDocumentView: NSView {
    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.white.setFill()
        bounds.fill()

        let colors: [NSColor] = [
            .systemBlue,
            .systemGreen,
            .systemOrange,
            .systemPurple,
            .systemPink,
            .systemTeal,
            .systemRed
        ]
        let bandHeight: CGFloat = 140
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.safeMonospacedSystemFont(ofSize: 24, weight: .bold),
            .foregroundColor: NSColor.white,
            .paragraphStyle: paragraph
        ]

        for index in 0..<16 {
            let rect = CGRect(x: 0, y: CGFloat(index) * bandHeight, width: bounds.width, height: bandHeight)
            colors[index % colors.count].setFill()
            rect.fill()
            let label = "SnapMark Long Capture Row \(index + 1)"
            label.draw(
                in: rect.insetBy(dx: 12, dy: 50),
                withAttributes: attributes
            )
        }
    }
}

private enum SmokeError: LocalizedError {
    case windowUnavailable
    case regionUnavailable
    case captureUnavailable
    case invalidImageSize(String)

    var errorDescription: String? {
        switch self {
        case .windowUnavailable:
            return "Smoke test window is unavailable."
        case .regionUnavailable:
            return "Smoke test capture region is unavailable."
        case .captureUnavailable:
            return "Scrolling capture returned no image."
        case .invalidImageSize(let detail):
            return "Scrolling capture produced an invalid image size: \(detail)."
        }
    }
}
