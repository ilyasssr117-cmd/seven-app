import Foundation

// Listing/search/model fetching per source. Every URL pattern below was
// proven by a real request in ~/workspace/seven-sites-audit.md.
enum Sources {

    static func parsePublishedDate(_ value: String?) -> Date? {
        guard let value = value?.trimmingCharacters(in: .whitespacesAndNewlines),
              !value.isEmpty else { return nil }
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = iso.date(from: value) { return date }
        iso.formatOptions = [.withInternetDateTime]
        if let date = iso.date(from: value) { return date }
        if let timestamp = Double(value), timestamp > 1_000_000_000 {
            return Date(timeIntervalSince1970: timestamp)
        }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        for format in ["yyyy-MM-dd'T'HH:mm:ss.SSS", "yyyy-MM-dd'T'HH:mm:ss",
                       "yyyy-MM-dd HH:mm:ss", "yyyy-MM-dd", "MMM d, yyyy", "MMMM d, yyyy"] {
            formatter.dateFormat = format
            if let date = formatter.date(from: value) { return date }
        }
        return nil
    }

    private static func dateFromCard(_ chunk: String) -> Date? {
        let value = RX.first("(?:datetime|data-date|data-time)=\"([^\"]+)\"", in: chunk)?[1]
            ?? RX.first("class=\"(?:date|time|post-date)[^\"]*\"[^>]*>\\s*([^<]+)", in: chunk)?[1]
        return parsePublishedDate(value.map(RX.clean))
    }

    static func home(_ src: SourceID, page: Int) async throws -> [VideoItem] {
        switch src {
        case .mpl:
            return try await wpCards(url: page <= 1 ? "https://tv.mypornerleak.com/"
                                                    : "https://tv.mypornerleak.com/page/\(page)/",
                                     src: src)
        case .ic:
            return try await wpCards(url: page <= 1 ? "https://internetchicks.com/home/"
                                                    : "https://internetchicks.com/home/page/\(page)/",
                                     src: src)
        case .xf:
            return try await kvsCards(url: "https://x-fetish.tube/video/\(max(page, 1))/",
                                      src: src, videoPath: "/video/")
        case .xx:
            return try await kvsCards(url: "https://x-x-x.tube/videos/\(max(page, 1))/",
                                      src: src, videoPath: "/videos/")
        case .ut:
            return try await kvsCards(url: "https://ultrathots.com/latest-updates/\(max(page, 1))/",
                                      src: src, videoPath: "/videos/")
        case .gs:
            return try await goonerPosts(query: nil, page: page)
        case .ft:
            return try await feetSearch(query: "", page: page)
        }
    }

    static func search(_ src: SourceID, query q: String, page: Int) async throws -> [VideoItem] {
        if q.trimmingCharacters(in: .whitespaces).isEmpty { return try await home(src, page: page) }
        let items = try await searchRaw(src, query: q, page: page)
        // Some sources return random fallback results when nothing matches;
        // if no result mentions any query token, report no results honestly.
        if src == .mpl || src == .ut {
            let tokens = q.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber })
                .map(String.init).filter { $0.count >= 3 }
            if !tokens.isEmpty {
                let anyMatch = items.contains { item in
                    let hay = (item.title + " " + (item.modelName ?? "") + " " + item.pageURL).lowercased()
                    return tokens.contains { hay.contains($0) }
                }
                if !anyMatch { return [] }
            }
        }
        return items
    }

    private static func searchRaw(_ src: SourceID, query q: String, page: Int) async throws -> [VideoItem] {
        switch src {
        case .mpl:
            let base = "https://tv.mypornerleak.com/"
            let url = page <= 1 ? "\(base)?s=\(RX.query(q))"
                                : "\(base)page/\(page)/?s=\(RX.query(q))"
            return try await wpCards(url: url, src: src)
        case .ic:
            let base = "https://internetchicks.com/"
            let url = page <= 1 ? "\(base)?s=\(RX.query(q))"
                                : "\(base)page/\(page)/?s=\(RX.query(q))"
            return try await wpCards(url: url, src: src)
        case .xf:
            let url = page <= 1 ? "https://x-fetish.tube/search/\(RX.pathQuery(q))/"
                                : "https://x-fetish.tube/search/\(RX.pathQuery(q))/\(page)/"
            return try await kvsCards(url: url, src: src, videoPath: "/video/")
        case .xx:
            let url = page <= 1 ? "https://x-x-x.tube/search/\(RX.pathQuery(q))/"
                                : "https://x-x-x.tube/search/\(RX.pathQuery(q))/\(page)/"
            return try await kvsCards(url: url, src: src, videoPath: "/videos/")
        case .ut:
            let url = page <= 1 ? "https://ultrathots.com/search/\(RX.pathQuery(q))/"
                                : "https://ultrathots.com/search/\(RX.pathQuery(q))/\(page)/"
            return try await kvsCards(url: url, src: src, videoPath: "/videos/")
        case .gs:
            return try await goonerPosts(query: q, page: page)
        case .ft:
            return try await feetSearch(query: q, page: page)
        }
    }

    static func modelShareURL(_ model: ModelRef) -> URL? {
        let path: String
        switch model.source {
        case .mpl: path = "https://tv.mypornerleak.com/actor/\(model.slug)/"
        case .ic: path = "https://internetchicks.com/actress/\(model.slug)/"
        case .xf: path = "https://x-fetish.tube/models/\(model.slug)/"
        case .xx: path = "https://x-x-x.tube/models/\(model.slug)/"
        case .ut: path = "https://ultrathots.com/models/\(model.slug)/"
        case .gs: path = "https://goonersimps.com/?s=\(RX.query(model.name))"
        case .ft: path = "https://feettube.net/pg-search.php?q=\(RX.query(model.name))"
        }
        return URL(string: path)
    }

    static func modelVideos(_ model: ModelRef, page: Int) async throws -> [VideoItem] {
        switch model.source {
        case .mpl:
            let base = "https://tv.mypornerleak.com/actor/\(model.slug)/"
            return try await wpCards(url: page <= 1 ? base : "\(base)page/\(page)/", src: .mpl)
        case .ic:
            let base = "https://internetchicks.com/actress/\(model.slug)/"
            return try await wpCards(url: page <= 1 ? base : "\(base)page/\(page)/", src: .ic)
        case .xf:
            let base = "https://x-fetish.tube/models/\(model.slug)/"
            return try await kvsCards(url: page <= 1 ? base : "\(base)\(page)/",
                                      src: .xf, videoPath: "/video/")
        case .xx:
            let base = "https://x-x-x.tube/models/\(model.slug)/"
            return try await kvsCards(url: page <= 1 ? base : "\(base)\(page)/",
                                      src: .xx, videoPath: "/videos/")
        case .ut:
            let base = "https://ultrathots.com/models/\(model.slug)/"
            return try await kvsCards(url: page <= 1 ? base : "\(base)\(page)/",
                                      src: .ut, videoPath: "/videos/")
        case .gs:
            return try await goonerPosts(query: model.name, page: page)
        case .ft:
            return try await feetSearch(query: model.name, page: page)
        }
    }

    static func category(_ name: String, page: Int) async throws -> [VideoItem] {
        // Category = search across enabled sources (proven search patterns).
        var out: [VideoItem] = []
        for src in SourceID.allCases where src.isEnabled {
            if let items = try? await search(src, query: name, page: page) {
                out.append(contentsOf: items)
            }
        }
        return interleave(out)
    }

    static func interleave(_ items: [VideoItem]) -> [VideoItem] {
        var bySource: [SourceID: [VideoItem]] = [:]
        for it in items { bySource[it.source, default: []].append(it) }
        var out: [VideoItem] = []
        var seen = Set<String>()
        var i = 0
        while true {
            var added = false
            for src in SourceID.allCases {
                if let list = bySource[src], i < list.count {
                    let it = list[i]
                    if seen.insert(it.id).inserted { out.append(it) }
                    added = true
                }
            }
            if !added { break }
            i += 1
        }
        return out
    }

    // Thumb from a card chunk: lazy attrs first, never data: placeholders.
    static func thumbFromChunk(_ chunk: String) -> String? {
        for attr in ["data-original", "data-src", "data-lazy-src", "data-webp"] {
            if let t = RX.first("\(attr)=\"(https?://[^\"]+\\.(?:jpg|jpeg|webp|png)[^\"]*)\"", in: chunk)?[1] {
                return t
            }
        }
        if let t = RX.first("(?:data-)?srcset=\"(https?://[^\"\\s]+)", in: chunk)?[1] { return t }
        return RX.first("<img[^>]+src=\"(https?://[^\"]+\\.(?:jpg|jpeg|webp|png)[^\"]*)\"", in: chunk)?[1]
    }

    // MARK: KVS tube cards (x-fetish / x-x-x / ultrathots)
    // Card: <div class="item thumb..."><a href=".../video(s)/{id}/{slug}/" title="...">
    //       <img data-src|src="...preview.jpg"> <div class="duration">mm:ss</div>
    //       optional model name / views / rating inside the card block.
    static func kvsCards(url: String, src: SourceID, videoPath: String) async throws -> [VideoItem] {
        let html: String
        do { html = try await Net.html(url) }
        catch let e as AppError where e.errorDescription == "HTTP 404" { return [] }
        var items: [VideoItem] = []
        var seen = Set<String>()
        let normalized = html.replacingOccurrences(of: "class=\"item grid-item", with: "class=\"item thumb")
        let blocks = normalized.components(separatedBy: "class=\"item thumb")
        for block in blocks.dropFirst() {
            let chunk = String(block.prefix(4000))
            guard let link = RX.first("href=\"(https?://[^\"]*\(videoPath)\\d+/[^\"]*)\"", in: chunk),
                  link.count > 1 else { continue }
            let pageURL = link[1]
            guard seen.insert(pageURL).inserted else { continue }
            let title = RX.first("title=\"([^\"]+)\"", in: chunk).map { RX.clean($0[1]) } ?? ""
            let thumb = thumbFromChunk(chunk)
            let duration = RX.first("class=\"(?:card-)?duration\"[^>]*>\\s*([0-9:]+)", in: chunk)?[1]
            var views: String?
            if let v = RX.first("class=\"rating\"[^>]*>(?:(?!</div>).)*?([0-9][0-9.,]*\\s*[KM]?)\\s*</div>", in: chunk) {
                views = RX.clean(v[1])
            }
            if views == nil, let v = RX.first("([0-9][0-9 ]*)\\s*(?:views|مشاهدة)", in: chunk) {
                views = RX.clean(v[1])
            }
            let rating = RX.first("thumb-spot__rating[^>]*>\\s*([0-9]+%)", in: chunk)?[1]
            var modelName = RX.first("class=\"name\"[^>]*>\\s*([^<]+)", in: chunk).map { RX.clean($0[1]) }
            if modelName?.isEmpty == true { modelName = nil }
            items.append(VideoItem(source: src, pageURL: pageURL, title: title,
                                   thumb: thumb, duration: duration, views: views,
                                   rating: rating, modelName: modelName,
                                   modelSlug: modelName.map { RX.slugify($0) },
                                   publishedAt: dateFromCard(chunk)))
        }
        return items
    }

    // MARK: WordPress cards (mypornerleak / internetchicks)
    // <article class="... post-{id} ... actors-{slug} / actress-{slug}">
    //   <a href="{post}" title="..."><img data-src|src|data-main-thumb> <span class="duration">
    static func wpCards(url: String, src: SourceID) async throws -> [VideoItem] {
        let html: String
        do { html = try await Net.html(url) }
        catch let e as AppError where e.errorDescription == "HTTP 404" { return [] }
        var items: [VideoItem] = []
        var seen = Set<String>()
        let blocks = html.components(separatedBy: "<article")
        for block in blocks.dropFirst() {
            var chunk = String(block.prefix(6000))
            if let end = chunk.range(of: "</article>") { chunk = String(chunk[..<end.lowerBound]) }
            guard chunk.contains("post-") else { continue }
            guard let link = RX.first("<a[^>]+href=\"(https?://[^\"]+)\"", in: chunk),
                  link.count > 1 else { continue }
            let pageURL = link[1]
            if pageURL.contains("/category/") || pageURL.contains("/tag/")
                || pageURL.contains("/actors/") || pageURL.contains("/actor/")
                || pageURL.contains("/actress/") { continue }
            guard seen.insert(pageURL).inserted else { continue }
            var title = RX.first("title=\"([^\"]+)\"", in: chunk).map { RX.clean($0[1]) } ?? ""
            if title.isEmpty {
                title = RX.first("aria-label=\"([^\"]+)\"", in: chunk).map { RX.clean($0[1]) } ?? ""
            }
            let thumb = RX.first("data-main-thumb=\"(https?://[^\"]+)\"", in: chunk)?[1] ?? thumbFromChunk(chunk)
            let duration = RX.first("class=\"duration\"[^>]*>(?:<[^>]+>)*\\s*([0-9:]+)", in: chunk)?[1]
            var modelSlug: String?
            if let m = RX.first("(?:actors|actress)-([a-z0-9-]+)", in: chunk) { modelSlug = m[1] }
            let tags = RX.all("tag-([a-z0-9-]+)", in: chunk).map { RX.deslug($0[1]) }
            items.append(VideoItem(source: src, pageURL: pageURL, title: title,
                                   thumb: thumb, duration: duration,
                                   modelName: modelSlug.map { RX.deslug($0) },
                                   modelSlug: modelSlug,
                                   tags: Array(tags.prefix(8)),
                                   publishedAt: dateFromCard(chunk)))
        }
        return items
    }

    // MARK: FeetTube pg-search JSON API (proven 2026-12-28)
    // GET /pg-search.php?q=&page=&sort=rel -> {hits:[{url,title,thumb,duration_s,
    // views_total,likes,studio_name,stars_name[]}]}
    static func feetSearch(query q: String, page: Int) async throws -> [VideoItem] {
        let url = "https://feettube.net/pg-search.php?q=\(RX.query(q))&page=\(max(page, 1))"
        guard let u = URL(string: url) else { throw AppError.message("Bad URL") }
        let data = try await Net.data(u, referer: "https://feettube.net/")
        guard let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let hits = obj["hits"] as? [[String: Any]] else { return [] }
        return hits.compactMap { h in
            guard let path = h["url"] as? String, let title = h["title"] as? String
            else { return nil }
            let dur = (h["duration_s"] as? NSNumber)?.intValue
            let stars = h["stars_name"] as? [String]
            let starSlugs = h["stars_slug"] as? [String]
            return VideoItem(
                source: .ft,
                pageURL: "https://feettube.net" + path,
                title: title,
                thumb: h["thumb"] as? String,
                duration: dur.map { String(format: "%d:%02d", $0 / 60, $0 % 60) },
                views: (h["views_total"] as? NSNumber).map { "\($0.intValue)" },
                rating: (h["likes"] as? NSNumber).map { "♥ \($0.intValue)" },
                modelName: stars?.first ?? (h["studio_name"] as? String),
                modelSlug: starSlugs?.first ?? (h["studio_slug"] as? String),
                publishedAt: (h["publish_ts"] as? NSNumber).map { Date(timeIntervalSince1970: $0.doubleValue) }
                                                ?? parsePublishedDate(h["published_at"] as? String
                                                ?? h["date"] as? String
                                                ?? h["created_at"] as? String))
        }
    }

    // MARK: GoonerSimps discovery via rest_route (proven, intermittent)
    // GET /?rest_route=/wp/v2/posts&per_page=24&page=&_embed=1[&search=]
    static func goonerPosts(query q: String?, page: Int) async throws -> [VideoItem] {
        var url = "https://goonersimps.com/?rest_route=/wp/v2/posts&per_page=24&page=\(max(page, 1))&_embed=1"
        if let q, !q.isEmpty { url += "&search=\(RX.query(q))" }
        var lastError: Error = AppError.message("Unavailable")
        for attempt in 0..<7 {
            if attempt > 0 { try? await Task.sleep(nanoseconds: 2_500_000_000) }
            do {
                guard let u = URL(string: url) else { throw AppError.message("Bad URL") }
                let data = try await Net.data(u, referer: "https://goonersimps.com/")
                guard let arr = try JSONSerialization.jsonObject(with: data) as? [[String: Any]]
                else { continue }
                return arr.compactMap { p in
                    guard let link = p["link"] as? String,
                          let titleObj = p["title"] as? [String: Any],
                          let title = titleObj["rendered"] as? String else { return nil }
                    var thumb: String?
                    if let emb = p["_embedded"] as? [String: Any],
                       let media = emb["wp:featuredmedia"] as? [[String: Any]],
                       let first = media.first {
                        if let sizes = (first["media_details"] as? [String: Any])?["sizes"] as? [String: Any],
                           let small = (sizes["rawx-thumb-sm"] as? [String: Any])?["source_url"] as? String {
                            thumb = small
                        } else {
                            thumb = first["source_url"] as? String
                        }
                    }
                    return VideoItem(source: .gs, pageURL: link,
                                     title: RX.clean(title), thumb: thumb,
                                     publishedAt: parsePublishedDate(p["date_gmt"] as? String
                                                                    ?? p["date"] as? String))
                }
            } catch let e as AppError where e.errorDescription == "HTTP 400" {
                return []
            } catch { lastError = error }
        }
        throw lastError
    }
}
