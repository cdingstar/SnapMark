import AppKit

@MainActor
enum TranslationSmokeTestRunner {
    static func run() -> Int32 {
        var result: Int32?
        let task = Task {
            do {
                try await testService()
                try await testResultSheet()
                print("translation-smoke-ok direction,requests,unicode,paragraphs,boundaries,quota,errors,button,lifecycle,copy,retry,cancel")
                result = 0
            } catch {
                fputs("translation-smoke-failed \(error)\n", stderr)
                result = 1
            }
        }
        let deadline = Date().addingTimeInterval(20)
        while result == nil && Date() < deadline {
            RunLoop.current.run(until: Date().addingTimeInterval(0.01))
        }
        task.cancel()
        return result ?? 1
    }

    private static func testService() async throws {
        try require(try TranslationService.direction(for: "\u{4F60}\u{597D}\u{FF0C}SnapMark") == .chineseToEnglish, "Chinese direction")
        for text in ["Hello, world!", "Hi", "OK", "SnapMark"] {
            try require(try TranslationService.direction(for: text) == .englishToChinese, "English direction: \(text)")
        }
        for text in ["", " \n\t", "12345"] {
            do {
                _ = try TranslationService.direction(for: text)
                throw Failure("unsupported input accepted")
            } catch is TranslationError {}
        }

        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [TranslationStubProtocol.self]
        let session = URLSession(configuration: configuration)
        defer {
            session.invalidateAndCancel()
            TranslationStubProtocol.respond = nil
        }

        TranslationStubProtocol.respond = { request in
            let query = try queryItems(for: request)
            try require(query["langpair"] == "zh-CN|en", "Chinese request pair")
            try require(query["q"] == "\u{4F60}\u{597D} & \u{4E16}\u{754C}+?#=", "query escaping")
            return (200, try response("<g id=\"252\">Hello </g>&amp; world!"))
        }
        let english = try await TranslationService.translate("\u{4F60}\u{597D} & \u{4E16}\u{754C}+?#=", direction: .chineseToEnglish, session: session)
        try require(english == "Hello & world!", "English result, inline markup and entity decoding")

        TranslationStubProtocol.respond = { request in
            let query = try queryItems(for: request)
            try require(query["langpair"] == "en|zh-CN", "English request pair")
            return (200, try response("\u{4F60}\u{597D}\u{FF0C}\u{4E16}\u{754C}\u{FF01}", status: "200"))
        }
        let chinese = try await TranslationService.translate("Hello, world!", direction: .englishToChinese, session: session)
        try require(chinese == "\u{4F60}\u{597D}\u{FF0C}\u{4E16}\u{754C}\u{FF01}", "Chinese result")

        let longText = "  " + String(repeating: "\u{4F60}\u{597D}\u{4E16}\u{754C}🙂", count: 90) + "\n\nA & B+ C? #=% /\nLast paragraph.  "
        var reconstructed = ""
        for segment in TranslationService.segments(for: longText) {
            switch segment {
            case .text(let text):
                try require(!text.isEmpty && text.utf8.count <= 500, "UTF-8 segment size")
                try require(!text.contains("\n"), "paragraphs split before requesting")
                reconstructed += text
            case .whitespace(let text):
                reconstructed += text
            }
        }
        try require(reconstructed == longText, "segmentation preserves all original text")
        TranslationStubProtocol.respond = { request in
            let query = try queryItems(for: request)
            let text = query["q"] ?? ""
            try require(!text.isEmpty && text.utf8.count <= 500, "actual request byte limit")
            try require(!text.contains("\n"), "actual request paragraph limit")
            return (200, try response(text))
        }
        let unchanged = try await TranslationService.translate(longText, direction: .chineseToEnglish, session: session)
        try require(unchanged == longText, "long text reconstruction without truncation or added spaces")

        let chineseChunks = String(repeating: "\u{7532}", count: 166) + String(repeating: "\u{4E59}", count: 166) + "\u{4E19}\u{4E19}"
        TranslationStubProtocol.respond = { request in
            let text = try queryItems(for: request)["q"] ?? ""
            try require(text.utf8.count <= 500, "Chinese chunk byte limit")
            let translated: String
            switch text.first {
            case "\u{7532}": translated = "First."
            case "\u{4E59}": translated = "Second"
            case "\u{4E19}": translated = "Third"
            default: throw Failure("unexpected Chinese chunk")
            }
            return (200, try response(translated))
        }
        let englishChunks = try await TranslationService.translate(chineseChunks, direction: .chineseToEnglish, session: session)
        try require(englishChunks == "First. Second Third", "English chunk boundaries separate sentences and words")

        let latinChunks = String(repeating: "a", count: 500) + String(repeating: "b", count: 500) + "cc"
        TranslationStubProtocol.respond = { request in
            let text = try queryItems(for: request)["q"] ?? ""
            let translated: String
            switch text.first {
            case "a": translated = "\u{7B2C}\u{4E00}"
            case "b": translated = "\u{7B2C}\u{4E8C}"
            case "c": translated = "\u{7B2C}\u{4E09}"
            default: throw Failure("unexpected English chunk")
            }
            return (200, try response(translated))
        }
        let joinedChinese = try await TranslationService.translate(latinChunks, direction: .englishToChinese, session: session)
        try require(joinedChinese == "\u{7B2C}\u{4E00}\u{7B2C}\u{4E8C}\u{7B2C}\u{4E09}", "Chinese chunk boundaries do not add spaces")

        try await expectError(.quotaExceeded, session: session, status: 429, data: Data())
        try await expectError(.serviceUnavailable, session: session, status: 503, data: Data())
        try await expectError(.quotaExceeded, session: session, data: try response("quota prose", status: 403, quota: true))
        try await expectError(.invalidResponse, session: session, data: Data("not JSON".utf8))
        try await expectError(.invalidResponse, session: session, data: try response("  "))
    }

    private static func testResultSheet() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("SnapMark-translation-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let image = NSImage(size: CGSize(width: 100, height: 80))
        image.lockFocus()
        NSColor.white.setFill()
        CGRect(origin: .zero, size: image.size).fill()
        image.unlockFocus()
        let controller = EditorWindowController(image: image, originalSaveURL: directory.appendingPathComponent("capture.png"))
        controller.showWindow(nil)
        defer { controller.closeForExit() }
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }

        var requests = 0
        var mainQueueResponded = false
        controller.presentOCRResult("\u{4F60}\u{597D}", autoCloseAfter: 0.2, pasteboard: pasteboard) { text, direction in
            requests += 1
            try require(text == "\u{4F60}\u{597D}" && direction == .chineseToEnglish, "sheet Chinese source")
            try await Task.sleep(nanoseconds: 500_000_000)
            return "Hello"
        }
        let alert = try resultAlert(controller)
        let textView = try resultTextView(alert)
        let button = try translationButton(alert)
        try require(button.title == L10n.text(.ocrTranslateToEnglish), "Chinese button target")
        button.performClick(nil)
        button.performClick(nil)
        try require(controller.ocrResultCountdownTimer == nil && controller.ocrResultDeadline == nil, "translation pauses countdown")
        try require(!button.isEnabled && !alert.buttons[0].isEnabled, "disable duplicate and copy during translation")
        DispatchQueue.main.async { mainQueueResponded = true }
        try await Task.sleep(nanoseconds: 250_000_000)
        try require(controller.ocrResultAlert === alert && alert.window.sheetParent === controller.window, "sheet remains open beyond original deadline")
        try require(mainQueueResponded, "main queue remains responsive")
        try await waitUntil("translated text") { textView.string == "Hello" }
        try require(requests == 1 && !button.isEnabled && alert.buttons[0].isEnabled, "single translation completion")
        alert.buttons[0].performClick(nil)
        try await waitUntil("copy closes translated sheet") { controller.ocrResultAlert == nil }
        try require(pasteboard.string(forType: .string) == "Hello", "copy uses translated text")

        controller.presentOCRResult("Hello, world!", pasteboard: pasteboard) { text, direction in
            try require(text == "Hello, world!" && direction == .englishToChinese, "sheet English source")
            return "\u{4F60}\u{597D}\u{FF0C}\u{4E16}\u{754C}\u{FF01}"
        }
        let englishAlert = try resultAlert(controller)
        let englishButton = try translationButton(englishAlert)
        try require(englishButton.title == L10n.text(.ocrTranslateToChinese), "English button target")
        englishButton.performClick(nil)
        try await waitUntil("English to Chinese output") { (try? resultTextView(englishAlert).string) == "\u{4F60}\u{597D}\u{FF0C}\u{4E16}\u{754C}\u{FF01}" }
        englishAlert.buttons[1].performClick(nil)
        try await waitUntil("close translated sheet") { controller.ocrResultAlert == nil }

        var attempts = 0
        controller.presentOCRResult("Retry", pasteboard: pasteboard) { _, _ in
            attempts += 1
            if attempts == 1 { throw TranslationError.quotaExceeded }
            return "\u{91CD}\u{8BD5}"
        }
        let retryAlert = try resultAlert(controller)
        let retryButton = try translationButton(retryAlert)
        retryButton.performClick(nil)
        try await waitUntil("quota feedback") { retryAlert.informativeText.contains(L10n.text(.ocrTranslationQuotaExceeded)) }
        try require(try resultTextView(retryAlert).string == "Retry", "failure preserves source")
        try require(retryButton.isEnabled && retryAlert.buttons[0].isEnabled, "failure permits retry and source copy")
        retryButton.performClick(nil)
        try await waitUntil("retry result") { (try? resultTextView(retryAlert).string) == "\u{91CD}\u{8BD5}" }
        try require(attempts == 2, "retry issues one new request")
        retryAlert.buttons[1].performClick(nil)
        try await waitUntil("close retry sheet") { controller.ocrResultAlert == nil }

        var pending: CheckedContinuation<String, Never>?
        controller.presentOCRResult("In flight", pasteboard: pasteboard) { _, _ in
            await withCheckedContinuation { pending = $0 }
        }
        let pendingAlert = try resultAlert(controller)
        try translationButton(pendingAlert).performClick(nil)
        try await waitUntil("translation started") { pending != nil }
        pendingAlert.buttons[1].performClick(nil)
        try await waitUntil("close cancels translation") { controller.ocrResultAlert == nil && controller.ocrTranslationController == nil }
        controller.presentOCRResult("Replacement", pasteboard: pasteboard)
        let replacement = try resultAlert(controller)
        pending?.resume(returning: "late result")
        try await Task.sleep(nanoseconds: 100_000_000)
        try require(controller.ocrResultAlert === replacement && (try resultTextView(replacement).string) == "Replacement", "late result cannot replace a new sheet")
        controller.dismissOCRResultAlert()
        try await waitUntil("dismiss replacement") { controller.ocrResultAlert == nil }

        for text in ["", "12345"] {
            controller.presentOCRResult(text, pasteboard: pasteboard)
            let unsupportedAlert = try resultAlert(controller)
            try require(unsupportedAlert.buttons.count == 2 && controller.ocrTranslationController == nil, "no translation for empty or unsupported text")
            controller.dismissOCRResultAlert()
            try await waitUntil("dismiss unsupported result") { controller.ocrResultAlert == nil }
        }
    }

    private static func resultAlert(_ controller: EditorWindowController) throws -> NSAlert {
        guard let alert = controller.ocrResultAlert else { throw Failure("result sheet missing") }
        return alert
    }

    private static func resultTextView(_ alert: NSAlert) throws -> NSTextView {
        guard let scrollView = alert.accessoryView as? NSScrollView,
              let textView = scrollView.documentView as? NSTextView else {
            throw Failure("result text view missing")
        }
        return textView
    }

    private static func translationButton(_ alert: NSAlert) throws -> NSButton {
        guard let button = alert.buttons.first(where: { $0.identifier?.rawValue == "ocr-translate" }) else {
            throw Failure("translation button missing")
        }
        return button
    }

    private static func waitUntil(_ message: String, _ condition: () -> Bool) async throws {
        let deadline = Date().addingTimeInterval(2)
        while !condition() && Date() < deadline {
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        try require(condition(), message)
    }

    private static func expectError(
        _ expected: TranslationError,
        session: URLSession,
        status: Int = 200,
        data: Data
    ) async throws {
        TranslationStubProtocol.respond = { _ in (status, data) }
        do {
            _ = try await TranslationService.translate("Hello", direction: .englishToChinese, session: session)
            throw Failure("service accepted \(expected) response")
        } catch let error as TranslationError {
            try require(error == expected, "expected \(expected), received \(error)")
        }
    }

    nonisolated private static func queryItems(for request: URLRequest) throws -> [String: String] {
        guard let url = request.url, let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            throw Failure("request URL")
        }
        try require(components.scheme == "https" && components.host == "api.mymemory.translated.net", "HTTPS provider endpoint")
        return Dictionary(uniqueKeysWithValues: (components.queryItems ?? []).map { ($0.name, $0.value ?? "") })
    }

    nonisolated private static func response(_ text: String, status: Any = 200, quota: Bool = false) throws -> Data {
        try JSONSerialization.data(withJSONObject: [
            "responseData": ["translatedText": text],
            "responseStatus": status,
            "quotaFinished": quota
        ])
    }

    nonisolated private static func require(_ condition: @autoclosure () throws -> Bool, _ message: String) throws {
        if try !condition() { throw Failure(message) }
    }

    private struct Failure: Error, CustomStringConvertible {
        let description: String
        init(_ description: String) { self.description = description }
    }
}

private final class TranslationStubProtocol: URLProtocol {
    static var respond: ((URLRequest) throws -> (Int, Data))?

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        do {
            guard let respond = Self.respond, let url = request.url else { throw URLError(.badURL) }
            let (status, data) = try respond(request)
            let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: nil)!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}
