import AppKit

@MainActor
enum ClipboardRollbackRecoverySmokeTestRunner {
    private static let testDelays: [TimeInterval] = [0.04, 0.09, 0.16]

    static func run() -> Int32 {
        let pasteboard = NSPasteboard.withUniqueName()
        defer {
            EditorClipboard.cancelPendingRollbackRecovery(for: pasteboard)
            pasteboard.releaseGlobally()
        }

        let imageA = makeImage(width: 24, height: 16, channel: 0) // red
        let imageB = makeImage(width: 24, height: 16, channel: 2) // blue
        let imageC = makeImage(width: 20, height: 14, channel: 1) // green
        guard let dataA = encode(imageA), let dataC = encode(imageC) else {
            return fail("encode-fixtures")
        }

        // 1. Image rollback (Doubao/PopClip restoring previous image ~20ms after capture write) is recovered once.
        guard publish(png: dataA.png, tiff: dataA.tiff, to: pasteboard) else { return fail("seed-image-a") }
        guard EditorClipboard.write(imageB, to: pasteboard, source: "capture", recoverImmediateRollback: true, rollbackCheckDelays: testDelays) else {
            return fail("write-image-b")
        }
        let changeAfterWriteB = pasteboard.changeCount
        pump(0.02)
        guard publish(png: dataA.png, tiff: dataA.tiff, to: pasteboard) else { return fail("simulate-image-rollback") }
        let changeAfterRollbackA = pasteboard.changeCount
        guard changeAfterRollbackA > changeAfterWriteB else { return fail("rollback-change-count") }
        pump(0.10)
        guard pasteboard.changeCount > changeAfterRollbackA, matchesPasteboardImage(pasteboard, width: 24, height: 16, channel: 2) else {
            return fail("image-rollback-not-recovered")
        }

        // 1b. Bounded single recovery: a second external write of imageA must not cause an infinite fight loop.
        guard publish(png: dataA.png, tiff: dataA.tiff, to: pasteboard) else { return fail("second-write-image-a") }
        let changeAfterSecondA = pasteboard.changeCount
        pump(0.20)
        guard pasteboard.changeCount == changeAfterSecondA, matchesPasteboardImage(pasteboard, width: 24, height: 16, channel: 0) else {
            return fail("recovery-not-bounded")
        }

        // 2. Pre-capture plain text rolled back immediately after capture write is recovered to the new image.
        let priorText = "prior clipboard text before screenshot"
        guard publishText(priorText, to: pasteboard) else { return fail("seed-prior-text") }
        guard EditorClipboard.write(imageB, to: pasteboard, source: "capture", recoverImmediateRollback: true, rollbackCheckDelays: testDelays) else {
            return fail("write-image-b-over-text")
        }
        pump(0.02)
        guard publishText(priorText, to: pasteboard) else { return fail("simulate-text-rollback") }
        pump(0.10)
        guard pasteboard.string(forType: .string) == nil, matchesPasteboardImage(pasteboard, width: 24, height: 16, channel: 2) else {
            return fail("text-rollback-not-recovered")
        }

        // 3. Genuine external new text copied right after capture MUST NOT be overwritten.
        guard publish(png: dataA.png, tiff: dataA.tiff, to: pasteboard) else { return fail("seed-before-external-text") }
        guard EditorClipboard.write(imageB, to: pasteboard, source: "capture", recoverImmediateRollback: true, rollbackCheckDelays: testDelays) else {
            return fail("write-before-external-text")
        }
        pump(0.02)
        let newExternalText = "user intentionally copied new text"
        guard publishText(newExternalText, to: pasteboard) else { return fail("write-external-text") }
        let changeAfterExternalText = pasteboard.changeCount
        pump(0.22)
        guard pasteboard.changeCount == changeAfterExternalText,
              pasteboard.string(forType: .string) == newExternalText,
              pasteboard.data(forType: .png) == nil else {
            return fail("overwrote-external-text")
        }

        // 4. Genuine external new image copied right after capture MUST NOT be overwritten.
        guard publish(png: dataA.png, tiff: dataA.tiff, to: pasteboard) else { return fail("seed-before-external-image") }
        guard EditorClipboard.write(imageB, to: pasteboard, source: "capture", recoverImmediateRollback: true, rollbackCheckDelays: testDelays) else {
            return fail("write-before-external-image")
        }
        pump(0.02)
        guard publish(png: dataC.png, tiff: dataC.tiff, to: pasteboard) else { return fail("write-external-image-c") }
        let changeAfterExternalImage = pasteboard.changeCount
        pump(0.22)
        guard pasteboard.changeCount == changeAfterExternalImage,
              matchesPasteboardImage(pasteboard, width: 20, height: 14, channel: 1) else {
            return fail("overwrote-external-image")
        }

        // 5. A newer write cancels the previous rollback guard so the stale guard never resurrects imageB.
        guard publish(png: dataA.png, tiff: dataA.tiff, to: pasteboard) else { return fail("seed-cancel-test") }
        guard EditorClipboard.write(imageB, to: pasteboard, source: "capture", recoverImmediateRollback: true, rollbackCheckDelays: testDelays) else {
            return fail("write-b-cancel-test")
        }
        guard EditorClipboard.write(imageC, to: pasteboard, source: "capture", recoverImmediateRollback: true, rollbackCheckDelays: testDelays) else {
            return fail("write-c-cancel-test")
        }
        pump(0.02)
        guard publish(png: dataA.png, tiff: dataA.tiff, to: pasteboard) else { return fail("write-a-after-c") }
        let changeAfterAAfterC = pasteboard.changeCount
        pump(0.22)
        guard pasteboard.changeCount == changeAfterAAfterC,
              matchesPasteboardImage(pasteboard, width: 24, height: 16, channel: 0) else {
            return fail("stale-guard-resurrected-previous-image")
        }

        // 6. Uninterrupted write performs zero extra writes and preserves exact changeCount.
        guard publish(png: dataA.png, tiff: dataA.tiff, to: pasteboard) else { return fail("seed-clean-write") }
        guard EditorClipboard.write(imageB, to: pasteboard, source: "capture", recoverImmediateRollback: true, rollbackCheckDelays: testDelays) else {
            return fail("write-clean")
        }
        let cleanChangeCount = pasteboard.changeCount
        pump(0.22)
        guard pasteboard.changeCount == cleanChangeCount,
              matchesPasteboardImage(pasteboard, width: 24, height: 16, channel: 2) else {
            return fail("uninterrupted-write-churned-clipboard")
        }

        print("clipboard-rollback-recovery-smoke-ok image-rollback=recovered text-rollback=recovered external-text=preserved external-image=preserved bounded=1 cancel=ok clean=unchanged")
        return 0
    }

    private static func pump(_ seconds: TimeInterval) {
        RunLoop.main.run(until: Date().addingTimeInterval(seconds))
    }

    private static func encode(_ image: NSImage) -> (png: Data, tiff: Data)? {
        guard let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        let bitmap = NSBitmapImageRep(cgImage: cgImage)
        guard let png = bitmap.representation(using: .png, properties: [:]),
              let tiff = bitmap.representation(using: .tiff, properties: [:]) else { return nil }
        return (png, tiff)
    }

    private static func publish(png: Data, tiff: Data, to pasteboard: NSPasteboard) -> Bool {
        let item = NSPasteboardItem()
        guard item.setData(png, forType: .png), item.setData(tiff, forType: .tiff) else { return false }
        pasteboard.clearContents()
        return pasteboard.writeObjects([item])
    }

    private static func publishText(_ text: String, to pasteboard: NSPasteboard) -> Bool {
        let item = NSPasteboardItem()
        guard item.setString(text, forType: .string) else { return false }
        pasteboard.clearContents()
        return pasteboard.writeObjects([item])
    }

    private static func makeImage(width: Int, height: Int, channel: Int) -> NSImage {
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        for offset in stride(from: 0, to: pixels.count, by: 4) {
            pixels[offset + channel] = 255
            pixels[offset + 3] = 255
        }
        let cgImage = CGImage(
            width: width,
            height: height,
            bitsPerComponent: 8,
            bitsPerPixel: 32,
            bytesPerRow: width * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue),
            provider: CGDataProvider(data: Data(pixels) as CFData)!,
            decode: nil,
            shouldInterpolate: false,
            intent: .defaultIntent
        )!
        return NSImage(cgImage: cgImage, size: CGSize(width: width, height: height))
    }

    private static func matchesPasteboardImage(_ pasteboard: NSPasteboard, width: Int, height: Int, channel: Int) -> Bool {
        for type in [NSPasteboard.PasteboardType.png, .tiff] {
            guard let data = pasteboard.data(forType: type),
                  let bitmap = NSBitmapImageRep(data: data),
                  let cgImage = bitmap.cgImage,
                  matches(cgImage, width: width, height: height, channel: channel) else {
                return false
            }
        }
        guard let native = NSImage(pasteboard: pasteboard),
              let cgImage = native.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            return false
        }
        return matches(cgImage, width: width, height: height, channel: channel)
    }

    private static func matches(_ image: CGImage, width: Int, height: Int, channel: Int) -> Bool {
        guard image.width == width, image.height == height else { return false }
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let rendered = pixels.withUnsafeMutableBytes { bytes -> Bool in
            guard let context = CGContext(
                data: bytes.baseAddress,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: width * 4,
                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
            ) else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard rendered else { return false }
        for offset in stride(from: 0, to: pixels.count, by: 4) {
            for idx in 0..<4 {
                let expected = idx == channel || idx == 3 ? 255 : 0
                if abs(Int(pixels[offset + idx]) - expected) > 1 { return false }
            }
        }
        return true
    }

    private static func fail(_ reason: String) -> Int32 {
        fputs("clipboard-rollback-recovery-smoke-failed \(reason)\n", stderr)
        return 1
    }
}
