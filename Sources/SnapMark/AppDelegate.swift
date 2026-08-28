import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuItemValidation {
    private static let authorContactEmail = "cdingstar@gmail.com"
    private static let donationURLString = "https://github.com/sponsors/cding"

    private let captureService = ScreenCaptureService()
    private lazy var scrollingCaptureService = ScrollingCaptureService(captureService: captureService)
    private let recordingService = ScreenRecordingService()
    private let hotKeyManager = HotKeyManager()
    private var statusItem: NSStatusItem?
    private var regionMenuItem: NSMenuItem?
    private var fullScreenMenuItem: NSMenuItem?
    private var delayedCaptureMenuItem: NSMenuItem?
    private var scrollingCaptureMenuItem: NSMenuItem?
    private var recordFullScreenMenuItem: NSMenuItem?
    private var recordRegionMenuItem: NSMenuItem?
    private var recordWindowMenuItem: NSMenuItem?
    private var stopRecordingMenuItem: NSMenuItem?
    private var openFolderMenuItem: NSMenuItem?
    private var historyMenuItem: NSMenuItem?
    private var topControlVisibilityMenuItem: NSMenuItem?
    private var settingsMenuItem: NSMenuItem?
    private var aboutMenuItem: NSMenuItem?
    private var quitMenuItem: NSMenuItem?
    private var statusMenu: NSMenu?
    private var appMainMenuItem: NSMenuItem?
    private var fileMainMenuItem: NSMenuItem?
    private var editMainMenuItem: NSMenuItem?
    private var aboutMainMenuItem: NSMenuItem?
    private var settingsMainMenuItem: NSMenuItem?
    private var closeWindowMainMenuItem: NSMenuItem?
    private var copyMainMenuItem: NSMenuItem?
    private var pasteMainMenuItem: NSMenuItem?
    private var quitMainMenuItem: NSMenuItem?
    private var topControlWindow: NSWindow?
    private var topControlButton: DraggableTopControlButton?
    private var registeredRegionShortcut: KeyboardShortcut?
    private var recordingPreviousRegionShortcut: KeyboardShortcut?
    private var isRecordingRegionShortcut = false
    private var unresponsiveRegionShortcuts: Set<KeyboardShortcut> = []
    private var lastRegionHotKeyFireDate = Date.distantPast
    private var isRecoveringRegionHotKey = false
    private var globalHotKeyHealthMonitor: Any?
    private var localHotKeyHealthMonitor: Any?
    private var globalResetMonitor: Any?
    private var localResetMonitor: Any?
    private var statusTipPopover: NSPopover?
    private var statusTipDismissWorkItem: DispatchWorkItem?
    private var settingsWindowController: SettingsWindowController?
    private var selectionController: ScreenSelectionController?
    private var delayedCaptureController: DelayedCaptureController?
    private var scrollingCaptureTask: Task<Void, Never>?
    private var recordingOverlayController: RecordingOverlayWindowController?
    private var historyWindowController: CaptureHistoryWindowController?
    private var isStoppingRecording = false
    private var isTerminationPending = false
    private var editorWindows: [EditorWindowController] = []
    private var pinnedImageWindows: [PinnedImageWindowController] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        recordingService.onUnexpectedStop = { [weak self] error in
            self?.handleUnexpectedRecordingStop(error)
        }
        configureMainMenu()
        configureStatusItem()
        configureTopControlWindow()
        configureHotKeys()
        configureHotKeyHealthMonitor()
        configureResetMonitor()
    }

    private func configureMainMenu() {
        let mainMenu = NSMenu()

        let appItem = NSMenuItem()
        let appMenu = NSMenu(title: "SnapMark")
        let aboutItem = NSMenuItem(
            title: L10n.format(.menuAboutFormat, AppVersion.aboutVersionText),
            action: #selector(showAbout),
            keyEquivalent: ""
        )
        aboutItem.target = self
        appMenu.addItem(aboutItem)
        appMenu.addItem(NSMenuItem.separator())

        let settingsItem = NSMenuItem(
            title: L10n.text(.menuSettings),
            action: #selector(openSettings),
            keyEquivalent: ","
        )
        settingsItem.target = self
        appMenu.addItem(settingsItem)
        appMenu.addItem(NSMenuItem.separator())

        let quitItem = NSMenuItem(
            title: L10n.text(.menuQuit),
            action: #selector(quit),
            keyEquivalent: "q"
        )
        quitItem.target = self
        appMenu.addItem(quitItem)
        appItem.submenu = appMenu
        mainMenu.addItem(appItem)

        let fileItem = NSMenuItem()
        let fileMenu = NSMenu(title: L10n.text(.menuFile))
        let closeWindowItem = NSMenuItem(
            title: L10n.text(.menuCloseWindow),
            action: #selector(NSWindow.performClose(_:)),
            keyEquivalent: "w"
        )
        fileMenu.addItem(closeWindowItem)
        fileItem.submenu = fileMenu
        mainMenu.addItem(fileItem)

        let editItem = NSMenuItem()
        let editMenu = NSMenu(title: L10n.text(.menuEdit))
        let copyItem = NSMenuItem(
            title: L10n.text(.toolbarCopy),
            action: #selector(copyFromMainMenu),
            keyEquivalent: "c"
        )
        copyItem.target = self
        editMenu.addItem(copyItem)
        let pasteItem = NSMenuItem(
            title: L10n.text(.toolbarPaste),
            action: #selector(pasteFromMainMenu),
            keyEquivalent: "v"
        )
        pasteItem.target = self
        editMenu.addItem(pasteItem)
        editItem.submenu = editMenu
        mainMenu.addItem(editItem)

        appMainMenuItem = appItem
        fileMainMenuItem = fileItem
        editMainMenuItem = editItem
        aboutMainMenuItem = aboutItem
        settingsMainMenuItem = settingsItem
        closeWindowMainMenuItem = closeWindowItem
        copyMainMenuItem = copyItem
        pasteMainMenuItem = pasteItem
        quitMainMenuItem = quitItem
        NSApp.mainMenu = mainMenu
    }

    @objc private func copyFromMainMenu() {
        guard
            let keyWindow = NSApp.keyWindow,
            let controller = editorWindows.first(where: { $0.window === keyWindow })
        else {
            NSSound.beep()
            return
        }
        controller.copyImage()
    }

    @objc private func pasteFromMainMenu() {
        guard
            let keyWindow = NSApp.keyWindow,
            let controller = editorWindows.first(where: { $0.window === keyWindow })
        else {
            NSSound.beep()
            return
        }
        controller.pasteImage()
    }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        guard menuItem === copyMainMenuItem || menuItem === pasteMainMenuItem else { return true }
        guard let keyWindow = NSApp.keyWindow else { return false }
        return editorWindows.contains { $0.window === keyWindow }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard recordingService.isRecording else { return .terminateNow }
        guard !isTerminationPending else { return .terminateLater }

        isTerminationPending = true
        closeRecordingUI()
        Task { [weak self, weak sender] in
            guard let self, let sender else { return }
            _ = try? await self.recordingService.stopRecording()
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }

    func applicationWillTerminate(_ notification: Notification) {
        recordingService.onUnexpectedStop = nil
        closeAllTransientContexts()
        NotificationCenter.default.removeObserver(self)

        if let globalHotKeyHealthMonitor {
            NSEvent.removeMonitor(globalHotKeyHealthMonitor)
        }
        if let localHotKeyHealthMonitor {
            NSEvent.removeMonitor(localHotKeyHealthMonitor)
        }
        if let globalResetMonitor {
            NSEvent.removeMonitor(globalResetMonitor)
        }
        if let localResetMonitor {
            NSEvent.removeMonitor(localResetMonitor)
        }
    }

    private func configureStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        let statusImage = NSImage(named: "StatusIcon") ?? NSImage(systemSymbolName: "camera.viewfinder", accessibilityDescription: "SnapMark")
        statusImage?.size = NSSize(width: 20, height: 20)
        statusImage?.isTemplate = false
        item.button?.image = statusImage
        item.button?.imageScaling = .scaleProportionallyDown
        item.button?.imagePosition = .imageOnly
        item.button?.title = ""

        let menu = NSMenu()
        let regionItem = menuItem(
            title: L10n.text(.menuRegionCapture),
            action: #selector(captureRegion),
            keyEquivalent: "",
            symbolName: "rectangle.dashed"
        )
        regionMenuItem = regionItem
        menu.addItem(regionItem)

        let fullScreenItem = menuItem(
            title: L10n.text(.menuFullScreenCapture),
            action: #selector(captureFullScreen),
            keyEquivalent: "",
            symbolName: "display"
        )
        fullScreenMenuItem = fullScreenItem
        menu.addItem(fullScreenItem)
        let delayedItem = makeDelayedCaptureMenuItem()
        delayedCaptureMenuItem = delayedItem
        menu.addItem(delayedItem)
        let scrollingCaptureItem = menuItem(
            title: L10n.text(.menuScrollingCapture),
            action: #selector(captureScrollingPage),
            keyEquivalent: "",
            symbolName: "doc.richtext"
        )
        scrollingCaptureMenuItem = scrollingCaptureItem
        menu.addItem(scrollingCaptureItem)
        menu.addItem(NSMenuItem.separator())
        let recordFullScreenItem = menuItem(
            title: L10n.text(.menuRecordFullScreen),
            action: #selector(recordFullScreen),
            keyEquivalent: "",
            symbolName: "record.circle.fill"
        )
        recordFullScreenMenuItem = recordFullScreenItem
        menu.addItem(recordFullScreenItem)
        let recordRegionItem = menuItem(
            title: L10n.text(.menuRecordRegion),
            action: #selector(recordRegion),
            keyEquivalent: "",
            symbolName: "record.circle"
        )
        recordRegionMenuItem = recordRegionItem
        menu.addItem(recordRegionItem)
        let recordWindowItem = menuItem(
            title: L10n.text(.menuRecordWindow),
            action: #selector(recordWindow),
            keyEquivalent: "",
            symbolName: "macwindow"
        )
        recordWindowMenuItem = recordWindowItem
        menu.addItem(recordWindowItem)
        let stopRecordingItem = menuItem(
            title: L10n.text(.menuStopRecording),
            action: #selector(stopRecording),
            keyEquivalent: "",
            symbolName: "stop.circle"
        )
        stopRecordingMenuItem = stopRecordingItem
        menu.addItem(stopRecordingItem)
        menu.addItem(NSMenuItem.separator())
        let openFolderItem = menuItem(
            title: L10n.text(.menuOpenAutoSaveFolder),
            action: #selector(openAutoSaveFolder),
            keyEquivalent: "o",
            symbolName: "folder"
        )
        openFolderMenuItem = openFolderItem
        menu.addItem(openFolderItem)
        let historyItem = menuItem(
            title: L10n.text(.menuHistory),
            action: #selector(openHistory),
            keyEquivalent: "",
            symbolName: "clock.arrow.circlepath"
        )
        historyMenuItem = historyItem
        menu.addItem(historyItem)
        let topControlVisibilityItem = menuItem(
            title: L10n.text(.menuShowTopControl),
            action: #selector(toggleTopControlVisibility),
            keyEquivalent: "",
            symbolName: "macwindow.on.rectangle"
        )
        topControlVisibilityMenuItem = topControlVisibilityItem
        menu.addItem(topControlVisibilityItem)
        let settingsItem = menuItem(
            title: L10n.text(.menuSettings),
            action: #selector(openSettings),
            keyEquivalent: "",
            symbolName: "gearshape"
        )
        settingsMenuItem = settingsItem
        menu.addItem(settingsItem)
        let aboutItem = menuItem(
            title: L10n.format(.menuAboutFormat, AppVersion.aboutVersionText),
            action: #selector(showAbout),
            keyEquivalent: "",
            symbolName: "info.circle"
        )
        aboutMenuItem = aboutItem
        menu.addItem(aboutItem)
        menu.addItem(NSMenuItem.separator())
        let quitItem = menuItem(
            title: L10n.text(.menuQuit),
            action: #selector(quit),
            keyEquivalent: "q",
            symbolName: "power"
        )
        quitMenuItem = quitItem
        menu.addItem(quitItem)

        menu.items.forEach { $0.target = self }
        statusMenu = menu
        item.button?.target = self
        item.button?.action = #selector(handleStatusItemClick)
        item.button?.sendAction(on: [.leftMouseUp])
        statusItem = item
        updateStatusMetadata()
    }

    @objc private func handleStatusItemClick() {
        guard let button = statusItem?.button else { return }

        if let controller = activeEditorWindowController(), let window = controller.window {
            if NSApp.isActive, NSApp.keyWindow === window {
                showStatusMenu(relativeTo: button)
                return
            }

            if window.isMiniaturized {
                window.deminiaturize(nil)
            }
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        showStatusMenu(relativeTo: button)
    }

    private func activeEditorWindowController() -> EditorWindowController? {
        if let keyWindow = NSApp.keyWindow,
           let controller = editorWindows.first(where: { $0.window === keyWindow }) {
            return controller
        }
        return editorWindows.reversed().first { $0.window?.isVisible == true || $0.window?.isMiniaturized == true }
    }

    private func showStatusMenu(relativeTo button: NSView) {
        statusMenu?.popUp(
            positioning: nil,
            at: CGPoint(x: button.bounds.minX, y: button.bounds.minY - 4),
            in: button
        )
    }

    private func configureTopControlWindow() {
        let button = DraggableTopControlButton(title: "SnapMark", target: self, action: #selector(showTopControlMenu))
        button.bezelStyle = .inline
        button.isBordered = false
        button.controlSize = .small
        button.font = .systemFont(ofSize: 12, weight: .semibold)
        button.image = NSImage(systemSymbolName: "record.circle", accessibilityDescription: nil)
        button.imagePosition = .imageLeading
        button.contentTintColor = .controlAccentColor
        button.toolTip = L10n.text(.topControlToolTip)
        button.translatesAutoresizingMaskIntoConstraints = false
        button.onDragMoved = { [weak self] origin in
            guard let self, let window = self.topControlWindow else { return origin }
            return self.clampedTopControlOrigin(origin, for: window.frame.size)
        }
        button.onDragEnded = { [weak self] origin in
            guard let self, let window = self.topControlWindow else { return }
            let clampedOrigin = self.clampedTopControlOrigin(origin, for: window.frame.size)
            window.setFrameOrigin(clampedOrigin)
            AppSettings.shared.topControlOrigin = clampedOrigin
        }

        let contentView = TopControlBackgroundView()
        contentView.addSubview(button)

        let window = NSPanel(
            contentRect: topControlFrame(),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        window.contentView = contentView
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.level = .floating
        window.isFloatingPanel = true
        window.hidesOnDeactivate = false
        window.becomesKeyOnlyIfNeeded = true
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        window.isReleasedWhenClosed = false
        window.ignoresMouseEvents = false

        NSLayoutConstraint.activate([
            button.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 8),
            button.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -8),
            button.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 3),
            button.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -3)
        ])

        topControlButton = button
        topControlWindow = window
        applyTopControlVisibility()

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(repositionTopControlWindow),
            name: NSApplication.didChangeScreenParametersNotification,
            object: nil
        )
    }

    private func topControlFrame() -> CGRect {
        let screen = NSScreen.main ?? NSScreen.screens.first
        let visibleFrame = screen?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1280, height: 800)
        let width: CGFloat = 124
        let height: CGFloat = 30
        if let savedOrigin = AppSettings.shared.topControlOrigin {
            let origin = clampedTopControlOrigin(savedOrigin, for: CGSize(width: width, height: height))
            if origin != savedOrigin {
                AppSettings.shared.topControlOrigin = origin
            }
            return CGRect(origin: origin, size: CGSize(width: width, height: height))
        }

        return CGRect(
            x: visibleFrame.midX - width / 2,
            y: visibleFrame.maxY - height - 6,
            width: width,
            height: height
        )
    }

    private func clampedTopControlOrigin(_ origin: CGPoint, for size: CGSize) -> CGPoint {
        let screen = NSScreen.screens.first { $0.visibleFrame.intersects(CGRect(origin: origin, size: size)) }
            ?? NSScreen.main
            ?? NSScreen.screens.first
        let visibleFrame = screen?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1280, height: 800)
        let inset: CGFloat = 4
        let minX = visibleFrame.minX + inset
        let maxX = visibleFrame.maxX - size.width - inset
        let minY = visibleFrame.minY + inset
        let maxY = visibleFrame.maxY - size.height - inset

        return CGPoint(
            x: min(max(origin.x, minX), max(minX, maxX)),
            y: min(max(origin.y, minY), max(minY, maxY))
        )
    }

    @objc private func repositionTopControlWindow() {
        guard let window = topControlWindow else { return }
        window.setFrame(topControlFrame(), display: true)
        AppSettings.shared.topControlOrigin = window.frame.origin
        if AppSettings.shared.topControlVisible {
            topControlWindow?.orderFrontRegardless()
        }
    }

    @objc private func showTopControlMenu() {
        guard let menu = statusMenu, let button = topControlButton else { return }
        menu.popUp(positioning: nil, at: CGPoint(x: 0, y: button.bounds.minY - 6), in: button)
    }

    @objc private func toggleTopControlVisibility() {
        AppSettings.shared.topControlVisible.toggle()
        applyTopControlVisibility()
        settingsWindowController?.reloadSettings()
        updateStatusMetadata()
    }

    private func applyTopControlVisibility() {
        guard let window = topControlWindow else { return }
        if AppSettings.shared.topControlVisible {
            window.setFrame(topControlFrame(), display: true)
            window.orderFrontRegardless()
        } else {
            window.orderOut(nil)
        }
        topControlVisibilityMenuItem?.state = AppSettings.shared.topControlVisible ? .on : .off
    }

    private func menuItem(title: String, action: Selector, keyEquivalent: String, symbolName: String) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: keyEquivalent)
        item.image = menuIcon(symbolName)
        return item
    }

    private func menuIcon(_ symbolName: String) -> NSImage? {
        let image = NSImage(systemSymbolName: symbolName, accessibilityDescription: nil)
        image?.isTemplate = true
        image?.size = NSSize(width: 16, height: 16)
        return image
    }

    private func makeDelayedCaptureMenuItem() -> NSMenuItem {
        let item = NSMenuItem(title: L10n.text(.menuDelayedCapture), action: nil, keyEquivalent: "")
        item.image = menuIcon("timer")
        let submenu = NSMenu()
        [3, 5, 10].forEach { seconds in
            let child = NSMenuItem(
                title: L10n.format(.menuDelayedCaptureSecondsFormat, seconds),
                action: #selector(captureDelayed(_:)),
                keyEquivalent: ""
            )
            child.target = self
            child.tag = seconds
            submenu.addItem(child)
        }
        submenu.addItem(NSMenuItem.separator())
        let custom = NSMenuItem(title: L10n.text(.menuDelayedCaptureCustom), action: #selector(captureDelayedCustom), keyEquivalent: "")
        custom.target = self
        submenu.addItem(custom)
        item.submenu = submenu
        return item
    }

    private func configureHotKeys() {
        let savedShortcut = AppSettings.shared.regionShortcut

        guard AppSettings.shared.hasStoredRegionShortcut else {
            configureFallbackRegionHotKey(
                candidates: KeyboardShortcut.fallbackRegionShortcuts,
                failedResults: []
            )
            return
        }

        let result = hotKeyManager.register(
            regionShortcut: savedShortcut,
            region: { [weak self] in self?.handleRegionHotKey() }
        )

        if result.isRegistered {
            registeredRegionShortcut = savedShortcut
            updateStatusMetadata()
        } else {
            configureFallbackRegionHotKey(
                candidates: KeyboardShortcut.fallbackRegionShortcuts.filter { $0 != savedShortcut },
                failedResults: [(savedShortcut, result)]
            )
        }
    }

    private func configureFallbackRegionHotKey(candidates: [KeyboardShortcut], failedResults initialFailedResults: [(KeyboardShortcut, HotKeyRegistrationResult)]) {
        var failedResults = initialFailedResults

        for shortcut in candidates {
            let result: HotKeyRegistrationResult
            if registeredRegionShortcut == nil, failedResults.isEmpty {
                result = hotKeyManager.register(
                    regionShortcut: shortcut,
                    region: { [weak self] in self?.handleRegionHotKey() }
                )
            } else {
                result = hotKeyManager.updateRegionShortcut(shortcut)
            }

            if result.isRegistered {
                AppSettings.shared.regionShortcut = shortcut
                registeredRegionShortcut = shortcut
                updateStatusMetadata()

                if !failedResults.isEmpty {
                    showStartupFallbackNotice(failedResults: failedResults, activeShortcut: shortcut)
                }
                return
            }

            failedResults.append((shortcut, result))
        }

        registeredRegionShortcut = nil
        updateStatusMetadata()
        showNoAvailableShortcutTip(failedResults: failedResults)
    }

    private func configureHotKeyHealthMonitor() {
        globalHotKeyHealthMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
            self?.observePotentialRegionHotKey(event)
        }

        localHotKeyHealthMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            self?.observePotentialRegionHotKey(event)
            return event
        }
    }

    private func configureResetMonitor() {
        globalResetMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard ExitShortcut.matches(event), NSApp.isActive else { return }
            DispatchQueue.main.async {
                self?.resetStatus()
            }
        }

        localResetMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard ExitShortcut.matches(event) else { return event }
            self?.resetStatus()
            return nil
        }
    }

    private func resetStatus() {
        if recordingService.isRecording {
            stopRecording()
            return
        }

        statusTipPopover?.close()
        statusTipPopover = nil

        if let modalWindow = NSApp.modalWindow {
            NSApp.abortModal()
            modalWindow.close()
            return
        }

        if let controller = selectionController {
            selectionController = nil
            controller.cancel()
            return
        }

        if let scrollingCaptureTask {
            scrollingCaptureTask.cancel()
            self.scrollingCaptureTask = nil
            returnToIdleState()
            return
        }

        if let keyWindow = NSApp.keyWindow {
            if let controller = editorWindows.first(where: { $0.window === keyWindow }) {
                controller.closeForExit()
                return
            }

            if let controller = settingsWindowController, controller.window === keyWindow {
                closeSettingsWindow()
                return
            }

            keyWindow.close()
            return
        }

        if let controller = editorWindows.last {
            controller.closeForExit()
            return
        }

        closeSettingsWindow()
    }

    private func closeAllTransientContexts() {
        statusTipDismissWorkItem?.cancel()
        statusTipDismissWorkItem = nil
        statusTipPopover?.close()
        statusTipPopover = nil

        if let controller = selectionController {
            selectionController = nil
            controller.cancel()
        }

        delayedCaptureController?.close()
        delayedCaptureController = nil
        scrollingCaptureTask?.cancel()
        scrollingCaptureTask = nil

        closeRecordingUI()

        closeSettingsWindow()
        historyWindowController?.close()
        historyWindowController = nil

        let windows = editorWindows
        editorWindows.removeAll()
        windows.forEach { $0.closeForExit() }

        let pinnedWindows = pinnedImageWindows
        pinnedImageWindows.removeAll()
        pinnedWindows.forEach { $0.close() }

        returnToIdleState()
    }

    private func returnToIdleState() {
        selectionController = nil
        statusTipDismissWorkItem?.cancel()
        statusTipDismissWorkItem = nil
        statusTipPopover?.close()
        statusTipPopover = nil
        delayedCaptureController?.close()
        delayedCaptureController = nil

        if !recordingService.isRecording {
            recordingOverlayController?.close()
            recordingOverlayController = nil
            hotKeyManager.unregisterRecordingStopShortcut()
            isStoppingRecording = false
        }

        updateStatusMetadata()

        if hasVisibleApplicationWindow {
            showApplicationInDock()
        } else {
            NSApp.setActivationPolicy(.accessory)
            if pinnedImageWindows.isEmpty {
                NSApp.deactivate()
            }
        }
    }

    private var hasVisibleApplicationWindow: Bool {
        if NSApp.modalWindow != nil {
            return true
        }

        let managedWindows = editorWindows.compactMap(\.window)
            + [settingsWindowController?.window, historyWindowController?.window].compactMap { $0 }
        return managedWindows.contains { $0.isVisible || $0.isMiniaturized }
    }

    private func showApplicationInDock() {
        if NSApp.activationPolicy() != .regular {
            NSApp.setActivationPolicy(.regular)
        }
    }

    private func presentApplicationWindow(_ controller: NSWindowController) {
        showApplicationInDock()
        controller.showWindow(nil)
        controller.window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func closeSettingsWindow() {
        guard let controller = settingsWindowController else { return }
        settingsWindowController = nil
        controller.close()
        returnToIdleState()
    }

    private func observePotentialRegionHotKey(_ event: NSEvent) {
        guard let shortcut = registeredRegionShortcut, shortcut.matches(event: event) else { return }

        let observedAt = Date()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
            self?.verifyObservedRegionHotKey(shortcut, observedAt: observedAt)
        }
    }

    private func verifyObservedRegionHotKey(_ shortcut: KeyboardShortcut, observedAt: Date) {
        guard registeredRegionShortcut == shortcut, !isRecoveringRegionHotKey else { return }

        let recentSuccessfulFireCutoff = observedAt.addingTimeInterval(-0.25)
        if lastRegionHotKeyFireDate < recentSuccessfulFireCutoff {
            recoverUnresponsiveRegionHotKey(shortcut)
        }
    }

    private func recoverUnresponsiveRegionHotKey(_ shortcut: KeyboardShortcut) {
        guard !isRecoveringRegionHotKey else { return }

        isRecoveringRegionHotKey = true
        unresponsiveRegionShortcuts.insert(shortcut)
        var failedResults: [(KeyboardShortcut, HotKeyRegistrationResult)] = [(shortcut, .unresponsive)]

        let candidates = KeyboardShortcut.fallbackRegionShortcuts.filter {
            !unresponsiveRegionShortcuts.contains($0)
        }

        for candidate in candidates {
            let result = hotKeyManager.updateRegionShortcut(candidate)
            if result.isRegistered {
                AppSettings.shared.regionShortcut = candidate
                registeredRegionShortcut = candidate
                updateStatusMetadata()
                isRecoveringRegionHotKey = false
                showHotKeyChangedTip(from: shortcut, to: candidate)
                return
            }

            failedResults.append((candidate, result))
        }

        registeredRegionShortcut = nil
        updateStatusMetadata()
        isRecoveringRegionHotKey = false
        showNoAvailableShortcutTip(failedResults: failedResults)
    }

    private func handleRegionHotKey() {
        lastRegionHotKeyFireDate = Date()
        captureRegion()
    }

    @objc private func captureRegion() {
        guard ensureScreenAccess() else { return }

        let controller = ScreenSelectionController()
        selectionController = controller
        controller.start { [weak self] result in
            guard let self else { return }
            self.selectionController = nil

            guard let result else {
                self.returnToIdleState()
                return
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.16) {
                let image: NSImage?
                switch result {
                case .region(let region):
                    guard region.isCapturable else {
                        self.returnToIdleState()
                        return
                    }
                    image = controller.frozenRegionImage
                        ?? self.captureService.capture(region: region)
                case .window(let target):
                    image = self.captureService.capture(windowID: target.windowID, fallbackRect: target.appKitBounds)
                case .fullScreen:
                    image = self.captureService.captureFullScreen()
                }

                if let image {
                    self.openEditor(with: image)
                } else {
                    self.showCaptureError()
                    self.returnToIdleState()
                }
            }
        }
    }

    @objc private func captureFullScreen() {
        guard ensureScreenAccess() else { return }

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
            if let image = self.captureService.captureFullScreen() {
                self.openEditor(with: image)
            } else {
                self.showCaptureError()
                self.returnToIdleState()
            }
        }
    }

    @objc private func captureDelayed(_ sender: NSMenuItem) {
        startDelayedFullScreenCapture(seconds: max(1, sender.tag))
    }

    @objc private func captureDelayedCustom() {
        guard ensureScreenAccess() else { return }

        let alert = NSAlert()
        alert.messageText = L10n.text(.delayedCaptureCustomTitle)
        alert.informativeText = L10n.text(.delayedCaptureCustomMessage)
        alert.alertStyle = .informational
        alert.addButton(withTitle: L10n.text(.ok))
        alert.addButton(withTitle: L10n.text(.cancel))

        let input = NSTextField(string: "3")
        input.frame = CGRect(x: 0, y: 0, width: 180, height: 24)
        input.alignment = .center
        alert.accessoryView = input

        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn else {
            returnToIdleState()
            return
        }

        let seconds = Int(input.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)) ?? 3
        startDelayedFullScreenCapture(seconds: min(max(seconds, 1), 999))
    }

    private func startDelayedFullScreenCapture(seconds: Int) {
        guard ensureScreenAccess(), delayedCaptureController == nil else { return }

        let controller = DelayedCaptureController(seconds: seconds)
        delayedCaptureController = controller
        controller.onCancel = { [weak self, weak controller] in
            guard let self else { return }
            if self.delayedCaptureController === controller {
                self.delayedCaptureController = nil
            }
            self.returnToIdleState()
        }
        controller.onComplete = { [weak self, weak controller] in
            guard let self else { return }
            if self.delayedCaptureController === controller {
                self.delayedCaptureController = nil
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                if let image = self.captureService.captureFullScreen() {
                    self.openEditor(with: image)
                } else {
                    self.showCaptureError()
                    self.returnToIdleState()
                }
            }
        }
        controller.show()
    }

    @objc private func captureScrollingPage() {
        guard ensureScreenAccess(), !recordingService.isRecording, scrollingCaptureTask == nil else { return }

        let controller = ScreenSelectionController(mode: .scrollingWindowCapture)
        selectionController = controller
        controller.start { [weak self] result in
            guard let self else { return }
            self.selectionController = nil

            guard case .window(let target) = result else {
                self.returnToIdleState()
                return
            }
            self.scrollingCaptureTask = Task { [weak self] in
                guard let self else { return }
                do {
                    try await Task.sleep(nanoseconds: 180_000_000)
                    let image = try await self.scrollingCaptureService.capture(browserWindow: target)
                    try Task.checkCancellation()
                    self.scrollingCaptureTask = nil
                    self.openEditor(with: image)
                } catch is CancellationError {
                    self.scrollingCaptureTask = nil
                    self.returnToIdleState()
                } catch {
                    self.scrollingCaptureTask = nil
                    self.showScrollingCaptureError(error)
                    self.returnToIdleState()
                }
            }
        }
    }

    @objc private func recordRegion() {
        guard ensureScreenAccess(), !recordingService.isRecording else { return }

        let controller = ScreenSelectionController(mode: .regionRecording)
        selectionController = controller
        controller.start { [weak self] result in
            guard let self else { return }
            self.selectionController = nil

            guard case .region(let region) = result, region.isCapturable else {
                self.returnToIdleState()
                return
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.16) {
                self.startRegionRecording(region)
            }
        }
    }

    @objc private func recordFullScreen() {
        guard ensureScreenAccess(), !recordingService.isRecording else { return }
        guard let screen = NSScreen.main ?? NSScreen.screens.first else {
            returnToIdleState()
            return
        }
        let screenFrame = screen.frame
        Task { [weak self] in
            guard let self else { return }
            do {
                _ = try await self.recordingService.startFullScreenRecording()
                DispatchQueue.main.async {
                    self.registerRecordingStopShortcut()
                    self.showRecordingOverlay(targetRect: screenFrame)
                    self.updateStatusMetadata()
                }
            } catch {
                DispatchQueue.main.async {
                    self.updateStatusMetadata()
                    self.showRecordingError(error)
                    self.returnToIdleState()
                }
            }
        }
    }

    @objc private func recordWindow() {
        guard ensureScreenAccess(), !recordingService.isRecording else { return }

        let controller = ScreenSelectionController(mode: .windowRecording)
        selectionController = controller
        controller.start { [weak self] result in
            guard let self else { return }
            self.selectionController = nil

            guard case .window(let target) = result else {
                self.returnToIdleState()
                return
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.16) {
                self.startWindowRecording(target)
            }
        }
    }

    @objc private func stopRecording() {
        guard recordingService.isRecording, !isStoppingRecording else { return }
        isStoppingRecording = true

        closeRecordingUI()
        updateStatusMetadata()
        Task { [weak self] in
            guard let self else { return }

            do {
                let url = try await self.recordingService.stopRecording()
                DispatchQueue.main.async {
                    self.isStoppingRecording = false
                    self.updateStatusMetadata()
                    self.showRecordingCompletion(url)
                    self.returnToIdleState()
                }
            } catch {
                DispatchQueue.main.async {
                    self.isStoppingRecording = false
                    self.updateStatusMetadata()
                    self.showRecordingStopError(error)
                    self.returnToIdleState()
                }
            }
        }
    }

    @objc private func openAutoSaveFolder() {
        NSWorkspace.shared.open(AutoSaveStore.saveDirectory)
    }

    @objc private func openHistory() {
        if let controller = historyWindowController {
            presentApplicationWindow(controller)
            return
        }

        let controller = CaptureHistoryWindowController()
        controller.onOpenImage = { [weak self] image in
            self?.openEditor(with: image)
        }
        controller.onClose = { [weak self, weak controller] in
            guard let self, let controller, self.historyWindowController === controller else { return }
            self.historyWindowController = nil
            self.returnToIdleState()
        }
        historyWindowController = controller
        presentApplicationWindow(controller)
    }

    @objc private func openSettings() {
        let controller = settingsWindowController ?? SettingsWindowController()
        controller.onShortcutRecordingBegan = { [weak self] in
            self?.beginRegionShortcutRecording()
        }
        controller.onShortcutRecordingCancelled = { [weak self] in
            self?.cancelRegionShortcutRecording()
        }
        controller.onShortcutChanged = { [weak self] shortcut in
            self?.applyRegionShortcut(shortcut) ?? false
        }
        controller.onSettingsChanged = { [weak self] in
            self?.applyLanguage()
            self?.applyTopControlVisibility()
            self?.updateStatusMetadata()
        }
        controller.onClose = { [weak self, weak controller] in
            guard
                let self,
                let controller,
                self.settingsWindowController === controller
            else { return }
            self.settingsWindowController = nil
            self.returnToIdleState()
        }
        settingsWindowController = controller
        presentApplicationWindow(controller)
    }

    @objc private func showAbout() {
        let alert = NSAlert()
        alert.messageText = "SnapMark"
        alert.informativeText = L10n.format(
            .aboutInformativeTextFormat,
            AppVersion.aboutVersionText,
            L10n.text(.aboutAppDescription),
            Self.authorContactEmail
        )
        alert.alertStyle = .informational
        alert.addButton(withTitle: L10n.text(.ok))
        alert.addButton(withTitle: L10n.text(.contactAuthor))
        alert.addButton(withTitle: L10n.text(.donate))
        showApplicationInDock()
        NSApp.activate(ignoringOtherApps: true)
        defer { returnToIdleState() }
        switch alert.runModal() {
        case .alertSecondButtonReturn:
            openAuthorMail()
        case .alertThirdButtonReturn:
            openDonationPage()
        default:
            break
        }
    }

    private func openAuthorMail() {
        guard let url = URL(string: "mailto:\(Self.authorContactEmail)") else { return }
        NSWorkspace.shared.open(url)
    }

    private func openDonationPage() {
        guard let url = URL(string: Self.donationURLString) else { return }
        NSWorkspace.shared.open(url)
    }

    @objc private func quit() {
        NSApplication.shared.terminate(nil)
    }

    private func beginRegionShortcutRecording() -> KeyboardShortcut? {
        guard !isRecordingRegionShortcut else {
            return recordingPreviousRegionShortcut ?? registeredRegionShortcut ?? AppSettings.shared.regionShortcut
        }

        isRecordingRegionShortcut = true
        recordingPreviousRegionShortcut = registeredRegionShortcut
        hotKeyManager.unregisterRegionShortcut()
        registeredRegionShortcut = nil
        updateStatusMetadata()
        return recordingPreviousRegionShortcut ?? AppSettings.shared.regionShortcut
    }

    private func cancelRegionShortcutRecording() -> KeyboardShortcut? {
        guard isRecordingRegionShortcut else {
            return registeredRegionShortcut
        }

        let restoredShortcut = restoreRegionShortcut(recordingPreviousRegionShortcut, showError: true)
        finishRegionShortcutRecording()
        return restoredShortcut
    }

    private func applyRegionShortcut(_ shortcut: KeyboardShortcut) -> Bool {
        let previousShortcut = isRecordingRegionShortcut ? recordingPreviousRegionShortcut : registeredRegionShortcut

        let result = hotKeyManager.updateRegionShortcut(shortcut)
        guard result.isRegistered else {
            _ = restoreRegionShortcut(previousShortcut, showError: true)
            finishRegionShortcutRecording()
            showShortcutError(shortcut, result: result)
            return false
        }

        AppSettings.shared.regionShortcut = shortcut
        registeredRegionShortcut = shortcut
        unresponsiveRegionShortcuts.remove(shortcut)
        finishRegionShortcutRecording()
        updateStatusMetadata()
        return true
    }

    private func restoreRegionShortcut(_ shortcut: KeyboardShortcut?, showError: Bool) -> KeyboardShortcut? {
        guard let shortcut else {
            hotKeyManager.unregisterRegionShortcut()
            registeredRegionShortcut = nil
            updateStatusMetadata()
            return nil
        }

        let result = hotKeyManager.updateRegionShortcut(shortcut)
        if result.isRegistered {
            registeredRegionShortcut = shortcut
        } else {
            registeredRegionShortcut = nil
            if showError {
                showShortcutRestoreError(shortcut, result: result)
            }
        }

        updateStatusMetadata()
        return registeredRegionShortcut
    }

    private func finishRegionShortcutRecording() {
        isRecordingRegionShortcut = false
        recordingPreviousRegionShortcut = nil
    }

    private func updateStatusMetadata() {
        regionMenuItem?.title = L10n.text(.menuRegionCapture)
        fullScreenMenuItem?.title = L10n.text(.menuFullScreenCapture)
        delayedCaptureMenuItem?.title = L10n.text(.menuDelayedCapture)
        updateDelayedCaptureMenuTitles()
        scrollingCaptureMenuItem?.title = L10n.text(.menuScrollingCapture)
        recordFullScreenMenuItem?.title = L10n.text(.menuRecordFullScreen)
        recordRegionMenuItem?.title = L10n.text(.menuRecordRegion)
        recordWindowMenuItem?.title = L10n.text(.menuRecordWindow)
        stopRecordingMenuItem?.title = L10n.text(.menuStopRecording)
        openFolderMenuItem?.title = L10n.text(.menuOpenAutoSaveFolder)
        historyMenuItem?.title = L10n.text(.menuHistory)
        topControlVisibilityMenuItem?.title = L10n.text(.menuShowTopControl)
        topControlVisibilityMenuItem?.state = AppSettings.shared.topControlVisible ? .on : .off
        quitMenuItem?.title = L10n.text(.menuQuit)
        appMainMenuItem?.title = "SnapMark"
        appMainMenuItem?.submenu?.title = "SnapMark"
        fileMainMenuItem?.title = L10n.text(.menuFile)
        fileMainMenuItem?.submenu?.title = L10n.text(.menuFile)
        editMainMenuItem?.title = L10n.text(.menuEdit)
        editMainMenuItem?.submenu?.title = L10n.text(.menuEdit)
        aboutMainMenuItem?.title = L10n.format(.menuAboutFormat, AppVersion.aboutVersionText)
        settingsMainMenuItem?.title = L10n.text(.menuSettings)
        closeWindowMainMenuItem?.title = L10n.text(.menuCloseWindow)
        copyMainMenuItem?.title = L10n.text(.toolbarCopy)
        pasteMainMenuItem?.title = L10n.text(.toolbarPaste)
        quitMainMenuItem?.title = L10n.text(.menuQuit)
        let isRecording = recordingService.isRecording
        regionMenuItem?.isEnabled = !isRecording
        fullScreenMenuItem?.isEnabled = !isRecording
        delayedCaptureMenuItem?.isEnabled = !isRecording
        scrollingCaptureMenuItem?.isEnabled = !isRecording
        recordFullScreenMenuItem?.isEnabled = !isRecording
        recordRegionMenuItem?.isEnabled = !isRecording
        recordWindowMenuItem?.isEnabled = !isRecording
        stopRecordingMenuItem?.isEnabled = isRecording
        stopRecordingMenuItem?.isHidden = !isRecording
        if let shortcut = registeredRegionShortcut {
            statusItem?.button?.toolTip = statusToolTip(hotKey: shortcut.displayString)
            settingsMenuItem?.title = "\(L10n.text(.menuSettings)) \(shortcut.shortDisplayString)"
            regionMenuItem?.keyEquivalent = shortcut.keyEquivalent
            regionMenuItem?.keyEquivalentModifierMask = shortcut.modifierFlags
        } else {
            statusItem?.button?.toolTip = statusToolTip(hotKey: L10n.text(.hotKeyUnset))
            settingsMenuItem?.title = L10n.text(.menuSettings)
            regionMenuItem?.keyEquivalent = ""
            regionMenuItem?.keyEquivalentModifierMask = []
        }
        aboutMenuItem?.title = L10n.format(.menuAboutFormat, AppVersion.aboutVersionText)
    }

    private func updateDelayedCaptureMenuTitles() {
        guard let items = delayedCaptureMenuItem?.submenu?.items else { return }
        items.forEach { item in
            if item.tag > 0 {
                item.title = L10n.format(.menuDelayedCaptureSecondsFormat, item.tag)
            } else if !item.isSeparatorItem {
                item.title = L10n.text(.menuDelayedCaptureCustom)
            }
        }
    }

    private func statusToolTip(hotKey: String) -> String {
        L10n.format(.statusToolTipFormat, AppVersion.displayVersion, hotKey)
    }

    private func applyLanguage() {
        updateStatusMetadata()
        settingsWindowController?.applyLanguage()
        editorWindows.forEach { $0.applyLanguage() }
        pinnedImageWindows.forEach { $0.applyLanguage() }
    }

    private func ensureScreenAccess() -> Bool {
        if captureService.hasScreenCaptureAccess {
            return true
        }

        // Register the currently signed app with TCC and let macOS present its
        // native permission prompt. Merely opening System Settings leaves a
        // freshly rebuilt binary stuck when its previous code identity changed.
        if captureService.requestScreenCaptureAccess() {
            return true
        }

        let alert = NSAlert()
        alert.messageText = L10n.text(.screenAccessTitle)
        alert.informativeText = L10n.text(.screenAccessMessage)
        alert.alertStyle = .warning
        alert.addButton(withTitle: L10n.text(.openSystemSettings))
        alert.addButton(withTitle: L10n.text(.later))
        if alert.runModal() == .alertFirstButtonReturn {
            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
                NSWorkspace.shared.open(url)
            }
        }
        return false
    }

    private func openEditor(with image: NSImage) {
        let historyItem = CaptureHistoryStore.record(image: image)
        copyImageToPasteboardIfNeeded(image)
        let controller = EditorWindowController(image: image)
        controller.onPin = { [weak self] pinnedImage, sourceFrame in
            self?.showPinnedImage(pinnedImage, frame: sourceFrame)
        }
        controller.onDelete = {
            guard let historyItem else { return }
            CaptureHistoryStore.delete(historyItem)
        }
        controller.onClose = { [weak self, weak controller] in
            guard let controller else { return }
            self?.editorWindows.removeAll { $0 === controller }
            self?.returnToIdleState()
        }

        editorWindows.append(controller)
        presentApplicationWindow(controller)
        returnToIdleState()
    }

    private func showPinnedImage(_ image: NSImage, frame: CGRect) {
        let controller = PinnedImageWindowController(image: image, frame: frame)
        controller.onClose = { [weak self, weak controller] in
            guard let controller else { return }
            self?.pinnedImageWindows.removeAll { $0 === controller }
            self?.returnToIdleState()
        }
        pinnedImageWindows.append(controller)
        controller.show()
    }

    private func copyImageToPasteboardIfNeeded(_ image: NSImage) {
        guard AppSettings.shared.autoCopyAfterCapture, let data = image.pngData else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setData(data, forType: .png)
    }

    private func startRegionRecording(_ region: ScreenCaptureRegion) {
        Task { [weak self] in
            guard let self else { return }

            do {
                _ = try await self.recordingService.startRegionRecording(region: region)
                DispatchQueue.main.async {
                    self.registerRecordingStopShortcut()
                    self.showRecordingOverlay(targetRect: region.appKitRect)
                    self.updateStatusMetadata()
                }
            } catch {
                DispatchQueue.main.async {
                    self.updateStatusMetadata()
                    self.showRecordingError(error)
                    self.returnToIdleState()
                }
            }
        }
    }

    private func startWindowRecording(_ target: WindowTarget) {
        Task { [weak self] in
            guard let self else { return }

            do {
                _ = try await self.recordingService.startWindowRecording(target: target)
                DispatchQueue.main.async {
                    self.registerRecordingStopShortcut()
                    self.showRecordingOverlay(targetRect: target.appKitBounds, trackedWindowID: target.windowID)
                    self.updateStatusMetadata()
                }
            } catch {
                DispatchQueue.main.async {
                    self.updateStatusMetadata()
                    self.showRecordingError(error)
                    self.returnToIdleState()
                }
            }
        }
    }

    private func closeRecordingUI() {
        recordingOverlayController?.close()
        recordingOverlayController = nil
        hotKeyManager.unregisterRecordingStopShortcut()
    }

    private func handleUnexpectedRecordingStop(_ error: Error) {
        closeRecordingUI()
        isStoppingRecording = false
        updateStatusMetadata()
        guard !isTerminationPending else { return }
        showRecordingStopError(error)
        returnToIdleState()
    }

    private func showCaptureError() {
        let alert = NSAlert()
        alert.messageText = L10n.text(.captureErrorTitle)
        alert.informativeText = L10n.text(.captureErrorMessage)
        alert.alertStyle = .warning
        alert.runModal()
    }

    private func showScrollingCaptureError(_ error: Error) {
        let message: String
        let scrollingError = error as? ScrollingCaptureError
        switch scrollingError {
        case .unsupportedBrowser:
            message = L10n.text(.scrollingCaptureUnsupportedBrowser)
        case .accessibilityPermissionRequired:
            message = L10n.text(.scrollingCapturePermissionRequired)
        case .pageDidNotScroll:
            message = L10n.text(.scrollingCaptureDidNotScroll)
        case .stitchingFailed:
            message = L10n.text(.scrollingCaptureStitchFailed)
        case .captureUnavailable, .none:
            message = L10n.text(.captureErrorMessage)
        }

        let alert = NSAlert()
        alert.messageText = L10n.text(.scrollingCaptureErrorTitle)
        alert.informativeText = message
        alert.alertStyle = .warning
        if scrollingError == .accessibilityPermissionRequired {
            alert.addButton(withTitle: L10n.text(.openSystemSettings))
            alert.addButton(withTitle: L10n.text(.later))
            if alert.runModal() == .alertFirstButtonReturn,
               let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
                NSWorkspace.shared.open(url)
            }
        } else {
            alert.addButton(withTitle: L10n.text(.ok))
            alert.runModal()
        }
    }

    private func registerRecordingStopShortcut() {
        _ = hotKeyManager.registerRecordingStopShortcut { [weak self] in
            self?.stopRecording()
        }
    }

    private func showRecordingOverlay(targetRect: CGRect, trackedWindowID: CGWindowID? = nil) {
        recordingOverlayController?.close()
        let controller = RecordingOverlayWindowController(targetRect: targetRect, trackedWindowID: trackedWindowID)
        controller.onStop = { [weak self] in
            self?.stopRecording()
        }
        recordingOverlayController = controller
        controller.show()
    }

    private func showRecordingError(_ error: Error) {
        let alert = NSAlert()
        alert.messageText = L10n.text(.recordingErrorTitle)
        alert.informativeText = L10n.format(.recordingErrorMessageFormat, error.localizedDescription)
        alert.alertStyle = .warning
        alert.runModal()
    }

    private func showRecordingCompletion(_ url: URL) {
        showStatusTip(L10n.format(.recordingFinishedFormat, url.path))
        NSWorkspace.shared.activateFileViewerSelecting([url])

        let alert = NSAlert()
        alert.messageText = L10n.text(.recordingCompletedTitle)
        alert.informativeText = L10n.format(.recordingFinishedFormat, url.path)
        alert.alertStyle = .informational
        alert.addButton(withTitle: L10n.text(.recordingPlayVideo))
        alert.addButton(withTitle: L10n.text(.recordingShowInFinder))
        alert.addButton(withTitle: L10n.text(.ok))
        NSApp.activate(ignoringOtherApps: true)

        let autoCloseTimer = Timer(timeInterval: 3, repeats: false) { [weak alert] _ in
            guard let alert, alert.window.isVisible else { return }
            NSApp.stopModal(withCode: .alertThirdButtonReturn)
            alert.window.orderOut(nil)
        }
        RunLoop.main.add(autoCloseTimer, forMode: .modalPanel)
        RunLoop.main.add(autoCloseTimer, forMode: .common)

        let response = alert.runModal()
        autoCloseTimer.invalidate()

        switch response {
        case .alertFirstButtonReturn:
            NSWorkspace.shared.open(url)
        case .alertSecondButtonReturn:
            NSWorkspace.shared.activateFileViewerSelecting([url])
        default:
            break
        }
    }

    private func showRecordingStopError(_ error: Error) {
        let alert = NSAlert()
        alert.messageText = L10n.text(.recordingErrorTitle)
        alert.informativeText = L10n.format(.recordingStopFailedFormat, error.localizedDescription)
        alert.alertStyle = .warning
        alert.runModal()
    }

    private func showShortcutError(_ shortcut: KeyboardShortcut, result: HotKeyRegistrationResult) {
        let alert = NSAlert()
        alert.messageText = L10n.text(.shortcutSetErrorTitle)
        alert.informativeText = hotKeyFailureMessage(for: shortcut, result: result) + "\n" + L10n.text(.shortcutRetryMessage)
        alert.alertStyle = .warning
        alert.runModal()
    }

    private func showShortcutRestoreError(_ shortcut: KeyboardShortcut, result: HotKeyRegistrationResult) {
        let alert = NSAlert()
        alert.messageText = L10n.text(.shortcutRestoreErrorTitle)
        alert.informativeText = hotKeyFailureMessage(for: shortcut, result: result) + "\n" + L10n.text(.shortcutRetryMessage)
        alert.alertStyle = .warning
        alert.runModal()
    }

    private func showStartupShortcutConflict(_ shortcut: KeyboardShortcut, result: HotKeyRegistrationResult) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
            guard let self else { return }
            let alert = NSAlert()
            alert.messageText = L10n.text(.shortcutUnavailableTitle)
            alert.informativeText = self.hotKeyFailureMessage(for: shortcut, result: result) + "\n" + L10n.text(.shortcutResetMessage)
            alert.alertStyle = .warning
            alert.addButton(withTitle: L10n.text(.openSettings))
            alert.addButton(withTitle: L10n.text(.later))
            NSApp.activate(ignoringOtherApps: true)
            if alert.runModal() == .alertFirstButtonReturn {
                self.openSettings()
            }
        }
    }

    private func showStartupFallbackNotice(failedResults: [(KeyboardShortcut, HotKeyRegistrationResult)], activeShortcut: KeyboardShortcut) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
            guard let self else { return }
            let failedMessages = failedResults
                .map { self.hotKeyFailureMessage(for: $0.0, result: $0.1) }
                .joined(separator: "\n")

            let alert = NSAlert()
            alert.messageText = L10n.text(.shortcutFallbackTitle)
            alert.informativeText = L10n.format(.shortcutFallbackMessageFormat, failedMessages, activeShortcut.displayString)
            alert.alertStyle = .informational
            alert.addButton(withTitle: L10n.text(.ok))
            alert.addButton(withTitle: L10n.text(.openSettings))
            NSApp.activate(ignoringOtherApps: true)
            if alert.runModal() == .alertSecondButtonReturn {
                self.openSettings()
            }
        }
    }

    private func showNoAvailableShortcutTip(failedResults: [(KeyboardShortcut, HotKeyRegistrationResult)]) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
            guard let self else { return }
            let failedMessages = failedResults
                .map { self.hotKeyFailureMessage(for: $0.0, result: $0.1) }
                .joined(separator: "\n")

            let alert = NSAlert()
            alert.messageText = L10n.text(.shortcutRequiredTitle)
            alert.informativeText = "\(failedMessages)\n\(L10n.text(.shortcutResetMessage))"
            alert.alertStyle = .warning
            alert.addButton(withTitle: L10n.text(.openSettings))
            alert.addButton(withTitle: L10n.text(.later))
            NSApp.activate(ignoringOtherApps: true)
            if alert.runModal() == .alertFirstButtonReturn {
                self.openSettings()
            }
        }
    }

    private func hotKeyFailureMessage(for shortcut: KeyboardShortcut, result: HotKeyRegistrationResult) -> String {
        if result.isOccupied {
            return L10n.format(.shortcutOccupiedFormat, shortcut.displayString)
        }

        if result == .unresponsive {
            return L10n.format(.shortcutUnresponsiveFormat, shortcut.displayString)
        }

        if let status = result.status {
            return L10n.format(.shortcutStatusFailureFormat, shortcut.displayString, status)
        }

        return L10n.format(.shortcutFailureFormat, shortcut.displayString)
    }

    private func showHotKeyChangedTip(from oldShortcut: KeyboardShortcut, to newShortcut: KeyboardShortcut) {
        let message = L10n.format(.shortcutChangedTipFormat, oldShortcut.displayString, newShortcut.displayString)
        showStatusTip(message)
    }

    private func showStatusTip(_ message: String) {
        guard let button = statusItem?.button else { return }

        statusTipDismissWorkItem?.cancel()
        statusTipDismissWorkItem = nil
        statusTipPopover?.close()

        let label = NSTextField(labelWithString: message)
        label.font = .systemFont(ofSize: 13, weight: .medium)
        label.textColor = .labelColor
        label.maximumNumberOfLines = 0
        label.lineBreakMode = .byWordWrapping
        label.translatesAutoresizingMaskIntoConstraints = false

        let view = NSView(frame: CGRect(x: 0, y: 0, width: 300, height: 92))
        view.addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 14),
            label.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -14),
            label.topAnchor.constraint(equalTo: view.topAnchor, constant: 12),
            label.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -12)
        ])

        let viewController = NSViewController()
        viewController.view = view

        let popover = NSPopover()
        popover.behavior = .transient
        popover.contentSize = view.frame.size
        popover.contentViewController = viewController
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)

        statusTipPopover = popover
        let dismissWorkItem = DispatchWorkItem { [weak self, weak popover] in
            popover?.close()
            if self?.statusTipPopover === popover {
                self?.statusTipPopover = nil
            }
            self?.statusTipDismissWorkItem = nil
        }
        statusTipDismissWorkItem = dismissWorkItem
        DispatchQueue.main.asyncAfter(deadline: .now() + 5, execute: dismissWorkItem)
    }
}

private final class DraggableTopControlButton: NSButton {
    var onDragMoved: ((CGPoint) -> CGPoint)?
    var onDragEnded: ((CGPoint) -> Void)?

    private let dragThreshold: CGFloat = 3

    override func mouseDown(with event: NSEvent) {
        guard let window else {
            super.mouseDown(with: event)
            return
        }

        let startMouseLocation = NSEvent.mouseLocation
        let startWindowOrigin = window.frame.origin
        var didDrag = false

        while let nextEvent = window.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]) {
            let currentMouseLocation = NSEvent.mouseLocation
            let delta = CGPoint(
                x: currentMouseLocation.x - startMouseLocation.x,
                y: currentMouseLocation.y - startMouseLocation.y
            )

            if nextEvent.type == .leftMouseDragged {
                if !didDrag && hypot(delta.x, delta.y) >= dragThreshold {
                    didDrag = true
                }

                if didDrag {
                    let proposedOrigin = CGPoint(
                        x: startWindowOrigin.x + delta.x,
                        y: startWindowOrigin.y + delta.y
                    )
                    window.setFrameOrigin(onDragMoved?(proposedOrigin) ?? proposedOrigin)
                }
                continue
            }

            if didDrag {
                onDragEnded?(window.frame.origin)
            } else {
                sendAction(action, to: target)
            }
            return
        }
    }
}

private final class TopControlBackgroundView: NSView {
    override var isFlipped: Bool {
        true
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)

        let backgroundRect = bounds.insetBy(dx: 0.75, dy: 0.75)
        let path = NSBezierPath(roundedRect: backgroundRect, xRadius: 8, yRadius: 8)
        NSColor.controlBackgroundColor.withAlphaComponent(0.92).setFill()
        path.fill()

        NSColor.controlAccentColor.withAlphaComponent(0.58).setStroke()
        path.lineWidth = 1.5
        path.stroke()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }
}
