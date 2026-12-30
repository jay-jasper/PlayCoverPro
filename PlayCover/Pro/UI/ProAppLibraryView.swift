//
//  ProAppLibraryView.swift
//  PlayCover
//

import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct ProAppLibraryView: View {
    @EnvironmentObject var appsVM: AppsVM
    @EnvironmentObject var installVM: InstallVM
    @EnvironmentObject var downloadVM: DownloadVM
    @ObservedObject var watchService = ProWatchFolderService.shared
    @ObservedObject var metadataStore = ProAppMetadataStore.shared

    @State private var searchText = ""
    @State private var isGrid = true
    @State private var selectedApp: PlayApp?
    @State private var showSettingsSheet = false
    @State private var showKeymapSheet = false
    @State private var isTargetedForDrop = false
    @State private var statusBanner: String?

    private var displayedApps: [PlayApp] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let base = q.isEmpty ? appsVM.apps : appsVM.apps.filter {
            $0.name.lowercased().contains(q) || $0.info.bundleIdentifier.lowercased().contains(q)
        }
        return base.sorted { a, b in
            let pinA = metadataStore.isPinned(a.info.bundleIdentifier)
            let pinB = metadataStore.isPinned(b.info.bundleIdentifier)
            if pinA != pinB { return pinA }
            return a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
        }
    }

    var body: some View {
        VStack(spacing: 14) {
            headerBar
            bannerView
            if displayedApps.isEmpty {
                emptyStateView
            } else {
                appsContentView
            }
        }
        .overlay(dropOverlay)
        .onDrop(of: [.fileURL], isTargeted: $isTargetedForDrop) { providers in
            handleIPADrop(providers: providers)
        }
        .sheet(isPresented: $showSettingsSheet) {
            if let app = selectedApp {
                AppSettingsView(viewModel: AppSettingsVM(app: app), showKeymapSheet: $showKeymapSheet)
            }
        }
        .sheet(isPresented: $showKeymapSheet) {
            if let app = selectedApp {
                KeymapView(showKeymapSheet: $showKeymapSheet, viewModel: KeymapViewVM(app: app))
            }
        }
    }

    private var headerBar: some View {
        VStack(spacing: 12) {
            HStack(spacing: 12) {
                ProGlassHeader(
                    icon: "square.grid.2x2.fill",
                    title: "App 库",
                    subtitle: "已安装 \(appsVM.apps.count) 款 iOS 应用 · 双击启动，拖拽 .ipa 到窗口即可安装",
                    gradient: [
                        Color(red: 0.20, green: 0.56, blue: 0.99),
                        Color(red: 0.14, green: 0.76, blue: 0.80)
                    ]
                )
                Spacer(minLength: 12)

                Button {
                    appsVM.fetchApps()
                } label: {
                    Label("刷新", systemImage: "arrow.clockwise")
                }
                .buttonStyle(ProGlassSecondaryButtonStyle(compact: true))

                Button {
                    selectIPAFile()
                } label: {
                    Label("导入 IPA", systemImage: "plus")
                }
                .buttonStyle(ProGlassPrimaryButtonStyle(compact: true))
            }

            HStack(spacing: 10) {
                HStack(spacing: 10) {
                    Image(systemName: "magnifyingglass")
                        .foregroundColor(.secondary)
                    TextField("搜索已安装的 iOS 应用或 Bundle ID...", text: $searchText)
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
    }

    @ViewBuilder
    private var bannerView: some View {
        if let pending = watchService.pendingIPAs.first {
            HStack(spacing: 10) {
                Image(systemName: "arrow.down.doc.fill").foregroundColor(.green)
                Text("监听目录发现新 IPA：\(pending.fileName) (\(ByteCountFormatter.string(fromByteCount: pending.sizeBytes, countStyle: .file)))")
                    .font(.caption.weight(.medium))
                    .lineLimit(1)
                Spacer()
                Button("立即安装") { watchService.installDetected(pending) }
                    .buttonStyle(ProGlassPrimaryButtonStyle(compact: true))
                Button("忽略") { watchService.dismissDetected(pending) }
                    .buttonStyle(ProGlassSecondaryButtonStyle(compact: true))
            }
            .proGlassCard(cornerRadius: 12, padding: 10)
        }

        if let banner = statusBanner {
            HStack(spacing: 8) {
                Image(systemName: "sparkles").foregroundColor(.accentColor)
                Text(banner).font(.caption)
                Spacer()
                Button { statusBanner = nil } label: {
                    Image(systemName: "xmark").font(.caption2)
                }
                .buttonStyle(.plain)
            }
            .proGlassCard(cornerRadius: 12, padding: 10)
        }
    }

    private var emptyStateView: some View {
        VStack {
            Spacer(minLength: 0)
            VStack(spacing: 16) {
                ZStack {
                    Circle()
                        .fill(Color.accentColor.opacity(0.14))
                        .frame(width: 72, height: 72)
                    Image(systemName: "plus.app.fill")
                        .font(.system(size: 32))
                        .foregroundColor(.accentColor)
                }
                Text(appsVM.apps.isEmpty ? "还没有安装任何 iOS 应用" : "没有找到匹配的应用")
                    .font(.title3.weight(.semibold))
                Text("将本地 .ipa 文件直接拖放到此窗口，或前往左侧「多源聚合商店」搜索一键下载安装。")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 360)
                Button("选择本地 IPA 安装") {
                    selectIPAFile()
                }
                .buttonStyle(ProGlassPrimaryButtonStyle())
            }
            .frame(maxWidth: 440)
            .proGlassCard(cornerRadius: 20, padding: 30)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var appsContentView: some View {
        ScrollView {
            if isGrid {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 158, maximum: 200), spacing: 14)], spacing: 14) {
                    ForEach(displayedApps, id: \.info.bundleIdentifier) { app in
                        ProAppGridCard(
                            app: app,
                            isSelected: selectedApp?.info.bundleIdentifier == app.info.bundleIdentifier,
                            isPinned: metadataStore.isPinned(app.info.bundleIdentifier),
                            onTogglePin: { metadataStore.togglePin(app.info.bundleIdentifier) },
                            onSelect: { selectedApp = app },
                            onLaunch: { Task { await app.launch() } },
                            onSettings: {
                                selectedApp = app
                                showSettingsSheet = true
                            },
                            onKeymap: {
                                selectedApp = app
                                showKeymapSheet = true
                            },
                            onClone: { createClone(app) },
                            onOpenSandbox: { ProCloneEngine.shared.openSandboxDocuments(for: app.info.bundleIdentifier) },
                            onClearCache: {
                                ProCloneEngine.shared.clearCacheKeepingLogin(for: app.info.bundleIdentifier)
                                statusBanner = "已清理 \(app.name) 缓存（保留登录态）"
                            },
                            onDelete: { app.deleteApp() }
                        )
                    }
                }
                .padding(.bottom, 12)
            } else {
                LazyVStack(spacing: 10) {
                    ForEach(displayedApps, id: \.info.bundleIdentifier) { app in
                        ProAppListCard(
                            app: app,
                            onLaunch: { Task { await app.launch() } },
                            onSettings: {
                                selectedApp = app
                                showSettingsSheet = true
                            },
                            onOpenSandbox: { ProCloneEngine.shared.openSandboxDocuments(for: app.info.bundleIdentifier) },
                            onClone: { createClone(app) },
                            onDelete: { app.deleteApp() }
                        )
                    }
                }
                .padding(.bottom, 12)
            }
        }
    }

    private var dropOverlay: some View {
        RoundedRectangle(cornerRadius: 20, style: .continuous)
            .strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 2.5, dash: [8, 6]))
            .background(Color.accentColor.opacity(0.08).cornerRadius(20))
            .padding(12)
            .opacity(isTargetedForDrop ? 1 : 0)
            .animation(.easeInOut(duration: 0.15), value: isTargetedForDrop)
    }

    private func createClone(_ app: PlayApp) {
        statusBanner = "正在为 \(app.name) 创建多开隔离副本..."
        Task {
            do {
                let rec = try await ProCloneEngine.shared.createClone(from: app)
                statusBanner = "多开副本创建成功: \(rec.displayName)"
            } catch {
                statusBanner = "多开失败: \(error.localizedDescription)"
            }
        }
    }

    private func selectIPAFile() {
        if installVM.inProgress {
            Log.shared.error(PlayCoverError.waitInstallation)
            return
        }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "ipa") ?? .data]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.prompt = "安装 IPA"
        if panel.runModal() == .OK, let url = panel.url {
            Installer.install(ipaUrl: url, export: false) { installedURL in
                Task { @MainActor in
                    if installedURL != nil {
                        appsVM.fetchApps()
                    }
                }
            }
        }
    }

    private func handleIPADrop(providers: [NSItemProvider]) -> Bool {
        for provider in providers where provider.canLoadObject(ofClass: URL.self) {
            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                guard let url, url.pathExtension.lowercased() == "ipa" else { return }
                DispatchQueue.main.async {
                    Installer.install(ipaUrl: url, export: false) { installedURL in
                        Task { @MainActor in
                            if installedURL != nil {
                                appsVM.fetchApps()
                            }
                        }
                    }
                }
            }
            return true
        }
        return false
    }
}

private struct ProAppGridCard: View {
    let app: PlayApp
    let isSelected: Bool
    let isPinned: Bool
    let onTogglePin: () -> Void
    let onSelect: () -> Void
    let onLaunch: () -> Void
    let onSettings: () -> Void
    let onKeymap: () -> Void
    let onClone: () -> Void
    let onOpenSandbox: () -> Void
    let onClearCache: () -> Void
    let onDelete: () -> Void

    private var isClone: Bool {
        app.info.bundleIdentifier.contains(".pcclone.")
    }

    var body: some View {
        VStack(spacing: 10) {
            ZStack(alignment: .topTrailing) {
                Image(nsImage: ProIconCache.shared.icon(forPath: app.url.path))
                    .resizable()
                    .scaledToFit()
                    .frame(width: 72, height: 72)
                    .clipShape(RoundedRectangle(cornerRadius: 17, style: .continuous))
                    .shadow(color: .black.opacity(0.22), radius: 8, x: 0, y: 4)

                if isPinned {
                    Image(systemName: "star.fill")
                        .font(.caption)
                        .foregroundColor(.yellow)
                        .padding(4)
                        .background(Circle().fill(.ultraThinMaterial))
                        .offset(x: 8, y: -6)
                } else if isClone {
                    ProGlassPill(text: "多开", color: .purple)
                        .offset(x: 8, y: -4)
                }
            }

            VStack(spacing: 3) {
                Text(app.name)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                Text("v\(app.info[string: "CFBundleShortVersionString"] ?? app.info.bundleVersion)")
                    .font(.caption2)
                    .foregroundColor(.secondary)
            }

            Button("启动") {
                onLaunch()
            }
            .buttonStyle(ProGlassPrimaryButtonStyle(compact: true))
        }
        .frame(maxWidth: .infinity)
        .proGlassCard(cornerRadius: 18, padding: 14, interactive: true)
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(isSelected ? Color.accentColor.opacity(0.75) : Color.clear, lineWidth: 1.5)
        )
        .onTapGesture(count: 2) { onLaunch() }
        .onTapGesture(count: 1) { onSelect() }
        .contextMenu {
            Button("启动应用", action: onLaunch)
            Button(isPinned ? "取消星标置顶" : "星标置顶", action: onTogglePin)
            Button("应用设置", action: onSettings)
            Button("键位映射", action: onKeymap)
            Divider()
            if !isClone {
                Button("创建多开隔离副本", action: onClone)
            }
            Button("在 Finder 中打开沙盒目录", action: onOpenSandbox)
            Button("清理缓存（保留登录态）", action: onClearCache)
            Divider()
            Button("卸载应用", role: .destructive, action: onDelete)
        }
    }
}

private struct ProAppListCard: View {
    let app: PlayApp
    let onLaunch: () -> Void
    let onSettings: () -> Void
    let onOpenSandbox: () -> Void
    let onClone: () -> Void
    let onDelete: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Image(nsImage: ProIconCache.shared.icon(forPath: app.url.path))
                .resizable()
                .frame(width: 44, height: 44)
                .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                .shadow(color: .black.opacity(0.18), radius: 5, y: 2)

            VStack(alignment: .leading, spacing: 3) {
                Text(app.name).font(.headline)
                HStack(spacing: 6) {
                    Text(app.info.bundleIdentifier).font(.caption2).foregroundColor(.secondary)
                    ProGlassPill(text: "v\(app.info[string: "CFBundleShortVersionString"] ?? app.info.bundleVersion)", color: .blue)
                }
            }
            Spacer()
            Button("沙盒") { onOpenSandbox() }
                .buttonStyle(ProGlassSecondaryButtonStyle(compact: true))
            if !app.info.bundleIdentifier.contains(".pcclone.") {
                Button("多开") { onClone() }
                    .buttonStyle(ProGlassSecondaryButtonStyle(compact: true))
            }
            Button("设置") { onSettings() }
                .buttonStyle(ProGlassSecondaryButtonStyle(compact: true))
            Button("启动") { onLaunch() }
                .buttonStyle(ProGlassPrimaryButtonStyle(compact: true))
        }
        .proGlassCard(cornerRadius: 14, padding: 12, interactive: true)
        .onTapGesture(count: 2) { onLaunch() }
        .contextMenu {
            Button("卸载应用", role: .destructive, action: onDelete)
        }
    }
}
