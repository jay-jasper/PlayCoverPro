//
//  MainView.swift
//  PlayCover
//

import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct MainView: View {
    @Environment(\.openURL) var openURL
    @Environment(\.colorScheme) var colorScheme
    @Environment(\.controlActiveState) var controlActiveState

    @EnvironmentObject var apps: AppsVM
    @EnvironmentObject var store: StoreVM
    @EnvironmentObject var integrity: AppIntegrity

    @ObservedObject var keyCoverObserved = KeyCoverObservable.shared
    @ObservedObject private var URLObserved = URLObservable.shared
    @ObservedObject private var proUpdates = ProUpdateCenter.shared
    @ObservedObject private var proDownloads = ProDownloadEngine.shared
    @ObservedObject private var proSources = ProSourceEngine.shared
    @ObservedObject private var versionCheck = VersionCheck.shared

    @Binding public var isSigningSetupShown: Bool

    @State private var selectedView: Int = 101
    @State private var selectedSourceHash: Int? = nil
    @State private var viewWidth: CGFloat = 1000
    @State private var sidebarCollapsed = false
    @State private var showQuickSearch = false

    private let sidebarWidth: CGFloat = 212

    var body: some View {
        GeometryReader { viewGeom in
            ProGlassCanvas {
                ZStack(alignment: .topLeading) {
                    HStack(spacing: 0) {
                        if !sidebarCollapsed {
                            sidebar
                                .frame(width: sidebarWidth)
                                .transition(.move(edge: .leading))
                        }
                        contentStage
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .environment(\.proHeaderInset, sidebarCollapsed ? 100 : 0)
                    }

                    if sidebarCollapsed {
                        sidebarToggle
                            .padding(.leading, 82)
                            .padding(.top, 16)
                    }

                    // Hidden Cmd+K trigger + Quick Search Palette overlay
                    Button("") {
                        withAnimation(.spring(response: 0.22, dampingFraction: 0.86)) {
                            showQuickSearch.toggle()
                        }
                    }
                    .keyboardShortcut("k", modifiers: .command)
                    .opacity(0)
                    .frame(width: 0, height: 0)

                    if showQuickSearch {
                        ProQuickSearchPalette(isPresented: $showQuickSearch)
                            .environmentObject(apps)
                            .transition(.opacity.combined(with: .scale(scale: 0.97)))
                            .zIndex(100)
                    }

                    if let updatePrompt = versionCheck.pendingPrompt {
                        ZStack {
                            Color.black.opacity(0.32)
                                .ignoresSafeArea()
                                .onTapGesture { versionCheck.resolvePrompt(.cancel) }

                            VStack(spacing: 16) {
                                HStack(spacing: 14) {
                                    Image(nsImage: ProIconCache.shared.icon(forPath: updatePrompt.app.url.path))
                                        .resizable()
                                        .frame(width: 56, height: 56)
                                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                                        .shadow(color: .black.opacity(0.22), radius: 8, y: 4)

                                    VStack(alignment: .leading, spacing: 5) {
                                        Text("发现新版本 · \(updatePrompt.app.name)")
                                            .font(.title3.weight(.bold))
                                            .lineLimit(1)
                                        HStack(spacing: 6) {
                                            ProGlassPill(text: "v\(updatePrompt.currentVersion)", color: .secondary)
                                            Image(systemName: "arrow.right")
                                                .font(.caption2)
                                                .foregroundColor(.secondary)
                                            ProGlassPill(text: "v\(updatePrompt.newVersion)", color: .green)
                                        }
                                    }
                                    Spacer()
                                }

                                Text("选择「保留数据安全升级」将通过 Pro 高速引擎下载新版，升级前自动备份旧版 .app 并完整保留沙盒 Data 与资源包，失败可一键回滚。")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                                    .frame(maxWidth: .infinity, alignment: .leading)

                                HStack(spacing: 10) {
                                    Button("取消") {
                                        versionCheck.resolvePrompt(.cancel)
                                    }
                                    .buttonStyle(ProGlassSecondaryButtonStyle(compact: true))

                                    Spacer()

                                    Button("仍然启动") {
                                        versionCheck.resolvePrompt(.launchAnyway)
                                    }
                                    .buttonStyle(ProGlassSecondaryButtonStyle(compact: true))

                                    Button {
                                        versionCheck.resolvePrompt(.safeUpgrade)
                                    } label: {
                                        Label("保留数据安全升级", systemImage: "arrow.down.circle.fill")
                                    }
                                    .buttonStyle(ProGlassPrimaryButtonStyle(compact: true))
                                }
                            }
                            .proGlassPanel(cornerRadius: 18, padding: 20)
                            .frame(width: 460)
                        }
                        .transition(.opacity.combined(with: .scale(scale: 0.96)))
                        .zIndex(120)
                    }
                }
                .ignoresSafeArea(.all, edges: .top)
            }
            .onAppear {
                self.selectedView = URLObserved.type == .source ? 2 : 101
                ProMenuBarController.shared.start()
                ProWatchFolderService.shared.startIfEnabled()
                versionCheck.onNavigateToDownloads = {
                    withAnimation(.spring(response: 0.25, dampingFraction: 0.85)) {
                        self.selectedView = 102
                    }
                }
                configureMainWindowChrome()
            }
            .toastOverlay {
                HStack {
                    if !sidebarCollapsed {
                        Spacer().frame(width: sidebarWidth)
                    }
                    ToastView()
                        .environmentObject(ToastVM.shared)
                        .environmentObject(InstallVM.shared)
                        .environmentObject(DownloadVM.shared)
                        .frame(width: max(0, sidebarCollapsed ? viewWidth : (viewWidth - sidebarWidth)))
                        .animation(.spring(), value: sidebarCollapsed)
                }
            }
            .onChange(of: viewGeom.size) { newSize in
                viewWidth = newSize.width
            }
            .alert("alert.moveAppToApplications.title",
                   isPresented: $integrity.integrityOff) {
                Button("alert.moveAppToApplications.move", role: .cancel) {
                    integrity.moveToApps()
                }
                .tint(.accentColor)
                .keyboardShortcut(.defaultAction)
            } message: {
                Text("alert.moveAppToApplications.subtitle")
            }
            // Hosted here once: downloads can start from any page, quick search or the update center
            .sheet(item: $proDownloads.activeSnifferTask) { task in
                ProWebDownloadSnifferSheet(taskItem: task)
            }
            .sheet(isPresented: $isSigningSetupShown) {
                SignSetupView(isSigningSetupShown: $isSigningSetupShown)
            }
            .onChange(of: URLObserved.action) { _ in
                if URLObserved.type == .source {
                    selectedView = 2
                }
            }
            .sheet(isPresented: $keyCoverObserved.isKeyCoverUnlockingPromptShown) {
                KeyCoverUnlockingPrompt()
            }
        }
        .frame(minWidth: 960, minHeight: 620)
    }

    // MARK: - Sidebar
    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 10) {
            // Shares its row with the window buttons
            HStack {
                Spacer()
                sidebarToggle
            }
            .frame(height: 26)

            Button {
                withAnimation(.easeOut(duration: 0.16)) { showQuickSearch = true }
            } label: {
                HStack(spacing: 7) {
                    Image(systemName: "magnifyingglass").font(.system(size: 12))
                    Text("快速搜索").font(.system(size: 13))
                    Spacer()
                    Text("⌘K").font(.system(size: 11))
                }
                .foregroundColor(.secondary)
                .padding(.horizontal, 9)
                .proGlassField()
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 2) {
                    sidebarItem(tag: 1, title: "App 库", icon: "square.grid.2x2", count: apps.apps.count)
                    sidebarItem(tag: 101, title: "聚合商店", icon: "bag", count: proSources.aggregatedApps.count)
                    sidebarItem(tag: 102, title: "下载", icon: "arrow.down.circle",
                                count: activeDownloadCount, highlighted: true)
                    sidebarItem(tag: 103, title: "更新", icon: "arrow.triangle.2.circlepath",
                                count: proUpdates.availableUpdates.count, highlighted: true)
                    sidebarItem(tag: 104, title: "多开与交互", icon: "slider.horizontal.3")

                    Text("原生 IPA 源")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(.secondary)
                        .padding(.horizontal, 9)
                        .padding(.top, 14)
                        .padding(.bottom, 3)

                    sidebarItem(tag: 2, title: "全部应用", icon: "tray.full")
                    ForEach(store.getEnabledSources(), id: \.hashValue) { source in
                        sidebarRow(
                            title: source.name,
                            icon: "folder",
                            isSelected: selectedView == 200 && selectedSourceHash == source.hashValue
                        ) {
                            selectedSourceHash = source.hashValue
                            selectedView = 200
                        }
                    }
                }
            }

            HStack(spacing: 8) {
                Button {
                    importLocalIPAFromSidebar()
                } label: {
                    Label("导入 IPA", systemImage: "plus").frame(maxWidth: .infinity)
                }
                .buttonStyle(ProGlassSecondaryButtonStyle(compact: true))
                Spacer(minLength: 0)
                ProIconButton(icon: "gearshape", title: "偏好设置") { openSettingsWindow() }
            }
        }
        .padding(.horizontal, 12)
        .padding(.top, 8)
        .padding(.bottom, 12)
        .frame(maxHeight: .infinity)
        .background(.ultraThinMaterial)
        .background(Color.white.opacity(colorScheme == .dark ? 0.02 : 0.25))
        .overlay(alignment: .trailing) {
            Rectangle()
                .fill(colorScheme == .dark ? Color.white.opacity(0.10) : Color.black.opacity(0.07))
                .frame(width: 1)
        }
    }

    private var sidebarToggle: some View {
        Button {
            withAnimation(.easeOut(duration: 0.2)) { sidebarCollapsed.toggle() }
        } label: {
            Image(systemName: "sidebar.left")
                .font(.system(size: 14))
                .foregroundColor(.secondary)
                .frame(width: 28, height: 26)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focusable(false)
        .help(sidebarCollapsed ? "显示侧边栏" : "收起侧边栏")
        .accessibilityLabel(sidebarCollapsed ? "显示侧边栏" : "收起侧边栏")
    }

    private var activeDownloadCount: Int {
        proDownloads.tasks.filter {
            $0.status == .downloading || $0.status == .sniffing
                || $0.status == .extracting || $0.status == .installing || $0.status == .queued
        }.count
    }

    // MARK: - Active Detail View
    @ViewBuilder
    private var contentStage: some View {
        switch selectedView {
        case 1:
            ProAppLibraryView()
        case 2:
            ProNativeSourceView(
                title: "IPA 资源库",
                sourceApps: store.sourcesApps
            )
        case 101:
            ProStoreView()
        case 102:
            ProDownloadCenterView()
        case 103:
            ProUpdateCenterView()
                .environmentObject(apps)
        case 104:
            ProToolboxView()
                .environmentObject(apps)
        case 200:
            if let hash = selectedSourceHash,
               let src = store.getEnabledSources().first(where: { $0.hashValue == hash }) {
                ProNativeSourceView(
                    title: src.name,
                    sourceApps: src.data
                )
            } else {
                ProStoreView()
            }
        default:
            ProStoreView()
        }
    }

    private func sidebarItem(tag: Int, title: String, icon: String,
                             count: Int = 0, highlighted: Bool = false) -> some View {
        sidebarRow(title: title, icon: icon, isSelected: selectedView == tag, count: count, highlighted: highlighted) {
            selectedView = tag
        }
    }

    private func sidebarRow(title: String, icon: String, isSelected: Bool,
                            count: Int = 0, highlighted: Bool = false,
                            action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 9) {
                Image(systemName: icon)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundColor(isSelected ? ProTheme.accent : .secondary)
                    .frame(width: 20)
                Text(title)
                    .font(.system(size: 13, weight: isSelected ? .semibold : .regular))
                    .lineLimit(1)
                Spacer(minLength: 4)
                if count > 0 {
                    Text("\(count)")
                        .font(.system(size: 11, weight: highlighted ? .semibold : .regular).monospacedDigit())
                        .foregroundColor(highlighted ? .white : .secondary)
                        .padding(.horizontal, highlighted ? 6 : 0)
                        .padding(.vertical, 1)
                        .background(Capsule().fill(highlighted ? ProTheme.accent : .clear))
                }
            }
            .padding(.horizontal, 9)
            .frame(height: 32)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(isSelected ? Color.white.opacity(colorScheme == .dark ? 0.14 : 0.80) : .clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func configureMainWindowChrome() {
        DispatchQueue.main.async {
            if let window = NSApplication.shared.proMainWindow {
                window.titleVisibility = .hidden
                window.titlebarAppearsTransparent = true
                window.styleMask.insert(.fullSizeContentView)
                // Not movable by its background: AppKit would rebuild the draggable region from every
                // visible card on each scroll step. The strip along the top still drags the window.
                window.isMovableByWindowBackground = false
            }
        }
    }

    /// `showSettingsWindow:` no longer works on macOS 14+, and `SettingsLink` is unavailable on macOS 12.
    /// The app menu's own Settings item (⌘,) works on all of them.
    private func openSettingsWindow() {
        guard let menu = NSApp.mainMenu?.items.first?.submenu,
              let index = menu.items.firstIndex(where: {
                  $0.keyEquivalent == "," && $0.keyEquivalentModifierMask == .command
              }) else { return }
        menu.performActionForItem(at: index)
    }

    private func importLocalIPAFromSidebar() {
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
