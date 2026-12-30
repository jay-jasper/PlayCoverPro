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

    @Binding public var isSigningSetupShown: Bool

    @State private var selectedView: Int = 101
    @State private var selectedSourceHash: Int? = nil
    @State private var viewWidth: CGFloat = 1000
    @State private var showSourceFolders = true
    @State private var sidebarCollapsed = false
    @State private var selectedBackgroundColor: Color = Color.accentColor
    @State private var selectedTextColor: Color = Color.white

    private let sidebarWidth: CGFloat = 228

    var body: some View {
        GeometryReader { viewGeom in
            ProGlassCanvas {
                HStack(spacing: 0) {
                    if !sidebarCollapsed {
                        floatingGlassSidebar
                            .frame(width: sidebarWidth)
                            .padding(.leading, 12)
                            .padding(.vertical, 12)
                            .transition(.move(edge: .leading).combined(with: .opacity))
                    }

                    // Main Content Stage
                    ZStack(alignment: .topLeading) {
                        contentStage
                            .frame(maxWidth: .infinity, maxHeight: .infinity)

                        // Floating Sidebar Collapse Button when collapsed
                        if sidebarCollapsed {
                            Button {
                                withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
                                    sidebarCollapsed = false
                                }
                            } label: {
                                Image(systemName: "sidebar.left")
                                    .font(.system(size: 13, weight: .semibold))
                            }
                            .buttonStyle(ProGlassSecondaryButtonStyle(compact: true))
                            .padding(.leading, 82)
                            .padding(.top, 10)
                        }
                    }
                }
                .ignoresSafeArea(.all, edges: .top)
            }
            .onAppear {
                self.selectedView = URLObserved.type == .source ? 2 : 101
                ProMenuBarController.shared.start()
                configureMainWindowChrome()
            }
            .toastOverlay {
                HStack {
                    if !sidebarCollapsed {
                        Spacer().frame(width: sidebarWidth + 16)
                    }
                    ToastView()
                        .environmentObject(ToastVM.shared)
                        .environmentObject(InstallVM.shared)
                        .environmentObject(DownloadVM.shared)
                        .frame(width: max(0, sidebarCollapsed ? viewWidth : (viewWidth - sidebarWidth - 24)))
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

    // MARK: - Floating Glassmorphism Sidebar
    private var floatingGlassSidebar: some View {
        VStack(alignment: .leading, spacing: 12) {
            // Top Brand Bar (clears traffic light buttons cleanly)
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [
                                    Color(red: 0.16, green: 0.58, blue: 0.99),
                                    Color(red: 0.54, green: 0.32, blue: 0.98)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .frame(width: 30, height: 30)
                        .shadow(color: Color(red: 0.25, green: 0.50, blue: 0.98).opacity(0.45), radius: 6, y: 3)
                    Image(systemName: "gamecontroller.fill")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundColor(.white)
                }

                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 5) {
                        Text("PlayCover")
                            .font(.system(size: 15, weight: .bold))
                        Text("PRO")
                            .font(.system(size: 9, weight: .heavy))
                            .foregroundColor(.white)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 2)
                            .background(
                                Capsule().fill(
                                    LinearGradient(
                                        colors: [Color.blue, Color.purple],
                                        startPoint: .leading,
                                        endPoint: .trailing
                                    )
                                )
                            )
                    }
                    Text("Apple Silicon Native")
                        .font(.system(size: 10))
                        .foregroundColor(.secondary)
                }

                Spacer()

                Button {
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
                        sidebarCollapsed = true
                    }
                } label: {
                    Image(systemName: "sidebar.left")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(.secondary)
                }
                .buttonStyle(.plain)
                .help("收起侧边栏")
            }
            .padding(.top, 26)
            .padding(.horizontal, 4)

            Divider().opacity(0.35)

            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 4) {
                    sidebarSectionTitle("工作台")

                    sidebarItem(
                        tag: 1,
                        title: "App 库",
                        icon: "square.grid.2x2.fill",
                        badge: apps.apps.isEmpty ? nil : "\(apps.apps.count)",
                        badgeColor: .secondary
                    )

                    sidebarItem(
                        tag: 101,
                        title: "多源聚合商店",
                        icon: "bag.fill",
                        badge: proSources.aggregatedApps.isEmpty ? nil : "\(proSources.aggregatedApps.count)",
                        badgeColor: .blue
                    )

                    let activeDownloads = proDownloads.tasks.filter {
                        $0.status == .downloading || $0.status == .sniffing || $0.status == .extracting
                    }.count
                    sidebarItem(
                        tag: 102,
                        title: "下载中心",
                        icon: "arrow.down.circle.fill",
                        badge: activeDownloads > 0 ? "\(activeDownloads)" : nil,
                        badgeColor: .cyan
                    )

                    sidebarItem(
                        tag: 103,
                        title: "更新中心",
                        icon: "arrow.triangle.2.circlepath",
                        badge: proUpdates.availableUpdates.isEmpty ? nil : "\(proUpdates.availableUpdates.count)",
                        badgeColor: .red
                    )

                    sidebarItem(
                        tag: 104,
                        title: "多开与交互增强",
                        icon: "slider.horizontal.3",
                        badge: nil,
                        badgeColor: .purple
                    )

                    Divider().opacity(0.3).padding(.vertical, 8)

                    HStack {
                        sidebarSectionTitle("原生 IPA 源")
                        Spacer()
                        Button {
                            withAnimation(.easeInOut(duration: 0.18)) {
                                showSourceFolders.toggle()
                            }
                        } label: {
                            Image(systemName: showSourceFolders ? "chevron.down" : "chevron.right")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundColor(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.trailing, 4)

                    sidebarItem(
                        tag: 2,
                        title: "IPA 资源库",
                        icon: "tray.full.fill",
                        badge: nil,
                        badgeColor: .secondary
                    )

                    if showSourceFolders {
                        let enabledSources: [SourceJSON] = store.getEnabledSources()
                        ForEach(enabledSources, id: \.hashValue) { source in
                            let isSelected = (selectedView == 200 && selectedSourceHash == source.hashValue)
                            Button {
                                selectedSourceHash = source.hashValue
                                selectedView = 200
                            } label: {
                                HStack(spacing: 8) {
                                    Image(systemName: "folder.fill")
                                        .font(.system(size: 11))
                                        .foregroundColor(isSelected ? .accentColor : .secondary)
                                    Text(source.name)
                                        .font(.caption.weight(isSelected ? .semibold : .regular))
                                        .lineLimit(1)
                                    Spacer()
                                }
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(
                                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                                        .fill(isSelected ? Color.accentColor.opacity(0.20) : Color.clear)
                                )
                            }
                            .buttonStyle(.plain)
                            .padding(.leading, 8)
                        }
                    }
                }
            }

            Spacer(minLength: 4)

            // Bottom Quick Dock
            VStack(spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "command")
                        .font(.caption2)
                        .foregroundColor(.accentColor)
                    Text("⌥Space 老板键隐藏应用")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                    Spacer()
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.primary.opacity(0.05)))

                HStack(spacing: 8) {
                    Button {
                        importLocalIPAFromSidebar()
                    } label: {
                        Label("导入", systemImage: "plus")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(ProGlassPrimaryButtonStyle(compact: true))

                    Button {
                        NSApp.sendAction(Selector(("showSettingsWindow:")), to: nil, from: nil)
                        NSApp.sendAction(Selector(("showPreferencesWindow:")), to: nil, from: nil)
                    } label: {
                        Image(systemName: "gearshape.fill")
                    }
                    .buttonStyle(ProGlassSecondaryButtonStyle(compact: true))
                    .help("偏好设置")
                }
            }
        }
        .proGlassCard(cornerRadius: 20, padding: 12)
    }

    // MARK: - Active Detail View
    @ViewBuilder
    private var contentStage: some View {
        switch selectedView {
        case 1:
            ProAppLibraryView()
                .padding(.top, 6)
        case 2:
            IPALibraryView(storeVM: store,
                           selectedBackgroundColor: $selectedBackgroundColor,
                           selectedTextColor: $selectedTextColor)
                .environmentObject(store)
                .padding(.top, 14)
        case 101:
            ProStoreView()
                .padding(.top, 6)
        case 102:
            ProDownloadCenterView()
                .padding(.top, 6)
        case 103:
            ProUpdateCenterView()
                .environmentObject(apps)
                .padding(.top, 6)
        case 104:
            ProToolboxView()
                .environmentObject(apps)
                .padding(.top, 6)
        case 200:
            if let hash = selectedSourceHash,
               let src = store.getEnabledSources().first(where: { $0.hashValue == hash }) {
                IPASourceView(storeVM: store,
                              selectedBackgroundColor: $selectedBackgroundColor,
                              selectedTextColor: $selectedTextColor,
                              sourceName: src.name,
                              sourceApps: src.data)
                    .environmentObject(store)
                    .padding(.top, 14)
            } else {
                ProStoreView().padding(.top, 6)
            }
        default:
            ProStoreView().padding(.top, 6)
        }
    }

    private func sidebarSectionTitle(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 11, weight: .semibold))
            .foregroundColor(.secondary)
            .padding(.horizontal, 8)
            .padding(.bottom, 2)
    }

    private func sidebarItem(tag: Int, title: String, icon: String, badge: String?, badgeColor: Color) -> some View {
        let isSelected = (selectedView == tag)
        return Button {
            withAnimation(.spring(response: 0.24, dampingFraction: 0.85)) {
                selectedView = tag
            }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: icon)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(isSelected ? .white : .accentColor)
                    .frame(width: 24, height: 24)
                    .background(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(isSelected
                                ? LinearGradient(colors: [Color(red: 0.16, green: 0.56, blue: 0.99), Color(red: 0.48, green: 0.34, blue: 0.98)], startPoint: .topLeading, endPoint: .bottomTrailing)
                                : LinearGradient(colors: [Color.accentColor.opacity(0.14), Color.accentColor.opacity(0.08)], startPoint: .topLeading, endPoint: .bottomTrailing))
                    )

                Text(title)
                    .font(.system(size: 13, weight: isSelected ? .semibold : .medium))
                    .foregroundColor(.primary)
                    .lineLimit(1)

                Spacer()

                if let badge {
                    Text(badge)
                        .font(.system(size: 10, weight: .bold))
                        .foregroundColor(badgeColor == .red ? .white : badgeColor)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(
                            Capsule().fill(badgeColor == .red ? Color.red.opacity(0.88) : badgeColor.opacity(0.16))
                        )
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 7)
            .background(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(isSelected ? Color.white.opacity(colorScheme == .dark ? 0.12 : 0.62) : Color.clear)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .strokeBorder(isSelected ? Color.white.opacity(colorScheme == .dark ? 0.25 : 0.85) : Color.clear, lineWidth: 0.9)
            )
        }
        .buttonStyle(.plain)
    }

    private func configureMainWindowChrome() {
        DispatchQueue.main.async {
            if let window = NSApplication.shared.windows.first {
                window.titleVisibility = .hidden
                window.titlebarAppearsTransparent = true
                window.styleMask.insert(.fullSizeContentView)
                window.isMovableByWindowBackground = true
            }
        }
    }

    private func importLocalIPAFromSidebar() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "ipa") ?? .data]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.prompt = "安装 IPA"
        if panel.runModal() == .OK, let url = panel.url {
            Installer.install(ipaUrl: url, export: false) { installedURL in
                Task { @MainActor in
                    if installedURL != nil {
                        apps.fetchApps()
                    }
                }
            }
        }
    }
}
