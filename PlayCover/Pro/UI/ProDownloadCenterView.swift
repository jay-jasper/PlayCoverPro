//
//  ProDownloadCenterView.swift
//  PlayCover
//

import AppKit
import SwiftUI

struct ProDownloadCenterView: View {
    @ObservedObject var engine = ProDownloadEngine.shared
    @State private var directURLText = ""

    private var activeCount: Int {
        engine.tasks.filter { $0.status == .downloading || $0.status == .sniffing || $0.status == .extracting || $0.status == .queued }.count
    }

    private var failedCount: Int {
        engine.tasks.filter { $0.status == .failed }.count
    }

    private var pausedCount: Int {
        engine.tasks.filter { $0.status == .paused }.count
    }

    private var totalSpeed: Int64 {
        Int64(engine.tasks.filter { $0.status == .downloading }.reduce(0) { $0 + $1.speedBytesPerSec })
    }

    var body: some View {
            VStack(spacing: 14) {
                // Header Glass Card (2-row layout prevents title wrapping at any width)
                VStack(spacing: 12) {
                    HStack(spacing: 12) {
                        ProGlassHeader(
                            icon: "arrow.down.circle.fill",
                            title: "高速下载中心",
                            subtitle: "最多 \(ProDownloadEngine.maxConcurrentDownloads) 路并发 · 断点续传 · 自动解包安装",
                            gradient: [
                                Color(red: 0.10, green: 0.72, blue: 0.92),
                                Color(red: 0.28, green: 0.46, blue: 0.98)
                            ]
                        )
                        Spacer(minLength: 12)

                        if activeCount > 0 {
                            ProGlassPill(
                                text: "\(ByteCountFormatter.string(fromByteCount: totalSpeed, countStyle: .file))/s",
                                color: .cyan,
                                icon: "speedometer"
                            )
                        }

                        Button {
                            NSWorkspace.shared.open(ProPaths.downloadsDir)
                        } label: {
                            Label("打开目录", systemImage: "folder")
                        }
                        .buttonStyle(ProGlassPrimaryButtonStyle(compact: true))
                    }

                    HStack(spacing: 8) {
                        Button {
                            engine.pauseAll()
                        } label: {
                            Label("全部暂停", systemImage: "pause.fill")
                        }
                        .buttonStyle(ProGlassSecondaryButtonStyle(compact: true))
                        .disabled(activeCount == 0)

                        Button {
                            engine.resumeAll()
                        } label: {
                            Label("全部继续", systemImage: "play.fill")
                        }
                        .buttonStyle(ProGlassSecondaryButtonStyle(compact: true))
                        .disabled(pausedCount == 0 && failedCount == 0)

                        Button {
                            engine.retryFailed()
                        } label: {
                            Label("重试失败", systemImage: "arrow.clockwise")
                        }
                        .buttonStyle(ProGlassSecondaryButtonStyle(compact: true))
                        .disabled(failedCount == 0)

                        Button {
                            engine.clearCompleted()
                        } label: {
                            Label("清理已完成", systemImage: "sparkles")
                        }
                        .buttonStyle(ProGlassSecondaryButtonStyle(compact: true))

                        Spacer()
                    }
                }
                .proGlassCard(cornerRadius: 18, padding: 16)

                HStack(spacing: 8) {
                    Image(systemName: "link")
                        .foregroundColor(.secondary)
                    TextField("粘贴 IPA / ZIP 直链，回车一键下载安装", text: $directURLText)
                        .textFieldStyle(.plain)
                        .onSubmit { enqueueDirectURL() }
                    Button("下载安装") { enqueueDirectURL() }
                        .buttonStyle(ProGlassPrimaryButtonStyle(compact: true))
                        .disabled(directURLText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                .proGlassCard(cornerRadius: 18, padding: 16)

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
                        .padding(.bottom, 12)
                    }
                }
            }
        .sheet(item: $engine.activeSnifferTask) { task in
            ProWebDownloadSnifferSheet(taskItem: task)
        }
    }

    private func enqueueDirectURL() {
        if engine.enqueueDirectURL(directURLText) == nil {
            directURLText = ""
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
        case .downloading: return "下载中"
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
