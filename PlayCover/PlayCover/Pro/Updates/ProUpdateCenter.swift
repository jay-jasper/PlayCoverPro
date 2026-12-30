//
//  ProUpdateCenter.swift
//  PlayCover
//

import AppKit
import Foundation

public struct ProAvailableUpdate: Identifiable, Sendable {
    public var id: String { bundleID }
    public let bundleID: String
    public let appName: String
    public let installedVersion: String
    public let installedBuild: String
    public let availableItem: ProStoreAppItem
    public let linkedCloneCount: Int
}

@MainActor
final class ProUpdateCenter: ObservableObject {
    static let shared = ProUpdateCenter()

    @Published var availableUpdates: [ProAvailableUpdate] = []
    @Published var isChecking = false
    @Published var lastCheckedAt: Date?
    @Published var statusMessage: String?

    /// - Parameter force: re-download every source instead of accepting a recent catalog.
    func checkForUpdates(force: Bool = false) async {
        guard !isChecking else { return }
        isChecking = true
        defer {
            isChecking = false
            lastCheckedAt = Date()
        }

        if force {
            await ProSourceEngine.shared.refreshAllSources()
        } else {
            await ProSourceEngine.shared.refreshIfStale()
        }

        let catalogByID = Dictionary(
            uniqueKeysWithValues: ProSourceEngine.shared.aggregatedApps.map { ($0.bundleID, $0) }
        )

        var found: [ProAvailableUpdate] = []
        for app in AppsVM.shared.apps {
            let bid = app.info.bundleIdentifier
            // Skip clones in primary list; they are upgraded via their parent original bundleID
            if bid.contains(".pcclone.") { continue }
            guard let agg = catalogByID[bid] else { continue }
            let best = agg.recommendedVariant

            let currentVer = app.info[string: "CFBundleShortVersionString"] ?? app.info.bundleVersion
            let currentBuild = app.info[string: "CFBundleVersion"] ?? ""
            if ProSemVer.isVersion(best.version, newerThan: currentVer, candidateBuild: best.buildNumber, currentBuild: currentBuild) {
                let clones = ProCloneEngine.shared.clones(forOriginal: bid)
                found.append(ProAvailableUpdate(
                    bundleID: bid,
                    appName: app.name,
                    installedVersion: currentVer,
                    installedBuild: currentBuild,
                    availableItem: best,
                    linkedCloneCount: clones.count
                ))
            }
        }

        availableUpdates = found
    }

    func startUpdate(_ update: ProAvailableUpdate, syncClones: Bool = true) {
        ProDownloadEngine.shared.enqueue(
            update.availableItem,
            autoInstall: true,
            isUpgrade: true,
            syncClones: syncClones
        )
    }

    /// Returns nil on success, otherwise a message describing why the upgrade was not applied.
    func performSafeUpgrade(bundleID: String, ipaURL: URL, syncClones: Bool) async -> String? {
        let message = await runSafeUpgrade(bundleID: bundleID, ipaURL: ipaURL, syncClones: syncClones)
        if let message { statusMessage = message }
        return message
    }

    private func runSafeUpgrade(bundleID: String, ipaURL: URL, syncClones: Bool) async -> String? {
        let fm = FileManager.default
        let appLocation = Self.appLocation(for: bundleID)
        let backupLocation = Self.backupLocation(for: bundleID)

        guard NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty else {
            return "应用正在运行，请退出后重试升级"
        }

        // A mislabelled source would otherwise install some other app and report a successful upgrade
        let packageID = await Task.detached { ProArchiveExtractor.bundleIdentifier(inIPA: ipaURL) }.value
        if let packageID, packageID != bundleID {
            return "安装包属于 \(packageID)，与 \(bundleID) 不符，已取消升级"
        }

        // 1. Snapshot current .app for rollback (Data container is untouched). No backup, no upgrade.
        let hadInstalledApp = fm.fileExists(atPath: appLocation.path)
        if hadInstalledApp {
            do {
                try await Task.detached(priority: .userInitiated) {
                    let staged = backupLocation.appendingPathExtension("new")
                    try? FileManager.default.removeItem(at: staged)
                    try FileManager.default.copyItem(at: appLocation, to: staged)
                    try ProFileSwap.replace(backupLocation, with: staged)
                }.value
            } catch {
                return "备份旧版本失败，已取消升级: \(error.localizedDescription)"
            }
        }

        // 2. Run native Installer.install which overwrites .app while preserving Container/Data
        guard let installedURL = await Installer.installAsync(ipaUrl: ipaURL) else {
            guard hadInstalledApp else { return "安装失败" }
            do {
                try ProFileSwap.replace(appLocation, with: backupLocation)
                AppsVM.shared.fetchApps()
                return "升级失败，已自动回滚 \(bundleID)"
            } catch {
                return "升级失败且自动回滚未成功，备份保留在 \(backupLocation.path): \(error.localizedDescription)"
            }
        }

        // 3. Re-apply preset preserving user customizations
        let upgradedApp = PlayApp(appUrl: installedURL)
        ProPresetEngine.shared.applyPresetIfNeeded(for: upgradedApp, isUpgrade: true)

        // 4. Sync linked multi-instance clones if requested
        var cloneFailures: [String] = []
        if syncClones {
            cloneFailures = await ProCloneEngine.shared.upgradeLinkedClones(
                forOriginal: bundleID,
                sourceAppURL: installedURL
            )
        }

        AppsVM.shared.fetchApps()
        availableUpdates.removeAll { $0.bundleID == bundleID }
        statusMessage = cloneFailures.isEmpty
            ? "已完成保留数据升级: \(upgradedApp.name)"
            : "\(upgradedApp.name) 已升级，但 \(cloneFailures.count) 个多开副本未同步: \(cloneFailures.joined(separator: "；"))"
        return nil
    }

    private static func appLocation(for bundleID: String) -> URL {
        AppsVM.appDirectory
            .appendingEscapedPathComponent(bundleID)
            .appendingPathExtension("app")
    }

    private static func backupLocation(for bundleID: String) -> URL {
        ProPaths.backupsDir.appendingPathComponent("\(bundleID).app.bak")
    }

    func hasBackup(for bundleID: String) -> Bool {
        FileManager.default.fileExists(atPath: Self.backupLocation(for: bundleID).path)
    }

    func rollback(bundleID: String) -> Bool {
        let fm = FileManager.default
        let appLocation = Self.appLocation(for: bundleID)
        let backupLocation = Self.backupLocation(for: bundleID)

        guard NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty else {
            statusMessage = "应用正在运行，请退出后再回滚"
            return false
        }
        guard fm.fileExists(atPath: backupLocation.path) else { return false }
        do {
            try ProFileSwap.replace(appLocation, with: backupLocation)
            AppsVM.shared.fetchApps()
            statusMessage = "已回滚到上一版本: \(bundleID)"
            return true
        } catch {
            statusMessage = "回滚失败: \(error.localizedDescription)"
            return false
        }
    }
}
