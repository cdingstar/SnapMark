import Foundation

enum EditorCaptureDeletion {
    static func delete(
        urls: [URL],
        moveToTrash: Bool,
        fileManager: FileManager = .default
    ) throws {
        var deletedPaths = Set<String>()

        for url in urls where deletedPaths.insert(url.standardizedFileURL.path).inserted {
            guard fileManager.fileExists(atPath: url.path) else { continue }
            if moveToTrash {
                try fileManager.trashItem(at: url, resultingItemURL: nil)
            } else {
                try fileManager.removeItem(at: url)
            }
        }
    }
}
