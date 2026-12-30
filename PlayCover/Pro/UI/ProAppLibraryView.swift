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
    @State private var appPendingUninstall: PlayApp?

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
        ProPage(title: "App 库", subtitle: "已安装 \(appsVM.apps.count) 款 · 拖入 .ipa 即可安装") {
            ProIconButton(icon: "arrow.clockwise", title: "刷新") { appsVM.fetchApps() }
            Button { selectIPAFile() } label: { Label("导入 IPA", systemImage: "plus") }
                .buttonStyle(ProGlassPrimaryButtonStyle(compact: true))
        } filters: {
            ProSearchField(placeholder: "搜索名称或 Bundle ID", text: $searchText)
            ProSegmentedControl(selection: $isGrid, segments: [
                ProSegment(value: true, title: "网格", icon: "square.grid.2x2"),
                ProSegment(value: false, title: "列表", icon: "list.bullet")
            ])
        } content: {
            VStack(spacing: 10) {
                bannerView
                if displayedApps.isEmpty {
                    emptyStateView
                } else {
                    appsContentView
                }
            }
        }
        .overlay(dropOverlay)
        .onDrop(of: [.fileURL], isTargeted: $isTargetedForDrop) { providers in
            handleIPADrop(providers: providers)
        }
        .alert(
            "卸载「\(appPendingUninstall?.name ?? "")」？",
            isPresented: uninstallBinding,
            presenting: appPendingUninstall
        ) { app in
            Button("卸载", role: .destructive) { app.deleteApp() }
            Button("取消", role: .cancel) {}
        } message: { _ in
            Text("应用会被删除，沙盒数据（登录态与存档）会保留，重新安装后可继续使用。")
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

    private var uninstallBinding: Binding<Bool> {
        Binding(get: { appPendingUninstall != nil }, set: { if !$0 { appPendingUninstall = nil } })
    }

    @ViewBuilder
    private var bannerView: some View {
        if let pending = watchService.pendingIPAs.first {
            ProNotice(
                icon: "arrow.down.doc",
                text: "发现新 IPA：\(pending.fileName)（\(ByteCountFormatter.string(fromByteCount: pending.sizeBytes, countStyle: .file))）"
            ) {
                Button("忽略") { watchService.dismissDetected(pending) }
                    .buttonStyle(ProGlassSecondaryButtonStyle(compact: true))
                Button("安装") { watchService.installDetected(pending) }
                    .buttonStyle(ProGlassPrimaryButtonStyle(compact: true))
            }
        }

        if let banner = statusBanner {
            ProNotice(icon: "info.circle", text: banner) {
                ProIconButton(icon: "xmark", title: "关闭") { statusBanner = nil }
            }
        }
    }

    @ViewBuilder
    private var emptyStateView: some View {
        if appsVM.apps.isEmpty {
            ProEmptyState(icon: "plus.app", title: "还没有安装应用", message: "把 .ipa 拖到这里，或到聚合商店下载安装。") {
                Button("选择 IPA 文件") { selectIPAFile() }
                    .buttonStyle(ProGlassPrimaryButtonStyle())
            }
        } else {
            ProEmptyState(icon: "magnifyingglass", title: "没有匹配的应用", message: "换个名称或 Bundle ID 试试。") {
                Button("清除搜索") { searchText = "" }
                    .buttonStyle(ProGlassSecondaryButtonStyle())
            }
        }
    }

    private var appsContentView: some View {
        ProPageScroll {
            if isGrid {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150, maximum: 190), spacing: 12)], alignment: .leading, spacing: 12) {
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
                                Task {
                                    statusBanner = await ProCloneEngine.shared.clearCacheKeepingLogin(
                                        for: app.info.bundleIdentifier, name: app.name)
                                }
                            },
                            onDelete: { appPendingUninstall = app }
                        )
                    }
                }
            } else {
                LazyVStack(spacing: 8) {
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
                            onDelete: { appPendingUninstall = app }
                        )
                    }
                }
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
            Installer.installAndRefresh(ipaUrl: url)
        }
    }

    private func handleIPADrop(providers: [NSItemProvider]) -> Bool {
        let ipaProviders = providers.filter { $0.canLoadObject(ofClass: URL.self) }
        for provider in ipaProviders {
            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                guard let url, url.pathExtension.lowercased() == "ipa" else { return }
                Task { @MainActor in Installer.installAndRefresh(ipaUrl: url) }
            }
        }
        return !ipaProviders.isEmpty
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
            Image(nsImage: ProIconCache.shared.icon(forPath: app.url.path))
                .resizable()
                .scaledToFit()
                .frame(width: 68, height: 68)
                .padding(.top, 4)

            VStack(spacing: 2) {
                Text(app.name)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)
                Text((isClone ? "多开 · " : "") + "v\(app.info[string: "CFBundleShortVersionString"] ?? app.info.bundleVersion)")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .lineLimit(1)
            }

            HStack(spacing: 6) {
                Button("启动", action: onLaunch)
                    .buttonStyle(ProGlassPrimaryButtonStyle(compact: true))
                ProMoreMenu { menuItems }
            }
        }
        .frame(maxWidth: .infinity)
        .proGlassCard(cornerRadius: 14, padding: 12, interactive: true)
        .overlay(alignment: .topTrailing) {
            if isPinned {
                Image(systemName: "star.fill")
                    .font(.system(size: 11))
                    .foregroundColor(.orange)
                    .padding(10)
                    .accessibilityLabel("已置顶")
            }
        }
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(isSelected ? ProTheme.accent.opacity(0.7) : Color.clear, lineWidth: 1.5)
        )
        .onTapGesture(count: 2) { onLaunch() }
        // Simultaneous, or selecting would wait for the double-click interval to pass
        .simultaneousGesture(TapGesture().onEnded { onSelect() })
        .contextMenu {
            Button("启动应用", action: onLaunch)
            menuItems
        }
    }

    @ViewBuilder
    private var menuItems: some View {
        Button(isPinned ? "取消置顶" : "置顶", action: onTogglePin)
        Button("应用设置", action: onSettings)
        Button("键位映射", action: onKeymap)
        Divider()
        if !isClone {
            Button("创建多开副本", action: onClone)
        }
        Button("打开沙盒目录", action: onOpenSandbox)
        Button("清理缓存（保留登录态）", action: onClearCache)
        Divider()
        Button("卸载应用", role: .destructive, action: onDelete)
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
                .frame(width: 40, height: 40)

            VStack(alignment: .leading, spacing: 2) {
                Text(app.name).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                Text("v\(app.info[string: "CFBundleShortVersionString"] ?? app.info.bundleVersion) · \(app.info.bundleIdentifier)")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            Button("启动") { onLaunch() }
                .buttonStyle(ProGlassPrimaryButtonStyle(compact: true))
            ProMoreMenu {
                Button("应用设置", action: onSettings)
                if !app.info.bundleIdentifier.contains(".pcclone.") {
                    Button("创建多开副本", action: onClone)
                }
                Button("打开沙盒目录", action: onOpenSandbox)
                Divider()
                Button("卸载应用", role: .destructive, action: onDelete)
            }
        }
        .proGlassCard(cornerRadius: 12, padding: 10, interactive: true)
        .onTapGesture(count: 2) { onLaunch() }
        .contextMenu {
            Button("卸载应用", role: .destructive, action: onDelete)
        }
    }
}
