import SwiftUI
import AVKit
import UIKit

// MARK: - Navigation

enum Tab: String, CaseIterable {
    case home = "Home", search = "Search", library = "Library", settings = "Settings"
    var icon: String {
        switch self {
        case .home: return "house.fill"
        case .search: return "magnifyingglass"
        case .library: return "bookmark.fill"
        case .settings: return "gearshape.fill"
        }
    }
}

enum Route: Hashable {
    case watch(VideoItem)
    case model(ModelRef)
    case categories
    case category(String)
    case downloaded(String)
}

struct RootView: View {
    @State private var tab: Tab = .home
    @State private var path: [Route] = []
    @AppStorage("darkMode") private var darkMode = false
    @AppStorage("hideInSwitcher") private var hideInSwitcher = true
    @State private var obscured = false
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        NavigationStack(path: $path) {
            ZStack(alignment: .bottom) {
                Group {
                    switch tab {
                    case .home: HomeView(path: $path)
                    case .search: SearchView(path: $path)
                    case .library: LibraryView(path: $path)
                    case .settings: SettingsView()
                    }
                }
                Dock(tab: $tab)
                    .frame(maxWidth: 540)
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, 14)
                    .padding(.bottom, 8)
            }
            .navigationDestination(for: Route.self) { route in
                switch route {
                case .watch(let item): WatchView(item: item, path: $path)
                case .model(let model): ModelView(model: model, path: $path)
                case .categories: CategoriesView(path: $path)
                case .category(let name): CategoryView(name: name, path: $path)
                case .downloaded(let filename): DownloadedVideoView(filename: filename, path: $path)
                }
            }
        }
        .preferredColorScheme(darkMode ? .dark : .light)
        .overlay {
            if obscured && hideInSwitcher {
                ZStack {
                    T.bg(darkMode).ignoresSafeArea()
                    Image(systemName: "lock.fill")
                        .font(.system(size: 40)).foregroundStyle(T.orange)
                }
            }
        }
        .onChange(of: scenePhase) { _, phase in
            obscured = phase != .active
        }
    }
}

// Floating glass dock, constrained on iPad and full-width on iPhone.
struct Dock: View {
    @Binding var tab: Tab
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        HStack(spacing: 0) {
            ForEach(Tab.allCases, id: \.self) { t in
                Button {
                    withAnimation(.easeOut(duration: 0.25)) { tab = t }
                } label: {
                    VStack(spacing: 3) {
                        Image(systemName: t.icon).font(.system(size: 20, weight: .semibold))
                        Text(t.rawValue).font(.caption.weight(.semibold))
                    }
                    .foregroundStyle(tab == t ? T.orangeDeep : T.text(scheme == .dark))
                    .frame(maxWidth: .infinity)
                    .frame(height: 58)
                    .background(tab == t ? Color.primary.opacity(0.07) : .clear,
                                in: Capsule())
                    .contentShape(Capsule())
                }
                .buttonStyle(PressStyle())
                .accessibilityLabel(t.rawValue)
                .accessibilityValue(tab == t ? "Selected" : "")
            }
        }
        .padding(4)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(Capsule().strokeBorder(Color.primary.opacity(0.08), lineWidth: 1))
        .shadow(color: .black.opacity(0.12), radius: 15, y: 8)
    }
}

// MARK: - Video cards and responsive layout

// Thumbnail loader: source Referer (hotlink-protected CDNs), retry, cache,
// downsampled decode, branded placeholder. AsyncImage sent no headers and
// never retried, so transient 403s became permanent blanks.
final class ThumbCache {
    static let shared = NSCache<NSString, UIImage>()
}
struct ThumbView: View {
    let url: String?
    let referer: String
    @State private var image: UIImage?
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        Group {
            if let image {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                ZStack {
                    LinearGradient(colors: [T.orange.opacity(0.85), T.orangeDeep],
                                   startPoint: .topLeading, endPoint: .bottomTrailing)
                    Image(systemName: "play.fill").foregroundStyle(.white.opacity(0.9))
                }
            }
        }
        .clipped()
        .task(id: url) { await load() }
    }
    private func load() async {
        image = nil
        guard let url, !url.isEmpty else { return }
        let key = url as NSString
        if let cached = ThumbCache.shared.object(forKey: key) { image = cached; return }
        let encoded = url.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? url
        guard let u = URL(string: encoded) ?? URL(string: url) else { return }
        for attempt in 0..<3 {
            if attempt > 0 { try? await Task.sleep(nanoseconds: UInt64(attempt) * 700_000_000) }
            if let data = try? await Net.data(u, referer: referer),
               let img = UIImage(data: data) {
                let thumb = await img.byPreparingThumbnail(ofSize: CGSize(width: 640, height: 640)) ?? img
                ThumbCache.shared.setObject(thumb, forKey: key)
                if !Task.isCancelled { image = thumb }
                return
            }
        }
    }
}

struct VideoCard: View {
    let item: VideoItem
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ZStack(alignment: .bottomTrailing) {
                GeometryReader { proxy in
                    ThumbView(url: item.thumb, referer: item.source.homeReferer)
                        .frame(width: proxy.size.width, height: proxy.size.height)
                }
                .aspectRatio(16 / 9, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 18))

                if let duration = item.duration {
                    Text(duration)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 6).padding(.vertical, 3)
                        .background(.black.opacity(0.68), in: Capsule())
                        .padding(6)
                }
            }
            Text(item.title)
                .font(.subheadline)
                .foregroundStyle(T.text(scheme == .dark))
                .lineLimit(2)
                .multilineTextAlignment(.leading)
            HStack(spacing: 8) {
                if let views = item.views {
                    Label(views, systemImage: "eye").font(.caption)
                }
                if let rating = item.rating {
                    Text(rating).font(.caption)
                }
                if let model = item.modelName {
                    Text(model).font(.caption).lineLimit(1)
                }
            }
            .foregroundStyle(T.gray)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }
}

struct VideoGrid: View {
    let items: [VideoItem]
    @Binding var path: [Route]
    var onEnd: (() -> Void)? = nil

    private let columns = [GridItem(.adaptive(minimum: 156, maximum: 260), spacing: 14)]

    var body: some View {
        LazyVGrid(columns: columns, alignment: .center, spacing: 18) {
            ForEach(items) { item in
                Button { path.append(.watch(item)) } label: { VideoCard(item: item) }
                    .buttonStyle(PressStyle())
                    .accessibilityLabel(item.title)
                    .onAppear {
                        if item.id == items.last?.id { onEnd?() }
                    }
            }
        }
        .frame(maxWidth: .infinity)
    }
}

struct PageShell<Content: View>: View {
    @Environment(\.colorScheme) private var scheme
    @ViewBuilder var content: Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) { content }
                .frame(maxWidth: 960, alignment: .leading)
                .frame(maxWidth: .infinity, alignment: .top)
                .padding(.horizontal, 16)
                .padding(.top, 16)
                .padding(.bottom, 120)
        }
        .background(T.bg(scheme == .dark).ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
    }
}

// MARK: - Feed sorting and pagination

enum FeedSort: Equatable {
    case sourceOrder
    case newest
    case mostViewed
    case relevance(String)
    case length
}

private enum FeedOrdering {
    static func sorted(_ items: [VideoItem], by mode: FeedSort) -> [VideoItem] {
        items.enumerated().sorted { left, right in
            let a = left.element
            let b = right.element
            switch mode {
            case .sourceOrder:
                return left.offset < right.offset
            case .newest:
                switch (a.publishedAt, b.publishedAt) {
                case let (dateA?, dateB?):
                    return dateA == dateB ? left.offset < right.offset : dateA > dateB
                case (_?, nil): return true
                case (nil, _?): return false
                case (nil, nil): return left.offset < right.offset
                }
            case .mostViewed:
                let countA = viewsValue(a.views), countB = viewsValue(b.views)
                return countA == countB ? left.offset < right.offset : countA > countB
            case .relevance(let query):
                let q = query.lowercased()
                func score(_ item: VideoItem) -> Int {
                    let title = item.title.lowercased()
                    if title == q { return 0 }
                    if title.hasPrefix(q) { return 1 }
                    if title.contains(q) { return 2 }
                    let model = item.modelName?.lowercased() ?? ""
                    if model == q { return 3 }
                    if model.hasPrefix(q) { return 4 }
                    if model.contains(q) { return 5 }
                    return 6
                }
                let scoreA = score(a), scoreB = score(b)
                return scoreA == scoreB ? left.offset < right.offset : scoreA < scoreB
            case .length:
                let durationA = durationValue(a.duration), durationB = durationValue(b.duration)
                return durationA == durationB ? left.offset < right.offset : durationA > durationB
            }
        }
        .map(\.element)
    }
}

@MainActor
final class FeedModel: ObservableObject {
    @Published var items: [VideoItem] = []
    @Published var loading = false
    @Published var error: String?
    private var page = 0
    private var seen = Set<String>()
    private var exhausted = false
    private var emptyStreak = 0
    private var generation = 0
    var sortMode: FeedSort = .sourceOrder
    var loader: ((Int) async throws -> [VideoItem])?

    func refresh() async {
        generation += 1
        page = 0
        seen = []
        items = []
        error = nil
        exhausted = false
        emptyStreak = 0
        loading = false
        await next()
    }

    func next() async {
        guard !loading, !exhausted, let loader else { return }
        loading = true
        let gen = generation
        defer { if gen == generation { loading = false } }
        do {
            let batch = try await loader(page + 1)
            guard gen == generation else { return }
            page += 1
            let fresh = batch.filter { seen.insert($0.id).inserted }
            items.append(contentsOf: fresh)
            items = FeedOrdering.sorted(items, by: sortMode)
            if fresh.isEmpty {
                emptyStreak += 1
                if emptyStreak >= 2 || batch.isEmpty { exhausted = true }
            } else { emptyStreak = 0 }
            if items.isEmpty { error = "No results" } else { error = nil }
        } catch {
            guard gen == generation else { return }
            exhausted = true
            if items.isEmpty {
                self.error = (error as? LocalizedError)?.errorDescription ?? "Failed"
            }
        }
    }
}

struct FeedView: View {
    @StateObject private var model = FeedModel()
    @Binding var path: [Route]
    let sortMode: FeedSort
    let loader: (Int) async throws -> [VideoItem]

    init(path: Binding<[Route]>, sortMode: FeedSort = .sourceOrder,
         loader: @escaping (Int) async throws -> [VideoItem]) {
        self._path = path
        self.sortMode = sortMode
        self.loader = loader
    }

    var body: some View {
        Group {
            if model.loading && model.items.isEmpty {
                ProgressView().tint(T.orange).frame(maxWidth: .infinity).padding(.top, 60)
            } else if let error = model.error, model.items.isEmpty {
                VStack(spacing: 12) {
                    Text(error).foregroundStyle(T.gray)
                    Chip(title: "Retry", selected: true) { Task { await model.refresh() } }
                }
                .frame(maxWidth: .infinity).padding(.top, 60)
            } else {
                VideoGrid(items: model.items, path: $path) {
                    Task { await model.next() }
                }
                if model.loading {
                    ProgressView().tint(T.orange).frame(maxWidth: .infinity)
                }
            }
        }
        .task {
            model.loader = loader
            model.sortMode = sortMode
            if model.items.isEmpty { await model.refresh() }
        }
        .refreshable { await model.refresh() }
    }
}

struct HomeView: View {
    @Binding var path: [Route]
    @State private var sort = "Newest"
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        PageShell {
            PageTitle(title: "Home")
            Button { path.append(.categories) } label: {
                HStack {
                    Text("Browse categories").foregroundStyle(T.text(scheme == .dark))
                    Spacer()
                    Image(systemName: "chevron.right").foregroundStyle(T.orange).font(.subheadline)
                }
                .padding(.horizontal, 14).frame(minHeight: 48)
                .background(T.card(scheme == .dark), in: RoundedRectangle(cornerRadius: 14))
            }
            .buttonStyle(PressStyle())

            HStack(spacing: 8) {
                Chip(title: "Newest", selected: sort == "Newest") { sort = "Newest" }
                Chip(title: "Most viewed", selected: sort == "Most viewed") { sort = "Most viewed" }
            }
            if sort == "Newest" {
                Text("Published dates are used when available; undated items keep their source order.")
                    .font(.caption).foregroundStyle(T.gray)
            }

            FeedView(path: $path, sortMode: sort == "Most viewed" ? .mostViewed : .newest) { page in
                var all: [VideoItem] = []
                await withTaskGroup(of: [VideoItem].self) { group in
                    for source in SourceID.allCases where source.isEnabled {
                        group.addTask { (try? await Sources.home(source, page: page)) ?? [] }
                    }
                    for await batch in group { all.append(contentsOf: batch) }
                }
                return Sources.interleave(all)
            }
            .id(sort)
        }
    }
}

func viewsValue(_ value: String?) -> Double {
    guard var value else { return 0 }
    value = value.replacingOccurrences(of: ",", with: "")
        .replacingOccurrences(of: " ", with: "")
    var multiplier = 1.0
    if value.hasSuffix("K") || value.hasSuffix("k") { multiplier = 1_000; value.removeLast() }
    if value.hasSuffix("M") || value.hasSuffix("m") { multiplier = 1_000_000; value.removeLast() }
    return (Double(value) ?? 0) * multiplier
}

struct SearchView: View {
    @Binding var path: [Route]
    @State private var query = ""
    @State private var submitted = ""
    @State private var sort = "Relevance"
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        PageShell {
            PageTitle(title: "Search")
            Text("Search by name").font(.subheadline)
                .foregroundStyle(T.text(scheme == .dark))
            TextField("Model or video name", text: $query)
                .font(.body)
                .padding(.horizontal, 14)
                .frame(minHeight: 48)
                .background(T.card(scheme == .dark), in: RoundedRectangle(cornerRadius: 18))
                .overlay(RoundedRectangle(cornerRadius: 18)
                    .strokeBorder(Color(red: 0.420, green: 0.353, blue: 0.439), lineWidth: 1))
                .submitLabel(.search)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .onSubmit { submitted = query.trimmingCharacters(in: .whitespacesAndNewlines) }
                .accessibilityLabel("Search models or videos")

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(["Relevance", "Newest", "Longest"], id: \.self) { option in
                        Chip(title: option, selected: sort == option) { sort = option }
                    }
                }
            }
            if sort == "Newest" {
                Text("Newest uses publication dates when a source provides them; undated results keep their source order.")
                    .font(.caption).foregroundStyle(T.gray)
            }

            if submitted.isEmpty {
                Text("Type a model or video name, then search.")
                    .foregroundStyle(T.gray).padding(.top, 40)
                    .frame(maxWidth: .infinity)
            } else {
                let mode: FeedSort = sort == "Newest" ? .newest
                    : (sort == "Longest" ? .length : .relevance(submitted))
                FeedView(path: $path, sortMode: mode) { page in
                    var all: [VideoItem] = []
                    await withTaskGroup(of: [VideoItem].self) { group in
                        for source in SourceID.allCases where source.isEnabled {
                            group.addTask {
                                (try? await Sources.search(source, query: submitted, page: page)) ?? []
                            }
                        }
                        for await batch in group { all.append(contentsOf: batch) }
                    }
                    return Sources.interleave(all)
                }
                .id(submitted + sort)
            }
        }
    }
}

func durationValue(_ value: String?) -> Int {
    guard let value else { return 0 }
    return value.split(separator: ":").compactMap { Int($0) }
        .reduce(0) { $0 * 60 + $1 }
}

// MARK: - Categories and model profile

struct CategoriesView: View {
    @Binding var path: [Route]
    @Environment(\.colorScheme) private var scheme
    private let categories = ["Feet", "Soles", "Worship", "Toes", "Socks", "Heels", "Nylons", "POV"]
    private let columns = [GridItem(.adaptive(minimum: 145, maximum: 280), spacing: 12)]

    var body: some View {
        PageShell {
            BackButton(path: $path)
            PageTitle(title: "Categories")
            LazyVGrid(columns: columns, spacing: 12) {
                ForEach(categories, id: \.self) { category in
                    Button { path.append(.category(category)) } label: {
                        Text(category)
                            .font(.title3.weight(.medium))
                            .foregroundStyle(T.text(scheme == .dark))
                            .padding(16)
                            .frame(maxWidth: .infinity, minHeight: 120, alignment: .topLeading)
                            .background(T.card(scheme == .dark).opacity(0.9),
                                        in: RoundedRectangle(cornerRadius: 16))
                            .overlay(alignment: .bottom) {
                                Rectangle().fill(T.orange).frame(height: 4)
                                    .clipShape(RoundedRectangle(cornerRadius: 2))
                            }
                    }
                    .buttonStyle(PressStyle())
                }
            }
        }
    }
}

struct CategoryView: View {
    let name: String
    @Binding var path: [Route]
    var body: some View {
        PageShell {
            BackButton(path: $path)
            PageTitle(title: name)
            FeedView(path: $path) { page in
                try await Sources.category(name.lowercased(), page: page)
            }
        }
    }
}

struct BackButton: View {
    @Binding var path: [Route]
    var body: some View {
        Button {
            if !path.isEmpty { path.removeLast() }
        } label: {
            Label("Back", systemImage: "chevron.left")
                .font(.body).foregroundStyle(T.orangeDeep)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel("Back")
    }
}

struct ModelView: View {
    let model: ModelRef
    @Binding var path: [Route]
    @ObservedObject private var store = Store.shared
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        PageShell {
            BackButton(path: $path)
            PageTitle(title: "Model")
            HStack(spacing: 14) {
                ThumbView(url: model.thumb, referer: model.source.homeReferer)
                .frame(width: 88, height: 88)
                .clipShape(RoundedRectangle(cornerRadius: 20))
                VStack(alignment: .leading, spacing: 4) {
                    Text(model.name).font(.headline)
                        .foregroundStyle(T.text(scheme == .dark))
                    if let count = model.videoCount {
                        Text(count).font(.subheadline).foregroundStyle(T.gray)
                    }
                }
                Spacer(minLength: 0)
            }
            HStack(spacing: 10) {
                Chip(title: store.isFollowing(model) ? "Following" : "Follow",
                     selected: store.isFollowing(model)) {
                    store.toggleFollowing(model)
                }
                if let shareURL = Sources.modelShareURL(model) {
                    ShareLink(item: shareURL) {
                        Label("Share", systemImage: "square.and.arrow.up")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(T.text(scheme == .dark))
                            .padding(.horizontal, 16)
                            .frame(minHeight: 44)
                            .background(T.card(scheme == .dark).opacity(0.9), in: Capsule())
                    }
                    .accessibilityLabel("Share \(model.name)")
                }
            }
            Text("Videos").font(.headline).foregroundStyle(T.text(scheme == .dark))
            FeedView(path: $path) { page in
                try await Sources.modelVideos(model, page: page)
            }
        }
    }
}

// MARK: - Library and downloads

struct LibraryView: View {
    @Binding var path: [Route]
    @ObservedObject private var store = Store.shared
    @State private var segment = "Saved"
    @Environment(\.colorScheme) private var scheme

    private var items: [VideoItem] {
        switch segment {
        case "Later": return store.later
        case "History": return store.history
        default: return store.saved
        }
    }

    var body: some View {
        PageShell {
            PageTitle(title: "Library")
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(["Saved", "Later", "History", "Following", "Downloads"], id: \.self) { option in
                        Chip(title: option, selected: segment == option) { segment = option }
                    }
                }
            }

            if segment == "Downloads" {
                downloadsContent
            } else if segment == "Following" {
                followingContent
            } else if items.isEmpty {
                EmptyState(icon: segment == "History" ? "clock" : "bookmark",
                           title: "Nothing here yet",
                           subtitle: segment == "History" ? "Videos you watch will appear here." : "Save videos or add them to Later to find them here.")
            } else {
                VideoGrid(items: items, path: $path)
            }
        }
    }

    @ViewBuilder
    private var followingContent: some View {
        if store.followedModels.isEmpty {
            EmptyState(icon: "person.crop.circle.badge.checkmark",
                       title: "Not following anyone",
                       subtitle: "Follow a model from its profile to keep it here.")
        } else {
            VStack(spacing: 10) {
                ForEach(store.followedModels) { model in
                    HStack(spacing: 10) {
                        Button { path.append(.model(model)) } label: {
                            HStack(spacing: 10) {
                                Image(systemName: "person.crop.circle.fill")
                                    .font(.title2).foregroundStyle(T.orange)
                                    .frame(width: 44, height: 44)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(model.name).font(.subheadline.weight(.medium))
                                        .foregroundStyle(T.text(scheme == .dark))
                                    Text(model.source.label).font(.caption).foregroundStyle(T.gray)
                                }
                                Spacer(minLength: 0)
                                Image(systemName: "chevron.right").font(.caption)
                                    .foregroundStyle(T.gray)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Open \(model.name) profile")
                        Button {
                            store.toggleFollowing(model)
                        } label: {
                            Image(systemName: "person.badge.minus")
                                .foregroundStyle(T.danger)
                                .frame(width: 44, height: 44)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Unfollow \(model.name)")
                    }
                    .padding(.horizontal, 12)
                    .background(T.card(scheme == .dark), in: RoundedRectangle(cornerRadius: 16))
                }
            }
        }
    }

    @ViewBuilder
    private var downloadsContent: some View {
        if store.downloads.isEmpty {
            EmptyState(icon: "arrow.down.circle",
                       title: "No downloads yet",
                       subtitle: "Downloaded videos will be available here offline.")
        } else {
            VStack(spacing: 10) {
                ForEach(store.downloads, id: \.self) { filename in
                    HStack(spacing: 12) {
                        Button { path.append(.downloaded(filename)) } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "play.rectangle.fill")
                                    .font(.title2).foregroundStyle(T.orange)
                                    .frame(width: 44, height: 44)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(filename.replacingOccurrences(of: ".mp4", with: ""))
                                        .font(.subheadline.weight(.medium))
                                        .foregroundStyle(T.text(scheme == .dark))
                                        .lineLimit(2)
                                    Text(downloadSize(filename))
                                        .font(.caption).foregroundStyle(T.gray)
                                }
                                Spacer(minLength: 0)
                                Image(systemName: "play.fill")
                                    .foregroundStyle(T.orange)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Play downloaded video \(filename)")

                        Button(role: .destructive) {
                            store.removeDownload(filename)
                        } label: {
                            Image(systemName: "trash")
                                .foregroundStyle(T.danger)
                                .frame(width: 44, height: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Delete download")
                    }
                    .padding(.horizontal, 12)
                    .background(T.card(scheme == .dark), in: RoundedRectangle(cornerRadius: 16))
                }
            }
        }
    }

    private func downloadSize(_ filename: String) -> String {
        let url = store.downloadURL(filename)
        guard let values = try? url.resourceValues(forKeys: [.fileSizeKey]),
              let bytes = values.fileSize else { return "Downloaded" }
        return ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
    }
}

struct EmptyState: View {
    let icon: String
    let title: String
    let subtitle: String
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 32, weight: .regular))
                .foregroundStyle(T.orange)
                .padding(.bottom, 4)
            Text(title).font(.headline).foregroundStyle(T.text(scheme == .dark))
            Text(subtitle).font(.subheadline).foregroundStyle(T.gray)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 300)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 44)
        .padding(.horizontal, 18)
    }
}

struct DownloadedVideoView: View {
    let filename: String
    @Binding var path: [Route]
    @Environment(\.colorScheme) private var scheme
    @State private var player: AVPlayer?
    @State private var fileMissing = false

    var body: some View {
        PageShell {
            BackButton(path: $path)
            PageTitle(title: "Downloaded video")
            if let player {
                VideoPlayer(player: player)
                    .aspectRatio(16 / 9, contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: 18))
            } else if fileMissing {
                EmptyState(icon: "exclamationmark.triangle",
                           title: "File not found",
                           subtitle: "This download may have been removed from the device.")
            } else {
                ProgressView().tint(T.orange).frame(maxWidth: .infinity).padding(.top, 50)
            }
            Text(filename.replacingOccurrences(of: ".mp4", with: ""))
                .font(.headline)
                .foregroundStyle(T.text(scheme == .dark))
        }
        .onAppear {
            let url = Store.shared.downloadURL(filename)
            guard FileManager.default.fileExists(atPath: url.path) else {
                fileMissing = true
                return
            }
            let newPlayer = AVPlayer(url: url)
            player = newPlayer
            newPlayer.play()
        }
        .onDisappear { player?.pause() }
    }
}
