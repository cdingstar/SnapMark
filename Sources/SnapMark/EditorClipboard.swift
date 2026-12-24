import AppKit
import CryptoKit

enum EditorPasteResult {
    case pasted(CGRect)
    case skippedFullImage
    case noImage
    case imageTooLarge
}

@MainActor
enum EditorClipboard {
    nonisolated static let defaultRollbackCheckDelays: [TimeInterval] = [0.04, 0.09, 0.16, 0.26, 0.40]

    private struct PasteboardContentFingerprint: Equatable {
        let pngSHA256: String?
        let tiffSHA256: String?
        let fileURLSHA256: String?
        let stringSHA256: String?

        var isEmpty: Bool {
            pngSHA256 == nil && tiffSHA256 == nil && fileURLSHA256 == nil && stringSHA256 == nil
        }

        static func capture(from pasteboard: NSPasteboard) -> PasteboardContentFingerprint {
            let types = pasteboard.types ?? []
            let png = types.contains(.png) ? pasteboard.data(forType: .png).map(sha256) : nil
            let tiff = types.contains(.tiff) ? pasteboard.data(forType: .tiff).map(sha256) : nil
            let fileURL = types.contains(.fileURL) ? pasteboard.data(forType: .fileURL).map(sha256) : nil
            let string = types.contains(.string) ? pasteboard.data(forType: .string).map(sha256) : nil
            return PasteboardContentFingerprint(
                pngSHA256: png,
                tiffSHA256: tiff,
                fileURLSHA256: fileURL,
                stringSHA256: string
            )
        }

        static func sha256(_ data: Data) -> String {
            SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        }
    }

    private static var lastGeneralWriteChangeCount: Int?
    private static var rollbackGuardGenerations: [NSPasteboard.Name: UInt64] = [:]
    private static var rollbackGuardWorkItems: [NSPasteboard.Name: [DispatchWorkItem]] = [:]

    @discardableResult
    static func write(
        _ image: NSImage,
        to pasteboard: NSPasteboard = .general,
        captureID: String? = nil,
        source: String = "editor",
        recoverImmediateRollback: Bool = false,
        rollbackCheckDelays: [TimeInterval] = EditorClipboard.defaultRollbackCheckDelays
    ) -> Bool {
        cancelRollbackGuard(for: pasteboard.name)
        func failed(_ stage: String) -> Bool {
            UserActionLogger.shared.log("image_clipboard_write_failed", category: "clipboard", result: "failed", details: [
                "stage": stage, "capture_id": captureID ?? "unknown", "source": source
            ])
            return false
        }
        guard let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return failed("image_conversion") }
        let bitmap = NSBitmapImageRep(cgImage: cgImage)
        guard
            let pngData = bitmap.representation(using: .png, properties: [:]),
            let tiffData = bitmap.representation(using: .tiff, properties: [:])
        else { return failed("image_encoding") }

        let beforeFingerprint = recoverImmediateRollback ? PasteboardContentFingerprint.capture(from: pasteboard) : nil

        // Publish both formats from the same snapshot for clients with different image preferences.
        guard let changeCount = publishVerified(pngData: pngData, tiffData: tiffData, to: pasteboard, onFailure: failed) else {
            return false
        }
        if pasteboard.name == NSPasteboard.general.name {
            lastGeneralWriteChangeCount = changeCount
            UserActionLogger.shared.log("image_clipboard_verified", category: "clipboard", result: "completed", details: [
                "change_count": String(changeCount),
                "width": String(cgImage.width), "height": String(cgImage.height)
            ])
            ClipboardImageTrace.shared.recordWrite(pngData: pngData, tiffData: tiffData,
                                                  captureID: captureID, source: source, changeCount: changeCount)
        }

        if recoverImmediateRollback, let beforeFingerprint {
            let writtenPNGHash = PasteboardContentFingerprint.sha256(pngData)
            let writtenTIFFHash = PasteboardContentFingerprint.sha256(tiffData)
            let writtenFingerprint = PasteboardContentFingerprint(
                pngSHA256: writtenPNGHash,
                tiffSHA256: writtenTIFFHash,
                fileURLSHA256: nil,
                stringSHA256: nil
            )
            let canDetectOlderCapture = pasteboard.name == NSPasteboard.general.name && ClipboardImageTrace.shared.hasCaptureInSession
            if (!beforeFingerprint.isEmpty && beforeFingerprint != writtenFingerprint) || canDetectOlderCapture {
                armRollbackGuard(
                    pasteboard: pasteboard,
                    pngData: pngData,
                    tiffData: tiffData,
                    writtenChangeCount: changeCount,
                    beforeFingerprint: beforeFingerprint,
                    writtenFingerprint: writtenFingerprint,
                    captureID: captureID,
                    source: source,
                    delays: rollbackCheckDelays
                )
            }
        }
        return true
    }

    static func cancelPendingRollbackRecovery(for pasteboard: NSPasteboard = .general) {
        cancelRollbackGuard(for: pasteboard.name)
    }

    private static func publishVerified(
        pngData: Data,
        tiffData: Data,
        to pasteboard: NSPasteboard,
        onFailure: (String) -> Bool
    ) -> Int? {
        let item = NSPasteboardItem()
        guard item.setData(pngData, forType: .png), item.setData(tiffData, forType: .tiff) else {
            _ = onFailure("item_data")
            return nil
        }
        pasteboard.clearContents()
        guard pasteboard.writeObjects([item]) else {
            _ = onFailure("pasteboard_write")
            return nil
        }
        let changeCount = pasteboard.changeCount
        guard pasteboard.data(forType: .png) == pngData,
              pasteboard.data(forType: .tiff) == tiffData,
              pasteboard.changeCount == changeCount else {
            _ = onFailure("readback_or_ownership_changed")
            return nil
        }
        return changeCount
    }

    private static func cancelRollbackGuard(for pasteboardName: NSPasteboard.Name) {
        rollbackGuardGenerations[pasteboardName, default: 0] &+= 1
        rollbackGuardWorkItems.removeValue(forKey: pasteboardName)?.forEach { $0.cancel() }
    }

    private static func armRollbackGuard(
        pasteboard: NSPasteboard,
        pngData: Data,
        tiffData: Data,
        writtenChangeCount: Int,
        beforeFingerprint: PasteboardContentFingerprint,
        writtenFingerprint: PasteboardContentFingerprint,
        captureID: String?,
        source: String,
        delays: [TimeInterval]
    ) {
        let pasteboardName = pasteboard.name
        let generation = rollbackGuardGenerations[pasteboardName, default: 0]
        let armedAt = ProcessInfo.processInfo.systemUptime
        var workItems: [DispatchWorkItem] = []

        for delay in delays where delay > 0 {
            let workItem = DispatchWorkItem {
                MainActor.assumeIsolated {
                    guard rollbackGuardGenerations[pasteboardName] == generation else { return }
                    let observedChangeCount = pasteboard.changeCount
                    guard observedChangeCount != writtenChangeCount else { return }

                    // A single change ends this guard window regardless of outcome to avoid fighting external apps.
                    cancelRollbackGuard(for: pasteboardName)

                    let currentFingerprint = PasteboardContentFingerprint.capture(from: pasteboard)
                    guard currentFingerprint != writtenFingerprint else { return }

                    let matchedBy: String?
                    if matchesRollback(current: currentFingerprint, before: beforeFingerprint, written: writtenFingerprint) {
                        matchedBy = "pre_write_snapshot"
                    } else if pasteboardName == NSPasteboard.general.name,
                              let expectedPNG = writtenFingerprint.pngSHA256,
                              let expectedTIFF = writtenFingerprint.tiffSHA256,
                              ClipboardImageTrace.shared.isKnownOlderImage(
                                  pngSHA256: currentFingerprint.pngSHA256,
                                  tiffSHA256: currentFingerprint.tiffSHA256,
                                  expectedPNGSHA256: expectedPNG,
                                  expectedTIFFSHA256: expectedTIFF
                              ) {
                        matchedBy = "older_capture"
                    } else {
                        matchedBy = nil
                    }

                    guard let matchedBy else { return }

                    let elapsedMs = Int(((ProcessInfo.processInfo.systemUptime - armedAt) * 1000).rounded())
                    var failedStage: String?
                    if let recoveredChangeCount = publishVerified(
                        pngData: pngData,
                        tiffData: tiffData,
                        to: pasteboard,
                        onFailure: { stage in
                            failedStage = stage
                            return false
                        }
                    ) {
                        if pasteboardName == NSPasteboard.general.name {
                            lastGeneralWriteChangeCount = recoveredChangeCount
                            ClipboardImageTrace.shared.recordWrite(
                                pngData: pngData,
                                tiffData: tiffData,
                                captureID: captureID,
                                source: "\(source)_rollback_recovery",
                                changeCount: recoveredChangeCount
                            )
                            UserActionLogger.shared.log(
                                "clipboard_rollback_recovered",
                                category: "clipboard",
                                result: "completed",
                                details: [
                                    "capture_id": captureID ?? "unknown",
                                    "source": source,
                                    "matched_by": matchedBy,
                                    "written_change_count": String(writtenChangeCount),
                                    "rollback_change_count": String(observedChangeCount),
                                    "recovered_change_count": String(recoveredChangeCount),
                                    "elapsed_ms": String(elapsedMs)
                                ]
                            )
                        }
                    } else if pasteboardName == NSPasteboard.general.name {
                        UserActionLogger.shared.log(
                            "clipboard_rollback_recovery_failed",
                            category: "clipboard",
                            result: "failed",
                            details: [
                                "capture_id": captureID ?? "unknown",
                                "source": source,
                                "matched_by": matchedBy,
                                "stage": failedStage ?? "unknown",
                                "written_change_count": String(writtenChangeCount),
                                "rollback_change_count": String(observedChangeCount),
                                "elapsed_ms": String(elapsedMs)
                            ]
                        )
                    }
                }
            }
            workItems.append(workItem)
            DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: workItem)
        }

        if !workItems.isEmpty {
            rollbackGuardWorkItems[pasteboardName] = workItems
        }
    }

    private static func matchesRollback(
        current: PasteboardContentFingerprint,
        before: PasteboardContentFingerprint,
        written: PasteboardContentFingerprint
    ) -> Bool {
        guard !before.isEmpty, current != written else { return false }
        if let beforePNG = before.pngSHA256, beforePNG != written.pngSHA256, current.pngSHA256 == beforePNG {
            return true
        }
        if let beforeTIFF = before.tiffSHA256, beforeTIFF != written.tiffSHA256, current.tiffSHA256 == beforeTIFF {
            return true
        }
        if before.pngSHA256 == nil, before.tiffSHA256 == nil {
            if let beforeFileURL = before.fileURLSHA256,
               current.pngSHA256 == nil, current.tiffSHA256 == nil,
               current.fileURLSHA256 == beforeFileURL {
                return true
            }
            if let beforeString = before.stringSHA256,
               current.pngSHA256 == nil, current.tiffSHA256 == nil,
               current.stringSHA256 == beforeString {
                return true
            }
        }
        return false
    }

    static func logStateAfterEditorClose(captureID: String? = nil) {
        guard let lastGeneralWriteChangeCount else { return }
        let currentChangeCount = NSPasteboard.general.changeCount
        ClipboardImageTrace.shared.observePasteboard(action: "clipboard_after_editor_close", details: [
            "closed_capture_id": captureID ?? "unknown",
            "last_image_change_count": String(lastGeneralWriteChangeCount),
            "current_change_count": String(currentChangeCount),
            "changed_since_image_copy": String(currentChangeCount != lastGeneralWriteChangeCount)
        ])
    }

    static func readImage(from pasteboard: NSPasteboard = .general) -> NSImage? {
        if let pngData = pasteboard.data(forType: .png), let image = NSImage(data: pngData) {
            return image
        }
        if let tiffData = pasteboard.data(forType: .tiff), let image = NSImage(data: tiffData) {
            return image
        }
        return NSImage(pasteboard: pasteboard)
    }
}
