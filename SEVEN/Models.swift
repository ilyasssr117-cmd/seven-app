import Foundation

// Internal source identifiers only — never displayed in the UI.
enum SourceID: String, Codable, CaseIterable, Hashable {
    case mpl, ic, xf, xx, ut, gs, ft
    var label: String {
        switch self {
        case .mpl: return "Source 1"
        case .ic: return "Source 2"
        case .xf: return "Source 3"
        case .xx: return "Source 4"
        case .ut: return "Source 5"
        case .gs: return "Source 6"
        case .ft: return "Source 7"
        }
    }
    var enabledKey: String { "src.\(rawValue)" }
    var homeReferer: String {
        switch self {
        case .mpl: return "https://tv.mypornerleak.com/"
        case .ic: return "https://internetchicks.com/"
        case .xf: return "https://x-fetish.tube/"
        case .xx: return "https://x-x-x.tube/"
        case .ut: return "https://ultrathots.com/"
        case .gs: return "https://goonersimps.com/"
        case .ft: return "https://feettube.net/"
        }
    }
    var isEnabled: Bool {
        UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? true
    }
}

struct VideoItem: Identifiable, Codable, Hashable {
    var source: SourceID
    var pageURL: String
    var title: String
    var thumb: String?
    var duration: String?
    var views: String?
    var rating: String?
    var modelName: String?
    var modelSlug: String?
    var tags: [String] = []
    var publishedAt: Date? = nil
    var id: String { source.rawValue + "|" + pageURL }

    init(source: SourceID, pageURL: String, title: String, thumb: String? = nil,
         duration: String? = nil, views: String? = nil, rating: String? = nil,
         modelName: String? = nil, modelSlug: String? = nil, tags: [String] = [],
         publishedAt: Date? = nil) {
        self.source = source
        self.pageURL = pageURL
        self.title = title
        self.thumb = thumb
        self.duration = duration
        self.views = views
        self.rating = rating
        self.modelName = modelName
        self.modelSlug = modelSlug
        self.tags = tags
        self.publishedAt = publishedAt
    }

    private enum CodingKeys: String, CodingKey {
        case source, pageURL, title, thumb, duration, views, rating
        case modelName, modelSlug, tags, publishedAt
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        source = try values.decode(SourceID.self, forKey: .source)
        pageURL = try values.decode(String.self, forKey: .pageURL)
        title = try values.decode(String.self, forKey: .title)
        thumb = try values.decodeIfPresent(String.self, forKey: .thumb)
        duration = try values.decodeIfPresent(String.self, forKey: .duration)
        views = try values.decodeIfPresent(String.self, forKey: .views)
        rating = try values.decodeIfPresent(String.self, forKey: .rating)
        modelName = try values.decodeIfPresent(String.self, forKey: .modelName)
        modelSlug = try values.decodeIfPresent(String.self, forKey: .modelSlug)
        tags = try values.decodeIfPresent([String].self, forKey: .tags) ?? []
        publishedAt = try values.decodeIfPresent(Date.self, forKey: .publishedAt)
    }
}

struct ModelRef: Identifiable, Hashable, Codable {
    var source: SourceID
    var name: String
    var slug: String
    var videoCount: String?
    var thumb: String?
    var id: String { source.rawValue + "|" + slug }
}

struct StreamInfo {
    var url: URL
    var isHLS: Bool
    var referer: String?
    var qualities: [(label: String, url: URL)] = []
    var feet: FeetSession? = nil
    var headers: [String: String] = [:]
}

enum AppError: LocalizedError {
    case message(String)
    var errorDescription: String? {
        switch self { case .message(let m): return m }
    }
}
