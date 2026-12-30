//
//  ProSourceEngine.swift
//  PlayCover
//

import Foundation
import JavaScriptCore
import SwiftSoup

// MARK: - Shared HTTP helper
enum ProHTTP {
    /// `URLSession` does not throw on 4xx/5xx, which would otherwise be parsed as an empty catalog.
    static func data(for request: URLRequest) async throws -> Data {
        let (data, response) = try await URLSession.shared.data(for: request)
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw NSError(domain: "ProSourceEngine", code: http.statusCode, userInfo: [
                NSLocalizedDescriptionKey: "服务器返回 HTTP \(http.statusCode)"
            ])
        }
        return data
    }
}

// MARK: - App Store Metadata Enricher (iTunes Search/Lookup API)
public struct ProITunesMetadata: Codable, Sendable {
    public let bundleId: String
    public let trackName: String
    public let artworkUrl512: String?
    public let artworkUrl100: String?
    public let primaryGenreName: String?
    public let version: String?
    public let releaseNotes: String?
    public let cachedAt: Date
}

actor ProAppStoreMetadataEnricher {
    static let shared = ProAppStoreMetadataEnricher()

    private var cache: [String: ProITunesMetadata] = [:]
    private var misses: [String: Date] = [:]
    private var inFlight: [String: Task<ProITunesMetadata?, Never>] = [:]
    private var persistTask: Task<Void, Never>?
    private let ttl: TimeInterval = 24 * 3600
    private let missTTL: TimeInterval = 10 * 60

    init() {
        if let data = try? Data(contentsOf: ProPaths.metadataCacheURL),
           let decoded = try? JSONDecoder().decode([String: ProITunesMetadata].self, from: data) {
            cache = decoded
        }
    }

    func lookup(itunesLookupURL: URL) async -> ProITunesMetadata? {
        await lookup(key: "url:\(itunesLookupURL.absoluteString)", url: itunesLookupURL)
    }

    func lookup(bundleID: String, region: String = "cn") async -> ProITunesMetadata? {
        let query = "bundleId=\(bundleID.proQueryValueEncoded)&country=\(region.proQueryValueEncoded)"
        guard let url = URL(string: "https://itunes.apple.com/lookup?\(query)") else { return nil }
        return await lookup(key: "\(region):\(bundleID)", url: url)
    }

    /// Cached lookup. Concurrent requests for the same key share one network call, and misses are
    /// remembered for a short while so every refresh does not repeat them.
    private func lookup(key: String, url: URL) async -> ProITunesMetadata? {
        if let existing = cache[key], Date().timeIntervalSince(existing.cachedAt) < ttl {
            return existing
        }
        if let missedAt = misses[key], Date().timeIntervalSince(missedAt) < missTTL {
            return cache[key]
        }
        if let running = inFlight[key] {
            return await running.value
        }
        let request = Task { () -> ProITunesMetadata? in
            guard let data = try? await ProHTTP.data(for: URLRequest(url: url)) else { return nil }
            return parseITunesResponse(data: data).first
        }
        inFlight[key] = request
        let meta = await request.value
        inFlight[key] = nil
        if let meta {
            cache[key] = meta
            misses[key] = nil
            schedulePersist()
            return meta
        }
        misses[key] = Date()
        return cache[key]
    }

    private func parseITunesResponse(data: Data) -> [ProITunesMetadata] {
        struct Wrapper: Decodable {
            struct Entry: Decodable {
                let bundleId: String?
                let trackName: String?
                let artworkUrl512: String?
                let artworkUrl100: String?
                let primaryGenreName: String?
                let version: String?
                let releaseNotes: String?
            }
            let results: [Entry]
        }
        guard let wrapper = try? JSONDecoder().decode(Wrapper.self, from: data) else { return [] }
        let now = Date()
        return wrapper.results.compactMap { entry in
            guard let bid = entry.bundleId, let name = entry.trackName else { return nil }
            return ProITunesMetadata(
                bundleId: bid,
                trackName: name,
                artworkUrl512: entry.artworkUrl512,
                artworkUrl100: entry.artworkUrl100,
                primaryGenreName: entry.primaryGenreName,
                version: entry.version,
                releaseNotes: entry.releaseNotes,
                cachedAt: now
            )
        }
    }

    /// A refresh performs up to 60 lookups; write the file once instead of once per lookup.
    private func schedulePersist() {
        guard persistTask == nil else { return }
        persistTask = Task {
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            persistTask = nil
            persistCache()
        }
    }

    private func persistCache() {
        if let data = try? JSONEncoder().encode(cache) {
            try? data.write(to: ProPaths.metadataCacheURL, options: .atomic)
        }
    }
}

// MARK: - JSON Repo Provider (PlayCover + AltStore format)
struct ProJSONRepoProvider: ProSourceProvider {
    let id: String
    let displayName: String
    let repoURL: URL

    func fetchCatalog() async throws -> [ProStoreAppItem] {
        var req = URLRequest(url: repoURL)
        req.timeoutInterval = 10
        let data = try await ProHTTP.data(for: req)
        return try Self.parseJSON(data: data, sourceID: id, sourceName: displayName)
    }

    func search(query: String) async throws -> [ProStoreAppItem] {
        let all = try await fetchCatalog()
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return all }
        return all.filter {
            $0.name.lowercased().contains(q) || $0.bundleID.lowercased().contains(q)
        }
    }

    static func parseJSON(data: Data, sourceID: String, sourceName: String) throws -> [ProStoreAppItem] {
        let obj = try JSONSerialization.jsonObject(with: data)

        // Format 1: PlayCover native array of objects [{ bundleID, name, version, link, itunesLookup }]
        if let arr = obj as? [[String: Any]] {
            return arr.compactMap { dict in
                parseEntry(dict, sourceID: sourceID, sourceName: sourceName)
            }
        }

        // Format 2: PlayCover wrapped SourceJSON { name, data: [...] }
        if let root = obj as? [String: Any], let dataArr = root["data"] as? [[String: Any]] {
            let resolvedName = (root["name"] as? String) ?? sourceName
            return dataArr.compactMap { dict in
                parseEntry(dict, sourceID: sourceID, sourceName: resolvedName)
            }
        }

        // Format 3: AltStore / SideStore wrapped { name, apps: [...] }
        if let root = obj as? [String: Any], let apps = root["apps"] as? [[String: Any]] {
            let resolvedName = (root["name"] as? String) ?? sourceName
            return apps.compactMap { dict in
                parseEntry(dict, sourceID: sourceID, sourceName: resolvedName)
            }
        }

        throw NSError(domain: "ProSourceEngine", code: 1, userInfo: [
            NSLocalizedDescriptionKey: "无法识别的源格式"
        ])
    }

    private static func parseEntry(_ dict: [String: Any], sourceID: String, sourceName: String) -> ProStoreAppItem? {
        let bundleID = (dict["bundleID"] as? String) ?? (dict["bundleIdentifier"] as? String) ?? ""
        let name = (dict["name"] as? String) ?? bundleID
        guard !bundleID.isEmpty || !name.isEmpty else { return nil }

        let versions = dict["versions"] as? [[String: Any]]
        let latestVersionDict = versions?.first
        let version = (dict["version"] as? String) ?? (latestVersionDict?["version"] as? String) ?? "1.0.0"
        let build = (dict["buildVersion"] as? String) ?? (latestVersionDict?["buildVersion"] as? String)
        let linkStr = (dict["link"] as? String)
            ?? (dict["downloadURL"] as? String)
            ?? (latestVersionDict?["downloadURL"] as? String)
            ?? ""
        guard let url = URL(string: linkStr) else { return nil }

        let iconStr = (dict["iconURL"] as? String) ?? (dict["icon"] as? String)
        let lookupStr = dict["itunesLookup"] as? String
        let size = (dict["size"] as? Int64) ?? (latestVersionDict?["size"] as? Int64)
        let notes = (dict["versionDescription"] as? String)
            ?? (dict["localizedDescription"] as? String)
            ?? (latestVersionDict?["localizedDescription"] as? String)

        // All JSON repo download links are tried directly first (supporting 302 redirects & tokenized links);
        // ProDownloadEngine automatically falls back to WebDownloadSniffer ONLY if the server returns text/html.
        let spec: ProDownloadSpec = .direct(url: url, headers: [:])

        return ProStoreAppItem(
            bundleID: bundleID.isEmpty ? "unknown.\(ProStableID.hash(name))" : bundleID,
            name: name,
            version: version,
            buildNumber: build,
            iconURL: iconStr.flatMap(URL.init(string:)),
            itunesLookupURL: lookupStr.flatMap(URL.init(string:)),
            downloadSpec: spec,
            sizeBytes: size,
            sourceID: sourceID,
            sourceName: sourceName,
            category: dict["category"] as? String,
            releaseNotes: notes
        )
    }
}

// MARK: - Rule-Based HTML / JS Provider (External Hot-Reloadable Rules)
struct ProRuleBasedProvider: ProSourceProvider {
    let rule: ProSourceRule
    var id: String { rule.id }
    var displayName: String { rule.name }

    func fetchCatalog() async throws -> [ProStoreAppItem] {
        guard let url = URL(string: rule.listURL) else { return [] }
        return try await fetchAndParse(url: url)
    }

    func search(query: String) async throws -> [ProStoreAppItem] {
        if let tmpl = rule.searchURLTemplate,
           let url = URL(string: tmpl.replacingOccurrences(of: "{{query}}", with: query.proQueryValueEncoded)) {
            return try await fetchAndParse(url: url)
        }
        let all = try await fetchCatalog()
        let q = query.lowercased()
        return q.isEmpty ? all : all.filter { $0.name.lowercased().contains(q) || $0.bundleID.lowercased().contains(q) }
    }

    private func fetchAndParse(url: URL) async throws -> [ProStoreAppItem] {
        var req = URLRequest(url: url)
        req.timeoutInterval = 10
        req.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 14_0) AppleWebKit/605.1.15", forHTTPHeaderField: "User-Agent")
        let data = try await ProHTTP.data(for: req)
        guard let html = String(data: data, encoding: .utf8) else { return [] }

        let doc = try SwiftSoup.parse(html, url.absoluteString)
        let elements = try doc.select(rule.itemSelector)
        var results: [ProStoreAppItem] = []

        for el in elements.array() {
            let rawName = (try? el.select(rule.nameSelector).first()?.text())?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard !rawName.isEmpty else { continue }

            let rawLink = (try? el.select(rule.linkSelector).first()?.attr("abs:href")) ?? ""
            let finalLink = applyJS(rule.jsPostProcess, input: rawLink) ?? rawLink
            guard let linkURL = URL(string: finalLink) else { continue }

            let version = rule.versionSelector.flatMap { try? el.select($0).first()?.text() } ?? "1.0.0"
            let bid = rule.bundleIDSelector.flatMap { try? el.select($0).first()?.text() }
                ?? "rule.\(rule.id).\(rawName.lowercased().filter { $0.isLetter || $0.isNumber })"
            let iconStr = rule.iconSelector.flatMap { try? el.select($0).first()?.attr("abs:src") }

            let spec: ProDownloadSpec = rule.isDirectDownload
                ? .direct(url: linkURL, headers: ["Referer": url.absoluteString])
                : .webPage(url: linkURL, hint: rule.name)

            results.append(ProStoreAppItem(
                bundleID: bid,
                name: rawName,
                version: version,
                iconURL: iconStr.flatMap(URL.init(string:)),
                downloadSpec: spec,
                sourceID: rule.id,
                sourceName: rule.name
            ))
        }
        return results
    }

    private func applyJS(_ script: String?, input: String) -> String? {
        guard let script, !script.isEmpty, let ctx = JSContext() else { return nil }
        ctx.setObject(input, forKeyedSubscript: "input" as NSString)
        let val = ctx.evaluateScript(script)
        return val?.isString == true ? val?.toString() : nil
    }
}

// MARK: - Open-Source GitHub Releases IPA Provider
struct ProGitHubReleaseRepo: Codable, Identifiable, Hashable, Sendable {
    var id: String { ownerRepo }
    let name: String
    let ownerRepo: String // e.g. "Aidoku/Aidoku"
    let bundleID: String
    let category: String
    /// Which IPA to take when a release has several, e.g. builds for other kinds of devices.
    var assetName: String?

    func preferredAsset(in names: [String]) -> Int? {
        let ipas = names.indices.filter { names[$0].lowercased().hasSuffix(".ipa") }
        return ipas.first { names[$0].lowercased() == assetName?.lowercased() } ?? ipas.first
    }
}

struct ProGitHubRelease: Codable, Sendable {
    let tag: String
    let notes: String?
    /// nil when the latest release has no IPA attached.
    let ipaURL: URL?
    let sizeBytes: Int64?
    let fetchedAt: Date
}

/// Latest releases, cached on disk. The GitHub API allows only 60 anonymous requests per hour and IP
/// address, so it is asked rarely and the public release page is used once the quota is gone.
actor ProGitHubReleaseStore {
    static let shared = ProGitHubReleaseStore()

    private var cache: [String: ProGitHubRelease]
    private var apiBlockedUntil: Date?
    private let ttl: TimeInterval = 6 * 3600

    private init() {
        cache = (try? Data(contentsOf: ProPaths.githubReleasesCacheURL))
            .flatMap { try? JSONDecoder().decode([String: ProGitHubRelease].self, from: $0) } ?? [:]
    }

    func latest(_ repo: ProGitHubReleaseRepo) async -> ProGitHubRelease? {
        let ownerRepo = repo.ownerRepo
        if let cached = cache[ownerRepo], Date().timeIntervalSince(cached.fetchedAt) < ttl { return cached }
        var release = await fetchFromAPI(repo)
        if release == nil { release = await fetchFromWebPage(repo) }
        // An outdated release is still installable, so prefer it to nothing
        guard let release else { return cache[ownerRepo] }
        cache[ownerRepo] = release
        if let data = try? JSONEncoder().encode(cache) {
            try? data.write(to: ProPaths.githubReleasesCacheURL, options: .atomic)
        }
        return release
    }

    private func fetchFromAPI(_ repo: ProGitHubReleaseRepo) async -> ProGitHubRelease? {
        if let apiBlockedUntil, apiBlockedUntil > Date() { return nil }
        guard let url = URL(string: "https://api.github.com/repos/\(repo.ownerRepo)/releases/latest") else { return nil }
        var request = URLRequest(url: url, timeoutInterval: 8)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("PlayCoverPro/1.0", forHTTPHeaderField: "User-Agent")

        struct Response: Decodable {
            struct Asset: Decodable {
                let name: String
                let size: Int64?
                let browser_download_url: String
            }
            let tag_name: String
            let body: String?
            let assets: [Asset]?
        }

        guard let (data, response) = try? await URLSession.shared.data(for: request),
              let http = response as? HTTPURLResponse else { return nil }
        if http.statusCode == 403 || http.statusCode == 429 {
            let reset = http.value(forHTTPHeaderField: "x-ratelimit-reset").flatMap(TimeInterval.init)
            apiBlockedUntil = reset.map(Date.init(timeIntervalSince1970:)) ?? Date().addingTimeInterval(3600)
            return nil
        }
        guard (200...299).contains(http.statusCode),
              let release = try? JSONDecoder().decode(Response.self, from: data) else { return nil }
        let assets = release.assets ?? []
        let ipa = repo.preferredAsset(in: assets.map(\.name)).map { assets[$0] }
        return ProGitHubRelease(
            tag: release.tag_name, notes: release.body,
            ipaURL: ipa.flatMap { URL(string: $0.browser_download_url) }, sizeBytes: ipa?.size, fetchedAt: Date()
        )
    }

    /// `releases/latest` redirects to the tag; the asset list is a separate HTML fragment. Neither uses API quota.
    private func fetchFromWebPage(_ repo: ProGitHubReleaseRepo) async -> ProGitHubRelease? {
        let base = "https://github.com/\(repo.ownerRepo)/releases"
        guard let latestURL = URL(string: "\(base)/latest"),
              let (_, response) = try? await URLSession.shared.data(for: URLRequest(url: latestURL, timeoutInterval: 12)),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let finalURL = response.url?.absoluteString,
              let marker = finalURL.range(of: "/releases/tag/") else { return nil }
        let encodedTag = String(finalURL[marker.upperBound...])
        guard let assetsURL = URL(string: "\(base)/expanded_assets/\(encodedTag)"),
              let data = try? await ProHTTP.data(for: URLRequest(url: assetsURL, timeoutInterval: 12)) else { return nil }
        let html = String(decoding: data, as: UTF8.self)
        let pattern = #"(?<=href=")[^"]+/releases/download/[^"]+\.ipa(?=")"#
        let links = (try? NSRegularExpression(pattern: pattern, options: .caseInsensitive))?
            .matches(in: html, range: NSRange(html.startIndex..., in: html))
            .compactMap { Range($0.range, in: html).flatMap { URL(string: String(html[$0]), relativeTo: assetsURL)?.absoluteURL } } ?? []
        return ProGitHubRelease(
            tag: encodedTag.removingPercentEncoding ?? encodedTag, notes: nil,
            ipaURL: repo.preferredAsset(in: links.map(\.lastPathComponent)).map { links[$0] },
            sizeBytes: nil, fetchedAt: Date()
        )
    }
}

struct ProGitHubReleasesProvider: ProSourceProvider {
    static let sourceID = "pro.github.releases"
    static let sourceName = "GitHub 开源直链"

    let repos: [ProGitHubReleaseRepo]
    var id: String { Self.sourceID }
    var displayName: String { Self.sourceName }

    func fetchCatalog() async throws -> [ProStoreAppItem] {
        var results: [ProStoreAppItem] = []
        var reached = 0
        await withTaskGroup(of: (ProGitHubReleaseRepo, ProGitHubRelease?).self) { group in
            for repo in repos {
                group.addTask { (repo, await ProGitHubReleaseStore.shared.latest(repo)) }
            }
            for await (repo, release) in group {
                guard let release else { continue }
                reached += 1
                guard let ipaURL = release.ipaURL else { continue }
                results.append(ProStoreAppItem(
                    bundleID: repo.bundleID,
                    name: repo.name,
                    version: release.tag,
                    downloadSpec: .direct(url: ipaURL, headers: [:]),
                    sizeBytes: release.sizeBytes,
                    sourceID: id,
                    sourceName: displayName,
                    category: repo.category,
                    releaseNotes: release.notes
                ))
            }
        }
        // Without this an offline machine looks like an empty, healthy source
        if reached == 0 && !repos.isEmpty {
            throw NSError(domain: "ProSourceEngine", code: 2, userInfo: [
                NSLocalizedDescriptionKey: "连不上 GitHub，请检查网络后刷新"
            ])
        }
        return results
    }

    func search(query: String) async throws -> [ProStoreAppItem] {
        let all = try await fetchCatalog()
        let q = query.lowercased()
        return q.isEmpty ? all : all.filter { $0.name.lowercased().contains(q) || $0.bundleID.lowercased().contains(q) }
    }
}

// MARK: - Main Multi-Source Aggregator Engine
@MainActor
final class ProSourceEngine: ObservableObject {
    static let shared = ProSourceEngine()

    @Published var customRepos: [ProCustomRepo] = []
    @Published var rules: [ProSourceRule] = []
    @Published var aggregatedApps: [ProAggregatedApp] = []
    @Published var appStoreSearchResults: [ProAppStoreListing] = []
    @Published var appStoreSearchMessage: String?
    @Published var isSearchingAppStore = false
    @Published var isLoading = false
    @Published var offlineSources: [String: String] = [:]
    @Published var sourceAppCounts: [String: Int] = [:]
    @Published var sourceHealth: [String: ProSourceHealth] = [:]
    @Published var selectedRegion: String = UserDefaults.standard.string(forKey: "ProStore.region") ?? "cn" {
        didSet { UserDefaults.standard.set(selectedRegion, forKey: "ProStore.region") }
    }
    @Published var isGitHubSourceEnabled = UserDefaults.standard.object(forKey: "ProStore.githubSource") as? Bool ?? true {
        didSet { UserDefaults.standard.set(isGitHubSourceEnabled, forKey: "ProStore.githubSource") }
    }
    @Published var lastRefreshAt: Date?
    @Published var lastActionMessage: String?

    /// Raw variants behind `aggregatedApps`; kept so a source that is offline retains its last known apps.
    private var catalogItems: [ProStoreAppItem] = []
    private var refreshGeneration = 0
    private var refreshTask: Task<Void, Never>?
    private var searchGeneration = 0
    /// Rule files are user-supplied, so their file name does not have to match the rule id.
    private var ruleFilesByID: [String: URL] = [:]

    static let defaultGitHubReleaseRepos: [ProGitHubReleaseRepo] = [
        ProGitHubReleaseRepo(name: "Aidoku (开源漫画)", ownerRepo: "Aidoku/Aidoku", bundleID: "xyz.skitty.Aidoku", category: "Reading"),
        ProGitHubReleaseRepo(name: "Feather (开源签名工具)", ownerRepo: "khcrysalis/Feather", bundleID: "kh.crysalis.feather", category: "Utilities"),
        ProGitHubReleaseRepo(name: "SideStore", ownerRepo: "SideStore/SideStore", bundleID: "com.SideStore.SideStore", category: "Utilities"),
        ProGitHubReleaseRepo(name: "LiveContainer", ownerRepo: "LiveContainer/LiveContainer", bundleID: "com.kdt.livecontainer", category: "Utilities", assetName: "LiveContainer.ipa"),
        ProGitHubReleaseRepo(name: "PojavLauncher (Minecraft Java)", ownerRepo: "PojavLauncherTeam/PojavLauncher_iOS", bundleID: "net.kdt.pojavlauncher", category: "Games"),
        ProGitHubReleaseRepo(name: "UTM SE (开源虚拟机)", ownerRepo: "utmapp/UTM", bundleID: "com.utmapp.UTM-SE", category: "Utilities", assetName: "UTM-SE.ipa")
    ]

    static let defaultRecommendedRepos: [ProCustomRepo] = [
        ProCustomRepo(id: "default.sidestore.community", name: "SideStore Community", url: "https://community-apps.sidestore.io/sidecommunity.json"),
        ProCustomRepo(id: "default.quantum", name: "Quantum Source", url: "https://quarksources.github.io/quantumsource.json"),
        ProCustomRepo(id: "default.playcover.official", name: "PlayCover Official", url: "https://raw.githubusercontent.com/PlayCover/PlayBook/master/resources/template_ipa_library.json"),
        ProCustomRepo(id: "default.altstore.official", name: "AltStore Official", url: "https://cdn.altstore.io/file/altstore/apps.json"),
        ProCustomRepo(id: "default.ripestore", name: "RipeStore", url: "https://raw.githubusercontent.com/RipeStore/repos/main/RipeStore.json"),
        ProCustomRepo(id: "default.provenance", name: "Provenance EMU", url: "https://provenance-emu.com/apps.json"),
        ProCustomRepo(id: "default.utm", name: "UTM Official", url: "https://alt.getutm.app"),
        ProCustomRepo(id: "default.oatmealdome", name: "OatmealDome (DolphiniOS)", url: "https://altstore.oatmealdome.me"),
        ProCustomRepo(id: "default.manicemu", name: "Manic EMU", url: "https://apps.manicemu.site/altstore"),
        ProCustomRepo(id: "default.livecontainer", name: "LiveContainer", url: "https://github.com/LiveContainer/LiveContainer/releases/download/1.0/apps.json"),
        ProCustomRepo(id: "default.stikdebug", name: "StikDebug", url: "https://stikdebug.xyz/index.json"),
        ProCustomRepo(id: "default.geode", name: "Geode iOS", url: "https://ios-repo.geode-sdk.org/altsource/main.json"),
        ProCustomRepo(id: "default.crystall1ne", name: "Crystall1ne", url: "https://alt.crystall1ne.dev"),
        ProCustomRepo(id: "default.pokemmo", name: "PokeMMO", url: "https://pokemmo.eu/altstore/"),
        ProCustomRepo(id: "default.odyssey", name: "Odyssey", url: "https://theodyssey.dev/altstore/odysseysource.json"),
        ProCustomRepo(id: "default.ppsspp", name: "PPSSPP / AltSource", url: "https://raw.githubusercontent.com/arichornlover/arichornlover.github.io/main/apps.json"),
        ProCustomRepo(id: "default.feather", name: "Feather Official", url: "https://raw.githubusercontent.com/khcrysalis/Feather/main/app-repo.json")
    ]

    private init() {
        loadCustomRepos()
        reloadRulesFromDisk()
        loadSourceHealth()
        loadCachedCatalog()
    }

    private func loadCachedCatalog() {
        if let data = try? Data(contentsOf: ProPaths.catalogCacheURL),
           let items = try? JSONDecoder().decode([ProStoreAppItem].self, from: data),
           !items.isEmpty {
            catalogItems = items
            aggregatedApps = Self.aggregate(items: items)
        }
    }

    private func saveCatalogCache(_ items: [ProStoreAppItem]) {
        Task.detached(priority: .utility) {
            if let data = try? JSONEncoder().encode(items) {
                try? data.write(to: ProPaths.catalogCacheURL, options: .atomic)
            }
        }
    }

    func loadCustomRepos() {
        let url = ProPaths.customReposURL
        if let data = try? Data(contentsOf: url) {
            // An empty list is a valid choice: only fall back to the defaults when nothing usable exists
            if let decoded = try? JSONDecoder().decode([ProCustomRepo].self, from: data) {
                customRepos = decoded
                return
            }
            let corrupt = url.appendingPathExtension("corrupt")
            try? FileManager.default.removeItem(at: corrupt)
            try? FileManager.default.moveItem(at: url, to: corrupt)
        }
        customRepos = Self.defaultRecommendedRepos
        saveCustomRepos()
    }

    func restoreDefaultRepos() {
        customRepos = ProRepoListCodec.merge(existing: customRepos, incoming: Self.defaultRecommendedRepos)
        saveCustomRepos()
        lastActionMessage = "已补齐推荐源"
        Task { await refreshAllSources() }
    }

    func toggleCustomRepo(id: String) {
        if let idx = customRepos.firstIndex(where: { $0.id == id }) {
            customRepos[idx].enabled.toggle()
            saveCustomRepos()
            Task { await refreshAllSources() }
        }
    }

    func setAllCustomReposEnabled(_ enabled: Bool) {
        for idx in customRepos.indices {
            customRepos[idx].enabled = enabled
        }
        saveCustomRepos()
        lastActionMessage = enabled ? "已启用全部 JSON 源" : "已停用全部 JSON 源"
        Task { await refreshAllSources() }
    }

    var totalEnabledSourcesCount: Int {
        let nativeCount = StoreVM.shared.sourcesList.filter(\.isEnabled).count
        let proCount = customRepos.filter(\.enabled).count
        let ruleCount = rules.filter(\.enabled).count
        return nativeCount + proCount + ruleCount
    }

    func saveCustomRepos() {
        if let data = try? JSONEncoder().encode(customRepos) {
            try? data.write(to: ProPaths.customReposURL, options: .atomic)
        }
    }

    @discardableResult
    func addCustomRepo(name: String, url: String) -> String? {
        guard let normalized = ProSourceURL.normalize(url) else {
            lastActionMessage = "源地址无效，请填写 http(s) 链接"
            return lastActionMessage
        }
        let key = ProSourceURL.canonicalKey(normalized)
        if customRepos.contains(where: { ProSourceURL.canonicalKey($0.url) == key }) {
            lastActionMessage = "该源已经在订阅列表中"
            return lastActionMessage
        }
        let resolvedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        customRepos.append(ProCustomRepo(
            name: resolvedName.isEmpty ? (URL(string: normalized)?.host ?? normalized) : resolvedName,
            url: normalized
        ))
        saveCustomRepos()
        lastActionMessage = "已添加源"
        Task { await refreshAllSources() }
        return nil
    }

    @discardableResult
    func addCustomRepos(fromBulkText text: String) -> Int {
        let lines = text.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        var added = 0
        for line in lines {
            if addCustomRepoWithoutRefresh(name: "", url: line) {
                added += 1
            }
        }
        if added > 0 {
            saveCustomRepos()
            lastActionMessage = "已批量添加 \(added) 个源"
            Task { await refreshAllSources() }
        } else {
            lastActionMessage = "没有可添加的新源"
        }
        return added
    }

    func removeCustomRepo(id: String) {
        customRepos.removeAll { $0.id == id }
        saveCustomRepos()
        lastActionMessage = "已移除源"
        Task { await refreshAllSources() }
    }

    func renameCustomRepo(id: String, name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let idx = customRepos.firstIndex(where: { $0.id == id }) else { return }
        customRepos[idx].name = trimmed
        saveCustomRepos()
    }

    func exportCustomRepos(to url: URL) throws {
        try ProRepoListCodec.encode(customRepos).write(to: url, options: .atomic)
        lastActionMessage = "源列表已导出"
    }

    @discardableResult
    func importCustomRepos(from url: URL) throws -> Int {
        let incoming = try ProRepoListCodec.decode(Data(contentsOf: url))
        let before = customRepos.count
        customRepos = ProRepoListCodec.merge(existing: customRepos, incoming: incoming)
        let added = customRepos.count - before
        saveCustomRepos()
        lastActionMessage = added > 0 ? "已导入 \(added) 个新源" : "导入完成，没有新增源"
        Task { await refreshAllSources() }
        return added
    }

    func toggleRule(id: String) {
        guard let idx = rules.firstIndex(where: { $0.id == id }) else { return }
        rules[idx].enabled.toggle()
        saveRule(rules[idx])
        Task { await refreshAllSources() }
    }

    func deleteRule(id: String) {
        do {
            try FileManager.default.removeItem(at: ruleFileURL(for: id))
            lastActionMessage = "已删除规则源"
        } catch {
            lastActionMessage = "删除规则源失败: \(error.localizedDescription)"
        }
        reloadRulesFromDisk()
        Task { await refreshAllSources() }
    }

    private func addCustomRepoWithoutRefresh(name: String, url: String) -> Bool {
        guard let normalized = ProSourceURL.normalize(url) else { return false }
        let key = ProSourceURL.canonicalKey(normalized)
        guard !customRepos.contains(where: { ProSourceURL.canonicalKey($0.url) == key }) else { return false }
        let resolvedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        customRepos.append(ProCustomRepo(
            name: resolvedName.isEmpty ? (URL(string: normalized)?.host ?? normalized) : resolvedName,
            url: normalized
        ))
        return true
    }

    private func loadSourceHealth() {
        if let data = try? Data(contentsOf: ProPaths.sourceHealthURL),
           let decoded = try? JSONDecoder().decode([String: ProSourceHealth].self, from: data) {
            sourceHealth = decoded
        }
    }

    private func persistSourceHealth() {
        if let data = try? JSONEncoder().encode(sourceHealth) {
            try? data.write(to: ProPaths.sourceHealthURL, options: .atomic)
        }
    }

    func reloadRulesFromDisk() {
        let fm = FileManager.default
        let files = (try? fm.contentsOfDirectory(at: ProPaths.sourceRulesDir, includingPropertiesForKeys: nil)) ?? []
        var loaded: [ProSourceRule] = []
        var filesByID: [String: URL] = [:]
        for file in files.sorted(by: { $0.lastPathComponent < $1.lastPathComponent })
        where file.pathExtension.lowercased() == "json" {
            if let data = try? Data(contentsOf: file),
               let rule = try? JSONDecoder().decode(ProSourceRule.self, from: data),
               filesByID[rule.id] == nil {
                loaded.append(rule)
                filesByID[rule.id] = file
            }
        }
        ruleFilesByID = filesByID
        rules = loaded
    }

    private func ruleFileURL(for id: String) -> URL {
        if let known = ruleFilesByID[id] { return known }
        let safeName = id.replacingOccurrences(of: "/", with: "_")
        return ProPaths.sourceRulesDir.appendingPathComponent("\(safeName).json")
    }

    func saveRule(_ rule: ProSourceRule) {
        let url = ruleFileURL(for: rule.id)
        if let data = try? JSONEncoder().encode(rule) {
            try? data.write(to: url, options: .atomic)
        }
        reloadRulesFromDisk()
    }

    private func buildProviders() -> [any ProSourceProvider] {
        var providers: [any ProSourceProvider] = []

        // 1. Include existing PlayCover native StoreVM enabled sources
        for src in StoreVM.shared.sourcesList where src.isEnabled {
            if let url = URL(string: src.source) {
                providers.append(ProJSONRepoProvider(id: src.id.uuidString, displayName: url.host ?? src.source, repoURL: url))
            }
        }

        // 2. Include Pro custom JSON repos
        for repo in customRepos where repo.enabled {
            if let url = URL(string: repo.url) {
                providers.append(ProJSONRepoProvider(id: repo.id, displayName: repo.name, repoURL: url))
            }
        }

        // 3. Include external hot-reloadable HTML/JS rules
        for rule in rules where rule.enabled {
            providers.append(ProRuleBasedProvider(rule: rule))
        }

        // 4. Built-in Open-Source GitHub Releases direct IPA aggregator
        if isGitHubSourceEnabled {
            providers.append(ProGitHubReleasesProvider(repos: Self.defaultGitHubReleaseRepos))
        }

        return providers
    }

    /// Refreshes only when the catalog has not been refreshed recently. The disk cache makes the store
    /// usable immediately, but must not stop it from ever being updated.
    func refreshIfStale(maxAge: TimeInterval = 30 * 60) async {
        if let refreshTask {
            await refreshTask.value
            return
        }
        if let lastRefreshAt, Date().timeIntervalSince(lastRefreshAt) < maxAge, !aggregatedApps.isEmpty {
            return
        }
        await refreshAllSources()
    }

    /// The newest call wins. Callers whose run was superseded wait for the newest one, so the catalog
    /// they read afterwards always reflects the current source list.
    func refreshAllSources() async {
        refreshGeneration += 1
        let generation = refreshGeneration
        refreshTask?.cancel()
        let task = Task { await performRefresh(generation: generation) }
        refreshTask = task
        await task.value
        var awaited = generation
        while awaited != refreshGeneration, let newer = refreshTask {
            awaited = refreshGeneration
            await newer.value
        }
    }

    private func performRefresh(generation: Int) async {
        isLoading = true
        let providers = buildProviders()

        var collected: [ProStoreAppItem] = []
        var errors: [String: String] = [:]
        var counts: [String: Int] = [:]
        var health: [String: ProSourceHealth] = [:]
        var failedIDs: Set<String> = []
        let checkedAt = Date()

        await withTaskGroup(of: (String, String, Result<[ProStoreAppItem], Error>).self) { group in
            for provider in providers {
                group.addTask {
                    do {
                        let items = try await provider.fetchCatalog()
                        return (provider.id, provider.displayName, .success(items))
                    } catch {
                        return (provider.id, provider.displayName, .failure(error))
                    }
                }
            }
            for await (id, name, result) in group {
                switch result {
                case .success(let items):
                    collected.append(contentsOf: items)
                    counts[name] = items.count
                    health[id] = ProSourceHealth(
                        sourceID: id,
                        displayName: name,
                        appCount: items.count,
                        lastError: nil,
                        lastCheckedAt: checkedAt
                    )
                case .failure(let err):
                    errors[name] = err.localizedDescription
                    failedIDs.insert(id)
                    health[id] = ProSourceHealth(
                        sourceID: id,
                        displayName: name,
                        appCount: 0,
                        lastError: err.localizedDescription,
                        lastCheckedAt: checkedAt
                    )
                }
            }
        }

        guard generation == refreshGeneration else { return }

        // A temporarily unreachable source keeps its last known apps instead of vanishing from the store
        let retained = catalogItems.filter { failedIDs.contains($0.sourceID) }
        let merged = collected + retained
        let aggregated = await Task.detached(priority: .userInitiated) {
            Self.aggregate(items: merged)
        }.value
        guard generation == refreshGeneration else { return }

        offlineSources = errors
        sourceAppCounts = counts
        sourceHealth = health
        persistSourceHealth()
        // Stay "stale" when nothing was reachable, so the next visit retries
        if failedIDs.count < providers.count { lastRefreshAt = checkedAt }
        catalogItems = merged
        aggregatedApps = aggregated
        saveCatalogCache(merged)
        isLoading = false
        refreshTask = nil

        // Runs separately: icons and categories must not delay callers that only need the catalog
        Task { await enrichMissingMetadata() }
    }

    /// Searches the public App Store catalog of the selected region.
    func searchAppStoreCatalog(query: String) async {
        searchGeneration += 1
        let generation = searchGeneration
        appStoreSearchMessage = nil
        guard !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            appStoreSearchResults = []
            isSearchingAppStore = false
            return
        }
        isSearchingAppStore = true
        let region = selectedRegion
        var results: [ProAppStoreListing] = []
        var message: String?
        if let url = ProAppStoreCatalog.endpoint(for: query, region: region) {
            do {
                results = try ProAppStoreCatalog.parse(
                    await ProHTTP.data(for: URLRequest(url: url, timeoutInterval: 25))
                )
                if results.isEmpty {
                    message = "App Store \(ProAppStoreCatalog.regionName(region))区没有找到相关应用，可以换个地区"
                }
            } catch {
                message = "检索 App Store 失败: \(error.localizedDescription)"
            }
        } else {
            message = "这不是有效的 App Store 应用链接"
        }
        // A slower response to an earlier query must not replace newer results
        guard generation == searchGeneration else { return }
        appStoreSearchResults = results
        appStoreSearchMessage = message
        isSearchingAppStore = false
    }

    func clearAppStoreSearch() {
        searchGeneration += 1
        appStoreSearchResults = []
        appStoreSearchMessage = nil
        isSearchingAppStore = false
    }

    /// nil when the app is not available in that region.
    func appStoreListing(bundleID: String, region: String) async throws -> ProAppStoreListing? {
        let query = "bundleId=\(bundleID.proQueryValueEncoded)&country=\(region.proQueryValueEncoded)&entity=software"
        guard let url = URL(string: "https://itunes.apple.com/lookup?\(query)") else { return nil }
        let data = try await ProHTTP.data(for: URLRequest(url: url, timeoutInterval: 25))
        return try ProAppStoreCatalog.parse(data).first
    }

    private func enrichMissingMetadata() async {
        let region = selectedRegion
        let snapshot = aggregatedApps.prefix(60).filter { app in
            (app.iconURL == nil || app.category == nil)
                && !app.bundleID.hasPrefix("rule.")
                && !app.bundleID.hasPrefix("unknown.")
        }
        guard !snapshot.isEmpty else { return }

        var fetched: [String: ProITunesMetadata] = [:]
        await withTaskGroup(of: (String, ProITunesMetadata?).self) { group in
            for app in snapshot {
                let lookupURL = app.variants.compactMap(\.itunesLookupURL).first
                let bid = app.bundleID
                group.addTask {
                    var meta: ProITunesMetadata?
                    if let lookupURL {
                        meta = await ProAppStoreMetadataEnricher.shared.lookup(itunesLookupURL: lookupURL)
                    }
                    if meta == nil {
                        meta = await ProAppStoreMetadataEnricher.shared.lookup(bundleID: bid, region: region)
                    }
                    return (bid, meta)
                }
            }
            for await (bid, meta) in group {
                if let meta { fetched[bid] = meta }
            }
        }

        guard !fetched.isEmpty else { return }
        var updated = aggregatedApps
        // The catalog may have been replaced while the lookups were running: match by bundle ID
        for idx in updated.indices {
            guard let meta = fetched[updated[idx].bundleID] else { continue }
            if updated[idx].iconURL == nil, let icon = meta.artworkUrl512 ?? meta.artworkUrl100 {
                updated[idx].iconURL = URL(string: icon)
            }
            if updated[idx].category == nil {
                updated[idx].category = meta.primaryGenreName
            }
            if updated[idx].releaseNotes == nil {
                updated[idx].releaseNotes = meta.releaseNotes
            }
        }
        // Single atomic @Published update instead of 60 individual re-renders
        aggregatedApps = updated
    }

    nonisolated static func aggregate(items: [ProStoreAppItem]) -> [ProAggregatedApp] {
        let grouped = Dictionary(grouping: items, by: { $0.bundleID })
        return grouped.compactMap { bundleID, variants in
            let sorted = variants.sorted {
                ProSemVer.isVersion($0.version, newerThan: $1.version, candidateBuild: $0.buildNumber, currentBuild: $1.buildNumber)
            }
            guard let best = sorted.first else { return nil }
            return ProAggregatedApp(
                bundleID: bundleID,
                name: best.name,
                iconURL: sorted.compactMap(\.iconURL).first,
                category: sorted.compactMap(\.category).first,
                latestVersion: best.version,
                releaseNotes: sorted.compactMap(\.releaseNotes).first,
                variants: sorted
            )
        }.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }
}
