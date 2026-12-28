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
    var id: String { source.rawValue + "|" + pageURL }
}

struct ModelRef: Identifiable, Hashable {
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
}

enum AppError: LocalizedError {
    case message(String)
    var errorDescription: String? {
        switch self { case .message(let m): return m }
    }
}
