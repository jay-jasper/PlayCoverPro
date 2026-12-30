//
//  ProStoreView.swift
//  PlayCover
//

import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct ProStoreView: View {
    @ObservedObject var sourceEngine = ProSourceEngine.shared
    @ObservedObject var downloadEngine = ProDownloadEngine.shared

    @State private var searchText = ""
    @State private var selectedCategory: String?
    @State private var selectedSourceFilter: String?
    @State private var directLinksOnly = false
    @State private var showAddRepoSheet = false
    @State private var newRepoName = ""
    @State private var newRepoURL = ""
    @State private var detailTarget: ProStoreDetailTarget?
    @State private var linkError: String?

    /// Sources disagree on capitalisation ("Games" / "games"), so each category is listed once.
    private var availableCategories: [String] {
        let names = Set(sourceEngine.aggregatedApps.compactMap(\.category).filter { !$0.isEmpty }).sorted()
        return Dictionary(names.map { ($0.lowercased(), $0) }, uniquingKeysWith: { first, _ in first })
            .values.sorted()
    }

    private var availableSourceNames: [String] {
        Set(sourceEngine.aggregatedApps.flatMap { $0.variants.map(\.sourceName) }).sorted()
    }

    private var trimmedQuery: String {
        searchText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// A pasted package link. App Store links are looked up instead of downloaded.
    private var isDownloadLink: Bool {
        guard let url = URL(string: trimmedQuery), let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https", let host = url.host?.lowercased() else { return false }
        return host != "apple.com" && !host.hasSuffix(".apple.com")
    }

    var filteredApps: [ProAggregatedApp] {
        let q = isDownloadLink ? "" : trimmedQuery.lowercased()
        let category = selectedCategory?.lowercased()
        return sourceEngine.aggregatedApps.filter { app in
            let matchesCat = category == nil || app.category?.lowercased() == category
            let matchesSrc = selectedSourceFilter == nil || app.variants.contains(where: { $0.sourceName == selectedSourceFilter })
            let matchesDirect = !directLinksOnly || app.hasDirectDownload
            let matchesQuery = q.isEmpty
                || app.name.lowercased().contains(q)
                || app.bundleID.lowercased().contains(q)
                || (app.category?.lowercased().contains(q) ?? false)
            return matchesCat && matchesSrc && matchesDirect && matchesQuery
        }
    }

    var body: some View {
        // Filtering walks the whole catalog; evaluate it once per render
        let filteredApps = self.filteredApps
        ProPage(title: "聚合商店", subtitle: storeSubtitle) {
            if sourceEngine.isLoading { ProgressView().controlSize(.small) }
            ProIconButton(icon: "arrow.clockwise", title: "刷新所有源") {
                sourceEngine.reloadRulesFromDisk()
                Task { await sourceEngine.refreshAllSources() }
            }
            .disabled(sourceEngine.isLoading)
            Button { showAddRepoSheet = true } label: { Label("管理源", systemImage: "square.stack.3d.up") }
                .buttonStyle(ProGlassSecondaryButtonStyle(compact: true))
        } filters: {
            ProSearchField(
                placeholder: "搜索应用，或粘贴 IPA 直链",
                text: $searchText,
                icon: isDownloadLink ? "link" : "magnifyingglass",
                onSubmit: submitQuery,
                onClear: { sourceEngine.clearAppStoreSearch() }
            ) {
                if !trimmedQuery.isEmpty {
                    Button(isDownloadLink ? "下载安装" : "查 App Store", action: submitQuery)
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                }
            }
            if availableCategories.count > 1 {
                ProFilterMenu(allTitle: "全部分类", options: availableCategories, selection: $selectedCategory)
            }
            if availableSourceNames.count > 1 {
                ProFilterMenu(allTitle: "全部源", options: availableSourceNames, selection: $selectedSourceFilter)
            }
            ProMoreMenu {
                Toggle("只看直链应用", isOn: $directLinksOnly)
                Picker("App Store 地区", selection: $sourceEngine.selectedRegion) {
                    ForEach(ProAppStoreCatalog.regions, id: \.code) { Text($0.name).tag($0.code) }
                }
            }
        } content: {
            VStack(spacing: 10) {
                if let linkError {
                    ProNotice(icon: "exclamationmark.triangle", text: linkError, color: .orange) { EmptyView() }
                }
                if !sourceEngine.offlineSources.isEmpty {
                    ProNotice(
                        icon: "exclamationmark.triangle",
                        text: "\(sourceEngine.offlineSources.count) 个源加载失败：\(sourceEngine.offlineSources.keys.sorted().joined(separator: "、"))",
                        color: .orange
                    ) {
                        Button("查看") { showAddRepoSheet = true }
                            .buttonStyle(ProGlassSecondaryButtonStyle(compact: true))
                    }
                }
                results(filteredApps)
            }
        }
        .sheet(isPresented: $showAddRepoSheet) {
            ProSourceManagerSheet(
                newRepoName: $newRepoName,
                newRepoURL: $newRepoURL,
                isPresented: $showAddRepoSheet
            )
        }
        .sheet(item: $detailTarget) { target in
            ProStoreAppDetailSheet(target: target) { item in
                detailTarget = nil
                // The sniffer may need to present its own sheet once this one is gone
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                    downloadEngine.enqueue(item, autoInstall: true)
                }
            }
        }
        .onAppear {
            Task { await sourceEngine.refreshIfStale() }
        }
        .onChange(of: searchText) { _ in linkError = nil }
        .onChange(of: sourceEngine.selectedRegion) { _ in
            if hasAppStoreSection {
                Task { await sourceEngine.searchAppStoreCatalog(query: searchText) }
            }
        }
    }

    @ViewBuilder
    private func results(_ filteredApps: [ProAggregatedApp]) -> some View {
        if !filteredApps.isEmpty || hasAppStoreSection {
            ProPageScroll {
                VStack(alignment: .leading, spacing: 12) {
                    if hasAppStoreSection { appStoreSection }
                    if !filteredApps.isEmpty { appGrid(filteredApps) }
                }
            }
        } else if !sourceEngine.aggregatedApps.isEmpty {
            ProEmptyState(icon: "magnifyingglass", title: "没有符合条件的应用", message: "清除筛选，或按回车到 App Store 查找应用信息。") {
                Button("清除筛选") { clearFilters() }.buttonStyle(ProGlassPrimaryButtonStyle())
            }
        } else if sourceEngine.isLoading {
            VStack(spacing: 10) {
                ProgressView()
                Text("正在加载源…").font(.callout).foregroundColor(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ProEmptyState(icon: "square.stack.3d.up", title: "还没有可用的源", message: "添加 JSON 源后，就能在这里浏览和安装应用。") {
                Button("管理源") { showAddRepoSheet = true }.buttonStyle(ProGlassPrimaryButtonStyle())
                Button("导入 IPA") { importLocalIPA() }.buttonStyle(ProGlassSecondaryButtonStyle())
            }
        }
    }

    private func appGrid(_ filteredApps: [ProAggregatedApp]) -> some View {
        let installedVersions = Dictionary(
            AppsVM.shared.apps.map { ($0.info.bundleIdentifier, $0.info.bundleVersion) },
            uniquingKeysWith: { first, _ in first }
        )
        return LazyVGrid(columns: [GridItem(.adaptive(minimum: 270), spacing: 10)], spacing: 10) {
            ForEach(filteredApps) { app in
                ProStoreAppCard(
                    app: app,
                    installedVersion: installedVersions[app.bundleID],
                    activeTask: downloadEngine.activeTask(for: app.bundleID)
                ) { item in
                    downloadEngine.enqueue(item, autoInstall: true)
                } onDetails: {
                    detailTarget = ProStoreDetailTarget(app: app)
                }
            }
        }
    }

    private var appStoreSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text("App Store · \(ProAppStoreCatalog.regionName(sourceEngine.selectedRegion))").font(.headline)
                if sourceEngine.isSearchingAppStore { ProgressView().controlSize(.small) }
                Text("仅供查看信息").font(.caption).foregroundColor(.secondary)
                Spacer()
                ProIconButton(icon: "xmark", title: "关闭 App Store 结果") { sourceEngine.clearAppStoreSearch() }
            }
            if let message = sourceEngine.appStoreSearchMessage {
                Text(message).font(.caption).foregroundColor(.secondary)
            }
            LazyVStack(spacing: 8) {
                ForEach(sourceEngine.appStoreSearchResults) { listing in
                    ProAppStoreResultRow(listing: listing) {
                        detailTarget = ProStoreDetailTarget(
                            listing: listing,
                            app: sourceEngine.aggregatedApps.first { $0.bundleID == listing.bundleId }
                        )
                    }
                }
            }
        }
        .padding(.bottom, 8)
    }

    private func submitQuery() {
        guard !trimmedQuery.isEmpty else { return }
        guard isDownloadLink else {
            Task { await sourceEngine.searchAppStoreCatalog(query: searchText) }
            return
        }
        if let error = downloadEngine.enqueueDirectURL(trimmedQuery) {
            linkError = error
        } else {
            searchText = ""
        }
    }

    private func clearFilters() {
        searchText = ""
        selectedCategory = nil
        selectedSourceFilter = nil
        directLinksOnly = false
    }

    private var hasAppStoreSection: Bool {
        !sourceEngine.appStoreSearchResults.isEmpty
            || sourceEngine.appStoreSearchMessage != nil
            || sourceEngine.isSearchingAppStore
    }

    private var storeSubtitle: String {
        var parts = [
            "\(sourceEngine.aggregatedApps.count) 款应用",
            "\(sourceEngine.totalEnabledSourcesCount) 个源"
        ]
        if let refreshed = sourceEngine.lastRefreshAt {
            parts.append("更新于 \(refreshed.formatted(date: .omitted, time: .shortened))")
        }
        return parts.joined(separator: " · ")
    }

    private func importLocalIPA() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "ipa") ?? .data]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.prompt = "安装 IPA"
        if panel.runModal() == .OK, let url = panel.url {
            Installer.installAndRefresh(ipaUrl: url)
        }
    }
}

private struct ProStoreAppCard: View {
    let app: ProAggregatedApp
    let installedVersion: String?
    let activeTask: ProDownloadTaskItem?
    let onInstall: (ProStoreAppItem) -> Void
    let onDetails: () -> Void

    var body: some View {
        HStack(spacing: 11) {
            ProRemoteIcon(url: app.iconURL, size: 48)

            VStack(alignment: .leading, spacing: 3) {
                Text(app.name)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)
                Text(details)
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 6)

            if let task = activeTask {
                ProLiveTaskButton(task: task)
            } else {
                Button(installButtonTitle) { onInstall(app.recommendedVariant) }
                    .buttonStyle(ProGlassSecondaryButtonStyle(compact: true))
            }
        }
        .proGlassCard(cornerRadius: 12, padding: 11, interactive: true)
        .onTapGesture { onDetails() }
        .contextMenu {
            Button("查看详情", action: onDetails)
            if app.variants.count > 1 {
                Menu("选择源安装") {
                    ForEach(app.variants) { item in
                        Button("\(item.sourceName) · v\(item.version)") { onInstall(item) }
                    }
                }
            }
        }
    }

    private var details: String {
        var parts = ["v\(app.latestVersion)"]
        if let category = app.category, !category.isEmpty { parts.append(category) }
        if app.variants.count > 1 { parts.append("\(app.variants.count) 个源") }
        if !app.hasDirectDownload { parts.append("网页下载") }
        return parts.joined(separator: " · ")
    }

    private var installButtonTitle: String {
        if let installedVersion {
            if ProSemVer.isVersion(app.latestVersion, newerThan: installedVersion) {
                return "更新"
            }
            return "重装"
        }
        return "安装"
    }
}

private struct ProLiveTaskButton: View {
    @ObservedObject var task: ProDownloadTaskItem

    var body: some View {
        Button(label) {
            if task.status == .downloading {
                ProDownloadEngine.shared.pause(task)
            } else if task.status == .paused || task.status == .failed {
                ProDownloadEngine.shared.resume(task)
            }
        }
        .buttonStyle(ProGlassSecondaryButtonStyle(compact: true))
    }

    private var label: String {
        switch task.status {
        case .queued: return "排队中"
        case .sniffing: return "嗅探中"
        case .downloading:
            if task.totalBytes > 0 {
                return "\(Int(task.progress * 100))%"
            }
            return ByteCountFormatter.string(fromByteCount: max(0, task.completedBytes), countStyle: .file)
        case .paused: return "继续"
        case .extracting: return "解包中"
        case .installing: return "安装中"
        case .completed: return "已下载"
        case .failed: return "重试"
        }
    }
}

private struct ProStoreDetailTarget: Identifiable {
    let bundleID: String
    let name: String
    let iconURL: URL?
    /// Packages from subscribed sources; nil when only the App Store knows the app.
    let app: ProAggregatedApp?
    let listing: ProAppStoreListing?
    var id: String { bundleID }

    init(app: ProAggregatedApp) {
        bundleID = app.bundleID
        name = app.name
        iconURL = app.iconURL
        self.app = app
        listing = nil
    }

    init(listing: ProAppStoreListing, app: ProAggregatedApp?) {
        bundleID = listing.bundleId
        name = listing.trackName
        iconURL = listing.iconURL
        self.app = app
        self.listing = listing
    }
}

private struct ProAppStoreResultRow: View {
    let listing: ProAppStoreListing
    let onDetails: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            ProRemoteIcon(url: listing.iconURL, size: 42)

            VStack(alignment: .leading, spacing: 2) {
                Text(listing.trackName).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                Text([
                    listing.version.map { "v\($0)" },
                    listing.category,
                    listing.minimumOsVersion.map { "iOS \($0)+" },
                    listing.bundleId
                ].compactMap { $0 }.joined(separator: " · "))
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            Button("复制 BundleID") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(listing.bundleId, forType: .string)
            }
            .buttonStyle(ProGlassSecondaryButtonStyle(compact: true))
        }
        .proGlassCard(cornerRadius: 12, padding: 10, interactive: true)
        .onTapGesture(perform: onDetails)
    }
}

private struct ProStoreAppDetailSheet: View {
    let target: ProStoreDetailTarget
    let onInstall: (ProStoreAppItem) -> Void
    @Environment(\.dismiss) var dismiss

    var body: some View {
        ProGlassCanvas {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 12) {
                    ProRemoteIcon(url: target.iconURL)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(target.name).font(.title2.weight(.bold)).lineLimit(1)
                        Text(target.bundleID).font(.caption).foregroundColor(.secondary).textSelection(.enabled)
                    }
                    Spacer()
                    Button("关闭") { dismiss() }
                        .buttonStyle(ProGlassSecondaryButtonStyle(compact: true))
                }

                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        packages
                        ProAppStoreInfoView(bundleID: target.bundleID, preloaded: target.listing)
                    }
                    .padding(.bottom, 8)
                }
            }
            .padding(18)
        }
        .frame(width: 680, height: 640)
    }

    @ViewBuilder
    private var packages: some View {
        if let app = target.app {
            if let notes = app.releaseNotes, !notes.isEmpty {
                Text(notes)
                    .font(.callout)
                    .lineLimit(6)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .proGlassCard(cornerRadius: 12, padding: 12)
            }
            Text("可用包源与版本 (\(app.variants.count))").font(.headline)
            LazyVStack(spacing: 10) {
                ForEach(app.variants) { item in
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("\(item.sourceName) — v\(item.version)")
                                .font(.subheadline.weight(.semibold))
                            Text(item.downloadSpec.primaryURL.absoluteString)
                                .font(.caption2)
                                .foregroundColor(.secondary)
                                .lineLimit(1)
                        }
                        Spacer()
                        Button("下载安装") { onInstall(item) }
                            .buttonStyle(ProGlassPrimaryButtonStyle(compact: true))
                    }
                    .proGlassCard(cornerRadius: 12, padding: 10, interactive: true)
                }
            }
        } else {
            Text("已订阅的源里没有这个应用，以下仅为 App Store 公开信息。")
                .font(.caption)
                .foregroundColor(.secondary)
        }
    }
}

private struct ProSourceManagerSheet: View {
    @ObservedObject var sourceEngine = ProSourceEngine.shared
    @ObservedObject var storeVM = StoreVM.shared
    @Binding var newRepoName: String
    @Binding var newRepoURL: String
    @Binding var isPresented: Bool
    @State private var bulkURLsText = ""
    @State private var showBulkImport = false
    @State private var managerMessage: String?

    var body: some View {
        ProGlassCanvas {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("管理源").font(.title3.weight(.bold))
                        Text("开关、添加或删除商店使用的源").font(.caption).foregroundColor(.secondary)
                    }
                    Spacer(minLength: 12)
                    ProIconButton(icon: "arrow.clockwise", title: "立即刷新") {
                        sourceEngine.reloadRulesFromDisk()
                        Task { await sourceEngine.refreshAllSources() }
                    }
                    .disabled(sourceEngine.isLoading)
                    ProMoreMenu {
                        Button(showBulkImport ? "收起批量添加" : "批量添加…") { showBulkImport.toggle() }
                        Button("补齐推荐源") { sourceEngine.restoreDefaultRepos() }
                        Divider()
                        Button("全部启用") { sourceEngine.setAllCustomReposEnabled(true) }
                        Button("全部停用") { sourceEngine.setAllCustomReposEnabled(false) }
                        Divider()
                        Button("导入源列表…") { importRepos() }
                        Button("导出源列表…") { exportRepos() }
                        Button("打开规则目录") { NSWorkspace.shared.open(ProPaths.sourceRulesDir) }
                    }
                    Button("完成") { isPresented = false }
                        .buttonStyle(ProGlassPrimaryButtonStyle(compact: true))
                }

                if let message = managerMessage ?? sourceEngine.lastActionMessage {
                    Text(message)
                        .font(.caption)
                        .foregroundColor(.secondary)
                }

                if showBulkImport {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("每行粘贴一个 JSON 源地址，支持省略 https:// ：")
                            .font(.caption)
                            .foregroundColor(.secondary)
                        TextEditor(text: $bulkURLsText)
                            .font(.system(.caption, design: .monospaced))
                            .frame(height: 82)
                            .clipShape(.rect(cornerRadius: 8))
                        HStack {
                            Spacer()
                            Button("全部添加并刷新") {
                                let added = sourceEngine.addCustomRepos(fromBulkText: bulkURLsText)
                                managerMessage = "已添加 \(added) 个源"
                                bulkURLsText = ""
                                showBulkImport = false
                            }
                            .buttonStyle(ProGlassPrimaryButtonStyle(compact: true))
                        }
                    }
                    .proGlassCard(cornerRadius: 14, padding: 12)
                }

                HStack(spacing: 8) {
                    TextField("源名称（可选）", text: $newRepoName)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 150)
                    TextField("JSON 源地址 (https://.../repo.json)", text: $newRepoURL)
                        .textFieldStyle(.roundedBorder)
                    Button("添加订阅") {
                        if let error = sourceEngine.addCustomRepo(name: newRepoName, url: newRepoURL) {
                            managerMessage = error
                        } else {
                            newRepoName = ""
                            newRepoURL = ""
                            managerMessage = sourceEngine.lastActionMessage
                        }
                    }
                    .buttonStyle(ProGlassPrimaryButtonStyle(compact: true))
                    .disabled(newRepoURL.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                .proGlassCard(cornerRadius: 14, padding: 12)

                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("内置源")
                            .font(.subheadline.weight(.semibold))
                            .foregroundColor(.secondary)

                        sourceRow(
                            title: ProGitHubReleasesProvider.sourceName,
                            subtitle: "\(ProSourceEngine.defaultGitHubReleaseRepos.count) 个开源项目的官方发布页",
                            enabled: sourceEngine.isGitHubSourceEnabled,
                            health: sourceEngine.sourceHealth[ProGitHubReleasesProvider.sourceID],
                            onToggle: {
                                sourceEngine.isGitHubSourceEnabled.toggle()
                                Task { await sourceEngine.refreshAllSources() }
                            }
                        )

                        Text("自定义 JSON 源 (\(sourceEngine.customRepos.count))")
                            .font(.subheadline.weight(.semibold))
                            .foregroundColor(.secondary)

                        if sourceEngine.customRepos.isEmpty {
                            Text("暂未添加自定义 JSON 源")
                                .font(.caption)
                                .foregroundColor(.secondary)
                                .proGlassCard(cornerRadius: 12, padding: 12)
                        } else {
                            ForEach(sourceEngine.customRepos) { repo in
                                sourceRow(
                                    title: repo.name,
                                    subtitle: repo.url,
                                    enabled: repo.enabled,
                                    health: sourceEngine.sourceHealth[repo.id],
                                    onToggle: { sourceEngine.toggleCustomRepo(id: repo.id) },
                                    onDelete: { sourceEngine.removeCustomRepo(id: repo.id) }
                                )
                            }
                        }

                        Text("原生 IPA 源 (\(storeVM.sourcesList.count))")
                            .font(.subheadline.weight(.semibold))
                            .foregroundColor(.secondary)
                            .padding(.top, 4)

                        if storeVM.sourcesList.isEmpty {
                            Text("侧边栏「IPA 资源库」添加的原生源会同步显示在这里。")
                                .font(.caption)
                                .foregroundColor(.secondary)
                                .proGlassCard(cornerRadius: 12, padding: 12)
                        } else {
                            ForEach(storeVM.sourcesList) { source in
                                sourceRow(
                                    title: URL(string: source.source)?.host ?? source.source,
                                    subtitle: source.source,
                                    enabled: source.isEnabled,
                                    health: sourceEngine.sourceHealth[source.id.uuidString],
                                    onToggle: {
                                        storeVM.enableSourceToggle(source: source, value: !source.isEnabled)
                                        Task { await sourceEngine.refreshAllSources() }
                                    },
                                    onDelete: {
                                        var ids: Set<UUID> = [source.id]
                                        storeVM.deleteSource(&ids)
                                        Task { await sourceEngine.refreshAllSources() }
                                    }
                                )
                            }
                        }

                        Text("外置 HTML/JS 规则源 (\(sourceEngine.rules.count))")
                            .font(.subheadline.weight(.semibold))
                            .foregroundColor(.secondary)
                            .padding(.top, 4)

                        if sourceEngine.rules.isEmpty {
                            Text("可将自定义站点规则 JSON 放入 SourceRules 目录，点击刷新即时生效。")
                                .font(.caption)
                                .foregroundColor(.secondary)
                                .proGlassCard(cornerRadius: 12, padding: 12)
                        } else {
                            ForEach(sourceEngine.rules) { rule in
                                HStack {
                                    Toggle("", isOn: Binding(
                                        get: { rule.enabled },
                                        set: { _ in sourceEngine.toggleRule(id: rule.id) }
                                    ))
                                    .labelsHidden()
                                    .toggleStyle(.switch)
                                    .controlSize(.small)

                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(rule.name).font(.subheadline.weight(.semibold))
                                        Text(rule.listURL).font(.caption2).foregroundColor(.secondary).lineLimit(1)
                                    }
                                    Spacer()
                                    healthPills(sourceEngine.sourceHealth[rule.id])
                                    ProGlassPill(
                                        text: rule.isDirectDownload ? "直链" : "网页嗅探",
                                        color: rule.isDirectDownload ? .green : .purple
                                    )
                                    Button {
                                        sourceEngine.deleteRule(id: rule.id)
                                    } label: {
                                        Image(systemName: "trash")
                                    }
                                    .buttonStyle(ProGlassSecondaryButtonStyle(compact: true, destructive: true))
                                }
                                .proGlassCard(cornerRadius: 12, padding: 10)
                            }
                        }
                    }
                }
            }
            .padding(18)
        }
        .frame(width: 760, height: 620)
    }

    private func sourceRow(
        title: String,
        subtitle: String,
        enabled: Bool,
        health: ProSourceHealth?,
        onToggle: @escaping () -> Void,
        onDelete: (() -> Void)? = nil
    ) -> some View {
        HStack {
            Toggle("", isOn: Binding(
                get: { enabled },
                set: { _ in onToggle() }
            ))
            .labelsHidden()
            .toggleStyle(.switch)
            .controlSize(.small)

            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.weight(.semibold))
                Text(subtitle).font(.caption2).foregroundColor(.secondary).lineLimit(1)
                if enabled, let error = health?.lastError {
                    Text(error).font(.caption2).foregroundColor(.orange).lineLimit(2)
                }
            }
            Spacer()
            healthPills(health)
            if let onDelete {
                Button(action: onDelete) {
                    Image(systemName: "trash")
                }
                .buttonStyle(ProGlassSecondaryButtonStyle(compact: true, destructive: true))
            }
        }
        .proGlassCard(cornerRadius: 12, padding: 10)
    }

    @ViewBuilder
    private func healthPills(_ health: ProSourceHealth?) -> some View {
        if let health {
            if health.isOnline {
                ProGlassPill(text: "\(health.appCount) 款", color: .green)
            } else {
                ProGlassPill(text: "离线", color: .orange)
            }
        } else {
            ProGlassPill(text: "未检测", color: .secondary)
        }
    }

    private func exportRepos() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "playcover-sources.json"
        panel.prompt = "导出"
        if panel.runModal() == .OK, let url = panel.url {
            do {
                try sourceEngine.exportCustomRepos(to: url)
                managerMessage = sourceEngine.lastActionMessage
            } catch {
                managerMessage = "导出失败：\(error.localizedDescription)"
            }
        }
    }

    private func importRepos() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        panel.prompt = "导入"
        if panel.runModal() == .OK, let url = panel.url {
            do {
                let added = try sourceEngine.importCustomRepos(from: url)
                managerMessage = "已导入 \(added) 个新源"
            } catch {
                managerMessage = "导入失败：\(error.localizedDescription)"
            }
        }
    }
}
