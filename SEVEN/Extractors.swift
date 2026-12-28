import Foundation

// Stream extraction per source — only methods proven in the audit reports.
enum Extractors {

    static func stream(for item: VideoItem) async throws -> StreamInfo {
        switch item.source {
        case .xf, .xx, .ut: return try await kvsStream(item)
        case .mpl: return try await mplStream(item)
        case .ic: return try await icStream(item)
        case .ft: return try await FeetEngine.session(for: item)
        case .gs: return try await GoonerWeb.stream(for: item)
        }
    }

    // KVS: video_url / get_file MP4 in page HTML (proven x-fetish, x-x-x, ultrathots)
    static func kvsStream(_ item: VideoItem) async throws -> StreamInfo {
        let html = try await Net.html(item.pageURL)
        var urls: [String] = []
        for m in RX.all("(https?://[^\"' ]*get_file/[^\"' ]+\\.mp4[^\"' ]*)", in: html) {
            let u = m[1].replacingOccurrences(of: "\\/", with: "/")
            if !u.contains("_preview") && !urls.contains(u) { urls.append(u) }
        }
        guard let best = urls.sorted(by: { qualityRank($0) > qualityRank($1) }).first,
              let url = URL(string: best) else {
            throw AppError.message("Stream not found")
        }
        let qualities = urls.sorted(by: { qualityRank($0) > qualityRank($1) })
            .compactMap { u in URL(string: u).map { (label: qualityLabel(u), url: $0) } }
        return StreamInfo(url: url, isHLS: false,
                          referer: URL(string: item.pageURL)?.scheme.map { _ in
                              "https://" + (URL(string: item.pageURL)?.host ?? "") + "/"
                          },
                          qualities: qualities)
    }

    static func qualityRank(_ u: String) -> Int {
        if u.contains("1080") || u.contains("_hd") { return 3 }
        if u.contains("720") { return 2 }
        if u.contains("480") || u.contains("360") { return 1 }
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

    // MyPornerLeak: kauCfg nonce + data-post-id -> POST kau/v1/stream player1
    // -> Lulustream embed -> Dean-Edwards packer -> master.m3u8 (proven)
    static func mplStream(_ item: VideoItem) async throws -> StreamInfo {
        var lastError: Error = AppError.message("Stream not found")
        for _ in 0..<2 {
            do {
                let html = try await Net.html(item.pageURL)
                guard let postID = RX.first("data-post-id=\"(\\d+)\"", in: html)?[1],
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
                return StreamInfo(url: url, isHLS: true, referer: "https://luluvids.top/")
            } catch { lastError = error }
        }
        throw lastError
    }

    // Dean-Edwards packer: eval(function(p,a,c,k,e,d){...}('payload',radix,count,'words'.split('|')))
    static func unpack(_ html: String) -> String? {
        guard let m = RX.first("\\}\\('((?:[^'\\\\]|\\\\.)*)',(\\d+),(\\d+),'((?:[^'\\\\]|\\\\.)*)'\\.split\\('\\|'\\)",
                               in: html), m.count > 4,
              let radix = Int(m[2]), let count = Int(m[3]) else { return nil }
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
        guard let voe = embeds.first(where: { $0.contains("voe") }) else {
            throw AppError.message("Server not found")
        }
        let voeURL = voe.hasPrefix("http") ? voe : "https://" + voe
        let page = try await Net.html(voeURL, referer: item.pageURL)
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
            return StreamInfo(url: u, isHLS: true, referer: voeURL, qualities: qualities)
        }
        if let first = qualities.first {
            return StreamInfo(url: first.url, isHLS: false, referer: voeURL)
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
