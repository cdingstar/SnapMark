import Foundation

enum UserActionLoggerSmokeTestRunner {
    static func run() -> Int32 {
        let fileManager = FileManager.default
        let directory = fileManager.temporaryDirectory
            .appendingPathComponent("SnapMark-user-action-log-\(UUID().uuidString)", isDirectory: true)
        defer { try? fileManager.removeItem(at: directory) }

        let logger = UserActionLogger(
            directory: directory,
            maximumFileBytes: 900,
            isEnabled: true,
            launchDate: Date(timeIntervalSince1970: 1_788_288_000),
            processID: 4242,
            sessionID: "01234567-89AB-CDEF-0123-456789ABCDEF"
        )
        logger.startSession()
        for index in 0..<24 {
            logger.log(
                "smoke_action",
                category: "test",
                result: "completed",
                details: ["index": String(index), "payload": String(repeating: "x", count: 90)]
            )
        }
        logger.finishSession()

        let files = logger.createdLogFiles
        guard files.count >= 2 else { return fail("rotation") }
        guard Set(files.map(\.lastPathComponent)).count == files.count else { return fail("unique-names") }

        var observedStart = false
        var observedEnd = false
        for file in files {
            guard
                let partRange = file.lastPathComponent.range(of: #"part(\d+)\.log$"#, options: .regularExpression),
                let expectedSegment = Int(file.lastPathComponent[partRange].dropFirst(4).dropLast(4))
            else { return fail("segment-name") }
            guard
                let attributes = try? fileManager.attributesOfItem(atPath: file.path),
                let size = attributes[.size] as? NSNumber,
                size.intValue <= 900,
                let contents = try? String(contentsOf: file, encoding: .utf8)
            else { return fail("segment-size-or-read") }

            for line in contents.split(separator: "\n") {
                guard
                    let data = line.data(using: .utf8),
                    let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                    object["session_id"] as? String == "01234567-89AB-CDEF-0123-456789ABCDEF",
                    object["segment"] as? Int == expectedSegment
                else { return fail("json-lines") }
                observedStart = observedStart || object["action"] as? String == "session_started"
                observedEnd = observedEnd || object["action"] as? String == "session_ended"
            }
        }

        guard observedStart, observedEnd else { return fail("lifecycle-events") }
        print("user-action-log-smoke-ok segments=\(files.count) limit=900")
        return 0
    }

    private static func fail(_ reason: String) -> Int32 {
        fputs("user-action-log-smoke-failed \(reason)\n", stderr)
        return 1
    }
}
