//
//  ProMenuBarPanel.swift
//  PlayCover
//

import AppKit
import SwiftUI

/// Content of the status bar popover.
struct ProMenuBarPanel: View {
    @ObservedObject private var appsVM = AppsVM.shared
    @ObservedObject private var metadataStore = ProAppMetadataStore.shared
    @ObservedObject private var downloads = ProDownloadEngine.shared
    @ObservedObject var state: ProMenuBarState

    let onLaunch: (PlayApp) -> Void
    let onOpenMain: () -> Void
    let onToggleHidden: () -> Void
    let onQuit: () -> Void

    @State private var searchText = ""

    private var displayedApps: [PlayApp] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let matches = query.isEmpty ? appsVM.apps : appsVM.apps.filter { $0.searchText.contains(query) }
        return matches.sorted { first, second in
            let firstPinned = metadataStore.isPinned(first.info.bundleIdentifier)
            let secondPinned = metadataStore.isPinned(second.info.bundleIdentifier)
            if firstPinned != secondPinned { return firstPinned }
            return first.name.localizedCaseInsensitiveCompare(second.name) == .orderedAscending
        }
    }

    private var unfinishedDownloads: Int {
        downloads.tasks.filter { ![.completed, .failed, .paused].contains($0.status) }.count
    }

    var body: some View {
        let apps = displayedApps
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("PlayCover Pro").font(.system(size: 15, weight: .bold))
                    Text(summary).font(.caption).foregroundColor(.secondary)
                }
                Spacer()
                ProIconButton(icon: "macwindow", title: "打开主窗口", action: onOpenMain)
                ProIconButton(icon: "power", title: "退出 PlayCover Pro", action: onQuit)
            }

            // A handful of apps is quicker to scan than to search
            if appsVM.apps.count > 8 {
                ProSearchField(placeholder: "搜索应用", text: $searchText)
            }

            if apps.isEmpty {
                Text(appsVM.apps.isEmpty ? "还没有安装应用" : "没有匹配的应用")
                    .font(.callout)
                    .foregroundColor(.secondary)
                    .frame(maxWidth: .infinity)
                    .frame(height: 76)
            } else if apps.count > 12 {
                ScrollView { grid(apps) }.frame(height: 262)
            } else {
                grid(apps)
            }

            Button(action: onToggleHidden) {
                HStack(spacing: 10) {
                    Image(systemName: state.isHidden ? "eye" : "eye.slash")
                        .font(.system(size: 13, weight: .semibold))
                        .frame(width: 20)
                    Text(state.isHidden ? "恢复已隐藏的应用" : "隐藏所有运行中的应用").font(.system(size: 13, weight: .medium))
                    Spacer()
                    Text("⌥Space").font(.system(size: 11)).foregroundColor(.secondary)
                }
                .proGlassCard(cornerRadius: 11, padding: 10, interactive: true)
            }
            .buttonStyle(.plain)
            .disabled(!state.isHidden && state.running.isEmpty)
            .opacity(!state.isHidden && state.running.isEmpty ? 0.5 : 1)
        }
        .padding(14)
        .frame(width: 320)
        // Keeps text readable whatever is behind the popover
        .background(Color(nsColor: .windowBackgroundColor).opacity(0.6).ignoresSafeArea())
        .tint(ProTheme.accent)
    }

    private var summary: String {
        var parts = [state.running.isEmpty ? "没有应用在运行" : "\(state.running.count) 个应用运行中"]
        if unfinishedDownloads > 0 { parts.append("\(unfinishedDownloads) 个下载中") }
        return parts.joined(separator: " · ")
    }

    private func grid(_ apps: [PlayApp]) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 4), spacing: 6) {
            ForEach(apps, id: \.info.bundleIdentifier) { app in
                ProMenuBarAppTile(app: app, isRunning: state.running.contains(app.info.bundleIdentifier)) {
                    onLaunch(app)
                }
            }
        }
    }
}

private struct ProMenuBarAppTile: View {
    let app: PlayApp
    let isRunning: Bool
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 5) {
                Image(nsImage: ProIconCache.shared.icon(forPath: app.url.path))
                    .resizable()
                    .frame(width: 44, height: 44)
                    .overlay(alignment: .bottomTrailing) {
                        if isRunning {
                            Circle()
                                .fill(Color.green)
                                .overlay(Circle().strokeBorder(Color.white, lineWidth: 1.5))
                                .frame(width: 11, height: 11)
                        }
                    }
                Text(app.name).font(.system(size: 11)).lineLimit(1)
            }
            .padding(.horizontal, 4)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity)
            .background(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(Color.primary.opacity(isHovered ? 0.09 : 0))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .help(isRunning ? "切换到 \(app.name)" : "启动 \(app.name)")
        .accessibilityLabel(app.name + (isRunning ? "，运行中" : ""))
    }
}

@MainActor
final class ProMenuBarState: ObservableObject {
    /// Bundle identifiers of installed apps that are running.
    @Published var running: Set<String> = []
    @Published var isHidden = false
}
