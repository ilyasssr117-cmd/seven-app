import Foundation
import AVFoundation
import CommonCrypto
import CryptoKit

// FeetTube xtremestream protocol (proven in deep-embeds.md):
// iframe player/index.php?data={vid} -> XSFTK.boot(vid, vt)
// proto_api.php?data=&op=key|manifest|sign|seg&vt=  (header X-XS-P: 1)
// manifest XOR SHA256("M|vid|vt"); segments AES-128-CBC, IV = index BE.
final class FeetSession {
    let host: String
    let vid: String
    let vt: String
    let key: Data
    let quality: String
    let durations: [Double]
    let segmentCount: Int
    private var cache: [Int: Data] = [:]
    private let lock = NSLock()

    init(host: String, vid: String, vt: String, key: Data,
         quality: String, durations: [Double], segmentCount: Int) {
        self.host = host; self.vid = vid; self.vt = vt; self.key = key
        self.quality = quality; self.durations = durations
        self.segmentCount = segmentCount
    }

    var playlist: String {
        var lines = ["#EXTM3U", "#EXT-X-VERSION:3",
                     "#EXT-X-TARGETDURATION:\(Int((durations.max() ?? 10).rounded(.up)) + 1)", "#EXT-X-MEDIA-SEQUENCE:0",
                     "#EXT-X-PLAYLIST-TYPE:VOD"]
        for i in 0..<segmentCount {
            let d = i < durations.count ? durations[i] : 10.0
            lines.append(String(format: "#EXTINF:%.3f,", d))
            lines.append("feet://video/seg/\(i).ts")
        }
        lines.append("#EXT-X-ENDLIST")
        return lines.joined(separator: "\n")
    }

    func segment(_ index: Int) async throws -> Data {
        do { return try await segmentOnce(index) }
        catch {
            try? await Task.sleep(nanoseconds: 800_000_000)
            return try await segmentOnce(index)
        }
    }

    private func segmentOnce(_ index: Int) async throws -> Data {
        lock.lock()
        if let cached = cache[index] { lock.unlock(); return cached }
        lock.unlock()
        let base = "https://\(host)/player/proto_api.php?data=\(vid)&vt=\(vt)"
        let referer = "https://\(host)/player/index.php?data=\(vid)"
        guard let signURL = URL(string: base + "&op=sign&q=\(quality)&i=\(index)") else {
            throw AppError.message("Bad URL")
        }
        let signData = try await Net.data(signURL, referer: referer,
                                          headers: ["X-XS-P": "1"])
        let sign = String(decoding: signData, as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard let segURL = URL(string: base + "&op=seg&q=\(quality)&i=\(index)&n=\(RX.query(sign))")
        else { throw AppError.message("Bad URL") }
        let encrypted = try await Net.data(segURL, referer: referer,
                                           headers: ["X-XS-P": "1"])
        guard let plain = Self.aesDecrypt(encrypted, key: key, index: index) else {
            throw AppError.message("Decrypt failed")
        }
        lock.lock()
        cache[index] = plain
        if cache.count > 24 {
            for k in cache.keys.sorted(by: { abs($0 - index) > abs($1 - index) }).prefix(cache.count - 24) {
                cache.removeValue(forKey: k)
            }
        }
        lock.unlock()
        return plain
    }

    static func aesDecrypt(_ data: Data, key: Data, index: Int) -> Data? {
        var iv = [UInt8](repeating: 0, count: 16)
        var v = UInt64(index)
        for i in stride(from: 15, through: 8, by: -1) {
            iv[i] = UInt8(v & 0xff); v >>= 8
        }
        let outCapacity = data.count + kCCBlockSizeAES128
        var out = Data(count: outCapacity)
        var moved = 0
        let status = out.withUnsafeMutableBytes { outBuf in
            data.withUnsafeBytes { inBuf in
                key.withUnsafeBytes { keyBuf in
                    CCCrypt(CCOperation(kCCDecrypt), CCAlgorithm(kCCAlgorithmAES),
                            CCOptions(kCCOptionPKCS7Padding),
                            keyBuf.baseAddress, key.count, iv,
                            inBuf.baseAddress, data.count,
                            outBuf.baseAddress, outCapacity, &moved)
                }
            }
        }
        guard status == kCCSuccess else { return nil }
        out.count = moved
        return out
    }
}

enum FeetEngine {
    static func session(for item: VideoItem, preferredQuality: String? = nil) async throws -> StreamInfo {
        let page = try await Net.html(item.pageURL, referer: "https://feettube.net/")
        guard let m = RX.first("(https?://([^/]+\\.xtremestream\\.xyz)/player/index\\.php\\?data=([0-9a-f]{32}))",
                               in: page), m.count > 3 else {
            throw AppError.message("Player not found")
        }
        let playerURL = m[1], host = m[2], vid = m[3]
        let player = try await Net.html(playerURL, referer: item.pageURL)
        guard let vt = (RX.first("XSFTK\\.boot\\(\"[^\"]+\",\\s*\"([^\"]+)\"", in: player)?[1]
                        ?? RX.first("VT\\s*=\\s*\"([^\"]+)\"", in: player)?[1])
        else { throw AppError.message("Session not found") }
        let base = "https://\(host)/player/proto_api.php?data=\(vid)&vt=\(vt)"
        guard let keyURL = URL(string: base + "&op=key"),
              let manURL = URL(string: base + "&op=manifest") else {
            throw AppError.message("Bad URL")
        }
        let key = try await Net.data(keyURL, referer: playerURL, headers: ["X-XS-P": "1"])
        guard key.count == 16 else { throw AppError.message("Key failed") }
        let manifestEnc = try await Net.data(manURL, referer: playerURL,
                                             headers: ["X-XS-P": "1"])
        let mask = Data(SHA256.hash(data: Data("M|\(vid)|\(vt)".utf8)))
        var manifestData = Data(count: manifestEnc.count)
        for i in 0..<manifestEnc.count {
            manifestData[i] = manifestEnc[i] ^ mask[i % mask.count]
        }
        guard let obj = try JSONSerialization.jsonObject(with: manifestData) as? [String: Any]
        else { throw AppError.message("Manifest failed") }
        let preferred = preferredQuality ?? UserDefaults.standard.string(forKey: "qualityWifi") ?? "Auto"
        let order: [String]
        switch preferred {
        case "480p": order = ["480", "720", "1080"]
        case "720p": order = ["720", "480", "1080"]
        case "1080p": order = ["1080", "720", "480"]
        default: order = ["720", "1080", "480"]
        }
        for q in order {
            if let entry = obj[q] as? [String: Any],
               let n = (entry["n"] as? NSNumber)?.intValue, n > 0 {
                let durs = (entry["durs"] as? [NSNumber])?.map { $0.doubleValue } ?? []
                let session = FeetSession(host: host, vid: vid, vt: vt, key: key,
                                          quality: q, durations: durs, segmentCount: n)
                guard let url = URL(string: "feet://video/master.m3u8") else {
                    throw AppError.message("Bad URL")
                }
                return StreamInfo(url: url, isHLS: true, feet: session)
            }
        }
        throw AppError.message("No quality available")
    }
}

// AVAssetResourceLoader for feet:// playlist + decrypted segments.
final class FeetResourceLoader: NSObject, AVAssetResourceLoaderDelegate {
    let session: FeetSession
    init(session: FeetSession) { self.session = session }

    func resourceLoader(_ resourceLoader: AVAssetResourceLoader,
                        shouldWaitForLoadingOfRequestedResource loadingRequest: AVAssetResourceLoadingRequest) -> Bool {
        guard let url = loadingRequest.request.url else { return false }
        if url.path.hasSuffix("master.m3u8") {
            let data = Data(session.playlist.utf8)
            loadingRequest.contentInformationRequest?.contentType = "application/vnd.apple.mpegurl"
            loadingRequest.contentInformationRequest?.contentLength = Int64(data.count)
            loadingRequest.contentInformationRequest?.isByteRangeAccessSupported = false
            loadingRequest.dataRequest?.respond(with: data)
            loadingRequest.finishLoading()
            return true
        }
        if let idx = Int(url.lastPathComponent.replacingOccurrences(of: ".ts", with: "")) {
            Task {
                do {
                    let data = try await session.segment(idx)
                    loadingRequest.contentInformationRequest?.contentType = "video/MP2T"
                    loadingRequest.contentInformationRequest?.contentLength = Int64(data.count)
                    loadingRequest.contentInformationRequest?.isByteRangeAccessSupported = true
                    if let dr = loadingRequest.dataRequest {
                        let offset = Int(dr.requestedOffset)
                        if offset < data.count {
                            dr.respond(with: data.subdata(in: offset..<data.count))
                        }
                    }
                    loadingRequest.finishLoading()
                } catch {
                    loadingRequest.finishLoading(with: error)
                }
            }
            return true
        }
        return false
    }
}
