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
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("应用更新中心（保留沙盒数据升级）")
                        .font(.headline)
                    if let checked = updateCenter.lastCheckedAt {
                        Text("上次检查: \(checked.formatted(date: .omitted, time: .standard))")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }
                Spacer()
                Toggle("同步升级多开副本", isOn: $syncClones)
                    .toggleStyle(.checkbox)
                Button {
                    Task { await updateCenter.checkForUpdates() }
                } label: {
                    Label("检查更新", systemImage: "arrow.triangle.2.circlepath")
                }
                .disabled(updateCenter.isChecking)
            }
            .padding(12)

            if let msg = updateCenter.statusMessage {
                HStack {
                    Image(systemName: "info.circle").foregroundColor(.accentColor)
                    Text(msg).font(.caption)
                    Spacer()
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 6)
            }

            Divider()

            List {
                Section("可更新应用 (\(updateCenter.availableUpdates.count))") {
                    if updateCenter.availableUpdates.isEmpty {
                        Text("所有已安装应用均已是最新，或尚未订阅对应包源。")
                            .foregroundColor(.secondary)
                            .padding(.vertical, 8)
                    } else {
                        ForEach(updateCenter.availableUpdates) { item in
                            HStack {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(item.appName).font(.headline)
                                    Text("v\(item.installedVersion) → v\(item.availableItem.version) · 来源: \(item.availableItem.sourceName)")
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                    if item.linkedCloneCount > 0 {
                                        Text("关联 \(item.linkedCloneCount) 个多开副本")
                                            .font(.caption2)
                                            .foregroundColor(.accentColor)
                                    }
                                }
                                Spacer()
                                Button("一键升级") {
                                    updateCenter.startUpdate(item, syncClones: syncClones)
                                }
                                .buttonStyle(.borderedProminent)
                                .controlSize(.small)
                            }
                            .padding(.vertical, 4)
                        }
                    }
                }

                let rollbackCandidates = apps.apps.filter { updateCenter.hasBackup(for: $0.info.bundleIdentifier) }
                if !rollbackCandidates.isEmpty {
                    Section("升级回滚快照 (\(rollbackCandidates.count))") {
                        ForEach(rollbackCandidates, id: \.info.bundleIdentifier) { app in
                            HStack {
                                Text("\(app.name) (\(app.info.bundleIdentifier))")
                                Spacer()
                                Button("回滚上一版本") {
                                    _ = updateCenter.rollback(bundleID: app.info.bundleIdentifier)
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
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
}
