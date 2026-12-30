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
        VStack(spacing: 14) {
            // In-view Glass Header (no macOS .toolbar so it never collides with traffic lights or sidebar)
            VStack(spacing: 12) {
                HStack(spacing: 12) {
                    ProGlassHeader(
                        icon: "tray.full.fill",
                        title: title,
                        subtitle: "共 \(displayedApps.count) 款应用 · 点击下载将由 Pro 多线程引擎接管",
                        gradient: [
                            Color(red: 0.22, green: 0.62, blue: 0.98),
                            Color(red: 0.42, green: 0.38, blue: 0.98)
                        ]
                    )
                    Spacer(minLength: 12)

                    Button {
                        showAddSourceSheet = true
                    } label: {
                        Label("添加源", systemImage: "plus")
                    }
                    .buttonStyle(ProGlassSecondaryButtonStyle(compact: true))

                    Button {
                        storeVM.resolveSources()
                    } label: {
                        Label("刷新", systemImage: "arrow.clockwise")
                    }
                    .buttonStyle(ProGlassPrimaryButtonStyle(compact: true))
                }

                // Row 2: Search Bar + Sort + Grid/List
                HStack(spacing: 10) {
                    HStack(spacing: 10) {
                        Image(systemName: "magnifyingglass").foregroundColor(.secondary)
                        TextField("在「\(title)」中搜索应用或 Bundle ID...", text: $searchText)
                            .textFieldStyle(.plain)
                            .font(.subheadline)
                        if !searchText.isEmpty {
                            Button { searchText = "" } label: {
                                Image(systemName: "xmark.circle.fill").foregroundColor(.secondary)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.thinMaterial))
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.white.opacity(0.22), lineWidth: 0.9))

                    Button {
                        sortAscending.toggle()
                    } label: {
                        Label(sortAscending ? "A-Z" : "Z-A", systemImage: "arrow.up.arrow.down")
                    }
                    .buttonStyle(ProGlassSecondaryButtonStyle(compact: true))

                    HStack(spacing: 3) {
                        Button {
                            withAnimation(.spring(response: 0.22)) { isGrid = true }
                        } label: {
                            Image(systemName: "square.grid.2x2")
                                .font(.caption)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 5)
                                .background(Capsule().fill(isGrid ? Color.accentColor.opacity(0.26) : Color.clear))
                        }
                        .buttonStyle(.plain)

                        Button {
                            withAnimation(.spring(response: 0.22)) { isGrid = false }
                        } label: {
                            Image(systemName: "list.bullet")
                                .font(.caption)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 5)
                                .background(Capsule().fill(!isGrid ? Color.accentColor.opacity(0.26) : Color.clear))
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(3)
                    .background(Capsule(style: .continuous).fill(.thinMaterial))
                    .overlay(Capsule(style: .continuous).strokeBorder(Color.white.opacity(0.2), lineWidth: 0.8))
                }
            }
            .proGlassCard(cornerRadius: 18, padding: 16)

            if displayedApps.isEmpty {
                VStack(spacing: 12) {
                    Image(systemName: "tray")
                        .font(.system(size: 36))
                        .foregroundColor(.secondary)
                    Text("当前源暂无匹配应用")
                        .font(.headline)
                    Button("添加原生 IPA 源") { showAddSourceSheet = true }
                        .buttonStyle(ProGlassPrimaryButtonStyle(compact: true))
                }
                .proGlassCard(cornerRadius: 18, padding: 28)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(24)
            } else {
                ScrollView {
                    if isGrid {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 158, maximum: 196), spacing: 14)], spacing: 14) {
                            ForEach(displayedApps, id: \.link) { app in
                                ProNativeSourceGridCard(app: app, sourceName: title) {
                                    enqueueDownload(app)
                                }
                            }
                        }
                        .padding(.bottom, 12)
                    } else {
                        LazyVStack(spacing: 10) {
                            ForEach(displayedApps, id: \.link) { app in
                                HStack(spacing: 12) {
                                    ProSourceAppIcon(bundleID: app.bundleID, lookupURL: app.itunesLookup, size: 44)
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(app.name).font(.headline).lineLimit(1)
                                        HStack(spacing: 6) {
                                            Text(app.bundleID).font(.caption2).foregroundColor(.secondary)
                                            ProGlassPill(text: "v\(app.version)", color: .blue)
                                        }
                                    }
                                    Spacer()
                                    Button(ProDownloadEngine.shared.activeTask(bundleID: app.bundleID, version: app.version) == nil ? "下载安装" : "队列中") {
                                        enqueueDownload(app)
                                    }
                                    .buttonStyle(ProGlassPrimaryButtonStyle(compact: true))
                                    .disabled(ProDownloadEngine.shared.activeTask(bundleID: app.bundleID, version: app.version) != nil)
                                }
                                .proGlassCard(cornerRadius: 14, padding: 12, interactive: true)
                            }
                        }
                        .padding(.bottom, 12)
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
    @ObservedObject private var downloadEngine = ProDownloadEngine.shared

    var body: some View {
        VStack(spacing: 10) {
            ProSourceAppIcon(bundleID: app.bundleID, lookupURL: app.itunesLookup, size: 68)
            VStack(spacing: 3) {
                Text(app.name)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                ProGlassPill(text: "v\(app.version)", color: .blue)
            }
            Button(downloadEngine.activeTask(bundleID: app.bundleID, version: app.version) == nil ? "下载安装" : "队列中") {
                onDownload()
            }
            .buttonStyle(ProGlassPrimaryButtonStyle(compact: true))
            .disabled(downloadEngine.activeTask(bundleID: app.bundleID, version: app.version) != nil)
        }
        .frame(maxWidth: .infinity)
        .proGlassCard(cornerRadius: 18, padding: 14, interactive: true)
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
