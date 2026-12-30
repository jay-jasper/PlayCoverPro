//
//  ProDownloadCenterView.swift
//  PlayCover
//

import AppKit
import SwiftUI

struct ProDownloadCenterView: View {
    @ObservedObject var engine = ProDownloadEngine.shared

    private var activeCount: Int {
        engine.tasks.filter { $0.status == .downloading || $0.status == .sniffing || $0.status == .extracting }.count
    }

    private var totalSpeed: Int64 {
        Int64(engine.tasks.filter { $0.status == .downloading }.reduce(0) { $0 + $1.speedBytesPerSec })
    }

    var body: some View {
        ProGlassCanvas {
            VStack(spacing: 14) {
                // Header Glass Card
                HStack(spacing: 12) {
                    ProGlassHeader(
                        icon: "arrow.down.circle.fill",
                        title: "高速下载中心",
                        subtitle: "HTTP Range 多分片断点续传 · 自动解包校验",
                        gradient: [
                            Color(red: 0.10, green: 0.72, blue: 0.92),
                            Color(red: 0.28, green: 0.46, blue: 0.98)
                        ]
                    )
                    Spacer()

                    if activeCount > 0 {
                        ProGlassPill(
                            text: "\(ByteCountFormatter.string(fromByteCount: totalSpeed, countStyle: .file))/s",
                            color: .cyan,
                            icon: "speedometer"
                        )
                    }

                    Button {
                        engine.tasks.removeAll { $0.status == .completed }
                    } label: {
                        Label("清理已完成", systemImage: "sparkles")
                    }
                    .buttonStyle(ProGlassSecondaryButtonStyle(compact: true))

                    Button {
                        NSWorkspace.shared.open(ProPaths.downloadsDir)
                    } label: {
                        Label("打开目录", systemImage: "folder")
                    }
                    .buttonStyle(ProGlassPrimaryButtonStyle(compact: true))
                }
                .proGlassCard(cornerRadius: 18, padding: 16)
                .padding(.horizontal, 16)
                .padding(.top, 14)

                if engine.tasks.isEmpty {
                    VStack(spacing: 14) {
                        ZStack {
                            Circle()
                                .fill(Color.cyan.opacity(0.14))
                                .frame(width: 72, height: 72)
                            Image(systemName: "arrow.down.doc.fill")
                                .font(.system(size: 30))
                                .foregroundColor(.cyan)
                        }
                        Text("下载队列空闲")
                            .font(.title3.weight(.semibold))
                        Text("在「多源聚合商店」或「更新中心」点击安装后，所有直链分片与网页嗅探任务都会在这里实时展示。")
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: 400)
                    }
                    .proGlassCard(cornerRadius: 20, padding: 28)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(24)
                } else {
                    ScrollView {
                        LazyVStack(spacing: 12) {
                            ForEach(engine.tasks) { task in
                                ProDownloadRow(task: task)
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.bottom, 24)
                    }
                }
            }
        }
        .sheet(item: $engine.activeSnifferTask) { task in
            ProWebDownloadSnifferSheet(taskItem: task)
        }
    }
}

private struct ProDownloadRow: View {
    @ObservedObject var task: ProDownloadTaskItem

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Circle()
                    .fill(statusColor)
                    .frame(width: 9, height: 9)
                    .shadow(color: statusColor.opacity(0.7), radius: 4)

                Text("\(task.appItem.name)")
                    .font(.headline)
                ProGlassPill(text: "v\(task.appItem.version)", color: .blue)
                ProGlassPill(text: task.appItem.sourceName, color: .secondary)

                Spacer()
                ProGlassPill(text: statusLabel, color: statusColor)
            }

            if task.status == .downloading || task.status == .paused || task.status == .extracting {
                ProGlassProgressBar(progress: task.status == .extracting ? 1.0 : task.progress)
                HStack {
                    Text("\(formatBytes(task.completedBytes)) / \(formatBytes(task.totalBytes))")
                    Spacer()
                    if task.status == .downloading {
                        Text("\(formatBytes(Int64(task.speedBytesPerSec)))/s · \(Int(task.progress * 100))%")
                            .fontWeight(.medium)
                    }
                }
                .font(.caption)
                .foregroundColor(.secondary)
            }

            if let err = task.errorMessage {
                Text(err)
                    .font(.caption)
                    .foregroundColor(.red)
            }

            HStack(spacing: 8) {
                Spacer()
                if task.status == .downloading {
                    Button("暂停") { ProDownloadEngine.shared.pause(task) }
                        .buttonStyle(ProGlassSecondaryButtonStyle(compact: true))
                } else if task.status == .paused || task.status == .failed {
                    Button("继续/重试") { ProDownloadEngine.shared.resume(task) }
                        .buttonStyle(ProGlassPrimaryButtonStyle(compact: true))
                } else if task.status == .completed, let ipa = task.localIPAPath {
                    Button("再次安装") {
                        Installer.install(ipaUrl: ipa, export: false) { _ in }
                    }
                    .buttonStyle(ProGlassPrimaryButtonStyle(compact: true))
                }
                Button("移除") { ProDownloadEngine.shared.remove(task) }
                    .buttonStyle(ProGlassSecondaryButtonStyle(compact: true, destructive: true))
            }
        }
        .proGlassCard(cornerRadius: 16, padding: 14, interactive: true)
    }

    private var statusLabel: String {
        switch task.status {
        case .queued: return "排队中"
        case .sniffing: return "网页嗅探中"
        case .downloading: return "分片下载中"
        case .paused: return "已暂停"
        case .extracting: return "解包校验中"
        case .completed: return "已完成"
        case .failed: return "失败"
        }
    }

    private var statusColor: Color {
        switch task.status {
        case .completed: return .green
        case .failed: return .red
        case .downloading, .extracting: return .cyan
        case .sniffing: return .purple
        default: return .orange
        }
    }

    private func formatBytes(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: max(0, bytes), countStyle: .file)
    }
}
