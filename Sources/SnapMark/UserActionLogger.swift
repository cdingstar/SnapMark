import Foundation

/// A per-launch JSON Lines audit log for user-visible SnapMark actions.
///
/// Callers must only provide bounded, non-sensitive metadata. In particular, do
/// not log OCR/text annotation contents, clipboard contents, image pixels, full
/// file paths, or raw key strokes.
/// Opaque capture/copy IDs and image SHA-256 fingerprints are allowed for image identity diagnostics.
final class UserActionLogger {
    static let defaultMaximumFileBytes = 8 * 1024 * 1024
    static let shared = UserActionLogger()

    static var logsDirectory: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Logs/SnapMark", isDirectory: true)
    }

    private let lock = NSLock()
    private let directory: URL
    private let maximumFileBytes: Int
    private let isEnabled: Bool
    private let sessionID: String
    private let launchDate: Date
    private let processID: Int32
    private let timestampFormatter: ISO8601DateFormatter
    private var baseName = ""
    private var segmentIndex = 0
    private var currentByteCount = 0
    private var fileHandle: FileHandle?
    private var hasStarted = false
    private var hasFinished = false

    init(
        directory: URL = UserActionLogger.logsDirectory,
        maximumFileBytes: Int = UserActionLogger.defaultMaximumFileBytes,
        isEnabled: Bool = !UserActionLogger.isAutomatedTestProcess,
        launchDate: Date = Date(),
        processID: Int32 = ProcessInfo.processInfo.processIdentifier,
        sessionID: String = UUID().uuidString
    ) {
        self.directory = directory
        self.maximumFileBytes = max(512, maximumFileBytes)
        self.isEnabled = isEnabled
        self.launchDate = launchDate
        self.processID = processID
        self.sessionID = sessionID
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        self.timestampFormatter = formatter
    }

    deinit {
        lock.lock()
        closeCurrentFileLocked()
        lock.unlock()
    }

    func startSession() {
        guard isEnabled else { return }
        lock.lock()
        defer { lock.unlock() }
        startSessionLockedIfNeeded()
    }

    func log(
        _ action: String,
        category: String,
        result: String = "requested",
        details: [String: String] = [:]
    ) {
        guard isEnabled else { return }
        lock.lock()
        defer { lock.unlock() }
        startSessionLockedIfNeeded()
        guard !hasFinished else { return }
        appendEventLocked(action: action, category: category, result: result, details: details)
    }

    func finishSession() {
        guard isEnabled else { return }
        lock.lock()
        defer { lock.unlock() }
        startSessionLockedIfNeeded()
        guard !hasFinished else { return }
        appendEventLocked(action: "session_ended", category: "lifecycle", result: "completed")
        hasFinished = true
        closeCurrentFileLocked()
    }

    var createdLogFiles: [URL] {
        lock.lock()
        defer { lock.unlock() }
        guard !baseName.isEmpty else { return [] }
        return (try? FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: nil
        ))?.filter { $0.lastPathComponent.hasPrefix(baseName + "-part") && $0.pathExtension == "log" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent } ?? []
    }

    private func startSessionLockedIfNeeded() {
        guard !hasStarted else { return }
        hasStarted = true

        let nameFormatter = DateFormatter()
        nameFormatter.locale = Locale(identifier: "en_US_POSIX")
        nameFormatter.calendar = Calendar(identifier: .gregorian)
        nameFormatter.dateFormat = "yyyyMMdd-HHmmss-SSS"
        let shortSessionID = String(sessionID.prefix(8))
        baseName = "SnapMark-\(nameFormatter.string(from: launchDate))-pid\(processID)-\(shortSessionID)"

        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try openNextSegmentLocked()
            appendEventLocked(
                action: "session_started",
                category: "lifecycle",
                result: "completed",
                details: [
                    "app_version": AppVersion.displayVersion,
                    "log_limit_bytes": String(maximumFileBytes)
                ]
            )
        } catch {
            closeCurrentFileLocked()
        }
    }

    private func appendEventLocked(
        action: String,
        category: String,
        result: String,
        details: [String: String] = [:]
    ) {
        guard fileHandle != nil else { return }
        var payload: [String: Any] = [
            "timestamp": timestampFormatter.string(from: Date()),
            "session_id": sessionID,
            "segment": segmentIndex,
            "category": category,
            "action": action,
            "result": result
        ]
        if !details.isEmpty {
            payload["details"] = details
        }

        guard var line = encodedLine(from: payload) else { return }

        if currentByteCount > 0, currentByteCount + line.count > maximumFileBytes {
            closeCurrentFileLocked()
            try? openNextSegmentLocked()
            payload["segment"] = segmentIndex
            guard let rotatedLine = encodedLine(from: payload) else { return }
            line = rotatedLine
        }

        guard let fileHandle else { return }
        do {
            try fileHandle.write(contentsOf: line)
            currentByteCount += line.count
        } catch {
            closeCurrentFileLocked()
        }
    }

    private func encodedLine(from payload: [String: Any]) -> Data? {
        guard
            let json = try? JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys]),
            var line = String(data: json, encoding: .utf8)?.data(using: .utf8)
        else { return nil }
        line.append(0x0A)
        return line
    }

    private func openNextSegmentLocked() throws {
        segmentIndex += 1
        currentByteCount = 0
        let url = directory
            .appendingPathComponent(String(format: "%@-part%02d", baseName, segmentIndex))
            .appendingPathExtension("log")
        FileManager.default.createFile(atPath: url.path, contents: nil)
        fileHandle = try FileHandle(forWritingTo: url)
    }

    private func closeCurrentFileLocked() {
        guard let fileHandle else { return }
        try? fileHandle.synchronize()
        try? fileHandle.close()
        self.fileHandle = nil
    }

    private static var isAutomatedTestProcess: Bool {
        ProcessInfo.processInfo.arguments.contains { argument in
            argument.hasPrefix("--") && argument.hasSuffix("-smoke-test")
        }
    }
}
