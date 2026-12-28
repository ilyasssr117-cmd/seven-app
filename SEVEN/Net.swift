import Foundation

enum Net {
    static let ua = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_7 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.7 Mobile/15E148 Safari/604.1"

    static let session: URLSession = {
        let c = URLSessionConfiguration.default
        c.httpCookieStorage = .shared
        c.httpCookieAcceptPolicy = .always
        c.requestCachePolicy = .reloadIgnoringLocalCacheData
        c.timeoutIntervalForRequest = 30
        return URLSession(configuration: c)
    }()

    static func request(_ url: URL, referer: String? = nil, method: String = "GET",
                        body: Data? = nil, headers: [String: String] = [:]) -> URLRequest {
        var r = URLRequest(url: url)
        r.httpMethod = method
        r.httpBody = body
        r.setValue(ua, forHTTPHeaderField: "User-Agent")
        r.setValue("text/html,application/xhtml+xml,application/json;q=0.9,*/*;q=0.8",
                   forHTTPHeaderField: "Accept")
        r.setValue("en-US,en;q=0.9", forHTTPHeaderField: "Accept-Language")
        if let referer { r.setValue(referer, forHTTPHeaderField: "Referer") }
        for (k, v) in headers { r.setValue(v, forHTTPHeaderField: k) }
        return r
    }

    static func data(_ url: URL, referer: String? = nil, method: String = "GET",
                     body: Data? = nil, headers: [String: String] = [:]) async throws -> Data {
        let (d, resp) = try await session.data(for: request(url, referer: referer,
                                                            method: method, body: body,
                                                            headers: headers))
        if let http = resp as? HTTPURLResponse, http.statusCode >= 400 {
            throw AppError.message("HTTP \(http.statusCode)")
        }
        return d
    }

    static func html(_ urlString: String, referer: String? = nil) async throws -> String {
        guard let url = URL(string: urlString) else { throw AppError.message("Bad URL") }
        let d = try await data(url, referer: referer)
        return String(data: d, encoding: .utf8) ?? String(decoding: d, as: UTF8.self)
    }
}

// MARK: - HTML helpers (regex only, patterns proven in audit reports)

enum RX {
    static func all(_ pattern: String, in s: String) -> [[String]] {
        guard let re = try? NSRegularExpression(pattern: pattern,
                                                options: [.caseInsensitive, .dotMatchesLineSeparators])
        else { return [] }
        let ns = s as NSString
        return re.matches(in: s, range: NSRange(location: 0, length: ns.length)).map { m in
            (0..<m.numberOfRanges).map { i in
                let r = m.range(at: i)
                return r.location == NSNotFound ? "" : ns.substring(with: r)
            }
        }
    }
    static func first(_ pattern: String, in s: String) -> [String]? { all(pattern, in: s).first }

    static func clean(_ s: String) -> String {
        var t = s.replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
        let entities = ["&amp;": "&", "&#038;": "&", "&quot;": "\"", "&#039;": "'",
                        "&apos;": "'", "&lt;": "<", "&gt;": ">", "&nbsp;": " ",
                        "&#8211;": "–", "&#8217;": "’"]
        for (k, v) in entities { t = t.replacingOccurrences(of: k, with: v) }
        t = t.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
        return t.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func slugify(_ s: String) -> String {
        s.lowercased()
            .replacingOccurrences(of: "[^a-z0-9]+", with: "-", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: "-"))
    }
    static func deslug(_ s: String) -> String {
        s.split(separator: "-").map { $0.capitalized }.joined(separator: " ")
    }
    static func query(_ s: String) -> String {
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "&=+")
        return s.addingPercentEncoding(withAllowedCharacters: allowed) ?? s
    }
    static func pathQuery(_ s: String) -> String {
        var allowed = CharacterSet.urlPathAllowed
        allowed.remove(charactersIn: "/")
        return s.addingPercentEncoding(withAllowedCharacters: allowed) ?? s
    }
}
