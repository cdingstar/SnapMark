import AppKit

struct CaptureHistoryItem {
    let id: String
    let url: URL
    let createdAt: Date
}

enum CaptureHistoryStore {
    private static let maximumItems = 10
    private static let manifestName = "history.txt"

    private static var historyDirectory: URL {
        let directory = AutoSaveStore.saveDirectory.appendingPathComponent(".SnapMarkHistory", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    private static var manifestURL: URL {
        historyDirectory.appendingPathComponent(manifestName)
    }

    @discardableResult
    static func record(image: NSImage) -> CaptureHistoryItem? {
        let id = UUID().uuidString
        let url = historyDirectory.appendingPathComponent(id).appendingPathExtension("png")
        guard let data = image.pngData else { return nil }
        do {
            try data.write(to: url, options: .atomic)
            var items = loadItems()
            let item = CaptureHistoryItem(id: id, url: url, createdAt: Date())
            items.insert(item, at: 0)
            persist(items)
            prune()
            return item
        } catch {
            return nil
        }
    }

    static func loadItems() -> [CaptureHistoryItem] {
        guard let text = try? String(contentsOf: manifestURL, encoding: .utf8) else { return [] }
        return text.split(separator: "\n").compactMap { line in
            let parts = line.split(separator: "\t", omittingEmptySubsequences: false)
            guard parts.count >= 3, let timestamp = TimeInterval(parts[1]) else { return nil }
            let url = URL(fileURLWithPath: String(parts[2]))
            guard FileManager.default.fileExists(atPath: url.path) else { return nil }
            return CaptureHistoryItem(id: String(parts[0]), url: url, createdAt: Date(timeIntervalSince1970: timestamp))
        }
    }

    static func delete(_ item: CaptureHistoryItem) {
        try? FileManager.default.removeItem(at: item.url)
        persist(loadItems().filter { $0.id != item.id })
    }

    private static func persist(_ items: [CaptureHistoryItem]) {
        let kept = Array(items.prefix(maximumItems))
        let text = kept.map { item in
            "\(item.id)\t\(item.createdAt.timeIntervalSince1970)\t\(item.url.path)"
        }.joined(separator: "\n")
        try? text.write(to: manifestURL, atomically: true, encoding: .utf8)
    }

    private static func prune() {
        let kept = loadItems()
        persist(kept)
        let keptURLs = Set(kept.map(\.url.path))
        let files = (try? FileManager.default.contentsOfDirectory(
            at: historyDirectory,
            includingPropertiesForKeys: nil
        )) ?? []
        for file in files where file.lastPathComponent != manifestName && !keptURLs.contains(file.path) {
            try? FileManager.default.removeItem(at: file)
        }
    }
}
