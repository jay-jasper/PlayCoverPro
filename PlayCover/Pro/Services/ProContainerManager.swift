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

    func scanDiskUsage(for bundleIDs: [String]) async {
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

        statsByBundleID = result
    }

    func slimAllCaches(for bundleIDs: [String]) async -> Int64 {
        isBusy = true
        defer { isBusy = false }

        let freed = await Task.detached(priority: .userInitiated) { () -> Int64 in
            var totalFreed: Int64 = 0
            let fm = FileManager.default
            for bid in bundleIDs {
                let dataDir = fm.homeDirectoryForCurrentUser
                    .appendingPathComponent("Library/Containers/\(bid)/Data", isDirectory: true)
                let dirs = [
                    dataDir.appendingPathComponent("Library/Caches"),
                    dataDir.appendingPathComponent("tmp")
                ]
                for dir in dirs {
                    totalFreed += Self.directorySize(at: dir)
                    if let items = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) {
                        for item in items {
                            try? fm.removeItem(at: item)
                        }
                    }
                }
            }
            return totalFreed
        }.value

        await scanDiskUsage(for: bundleIDs)
        let formatted = ByteCountFormatter.string(fromByteCount: freed, countStyle: .file)
        statusMessage = "一键瘦身完成，共释放 \(formatted) 缓存（所有登录态已保留）"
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
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.zip]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.prompt = "选择沙盒存档恢复"

        guard panel.runModal() == .OK, let archiveURL = panel.url else { return }

        let dataURL = containerDataURL(for: bundleID)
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

                    if fm.fileExists(atPath: dataURL.path) {
                        try fm.removeItem(at: dataURL)
                    }
                    try fm.moveItem(at: tmpRestore, to: dataURL)
                }.value
                await scanDiskUsage(for: [bundleID])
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
