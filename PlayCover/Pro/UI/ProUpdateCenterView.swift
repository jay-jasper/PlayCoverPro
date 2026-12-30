//
//  ProUpdateCenterView.swift
//  PlayCover
//

import SwiftUI

struct ProUpdateCenterView: View {
    @ObservedObject var updateCenter = ProUpdateCenter.shared
    @EnvironmentObject var apps: AppsVM
    @State private var syncClones = true

    var body: some View {
        let rollbackCandidates = apps.apps.filter { updateCenter.hasBackup(for: $0.info.bundleIdentifier) }
        ProPage(title: "更新", subtitle: subtitleText) {
            Button {
                Task { await updateCenter.checkForUpdates(force: true) }
            } label: {
                Label(updateCenter.isChecking ? "检查中…" : "检查更新", systemImage: "arrow.clockwise")
            }
            .buttonStyle(ProGlassSecondaryButtonStyle(compact: true))
            .disabled(updateCenter.isChecking)

            if !updateCenter.availableUpdates.isEmpty {
                Button("全部更新 (\(updateCenter.availableUpdates.count))") {
                    for item in updateCenter.availableUpdates {
                        updateCenter.startUpdate(item, syncClones: syncClones)
                    }
                }
                .buttonStyle(ProGlassPrimaryButtonStyle(compact: true))
            }
        } filters: {
            Toggle("同时更新多开副本", isOn: $syncClones)
                .toggleStyle(.checkbox)
                .font(.system(size: 12))
            Spacer()
        } content: {
            VStack(spacing: 10) {
                if let msg = updateCenter.statusMessage {
                    ProNotice(icon: "info.circle", text: msg) { EmptyView() }
                }
                if updateCenter.availableUpdates.isEmpty && rollbackCandidates.isEmpty {
                    ProEmptyState(icon: "checkmark.circle", title: emptyStateTitle,
                                  message: "更新时会先备份旧版并保留应用数据，失败可以回滚。") { EmptyView() }
                } else {
                    ProPageScroll {
                        LazyVStack(alignment: .leading, spacing: 8) {
                            if updateCenter.availableUpdates.isEmpty {
                                Label(emptyStateTitle, systemImage: "checkmark.circle")
                                    .font(.callout)
                                    .foregroundColor(.secondary)
                                    .padding(.vertical, 6)
                            }
                            ForEach(updateCenter.availableUpdates) { updateRow($0) }

                            if !rollbackCandidates.isEmpty {
                                Text("可回滚的旧版本")
                                    .font(.headline)
                                    .padding(.top, 12)
                                ForEach(rollbackCandidates, id: \.info.bundleIdentifier) { rollbackRow($0) }
                            }
                        }
                    }
                }
            }
        }
        .onAppear {
            Task { await updateCenter.checkForUpdates() }
        }
    }

    private func updateRow(_ item: ProAvailableUpdate) -> some View {
        HStack(spacing: 12) {
            if let app = apps.apps.first(where: { $0.info.bundleIdentifier == item.availableItem.bundleID }) {
                Image(nsImage: ProIconCache.shared.icon(forPath: app.url.path))
                    .resizable()
                    .frame(width: 40, height: 40)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(item.appName).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                Text("v\(item.installedVersion) → v\(item.availableItem.version) · \(item.availableItem.sourceName)"
                     + (item.linkedCloneCount > 0 ? " · \(item.linkedCloneCount) 个多开" : ""))
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            Button("更新") { updateCenter.startUpdate(item, syncClones: syncClones) }
                .buttonStyle(ProGlassPrimaryButtonStyle(compact: true))
        }
        .proGlassCard(cornerRadius: 12, padding: 10)
    }

    private func rollbackRow(_ app: PlayApp) -> some View {
        HStack(spacing: 12) {
            Image(nsImage: ProIconCache.shared.icon(forPath: app.url.path))
                .resizable()
                .frame(width: 34, height: 34)
            VStack(alignment: .leading, spacing: 2) {
                Text(app.name).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                Text(app.info.bundleIdentifier).font(.caption).foregroundColor(.secondary).lineLimit(1)
            }
            Spacer(minLength: 8)
            Button("回滚到上一版本") { _ = updateCenter.rollback(bundleID: app.info.bundleIdentifier) }
                .buttonStyle(ProGlassSecondaryButtonStyle(compact: true))
        }
        .proGlassCard(cornerRadius: 12, padding: 10)
    }

    private var emptyStateTitle: String {
        if updateCenter.isChecking || updateCenter.lastCheckedAt == nil { return "正在检查更新..." }
        let offline = ProSourceEngine.shared.offlineSources.count
        return offline == 0
            ? "未发现可用更新"
            : "未发现可用更新（\(offline) 个源加载失败，结果可能不完整）"
    }

    private var subtitleText: String {
        if let checked = updateCenter.lastCheckedAt {
            return "更新会保留应用数据 · 上次检查 \(checked.formatted(date: .omitted, time: .shortened))"
        }
        return "更新会保留应用数据"
    }
}
