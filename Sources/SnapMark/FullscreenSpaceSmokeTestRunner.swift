import AppKit
import CoreGraphics

@MainActor
final class FullscreenSpaceSmokeTestRunner: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private let directory: URL
    private let isHost: Bool
    private let fullScreen: Bool
    private let withExistingWindow: Bool
    private let presenter = AppDelegate()
    private var hostProcess: Process?
    private var hostWindow: NSWindow?
    private var hostMonitor: Timer?
    private var hostWindowNumber: Int?
    private var oldWindow: NSWindowController?
    private var newEditor: EditorWindowController?
    private var selection: ScreenSelectionController?
    private var didCloseEditor = false
    private var result: Int32 = 1

    private init(directory: URL, isHost: Bool, fullScreen: Bool, withExistingWindow: Bool) {
        self.directory = directory
        self.isHost = isHost
        self.fullScreen = fullScreen
        self.withExistingWindow = withExistingWindow
    }

    static func run(hostDirectory: URL? = nil, fullScreen: Bool = true, withExistingWindow: Bool = true) -> Int32 {
        let directory = hostDirectory ?? FileManager.default.temporaryDirectory
            .appendingPathComponent("SnapMark-fullscreen-smoke-\(UUID().uuidString)", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        } catch {
            return 1
        }
        let runner = FullscreenSpaceSmokeTestRunner(directory: directory, isHost: hostDirectory != nil,
                                                    fullScreen: fullScreen, withExistingWindow: withExistingWindow)
        NSApp.setActivationPolicy(hostDirectory != nil || withExistingWindow ? .regular : .accessory)
        NSApp.delegate = runner
        NSApp.run()
        if hostDirectory == nil { try? FileManager.default.removeItem(at: directory) }
        return runner.result
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        after(25) { self.finish("timeout") }
        if isHost {
            let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
            let frame = screen?.visibleFrame.insetBy(dx: 24, dy: 24) ?? CGRect(x: 100, y: 100, width: 800, height: 600)
            let window = NSWindow(contentRect: frame,
                                  styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
            hostWindow = window
            window.title = "SnapMark full-screen regression fixture"
            window.collectionBehavior = [.fullScreenPrimary]
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            after(0.3) {
                if self.fullScreen { window.toggleFullScreen(nil) }
                else { self.markHostReady() }
            }
            return
        }

        presenter.configureMainMenu()
        if withExistingWindow {
            let window = NSWindow(contentRect: CGRect(x: 100, y: 100, width: 620, height: 420),
                                  styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
            window.title = "SnapMark existing desktop window fixture"
            window.isReleasedWhenClosed = false
            oldWindow = NSWindowController(window: window)
            presenter.presentApplicationWindow(oldWindow!)
        }
        // Finish launch activation before another app takes over the screen.
        after(1) { self.launchHost() }
    }

    private func launchHost() {
        do {
            let app = directory.appendingPathComponent("Host.app")
            let executable = app.appendingPathComponent("Contents/MacOS/Host")
            try FileManager.default.createDirectory(at: executable.deletingLastPathComponent(), withIntermediateDirectories: true)
            try FileManager.default.copyItem(at: URL(fileURLWithPath: CommandLine.arguments[0]), to: executable)
            let plist: [String: Any] = ["CFBundleExecutable": "Host", "CFBundleIdentifier": "com.snapmark.fullscreen-smoke.\(UUID().uuidString)", "CFBundlePackageType": "APPL"]
            let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
            try data.write(to: app.appendingPathComponent("Contents/Info.plist"))
            // The fixture's new Info.plist needs its own signature when testing a release binary.
            let signer = Process()
            signer.executableURL = URL(fileURLWithPath: "/usr/bin/codesign")
            signer.arguments = ["--force", "--sign", "-", app.path]
            try signer.run()
            signer.waitUntilExit()
            guard signer.terminationStatus == 0 else { return finish("host-signature") }
            let process = Process()
            process.executableURL = executable
            process.arguments = [fullScreen ? "--fullscreen-space-smoke-host" : "--desktop-capture-smoke-host", directory.path]
            hostProcess = process
            try process.run()
            waitForHost()
        } catch {
            finish("host-launch: \(error)")
        }
    }

    func windowDidEnterFullScreen(_ notification: Notification) {
        guard let hostWindow, hostWindow.styleMask.contains(.fullScreen) else { return }
        markHostReady()
    }

    private func markHostReady() {
        guard let hostWindow else { return }
        try? String(hostWindow.windowNumber).write(to: file("ready"), atomically: true, encoding: .utf8)
        hostMonitor = Timer.scheduledTimer(withTimeInterval: 0.03, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, FileManager.default.fileExists(atPath: self.file("monitor").path) else { return }
                if self.hostWindow?.isOnActiveSpace != true {
                    try? Data().write(to: self.file("switched"))
                }
            }
        }
    }

    private func waitForHost() {
        guard let text = try? String(contentsOf: file("ready")), let number = Int(text) else {
            after(0.1) { self.waitForHost() }
            return
        }
        hostWindowNumber = number
        after(0.6) {
            self.report("host-ready")
            guard self.hostStayedVisible(),
                  NSWorkspace.shared.frontmostApplication?.processIdentifier == self.hostProcess?.processIdentifier
            else { return self.finish("host-not-ready") }
            try? Data().write(to: self.file("monitor"))
            self.selectRegion()
        }
    }

    private func selectRegion() {
        let controller = ScreenSelectionController()
        selection = controller
        controller.start { [weak self] result in
            guard let self, case .region = result else { return }
            self.after(0.16) {
                let editor = self.makeEditor("new.png", screen: controller.selectedScreen)
                self.newEditor = editor
                editor.onClose = { [weak runner = self] in runner?.didCloseEditor = true }
                self.presenter.presentApplicationWindow(editor)
                self.report("editor-presented")
                self.after(0.15) {
                    guard self.editorIsInFrontAndFocused() else { return self.finish("editor-not-front-or-focused") }
                }
                self.after(1.2) { self.verifyEditorAndClose() }
            }
        }
        report("selection-started")
        after(0.35) {
            self.report("selection-settled")
            guard self.hostStayedVisible() else { return self.finish("selection-switched-space") }
            guard let view = NSApp.windows.compactMap({ $0.contentView as? ScreenSelectionView })
                .first(where: { $0.window?.screen === controller.selectedScreen }) else {
                return self.finish("selection-view-missing")
            }
            view.onRegionComplete?(CGRect(x: 20, y: 20, width: 100, height: 80))
        }
    }

    private func verifyEditorAndClose() {
        report("editor-settled")
        guard hostStayedVisible(), let window = newEditor?.window,
              editorIsInFrontAndFocused() else { return finish("editor-not-front-or-focused") }
        if fullScreen, let oldWindow = oldWindow?.window, isOnscreen(oldWindow.windowNumber) {
            return finish("old-window-joined-fullscreen")
        }
        guard let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command,
                                          timestamp: 0, windowNumber: window.windowNumber, context: nil,
                                          characters: "w", charactersIgnoringModifiers: "w", isARepeat: false, keyCode: 13),
              window.performKeyEquivalent(with: event), didCloseEditor,
              newEditor?.didReleaseWindowResources == true else { return finish("command-w-close") }
        after(0.6) {
            guard self.hostStayedVisible() else { return self.finish("close-switched-space") }
            let controller = ScreenSelectionController()
            self.selection = controller
            controller.start { result in
                guard result == nil else { return self.finish("cancel-result") }
                self.after(0.6) {
                    self.finish(self.hostStayedVisible() ? nil : "cancel-switched-space")
                }
            }
            self.after(0.35) { controller.cancel() }
        }
    }

    private func makeEditor(_ name: String, screen: NSScreen? = nil) -> EditorWindowController {
        let image = NSImage(size: CGSize(width: 128, height: 84))
        image.lockFocus()
        NSColor.systemIndigo.setFill()
        CGRect(x: 0, y: 0, width: 128, height: 84).fill()
        image.unlockFocus()
        return EditorWindowController(image: image, originalSaveURL: file(name), screen: screen)
    }

    private func hostStayedVisible() -> Bool {
        guard let hostWindowNumber else { return false }
        return !FileManager.default.fileExists(atPath: file("switched").path)
            && isOnscreen(hostWindowNumber)
            && (!fullScreen || NSWorkspace.shared.frontmostApplication?.processIdentifier == hostProcess?.processIdentifier)
    }

    private func editorIsInFrontAndFocused() -> Bool {
        guard let editor = newEditor, let window = editor.window, let hostWindowNumber else { return false }
        let list = CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as? [[String: Any]] ?? []
        let order = list.compactMap { ($0[kCGWindowNumber as String] as? NSNumber)?.intValue }
        guard let editorIndex = order.firstIndex(of: window.windowNumber),
              let hostIndex = order.firstIndex(of: hostWindowNumber), editorIndex < hostIndex else { return false }
        return window.isKeyWindow && NSApp.keyWindow === window && window.firstResponder === editor.canvasView
    }

    private func isOnscreen(_ number: Int) -> Bool {
        let windows = CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as? [[String: Any]] ?? []
        return windows.contains { ($0[kCGWindowNumber as String] as? NSNumber)?.intValue == number }
    }

    private func report(_ stage: String) {
        let numbers = CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as? [[String: Any]] ?? []
        let onscreen = numbers.compactMap { ($0[kCGWindowNumber as String] as? NSNumber)?.intValue }
        fputs("fullscreen-space-smoke-stage \(stage) active=\(NSApp.isActive) key=\(NSApp.keyWindow?.windowNumber ?? -1) host=\(hostWindowNumber ?? -1) hostOnscreen=\(hostWindowNumber.map(onscreen.contains) ?? false) switched=\(FileManager.default.fileExists(atPath: file("switched").path)) selectionViews=\(NSApp.windows.filter { $0.contentView is ScreenSelectionView }.count) screenAccess=\(CGPreflightScreenCaptureAccess()) frontmost=\(NSWorkspace.shared.frontmostApplication?.processIdentifier ?? -1) hostPID=\(hostProcess?.processIdentifier ?? -1) oldOnscreen=\(oldWindow?.window.map { onscreen.contains($0.windowNumber) } ?? false) newOnscreen=\(newEditor?.window.map { onscreen.contains($0.windowNumber) } ?? false)\n", stderr)
    }

    private func file(_ name: String) -> URL { directory.appendingPathComponent(name) }

    private func after(_ seconds: Double, _ block: @escaping @MainActor @Sendable () -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: block)
    }

    private func finish(_ failure: String?) {
        hostMonitor?.invalidate()
        selection?.cancel()
        selection = nil
        oldWindow?.close()
        newEditor?.closeForExit()
        if hostProcess?.isRunning == true {
            hostProcess?.terminate()
            hostProcess?.waitUntilExit()
        }
        if let failure { fputs("fullscreen-space-smoke-failed \(failure)\n", stderr) }
        else {
            print("\(fullScreen ? "fullscreen-space" : "desktop-capture")-smoke-ok host-stayed=selection,editor,close,cancel editor=front-and-focused existing-window=\(withExistingWindow) command-w=closed")
        }
        result = failure == nil ? 0 : 1
        NSApp.stop(nil)
        if let event = NSEvent.otherEvent(with: .applicationDefined, location: .zero, modifierFlags: [],
                                         timestamp: 0, windowNumber: 0, context: nil, subtype: 0, data1: 0, data2: 0) {
            NSApp.postEvent(event, atStart: true)
        }
    }
}
