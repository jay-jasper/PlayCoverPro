//
//  ProAppStoreCatalog.swift
//  PlayCover
//

import Foundation

/// Public App Store information about one app in one region.
struct ProAppStoreListing: Decodable, Identifiable, Hashable, Sendable {
    let trackId: UInt64
    let bundleId: String
    let trackName: String
    var version: String?
    var artworkUrl100: String?
    var artworkUrl512: String?
    var primaryGenreName: String?
    var genres: [String]?
    var sellerName: String?
    var description: String?
    var releaseNotes: String?
    var currentVersionReleaseDate: String?
    var minimumOsVersion: String?
    var fileSizeBytes: String?
    var contentAdvisoryRating: String?
    var averageUserRating: Double?
    var userRatingCount: Int?
    var formattedPrice: String?
    var screenshotUrls: [String]?
    var ipadScreenshotUrls: [String]?
    var trackViewUrl: String?

    var id: UInt64 { trackId }
    var iconURL: URL? { (artworkUrl512 ?? artworkUrl100).flatMap(URL.init(string:)) }
    var storeURL: URL? { trackViewUrl.flatMap(URL.init(string:)) }
    /// `genres` is localized for the region, `primaryGenreName` is always English.
    var category: String? { genres?.first ?? primaryGenreName }
    var sizeBytes: Int64? { fileSizeBytes.flatMap { Int64($0) } }
    var releaseDate: Date? { currentVersionReleaseDate.flatMap { ISO8601DateFormatter().date(from: $0) } }

    var screenshots: [URL] {
        var seen = Set<URL>()
        return ((screenshotUrls ?? []) + (ipadScreenshotUrls ?? []))
            .compactMap(URL.init(string:))
            .filter { $0.scheme == "https" && seen.insert($0).inserted }
    }
}

enum ProAppStoreCatalog {
    static let regions: [(code: String, name: String)] = [
        ("cn", "中国大陆"), ("hk", "中国香港"), ("tw", "中国台湾"), ("mo", "中国澳门"), ("us", "美国"),
        ("jp", "日本"), ("kr", "韩国"), ("sg", "新加坡"), ("my", "马来西亚"), ("th", "泰国"), ("vn", "越南"),
        ("gb", "英国"), ("de", "德国"), ("fr", "法国"), ("ca", "加拿大"), ("au", "澳大利亚"), ("tr", "土耳其")
    ]

    static func regionName(_ code: String) -> String {
        regions.first { $0.code == code }?.name ?? code.uppercased()
    }

    /// Accepts a name, a numeric App ID, a bundle ID or an App Store link.
    static func endpoint(for input: String, region: String, limit: Int = 25) -> URL? {
        let term = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !term.isEmpty else { return nil }

        let key: String
        var value = term
        if let link = URLComponents(string: term), let host = link.host?.lowercased(),
           host == "apps.apple.com" || host == "itunes.apple.com" {
            guard let part = link.path.split(separator: "/").last(where: { $0.hasPrefix("id") }),
                  UInt64(part.dropFirst(2)) != nil else { return nil }
            key = "id"
            value = String(part.dropFirst(2))
        } else if term.count >= 6, UInt64(term) != nil {
            key = "id"
        } else if term.range(of: #"^[A-Za-z0-9-]+(\.[A-Za-z0-9_-]+){2,}$"#, options: .regularExpression) != nil {
            key = "bundleId"
        } else {
            key = "term"
        }
        let path = key == "term" ? "search" : "lookup"
        let query = "\(key)=\(value.proQueryValueEncoded)&country=\(region.proQueryValueEncoded)&entity=software&limit=\(limit)"
        return URL(string: "https://itunes.apple.com/\(path)?\(query)")
    }

    /// One unusable entry must not hide the others.
    static func parse(_ data: Data) throws -> [ProAppStoreListing] {
        struct Entry: Decodable {
            let listing: ProAppStoreListing?
            init(from decoder: Decoder) throws { listing = try? ProAppStoreListing(from: decoder) }
        }
        struct Response: Decodable { let results: [Entry] }
        return try JSONDecoder().decode(Response.self, from: data).results.compactMap(\.listing)
    }
}
