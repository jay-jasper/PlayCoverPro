//
//  ProStoreView.swift
//  PlayCover
//

import AppKit
import SwiftUI

struct ProStoreView: View {
    @ObservedObject var sourceEngine = ProSourceEngine.shared
    @ObservedObject var downloadEngine = ProDownloadEngine.shared

    @State private var searchText = ""
    @State private var showAddRepoSheet = false
    @State private var newRepoName = ""
    @State private var newRepoURL = ""
    @State private var selectedApp: ProAggregatedApp?

    private let regions = ["cn", "us", "hk", "jp"]

    var filteredApps: [ProAggregatedApp] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return sourceEngine.aggregatedApps }
        return sourceEngine.aggregatedApps.filter {
            $0.name.lowercased().contains(q)
                || $0.bundleID.lowercased().contains(q)
                || ($0.category?.lowercased().contains(q) ?? false)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            // Top bar
            HStack(spacing: 10) {
                HStack {
                    Image(systemName: "magnifyingglass")
                        .foregroundColor(.secondary)
                    TextField("搜索聚合源或 App Store 元数据...", text: $searchText)
                        .textFieldStyle(.plain)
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
                .padding(7)
                .background(Color(NSColor.controlBackgroundColor))
                .cornerRadius(8)

                Picker("区", selection: $sourceEngine.selectedRegion) {
                    ForEach(regions, id: \.self) { region in
                        Text(region.uppercased()).tag(region)
                    }
                }
                .frame(width: 72)

                Button {
                    showAddRepoSheet = true
                } label: {
                    Label("管理源", systemImage: "plus.circle")
                }

                Button {
                    sourceEngine.reloadRulesFromDisk()
                    Task { await sourceEngine.refreshAllSources() }
                } label: {
                    Label("刷新", systemImage: "arrow.clockwise")
                }
                .disabled(sourceEngine.isLoading)
            }
            .padding(12)

            if !sourceEngine.offlineSources.isEmpty {
                HStack {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundColor(.orange)
                    Text("部分源加载失败（已自动隔离）: \(sourceEngine.offlineSources.keys.sorted().joined(separator: ", "))")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    Spacer()
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 6)
            }

            Divider()

            if sourceEngine.isLoading && sourceEngine.aggregatedApps.isEmpty {
                VStack(spacing: 12) {
                    ProgressView()
                    Text("正在并发拉取多源目录...")
                        .foregroundColor(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if filteredApps.isEmpty && sourceEngine.appStoreSearchResults.isEmpty {
                VStack(spacing: 12) {
                    Image(systemName: "tray")
                        .font(.system(size: 40))
                        .foregroundColor(.secondary)
                    Text("暂无应用条目")
                        .font(.headline)
                    Text("点击右上角「管理源」订阅 PlayCover/AltStore JSON 源，或将站点规则放入 SourceRules 目录后刷新。")
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 420)
                    HStack {
                        Button("添加 JSON 源") { showAddRepoSheet = true }
                        Button("打开规则目录") {
                            NSWorkspace.shared.open(ProPaths.sourceRulesDir)
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 12) {
                        if !filteredApps.isEmpty {
                            Text("可下载聚合源 (\(filteredApps.count))")
                                .font(.headline)
                                .padding(.horizontal, 14)
                                .padding(.top, 10)

                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 270), spacing: 12)], spacing: 12) {
                                ForEach(filteredApps) { app in
                                    ProStoreAppCard(app: app) { item in
                                        downloadEngine.enqueue(item, autoInstall: true)
                                    } onDetails: {
                                        selectedApp = app
                                    }
                                }
                            }
                            .padding(.horizontal, 14)
                        }

                        if !sourceEngine.appStoreSearchResults.isEmpty {
                            Divider().padding(.vertical, 8)
                            Text("App Store 元数据参考 (\(sourceEngine.selectedRegion.uppercased()))")
                                .font(.headline)
                                .padding(.horizontal, 14)

                            ForEach(sourceEngine.appStoreSearchResults, id: \.bundleId) { meta in
                                HStack(spacing: 12) {
                                    AsyncImage(url: URL(string: meta.artworkUrl100 ?? "")) { img in
                                        img.resizable().scaledToFit()
                                    } placeholder: {
                                        RoundedRectangle(cornerRadius: 8).fill(Color.secondary.opacity(0.2))
                                    }
                                    .frame(width: 44, height: 44)
                                    .cornerRadius(10)

                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(meta.trackName).font(.headline)
                                        Text("\(meta.bundleId) · v\(meta.version ?? "-") · \(meta.primaryGenreName ?? "")")
                                            .font(.caption)
                                            .foregroundColor(.secondary)
                                    }
                                    Spacer()
                                    Button("复制 BundleID") {
                                        NSPasteboard.general.clearContents()
                                        NSPasteboard.general.setString(meta.bundleId, forType: .string)
                                    }
                                    .buttonStyle(.bordered)
                                }
                                .padding(.horizontal, 14)
                                .padding(.vertical, 4)
                            }
                        }
                    }
                    .padding(.bottom, 20)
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
}

private struct ProStoreAppCard: View {
    let app: ProAggregatedApp
    let onInstall: (ProStoreAppItem) -> Void
    let onDetails: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            AsyncImage(url: app.iconURL) { img in
                img.resizable().scaledToFill()
            } placeholder: {
                ZStack {
                    RoundedRectangle(cornerRadius: 12).fill(Color.accentColor.opacity(0.15))
                    Image(systemName: "app.fill").foregroundColor(.accentColor)
                }
            }
            .frame(width: 52, height: 52)
            .cornerRadius(12)

            VStack(alignment: .leading, spacing: 3) {
                Text(app.name)
                    .font(.headline)
                    .lineLimit(1)
                Text("v\(app.latestVersion) · \(app.variants.count) 个源")
                    .font(.caption)
                    .foregroundColor(.secondary)
                if let cat = app.category {
                    Text(cat)
                        .font(.caption2)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.secondary.opacity(0.15))
                        .cornerRadius(4)
                }
            }

            Spacer()

            VStack(spacing: 6) {
                Button("安装") {
                    onInstall(app.recommendedVariant)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)

                if app.variants.count > 1 {
                    Button("切换源") {
                        onDetails()
                    }
                    .buttonStyle(.borderless)
                    .font(.caption2)
                }
            }
        }
        .padding(10)
        .background(Color(NSColor.controlBackgroundColor))
        .cornerRadius(10)
        .onTapGesture { onDetails() }
    }
}

private struct ProStoreAppDetailSheet: View {
    let app: ProAggregatedApp
    let onInstall: (ProStoreAppItem) -> Void
    @Environment(\.dismiss) var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(app.name).font(.title2).bold()
                Spacer()
                Button("关闭") { dismiss() }
            }
            Text(app.bundleID).font(.caption).foregroundColor(.secondary)

            if let notes = app.releaseNotes, !notes.isEmpty {
                ScrollView {
                    Text(notes).font(.callout).frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 120)
            }

            Divider()
            Text("可用包源与版本 (\(app.variants.count))").font(.headline)

            List(app.variants) { item in
                HStack {
                    VStack(alignment: .leading) {
                        Text("\(item.sourceName) — v\(item.version)")
                            .font(.subheadline).bold()
                        Text(item.downloadSpec.primaryURL.absoluteString)
                            .font(.caption2)
                            .foregroundColor(.secondary)
                            .lineLimit(1)
                    }
                    Spacer()
                    Button("下载安装") {
                        onInstall(item)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }
            }
        }
        .padding(16)
        .frame(width: 560, height: 420)
    }
}

private struct ProSourceManagerSheet: View {
    @ObservedObject var sourceEngine = ProSourceEngine.shared
    @Binding var newRepoName: String
    @Binding var newRepoURL: String
    @Binding var isPresented: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("多源订阅管理").font(.title3).bold()
                Spacer()
                Button("打开外置规则目录") {
                    NSWorkspace.shared.open(ProPaths.sourceRulesDir)
                }
                Button("完成") { isPresented = false }
            }

            HStack {
                TextField("源名称（可选）", text: $newRepoName)
                    .frame(width: 140)
                TextField("JSON 源地址 (https://.../repo.json)", text: $newRepoURL)
                Button("添加") {
                    sourceEngine.addCustomRepo(name: newRepoName, url: newRepoURL)
                    newRepoName = ""
                    newRepoURL = ""
                }
                .disabled(newRepoURL.trimmingCharacters(in: .whitespaces).isEmpty)
            }

            List {
                Section("自定义 JSON 源 (\(sourceEngine.customRepos.count))") {
                    ForEach(sourceEngine.customRepos) { repo in
                        HStack {
                            VStack(alignment: .leading) {
                                Text(repo.name).bold()
                                Text(repo.url).font(.caption).foregroundColor(.secondary)
                            }
                            Spacer()
                            Button(role: .destructive) {
                                sourceEngine.removeCustomRepo(id: repo.id)
                            } label: {
                                Image(systemName: "trash")
                            }
                            .buttonStyle(.borderless)
                        }
                    }
                }

                Section("外置 HTML/JS 规则源 (\(sourceEngine.rules.count))") {
                    ForEach(sourceEngine.rules) { rule in
                        HStack {
                            VStack(alignment: .leading) {
                                Text(rule.name).bold()
                                Text(rule.listURL).font(.caption).foregroundColor(.secondary)
                            }
                            Spacer()
                            Text(rule.isDirectDownload ? "直链" : "网页嗅探")
                                .font(.caption2)
                                .foregroundColor(.secondary)
                        }
                    }
                }
            }
        }
        .padding(16)
        .frame(width: 600, height: 420)
    }
}
