import Foundation
import NaturalLanguage

enum TranslationDirection: Equatable {
    case chineseToEnglish
    case englishToChinese

    var sourceLanguageCode: String {
        self == .chineseToEnglish ? "zh-CN" : "en"
    }

    var targetLanguageCode: String {
        self == .chineseToEnglish ? "en" : "zh-CN"
    }
}

enum TranslationError: Error, Equatable {
    case emptyText
    case unsupportedLanguage
    case quotaExceeded
    case invalidResponse
    case serviceUnavailable
}

enum TranslationService {
    enum Segment: Equatable {
        case text(String)
        case whitespace(String)
    }

    static func direction(for text: String) throws -> TranslationDirection {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw TranslationError.emptyText
        }
        // Mixed Chinese/English OCR uses Chinese as the source language.
        if text.unicodeScalars.contains(where: { scalar in
            switch scalar.value {
            case 0x3400...0x4DBF, 0x4E00...0x9FFF, 0xF900...0xFAFF,
                 0x20000...0x2FA1F, 0x30000...0x323AF:
                return true
            default:
                return false
            }
        }) {
            return .chineseToEnglish
        }

        let letters = text.unicodeScalars.filter { CharacterSet.letters.contains($0) }
        guard !letters.isEmpty else { throw TranslationError.unsupportedLanguage }
        if letters.allSatisfy({ $0.isASCII }) {
            return .englishToChinese
        }
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(text)
        guard recognizer.dominantLanguage == .english else {
            throw TranslationError.unsupportedLanguage
        }
        return .englishToChinese
    }

    static func translate(
        _ text: String,
        direction: TranslationDirection,
        session: URLSession = .shared
    ) async throws -> String {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw TranslationError.emptyText
        }
        var output = ""
        var previousWasText = false
        for segment in segments(for: text) {
            try Task.checkCancellation()
            switch segment {
            case .whitespace(let value):
                output += value
                previousWasText = false
            case .text(let value):
                let translated = try await translateSegment(value, direction: direction, session: session)
                if direction == .chineseToEnglish, previousWasText,
                   let previous = output.unicodeScalars.last,
                   let next = translated.unicodeScalars.first,
                   next.isASCII, CharacterSet.alphanumerics.contains(next),
                   (previous.isASCII && CharacterSet.alphanumerics.contains(previous))
                    || ".,!?:;)]}\"”’".unicodeScalars.contains(previous) {
                    output += " "
                }
                output += translated
                previousWasText = true
            }
        }
        return output
    }

    // MyMemory accepts one paragraph and at most 500 UTF-8 bytes per query.
    // Keep original line breaks and whitespace at chunk boundaries outside requests.
    static func segments(for text: String) -> [Segment] {
        var result: [Segment] = []
        var line = ""

        func appendLine() {
            let scalars = Array(line.unicodeScalars)
            var start = 0
            while start < scalars.count {
                if CharacterSet.whitespaces.contains(scalars[start]) {
                    var end = start + 1
                    while end < scalars.count, CharacterSet.whitespaces.contains(scalars[end]) {
                        end += 1
                    }
                    result.append(.whitespace(String(String.UnicodeScalarView(scalars[start..<end]))))
                    start = end
                    continue
                }

                var end = start
                var bytes = 0
                while end < scalars.count, bytes + scalars[end].utf8.count <= 500 {
                    bytes += scalars[end].utf8.count
                    end += 1
                }
                if end < scalars.count,
                   let boundary = scalars[start..<end].lastIndex(where: { CharacterSet.whitespaces.contains($0) }) {
                    end = boundary
                }
                while end > start, CharacterSet.whitespaces.contains(scalars[end - 1]) {
                    end -= 1
                }
                result.append(.text(String(String.UnicodeScalarView(scalars[start..<end]))))
                start = end
            }
            line = ""
        }

        for character in text {
            if character.isNewline {
                appendLine()
                result.append(.whitespace(String(character)))
            } else {
                line.append(character)
            }
        }
        appendLine()
        return result
    }

    private static func translateSegment(
        _ text: String,
        direction: TranslationDirection,
        session: URLSession
    ) async throws -> String {
        var components = URLComponents(string: "https://api.mymemory.translated.net/get")!
        components.queryItems = [
            URLQueryItem(name: "q", value: text),
            URLQueryItem(name: "langpair", value: "\(direction.sourceLanguageCode)|\(direction.targetLanguageCode)")
        ]
        // A literal plus must remain a plus when the server decodes query parameters.
        components.percentEncodedQuery = components.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        var request = URLRequest(url: components.url!)
        request.timeoutInterval = 30
        request.cachePolicy = .reloadIgnoringLocalCacheData

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            try Task.checkCancellation()
            throw TranslationError.serviceUnavailable
        }
        guard let http = response as? HTTPURLResponse else { throw TranslationError.invalidResponse }
        if http.statusCode == 429 { throw TranslationError.quotaExceeded }
        guard (200..<300).contains(http.statusCode) else { throw TranslationError.serviceUnavailable }
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw TranslationError.invalidResponse
        }
        let quota = json["quotaFinished"].map { String(describing: $0).lowercased() }
        let status = json["responseStatus"].flatMap { Int(String(describing: $0)) }
        if quota == "true" || quota == "1" || status == 429 {
            throw TranslationError.quotaExceeded
        }
        guard let status else { throw TranslationError.invalidResponse }
        guard status == 200 else { throw TranslationError.serviceUnavailable }
        guard let responseData = json["responseData"] as? [String: Any],
              let translated = responseData["translatedText"] as? String,
              !translated.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw TranslationError.invalidResponse
        }
        let uppercased = translated.uppercased()
        guard !uppercased.hasPrefix("MYMEMORY WARNING:"),
              !uppercased.hasPrefix("QUERY LENGTH LIMIT EXCEEDED"),
              !uppercased.hasPrefix("INVALID LANGUAGE PAIR"),
              !uppercased.hasPrefix("NO QUERY SPECIFIED") else {
            throw TranslationError.invalidResponse
        }
        let plainText = decodeEntities(translated.replacingOccurrences(
            of: #"(?i)</?g(?:\s[^>]*)?>"#,
            with: "",
            options: .regularExpression
        ))
        guard !plainText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw TranslationError.invalidResponse
        }
        return plainText
    }

    private static func decodeEntities(_ text: String) -> String {
        let entities = ["amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": "\u{00A0}"]
        let expression = try! NSRegularExpression(pattern: #"&(?:amp|lt|gt|quot|apos|nbsp|#[0-9]+|#x[0-9a-fA-F]+);"#)
        var result = text
        for match in expression.matches(in: text, range: NSRange(text.startIndex..., in: text)).reversed() {
            guard let range = Range(match.range, in: result) else { continue }
            let name = String(result[range].dropFirst().dropLast())
            let replacement: String?
            if name.hasPrefix("#x") {
                replacement = UInt32(name.dropFirst(2), radix: 16).flatMap(UnicodeScalar.init).map(String.init)
            } else if name.hasPrefix("#") {
                replacement = UInt32(name.dropFirst()).flatMap(UnicodeScalar.init).map(String.init)
            } else {
                replacement = entities[name]
            }
            if let replacement { result.replaceSubrange(range, with: replacement) }
        }
        return result
    }
}
