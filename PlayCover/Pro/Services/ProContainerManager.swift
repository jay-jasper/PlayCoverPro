//
//  ProContainerManager.swift
//  PlayCover
//

import AppKit
import Foundation
import UniformTypeIdentifiers

public struct ProContainerDiskStats: Sendable {
    public let bundleID: String
    public let totalBytes: Int64
    public let cacheBytes: Int64

    public var formattedTotal: String {
        ByteCountFormatter.string(fromByteCount: max(0, totalBytes), countStyle: .file)
    }

    public var formattedCache: String {
        ByteCountFormatter.string(fromByteCount: max(0, cacheBytes), countStyle: .file)
    }
}

@MainActor
final class ProContainerManager: ObservableObject {
    static let shared = ProContainerManager()

    @Published var statsByBundleID: [String: ProContainerDiskStats] = [:]
    @Published var isScanning = false
    @Published var isBusy = false
    @Published var statusMessage: String?

    private init() {}

    func containerDataURL(for bundleID: String) -> URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Containers/\(bundleID)/Data", isDirectory: true)
    }

    private static func isRunning(_ bundleID: String) -> Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty
    }

    /// - Parameter merging: keep the statistics of apps that are not part of this scan.
    func scanDiskUsage(for bundleIDs: [String], merging: Bool = false) async {
        isScanning = true
        defer { isScanning = false }

        let result = await Task.detached(priority: .utility) { () -> [String: ProContainerDiskStats] in
            var map: [String: ProContainerDiskStats] = [:]
            for bid in bundleIDs {
                let dataDir = FileManager.default.homeDirectoryForCurrentUser
                    .appendingPathComponent("Library/Containers/\(bid)/Data", isDirectory: true)
                let total = Self.directorySize(at: dataDir)
                let cache = Self.directorySize(at: dataDir.appendingPathComponent("Library/Caches"))
                    + Self.directorySize(at: dataDir.appendingPathComponent("tmp"))
                map[bid] = ProContainerDiskStats(bundleID: bid, totalBytes: total, cacheBytes: cache)
            }
            return map
        }.value

        if merging {
            statsByBundleID.merge(result) { _, new in new }
        } else {
            statsByBundleID = result
        }
    }

    func slimAllCaches(for bundleIDs: [String]) async -> Int64 {
        isBusy = true
        defer { isBusy = false }

        // Deleting tmp files under a running app can break it
        let running = Set(bundleIDs.filter(Self.isRunning))
        let targets = bundleIDs.filter { !running.contains($0) }

        let freed = await Task.detached(priority: .userInitiated) { () -> Int64 in
            var totalFreed: Int64 = 0
            let fm = FileManager.default
            for bid in targets {
                let dataDir = fm.homeDirectoryForCurrentUser
                    .appendingPathComponent("Library/Containers/\(bid)/Data", isDirectory: true)
                let dirs = [
                    dataDir.appendingPathComponent("Library/Caches"),
                    dataDir.appendingPathComponent("tmp")
                ]
                for dir in dirs {
                    let before = Self.directorySize(at: dir)
                    if let items = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) {
                        for item in items {
                            try? fm.removeItem(at: item)
                        }
                    }
                    totalFreed += max(0, before - Self.directorySize(at: dir))
                }
            }
            return totalFreed
        }.value

        await scanDiskUsage(for: bundleIDs)
        let formatted = ByteCountFormatter.string(fromByteCount: freed, countStyle: .file)
        statusMessage = "一键瘦身完成，共释放 \(formatted) 缓存（所有登录态已保留）"
            + (running.isEmpty ? "" : "，已跳过 \(running.count) 个运行中的应用")
        return freed
    }

    func backupContainerWithPanel(bundleID: String, appName: String) {
        let dataURL = containerDataURL(for: bundleID)
        guard FileManager.default.fileExists(atPath: dataURL.path) else {
            statusMessage = "该应用尚未生成沙盒数据目录"
            return
        }

        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd_HHmm"
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "\(appName)_\(formatter.string(from: Date())).pcbackup.zip"
        panel.allowedContentTypes = [.zip]
        panel.prompt = "导出沙盒存档"

        guard panel.runModal() == .OK, let destURL = panel.url else { return }

        isBusy = true
        statusMessage = "正在打包 \(appName) 沙盒数据..."
        Task {
            defer { isBusy = false }
            do {
                try await Task.detached(priority: .userInitiated) {
                    let proc = Process()
                    proc.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
                    proc.arguments = ["-ck", "--sequesterRsrc", dataURL.path, destURL.path]
                    try proc.run()
                    proc.waitUntilExit()
                    if proc.terminationStatus != 0 {
                        throw NSError(domain: "ProContainerManager", code: Int(proc.terminationStatus), userInfo: [NSLocalizedDescriptionKey: "打包失败"])
                    }
                }.value
                statusMessage = "沙盒存档已导出到: \(destURL.lastPathComponent)"
            } catch {
                statusMessage = "备份失败: \(error.localizedDescription)"
            }
        }
    }

    func restoreContainerWithPanel(bundleID: String, appName: String) {
        guard !Self.isRunning(bundleID) else {
            statusMessage = "\(appName) 正在运行，请退出后再恢复存档"
            return
        }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.zip]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.prompt = "选择沙盒存档恢复"

        guard panel.runModal() == .OK, let archiveURL = panel.url else { return }

        let dataURL = containerDataURL(for: bundleID)
        if FileManager.default.fileExists(atPath: dataURL.path) {
            let alert = NSAlert()
            alert.alertStyle = .warning
            alert.messageText = "用存档覆盖 \(appName) 的现有数据？"
            alert.informativeText = "当前的登录态、存档和设置会被「\(archiveURL.lastPathComponent)」替换，无法撤销。如需保留，请先导出一份存档。"
            alert.addButton(withTitle: "取消")
            alert.addButton(withTitle: "覆盖并恢复").hasDestructiveAction = true
            guard alert.runModal() == .alertSecondButtonReturn else { return }
        }

        isBusy = true
        statusMessage = "正在恢复 \(appName) 沙盒数据..."
        Task {
            defer { isBusy = false }
            do {
                try await Task.detached(priority: .userInitiated) {
                    let fm = FileManager.default
                    let parent = dataURL.deletingLastPathComponent()
                    try fm.createDirectory(at: parent, withIntermediateDirectories: true)

                    let tmpRestore = parent.appendingPathComponent("Data_restoring_\(UUID().uuidString)", isDirectory: true)
                    try fm.createDirectory(at: tmpRestore, withIntermediateDirectories: true)
                    defer { try? fm.removeItem(at: tmpRestore) }

                    let proc = Process()
                    proc.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
                    proc.arguments = ["-xk", archiveURL.path, tmpRestore.path]
                    try proc.run()
                    proc.waitUntilExit()
                    if proc.terminationStatus != 0 {
                        throw NSError(domain: "ProContainerManager", code: Int(proc.terminationStatus), userInfo: [NSLocalizedDescriptionKey: "解压恢复失败"])
                    }

                    try? fm.removeItem(at: tmpRestore.appendingPathComponent("__MACOSX"))
                    let restoredData = try ProContainerArchive.dataRoot(inExtracted: tmpRestore)
                    try ProFileSwap.replace(dataURL, with: restoredData)
                }.value
                await scanDiskUsage(for: [bundleID], merging: true)
                statusMessage = "已成功恢复 \(appName) 的沙盒存档！"
            } catch {
                statusMessage = "恢复失败: \(error.localizedDescription)"
            }
        }
    }

    private nonisolated static func directorySize(at url: URL) -> Int64 {
        let fm = FileManager.default
        guard fm.fileExists(atPath: url.path) else { return 0 }
        var total: Int64 = 0
        if let enumerator = fm.enumerator(
            at: url,
            includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) {
            for case let fileURL as URL in enumerator {
                if let values = try? fileURL.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey]),
                   values.isRegularFile == true,
                   let size = values.fileSize {
                    total += Int64(size)
                }
            }
        }
        return total
    }
}
