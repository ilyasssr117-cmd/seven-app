import Foundation

// Stream extraction per source — only methods proven in the audit reports.
enum Extractors {

    static func stream(for item: VideoItem, preferredQuality: String? = nil) async throws -> StreamInfo {
        let quality: String
        if let preferredQuality {
            quality = preferredQuality
        } else {
            quality = await playbackQualityPreference()
        }
        switch item.source {
        case .xf, .xx, .ut: return try await kvsStream(item, preferredQuality: quality)
        case .mpl: return try await mplStream(item)
        case .ic: return try await icStream(item)
        case .ft: return try await FeetEngine.session(for: item, preferredQuality: quality)
        case .gs: return try await GoonerWeb.stream(for: item)
        }
    }

    private static func playbackQualityPreference() async -> String {
        let cellular = await NetworkMonitor.shared.isOnCellular
        let key = cellular ? "qualityMobile" : "qualityWifi"
        return UserDefaults.standard.string(forKey: key)
            ?? (cellular ? "480p" : "Auto")
    }

    // KVS: player vars only (video_url / video_alt_url* + *_text labels).
    // Page-wide get_file scraping caught tracking pixels and other videos'
    // trailers. get_file needs the session cookies set by the page fetch,
    // so resolve its redirect through Net.session and hand AVPlayer the
    // final CDN URL with the video page as Referer.
    static func kvsStream(_ item: VideoItem, preferredQuality: String = "Auto") async throws -> StreamInfo {
        let html = try await Net.html(item.pageURL)
        var found: [(label: String, url: String)] = []
        for m in RX.all("(video_(?:alt_)?url\\d*)\\s*:\\s*'([^']+)'", in: html) {
            let name = m[1], raw = m[2].replacingOccurrences(of: "\\/", with: "/")
            guard raw.contains("get_file/"), raw.contains(".mp4"),
                  !raw.contains("_preview"), !raw.contains("trailer") else { continue }
            let label = RX.first("\(name)_text\\s*:\\s*'([^']+)'", in: html)?[1]
                ?? qualityLabel(raw)
            if let idx = found.firstIndex(where: { $0.label == label }) {
                if raw.contains("v-acctoken") { found[idx] = (label, raw) }
            } else {
                found.append((label, raw))
            }
        }
        if found.isEmpty {
            // Fallback: get_file links whose filename starts with this video id.
            let vid = RX.first("/(\\d+)/", in: item.pageURL)?[1] ?? ""
            for m in RX.all("(https?://[^\"' ]*get_file/[^\"' ]+\\.mp4[^\"' ]*)", in: html) {
                let u = m[1].replacingOccurrences(of: "\\/", with: "/")
                let file = u.split(separator: "/").last.map(String.init) ?? ""
                guard !vid.isEmpty, file.hasPrefix(vid),
                      !u.contains("_preview"), !u.contains("trailer") else { continue }
                let label = qualityLabel(u)
                if !found.contains(where: { $0.label == label }) { found.append((label, u)) }
            }
        }
        guard !found.isEmpty else { throw AppError.message("Stream not found") }
        let ordered: [(label: String, url: String)]
        if preferredQuality == "Auto" {
            ordered = found.sorted { qualityRank($0.label) > qualityRank($1.label) }
        } else {
            let want = qualityRank(preferredQuality)
            ordered = found.sorted {
                let dl = abs(qualityRank($0.label) - want)
                let dr = abs(qualityRank($1.label) - want)
                return dl == dr ? qualityRank($0.label) > qualityRank($1.label) : dl < dr
            }
        }
        var qualities: [(label: String, url: URL)] = []
        for q in ordered {
            if let resolved = await resolveCDN(q.url, referer: item.pageURL) {
                qualities.append((label: q.label, url: resolved))
            }
        }
        if qualities.isEmpty {
            qualities = ordered.compactMap { q in URL(string: q.url).map { (label: q.label, url: $0) } }
        }
        guard let best = qualities.first else { throw AppError.message("Stream not found") }
        return StreamInfo(url: best.url, isHLS: false, referer: item.pageURL,
                          qualities: qualities)
    }

    // Follow get_file's redirect with session cookies; verify video content.
    static func resolveCDN(_ urlString: String, referer: String) async -> URL? {
        guard let u = URL(string: urlString) else { return nil }
        var req = Net.request(u, referer: referer)
        req.setValue("bytes=0-1023", forHTTPHeaderField: "Range")
        req.timeoutInterval = 12
        guard let (_, resp) = try? await Net.session.data(for: req),
              let http = resp as? HTTPURLResponse,
              (200...299).contains(http.statusCode),
              let final = http.url else { return nil }
        let type = http.value(forHTTPHeaderField: "Content-Type") ?? ""
        if type.contains("image") || type.contains("text/html") { return nil }
        return final
    }

    // Streamtape embed: robotlink built by JS substring; get_video -> CDN.
    // CDN may be IP-bound; used only as a last-resort fallback.
    static func streamtape(_ embed: String, referer: String) async throws -> StreamInfo {
        let page = try await Net.html(embed, referer: referer)
        guard let m = RX.first("robotlink'\\)\\.innerHTML = '([^']+)' \\+ \\('([^']+)'\\)\\.substring\\((\\d+)\\)(?:\\.substring\\((\\d+)\\))?",
                               in: page), m.count > 3 else {
            throw AppError.message("Server unavailable")
        }
        var tail = m[2]
        if let n = Int(m[3]) { tail = String(tail.dropFirst(n)) }
        if m.count > 4, let n = Int(m[4]) { tail = String(tail.dropFirst(n)) }
        var link = m[1] + tail
        if link.hasPrefix("//") { link = "https:" + link }
        guard let url = URL(string: link) else { throw AppError.message("Server unavailable") }
        return StreamInfo(url: url, isHLS: false, referer: embed)
    }

    static func qualityRank(_ u: String) -> Int {
        let value = u.lowercased()
        if value.contains("1080") || value.contains("_hd") || value == "1080p" || value == "hd" { return 3 }
        if value.contains("720") || value == "720p" { return 2 }
        if value.contains("480") || value.contains("360") || value == "480p" { return 1 }
        return 0
    }
    static func qualityLabel(_ u: String) -> String {
        if u.contains("1080") { return "1080p" }
        if u.contains("_hd") { return "HD" }
        if u.contains("720") { return "720p" }
        if u.contains("480") { return "480p" }
        if u.contains("360") { return "360p" }
        return "Auto"
    }

    static func verifyHLS(_ url: URL, referer: String) async -> Bool {
        var req = Net.request(url, referer: referer)
        req.timeoutInterval = 10
        guard let (data, resp) = try? await Net.session.data(for: req),
              let http = resp as? HTTPURLResponse, http.statusCode == 200 else { return false }
        return String(decoding: data.prefix(64), as: UTF8.self).contains("#EXTM3U")
    }

    static func mplPlayer(_ item: VideoItem, postID: String, nonce: String,
                          player: String) async throws -> String {
        let body = try JSONSerialization.data(withJSONObject: ["id": postID, "p": player])
        guard let api = URL(string: "https://tv.mypornerleak.com/wp-json/kau/v1/stream")
        else { throw AppError.message("Bad URL") }
        let data = try await Net.data(api, referer: item.pageURL, method: "POST", body: body,
                                      headers: ["Content-Type": "application/json",
                                                "X-WP-Nonce": nonce])
        guard let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let embed = obj["u"] as? String else { throw AppError.message("Embed not returned") }
        return embed
    }

    // MyPornerLeak: kauCfg nonce + data-post-id -> POST kau/v1/stream player1
    // -> Lulustream embed -> Dean-Edwards packer -> master.m3u8 (proven)
    static func mplStream(_ item: VideoItem) async throws -> StreamInfo {
        var lastError: Error = AppError.message("Stream not found")
        for _ in 0..<2 {
            do {
                let html = try await Net.html(item.pageURL)
                guard let postID = (RX.first("kauvideo[^>]*data-post-id=\"(\\d+)\"", in: html)?[1]
                                ?? RX.first("data-post-id=\"(\\d+)\"", in: html)?[1]),
                      let nonce = RX.first("kauCfg=\\{[^}]*\"nonce\":\"([^\"]+)\"", in: html)?[1]
                else { throw AppError.message("Player data not found") }
                let body = try JSONSerialization.data(
                    withJSONObject: ["id": postID, "p": "player1"])
                guard let api = URL(string: "https://tv.mypornerleak.com/wp-json/kau/v1/stream")
                else { throw AppError.message("Bad URL") }
                let data = try await Net.data(
                    api, referer: item.pageURL, method: "POST", body: body,
                    headers: ["Content-Type": "application/json", "X-WP-Nonce": nonce])
                guard let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let embed = obj["u"] as? String else {
                    throw AppError.message("Embed not returned")
                }
                let embedHTML = try await Net.html(embed, referer: "https://tv.mypornerleak.com/")
                guard let m3u8 = unpackFirstFile(embedHTML),
                      let url = URL(string: m3u8) else {
                    throw AppError.message("HLS not found")
                }
                if await verifyHLS(url, referer: "https://luluvids.top/") {
                    return StreamInfo(url: url, isHLS: true, referer: "https://luluvids.top/")
                }
                // Dead CDN node: try the streamtape player as last resort.
                if let tape = try? await mplPlayer(item, postID: postID, nonce: nonce, player: "player5"),
                   let info = try? await streamtape(tape, referer: item.pageURL) {
                    return info
                }
                throw AppError.message("This video's server is down, try another")
            } catch { lastError = error }
        }
        throw lastError
    }

    // Dean-Edwards packer: eval(function(p,a,c,k,e,d){...}('payload',radix,count,'words'.split('|')))
    static func unpack(_ html: String) -> String? {
        guard let m = RX.first("\\}\\('((?:[^'\\\\]|\\\\.)*)',(\\d+),(\\d+),'((?:[^'\\\\]|\\\\.)*)'\\.split\\('\\|'\\)",
                               in: html), m.count > 4,
              let radix = Int(m[2]), let count = Int(m[3]), (2...62).contains(radix), count <= 10000 else { return nil }
        var payload = m[1]
            .replacingOccurrences(of: "\\'", with: "'")
            .replacingOccurrences(of: "\\\\", with: "\\")
        let words = m[4].components(separatedBy: "|")
        func encode(_ n: Int) -> String {
            let digits = Array("0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ")
            if n == 0 { return "0" }
            var n = n, out = ""
            while n > 0 { out = String(digits[n % radix]) + out; n /= radix }
            return out
        }
        var i = count - 1
        while i >= 0 {
            if i < words.count, !words[i].isEmpty {
                let pattern = "\\b" + NSRegularExpression.escapedPattern(for: encode(i)) + "\\b"
                payload = payload.replacingOccurrences(of: pattern, with: words[i],
                                                       options: .regularExpression)
            }
            i -= 1
        }
        return payload
    }

    static func unpackFirstFile(_ html: String) -> String? {
        let text = unpack(html) ?? html
        if let m = RX.first("file\\s*:\\s*\"(https?://[^\"]+\\.m3u8[^\"]*)\"", in: text) {
            return m[1].replacingOccurrences(of: "\\/", with: "/")
        }
        if let m = RX.first("(https?://[^\"' ]+master\\.m3u8[^\"' ]*)", in: text) {
            return m[1].replacingOccurrences(of: "\\/", with: "/")
        }
        return nil
    }

    // InternetChicks: 5 server buttons; voe.sx proven (3/3):
    // voe.sx/e/{id} -> mirror page -> encrypted JSON script ->
    // ROT13 -> strip patterns -> base64 -> shift -3 -> reverse -> base64 -> JSON
    // {source: master.m3u8, fallback:[{file: mp4}]}
    static func icStream(_ item: VideoItem) async throws -> StreamInfo {
        let html = try await Net.html(item.pageURL)
        let embeds = RX.all("playEmbed\\('([^']+/e/[^']+)'\\)", in: html).map { $0[1] }
            .map { $0.hasPrefix("http") ? $0 : "https://" + $0 }
        if let voe = embeds.first(where: { $0.contains("voe") }),
           let info = try? await voeStream(voe, referer: item.pageURL) {
            return info
        }
        if let tape = embeds.first(where: { $0.contains("streamtape") }),
           let info = try? await streamtape(tape, referer: item.pageURL) {
            return info
        }
        // Generic scan: any other embed whose page packs an HLS file.
        for embed in embeds where !embed.contains("byse") {
            if let page = try? await Net.html(embed, referer: item.pageURL),
               let m3u8 = unpackFirstFile(page), let url = URL(string: m3u8),
               await verifyHLS(url, referer: embed) {
                return StreamInfo(url: url, isHLS: true, referer: embed)
            }
        }
        throw AppError.message(embeds.isEmpty ? "Server not found"
                                              : "This video's servers are down, try another")
    }

    static func voeStream(_ voeURL: String, referer: String) async throws -> StreamInfo {
        var page = try await Net.html(voeURL, referer: referer)
        var effective = voeURL
        // voe.sx answers with a JS redirect to a mirror domain; follow it.
        for _ in 0..<2 {
            if page.contains("<script type=\"application/json\">") { break }
            guard let target = RX.first("window\\.location\\.href\\s*=\\s*'(https?://[^']+/e/[^']+)'",
                                        in: page)?[1] else { break }
            effective = target
            page = try await Net.html(target, referer: referer)
        }
        guard let script = RX.first("<script type=\"application/json\">\\[\"([^\"]+)\"\\]</script>",
                                    in: page)?[1],
              let json = voeDecode(script),
              let obj = try? JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any]
        else { throw AppError.message("Decode failed") }
        var qualities: [(label: String, url: URL)] = []
        if let fb = obj["fallback"] as? [[String: Any]],
           let file = fb.first?["file"] as? String, let u = URL(string: file) {
            qualities.append((label: "MP4", url: u))
        }
        if let source = obj["source"] as? String, let u = URL(string: source) {
            return StreamInfo(url: u, isHLS: true, referer: effective, qualities: qualities)
        }
        if let first = qualities.first {
            return StreamInfo(url: first.url, isHLS: false, referer: effective)
        }
        throw AppError.message("Stream not found")
    }

    static func voeDecode(_ s: String) -> String? {
        // ROT13
        let rot: String = String(s.map { ch -> Character in
            guard let v = ch.asciiValue else { return ch }
            switch v {
            case 65...90: return Character(UnicodeScalar(65 + (v - 65 + 13) % 26))
            case 97...122: return Character(UnicodeScalar(97 + (v - 97 + 13) % 26))
            default: return ch
            }
        })
        var t = rot
        for p in ["@$", "^^", "~@", "%?", "*~", "!!", "#&"] {
            t = t.replacingOccurrences(of: p, with: "")
        }
        guard let d1 = Data(base64Encoded: t),
              let s1 = String(data: d1, encoding: .utf8) else { return nil }
        let shifted = String(s1.map { ch -> Character in
            guard let v = ch.asciiValue else { return ch }
            return Character(UnicodeScalar(v &- 3))
        })
        let reversed = String(shifted.reversed())
        guard let d2 = Data(base64Encoded: reversed) else { return nil }
        return String(data: d2, encoding: .utf8)
    }
}
