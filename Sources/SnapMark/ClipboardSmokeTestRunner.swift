import AppKit

@MainActor
enum ClipboardSmokeTestRunner {
    static func run() -> Int32 {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }

        let staleItem = NSPasteboardItem()
        staleItem.setString("old clipboard text", forType: .string)
        staleItem.setString("file:///tmp/SnapMark-old-capture.png", forType: .fileURL)
        guard pasteboard.writeObjects([staleItem]) else { return fail("seed-stale-item") }

        let captures: [(Int, Int, Int, CGFloat, Int)] = [
            (24, 16, 0, 1, 255), (24, 16, 2, 1, 255), (17, 11, 1, 1, 255), (32, 20, 0, 2, 128)
        ]
        for (index, capture) in captures.enumerated() {
            let (width, height, colorChannel, scale, alpha) = capture
            let previousChangeCount = pasteboard.changeCount
            let wrote = autoreleasepool {
                let image = makeImage(width: width, height: height, colorChannel: colorChannel, scale: scale, alpha: alpha)
                guard let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil),
                      matches(NSBitmapImageRep(cgImage: cgImage), width: width, height: height, colorChannel: colorChannel, alpha: alpha) else {
                    return false
                }
                return EditorClipboard.write(image, to: pasteboard)
            }
            guard wrote, pasteboard.changeCount > previousChangeCount else {
                return fail("capture-\(index)-write-or-change-count")
            }
            guard let items = pasteboard.pasteboardItems, items.count == 1,
                  items[0].types.contains(.png), items[0].types.contains(.tiff),
                  pasteboard.string(forType: .string) == nil,
                  pasteboard.string(forType: .fileURL) == nil else {
                return fail("capture-\(index)-representations-or-stale-item")
            }

            let writtenChangeCount = pasteboard.changeCount
            for _ in 0..<2 {
                for type in [NSPasteboard.PasteboardType.png, .tiff] {
                    guard let data = pasteboard.data(forType: type),
                          let bitmap = NSBitmapImageRep(data: data),
                          matches(bitmap, width: width, height: height, colorChannel: colorChannel, alpha: alpha) else {
                        return fail("capture-\(index)-stale-\(type.rawValue)")
                    }
                }
                guard let image = NSImage(pasteboard: pasteboard),
                      let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil),
                      matches(NSBitmapImageRep(cgImage: cgImage), width: width, height: height, colorChannel: colorChannel, alpha: alpha),
                      pasteboard.changeCount == writtenChangeCount else {
                    return fail("capture-\(index)-native-image-or-changing-snapshot")
                }
            }
        }

        let previousChangeCount = pasteboard.changeCount
        let previousPNG = pasteboard.data(forType: .png)
        let previousTIFF = pasteboard.data(forType: .tiff)
        guard !EditorClipboard.write(NSImage(size: .zero), to: pasteboard),
              pasteboard.changeCount == previousChangeCount,
              pasteboard.data(forType: .png) == previousPNG,
              pasteboard.data(forType: .tiff) == previousTIFF else {
            return fail("failed-copy-modified-clipboard")
        }

        print("clipboard-smoke-ok captures=4 png=tiff=native latest-image stale-types=cleared retina=2x alpha=128 failed-copy=preserved")
        return 0
    }

    private static func makeImage(width: Int, height: Int, colorChannel: Int, scale: CGFloat, alpha: Int) -> NSImage {
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        for offset in stride(from: 0, to: pixels.count, by: 4) {
            pixels[offset + colorChannel] = 255
            pixels[offset + 3] = UInt8(alpha)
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
        return NSImage(cgImage: cgImage, size: CGSize(width: CGFloat(width) / scale, height: CGFloat(height) / scale))
    }

    private static func matches(_ bitmap: NSBitmapImageRep, width: Int, height: Int, colorChannel: Int, alpha: Int) -> Bool {
        guard bitmap.pixelsWide == width, bitmap.pixelsHigh == height else {
            fputs("clipboard-pixel-size actual=\(bitmap.pixelsWide)x\(bitmap.pixelsHigh) expected=\(width)x\(height)\n", stderr)
            return false
        }
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let rendered = pixels.withUnsafeMutableBytes { bytes -> Bool in
            guard let cgImage = bitmap.cgImage,
                  let context = CGContext(
                    data: bytes.baseAddress,
                    width: width,
                    height: height,
                    bitsPerComponent: 8,
                    bytesPerRow: width * 4,
                    space: CGColorSpace(name: CGColorSpace.sRGB)!,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
                  ) else { return false }
            context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard rendered else { return false }
        for offset in stride(from: 0, to: pixels.count, by: 4) {
            for channel in 0..<4 {
                let expected = channel == colorChannel || channel == 3 ? alpha : 0
                guard abs(Int(pixels[offset + channel]) - expected) <= 1 else {
                    fputs("clipboard-pixel actual=\(Array(pixels[offset..<offset + 4])) expected-channel=\(colorChannel) alpha=\(alpha)\n", stderr)
                    return false
                }
            }
        }
        return true
    }

    private static func fail(_ reason: String) -> Int32 {
        fputs("clipboard-smoke-failed \(reason)\n", stderr)
        return 1
    }
}
