import AppKit
import CoreGraphics

final class ScrollingCaptureService {
    private let captureService: ScreenCaptureService
    private let maximumFrameCount = 8
    private let scrollRatio: CGFloat = 0.74
    private let settleDelay: UInt64 = 480_000_000

    init(captureService: ScreenCaptureService) {
        self.captureService = captureService
    }

    func capture(region: ScreenCaptureRegion) async -> NSImage? {
        guard region.isCapturable else { return nil }

        var frames: [NSImage] = []
        let scrollPixels = max(120, Int(region.appKitRect.height * scrollRatio))
        let overlapPixels = Int(region.pixelSize.height * (1 - scrollRatio))

        for index in 0..<maximumFrameCount {
            guard let image = captureService.capture(region: region) else { break }
            if frames.last.flatMap({ Self.imagesAreEffectivelySame($0, image) }) == true {
                break
            }
            frames.append(image)

            guard index < maximumFrameCount - 1 else { break }
            postScrollDown(in: region.appKitRect, pixels: scrollPixels)
            try? await Task.sleep(nanoseconds: settleDelay)
        }

        return Self.stitch(frames, overlapPixels: overlapPixels)
    }

    private func postScrollDown(in appKitRect: CGRect, pixels: Int) {
        moveCursor(to: CGPoint(x: appKitRect.midX, y: appKitRect.midY), in: appKitRect)
        CGEvent(
            scrollWheelEvent2Source: nil,
            units: .pixel,
            wheelCount: 1,
            wheel1: -Int32(pixels),
            wheel2: 0,
            wheel3: 0
        )?.post(tap: .cghidEventTap)
    }

    private func moveCursor(to point: CGPoint, in rect: CGRect) {
        guard let screen = NSScreen.screens.max(by: { lhs, rhs in
            Self.intersectionArea(lhs.frame, rect) < Self.intersectionArea(rhs.frame, rect)
        }) else { return }

        let coreGraphicsPoint = ScreenCaptureRegion.coreGraphicsPoint(from: point, on: screen)
        CGEvent(
            mouseEventSource: nil,
            mouseType: .mouseMoved,
            mouseCursorPosition: coreGraphicsPoint,
            mouseButton: .left
        )?.post(tap: .cghidEventTap)
    }

    private static func stitch(_ frames: [NSImage], overlapPixels: Int) -> NSImage? {
        guard !frames.isEmpty else { return nil }
        guard frames.count > 1 else { return frames.first }

        let imageSizes = frames.map(\.snapMarkPixelSize)
        let width = Int(imageSizes.map(\.width).min() ?? 0)
        guard width > 0 else { return nil }

        let segments: [(image: NSImage, sourceRect: CGRect, height: Int)] = frames.enumerated().compactMap { index, image in
            let size = image.snapMarkPixelSize
            let cropTop = index == 0 ? 0 : min(max(0, overlapPixels), max(0, Int(size.height) - 1))
            let height = max(1, Int(size.height) - cropTop)
            return (
                image,
                CGRect(x: 0, y: 0, width: CGFloat(width), height: CGFloat(height)),
                height
            )
        }

        let totalHeight = segments.reduce(0) { $0 + $1.height }
        guard totalHeight > 0 else { return nil }

        let stitched = NSImage(size: CGSize(width: width, height: totalHeight))
        stitched.lockFocus()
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

        stitched.unlockFocus()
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

        return lhs.tiffRepresentation == rhs.tiffRepresentation
    }

    private static func intersectionArea(_ lhs: CGRect, _ rhs: CGRect) -> CGFloat {
        let intersection = lhs.intersection(rhs)
        guard !intersection.isNull else { return 0 }
        return intersection.width * intersection.height
    }
}
