import AppKit

@MainActor
enum ClipboardImageTraceSmokeTestRunner {
    static func run() -> Int32 {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("SnapMark-image-trace-\(UUID().uuidString)")
        let logger = UserActionLogger(directory: directory, isEnabled: true)
        let pasteboard = NSPasteboard.withUniqueName()
        defer {
            logger.finishSession()
            pasteboard.releaseGlobally()
            try? FileManager.default.removeItem(at: directory)
        }
        let trace = ClipboardImageTrace(logger: logger)
        guard !trace.hasCaptureInSession else { return fail("session-before-capture") }
        let red = image(red: 1, green: 0, blue: 0)
        let blue = image(red: 0, green: 0, blue: 1)
        let green = image(red: 0, green: 1, blue: 0)
        let captureX = trace.recordCapture(red)
        let captureY = trace.recordCapture(blue)
        guard captureX != captureY, trace.hasCaptureInSession else { return fail("capture-ids") }

        guard let blueData = publish(blue, to: pasteboard) else { return fail("publish-current") }
        trace.recordWrite(pngData: blueData.0, tiffData: blueData.1, captureID: captureY, source: "capture_auto", changeCount: pasteboard.changeCount)
        let current = trace.observePasteboard(pasteboard, action: "trace_test_observed")
        guard current["classification"] == "current_capture", current["actual_capture_id"] == captureY,
              current["expected_capture_id"] == captureY, current["copy_id"] != nil,
              current["width"] == "20", current["height"] == "12" else { return fail("current-image") }

        guard let redData = publish(red, to: pasteboard) else { return fail("publish-older") }
        trace.recordWrite(pngData: redData.0, tiffData: redData.1, captureID: nil, source: "history", changeCount: pasteboard.changeCount)
        let older = trace.observePasteboard(pasteboard, action: "trace_test_observed")
        guard older["result"] == "older_capture", older["actual_capture_id"] == captureX,
              older["expected_capture_id"] == captureY, older["png_sha256"] != current["png_sha256"] else { return fail("older-same-size-image") }

        guard publish(png: redData.0, tiff: redData.1, to: pasteboard) else { return fail("publish-mislabeled-older") }
        trace.recordWrite(pngData: redData.0, tiffData: redData.1, captureID: captureY, source: "capture_auto", changeCount: pasteboard.changeCount)
        let mislabeled = trace.observePasteboard(pasteboard, action: "trace_test_observed")
        guard mislabeled["result"] == "older_capture", mislabeled["actual_capture_id"] == captureX,
              mislabeled["origin_capture_id"] == captureY else { return fail("known-content-before-intended-origin") }

        guard publish(png: blueData.0, tiff: redData.1, to: pasteboard) else { return fail("publish-mixed") }
        let mixed = trace.observePasteboard(pasteboard, action: "trace_test_observed")
        guard mixed["result"] == "representation_mismatch", mixed["actual_capture_id"] == "unknown",
              mixed["png_capture_id"] == captureY, mixed["tiff_capture_id"] == captureX else { return fail("mixed-format-identities") }

        guard let editedData = publish(green, to: pasteboard) else { return fail("publish-edited") }
        trace.recordWrite(pngData: editedData.0, tiffData: editedData.1, captureID: captureY, source: "editor_selection", changeCount: pasteboard.changeCount)
        let edited = trace.observePasteboard(pasteboard, action: "trace_test_observed")
        guard edited["result"] == "current_capture", edited["actual_capture_id"] == captureY,
              edited["png_sha256"] != current["png_sha256"] else { return fail("edited-capture-association") }

        guard let unknownData = publish(image(red: 1, green: 1, blue: 0), to: pasteboard) else { return fail("publish-unknown") }
        guard trace.observePasteboard(pasteboard, action: "trace_test_observed")["result"] == "unrecognized_image" else { return fail("unknown-image") }

        guard publish(png: blueData.0, tiff: unknownData.1, to: pasteboard) else { return fail("publish-partial") }
        let partial = trace.observePasteboard(pasteboard, action: "trace_test_observed")
        guard partial["result"] == "partially_recognized_image", partial["actual_capture_id"] == "unknown",
              partial["png_capture_id"] == captureY, partial["tiff_capture_id"] == "unknown" else { return fail("partial-format-identity") }
        guard publish(png: unknownData.0, tiff: redData.1, to: pasteboard),
              trace.observePasteboard(pasteboard, action: "trace_test_observed")["result"] == "partially_recognized_image" else { return fail("partial-format-reversed") }

        pasteboard.clearContents()
        pasteboard.setString("synthetic private clipboard body", forType: .string)
        guard trace.observePasteboard(pasteboard, action: "trace_test_observed")["result"] == "no_image" else { return fail("text-is-not-image") }

        let tiffOnly = NSPasteboardItem()
        tiffOnly.setData(redData.1, forType: .tiff)
        pasteboard.clearContents()
        guard pasteboard.writeObjects([tiffOnly]) else { return fail("publish-tiff-only") }
        let fallback = trace.observePasteboard(pasteboard, action: "trace_test_observed")
        guard fallback["result"] == "older_capture", fallback["actual_capture_id"] == captureX else { return fail("tiff-fallback") }

        let identicalCapture = trace.recordCapture(red)
        let identical = trace.observePasteboard(pasteboard, action: "trace_test_observed")
        guard identical["result"] == "current_capture", identical["actual_capture_id"] == identicalCapture else { return fail("identical-bytes-latest-capture") }

        guard publish(png: redData.0, tiff: redData.1, to: pasteboard) else { return fail("publish-identical-old-editor") }
        trace.recordWrite(pngData: redData.0, tiffData: redData.1, captureID: captureX, source: "old_editor", changeCount: pasteboard.changeCount)
        let oldEditor = trace.observePasteboard(pasteboard, action: "trace_test_observed")
        guard oldEditor["result"] == "current_capture", oldEditor["actual_capture_id"] == identicalCapture,
              oldEditor["origin_capture_id"] == captureX else { return fail("identical-content-distinct-origin") }

        let missingCapture = trace.recordCapture(NSImage(size: .zero))
        pasteboard.clearContents()
        let missing = trace.observePasteboard(pasteboard, action: "trace_test_observed")
        guard missing["result"] == "no_image", missing["expected_capture_id"] == missingCapture else { return fail("failed-capture-remains-expected") }

        let corrupt = NSPasteboardItem()
        corrupt.setData(Data(), forType: .png)
        guard pasteboard.writeObjects([corrupt]),
              trace.observePasteboard(pasteboard, action: "trace_test_observed")["result"] == "unavailable" else { return fail("unavailable-image") }

        logger.finishSession()
        do {
            let lines = try logger.createdLogFiles.flatMap { try String(contentsOf: $0).split(separator: "\n").map(String.init) }
            guard !lines.isEmpty, !lines.joined().contains("synthetic private clipboard body") else { return fail("log-content-privacy") }
            let events = try lines.map { try JSONSerialization.jsonObject(with: Data($0.utf8)) as! [String: Any] }
            let actions = events.compactMap { $0["action"] as? String }
            guard actions.contains("capture_image_identified"), actions.contains("clipboard_image_written"), actions.contains("trace_test_observed") else { return fail("log-actions") }
            guard events.contains(where: { $0["result"] as? String == "older_capture" }),
                  events.contains(where: { $0["action"] as? String == "capture_image_identified" && $0["result"] as? String == "unavailable" }) else { return fail("log-classifications") }
        } catch {
            return fail("log-json: \(error)")
        }
        print("clipboard-image-trace-smoke-ok current=Y older=X edited=Y mixed=detected partial=detected identical-origin=separate")
        return 0
    }

    private static func publish(_ image: NSImage, to pasteboard: NSPasteboard) -> (Data, Data)? {
        guard let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        let bitmap = NSBitmapImageRep(cgImage: cgImage)
        guard let png = bitmap.representation(using: .png, properties: [:]),
              let tiff = bitmap.representation(using: .tiff, properties: [:]) else { return nil }
        guard publish(png: png, tiff: tiff, to: pasteboard) else { return nil }
        return (png, tiff)
    }

    private static func publish(png: Data, tiff: Data, to pasteboard: NSPasteboard) -> Bool {
        let item = NSPasteboardItem()
        guard item.setData(png, forType: .png), item.setData(tiff, forType: .tiff) else { return false }
        pasteboard.clearContents()
        return pasteboard.writeObjects([item])
    }

    private static func image(red: CGFloat, green: CGFloat, blue: CGFloat) -> NSImage {
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 20, pixelsHigh: 12,
                                      bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                      isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        var pixel = [Int(red * 255), Int(green * 255), Int(blue * 255), 255]
        for y in 0..<12 {
            for x in 0..<20 { bitmap.setPixel(&pixel, atX: x, y: y) }
        }
        let image = NSImage(size: NSSize(width: 20, height: 12))
        image.addRepresentation(bitmap)
        return image
    }

    private static func fail(_ reason: String) -> Int32 {
        fputs("clipboard-image-trace-smoke-failed \(reason)\n", stderr)
        return 1
    }
}
