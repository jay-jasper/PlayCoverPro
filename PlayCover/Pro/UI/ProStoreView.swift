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
    @State private var selectedCategory: String = "全部"
    @State private var selectedSourceFilter: String = "全部源"
    @State private var directLinksOnly = false
    @State private var showAddRepoSheet = false
    @State private var newRepoName = ""
    @State private var newRepoURL = ""
    @State private var selectedApp: ProAggregatedApp?
    @State private var directURLText = ""

    private let regions = ["cn", "us", "hk", "jp"]

    private var availableCategories: [String] {
        let cats = Set(sourceEngine.aggregatedApps.compactMap(\.category).filter { !$0.isEmpty })
        return ["全部"] + cats.sorted()
    }

    private var availableSourceNames: [String] {
        let names = Set(sourceEngine.aggregatedApps.flatMap { $0.variants.map(\.sourceName) })
        return ["全部源"] + names.sorted()
    }

    var filteredApps: [ProAggregatedApp] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return sourceEngine.aggregatedApps.filter { app in
            let matchesCat = (selectedCategory == "全部") || (app.category == selectedCategory)
            let matchesSrc = (selectedSourceFilter == "全部源") || app.variants.contains(where: { $0.sourceName == selectedSourceFilter })
            let matchesDirect = !directLinksOnly || app.hasDirectDownload
            let matchesQuery = q.isEmpty
                || app.name.lowercased().contains(q)
                || app.bundleID.lowercased().contains(q)
                || (app.category?.lowercased().contains(q) ?? false)
            return matchesCat && matchesSrc && matchesDirect && matchesQuery
        }
    }

    var body: some View {
            VStack(spacing: 14) {
                // Hero Glass Header
                VStack(spacing: 12) {
                    HStack(spacing: 12) {
                        ProGlassHeader(
                            icon: "sparkles.rectangle.stack.fill",
                            title: "多源聚合商店",
                            subtitle: storeSubtitle
                        )
                        Spacer()

                        // Region Pill Selector
                        HStack(spacing: 4) {
                            ForEach(regions, id: \.self) { region in
                                Button {
                                    sourceEngine.selectedRegion = region
                                } label: {
                                    Text(region.uppercased())
                                        .font(.caption2.weight(.bold))
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 4)
                                        .background(
                                            Capsule(style: .continuous)
                                                .fill(sourceEngine.selectedRegion == region
                                                    ? Color.accentColor
                                                    : Color.clear)
                                        )
                                        .foregroundColor(sourceEngine.selectedRegion == region ? .white : .secondary)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(3)
                        .background(Capsule(style: .continuous).fill(.thinMaterial))
                        .overlay(Capsule(style: .continuous).strokeBorder(Color.white.opacity(0.2), lineWidth: 0.8))

                        Button {
                            sourceEngine.reloadRulesFromDisk()
                            Task { await sourceEngine.refreshAllSources() }
                        } label: {
                            Label("刷新", systemImage: "arrow.clockwise")
                        }
                        .buttonStyle(ProGlassPrimaryButtonStyle(compact: true))
                        .disabled(sourceEngine.isLoading)
                    }

                    // Row 2: Floating Glass Search Bar + Secondary Actions
                    HStack(spacing: 10) {
                        HStack(spacing: 10) {
                            Image(systemName: "magnifyingglass")
                                .foregroundColor(.secondary)
                            TextField("搜索多源应用，或按回车检索 App Store 多区元数据...", text: $searchText)
                                .textFieldStyle(.plain)
                                .font(.subheadline)
                                .onSubmit {
                                    Task { await sourceEngine.searchAppStoreCatalog(query: searchText) }
                                }
                            if !searchText.isEmpty {
                                Button {
                                    searchText = ""
                                    sourceEngine.appStoreSearchResults = []
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .foregroundColor(.secondary)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(.thinMaterial)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(Color.white.opacity(0.24), lineWidth: 0.9)
                        )

                        Button {
                            importLocalIPA()
                        } label: {
                            Label("导入 IPA", systemImage: "square.and.arrow.down")
                        }
                        .buttonStyle(ProGlassSecondaryButtonStyle(compact: true))

                        Button {
                            showAddRepoSheet = true
                        } label: {
                            Label("管理源", systemImage: "plus.circle")
                        }
                        .buttonStyle(ProGlassSecondaryButtonStyle(compact: true))
                    }

                    HStack(spacing: 8) {
                        Image(systemName: "link")
                            .foregroundColor(.secondary)
                        TextField("粘贴 IPA / ZIP 直链，回车一键下载安装", text: $directURLText)
                            .textFieldStyle(.plain)
                            .font(.subheadline)
                            .onSubmit { enqueueDirectURL() }
                        Button("下载安装") { enqueueDirectURL() }
                            .buttonStyle(ProGlassPrimaryButtonStyle(compact: true))
                            .disabled(directURLText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(.thinMaterial)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.24), lineWidth: 0.9)
                    )

                    if availableSourceNames.count > 1 {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                Button {
                                    directLinksOnly.toggle()
                                } label: {
                                    HStack(spacing: 4) {
                                        Image(systemName: "bolt.fill").font(.caption2)
                                        Text("仅看直链可装")
                                    }
                                    .font(.caption.weight(.semibold))
                                    .padding(.horizontal, 11)
                                    .padding(.vertical, 5)
                                    .background(
                                        Capsule(style: .continuous)
                                            .fill(directLinksOnly ? Color.green.opacity(0.26) : Color.primary.opacity(0.06))
                                    )
                                    .foregroundColor(directLinksOnly ? .green : .secondary)
                                    .overlay(
                                        Capsule(style: .continuous)
                                            .strokeBorder(directLinksOnly ? Color.green.opacity(0.55) : Color.white.opacity(0.16), lineWidth: 0.8)
                                    )
                                }
                                .buttonStyle(.plain)

                                ForEach(availableSourceNames, id: \.self) { src in
                                    Button {
                                        selectedSourceFilter = src
                                    } label: {
                                        Text(src)
                                            .font(.caption.weight(.medium))
                                            .padding(.horizontal, 11)
                                            .padding(.vertical, 5)
                                            .background(
                                                Capsule(style: .continuous)
                                                    .fill(selectedSourceFilter == src
                                                        ? Color.purple.opacity(0.24)
                                                        : Color.primary.opacity(0.06))
                                            )
                                            .overlay(
                                                Capsule(style: .continuous)
                                                    .strokeBorder(
                                                        selectedSourceFilter == src ? Color.purple.opacity(0.55) : Color.white.opacity(0.16),
                                                        lineWidth: 0.8
                                                    )
                                            )
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }

                    if availableCategories.count > 1 {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(availableCategories, id: \.self) { cat in
                                    Button {
                                        selectedCategory = cat
                                    } label: {
                                        Text(cat)
                                            .font(.caption.weight(.medium))
                                            .padding(.horizontal, 11)
                                            .padding(.vertical, 5)
                                            .background(
                                                Capsule(style: .continuous)
                                                    .fill(selectedCategory == cat
                                                        ? Color.accentColor.opacity(0.25)
                                                        : Color.primary.opacity(0.06))
                                            )
                                            .overlay(
                                                Capsule(style: .continuous)
                                                    .strokeBorder(
                                                        selectedCategory == cat ? Color.accentColor.opacity(0.5) : Color.white.opacity(0.16),
                                                        lineWidth: 0.8
                                                    )
                                            )
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                }
                .proGlassCard(cornerRadius: 18, padding: 16)

                if !sourceEngine.offlineSources.isEmpty {
                    HStack(spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundColor(.orange)
                        Text("部分源加载失败（已自动隔离）: \(sourceEngine.offlineSources.keys.sorted().joined(separator: ", "))")
                            .font(.caption)
                            .foregroundColor(.secondary)
                        Spacer()
                    }
                    .proGlassCard(cornerRadius: 12, padding: 10)
                }

                // Content Area
                if sourceEngine.isLoading && sourceEngine.aggregatedApps.isEmpty {
                    VStack(spacing: 14) {
                        ProgressView()
                            .scaleEffect(1.1)
                        Text("正在并发拉取多源目录与高清元数据...")
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if filteredApps.isEmpty && sourceEngine.appStoreSearchResults.isEmpty {
                    VStack(spacing: 16) {
                        ZStack {
                            Circle()
                                .fill(Color.accentColor.opacity(0.14))
                                .frame(width: 72, height: 72)
                            Image(systemName: "sparkles.tv.fill")
                                .font(.system(size: 30))
                                .foregroundColor(.accentColor)
                        }
                        Text("尚未配置聚合包源")
                            .font(.title3.weight(.semibold))
                        Text("点「管理源」订阅 JSON 源，或粘贴直链 / 导入本地 .ipa。商店卡片可一键下载安装。")
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: 440)
                        HStack(spacing: 10) {
                            Button("添加 JSON 源") { showAddRepoSheet = true }
                                .buttonStyle(ProGlassPrimaryButtonStyle())
                            Button("导入本地 IPA") { importLocalIPA() }
                                .buttonStyle(ProGlassSecondaryButtonStyle())
                            Button("打开规则目录") {
                                NSWorkspace.shared.open(ProPaths.sourceRulesDir)
                            }
                            .buttonStyle(ProGlassSecondaryButtonStyle())
                        }
                    }
                    .proGlassCard(cornerRadius: 20, padding: 28)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(24)
                } else {
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 14) {
                            if !filteredApps.isEmpty {
                                HStack {
                                    Text("聚合应用 (\(filteredApps.count))")
                                        .font(.headline)
                                    Spacer()
                                }
                                .padding(.horizontal, 4)

                                LazyVGrid(columns: [GridItem(.adaptive(minimum: 285), spacing: 14)], spacing: 14) {
                                    let installedVersions = Dictionary(
                                        AppsVM.shared.apps.map { ($0.info.bundleIdentifier, $0.info.bundleVersion) },
                                        uniquingKeysWith: { first, _ in first }
                                    )
                                    ForEach(filteredApps) { app in
                                        ProStoreAppCard(
                                            app: app,
                                            installedVersion: installedVersions[app.bundleID],
                                            activeTask: downloadEngine.activeTask(for: app.bundleID)
                                        ) { item in
                                            downloadEngine.enqueue(item, autoInstall: true)
                                        } onDetails: {
                                            selectedApp = app
                                        }
                                    }
                                }
                            }

                            if !sourceEngine.appStoreSearchResults.isEmpty {
                                HStack {
                                    Text("App Store 元数据参考 (\(sourceEngine.selectedRegion.uppercased()))")
                                        .font(.headline)
                                    Spacer()
                                }
                                .padding(.horizontal, 18)
                                .padding(.top, 6)

                                LazyVStack(spacing: 10) {
                                    ForEach(sourceEngine.appStoreSearchResults, id: \.bundleId) { meta in
                                        HStack(spacing: 12) {
                                            AsyncImage(url: URL(string: meta.artworkUrl100 ?? "")) { img in
                                                img.resizable().scaledToFill()
                                            } placeholder: {
                                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                                    .fill(Color.secondary.opacity(0.18))
                                            }
                                            .frame(width: 48, height: 48)
                                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                            .shadow(color: .black.opacity(0.16), radius: 5, y: 2)

                                            VStack(alignment: .leading, spacing: 4) {
                                                Text(meta.trackName).font(.headline)
                                                HStack(spacing: 6) {
                                                    Text(meta.bundleId)
                                                        .font(.caption2)
                                                        .foregroundColor(.secondary)
                                                    if let v = meta.version {
                                                        ProGlassPill(text: "v\(v)", color: .blue)
                                                    }
                                                    if let g = meta.primaryGenreName {
                                                        ProGlassPill(text: g, color: .purple)
                                                    }
                                                }
                                            }
                                            Spacer()
                                            Button("复制 BundleID") {
                                                NSPasteboard.general.clearContents()
                                                NSPasteboard.general.setString(meta.bundleId, forType: .string)
                                            }
                                            .buttonStyle(ProGlassSecondaryButtonStyle(compact: true))
                                        }
                                        .proGlassCard(cornerRadius: 14, padding: 12, interactive: true)
                                    }
                                }
                                .padding(.horizontal, 16)
                            }
                        }
                        .padding(.bottom, 24)
                    }
                }
            }
        .sheet(isPresented: $showAddRepoSheet) {
            ProSourceManagerSheet(
                newRepoName: $newRepoName,
                newRepoURL: $newRepoURL,
                isPresented: $showAddRepoSheet
            )
        }
        .sheet(item: $selectedApp) { app in
            ProStoreAppDetailSheet(app: app) { item in
                selectedApp = nil
                downloadEngine.enqueue(item, autoInstall: true)
            }
        }
        .sheet(item: $downloadEngine.activeSnifferTask) { task in
            ProWebDownloadSnifferSheet(taskItem: task)
        }
        .onAppear {
            if sourceEngine.aggregatedApps.isEmpty {
                Task { await sourceEngine.refreshAllSources() }
            }
        }
    }

    private var storeSubtitle: String {
        var parts = [
            "已索引 \(sourceEngine.aggregatedApps.count) 款应用",
            "\(sourceEngine.totalEnabledSourcesCount) 个已启用源"
        ]
        if let refreshed = sourceEngine.lastRefreshAt {
            parts.append("更新于 \(refreshed.formatted(date: .omitted, time: .shortened))")
        }
        return parts.joined(separator: " · ")
    }

    private func enqueueDirectURL() {
        if downloadEngine.enqueueDirectURL(directURLText) == nil {
            directURLText = ""
        }
    }

    private func importLocalIPA() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "ipa") ?? .data]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.prompt = "安装 IPA"
        if panel.runModal() == .OK, let url = panel.url {
            Installer.install(ipaUrl: url, export: false) { installedURL in
                Task { @MainActor in
                    if installedURL != nil {
                        AppsVM.shared.fetchApps()
                    }
                }
            }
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
        HStack(spacing: 12) {
            AsyncImage(url: app.iconURL) { img in
                img.resizable().scaledToFill()
            } placeholder: {
                ZStack {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [Color.blue.opacity(0.28), Color.purple.opacity(0.28)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                    Image(systemName: "app.fill")
                        .font(.title2)
                        .foregroundColor(.white.opacity(0.85))
                }
            }
            .frame(width: 56, height: 56)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .shadow(color: .black.opacity(0.18), radius: 6, x: 0, y: 3)

            VStack(alignment: .leading, spacing: 5) {
                Text(app.name)
                    .font(.headline)
                    .lineLimit(1)
                HStack(spacing: 6) {
                    ProGlassPill(text: "v\(app.latestVersion)", color: .blue)
                    ProGlassPill(
                        text: app.hasDirectDownload ? "直链" : "网页",
                        color: app.hasDirectDownload ? .green : .purple,
                        icon: app.hasDirectDownload ? "bolt.fill" : "safari"
                    )
                    if app.variants.count > 1 {
                        ProGlassPill(text: "\(app.variants.count) 源", color: .teal)
                    }
                }
                if let cat = app.category {
                    Text(cat)
                        .font(.caption2)
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                }
            }

            Spacer()

            VStack(spacing: 6) {
                if let task = activeTask {
                    ProLiveTaskButton(task: task)
                } else {
                    Button(installButtonTitle) {
                        onInstall(app.recommendedVariant)
                    }
                    .buttonStyle(ProGlassPrimaryButtonStyle(compact: true))
                }

                if app.variants.count > 1 {
                    Button("切换源") {
                        onDetails()
                    }
                    .buttonStyle(ProGlassSecondaryButtonStyle(compact: true))
                }
            }
        }
        .proGlassCard(cornerRadius: 16, padding: 13, interactive: true)
        .onTapGesture { onDetails() }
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
        case .extracting: return "安装中"
        case .completed: return "已下载"
        case .failed: return "重试"
        }
    }
}

private struct ProStoreAppDetailSheet: View {
    let app: ProAggregatedApp
    let onInstall: (ProStoreAppItem) -> Void
    @Environment(\.dismiss) var dismiss

    var body: some View {
        ProGlassCanvas {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(app.name).font(.title2.weight(.bold))
                        Text(app.bundleID).font(.caption).foregroundColor(.secondary)
                    }
                    Spacer()
                    Button("关闭") { dismiss() }
                        .buttonStyle(ProGlassSecondaryButtonStyle(compact: true))
                }

                if let notes = app.releaseNotes, !notes.isEmpty {
                    ScrollView {
                        Text(notes)
                            .font(.callout)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(maxHeight: 110)
                    .proGlassCard(cornerRadius: 12, padding: 12)
                }

                Text("可用包源与版本 (\(app.variants.count))")
                    .font(.headline)

                ScrollView {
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
                                Button("下载安装") {
                                    onInstall(item)
                                }
                                .buttonStyle(ProGlassPrimaryButtonStyle(compact: true))
                            }
                            .proGlassCard(cornerRadius: 12, padding: 10, interactive: true)
                        }
                    }
                }
            }
            .padding(18)
        }
        .frame(width: 580, height: 440)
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
                VStack(spacing: 10) {
                    HStack {
                        ProGlassHeader(
                            icon: "globe.badge.chevron.backward",
                            title: "多源订阅管理",
                            subtitle: "统一管理 JSON 源、原生源与规则源，支持导入导出和健康状态"
                        )
                        Spacer(minLength: 12)
                        Button("完成") { isPresented = false }
                            .buttonStyle(ProGlassPrimaryButtonStyle(compact: true))
                    }
                    HStack(spacing: 8) {
                        Button(showBulkImport ? "收起批量" : "批量导入") {
                            withAnimation(.spring(response: 0.22)) { showBulkImport.toggle() }
                        }
                        .buttonStyle(ProGlassSecondaryButtonStyle(compact: true))
                        Button("补齐推荐源") {
                            sourceEngine.restoreDefaultRepos()
                        }
                        .buttonStyle(ProGlassSecondaryButtonStyle(compact: true))
                        Spacer()
                    }
                }

                HStack(spacing: 8) {
                    Button("全部启用") { sourceEngine.setAllCustomReposEnabled(true) }
                        .buttonStyle(ProGlassSecondaryButtonStyle(compact: true))
                    Button("全部停用") { sourceEngine.setAllCustomReposEnabled(false) }
                        .buttonStyle(ProGlassSecondaryButtonStyle(compact: true))
                    Button("导出源列表") { exportRepos() }
                        .buttonStyle(ProGlassSecondaryButtonStyle(compact: true))
                    Button("导入源列表") { importRepos() }
                        .buttonStyle(ProGlassSecondaryButtonStyle(compact: true))
                    Button("打开规则目录") {
                        NSWorkspace.shared.open(ProPaths.sourceRulesDir)
                    }
                    .buttonStyle(ProGlassSecondaryButtonStyle(compact: true))
                    Spacer()
                    Button("立即刷新") {
                        sourceEngine.reloadRulesFromDisk()
                        Task { await sourceEngine.refreshAllSources() }
                    }
                    .buttonStyle(ProGlassPrimaryButtonStyle(compact: true))
                    .disabled(sourceEngine.isLoading)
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
        onDelete: @escaping () -> Void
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
            }
            Spacer()
            healthPills(health)
            Button(action: onDelete) {
                Image(systemName: "trash")
            }
            .buttonStyle(ProGlassSecondaryButtonStyle(compact: true, destructive: true))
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
