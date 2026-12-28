import Foundation
import Combine
import Network

@MainActor
final class Store: ObservableObject {
    static let shared = Store()
    @Published var saved: [VideoItem] = []
    @Published var later: [VideoItem] = []
    @Published var history: [VideoItem] = []
    @Published var downloads: [String] = []
    @Published private(set) var followedModels: [ModelRef] = []

    private init() {
        saved = Self.load("lib.saved")
        later = Self.load("lib.later")
        history = Self.load("lib.history")
        downloads = UserDefaults.standard.stringArray(forKey: "lib.downloads") ?? []
        if let data = UserDefaults.standard.data(forKey: "lib.followedModels"),
           let models = try? JSONDecoder().decode([ModelRef].self, from: data) {
            followedModels = models
        }
    }

    private static func load(_ key: String) -> [VideoItem] {
        guard let data = UserDefaults.standard.data(forKey: key) else { return [] }
        if let items = try? JSONDecoder().decode([VideoItem].self, from: data) { return items }
        // Per-element fallback: one bad entry must not wipe the whole list.
        guard let raw = try? JSONSerialization.jsonObject(with: data) as? [Any] else { return [] }
        return raw.compactMap { entry in
            guard let d = try? JSONSerialization.data(withJSONObject: entry) else { return nil }
            return try? JSONDecoder().decode(VideoItem.self, from: d)
        }
    }
    private func persist() {
        let enc = JSONEncoder()
        if let d = try? enc.encode(saved) { UserDefaults.standard.set(d, forKey: "lib.saved") }
        if let d = try? enc.encode(later) { UserDefaults.standard.set(d, forKey: "lib.later") }
        if let d = try? enc.encode(history) { UserDefaults.standard.set(d, forKey: "lib.history") }
        UserDefaults.standard.set(downloads, forKey: "lib.downloads")
        if let d = try? enc.encode(followedModels) { UserDefaults.standard.set(d, forKey: "lib.followedModels") }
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
    func removeDownload(_ name: String) {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        try? FileManager.default.removeItem(at: docs.appendingPathComponent(name))
        downloads.removeAll { $0 == name }
        persist()
    }

    func downloadURL(_ name: String) -> URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent(name)
    }

    func isFollowing(_ model: ModelRef) -> Bool {
        followedModels.contains { $0.id == model.id }
    }

    func toggleFollowing(_ model: ModelRef) {
        if isFollowing(model) { followedModels.removeAll { $0.id == model.id } }
        else { followedModels.insert(model, at: 0) }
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


/// Shared reachability state used to apply Wi-Fi/mobile playback and download preferences.
@MainActor
final class NetworkMonitor: ObservableObject {
    static let shared = NetworkMonitor()

    @Published private(set) var isConnected = false
    @Published private(set) var isOnWiFi = false
    @Published private(set) var isOnCellular = false

    private let monitor = NWPathMonitor()
    private let queue = DispatchQueue(label: "SEVEN.NetworkMonitor")

    private init() {
        monitor.pathUpdateHandler = { [weak self] path in
            let connected = path.status == .satisfied
            let wifi = connected && path.usesInterfaceType(.wifi)
            let cellular = connected && path.usesInterfaceType(.cellular)
            DispatchQueue.main.async {
                self?.isConnected = connected
                self?.isOnWiFi = wifi
                self?.isOnCellular = cellular
            }
        }
        monitor.start(queue: queue)
    }
}
