import SwiftUI
import AVFoundation
import AVKit
import UIKit
import Combine

@MainActor
final class PlayerModel: ObservableObject {
    @Published var player: AVPlayer?
    @Published var isPlaying = false
    @Published var current: Double = 0
    @Published var duration: Double = 0
    @Published var error: String?
    @Published var loading = true
    @Published var qualities: [(label: String, url: URL)] = []
    private var observer: Any?
    private var feetLoader: FeetResourceLoader?
    private var seekTarget: Double?
    private(set) var stream: StreamInfo?
    private var item: VideoItem?
    private(set) var loadedID: String?
    private var statusObserver: AnyCancellable?
    private var triedURLs = Set<URL>()
    private var reextracted = false
    private var loadTimeout: Task<Void, Never>?

    func load(item: VideoItem) async {
        self.item = item
        loadedID = item.id
        triedURLs = []
        reextracted = false
        loading = true
        error = nil
        current = 0
        duration = 0
        do {
            let info = try await Extractors.stream(for: item)
            stream = info
            qualities = info.qualities
            start(url: info.url, info: info, at: 0)
        } catch {
            self.error = (error as? LocalizedError)?.errorDescription ?? "Failed to load"
            loading = false
        }
    }

    // Playback failed: next quality, then one fresh re-extraction, then error.
    private func handleFailure() {
        guard loading || (player?.currentItem?.status == .failed) else { return }
        if let info = stream,
           let next = info.qualities.first(where: { !triedURLs.contains($0.url) }) {
            start(url: next.url, info: info, at: current)
            return
        }
        if !reextracted, let item {
            reextracted = true
            Task {
                do {
                    let info = try await Extractors.stream(for: item)
                    stream = info
                    qualities = info.qualities
                    if triedURLs.contains(info.url),
                       let next = info.qualities.first(where: { !triedURLs.contains($0.url) }) {
                        start(url: next.url, info: info, at: current)
                    } else {
                        start(url: info.url, info: info, at: current)
                    }
                } catch {
                    self.error = "This video could not be played, try another"
                    loading = false
                }
            }
            return
        }
        error = "This video could not be played, try another"
        loading = false
    }

    func start(url: URL, info: StreamInfo, at seconds: Double) {
        loading = true
        let asset: AVURLAsset
        if let feet = info.feet {
            asset = AVURLAsset(url: url)
            let loader = FeetResourceLoader(session: feet)
            feetLoader = loader
            asset.resourceLoader.setDelegate(loader, queue: .main)
        } else {
            var headers = info.headers
            if let referer = info.referer { headers["Referer"] = referer }
            headers["User-Agent"] = Net.ua
            let options: [String: Any] = ["AVURLAssetHTTPHeaderFieldsKey": headers]
            asset = AVURLAsset(url: url, options: options)
        }
        triedURLs.insert(url)
        let item = AVPlayerItem(asset: asset)
        statusObserver = item.publisher(for: \.status)
            .filter { $0 == .failed }
            .sink { [weak self] _ in
                Task { @MainActor in self?.handleFailure() }
            }
        loadTimeout?.cancel()
        loadTimeout = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 25_000_000_000)
            guard let self, self.loading else { return }
            self.handleFailure()
        }
        let p = AVPlayer(playerItem: item)
        if let observer, let oldPlayer = player {
            oldPlayer.removeTimeObserver(observer)
        }
        observer = nil
        player = p
        observer = p.addPeriodicTimeObserver(
            forInterval: CMTime(seconds: 0.5, preferredTimescale: 600), queue: .main
        ) { [weak self] time in
            guard let self else { return }
            self.current = time.seconds.isFinite ? time.seconds : 0
            if let d = p.currentItem?.duration.seconds, d.isFinite, d > 0 {
                self.duration = d
            }
            self.isPlaying = p.rate > 0
            if p.currentItem?.status == .readyToPlay {
                self.loading = false
                self.loadTimeout?.cancel()
            }
            if p.currentItem?.status == .failed { self.handleFailure() }
        }
        if seconds > 0 {
            p.seek(to: CMTime(seconds: seconds, preferredTimescale: 600))
        }
        p.play()
        isPlaying = true
    }

    func toggle() {
        guard let player else { return }
        if player.rate > 0 { player.pause(); isPlaying = false }
        else { player.play(); isPlaying = true }
    }

    // Accumulating ±skip (prototype double-tap skip setting).
    func skip(_ delta: Double) {
        guard let player else { return }
        let base = seekTarget ?? current
        let target = max(0, min(duration > 0 ? duration : base + delta, base + delta))
        seekTarget = target
        current = target
        player.seek(to: CMTime(seconds: target, preferredTimescale: 600),
                    toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
            Task { @MainActor in self?.seekTarget = nil }
        }
    }

    func seek(to seconds: Double) {
        let upperBound = duration > 0 ? duration : max(seconds, 0)
        let target = min(max(seconds, 0), upperBound)
        current = target
        player?.seek(to: CMTime(seconds: target, preferredTimescale: 600),
                     toleranceBefore: .zero, toleranceAfter: .zero)
    }

    func setQuality(_ q: (label: String, url: URL)) {
        guard let info = stream else { return }
        start(url: q.url, info: info, at: current)
    }

    func stop() {
        loadTimeout?.cancel()
        statusObserver = nil
        player?.pause()
        if let observer, let player { player.removeTimeObserver(observer) }
        observer = nil
        player = nil
        isPlaying = false
    }
}

struct PlayerLayerView: UIViewRepresentable {
    let player: AVPlayer?
    func makeUIView(context: Context) -> PlayerUIView { PlayerUIView() }
    func updateUIView(_ view: PlayerUIView, context: Context) {
        view.playerLayer.player = player
    }
    final class PlayerUIView: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
        var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
        override init(frame: CGRect) {
            super.init(frame: frame)
            backgroundColor = .black
            playerLayer.videoGravity = .resizeAspect
        }
        required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    }
}

func fmtTime(_ s: Double) -> String {
    guard s.isFinite, s >= 0 else { return "0:00" }
    let t = Int(s)
    if t >= 3600 { return String(format: "%d:%02d:%02d", t / 3600, (t % 3600) / 60, t % 60) }
    return String(format: "%d:%02d", t / 60, t % 60)
}
