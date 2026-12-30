//
//  ProUpdateCenter.swift
//  PlayCover
//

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

    func checkForUpdates() async {
        isChecking = true
        defer {
            isChecking = false
            lastCheckedAt = Date()
        }

        if ProSourceEngine.shared.aggregatedApps.isEmpty {
            await ProSourceEngine.shared.refreshAllSources()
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

    func performSafeUpgrade(bundleID: String, ipaURL: URL, syncClones: Bool) async {
        let fm = FileManager.default
        let appLocation = AppsVM.appDirectory
            .appendingEscapedPathComponent(bundleID)
            .appendingPathExtension("app")
        let backupLocation = ProPaths.backupsDir
            .appendingPathComponent("\(bundleID).app.bak")

        // 1. Snapshot current .app for instant rollback (Data container is untouched!)
        if fm.fileExists(atPath: appLocation.path) {
            try? fm.removeItem(at: backupLocation)
            try? fm.copyItem(at: appLocation, to: backupLocation)
        }

        // 2. Run native Installer.install which overwrites .app while preserving Container/Data
        let installedURL: URL? = await withCheckedContinuation { cont in
            Installer.install(ipaUrl: ipaURL, export: false) { url in
                cont.resume(returning: url)
            }
        }

        guard let installedURL else {
            // Automatic rollback if upgrade installation failed
            if fm.fileExists(atPath: backupLocation.path) {
                try? fm.removeItem(at: appLocation)
                try? fm.moveItem(at: backupLocation, to: appLocation)
            }
            statusMessage = "升级失败，已自动回滚 \(bundleID)"
            return
        }

        // 3. Re-apply preset preserving user customizations
        let upgradedApp = PlayApp(appUrl: installedURL)
        ProPresetEngine.shared.applyPresetIfNeeded(for: upgradedApp, isUpgrade: true)

        // 4. Sync linked multi-instance clones if requested
        if syncClones {
            await ProCloneEngine.shared.upgradeLinkedClones(forOriginal: bundleID, sourceAppURL: installedURL)
        }

        AppsVM.shared.fetchApps()
        availableUpdates.removeAll { $0.bundleID == bundleID }
        statusMessage = "已完成保留数据升级: \(upgradedApp.name)"
    }

    func hasBackup(for bundleID: String) -> Bool {
        let backupLocation = ProPaths.backupsDir.appendingPathComponent("\(bundleID).app.bak")
        return FileManager.default.fileExists(atPath: backupLocation.path)
    }

    func rollback(bundleID: String) -> Bool {
        let fm = FileManager.default
        let appLocation = AppsVM.appDirectory
            .appendingEscapedPathComponent(bundleID)
            .appendingPathExtension("app")
        let backupLocation = ProPaths.backupsDir
            .appendingPathComponent("\(bundleID).app.bak")

        guard fm.fileExists(atPath: backupLocation.path) else { return false }
        do {
            if fm.fileExists(atPath: appLocation.path) {
                try fm.removeItem(at: appLocation)
            }
            try fm.moveItem(at: backupLocation, to: appLocation)
            AppsVM.shared.fetchApps()
            statusMessage = "已回滚到上一版本: \(bundleID)"
            return true
        } catch {
            statusMessage = "回滚失败: \(error.localizedDescription)"
            return false
        }
    }
}
