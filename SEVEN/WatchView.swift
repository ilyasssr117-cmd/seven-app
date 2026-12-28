import SwiftUI
import AVKit
import UIKit

struct WatchView: View {
    let item: VideoItem
    @Binding var path: [Route]
    @StateObject private var model = PlayerModel()
    @ObservedObject private var store = Store.shared
    @ObservedObject private var network = NetworkMonitor.shared
    @Environment(\.colorScheme) private var scheme
    @AppStorage("skipSeconds") private var skipSeconds = 10
    @AppStorage("autoplayNext") private var autoplayNext = false
    @AppStorage("downloadWifiOnly") private var downloadWifiOnly = true
    @AppStorage("downloadQuality") private var downloadQuality = "720p"
    @State private var showControls = true
    @State private var downloadState = "Download"
    @State private var isDownloading = false
    @State private var showFullscreen = false
    @State private var related: [VideoItem] = []

    private var downloadFilename: String {
        let suffix = item.id.unicodeScalars.reduce(5381) { (($0 << 5) &+ $0) &+ Int($1.value) }
        return "\(RX.slugify(String(item.title.prefix(48))))-\(String(suffix, radix: 16)).mp4"
    }

    private var hasDownloadedFile: Bool {
        store.downloads.contains(downloadFilename)
            && FileManager.default.fileExists(atPath: store.downloadURL(downloadFilename).path)
    }

    private var downloadButtonTitle: String {
        if isDownloading { return "Downloading…" }
        if hasDownloadedFile { return "Downloaded" }
        return downloadState
    }

    var body: some View {
        PageShell {
            BackButton(path: $path)
            PageTitle(title: "Watch")
            playerBox

            Text(item.title)
                .font(.headline)
                .foregroundStyle(T.text(scheme == .dark))
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 10) {
                if let duration = item.duration { Text(duration) }
                if let views = item.views { Label(views, systemImage: "eye") }
                if let rating = item.rating { Text(rating) }
            }
            .font(.subheadline).foregroundStyle(T.gray)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    Chip(title: downloadButtonTitle, selected: isDownloading || hasDownloadedFile,
                         disabled: isDownloading || model.loading || hasDownloadedFile) {
                        download()
                    }
                    Chip(title: store.isSaved(item) ? "Saved" : "Save",
                         selected: store.isSaved(item)) {
                        store.toggleSaved(item)
                    }
                    Chip(title: store.isLater(item) ? "In Later" : "Later",
                         selected: store.isLater(item)) {
                        store.toggleLater(item)
                    }
                    if !model.qualities.isEmpty {
                        Menu {
                            ForEach(model.qualities.indices, id: \.self) { index in
                                let quality = model.qualities[index]
                                Button(quality.label) { model.setQuality(quality) }
                            }
                        } label: {
                            Label("Quality", systemImage: "slider.horizontal.3")
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(T.text(scheme == .dark))
                                .padding(.horizontal, 16).frame(minHeight: 44)
                                .background(T.card(scheme == .dark).opacity(0.9), in: Capsule())
                        }
                        .accessibilityLabel("Choose video quality")
                    }
                }
            }

            if downloadWifiOnly && !network.isOnWiFi {
                Text("Downloads are restricted to Wi-Fi in Settings.")
                    .font(.caption).foregroundStyle(T.gray)
            }

            if let name = item.modelName, let slug = item.modelSlug {
                Button {
                    path.append(.model(ModelRef(source: item.source, name: name, slug: slug,
                                                thumb: item.thumb)))
                } label: {
                    HStack {
                        Text(name).foregroundStyle(T.text(scheme == .dark))
                        Spacer()
                        Text("View profile").foregroundStyle(T.orange)
                    }
                    .font(.subheadline)
                    .padding(.horizontal, 14).frame(minHeight: 48)
                    .background(T.card(scheme == .dark).opacity(0.9),
                                in: RoundedRectangle(cornerRadius: 18))
                }
                .buttonStyle(PressStyle())
            }

            if !item.tags.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(item.tags, id: \.self) { tag in
                            Chip(title: tag) { path.append(.category(tag)) }
                        }
                    }
                }
            }

            if !related.isEmpty {
                Text("Related videos").font(.headline)
                    .foregroundStyle(T.text(scheme == .dark))
                VideoGrid(items: related, path: $path)
            }
        }
        .task(id: item.id) {
            guard model.loadedID != item.id else { return }
            store.addHistory(item)
            await model.load(item: item)
            let relatedQuery = item.modelName ?? item.title
            let found = (try? await Sources.search(item.source, query: relatedQuery, page: 1)) ?? []
            related = Array(found.filter { $0.id != item.id }.prefix(10))
        }
        .onReceive(NotificationCenter.default.publisher(for: .AVPlayerItemDidPlayToEndTime)) { notification in
            guard let endedItem = notification.object as? AVPlayerItem,
                  endedItem === model.player?.currentItem,
                  autoplayNext,
                  let next = related.first else { return }
            path.append(.watch(next))
        }
        .fullScreenCover(isPresented: $showFullscreen) {
            FullscreenPlayer(player: model.player)
        }
        .onDisappear {
            if !showFullscreen { model.stop() }
        }
    }

    private var playerBox: some View {
        ZStack {
            Color.black
            GeometryReader { proxy in
                PlayerLayerView(player: model.player)
                    .contentShape(Rectangle())
                    .gesture(
                        SpatialTapGesture(count: 2)
                            .exclusively(before: TapGesture(count: 1))
                            .onEnded { gesture in
                                switch gesture {
                                case .first(let tap):
                                    let delta = tap.location.x < proxy.size.width / 2
                                        ? -Double(skipSeconds) : Double(skipSeconds)
                                    model.skip(delta)
                                case .second:
                                    withAnimation(.easeOut(duration: 0.18)) {
                                        showControls.toggle()
                                    }
                                }
                            }
                    )
            }

            if model.loading {
                ProgressView().tint(T.orange)
                    .padding(12)
                    .background(.black.opacity(0.35), in: Circle())
            }

            if let error = model.error {
                VStack(spacing: 10) {
                    Text(error).foregroundStyle(.white).multilineTextAlignment(.center)
                    Chip(title: "Retry", selected: true) {
                        Task { await model.load(item: item) }
                    }
                }
                .padding()
            } else if showControls {
                VStack {
                    Spacer()
                    HStack(spacing: 18) {
                        playerControl("gobackward.\(skipSeconds)", label: "Back \(skipSeconds) seconds") {
                            model.skip(-Double(skipSeconds))
                        }
                        playerControl(model.isPlaying ? "pause.fill" : "play.fill",
                                      label: model.isPlaying ? "Pause video" : "Play video",
                                      size: 28) {
                            model.toggle()
                        }
                        playerControl("goforward.\(skipSeconds)", label: "Forward \(skipSeconds) seconds") {
                            model.skip(Double(skipSeconds))
                        }
                        Spacer(minLength: 0)
                        playerControl("arrow.up.left.and.arrow.down.right", label: "Enter full screen") {
                            showFullscreen = true
                        }
                    }
                    .padding(.horizontal, 14)

                    HStack(spacing: 10) {
                        Text(fmtTime(model.current))
                            .font(.caption.monospacedDigit()).foregroundStyle(.white)
                        Slider(value: Binding(
                            get: { model.current },
                            set: { model.seek(to: $0) }),
                            in: 0...max(model.duration, 1))
                            .tint(T.orange)
                            .accessibilityLabel("Playback position")
                        Text(fmtTime(model.duration))
                            .font(.caption.monospacedDigit()).foregroundStyle(.white)
                    }
                    .padding(.horizontal, 14)
                    .padding(.bottom, 8)
                }
                .background(LinearGradient(colors: [.clear, .black.opacity(0.62)],
                                           startPoint: .center, endPoint: .bottom))
                .transition(.opacity)
            }
        }
        .aspectRatio(16 / 9, contentMode: .fit)
        .frame(maxWidth: 960)
        .frame(maxWidth: .infinity)
        .clipShape(RoundedRectangle(cornerRadius: 20))
        .accessibilityElement(children: .contain)
    }

    private func playerControl(_ symbol: String, label: String, size: CGFloat = 22,
                               action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 48, height: 48)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel(label)
    }

    private func download() {
        guard !isDownloading, !hasDownloadedFile else { return }
        guard network.isConnected else {
            downloadState = "No connection"
            return
        }
        if downloadWifiOnly && !network.isOnWiFi {
            downloadState = "Wi-Fi required"
            return
        }
        guard let info = model.stream else {
            downloadState = model.loading ? "Preparing…" : "Unavailable"
            return
        }
        let mp4Qualities = info.qualities.filter { $0.url.pathExtension.lowercased() == "mp4" }
        if info.isHLS && mp4Qualities.isEmpty {
            downloadState = "HLS unavailable"
            return
        }

        let requestedRank = Extractors.qualityRank(downloadQuality)
        let availableQualities = mp4Qualities.isEmpty ? info.qualities : mp4Qualities
        let chosenURL = availableQualities.sorted {
            let lhs = abs(Extractors.qualityRank($0.label) - requestedRank)
            let rhs = abs(Extractors.qualityRank($1.label) - requestedRank)
            return lhs == rhs
                ? Extractors.qualityRank($0.label) > Extractors.qualityRank($1.label)
                : lhs < rhs
        }.first?.url ?? info.url

        isDownloading = true
        downloadState = "Downloading…"
        let referer = info.referer
        let filename = downloadFilename

        Task {
            do {
                var request = URLRequest(url: chosenURL)
                request.setValue(Net.ua, forHTTPHeaderField: "User-Agent")
                if let referer { request.setValue(referer, forHTTPHeaderField: "Referer") }
                let (temporaryURL, response) = try await Net.session.download(for: request)
                if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                    throw AppError.message("Download failed (HTTP \(http.statusCode))")
                }
                let values = try temporaryURL.resourceValues(forKeys: [.fileSizeKey])
                guard (values.fileSize ?? 0) > 0 else { throw AppError.message("Empty video file") }

                let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
                let destination = documents.appendingPathComponent(filename)
                try? FileManager.default.removeItem(at: destination)
                try FileManager.default.moveItem(at: temporaryURL, to: destination)

                await MainActor.run {
                    store.addDownload(filename)
                    downloadState = "Downloaded"
                    isDownloading = false
                }
            } catch {
                await MainActor.run {
                    downloadState = "Download failed"
                    isDownloading = false
                }
            }
        }
    }
}

private struct FullscreenPlayer: View {
    let player: AVPlayer?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Color.black.ignoresSafeArea()
            if let player {
                VideoPlayer(player: player).ignoresSafeArea()
            }
            Button { dismiss() } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 30))
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(.white)
                    .frame(width: 52, height: 52)
                    .contentShape(Rectangle())
            }
            .padding(.top, 12).padding(.trailing, 12)
            .accessibilityLabel("Close full screen player")
        }
        .preferredColorScheme(.dark)
        .onAppear { player?.play() }
    }
}
