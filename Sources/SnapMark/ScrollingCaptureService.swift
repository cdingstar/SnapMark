import AppKit
import ApplicationServices
import CoreGraphics

enum ScrollingCaptureError: Error, Equatable {
    case unsupportedBrowser
    case accessibilityPermissionRequired
    case captureUnavailable
    case pageDidNotScroll
    case stitchingFailed
}

final class ScrollingCaptureService {
    private let captureService: ScreenCaptureService
    private let maximumFrameCount = 120
    private let maximumOutputHeight = 80_000
    private let settleDelay: UInt64 = 320_000_000
    private let scrollEventDelay: UInt64 = 3_000_000
    private let initialHoverDismissDelay: UInt64 = 200_000_000

    init(captureService: ScreenCaptureService) {
        self.captureService = captureService
    }

    static func supportsBrowserWindow(_ target: WindowTarget) -> Bool {
        browserTarget(for: target) != nil
    }

    // Kept for the self-contained scrolling smoke window. The product flow
    // always uses capture(browserWindow:) and never exposes region selection.
    func capture(region: ScreenCaptureRegion) async -> NSImage? {
        guard CGPreflightPostEventAccess() || CGRequestPostEventAccess() else {
            print("scrolling-smoke-event-access-missing")
            return nil
        }
        do {
            return try await capture(
                region: region,
                scrollRatio: 0.74,
                targetPID: nil,
                cursorParkingPoint: nil
            )
        } catch {
            print("scrolling-smoke-capture-error \(error)")
            return nil
        }
    }

    func capture(browserWindow originalTarget: WindowTarget) async throws -> NSImage {
        guard let browser = Self.browserTarget(for: originalTarget) else {
            throw ScrollingCaptureError.unsupportedBrowser
        }

        guard CGPreflightPostEventAccess() else {
            let options = [
                kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true
            ] as CFDictionary
            _ = AXIsProcessTrustedWithOptions(options)
            _ = CGRequestPostEventAccess()
            throw ScrollingCaptureError.accessibilityPermissionRequired
        }

        let runningApplication = NSRunningApplication(processIdentifier: originalTarget.ownerPID)
        runningApplication?.activate(options: [.activateIgnoringOtherApps])
        try await Task.sleep(nanoseconds: 260_000_000)

        let target = WindowInspector.visibleWindowTarget(windowID: originalTarget.windowID) ?? originalTarget
        guard let region = Self.browserViewportRegion(for: target, browser: browser), region.isCapturable else {
            throw ScrollingCaptureError.captureUnavailable
        }

        return try await capture(
            region: region,
            scrollRatio: browser.scrollRatio,
            targetPID: target.ownerPID,
            cursorParkingPoint: Self.cursorParkingPoint(
                outside: target.coreGraphicsBounds
            )
        )
    }

    private func capture(
        region: ScreenCaptureRegion,
        scrollRatio: CGFloat,
        targetPID: pid_t?,
        cursorParkingPoint: CGPoint?
    ) async throws -> NSImage {
        let shouldLockCursor = targetPID != nil && cursorParkingPoint != nil
        let originalCursorPosition = CGEvent(source: nil)?.location
        let cursorDisplayIDs = shouldLockCursor ? Self.activeDisplayIDs() : []

        if let cursorParkingPoint {
            moveCursor(
                toCoreGraphicsPoint: cursorParkingPoint
            )
            CGAssociateMouseAndMouseCursorPosition(0)
            try await Task.sleep(nanoseconds: initialHoverDismissDelay)
        }
        for displayID in cursorDisplayIDs {
            CGDisplayHideCursor(displayID)
        }

        defer {
            if shouldLockCursor {
                CGAssociateMouseAndMouseCursorPosition(1)
                if let originalCursorPosition {
                    moveCursor(
                        toCoreGraphicsPoint: originalCursorPosition
                    )
                }
            }
            for displayID in cursorDisplayIDs {
                CGDisplayShowCursor(displayID)
            }
        }

        let scrollPixels = max(160, Int(region.appKitRect.height * scrollRatio))
        let estimatedOverlap = Int(region.pixelSize.height * (1 - scrollRatio))
        var frames: [NSImage] = []
        var unchangedAttempts = 0

        while frames.count < maximumFrameCount {
            try Task.checkCancellation()
            guard let image = captureService.capture(region: region) else {
                throw ScrollingCaptureError.captureUnavailable
            }

            if let previous = frames.last, Self.imagesAreEffectivelySame(previous, image) {
                unchangedAttempts += 1
                if unchangedAttempts >= 2 {
                    break
                }
            } else {
                unchangedAttempts = 0
                frames.append(image)
            }

            if frames.count >= maximumFrameCount {
                break
            }

            try await postSmoothScrollDown(
                in: region,
                pixels: scrollPixels,
                targetPID: targetPID
            )
            try await Task.sleep(nanoseconds: settleDelay)
        }

        guard frames.count > 1 else {
            throw ScrollingCaptureError.pageDidNotScroll
        }
        guard let stitched = Self.stitch(
            frames,
            estimatedOverlap: estimatedOverlap,
            maximumOutputHeight: maximumOutputHeight
        ) else {
            Self.writeDebugCaptureIfEnabled(frames, estimatedOverlap: estimatedOverlap)
            throw ScrollingCaptureError.stitchingFailed
        }
        return stitched
    }

    private static func writeDebugCaptureIfEnabled(
        _ frames: [NSImage],
        estimatedOverlap: Int
    ) {
        guard UserDefaults.standard.bool(forKey: "scrollingCaptureDebug") else { return }

        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("SnapMarkScrollingDebug", isDirectory: true)
        try? FileManager.default.removeItem(at: directory)
        try? FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true
        )

        for (index, frame) in frames.enumerated() {
            let url = directory.appendingPathComponent(
                String(format: "frame-%03d.png", index)
            )
            try? frame.pngData?.write(to: url)
        }

        let matches = frames.indices.dropFirst().map { index -> String in
            let match = bestOverlap(
                previous: frames[index - 1],
                current: frames[index],
                estimatedOverlap: estimatedOverlap
            )
            return "\(index - 1)->\(index): overlap=\(match?.pixels ?? -1) score=\(match?.score ?? -1)"
        }
        try? matches.joined(separator: "\n").write(
            to: directory.appendingPathComponent("matches.txt"),
            atomically: true,
            encoding: .utf8
        )
    }

    private func postSmoothScrollDown(
        in region: ScreenCaptureRegion,
        pixels: Int,
        targetPID: pid_t?
    ) async throws {
        let eventLocation = CGPoint(
            x: region.coreGraphicsRect.midX,
            y: region.coreGraphicsRect.midY
        )
        if targetPID == nil {
            moveCursor(toCoreGraphicsPoint: eventLocation)
        }

        // Chromium on macOS currently moves roughly 40 points for one line
        // wheel event. Keep each event to a single line so a browser cannot
        // amplify a batched delta enough to leave a gap between frames.
        let lineDelta = 1
        let estimatedPixelsPerEvent = 40
        let eventCount = max(1, Int(ceil(Double(pixels) / Double(estimatedPixelsPerEvent))))
        for _ in 0..<eventCount {
            try Task.checkCancellation()
            if targetPID != nil {
                // Down Arrow scrolls the focused browser page without moving
                // the real pointer back over page links.
                let downArrowKeyCode: CGKeyCode = 125
                let keyDown = CGEvent(
                    keyboardEventSource: nil,
                    virtualKey: downArrowKeyCode,
                    keyDown: true
                )
                let keyUp = CGEvent(
                    keyboardEventSource: nil,
                    virtualKey: downArrowKeyCode,
                    keyDown: false
                )
                // The browser is activated before capture begins. Posting
                // through HID reaches Chromium's focused renderer reliably;
                // postToPid can stop at the browser process without reaching
                // the web page.
                keyDown?.post(tap: .cghidEventTap)
                keyUp?.post(tap: .cghidEventTap)
                try await Task.sleep(nanoseconds: scrollEventDelay)
                continue
            }

            guard let event = CGEvent(
                scrollWheelEvent2Source: nil,
                units: .line,
                wheelCount: 1,
                wheel1: -Int32(lineDelta),
                wheel2: 0,
                wheel3: 0
            ) else {
                continue
            }
            event.location = eventLocation
            event.post(tap: .cghidEventTap)
            try await Task.sleep(nanoseconds: scrollEventDelay)
        }
    }

    private func moveCursor(toCoreGraphicsPoint point: CGPoint) {
        CGWarpMouseCursorPosition(point)
        CGEvent(
            mouseEventSource: nil,
            mouseType: .mouseMoved,
            mouseCursorPosition: point,
            mouseButton: .left
        )?.post(tap: .cghidEventTap)
    }

    private static func browserViewportRegion(
        for target: WindowTarget,
        browser: BrowserTarget
    ) -> ScreenCaptureRegion? {
        let refreshedBounds = target.appKitBounds
        let detectedBounds = accessibilityWebAreaBounds(for: target)
        let insets = browser.fallbackInsets
        let fallbackBounds = CGRect(
            x: refreshedBounds.minX + insets.left,
            y: refreshedBounds.minY + insets.bottom,
            width: refreshedBounds.width - insets.left - insets.right,
            height: refreshedBounds.height - insets.top - insets.bottom
        )
        let bounded = (detectedBounds ?? fallbackBounds).intersection(refreshedBounds)
        let candidate = CGRect(
            x: bounded.minX + 1,
            y: bounded.minY + 12,
            width: bounded.width - 10,
            height: bounded.height - 13
        )

        guard !candidate.isNull, candidate.width >= 80, candidate.height >= 80 else {
            return nil
        }
        return ScreenCaptureRegion(appKitRect: candidate)
    }

    private static func accessibilityWebAreaBounds(for target: WindowTarget) -> CGRect? {
        let application = AXUIElementCreateApplication(target.ownerPID)
        var queue: [AXUIElement] = [application]
        var visited = 0
        var bestBounds: CGRect?
        var bestArea: CGFloat = 0

        while !queue.isEmpty, visited < 4_000 {
            let element = queue.removeFirst()
            visited += 1

            if accessibilityStringAttribute(kAXRoleAttribute, from: element) == "AXWebArea",
               let coreGraphicsBounds = accessibilityBounds(of: element) {
                let appKitBounds = appKitBounds(
                    fromAccessibilityBounds: coreGraphicsBounds,
                    in: target
                ).intersection(target.appKitBounds)
                let area = appKitBounds.isNull ? 0 : appKitBounds.width * appKitBounds.height
                if area > bestArea {
                    bestArea = area
                    bestBounds = appKitBounds
                }
            }

            var childrenValue: CFTypeRef?
            guard AXUIElementCopyAttributeValue(
                element,
                kAXChildrenAttribute as CFString,
                &childrenValue
            ) == .success,
            let children = childrenValue as? [AXUIElement]
            else {
                continue
            }
            queue.append(contentsOf: children)
        }

        guard let bestBounds, bestArea >= 10_000 else { return nil }
        return bestBounds
    }

    private static func accessibilityStringAttribute(
        _ attribute: String,
        from element: AXUIElement
    ) -> String? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(
            element,
            attribute as CFString,
            &value
        ) == .success else {
            return nil
        }
        return value as? String
    }

    private static func accessibilityBounds(of element: AXUIElement) -> CGRect? {
        var positionValue: CFTypeRef?
        var sizeValue: CFTypeRef?
        guard AXUIElementCopyAttributeValue(
            element,
            kAXPositionAttribute as CFString,
            &positionValue
        ) == .success,
        AXUIElementCopyAttributeValue(
            element,
            kAXSizeAttribute as CFString,
            &sizeValue
        ) == .success,
        let positionValue,
        let sizeValue,
        CFGetTypeID(positionValue) == AXValueGetTypeID(),
        CFGetTypeID(sizeValue) == AXValueGetTypeID()
        else {
            return nil
        }

        var position = CGPoint.zero
        var size = CGSize.zero
        guard AXValueGetValue(positionValue as! AXValue, .cgPoint, &position),
              AXValueGetValue(sizeValue as! AXValue, .cgSize, &size)
        else {
            return nil
        }
        return CGRect(origin: position, size: size)
    }

    private static func appKitBounds(
        fromAccessibilityBounds bounds: CGRect,
        in target: WindowTarget
    ) -> CGRect {
        CGRect(
            x: target.appKitBounds.minX + bounds.minX - target.coreGraphicsBounds.minX,
            y: target.appKitBounds.maxY - (bounds.maxY - target.coreGraphicsBounds.minY),
            width: bounds.width,
            height: bounds.height
        )
    }

    private static func stitch(
        _ frames: [NSImage],
        estimatedOverlap: Int,
        maximumOutputHeight: Int
    ) -> NSImage? {
        guard !frames.isEmpty else { return nil }
        guard frames.count > 1 else { return frames.first }

        let imageSizes = frames.map(\.snapMarkPixelSize)
        let width = Int(imageSizes.map(\.width).min() ?? 0)
        guard width > 0 else { return nil }

        var segments: [(image: NSImage, sourceRect: CGRect, height: Int)] = []
        var totalHeight = 0

        for (index, image) in frames.enumerated() {
            let size = image.snapMarkPixelSize
            let cropTop: Int
            if index == 0 {
                cropTop = 0
            } else {
                guard let match = bestOverlap(
                    previous: frames[index - 1],
                    current: image,
                    estimatedOverlap: estimatedOverlap
                ), match.score <= 0.18 else {
                    return nil
                }
                cropTop = match.pixels
            }

            let height = max(1, Int(size.height) - cropTop)
            guard totalHeight + height <= maximumOutputHeight else {
                break
            }
            segments.append((
                image,
                CGRect(x: 0, y: 0, width: CGFloat(width), height: CGFloat(height)),
                height
            ))
            totalHeight += height
        }

        guard segments.count > 1, totalHeight > 0 else { return nil }
        guard let bitmap = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: width,
            pixelsHigh: totalHeight,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else {
            return nil
        }
        bitmap.size = CGSize(width: width, height: totalHeight)

        guard let context = NSGraphicsContext(bitmapImageRep: bitmap) else {
            return nil
        }

        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        context.imageInterpolation = .high
        NSColor.clear.setFill()
        CGRect(x: 0, y: 0, width: width, height: totalHeight).fill()

        var y = CGFloat(totalHeight)
        for segment in segments {
            y -= CGFloat(segment.height)
            segment.image.draw(
                in: CGRect(x: 0, y: y, width: CGFloat(width), height: CGFloat(segment.height)),
                from: segment.sourceRect,
                operation: .sourceOver,
                fraction: 1
            )
        }

        NSGraphicsContext.restoreGraphicsState()

        let stitched = NSImage(size: CGSize(width: width, height: totalHeight))
        stitched.addRepresentation(bitmap)
        return stitched
    }

    private static func imagesAreEffectivelySame(_ lhs: NSImage, _ rhs: NSImage) -> Bool {
        guard
            let lhsCG = lhs.cgImage(forProposedRect: nil, context: nil, hints: nil),
            let rhsCG = rhs.cgImage(forProposedRect: nil, context: nil, hints: nil),
            lhsCG.width == rhsCG.width,
            lhsCG.height == rhsCG.height
        else {
            return false
        }

        let lhsBitmap = NSBitmapImageRep(cgImage: lhsCG)
        let rhsBitmap = NSBitmapImageRep(cgImage: rhsCG)
        let xInset = max(8, lhsCG.width / 20)
        let yInset = max(8, lhsCG.height / 20)
        let xStep = max(10, lhsCG.width / 70)
        let yStep = max(10, lhsCG.height / 70)
        var total: CGFloat = 0
        var count: CGFloat = 0

        for y in stride(from: yInset, to: lhsCG.height - yInset, by: yStep) {
            for x in stride(from: xInset, to: lhsCG.width - xInset, by: xStep) {
                guard let left = lhsBitmap.colorAt(x: x, y: y),
                      let right = rhsBitmap.colorAt(x: x, y: y) else { continue }
                total += colorDifference(left, right)
                count += 1
            }
        }

        return count > 0 && total / count < 0.008
    }

    private static func bestOverlap(
        previous: NSImage,
        current: NSImage,
        estimatedOverlap: Int
    ) -> OverlapMatch? {
        let previousHeight = Int(previous.snapMarkPixelSize.height)
        let currentHeight = Int(current.snapMarkPixelSize.height)
        let commonHeight = min(previousHeight, currentHeight)
        guard commonHeight > 24 else { return nil }

        let minimumOverlap = max(8, min(estimatedOverlap / 3, commonHeight - 8))
        let maximumOverlap = min(
            commonHeight - 8,
            max(estimatedOverlap + commonHeight / 2, Int(CGFloat(commonHeight) * 0.92))
        )
        guard maximumOverlap >= minimumOverlap else { return nil }

        var best = OverlapMatch(
            pixels: min(maximumOverlap, max(minimumOverlap, estimatedOverlap)),
            score: .greatestFiniteMagnitude
        )
        for candidate in stride(from: minimumOverlap, through: maximumOverlap, by: 8) {
            let score = overlapScore(previous: previous, current: current, overlap: candidate)
            if isBetterOverlap(
                score: score,
                pixels: candidate,
                than: best,
                estimatedOverlap: estimatedOverlap
            ) {
                best = OverlapMatch(pixels: candidate, score: score)
            }
        }

        let refinedMinimum = max(minimumOverlap, best.pixels - 8)
        let refinedMaximum = min(maximumOverlap, best.pixels + 8)
        for candidate in refinedMinimum...refinedMaximum {
            let score = overlapScore(previous: previous, current: current, overlap: candidate)
            if isBetterOverlap(
                score: score,
                pixels: candidate,
                than: best,
                estimatedOverlap: estimatedOverlap
            ) {
                best = OverlapMatch(pixels: candidate, score: score)
            }
        }
        return best
    }

    private static func isBetterOverlap(
        score: CGFloat,
        pixels: Int,
        than best: OverlapMatch,
        estimatedOverlap: Int
    ) -> Bool {
        let ambiguityTolerance: CGFloat = 0.01
        if score + ambiguityTolerance < best.score {
            return true
        }
        guard abs(score - best.score) <= ambiguityTolerance else {
            return false
        }
        return abs(pixels - estimatedOverlap) < abs(best.pixels - estimatedOverlap)
    }

    private static func overlapScore(previous: NSImage, current: NSImage, overlap: Int) -> CGFloat {
        guard
            let previousCG = previous.cgImage(forProposedRect: nil, context: nil, hints: nil),
            let currentCG = current.cgImage(forProposedRect: nil, context: nil, hints: nil)
        else { return .greatestFiniteMagnitude }

        let width = min(previousCG.width, currentCG.width)
        let sampleStep = max(10, width / 70)
        let height = min(overlap, previousCG.height, currentCG.height)
        guard width > 0, height > 0 else { return .greatestFiniteMagnitude }

        let previousBitmap = NSBitmapImageRep(cgImage: previousCG)
        let currentBitmap = NSBitmapImageRep(cgImage: currentCG)
        let xInset = max(6, width / 30)
        var total: CGFloat = 0
        var count: CGFloat = 0

        for y in stride(from: 0, to: height, by: 14) {
            // colorAt(x:y:) follows the CG-backed bitmap's raster rows here:
            // y=0 is the visible top. Match the previous viewport's visible
            // bottom with the current viewport's visible top.
            let previousY = previousCG.height - height + y
            let currentY = y
            for x in stride(from: xInset, to: width - xInset, by: sampleStep) {
                guard let left = previousBitmap.colorAt(x: x, y: previousY),
                      let right = currentBitmap.colorAt(x: x, y: currentY) else { continue }
                total += colorDifference(left, right)
                count += 1
            }
        }

        return count > 0 ? total / count : .greatestFiniteMagnitude
    }

    private static func colorDifference(_ lhs: NSColor, _ rhs: NSColor) -> CGFloat {
        abs(lhs.redComponent - rhs.redComponent)
            + abs(lhs.greenComponent - rhs.greenComponent)
            + abs(lhs.blueComponent - rhs.blueComponent)
    }

    private static func browserTarget(for target: WindowTarget) -> BrowserTarget? {
        let bundleID = NSRunningApplication(processIdentifier: target.ownerPID)?
            .bundleIdentifier?
            .lowercased() ?? ""
        return BrowserTarget(bundleIdentifier: bundleID)
    }

    private static func intersectionArea(_ lhs: CGRect, _ rhs: CGRect) -> CGFloat {
        let intersection = lhs.intersection(rhs)
        guard !intersection.isNull else { return 0 }
        return intersection.width * intersection.height
    }

    private static func activeDisplayIDs() -> [CGDirectDisplayID] {
        var count: UInt32 = 0
        guard CGGetActiveDisplayList(0, nil, &count) == .success, count > 0 else {
            return []
        }
        var displayIDs = Array(repeating: CGDirectDisplayID(0), count: Int(count))
        guard CGGetActiveDisplayList(count, &displayIDs, &count) == .success else {
            return []
        }
        return Array(displayIDs.prefix(Int(count)))
    }

    private static func cursorParkingPoint(outside windowBounds: CGRect) -> CGPoint? {
        let displayBounds = activeDisplayIDs()
            .map(CGDisplayBounds)
            .sorted { lhs, rhs in
                intersectionArea(lhs, windowBounds) > intersectionArea(rhs, windowBounds)
            }

        for bounds in displayBounds {
            let candidates = [
                CGPoint(x: bounds.minX + 2, y: bounds.midY),
                CGPoint(x: bounds.maxX - 2, y: bounds.midY),
                CGPoint(x: bounds.midX, y: bounds.minY + 2),
                CGPoint(x: bounds.midX, y: bounds.maxY - 2)
            ]
            if let point = candidates.first(where: { !windowBounds.contains($0) }) {
                return point
            }
        }
        return nil
    }
}

private struct OverlapMatch {
    let pixels: Int
    let score: CGFloat
}

private enum BrowserTarget {
    case safari
    case chromium
    case firefox
    case arc

    init?(bundleIdentifier: String) {
        if bundleIdentifier == "com.apple.safari" || bundleIdentifier.contains("safaritechnologypreview") {
            self = .safari
        } else if [
            "com.google.chrome",
            "org.chromium.chromium",
            "com.microsoft.edgemac",
            "com.brave.browser",
            "com.operasoftware.opera",
            "com.vivaldi.vivaldi"
        ].contains(where: { bundleIdentifier.contains($0) }) {
            self = .chromium
        } else if bundleIdentifier.contains("org.mozilla.firefox") {
            self = .firefox
        } else if bundleIdentifier.contains("company.thebrowser.browser") {
            self = .arc
        } else {
            return nil
        }
    }

    var scrollRatio: CGFloat {
        0.60
    }

    var fallbackInsets: NSEdgeInsets {
        switch self {
        case .safari:
            return NSEdgeInsets(top: 54, left: 1, bottom: 1, right: 1)
        case .chromium:
            return NSEdgeInsets(top: 88, left: 1, bottom: 1, right: 1)
        case .firefox:
            return NSEdgeInsets(top: 82, left: 1, bottom: 1, right: 1)
        case .arc:
            return NSEdgeInsets(top: 54, left: 1, bottom: 1, right: 1)
        }
    }
}
