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
            VStack(spacing: 14) {
                // Header Glass Card (2-row layout)
                VStack(spacing: 12) {
                    HStack(spacing: 12) {
                        ProGlassHeader(
                            icon: "arrow.triangle.2.circlepath.circle.fill",
                            title: "应用更新中心",
                            subtitle: subtitleText,
                            gradient: [
                                Color(red: 0.14, green: 0.78, blue: 0.56),
                                Color(red: 0.14, green: 0.56, blue: 0.96)
                            ]
                        )
                        Spacer(minLength: 12)

                        Button {
                            Task { await updateCenter.checkForUpdates() }
                        } label: {
                            Label(updateCenter.isChecking ? "检查中..." : "检查更新", systemImage: "arrow.clockwise")
                        }
                        .buttonStyle(ProGlassPrimaryButtonStyle(compact: true))
                        .disabled(updateCenter.isChecking)
                    }

                    HStack(spacing: 12) {
                        Toggle("同步升级多开副本", isOn: $syncClones)
                            .toggleStyle(.checkbox)
                            .font(.caption)
                        Spacer()
                        if !updateCenter.availableUpdates.isEmpty {
                            Button("全部一键升级 (\(updateCenter.availableUpdates.count))") {
                                for item in updateCenter.availableUpdates {
                                    updateCenter.startUpdate(item, syncClones: syncClones)
                                }
                            }
                            .buttonStyle(ProGlassSecondaryButtonStyle(compact: true))
                        }
                    }
                }
                .proGlassCard(cornerRadius: 18, padding: 16)

                if let msg = updateCenter.statusMessage {
                    HStack(spacing: 8) {
                        Image(systemName: "checkmark.seal.fill").foregroundColor(.green)
                        Text(msg).font(.caption)
                        Spacer()
                    }
                    .proGlassCard(cornerRadius: 12, padding: 10)
                }

                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        Text("可更新应用 (\(updateCenter.availableUpdates.count))")
                            .font(.headline)
                            .padding(.horizontal, 4)

                        if updateCenter.availableUpdates.isEmpty {
                            HStack(spacing: 14) {
                                ZStack {
                                    Circle()
                                        .fill(Color.green.opacity(0.16))
                                        .frame(width: 48, height: 48)
                                    Image(systemName: "checkmark.shield.fill")
                                        .font(.title2)
                                        .foregroundColor(.green)
                                }
                                VStack(alignment: .leading, spacing: 3) {
                                    Text("所有已安装应用均已是最新状态")
                                        .font(.subheadline.weight(.semibold))
                                    Text("覆盖升级时会自动备份旧版 .app 并完整保留沙盒 Data 目录，支持一键回滚。")
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                }
                                Spacer()
                            }
                            .proGlassCard(cornerRadius: 16, padding: 16)
                            .padding(.horizontal, 16)
                        } else {
                            LazyVStack(spacing: 12) {
                                ForEach(updateCenter.availableUpdates) { item in
                                    HStack(spacing: 14) {
                                        VStack(alignment: .leading, spacing: 5) {
                                            Text(item.appName).font(.headline)
                                            HStack(spacing: 6) {
                                                ProGlassPill(text: "v\(item.installedVersion)", color: .secondary)
                                                Image(systemName: "arrow.right")
                                                    .font(.caption2)
                                                    .foregroundColor(.secondary)
                                                ProGlassPill(text: "v\(item.availableItem.version)", color: .green)
                                                ProGlassPill(text: item.availableItem.sourceName, color: .blue)
                                                if item.linkedCloneCount > 0 {
                                                    ProGlassPill(text: "含 \(item.linkedCloneCount) 个多开", color: .purple)
                                                }
                                            }
                                        }
                                        Spacer()
                                        Button("保留数据升级") {
                                            updateCenter.startUpdate(item, syncClones: syncClones)
                                        }
                                        .buttonStyle(ProGlassPrimaryButtonStyle(compact: true))
                                    }
                                    .proGlassCard(cornerRadius: 16, padding: 14, interactive: true)
                                }
                            }
                            .padding(.horizontal, 16)
                        }

                        let rollbackCandidates = apps.apps.filter { updateCenter.hasBackup(for: $0.info.bundleIdentifier) }
                        if !rollbackCandidates.isEmpty {
                            Text("升级回滚快照 (\(rollbackCandidates.count))")
                                .font(.headline)
                                .padding(.horizontal, 18)
                                .padding(.top, 6)

                            LazyVStack(spacing: 10) {
                                ForEach(rollbackCandidates, id: \.info.bundleIdentifier) { app in
                                    HStack {
                                        Image(nsImage: NSWorkspace.shared.icon(forFile: app.url.path))
                                            .resizable()
                                            .frame(width: 34, height: 34)
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(app.name).font(.subheadline.weight(.semibold))
                                            Text(app.info.bundleIdentifier).font(.caption2).foregroundColor(.secondary)
                                        }
                                        Spacer()
                                        Button("回滚上一版本") {
                                            _ = updateCenter.rollback(bundleID: app.info.bundleIdentifier)
                                        }
                                        .buttonStyle(ProGlassSecondaryButtonStyle(compact: true))
                                    }
                                    .proGlassCard(cornerRadius: 14, padding: 12)
                                }
                            }
                            .padding(.horizontal, 16)
                        }
                    }
                    .padding(.bottom, 24)
                }
            }
        .onAppear {
            Task { await updateCenter.checkForUpdates() }
        }
    }

    private var subtitleText: String {
        if let checked = updateCenter.lastCheckedAt {
            return "保留沙盒数据覆盖升级 · 上次检查 \(checked.formatted(date: .omitted, time: .standard))"
        }
        return "保留沙盒数据覆盖升级 · 支持多开同步与失败回滚"
    }
}
