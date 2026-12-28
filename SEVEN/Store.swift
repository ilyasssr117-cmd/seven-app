import Foundation
import Combine

@MainActor
final class Store: ObservableObject {
    static let shared = Store()
    @Published var saved: [VideoItem] = []
    @Published var later: [VideoItem] = []
    @Published var history: [VideoItem] = []
    @Published var downloads: [String] = []

    private init() {
        saved = Self.load("lib.saved")
        later = Self.load("lib.later")
        history = Self.load("lib.history")
        downloads = UserDefaults.standard.stringArray(forKey: "lib.downloads") ?? []
    }

    private static func load(_ key: String) -> [VideoItem] {
        guard let data = UserDefaults.standard.data(forKey: key),
              let items = try? JSONDecoder().decode([VideoItem].self, from: data)
        else { return [] }
        return items
    }
    private func persist() {
        let enc = JSONEncoder()
        UserDefaults.standard.set(try? enc.encode(saved), forKey: "lib.saved")
        UserDefaults.standard.set(try? enc.encode(later), forKey: "lib.later")
        UserDefaults.standard.set(try? enc.encode(history), forKey: "lib.history")
        UserDefaults.standard.set(downloads, forKey: "lib.downloads")
    }

    func isSaved(_ item: VideoItem) -> Bool { saved.contains { $0.id == item.id } }
    func toggleSaved(_ item: VideoItem) {
        if isSaved(item) { saved.removeAll { $0.id == item.id } }
        else { saved.insert(item, at: 0) }
        persist()
    }
    func isLater(_ item: VideoItem) -> Bool { later.contains { $0.id == item.id } }
    func toggleLater(_ item: VideoItem) {
        if isLater(item) { later.removeAll { $0.id == item.id } }
        else { later.insert(item, at: 0) }
        persist()
    }
    func addHistory(_ item: VideoItem) {
        if UserDefaults.standard.bool(forKey: "privateMode") { return }
        history.removeAll { $0.id == item.id }
        history.insert(item, at: 0)
        if history.count > 200 { history = Array(history.prefix(200)) }
        persist()
    }
    func clearHistory() { history = []; persist() }
    func addDownload(_ name: String) {
        if !downloads.contains(name) { downloads.insert(name, at: 0) }
        persist()
    }
    func deleteDownloads() {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        for name in downloads {
            try? FileManager.default.removeItem(at: docs.appendingPathComponent(name))
        }
        downloads = []
        persist()
    }
}
