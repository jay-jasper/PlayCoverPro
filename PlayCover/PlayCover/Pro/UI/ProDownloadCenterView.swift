//
//  ProDownloadCenterView.swift
//  PlayCover
//

import AppKit
import SwiftUI

private enum ProDownloadFilter: String, CaseIterable, Identifiable {
    case all = "全部"
    case active = "进行中"
    case completed = "已完成"
    case failed = "失败"

    var id: String { rawValue }

    func matches(_ status: ProDownloadStatus) -> Bool {
        switch self {
        case .all: return true
        case .active: return status != .completed && status != .failed
        case .completed: return status == .completed
        case .failed: return status == .failed
        }
    }
}

struct ProDownloadCenterView: View {
    @ObservedObject var engine = ProDownloadEngine.shared
    @State private var directURLText = ""
    @State private var filter: ProDownloadFilter = .all
    @State private var requestedPage = 0
    private let pageSize = 20

    private var activeCount: Int {
        engine.tasks.filter { $0.status == .downloading || $0.status == .sniffing || $0.status == .extracting || $0.status == .installing || $0.status == .queued }.count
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
        ProPage(title: "下载", subtitle: "最多 \(ProDownloadEngine.maxConcurrentDownloads) 个同时下载，完成后自动安装") {
            if activeCount > 0 {
                // Speeds are published by the individual tasks, not by the engine observed here
                TimelineView(.periodic(from: .now, by: 1)) { _ in
                    Text("\(ByteCountFormatter.string(fromByteCount: totalSpeed, countStyle: .file))/s")
                        .font(.callout.monospacedDigit())
                        .foregroundColor(.secondary)
                }
                .padding(.trailing, 4)
            }
            ProIconButton(icon: "pause.fill", title: "全部暂停") { engine.pauseAll() }
                .disabled(activeCount == 0)
            ProIconButton(icon: "play.fill", title: "全部继续") { engine.resumeAll() }
                .disabled(pausedCount == 0 && failedCount == 0)
            ProMoreMenu {
                Button("重试失败的任务") { engine.retryFailed() }.disabled(failedCount == 0)
                Button("清理已完成并删除安装包") { engine.clearCompleted() }
                Divider()
                Button("打开下载目录") { NSWorkspace.shared.open(ProPaths.downloadsDir) }
            }
        } filters: {
            ProSearchField(
                placeholder: "粘贴 IPA / ZIP 直链，回车下载安装",
                text: $directURLText,
                icon: "link",
                onSubmit: enqueueDirectURL
            ) {
                if !directURLText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Button("下载安装") { enqueueDirectURL() }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                }
            }
            if !engine.tasks.isEmpty {
                ProSegmentedControl(selection: $filter, segments: ProDownloadFilter.allCases.map { item in
                    ProSegment(value: item, title: "\(item.rawValue) \(engine.tasks.filter { item.matches($0.status) }.count)")
                })
                .onChange(of: filter) { _ in requestedPage = 0 }
            }
        } content: {
            if engine.tasks.isEmpty {
                ProEmptyState(icon: "arrow.down.circle", title: "没有下载任务", message: "在商店点「安装」，或在上方粘贴直链。") {
                    EmptyView()
                }
            } else {
                taskList
            }
        }
    }

    @ViewBuilder
    private var taskList: some View {
        let matching = engine.tasks.filter { filter.matches($0.status) }
        let pageCount = max(1, (matching.count + pageSize - 1) / pageSize)
        // Removing tasks can leave fewer pages than the one that was open
        let page = min(requestedPage, pageCount - 1)

        if matching.isEmpty {
            ProEmptyState(icon: "line.3.horizontal.decrease.circle", title: "没有\(filter.rawValue)的任务", message: "切换上方的筛选查看其他任务。") {
                EmptyView()
            }
        } else {
            ProPageScroll {
                LazyVStack(spacing: 8) {
                    ForEach(matching.dropFirst(page * pageSize).prefix(pageSize)) { task in
                        ProDownloadRow(task: task)
                    }
                    if pageCount > 1 {
                        HStack(spacing: 10) {
                            ProIconButton(icon: "chevron.left", title: "上一页") { requestedPage = page - 1 }
                                .disabled(page == 0)
                            Text("\(page + 1) / \(pageCount)")
                                .font(.caption.monospacedDigit())
                                .foregroundColor(.secondary)
                            ProIconButton(icon: "chevron.right", title: "下一页") { requestedPage = page + 1 }
                                .disabled(page >= pageCount - 1)
                        }
                        .padding(.top, 6)
                    }
                }
            }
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

    private var showsProgress: Bool {
        task.status == .downloading || task.status == .paused || task.status == .extracting || task.status == .installing
    }

    var body: some View {
        HStack(spacing: 12) {
            ProRemoteIcon(url: task.appItem.iconURL, size: 42, fallback: installedIcon)

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(task.appItem.name).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                    if task.isUpgrade { ProGlassPill(text: "升级", color: .orange) }
                }
                HStack(spacing: 5) {
                    Text(statusLabel).foregroundColor(statusColor)
                    Text("· " + details).foregroundColor(.secondary).lineLimit(1)
                }
                .font(.caption.monospacedDigit())

                if showsProgress {
                    ProGlassProgressBar(progress: task.status == .extracting || task.status == .installing ? 1.0 : task.progress)
                        .padding(.top, 2)
                }
                if let err = task.errorMessage {
                    Text(err).font(.caption).foregroundColor(.red).textSelection(.enabled)
                }
            }

            Spacer(minLength: 8)

            if task.status == .downloading || task.status == .queued {
                ProIconButton(icon: "pause.fill", title: "暂停") { ProDownloadEngine.shared.pause(task) }
            } else if task.status == .paused {
                ProIconButton(icon: "play.fill", title: "继续") { ProDownloadEngine.shared.resume(task) }
            } else if task.status == .failed {
                Button("重试") { ProDownloadEngine.shared.resume(task) }
                    .buttonStyle(ProGlassPrimaryButtonStyle(compact: true))
            } else if task.status == .completed, task.localIPAPath != nil {
                Button("再次安装") { ProDownloadEngine.shared.reinstall(task) }
                    .buttonStyle(ProGlassSecondaryButtonStyle(compact: true))
            }
            ProIconButton(icon: "trash", title: "移除任务并删除安装包", destructive: true) {
                ProDownloadEngine.shared.remove(task)
            }
        }
        .proGlassCard(cornerRadius: 12, padding: 12)
    }

    private var details: String {
        var parts: [String] = []
        if showsProgress {
            parts.append("\(formatBytes(task.completedBytes)) / \(formatBytes(task.totalBytes))")
            if task.status == .downloading {
                parts.append("\(Int(task.progress * 100))%")
                parts.append("\(formatBytes(Int64(task.speedBytesPerSec)))/s")
            }
        } else if task.status == .completed {
            if task.totalBytes > 0 { parts.append(formatBytes(task.totalBytes)) }
            if let finishedAt = task.finishedAt {
                parts.append(finishedAt.formatted(date: .abbreviated, time: .shortened))
            }
        }
        if task.appItem.sourceID != "pro.direct" { parts.append("v\(task.appItem.version)") }
        parts.append(task.appItem.sourceName)
        return parts.joined(separator: " · ")
    }

    private var installedIcon: NSImage? {
        AppsVM.shared.apps.first { $0.info.bundleIdentifier == task.appItem.bundleID }
            .map { ProIconCache.shared.icon(forPath: $0.url.path) }
    }

    private var statusLabel: String {
        switch task.status {
        case .queued: return "排队中"
        case .sniffing: return "网页嗅探中"
        case .downloading: return "下载中"
        case .paused: return "已暂停"
        case .extracting: return "解包校验中"
        case .installing: return "安装中"
        case .completed: return "已完成"
        case .failed: return "失败"
        }
    }

    private var statusColor: Color {
        switch task.status {
        case .completed: return .green
        case .failed: return .red
        case .downloading, .extracting, .installing, .sniffing: return ProTheme.accent
        default: return .orange
        }
    }

    private func formatBytes(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: max(0, bytes), countStyle: .file)
    }
}
