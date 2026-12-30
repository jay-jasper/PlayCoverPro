//
//  ProNativeSourceView.swift
//  PlayCover
//

import AppKit
import SwiftUI

struct ProNativeSourceView: View {
    @ObservedObject var storeVM = StoreVM.shared
    let title: String
    let sourceApps: [SourceAppsData]

    @State private var searchText = ""
    @State private var sortAscending = true
    @State private var isGrid = true
    @State private var showAddSourceSheet = false
    @State private var newSourceURL = ""

    private var displayedApps: [SourceAppsData] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let filtered = q.isEmpty ? sourceApps : sourceApps.filter {
            $0.name.lowercased().contains(q) || $0.bundleID.lowercased().contains(q)
        }
        return filtered.sorted { a, b in
            let cmp = a.name.localizedCaseInsensitiveCompare(b.name)
            return sortAscending ? (cmp == .orderedAscending) : (cmp == .orderedDescending)
        }
    }

    var body: some View {
        let displayedApps = self.displayedApps
        ProPage(title: title == "IPA 资源库" ? "全部应用" : title, subtitle: "原生 IPA 源 · \(sourceApps.count) 款应用") {
            ProIconButton(icon: "arrow.clockwise", title: "刷新") { storeVM.resolveSources() }
            Button { showAddSourceSheet = true } label: { Label("添加源", systemImage: "plus") }
                .buttonStyle(ProGlassPrimaryButtonStyle(compact: true))
        } filters: {
            ProSearchField(placeholder: "搜索名称或 Bundle ID", text: $searchText)
            ProSegmentedControl(selection: $sortAscending, segments: [
                ProSegment(value: true, title: "A–Z"),
                ProSegment(value: false, title: "Z–A")
            ])
            ProSegmentedControl(selection: $isGrid, segments: [
                ProSegment(value: true, title: "网格", icon: "square.grid.2x2"),
                ProSegment(value: false, title: "列表", icon: "list.bullet")
            ])
        } content: {
            if displayedApps.isEmpty {
                ProEmptyState(
                    icon: "tray",
                    title: sourceApps.isEmpty ? "这里还没有应用" : "没有匹配的应用",
                    message: sourceApps.isEmpty ? "添加一个 JSON 源，或刷新已有的源。" : "换个名称或 Bundle ID 试试。"
                ) {
                    if sourceApps.isEmpty {
                        Button("添加源") { showAddSourceSheet = true }.buttonStyle(ProGlassPrimaryButtonStyle())
                    }
                }
            } else {
                ProPageScroll {
                    if isGrid {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 150, maximum: 190), spacing: 12)], alignment: .leading, spacing: 12) {
                            ForEach(displayedApps, id: \.link) { app in
                                ProNativeSourceGridCard(app: app, sourceName: title) { enqueueDownload(app) }
                            }
                        }
                    } else {
                        LazyVStack(spacing: 8) {
                            ForEach(displayedApps, id: \.link) { app in
                                HStack(spacing: 12) {
                                    ProSourceAppIcon(bundleID: app.bundleID, lookupURL: app.itunesLookup, size: 40)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(app.name).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                                        Text("v\(app.version) · \(app.bundleID)")
                                            .font(.caption).foregroundColor(.secondary).lineLimit(1)
                                    }
                                    Spacer(minLength: 8)
                                    ProNativeInstallButton(app: app) { enqueueDownload(app) }
                                }
                                .proGlassCard(cornerRadius: 12, padding: 10)
                            }
                        }
                    }
                }
            }
        }
        .sheet(isPresented: $showAddSourceSheet) {
            ProGlassCanvas {
                VStack(alignment: .leading, spacing: 14) {
                    Text("添加原生 IPA 源").font(.title3.weight(.bold))
                    TextField("输入 JSON 源链接 (https://...)", text: $newSourceURL)
                        .textFieldStyle(.roundedBorder)
                    HStack {
                        Spacer()
                        Button("取消") { showAddSourceSheet = false }
                            .buttonStyle(ProGlassSecondaryButtonStyle(compact: true))
                        Button("添加") {
                            let trimmed = newSourceURL.trimmingCharacters(in: .whitespacesAndNewlines)
                            if !trimmed.isEmpty {
                                storeVM.addSource(SourceData(source: trimmed, isEnabled: true))
                                newSourceURL = ""
                                showAddSourceSheet = false
                            }
                        }
                        .buttonStyle(ProGlassPrimaryButtonStyle(compact: true))
                    }
                }
                .padding(20)
            }
            .frame(width: 460, height: 170)
        }
    }

    private func enqueueDownload(_ app: SourceAppsData) {
        guard let url = URL(string: app.link) else { return }
        let item = ProStoreAppItem(
            bundleID: app.bundleID,
            name: app.name,
            version: app.version,
            itunesLookupURL: URL(string: app.itunesLookup),
            downloadSpec: .direct(url: url, headers: [:]),
            sourceID: "native.\(title)",
            sourceName: title
        )
        ProDownloadEngine.shared.enqueue(item, autoInstall: true)
    }
}

private struct ProNativeSourceGridCard: View {
    let app: SourceAppsData
    let sourceName: String
    let onDownload: () -> Void

    var body: some View {
        VStack(spacing: 10) {
            ProSourceAppIcon(bundleID: app.bundleID, lookupURL: app.itunesLookup, size: 64)
                .padding(.top, 4)
            VStack(spacing: 2) {
                Text(app.name).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                Text("v\(app.version)").font(.caption).foregroundColor(.secondary).lineLimit(1)
            }
            ProNativeInstallButton(app: app, action: onDownload)
        }
        .frame(maxWidth: .infinity)
        .proGlassCard(cornerRadius: 14, padding: 12)
    }
}

private struct ProNativeInstallButton: View {
    let app: SourceAppsData
    let action: () -> Void
    @ObservedObject private var downloadEngine = ProDownloadEngine.shared

    var body: some View {
        let isQueued = downloadEngine.activeTask(bundleID: app.bundleID, version: app.version) != nil
        Button(isQueued ? "队列中" : "安装", action: action)
            .buttonStyle(ProGlassPrimaryButtonStyle(compact: true))
            .disabled(isQueued)
    }
}

private struct ProSourceAppIcon: View {
    let bundleID: String
    let lookupURL: String
    let size: CGFloat
    @State private var iconURL: URL?

    var body: some View {
        Group {
            if let iconURL {
                AsyncImage(url: iconURL) { phase in
                    switch phase {
                    case .success(let image):
                        image.resizable().scaledToFill()
                    default:
                        placeholder
                    }
                }
            } else {
                placeholder
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.24, style: .continuous))
        .shadow(color: .black.opacity(0.18), radius: 6, x: 0, y: 3)
        .task {
            if let meta = await ProAppStoreMetadataEnricher.shared.lookup(bundleID: bundleID, region: "cn") {
                if let str = meta.artworkUrl512 ?? meta.artworkUrl100 {
                    iconURL = URL(string: str)
                }
            }
        }
    }

    private var placeholder: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.24, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [Color.blue.opacity(0.28), Color.purple.opacity(0.28)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
            Image(systemName: "app.fill")
                .font(.system(size: size * 0.42))
                .foregroundColor(.white.opacity(0.85))
        }
    }
}
