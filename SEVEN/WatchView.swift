import SwiftUI
import AVKit
import UIKit

struct WatchView: View {
    let item: VideoItem
    @Binding var path: [Route]
    @StateObject private var model = PlayerModel()
    @ObservedObject var store = Store.shared
    @Environment(\.colorScheme) private var scheme
    @AppStorage("skipSeconds") private var skipSeconds = 10
    @State private var showControls = true
    @State private var downloadState = "Download"
    @State private var related: [VideoItem] = []

    var body: some View {
        PageShell {
            BackButton(path: $path)
            PageTitle(title: "Watch")
            playerBox
            Text(item.title)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(T.text(scheme == .dark))
            HStack(spacing: 8) {
                if let d = item.duration { Text(d) }
                if let v = item.views { Label(v, systemImage: "eye") }
                if let r = item.rating { Text(r) }
            }
            .font(.system(size: 13)).foregroundStyle(T.gray)
            HStack(spacing: 8) {
                Chip(title: downloadState, selected: true) { download() }
                Chip(title: store.isSaved(item) ? "Saved" : "Save",
                     selected: store.isSaved(item)) { store.toggleSaved(item) }
                Chip(title: store.isLater(item) ? "In Later" : "Later",
                     selected: store.isLater(item)) { store.toggleLater(item) }
                if !model.qualities.isEmpty {
                    Menu {
                        ForEach(model.qualities, id: \.label) { q in
                            Button(q.label) { model.setQuality(q) }
                        }
                    } label: {
                        Text("Quality")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(T.text(scheme == .dark))
                            .padding(.horizontal, 16).frame(minHeight: 44)
                            .background(T.card(scheme == .dark).opacity(0.85), in: Capsule())
                    }
                }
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
                    .font(.system(size: 14))
                    .padding(.horizontal, 14).frame(minHeight: 44)
                    .background(T.card(scheme == .dark).opacity(0.85),
                                in: RoundedRectangle(cornerRadius: 20))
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
                Text("Related videos").font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(T.text(scheme == .dark))
                VideoGrid(items: related, path: $path)
            }
        }
        .task {
            store.addHistory(item)
            await model.load(item: item)
            if let name = item.modelName {
                let found = (try? await Sources.search(item.source, query: name, page: 1)) ?? []
                related = Array(found.filter { $0.id != item.id }.prefix(10))
            }
        }
        .onDisappear { model.stop() }
    }

    private var playerBox: some View {
        ZStack {
            Color.black
            PlayerLayerView(player: model.player)
            if model.loading {
                ProgressView().tint(T.orange)
            }
            if let error = model.error {
                VStack(spacing: 10) {
                    Text(error).foregroundStyle(.white).multilineTextAlignment(.center)
                    Chip(title: "Retry", selected: true) {
                        Task { await model.load(item: item) }
                    }
                }
                .padding()
            }
            // Double-tap zones
            HStack(spacing: 0) {
                Color.clear.contentShape(Rectangle())
                    .onTapGesture(count: 2) { model.skip(-Double(skipSeconds)) }
                Color.clear.contentShape(Rectangle())
                    .onTapGesture(count: 2) { model.skip(Double(skipSeconds)) }
            }
            if showControls && model.error == nil {
                VStack {
                    Spacer()
                    HStack(spacing: 22) {
                        Button { model.skip(-Double(skipSeconds)) } label: {
                            Image(systemName: "gobackward.\(skipSeconds)")
                                .font(.system(size: 24)).foregroundStyle(.white)
                        }
                        Button { model.toggle() } label: {
                            Image(systemName: model.isPlaying ? "pause.fill" : "play.fill")
                                .font(.system(size: 34)).foregroundStyle(.white)
                        }
                        Button { model.skip(Double(skipSeconds)) } label: {
                            Image(systemName: "goforward.\(skipSeconds)")
                                .font(.system(size: 24)).foregroundStyle(.white)
                        }
                        Spacer()
                        Button { fullscreen() } label: {
                            Image(systemName: "arrow.up.left.and.arrow.down.right")
                                .font(.system(size: 20)).foregroundStyle(.white)
                        }
                    }
                    .padding(.horizontal, 18)
                    HStack(spacing: 10) {
                        Text(fmtTime(model.current))
                            .font(.system(size: 12)).foregroundStyle(.white)
                        Slider(value: Binding(
                            get: { model.current },
                            set: { model.seek(to: $0) }),
                               in: 0...max(model.duration, 1))
                            .tint(T.orange)
                        Text(fmtTime(model.duration))
                            .font(.system(size: 12)).foregroundStyle(.white)
                    }
                    .padding(.horizontal, 14)
                    .padding(.bottom, 8)
                }
                .background(LinearGradient(colors: [.clear, .black.opacity(0.55)],
                                           startPoint: .center, endPoint: .bottom))
            }
        }
        .frame(height: 210)
        .clipShape(RoundedRectangle(cornerRadius: 20))
        .onTapGesture { withAnimation { showControls.toggle() } }
    }

    private func fullscreen() {
        guard let player = model.player,
              let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene,
              let root = scene.windows.first?.rootViewController else { return }
        let vc = AVPlayerViewController()
        vc.player = player
        root.present(vc, animated: true) { player.play() }
    }

    private func download() {
        guard let info = model.stream, !info.isHLS else {
            downloadState = "Not downloadable"
            return
        }
        downloadState = "Downloading…"
        let url = info.url
        let title = item.title
        Task {
            do {
                var req = URLRequest(url: url)
                req.setValue(Net.ua, forHTTPHeaderField: "User-Agent")
                if let r = info.referer { req.setValue(r, forHTTPHeaderField: "Referer") }
                let (tmp, _) = try await Net.session.download(for: req)
                let docs = FileManager.default.urls(for: .documentDirectory,
                                                    in: .userDomainMask)[0]
                let name = RX.slugify(String(title.prefix(60))) + ".mp4"
                let dest = docs.appendingPathComponent(name)
                try? FileManager.default.removeItem(at: dest)
                try FileManager.default.moveItem(at: tmp, to: dest)
                await MainActor.run {
                    store.addDownload(name)
                    downloadState = "✓ Downloaded"
                }
            } catch {
                await MainActor.run { downloadState = "Download failed" }
            }
        }
    }
}
