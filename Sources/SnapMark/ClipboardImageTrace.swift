import AppKit
import CryptoKit
import UniformTypeIdentifiers

@MainActor
final class ClipboardImageTrace {
    static let shared = ClipboardImageTrace()

    private struct Fingerprint {
        let captureID: String?
        let copyID: String?
        let originCaptureID: String?
    }

    private let logger: UserActionLogger
    private var latestCaptureID: String?
    private var latestCaptureKeys: Set<String> = []
    private var generation = 0
    private var captureGenerations: [String: Int] = [:]
    private var captureOrder: [String] = []
    private var fingerprints: [String: Fingerprint] = [:]
    private var fingerprintOrder: [String] = []

    init(logger: UserActionLogger = .shared) {
        self.logger = logger
    }

    var hasCaptureInSession: Bool { latestCaptureID != nil }

    func isKnownOlderImage(
        pngSHA256: String?,
        tiffSHA256: String?,
        expectedPNGSHA256: String,
        expectedTIFFSHA256: String
    ) -> Bool {
        if let pngSHA256, pngSHA256 != expectedPNGSHA256,
           let captureID = fingerprint(for: "png:" + pngSHA256)?.captureID,
           captureID != latestCaptureID {
            return true
        }
        if let tiffSHA256, tiffSHA256 != expectedTIFFSHA256,
           let captureID = fingerprint(for: "tiff:" + tiffSHA256)?.captureID,
           captureID != latestCaptureID {
            return true
        }
        return false
    }

    func recordCapture(_ image: NSImage) -> String {
        let captureID = UUID().uuidString
        latestCaptureID = captureID
        latestCaptureKeys.removeAll()
        generation += 1
        captureGenerations[captureID] = generation
        captureOrder.append(captureID)
        if captureOrder.count > 64 { captureGenerations.removeValue(forKey: captureOrder.removeFirst()) }
        var details = ["capture_id": captureID, "generation": String(generation)]
        guard let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            logger.log("capture_image_identified", category: "clipboard", result: "unavailable", details: details)
            return captureID
        }
        details["width"] = String(cgImage.width)
        details["height"] = String(cgImage.height)
        let bitmap = NSBitmapImageRep(cgImage: cgImage)
        guard let pngData = bitmap.representation(using: .png, properties: [:]) else {
            logger.log("capture_image_identified", category: "clipboard", result: "unavailable", details: details)
            return captureID
        }
        let pngHash = digest(pngData)
        details["png_sha256"] = pngHash
        latestCaptureKeys.insert("png:" + pngHash)
        remember("png:" + pngHash, captureID: captureID, copyID: nil, originCaptureID: nil)
        if let tiffData = bitmap.representation(using: .tiff, properties: [:]) {
            let tiffHash = digest(tiffData)
            details["tiff_sha256"] = tiffHash
            latestCaptureKeys.insert("tiff:" + tiffHash)
            remember("tiff:" + tiffHash, captureID: captureID, copyID: nil, originCaptureID: nil)
        }
        logger.log("capture_image_identified", category: "clipboard", result: "completed", details: details)
        return captureID
    }

    func recordWrite(pngData: Data, tiffData: Data, captureID: String?, source: String, changeCount: Int) {
        let pngHash = digest(pngData)
        let tiffHash = digest(tiffData)
        let pngKey = "png:" + pngHash
        let tiffKey = "tiff:" + tiffHash
        let knownPNG = fingerprint(for: pngKey)?.captureID
        let knownTIFF = fingerprint(for: tiffKey)?.captureID
        let inferredID = knownPNG != nil && knownTIFF != nil && knownPNG != knownTIFF ? nil : (knownPNG ?? knownTIFF)
        let originID = captureID ?? inferredID
        let copyID = UUID().uuidString
        remember(pngKey, captureID: knownPNG ?? captureID ?? inferredID, copyID: copyID, originCaptureID: originID)
        remember(tiffKey, captureID: knownTIFF ?? captureID ?? inferredID, copyID: copyID, originCaptureID: originID)
        let pngID = fingerprint(for: pngKey)?.captureID
        let tiffID = fingerprint(for: tiffKey)?.captureID
        let resolvedID = pngID == tiffID ? pngID : nil
        var details = [
            "copy_id": copyID, "capture_id": resolvedID ?? "unknown", "source": source,
            "origin_capture_id": originID ?? "unknown",
            "png_capture_id": pngID ?? "unknown", "tiff_capture_id": tiffID ?? "unknown",
            "png_sha256": pngHash, "tiff_sha256": tiffHash, "change_count": String(changeCount),
            "expected_capture_id": latestCaptureID ?? "unknown"
        ]
        if let resolvedID, let captureGeneration = captureGenerations[resolvedID] {
            details["generation"] = String(captureGeneration)
        }
        logger.log("clipboard_image_written", category: "clipboard", result: "completed", details: details)
    }

    @discardableResult
    func observePasteboard(_ pasteboard: NSPasteboard = .general, action: String, details: [String: String] = [:]) -> [String: String] {
        var observation = details
        observation["expected_capture_id"] = latestCaptureID ?? "unknown"
        observation["expected_generation"] = String(generation)
        let before = pasteboard.changeCount
        let types = pasteboard.types ?? []
        let pngData = types.contains(.png) ? pasteboard.data(forType: .png) : nil
        let tiffData = types.contains(.tiff) ? pasteboard.data(forType: .tiff) : nil
        let after = pasteboard.changeCount
        observation["change_count"] = String(after)
        observation["read_start_change_count"] = String(before)
        observation["actual_capture_id"] = "unknown"
        let pngHash = pngData.map(digest)
        let tiffHash = tiffData.map(digest)
        observation["png_sha256"] = pngHash
        observation["tiff_sha256"] = tiffHash
        let pngFingerprint = fingerprint(for: pngHash.map { "png:" + $0 })
        let tiffFingerprint = fingerprint(for: tiffHash.map { "tiff:" + $0 })
        let pngID = pngFingerprint?.captureID
        let tiffID = tiffFingerprint?.captureID
        observation["png_capture_id"] = pngID ?? "unknown"
        observation["tiff_capture_id"] = tiffID ?? "unknown"
        observation["png_origin_capture_id"] = pngFingerprint?.originCaptureID
        observation["tiff_origin_capture_id"] = tiffFingerprint?.originCaptureID
        observation["png_copy_id"] = pngFingerprint?.copyID
        observation["tiff_copy_id"] = tiffFingerprint?.copyID
        let bothFormats = types.contains(.png) && types.contains(.tiff)
        let matched = bothFormats ? (pngID == tiffID ? pngFingerprint : nil) : (pngFingerprint ?? tiffFingerprint)
        if !bothFormats || pngFingerprint?.copyID == tiffFingerprint?.copyID { observation["copy_id"] = matched?.copyID }
        if !bothFormats || pngFingerprint?.originCaptureID == tiffFingerprint?.originCaptureID { observation["origin_capture_id"] = matched?.originCaptureID }

        let classification: String
        if before != after {
            classification = "clipboard_changed_during_read"
        } else if bothFormats, let pngID, let tiffID, pngID != tiffID {
            classification = "representation_mismatch"
        } else if bothFormats, (pngID == nil) != (tiffID == nil) {
            classification = "partially_recognized_image"
        } else if let imageData = pngData ?? tiffData {
            if let bitmap = NSBitmapImageRep(data: imageData) {
                observation["width"] = String(bitmap.pixelsWide)
                observation["height"] = String(bitmap.pixelsHigh)
                // Encoded content identity is separate from the editor that initiated a copy.
                if let captureID = matched?.captureID {
                    observation["actual_capture_id"] = captureID
                    observation["generation"] = captureGenerations[captureID].map(String.init)
                    classification = captureID == latestCaptureID ? "current_capture" : "older_capture"
                } else {
                    classification = "unrecognized_image"
                }
            } else {
                classification = "unavailable"
            }
        } else if types.contains(where: { UTType($0.rawValue)?.conforms(to: .image) == true }) {
            classification = "unavailable"
        } else {
            classification = "no_image"
        }
        observation["classification"] = classification
        observation["result"] = classification
        logger.log(action, category: "clipboard", result: classification, details: observation)
        return observation
    }

    private func digest(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    private func fingerprint(for key: String?) -> Fingerprint? {
        guard let key else { return nil }
        let stored = fingerprints[key]
        if latestCaptureKeys.contains(key) {
            return Fingerprint(captureID: latestCaptureID, copyID: stored?.copyID, originCaptureID: stored?.originCaptureID)
        }
        return stored
    }

    private func remember(_ key: String, captureID: String?, copyID: String?, originCaptureID: String?) {
        fingerprintOrder.removeAll { $0 == key }
        fingerprintOrder.append(key)
        fingerprints[key] = Fingerprint(captureID: captureID, copyID: copyID, originCaptureID: originCaptureID)
        if fingerprintOrder.count > 64 { fingerprints.removeValue(forKey: fingerprintOrder.removeFirst()) }
    }
}
