import AppKit

private struct CaptureClipboardReadRequest: Codable {
    let id: Int
    let capture: Int
    let changeCount: Int
    let width: Int
    let height: Int
    let channel: Int
}

@MainActor
final class CaptureClipboardSmokeTestRunner: NSObject, NSApplicationDelegate {
    private let directory: URL
    private let presenter = AppDelegate()
    private let pasteboard = NSPasteboard.general
    private var savedItems: [NSPasteboardItem] = []
    private var savedArguments: [String: Any] = [:]
    private var ownedChangeCount: Int?
    private var reader: Process?
    private var editor: EditorWindowController?
    private var oldEditor: EditorWindowController?
    private var requestID = 0
    private var result: Int32 = 1
    private var finished = false
    private let captures = [(24, 16, 0), (24, 16, 2), (17, 11, 1), (24, 16, 0)]

    private init(directory: URL) { self.directory = directory }

    static func run() -> Int32 {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("SnapMark-capture-clipboard-\(UUID().uuidString)", isDirectory: true)
        do { try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true) }
        catch { return 1 }
        let runner = CaptureClipboardSmokeTestRunner(directory: directory)
        NSApp.delegate = runner
        NSApp.setActivationPolicy(.accessory)
        NSApp.run()
        try? FileManager.default.removeItem(at: directory)
        return runner.result
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        after(20) { self.finish("timeout") }
        savedArguments = UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)
        var arguments = savedArguments
        arguments["saveDirectory"] = directory.path
        arguments["autoCopyAfterCapture"] = true
        UserDefaults.standard.setVolatileDomain(arguments, forName: UserDefaults.argumentDomain)
        let beforeSnapshot = pasteboard.changeCount
        savedItems = (pasteboard.pasteboardItems ?? []).map { original in
            let copy = NSPasteboardItem()
            for type in original.types {
                if let data = original.data(forType: type) { copy.setData(data, forType: type) }
            }
            return copy
        }
        guard pasteboard.changeCount == beforeSnapshot else { return finish("clipboard-changed-during-save") }
        ownedChangeCount = beforeSnapshot
        presenter.configureMainMenu()
        guard ownsClipboard() else { return finish("clipboard-before-seed") }
        guard EditorClipboard.write(Self.makeImage(width: 24, height: 16, channel: 1)) else {
            return finish("seed-clipboard")
        }
        ownedChangeCount = pasteboard.changeCount
        do {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: CommandLine.arguments[0])
            process.arguments = ["--capture-clipboard-smoke-reader", directory.path]
            reader = process
            try process.run()
            requestRead(capture: -1, width: 24, height: 16, channel: 1) { self.startCapture(0) }
        } catch { finish("reader-launch: \(error)") }
    }

    private func startCapture(_ index: Int) {
        guard ownsClipboard() else { return finish("external-clipboard-change") }
        NSApp.deactivate()
        after(0.25) {
            guard !NSApp.isActive else { return self.finish("capture-\(index)-activation-state expected=inactive") }
            guard self.ownsClipboard() else { return self.finish("clipboard-before-capture-\(index)") }
            let (width, height, channel) = self.captures[index]
            self.editor = self.presenter.openEditor(with: Self.makeImage(width: width, height: height, channel: channel))
            self.ownedChangeCount = self.pasteboard.changeCount
            self.after(0.8) { self.closeAndVerify(index) }
        }
    }

    private func closeAndVerify(_ index: Int) {
        guard ownsClipboard() else {
            return finish("capture-\(index)-clipboard actual=\(pasteboard.changeCount) expected=\(ownedChangeCount ?? -1)")
        }
        guard let editor, let window = editor.window else { return finish("capture-\(index)-editor-missing") }
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(editor.canvasView)
        after(0.1) { self.verifyFocusedAndClose(index) }
    }

    private func verifyFocusedAndClose(_ index: Int) {
        guard ownsClipboard() else {
            return finish("capture-\(index)-clipboard-after-focus actual=\(pasteboard.changeCount) expected=\(ownedChangeCount ?? -1)")
        }
        guard let editor, let window = editor.window else { return finish("capture-\(index)-editor-missing-after-focus") }
        guard window.isKeyWindow, window.firstResponder === editor.canvasView else {
            return finish("capture-\(index)-focus key=\(window.isKeyWindow) responder=\(String(describing: window.firstResponder))")
        }
        let (width, height, channel) = captures[index]
        if index == 2 {
            oldEditor = editor
            self.editor = nil
            requestRead(capture: index, width: width, height: height, channel: channel) { self.startCapture(index + 1) }
            return
        }
        if index == 3 {
            guard let oldEditor, let oldWindow = oldEditor.window else { return finish("old-editor-missing") }
            oldWindow.makeKeyAndOrderFront(nil)
            oldWindow.makeFirstResponder(oldEditor.canvasView)
            after(0.1) {
                guard self.ownsClipboard(), oldWindow.isKeyWindow,
                      oldWindow.firstResponder === oldEditor.canvasView,
                      self.close(oldEditor, escape: false), self.ownsClipboard() else { return self.finish("old-editor-focus-or-close") }
                self.oldEditor = nil
                window.makeKeyAndOrderFront(nil)
                window.makeFirstResponder(editor.canvasView)
                self.after(0.1) {
                    guard self.ownsClipboard(), window.isKeyWindow, window.firstResponder === editor.canvasView else {
                        return self.finish("new-editor-refocus")
                    }
                    self.requestRead(capture: index, width: width, height: height, channel: channel) {
                        self.closeCurrent(index, escape: true)
                    }
                }
            }
            return
        }
        closeCurrent(index, escape: index == 1)
    }

    private func closeCurrent(_ index: Int, escape: Bool) {
        guard let editor, close(editor, escape: escape) else { return finish("capture-\(index)-close") }
        self.editor = nil
        after(0.15) {
            guard self.ownsClipboard(), NSApp.activationPolicy() == .accessory else {
                return self.finish("capture-\(index)-idle-or-clipboard")
            }
            let (width, height, channel) = self.captures[index]
            self.requestRead(capture: index, width: width, height: height, channel: channel) {
                if index == 3 { self.verifyDisabledCopy() }
                else { self.startCapture(index + 1) }
            }
        }
    }

    private func setAutoCopy(_ enabled: Bool) {
        var arguments = UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)
        arguments["autoCopyAfterCapture"] = enabled
        UserDefaults.standard.setVolatileDomain(arguments, forName: UserDefaults.argumentDomain)
    }

    private func verifyDisabledCopy() {
        guard ownsClipboard() else { return finish("clipboard-before-disabled-control") }
        setAutoCopy(false)
        editor = presenter.openEditor(with: Self.makeImage(width: 29, height: 13, channel: 2))
        guard ownsClipboard() else { return finish("disabled-copy-changed-clipboard") }
        after(0.4) {
            guard self.ownsClipboard(), let editor = self.editor, self.close(editor, escape: false) else {
                return self.finish("disabled-copy-close")
            }
            self.editor = nil
            self.after(0.15) {
                let (width, height, channel) = self.captures[3]
                self.requestRead(capture: 3, width: width, height: height, channel: channel) {
                    self.verifyExternalCopy()
                }
            }
        }
    }

    private func verifyExternalCopy() {
        guard ownsClipboard() else { return finish("clipboard-before-external-control") }
        setAutoCopy(true)
        editor = presenter.openEditor(with: Self.makeImage(width: 19, height: 13, channel: 1))
        ownedChangeCount = pasteboard.changeCount
        after(0.4) {
            guard self.ownsClipboard(), let editor = self.editor else { return self.finish("external-control-editor") }
            let text = "SnapMark external-copy regression fixture"
            let item = NSPasteboardItem()
            guard item.setString(text, forType: .string), self.ownsClipboard() else { return self.finish("external-control-item") }
            self.pasteboard.clearContents()
            guard self.pasteboard.writeObjects([item]), self.pasteboard.string(forType: .string) == text else {
                return self.finish("external-control-write")
            }
            self.ownedChangeCount = self.pasteboard.changeCount
            guard self.close(editor, escape: false) else { return self.finish("external-control-close") }
            self.editor = nil
            self.after(0.15) {
                guard self.ownsClipboard(), self.pasteboard.string(forType: .string) == text,
                      self.pasteboard.data(forType: .png) == nil, self.pasteboard.data(forType: .tiff) == nil else {
                    return self.finish("close-overwrote-external-copy")
                }
                self.finish(nil)
            }
        }
    }

    private func close(_ controller: EditorWindowController, escape: Bool) -> Bool {
        guard let window = controller.window,
              let event = NSEvent.keyEvent(with: .keyDown, location: .zero,
                                          modifierFlags: escape ? [] : .command, timestamp: 0,
                                          windowNumber: window.windowNumber, context: nil,
                                          characters: escape ? "\u{1b}" : "w",
                                          charactersIgnoringModifiers: escape ? "\u{1b}" : "w",
                                          isARepeat: false, keyCode: escape ? 53 : 13) else { return false }
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(controller.canvasView)
        if escape { controller.canvasView.keyDown(with: event) }
        else if !window.performKeyEquivalent(with: event) { return false }
        return controller.didReleaseWindowResources && !window.isVisible
    }

    private func requestRead(capture: Int, width: Int, height: Int, channel: Int, then: @escaping @MainActor @Sendable () -> Void) {
        guard ownsClipboard(), let ownedChangeCount else { return finish("clipboard-before-reader") }
        let request = CaptureClipboardReadRequest(id: requestID, capture: capture, changeCount: ownedChangeCount,
                                                  width: width, height: height, channel: channel)
        requestID += 1
        do { try JSONEncoder().encode(request).write(to: file("request"), options: .atomic) }
        catch { return finish("reader-request") }
        waitForRead(request.id, then: then)
    }

    private func waitForRead(_ id: Int, then: @escaping @MainActor @Sendable () -> Void) {
        guard !finished else { return }
        guard let response = try? String(contentsOf: file("response-\(id)")) else {
            guard reader?.isRunning == true else { return finish("reader-exited") }
            after(0.03) { self.waitForRead(id, then: then) }
            return
        }
        guard response == "ok", ownsClipboard() else { return finish("reader-\(id): \(response)") }
        then()
    }

    private func ownsClipboard() -> Bool { ownedChangeCount == pasteboard.changeCount }
    private func file(_ name: String) -> URL { directory.appendingPathComponent(name) }
    private func after(_ seconds: Double, _ block: @escaping @MainActor @Sendable () -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { if !self.finished { block() } }
    }

    private func finish(_ failure: String?) {
        guard !finished else { return }
        finished = true
        editor?.closeForExit()
        oldEditor?.closeForExit()
        if reader?.isRunning == true { reader?.terminate(); reader?.waitUntilExit() }
        if ownsClipboard() {
            pasteboard.clearContents()
            if !savedItems.isEmpty { pasteboard.writeObjects(savedItems) }
        }
        UserDefaults.standard.setVolatileDomain(savedArguments, forName: UserDefaults.argumentDomain)
        if let failure { fputs("capture-clipboard-smoke-failed \(failure)\n", stderr) }
        else { print("capture-clipboard-smoke-ok captures=4 png=tiff=native close=command-w,escape inactive-panel old-editor-close=preserved disabled=preserved external-copy=preserved reader=persistent-process") }
        result = failure == nil ? 0 : 1
        NSApp.stop(nil)
        if let event = NSEvent.otherEvent(with: .applicationDefined, location: .zero, modifierFlags: [],
                                         timestamp: 0, windowNumber: 0, context: nil, subtype: 0, data1: 0, data2: 0) {
            NSApp.postEvent(event, atStart: true)
        }
    }

    static func runReader(directory: URL) -> Int32 {
        let pasteboard = NSPasteboard.general
        var previousImage: NSImage?
        var previousCapture: Int?
        var previousChangeCount: Int?
        var lastID = -1
        let deadline = Date().addingTimeInterval(25)
        while Date() < deadline {
            guard let data = try? Data(contentsOf: directory.appendingPathComponent("request")),
                  let request = try? JSONDecoder().decode(CaptureClipboardReadRequest.self, from: data),
                  request.id != lastID else { Thread.sleep(forTimeInterval: 0.02); continue }
            lastID = request.id
            var failure: String?
            if pasteboard.changeCount != request.changeCount { failure = "change-count" }
            if request.id > 0, previousImage == nil { failure = "previous-image-not-cached" }
            if let previousChangeCount {
                if previousCapture == request.capture, pasteboard.changeCount != previousChangeCount { failure = "close-changed-clipboard" }
                if previousCapture != request.capture, pasteboard.changeCount <= previousChangeCount { failure = "capture-did-not-update-clipboard" }
            }
            for type in [NSPasteboard.PasteboardType.png, .tiff] {
                guard let data = pasteboard.data(forType: type), let bitmap = NSBitmapImageRep(data: data),
                      let cgImage = bitmap.cgImage, matches(cgImage, request: request) else {
                    failure = "stale-\(type.rawValue)"; break
                }
            }
            if let image = NSImage(pasteboard: pasteboard),
               let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil), matches(cgImage, request: request) {
                previousImage = image
            } else { failure = "stale-native-image" }
            previousCapture = request.capture
            previousChangeCount = pasteboard.changeCount
            try? (failure ?? "ok").write(to: directory.appendingPathComponent("response-\(request.id)"), atomically: true, encoding: .utf8)
            if failure != nil { return 1 }
        }
        return 0
    }

    private static func makeImage(width: Int, height: Int, channel: Int) -> NSImage {
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        for offset in stride(from: 0, to: pixels.count, by: 4) { pixels[offset + channel] = 255; pixels[offset + 3] = 255 }
        let image = CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
                            bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue),
                            provider: CGDataProvider(data: Data(pixels) as CFData)!, decode: nil,
                            shouldInterpolate: false, intent: .defaultIntent)!
        return NSImage(cgImage: image, size: CGSize(width: width, height: height))
    }

    private static func matches(_ image: CGImage, request: CaptureClipboardReadRequest) -> Bool {
        guard image.width == request.width, image.height == request.height else { return false }
        var pixels = [UInt8](repeating: 0, count: image.width * image.height * 4)
        let rendered = pixels.withUnsafeMutableBytes { bytes -> Bool in
            guard let context = CGContext(data: bytes.baseAddress, width: image.width, height: image.height,
                                          bitsPerComponent: 8, bytesPerRow: image.width * 4,
                                          space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue)
            else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
            return true
        }
        guard rendered else { return false }
        for offset in stride(from: 0, to: pixels.count, by: 4) {
            for channel in 0..<4 {
                let expected = channel == request.channel || channel == 3 ? 255 : 0
                if abs(Int(pixels[offset + channel]) - expected) > 1 { return false }
            }
        }
        return true
    }
}
