import SwiftUI
import AVKit
import UIKit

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
                    .padding(.horizontal, 14)
                    .padding(.bottom, 8)
            }
            .navigationDestination(for: Route.self) { route in
                switch route {
                case .watch(let item): WatchView(item: item, path: $path)
                case .model(let model): ModelView(model: model, path: $path)
                case .categories: CategoriesView(path: $path)
                case .category(let name): CategoryView(name: name, path: $path)
                }
            }
        }
        .preferredColorScheme(darkMode ? .dark : .light)
        .overlay {
            if obscured && hideInSwitcher {
                ZStack {
                    Color(red: 0.949, green: 0.949, blue: 0.969).ignoresSafeArea()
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

// Floating glass dock from the prototype.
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
                        Text(t.rawValue).font(.system(size: 11, weight: .semibold))
                    }
                    .foregroundStyle(tab == t ? T.orangeDeep : T.text(scheme == .dark))
                    .frame(maxWidth: .infinity)
                    .frame(height: 58)
                    .background(tab == t ? Color.primary.opacity(0.07) : .clear,
                                in: Capsule())
                }
                .buttonStyle(PressStyle())
                .accessibilityLabel(t.rawValue)
            }
        }
        .padding(4)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(Capsule().strokeBorder(Color.primary.opacity(0.08), lineWidth: 1))
        .shadow(color: .black.opacity(0.12), radius: 15, y: 8)
    }
}

struct VideoCard: View {
    let item: VideoItem
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ZStack(alignment: .bottomTrailing) {
                AsyncImage(url: item.thumb.flatMap { URL(string: $0) }) { img in
                    img.resizable().scaledToFill()
                } placeholder: {
                    ZStack {
                        Color(red: 0.914, green: 0.914, blue: 0.933)
                        Text("Preview").font(.system(size: 13)).foregroundStyle(T.gray)
                    }
                }
                .frame(height: 104)
                .clipShape(RoundedRectangle(cornerRadius: 20))
                if let d = item.duration {
                    Text(d)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(.black.opacity(0.65), in: Capsule())
                        .padding(6)
                }
            }
            Text(item.title)
                .font(.system(size: 14))
                .foregroundStyle(T.text(scheme == .dark))
                .lineLimit(2)
                .multilineTextAlignment(.leading)
            HStack(spacing: 8) {
                if let v = item.views {
                    Label(v, systemImage: "eye").font(.system(size: 12))
                }
                if let r = item.rating {
                    Text(r).font(.system(size: 12))
                }
                if let m = item.modelName {
                    Text(m).font(.system(size: 12)).lineLimit(1)
                }
            }
            .foregroundStyle(T.gray)
        }
    }
}

struct VideoGrid: View {
    let items: [VideoItem]
    @Binding var path: [Route]
    var onEnd: (() -> Void)? = nil
    var body: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 12),
                            GridItem(.flexible(), spacing: 12)], spacing: 16) {
            ForEach(items) { item in
                Button { path.append(.watch(item)) } label: { VideoCard(item: item) }
                    .buttonStyle(PressStyle())
                    .onAppear {
                        if item.id == items.last?.id { onEnd?() }
                    }
            }
        }
    }
}

struct PageShell<Content: View>: View {
    @Environment(\.colorScheme) private var scheme
    @ViewBuilder var content: Content
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) { content }
                .padding(.horizontal, 16)
                .padding(.top, 16)
                .padding(.bottom, 110)
        }
        .background(T.bg(scheme == .dark).ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
    }
}

@MainActor
final class FeedModel: ObservableObject {
    @Published var items: [VideoItem] = []
    @Published var loading = false
    @Published var error: String?
    private var page = 0
    private var seen = Set<String>()
    var loader: ((Int) async throws -> [VideoItem])?

    func refresh() async {
        page = 0; seen = []; items = []
        await next()
    }
    func next() async {
        guard !loading, let loader else { return }
        loading = true
        defer { loading = false }
        do {
            let batch = try await loader(page + 1)
            page += 1
            let fresh = batch.filter { seen.insert($0.id).inserted }
            items.append(contentsOf: fresh)
            if items.isEmpty { error = "No results" } else { error = nil }
        } catch {
            if items.isEmpty {
                self.error = (error as? LocalizedError)?.errorDescription ?? "Failed"
            }
        }
    }
}

struct FeedView: View {
    @StateObject var model = FeedModel()
    @Binding var path: [Route]
    let loader: (Int) async throws -> [VideoItem]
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
            if model.items.isEmpty {
                model.loader = loader
                await model.refresh()
            }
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
                    Text("›").foregroundStyle(T.orange).font(.title3)
                }
                .padding(.horizontal, 14).frame(minHeight: 48)
                .background(T.card(scheme == .dark), in: RoundedRectangle(cornerRadius: 14))
            }
            .buttonStyle(PressStyle())
            HStack(spacing: 8) {
                Chip(title: "Newest", selected: sort == "Newest") { sort = "Newest" }
                Chip(title: "Most viewed", selected: sort == "Most viewed") { sort = "Most viewed" }
            }
            FeedView(path: $path) { page in
                var all: [VideoItem] = []
                await withTaskGroup(of: [VideoItem].self) { group in
                    for src in SourceID.allCases where src.isEnabled {
                        group.addTask { (try? await Sources.home(src, page: page)) ?? [] }
                    }
                    for await batch in group { all.append(contentsOf: batch) }
                }
                var mixed = Sources.interleave(all)
                if sort == "Most viewed" {
                    mixed.sort { viewsValue($0.views) > viewsValue($1.views) }
                }
                return mixed
            }
            .id(sort)
        }
    }
}

func viewsValue(_ s: String?) -> Double {
    guard var s else { return 0 }
    s = s.replacingOccurrences(of: ",", with: "").replacingOccurrences(of: " ", with: "")
    var mult = 1.0
    if s.hasSuffix("K") || s.hasSuffix("k") { mult = 1_000; s.removeLast() }
    if s.hasSuffix("M") || s.hasSuffix("m") { mult = 1_000_000; s.removeLast() }
    return (Double(s) ?? 0) * mult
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
            Text("Search by name").font(.system(size: 13))
                .foregroundStyle(T.text(scheme == .dark))
            TextField("Model or video name", text: $query)
                .font(.system(size: 16))
                .padding(.horizontal, 14)
                .frame(height: 48)
                .background(T.card(scheme == .dark), in: RoundedRectangle(cornerRadius: 20))
                .overlay(RoundedRectangle(cornerRadius: 20)
                    .strokeBorder(Color(red: 0.420, green: 0.353, blue: 0.439), lineWidth: 1))
                .submitLabel(.search)
                .onSubmit { submitted = query.trimmingCharacters(in: .whitespaces) }
            HStack(spacing: 8) {
                ForEach(["Relevance", "Newest", "Length"], id: \.self) { s in
                    Chip(title: s, selected: sort == s) { sort = s }
                }
            }
            if submitted.isEmpty {
                Text("Type a model or video name, then search.")
                    .foregroundStyle(T.gray).padding(.top, 40)
                    .frame(maxWidth: .infinity)
            } else {
                FeedView(path: $path) { page in
                    var all: [VideoItem] = []
                    await withTaskGroup(of: [VideoItem].self) { group in
                        for src in SourceID.allCases where src.isEnabled {
                            group.addTask {
                                (try? await Sources.search(src, query: submitted, page: page)) ?? []
                            }
                        }
                        for await batch in group { all.append(contentsOf: batch) }
                    }
                    var mixed = Sources.interleave(all)
                    let q = submitted.lowercased()
                    mixed.sort {
                        let a = $0.title.lowercased().contains(q) ? 0 : 1
                        let b = $1.title.lowercased().contains(q) ? 0 : 1
                        if sort == "Length" {
                            return durationValue($0.duration) > durationValue($1.duration)
                        }
                        return a < b
                    }
                    return mixed
                }
                .id(submitted + sort)
            }
        }
    }
}

func durationValue(_ s: String?) -> Int {
    guard let s else { return 0 }
    return s.split(separator: ":").compactMap { Int($0) }
        .reduce(0) { $0 * 60 + $1 }
}

struct CategoriesView: View {
    @Binding var path: [Route]
    @Environment(\.colorScheme) private var scheme
    let cats = ["Feet", "Soles", "Worship", "Toes", "Socks", "Heels", "Nylons", "POV"]
    var body: some View {
        PageShell {
            BackButton(path: $path)
            PageTitle(title: "Categories")
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12),
                                GridItem(.flexible(), spacing: 12)], spacing: 12) {
                ForEach(cats, id: \.self) { c in
                    Button { path.append(.category(c)) } label: {
                        Text(c)
                            .font(.system(size: 18, weight: .medium))
                            .foregroundStyle(T.text(scheme == .dark))
                            .frame(maxWidth: .infinity, minHeight: 120, alignment: .topLeading)
                            .padding(16)
                            .background(T.card(scheme == .dark).opacity(0.85),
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
            Text("‹ Back").font(.system(size: 17)).foregroundStyle(T.orangeDeep)
                .frame(minHeight: 44)
        }
        .buttonStyle(PressStyle())
    }
}

struct ModelView: View {
    let model: ModelRef
    @Binding var path: [Route]
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        PageShell {
            BackButton(path: $path)
            PageTitle(title: "Model")
            HStack(spacing: 14) {
                AsyncImage(url: model.thumb.flatMap { URL(string: $0) }) { img in
                    img.resizable().scaledToFill()
                } placeholder: {
                    ZStack {
                        Color(red: 0.914, green: 0.914, blue: 0.933)
                        Text("Photo").font(.system(size: 13)).foregroundStyle(T.gray)
                    }
                }
                .frame(width: 88, height: 88)
                .clipShape(RoundedRectangle(cornerRadius: 20))
                VStack(alignment: .leading, spacing: 4) {
                    Text(model.name).font(.system(size: 18))
                        .foregroundStyle(T.text(scheme == .dark))
                    if let c = model.videoCount {
                        Text(c).font(.system(size: 13)).foregroundStyle(T.gray)
                    }
                }
                Spacer()
            }
            HStack(spacing: 8) {
                Chip(title: "Follow", selected: true) {}
                Chip(title: "Share") {}
                Chip(title: "All", selected: true) {}
            }
            FeedView(path: $path) { page in
                try await Sources.modelVideos(model, page: page)
            }
        }
    }
}

struct LibraryView: View {
    @Binding var path: [Route]
    @ObservedObject var store = Store.shared
    @State private var segment = "Saved"
    @Environment(\.colorScheme) private var scheme
    var items: [VideoItem] {
        switch segment {
        case "Later": return store.later
        case "History": return store.history
        default: return store.saved
        }
    }
    var body: some View {
        PageShell {
            PageTitle(title: "Library")
            HStack(spacing: 8) {
                ForEach(["Saved", "Later", "History"], id: \.self) { s in
                    Chip(title: s, selected: segment == s) { segment = s }
                }
            }
            HStack {
                Text(store.downloads.isEmpty ? "No downloads yet"
                                             : "\(store.downloads.count) downloaded")
                    .foregroundStyle(T.text(scheme == .dark))
                Spacer()
            }
            .padding(.horizontal, 14).frame(minHeight: 48)
            .background(T.card(scheme == .dark), in: RoundedRectangle(cornerRadius: 14))
            if items.isEmpty {
                Text("Nothing here yet.").foregroundStyle(T.gray)
                    .frame(maxWidth: .infinity).padding(.top, 40)
            } else {
                VideoGrid(items: items, path: $path)
            }
        }
    }
}
