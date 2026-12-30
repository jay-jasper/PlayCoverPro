//
//  ProSourceEngine.swift
//  PlayCover
//

import Foundation
import JavaScriptCore
import SwiftSoup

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
    private let ttl: TimeInterval = 24 * 3600

    init() {
        if let data = try? Data(contentsOf: ProPaths.metadataCacheURL),
           let decoded = try? JSONDecoder().decode([String: ProITunesMetadata].self, from: data) {
            cache = decoded
        }
    }

    func lookup(itunesLookupURL: URL) async -> ProITunesMetadata? {
        let key = "url:\(itunesLookupURL.absoluteString)"
        if let existing = cache[key], Date().timeIntervalSince(existing.cachedAt) < ttl {
            return existing
        }
        do {
            let (data, _) = try await URLSession.shared.data(from: itunesLookupURL)
            if let meta = parseITunesResponse(data: data).first {
                cache[key] = meta
                persistCache()
                return meta
            }
        } catch {
            return nil
        }
        return nil
    }

    func lookup(bundleID: String, region: String = "cn") async -> ProITunesMetadata? {
        let key = "\(region):\(bundleID)"
        if let existing = cache[key], Date().timeIntervalSince(existing.cachedAt) < ttl {
            return existing
        }
        guard let encoded = bundleID.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let url = URL(string: "https://itunes.apple.com/lookup?bundleId=\(encoded)&country=\(region)") else {
            return nil
        }
        do {
            let (data, _) = try await URLSession.shared.data(from: url)
            if let meta = parseITunesResponse(data: data).first {
                cache[key] = meta
                persistCache()
                return meta
            }
        } catch {
            return nil
        }
        return nil
    }

    func searchAppStore(term: String, region: String = "cn", limit: Int = 20) async -> [ProITunesMetadata] {
        guard let encoded = term.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let url = URL(string: "https://itunes.apple.com/search?term=\(encoded)&country=\(region)&entity=software&limit=\(limit)") else {
            return []
        }
        do {
            let (data, _) = try await URLSession.shared.data(from: url)
            let items = parseITunesResponse(data: data)
            for item in items {
                cache["\(region):\(item.bundleId)"] = item
            }
            persistCache()
            return items
        } catch {
            return []
        }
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
        let (data, _) = try await URLSession.shared.data(for: req)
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
        guard let obj = try JSONSerialization.jsonObject(with: data) as? Any else {
            return []
        }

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

        return []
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
            bundleID: bundleID.isEmpty ? "unknown.\(name.hashValue)" : bundleID,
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
           let encoded = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
           let url = URL(string: tmpl.replacingOccurrences(of: "{{query}}", with: encoded)) {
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
        let (data, _) = try await URLSession.shared.data(for: req)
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
}

struct ProGitHubReleasesProvider: ProSourceProvider {
    let repos: [ProGitHubReleaseRepo]
    var id: String { "pro.github.releases" }
    var displayName: String { "GitHub 开源直链" }

    func fetchCatalog() async throws -> [ProStoreAppItem] {
        var results: [ProStoreAppItem] = []
        await withTaskGroup(of: ProStoreAppItem?.self) { group in
            for repo in repos {
                group.addTask {
                    await fetchLatestIPA(for: repo)
                }
            }
            for await item in group {
                if let item { results.append(item) }
            }
        }
        return results
    }

    func search(query: String) async throws -> [ProStoreAppItem] {
        let all = try await fetchCatalog()
        let q = query.lowercased()
        return q.isEmpty ? all : all.filter { $0.name.lowercased().contains(q) || $0.bundleID.lowercased().contains(q) }
    }

    private func fetchLatestIPA(for repo: ProGitHubReleaseRepo) async -> ProStoreAppItem? {
        guard let url = URL(string: "https://api.github.com/repos/\(repo.ownerRepo)/releases/latest") else { return nil }
        var req = URLRequest(url: url)
        req.timeoutInterval = 8
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.setValue("PlayCoverPro/1.0", forHTTPHeaderField: "User-Agent")

        struct GHRelease: Decodable {
            struct Asset: Decodable {
                let name: String
                let size: Int64?
                let browser_download_url: String
            }
            let tag_name: String?
            let body: String?
            let assets: [Asset]?
        }

        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode),
              let release = try? JSONDecoder().decode(GHRelease.self, from: data),
              let ipaAsset = release.assets?.first(where: { $0.name.lowercased().hasSuffix(".ipa") }),
              let dlURL = URL(string: ipaAsset.browser_download_url) else {
            return nil
        }

        return ProStoreAppItem(
            bundleID: repo.bundleID,
            name: repo.name,
            version: release.tag_name ?? "latest",
            downloadSpec: .direct(url: dlURL, headers: [:]),
            sizeBytes: ipaAsset.size,
            sourceID: id,
            sourceName: displayName,
            category: repo.category,
            releaseNotes: release.body
        )
    }
}

// MARK: - Main Multi-Source Aggregator Engine
@MainActor
final class ProSourceEngine: ObservableObject {
    static let shared = ProSourceEngine()

    @Published var customRepos: [ProCustomRepo] = []
    @Published var rules: [ProSourceRule] = []
    @Published var aggregatedApps: [ProAggregatedApp] = []
    @Published var appStoreSearchResults: [ProITunesMetadata] = []
    @Published var isLoading = false
    @Published var offlineSources: [String: String] = [:]
    @Published var sourceAppCounts: [String: Int] = [:]
    @Published var sourceHealth: [String: ProSourceHealth] = [:]
    @Published var selectedRegion: String = "cn"
    @Published var lastRefreshAt: Date?
    @Published var lastActionMessage: String?

    static let defaultGitHubReleaseRepos: [ProGitHubReleaseRepo] = [
        ProGitHubReleaseRepo(name: "Aidoku (开源漫画)", ownerRepo: "Aidoku/Aidoku", bundleID: "xyz.skitty.Aidoku", category: "Reading"),
        ProGitHubReleaseRepo(name: "Feather (开源签名工具)", ownerRepo: "khcrysalis/Feather", bundleID: "kh.crysalis.feather", category: "Utilities"),
        ProGitHubReleaseRepo(name: "SideStore", ownerRepo: "SideStore/SideStore", bundleID: "com.SideStore.SideStore", category: "Utilities"),
        ProGitHubReleaseRepo(name: "LiveContainer", ownerRepo: "LiveContainer/LiveContainer", bundleID: "com.kdt.livecontainer", category: "Utilities"),
        ProGitHubReleaseRepo(name: "PojavLauncher (Minecraft Java)", ownerRepo: "PojavLauncherTeam/PojavLauncher_iOS", bundleID: "net.kdt.pojavlauncher", category: "Games"),
        ProGitHubReleaseRepo(name: "UTM SE (开源虚拟机)", ownerRepo: "utmapp/UTM", bundleID: "com.utmapp.UTM-SE", category: "Utilities")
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
        if let data = try? Data(contentsOf: ProPaths.customReposURL),
           let decoded = try? JSONDecoder().decode([ProCustomRepo].self, from: data),
           !decoded.isEmpty {
            customRepos = decoded
        } else {
            customRepos = Self.defaultRecommendedRepos
            saveCustomRepos()
        }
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
        let url = ProPaths.sourceRulesDir.appendingPathComponent("\(id).json")
        try? FileManager.default.removeItem(at: url)
        reloadRulesFromDisk()
        lastActionMessage = "已删除规则源"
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
        for file in files where file.pathExtension.lowercased() == "json" {
            if let data = try? Data(contentsOf: file),
               let rule = try? JSONDecoder().decode(ProSourceRule.self, from: data) {
                loaded.append(rule)
            }
        }
        rules = loaded
    }

    func saveRule(_ rule: ProSourceRule) {
        let url = ProPaths.sourceRulesDir.appendingPathComponent("\(rule.id).json")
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
        providers.append(ProGitHubReleasesProvider(repos: Self.defaultGitHubReleaseRepos))

        return providers
    }

    func refreshAllSources() async {
        isLoading = true
        offlineSources.removeAll()
        sourceAppCounts.removeAll()
        let providers = buildProviders()

        var collected: [ProStoreAppItem] = []
        var errors: [String: String] = [:]
        var counts: [String: Int] = [:]
        var health: [String: ProSourceHealth] = [:]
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

        offlineSources = errors
        sourceAppCounts = counts
        sourceHealth = health
        persistSourceHealth()
        lastRefreshAt = checkedAt
        aggregatedApps = Self.aggregate(items: collected)
        if !collected.isEmpty {
            saveCatalogCache(collected)
        }
        isLoading = false

        // Trigger background metadata enrichment for top items missing icons
        await enrichMissingMetadata()
    }

    func searchAppStoreCatalog(query: String) async {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            appStoreSearchResults = []
            return
        }
        appStoreSearchResults = await ProAppStoreMetadataEnricher.shared.searchAppStore(
            term: trimmed,
            region: selectedRegion
        )
    }

    private func enrichMissingMetadata() async {
        let region = selectedRegion
        let snapshot = Array(aggregatedApps.enumerated().prefix(60)).filter { _, app in
            (app.iconURL == nil || app.category == nil)
                && !app.bundleID.hasPrefix("rule.")
                && !app.bundleID.hasPrefix("unknown.")
        }
        guard !snapshot.isEmpty else { return }

        var fetched: [Int: ProITunesMetadata] = [:]
        await withTaskGroup(of: (Int, ProITunesMetadata?).self) { group in
            for (idx, app) in snapshot {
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
                    return (idx, meta)
                }
            }
            for await (idx, meta) in group {
                if let meta { fetched[idx] = meta }
            }
        }

        guard !fetched.isEmpty else { return }
        var updated = aggregatedApps
        for (idx, meta) in fetched where idx < updated.count {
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
