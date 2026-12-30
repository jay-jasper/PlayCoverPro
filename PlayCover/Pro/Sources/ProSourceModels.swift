//
//  ProSourceModels.swift
//  PlayCover
//

import Foundation

public enum ProDownloadSpec: Codable, Hashable, Sendable {
    case direct(url: URL, headers: [String: String])
    case webPage(url: URL, hint: String?)

    public var primaryURL: URL {
        switch self {
        case .direct(let url, _), .webPage(let url, _):
            return url
        }
    }
}

public struct ProStoreAppItem: Identifiable, Codable, Hashable, Sendable {
    public var id: String { "\(sourceID)::\(bundleID)::\(version)" }
    public var bundleID: String
    public var name: String
    public var version: String
    public var buildNumber: String?
    public var iconURL: URL?
    public var itunesLookupURL: URL?
    public var downloadSpec: ProDownloadSpec
    public var sizeBytes: Int64?
    public var sourceID: String
    public var sourceName: String
    public var category: String?
    public var releaseNotes: String?
    public var updatedAt: Date?

    public var isDirectDownload: Bool {
        if case .direct = downloadSpec { return true }
        return false
    }

    public init(
        bundleID: String,
        name: String,
        version: String,
        buildNumber: String? = nil,
        iconURL: URL? = nil,
        itunesLookupURL: URL? = nil,
        downloadSpec: ProDownloadSpec,
        sizeBytes: Int64? = nil,
        sourceID: String,
        sourceName: String,
        category: String? = nil,
        releaseNotes: String? = nil,
        updatedAt: Date? = nil
    ) {
        self.bundleID = bundleID
        self.name = name
        self.version = version
        self.buildNumber = buildNumber
        self.iconURL = iconURL
        self.itunesLookupURL = itunesLookupURL
        self.downloadSpec = downloadSpec
        self.sizeBytes = sizeBytes
        self.sourceID = sourceID
        self.sourceName = sourceName
        self.category = category
        self.releaseNotes = releaseNotes
        self.updatedAt = updatedAt
    }
}

public struct ProAggregatedApp: Identifiable, Hashable, Sendable {
    public var id: String { bundleID }
    public var bundleID: String
    public var name: String
    public var iconURL: URL?
    public var category: String?
    public var latestVersion: String
    public var releaseNotes: String?
    public var variants: [ProStoreAppItem]

    /// `variants` is sorted newest first. A direct link only wins among variants of the newest version,
    /// otherwise an outdated direct link would hide an available update.
    public var recommendedVariant: ProStoreAppItem {
        let newest = variants[0]
        return variants.first(where: {
            $0.isDirectDownload && !ProSemVer.isVersion(
                newest.version,
                newerThan: $0.version,
                candidateBuild: newest.buildNumber,
                currentBuild: $0.buildNumber
            )
        }) ?? newest
    }

    /// Whether the variant that would actually be installed is a direct link.
    public var hasDirectDownload: Bool { recommendedVariant.isDirectDownload }
}

public struct ProSourceRule: Codable, Identifiable, Hashable, Sendable {
    public var id: String
    public var name: String
    public var enabled: Bool
    public var listURL: String
    public var searchURLTemplate: String? // e.g. "https://example.com/search?q={{query}}"
    public var itemSelector: String
    public var nameSelector: String
    public var versionSelector: String?
    public var bundleIDSelector: String?
    public var linkSelector: String
    public var iconSelector: String?
    public var isDirectDownload: Bool
    public var jsPostProcess: String?

    public init(
        id: String = UUID().uuidString,
        name: String,
        enabled: Bool = true,
        listURL: String,
        searchURLTemplate: String? = nil,
        itemSelector: String,
        nameSelector: String,
        versionSelector: String? = nil,
        bundleIDSelector: String? = nil,
        linkSelector: String,
        iconSelector: String? = nil,
        isDirectDownload: Bool = false,
        jsPostProcess: String? = nil
    ) {
        self.id = id
        self.name = name
        self.enabled = enabled
        self.listURL = listURL
        self.searchURLTemplate = searchURLTemplate
        self.itemSelector = itemSelector
        self.nameSelector = nameSelector
        self.versionSelector = versionSelector
        self.bundleIDSelector = bundleIDSelector
        self.linkSelector = linkSelector
        self.iconSelector = iconSelector
        self.isDirectDownload = isDirectDownload
        self.jsPostProcess = jsPostProcess
    }
}

public struct ProCustomRepo: Codable, Identifiable, Hashable, Sendable {
    public var id: String
    public var name: String
    public var url: String
    public var enabled: Bool

    public init(id: String = UUID().uuidString, name: String, url: String, enabled: Bool = true) {
        self.id = id
        self.name = name
        self.url = url
        self.enabled = enabled
    }
}

public protocol ProSourceProvider: Sendable {
    var id: String { get }
    var displayName: String { get }
    func fetchCatalog() async throws -> [ProStoreAppItem]
    func search(query: String) async throws -> [ProStoreAppItem]
}

public struct ProSourceHealth: Codable, Hashable, Sendable {
    public var sourceID: String
    public var displayName: String
    public var appCount: Int
    public var lastError: String?
    public var lastCheckedAt: Date?

    public var isOnline: Bool { lastError == nil }

    public init(
        sourceID: String,
        displayName: String,
        appCount: Int = 0,
        lastError: String? = nil,
        lastCheckedAt: Date? = nil
    ) {
        self.sourceID = sourceID
        self.displayName = displayName
        self.appCount = appCount
        self.lastError = lastError
        self.lastCheckedAt = lastCheckedAt
    }
}

public enum ProSourceURL {
    public static func normalize(_ raw: String) -> String? {
        var trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if !trimmed.lowercased().hasPrefix("http://") && !trimmed.lowercased().hasPrefix("https://") {
            trimmed = "https://\(trimmed)"
        }
        guard let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = url.host,
              !host.isEmpty else {
            return nil
        }
        return url.absoluteString
    }

    public static func looksLikePackageLink(_ raw: String) -> Bool {
        guard let normalized = normalize(raw), let url = URL(string: normalized) else { return false }
        let path = url.path.lowercased()
        let absolute = normalized.lowercased()
        return path.hasSuffix(".ipa")
            || path.hasSuffix(".zip")
            || absolute.contains(".ipa?")
            || absolute.contains(".zip?")
    }

    public static func canonicalKey(_ raw: String) -> String {
        (normalize(raw) ?? raw.trimmingCharacters(in: .whitespacesAndNewlines)).lowercased()
    }
}

public enum ProRepoListCodec {
    public static func decode(_ data: Data) throws -> [ProCustomRepo] {
        try JSONDecoder().decode([ProCustomRepo].self, from: data)
    }

    public static func encode(_ repos: [ProCustomRepo]) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(repos)
    }

    public static func merge(existing: [ProCustomRepo], incoming: [ProCustomRepo]) -> [ProCustomRepo] {
        var result = existing
        var seen = Set(existing.map { ProSourceURL.canonicalKey($0.url) })
        for repo in incoming {
            let key = ProSourceURL.canonicalKey(repo.url)
            guard !key.isEmpty, !seen.contains(key) else { continue }
            seen.insert(key)
            result.append(repo)
        }
        return result
    }
}

// MARK: - Semantic Version Comparison
public struct ProSemVer: Comparable, Sendable {
    public let components: [Int]
    public let raw: String

    public init(_ string: String) {
        self.raw = string
        var cleaned = Substring(string.trimmingCharacters(in: .whitespacesAndNewlines))
        if let first = cleaned.first, first == "v" || first == "V" {
            cleaned = cleaned.dropFirst()
        }
        let numericPart = cleaned.split(separator: "-").first ?? cleaned
        // Only the leading run of digits counts: "3b4" is 3, not 34
        self.components = numericPart.split(separator: ".").map { part in
            let digits = part.drop(while: { !$0.isASCII || !$0.isNumber })
                .prefix(while: { $0.isASCII && $0.isNumber })
            return Int(digits) ?? 0
        }
    }

    /// Consistent with `<`: ignores the raw spelling and trailing zeros ("v1.2" == "1.2.0").
    public static func == (lhs: ProSemVer, rhs: ProSemVer) -> Bool {
        !(lhs < rhs) && !(rhs < lhs)
    }

    public static func < (lhs: ProSemVer, rhs: ProSemVer) -> Bool {
        let count = max(lhs.components.count, rhs.components.count)
        for i in 0..<count {
            let l = i < lhs.components.count ? lhs.components[i] : 0
            let r = i < rhs.components.count ? rhs.components[i] : 0
            if l != r { return l < r }
        }
        return false
    }

    public static func isVersion(_ candidate: String, newerThan current: String, candidateBuild: String? = nil, currentBuild: String? = nil) -> Bool {
        let cVer = ProSemVer(candidate)
        let curVer = ProSemVer(current)
        if cVer != curVer {
            return cVer > curVer
        }
        if let cb = candidateBuild, let curb = currentBuild, !cb.isEmpty, !curb.isEmpty {
            return ProSemVer(cb) > ProSemVer(curb)
        }
        return false
    }
}
