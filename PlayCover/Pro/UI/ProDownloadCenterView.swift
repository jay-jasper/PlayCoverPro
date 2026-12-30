//
//  ProDownloadCenterView.swift
//  PlayCover
//

import AppKit
import SwiftUI

struct ProDownloadCenterView: View {
    @ObservedObject var engine = ProDownloadEngine.shared

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("下载中心（多线程分片 / 断点续传）")
                    .font(.headline)
                Spacer()
                Button {
                    NSWorkspace.shared.open(ProPaths.downloadsDir)
                } label: {
                    Label("打开下载目录", systemImage: "folder")
                }
            }
            .padding(12)

            Divider()

            if engine.tasks.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "arrow.down.circle")
                        .font(.system(size: 38))
                        .foregroundColor(.secondary)
                    Text("当前无下载任务")
                        .foregroundColor(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List {
                    ForEach(engine.tasks) { task in
                        ProDownloadRow(task: task)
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
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("\(task.appItem.name) v\(task.appItem.version)")
                    .font(.headline)
                Spacer()
                Text(statusLabel)
                    .font(.caption)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2)
                    .background(statusColor.opacity(0.18))
                    .foregroundColor(statusColor)
                    .cornerRadius(6)
            }

            if task.status == .downloading || task.status == .paused {
                ProgressView(value: task.progress)
                HStack {
                    Text("\(formatBytes(task.completedBytes)) / \(formatBytes(task.totalBytes))")
                    Spacer()
                    if task.status == .downloading {
                        Text("\(formatBytes(Int64(task.speedBytesPerSec)))/s")
                    }
                }
                .font(.caption)
                .foregroundColor(.secondary)
            }

            if let err = task.errorMessage {
                Text(err).font(.caption).foregroundColor(.red)
            }

            HStack {
                Spacer()
                if task.status == .downloading {
                    Button("暂停") { ProDownloadEngine.shared.pause(task) }
                } else if task.status == .paused || task.status == .failed {
                    Button("继续/重试") { ProDownloadEngine.shared.resume(task) }
                } else if task.status == .completed, let ipa = task.localIPAPath {
                    Button("再次安装") {
                        Installer.install(ipaUrl: ipa, export: false) { _ in }
                    }
                }
                Button("移除") { ProDownloadEngine.shared.remove(task) }
                    .foregroundColor(.red)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
        .padding(.vertical, 6)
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
        case .downloading, .extracting: return .accentColor
        case .sniffing: return .purple
        default: return .orange
        }
    }

    private func formatBytes(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: max(0, bytes), countStyle: .file)
    }
}
