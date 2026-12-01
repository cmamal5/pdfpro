import AppKit
import Combine
import Foundation

/// Recently opened files, shown on the welcome screen and in the Dock menu.
@MainActor
final class RecentFilesStore: ObservableObject {
    static let shared = RecentFilesStore()
    @Published private(set) var urls: [URL] = []
    private let key = "recentFiles"

    init() {
        let paths = UserDefaults.standard.stringArray(forKey: key) ?? []
        urls = paths.map { URL(fileURLWithPath: $0) }.filter { FileManager.default.fileExists(atPath: $0.path) }
    }

    func add(_ url: URL) {
        urls.removeAll { $0.standardizedFileURL == url.standardizedFileURL }
        urls.insert(url, at: 0)
        urls = Array(urls.prefix(12))
        UserDefaults.standard.set(urls.map(\.path), forKey: key)
        NSDocumentController.shared.noteNewRecentDocumentURL(url)
    }

    func clear() {
        urls = []
        UserDefaults.standard.removeObject(forKey: key)
    }
}

/// Receives files opened from Finder / Dock and hands them to a window.
@MainActor
final class FileOpenRouter: ObservableObject {
    static let shared = FileOpenRouter()
    @Published private(set) var pending: [URL] = []

    func enqueue(_ urls: [URL]) { pending.append(contentsOf: urls.filter { $0.pathExtension.lowercased() == "pdf" }) }

    func take() -> [URL] {
        let urls = pending
        pending = []
        return urls
    }
}

extension Int {
    var fileSizeString: String {
        ByteCountFormatter.string(fromByteCount: Int64(self), countStyle: .file)
    }
}
