//
//  ProCloneEngine.swift
//  PlayCover
//

import AppKit
import Foundation

public struct ProCloneRecord: Codable, Identifiable, Equatable, Sendable {
    public var id: String { cloneBundleID }
    public let originalBundleID: String
    public let cloneBundleID: String
    public let cloneIndex: Int
    public var displayName: String
    public let appPath: String
    public let containerPath: String
    public let createdAt: Date
}

@MainActor
final class ProCloneEngine: ObservableObject {
    static let shared = ProCloneEngine()

    @Published var clones: [ProCloneRecord] = []
    @Published var lastError: String?

    /// Bundle IDs of clones currently being assembled. They are not in `clones` yet.
    private var reservedCloneIDs: Set<String> = []

    private init() {
        loadRegistry()
        // Clones made by earlier versions have no entitlements file of their own
        for record in clones where !FileManager.default.fileExists(
            atPath: Self.entitlementsURL(for: record.cloneBundleID).path
        ) {
            Self.storeEntitlements(for: record)
        }
    }

    func loadRegistry() {
        if let data = try? Data(contentsOf: ProPaths.clonesRegistryURL),
           let decoded = try? JSONDecoder().decode([ProCloneRecord].self, from: data) {
            clones = decoded
        }
    }

    func saveRegistry() {
        if let data = try? JSONEncoder().encode(clones) {
            try? data.write(to: ProPaths.clonesRegistryURL, options: .atomic)
        }
    }

    func clones(forOriginal originalBundleID: String) -> [ProCloneRecord] {
        clones.filter { $0.originalBundleID == originalBundleID }
            .sorted { $0.cloneIndex < $1.cloneIndex }
    }

    /// Skips indices that are registered, being assembled, or present on disk without a record, so a
    /// new clone never replaces an existing bundle.
    func nextCloneIndex(for originalBundleID: String) -> Int {
        let used = Set(clones(forOriginal: originalBundleID).map(\.cloneIndex))
        var idx = 2
        while used.contains(idx)
                || reservedCloneIDs.contains(Self.cloneBundleID(for: originalBundleID, index: idx))
                || FileManager.default.fileExists(
                    atPath: Self.cloneAppURL(for: Self.cloneBundleID(for: originalBundleID, index: idx)).path
                ) {
            idx += 1
        }
        return idx
    }

    private static func cloneBundleID(for originalBundleID: String, index: Int) -> String {
        "\(originalBundleID).pcclone.\(index)"
    }

    private static func cloneAppURL(for cloneBundleID: String) -> URL {
        AppsVM.appDirectory
            .appendingEscapedPathComponent(cloneBundleID)
            .appendingPathExtension("app")
    }

    /// Drops records of clones uninstalled elsewhere. Otherwise the next upgrade of the original would
    /// bring the deleted clone back.
    func pruneMissingClones() {
        let fm = FileManager.default
        guard fm.fileExists(atPath: AppsVM.appDirectory.path) else { return }
        let existing = clones.filter { fm.fileExists(atPath: $0.appPath) }
        guard existing.count != clones.count else { return }
        clones = existing
        saveRegistry()
    }

    private static func entitlementsURL(for bundleID: String) -> URL {
        Entitlements.playCoverEntitlementsDir
            .appendingPathComponent(bundleID)
            .appendingPathExtension("plist")
    }

    /// Launching re-signs the app from this file (see `Entitlements.composeEntitlements`), so the isolated
    /// App Group and keychain groups have to be stored here. Signing the bundle with them is not enough.
    private static func storeEntitlements(for record: ProCloneRecord) {
        guard let original = try? [String: Any].read(entitlementsURL(for: record.originalBundleID)) else { return }
        let isolated = ProBundleRewriter.rewriteEntitlements(original, cloneSuffix: ".pcclone.\(record.cloneIndex)")
        do {
            try isolated.store(entitlementsURL(for: record.cloneBundleID))
        } catch {
            Log.shared.error(error)
        }
    }

    private static func isRunning(_ bundleID: String) -> Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty
    }

    // MARK: - Create Isolated Multi-Instance Clone
    @discardableResult
    func createClone(from app: PlayApp, stripPlugIns: Bool = true) async throws -> ProCloneRecord {
        let origBID = app.info.bundleIdentifier
        let index = nextCloneIndex(for: origBID)
        let cloneBID = Self.cloneBundleID(for: origBID, index: index)
        let displayName = "\(app.name) #\(index)"
        let destURL = Self.cloneAppURL(for: cloneBID)
        let sourceURL = app.url

        reservedCloneIDs.insert(cloneBID)
        defer { reservedCloneIDs.remove(cloneBID) }

        let containerURL = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Containers/\(cloneBID)")

        let fm = FileManager.default
        do {
            try await Task.detached(priority: .userInitiated) {
                try Self.assembleCloneBundle(
                    sourceAppURL: sourceURL,
                    destAppURL: destURL,
                    originalBundleID: origBID,
                    cloneBundleID: cloneBID,
                    cloneIndex: index,
                    displayName: displayName,
                    stripPlugIns: stripPlugIns
                )
            }.value

            let record = ProCloneRecord(
                originalBundleID: origBID,
                cloneBundleID: cloneBID,
                cloneIndex: index,
                displayName: displayName,
                appPath: destURL.path,
                containerPath: containerURL.path,
                createdAt: Date()
            )
            clones.append(record)
            saveRegistry()
            Self.storeEntitlements(for: record)

            // Mirror preset to clone
            let clonedApp = PlayApp(appUrl: destURL)
            ProPresetEngine.shared.applyPresetIfNeeded(for: clonedApp, isUpgrade: false)
            AppsVM.shared.fetchApps()
            lastError = nil
            return record
        } catch {
            // Atomic cleanup on failure
            try? fm.removeItem(at: destURL)
            lastError = error.localizedDescription
            throw error
        }
    }

    // MARK: - Upgrade All Linked Clones Preserving Isolated Containers
    /// Returns one message per clone that could not be upgraded. Those clones keep their old version.
    @discardableResult
    func upgradeLinkedClones(forOriginal originalBundleID: String, sourceAppURL: URL) async -> [String] {
        pruneMissingClones()
        var failures: [String] = []
        let linked = clones(forOriginal: originalBundleID)
        for record in linked {
            guard !Self.isRunning(record.cloneBundleID) else {
                failures.append("\(record.displayName): 正在运行，请退出后重试")
                continue
            }
            let destURL = URL(fileURLWithPath: record.appPath)
            let tmpURL = AppsVM.appDirectory.appendingPathComponent("\(record.cloneBundleID).upgrading.app")
            let fm = FileManager.default
            try? fm.removeItem(at: tmpURL)
            do {
                try await Task.detached(priority: .userInitiated) {
                    try Self.assembleCloneBundle(
                        sourceAppURL: sourceAppURL,
                        destAppURL: tmpURL,
                        originalBundleID: record.originalBundleID,
                        cloneBundleID: record.cloneBundleID,
                        cloneIndex: record.cloneIndex,
                        displayName: record.displayName,
                        stripPlugIns: true
                    )
                }.value
                // Deleted while the new bundle was being assembled: do not resurrect it
                guard fm.fileExists(atPath: destURL.path) else {
                    try? fm.removeItem(at: tmpURL)
                    continue
                }
                try ProFileSwap.replace(destURL, with: tmpURL)
                Self.storeEntitlements(for: record)
                let upgradedClone = PlayApp(appUrl: destURL)
                ProPresetEngine.shared.applyPresetIfNeeded(for: upgradedClone, isUpgrade: true)
            } catch {
                try? fm.removeItem(at: tmpURL)
                failures.append("\(record.displayName): \(error.localizedDescription)")
            }
        }
        lastError = failures.isEmpty ? nil : "多开副本同步升级失败: " + failures.joined(separator: "；")
        return failures
    }

    // MARK: - Clone Management Utilities
    func openSandboxDocuments(for bundleID: String) {
        let docs = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Containers/\(bundleID)/Data/Documents")
        if !FileManager.default.fileExists(atPath: docs.path) {
            let container = FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent("Library/Containers/\(bundleID)")
            NSWorkspace.shared.open(container)
        } else {
            NSWorkspace.shared.open(docs)
        }
    }

    /// Returns the message to show to the user.
    func clearCacheKeepingLogin(for bundleID: String, name: String) async -> String {
        // Deleting tmp files under a running app can break it
        guard !Self.isRunning(bundleID) else {
            return "\(name) 正在运行，请退出后再清理缓存"
        }
        let base = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Containers/\(bundleID)/Data")
        let cacheDirs = [
            base.appendingPathComponent("Library/Caches"),
            base.appendingPathComponent("tmp")
        ]
        // Caches can hold tens of thousands of files; do not block the UI
        await Task.detached(priority: .userInitiated) {
            for dir in cacheDirs {
                if let items = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) {
                    for item in items {
                        try? FileManager.default.removeItem(at: item)
                    }
                }
            }
        }.value
        return "已清理 \(name) 缓存（保留登录态）"
    }

    func deleteClone(_ record: ProCloneRecord, removeContainer: Bool) {
        guard !Self.isRunning(record.cloneBundleID) else {
            lastError = "\(record.displayName) 正在运行，请退出后再删除"
            return
        }
        let fm = FileManager.default
        do {
            if fm.fileExists(atPath: record.appPath) {
                try fm.removeItem(atPath: record.appPath)
            }
            if removeContainer, fm.fileExists(atPath: record.containerPath) {
                try fm.removeItem(atPath: record.containerPath)
            }
            lastError = nil
        } catch {
            lastError = "删除 \(record.displayName) 未完成: \(error.localizedDescription)"
            // Keep the record while the bundle still exists, so the deletion can be retried
            if fm.fileExists(atPath: record.appPath) { return }
        }
        try? fm.removeItem(at: Self.entitlementsURL(for: record.cloneBundleID))
        clones.removeAll { $0.cloneBundleID == record.cloneBundleID }
        saveRegistry()
        AppsVM.shared.fetchApps()
    }

    // MARK: - Bundle Assembly
    private nonisolated static func assembleCloneBundle(
        sourceAppURL: URL,
        destAppURL: URL,
        originalBundleID: String,
        cloneBundleID: String,
        cloneIndex: Int,
        displayName: String,
        stripPlugIns: Bool
    ) throws {
        let fm = FileManager.default
        try fm.copyItem(at: sourceAppURL, to: destAppURL)

        // 1. Rewrite Info.plist
        let infoURL = destAppURL.appendingPathComponent("Info.plist")
        try ProBundleRewriter.rewriteInfoPlist(at: infoURL, cloneBundleID: cloneBundleID, displayName: displayName)

        // 2. Strip incompatible appex/Watch bundles (preserve AKInterface.bundle!)
        if stripPlugIns {
            let pluginsDir = destAppURL.appendingPathComponent("PlugIns")
            if let items = try? fm.contentsOfDirectory(at: pluginsDir, includingPropertiesForKeys: nil) {
                for item in items where item.pathExtension == "appex" {
                    try? fm.removeItem(at: item)
                }
            }
            let watchDir = destAppURL.appendingPathComponent("Watch")
            if fm.fileExists(atPath: watchDir.path) {
                try? fm.removeItem(at: watchDir)
            }
        }

        // 3. Draw badge on icon PNGs if present
        applyBadgeToIcons(in: destAppURL, badgeText: "#\(cloneIndex)")

        // 4. Dump, rewrite, and re-sign entitlements
        let infoData = try Data(contentsOf: infoURL)
        let infoDict = (try? PropertyListSerialization.propertyList(from: infoData, format: nil) as? [String: Any]) ?? [:]
        let execName = (infoDict["CFBundleExecutable"] as? String) ?? destAppURL.deletingPathExtension().lastPathComponent
        let execURL = destAppURL.appendingPathComponent(execName)

        let suffix = ".pcclone.\(cloneIndex)"
        let rawEntsXML = (try? PlayTools.fetchEntitlements(execURL)) ?? ""
        var entsDict: [String: Any] = [
            "com.apple.security.app-sandbox": true
        ]
        if let xmlData = rawEntsXML.data(using: .utf8),
           !rawEntsXML.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
           let parsed = try? PropertyListSerialization.propertyList(from: xmlData, format: nil) as? [String: Any] {
            entsDict = parsed
        }
        let rewrittenEnts = ProBundleRewriter.rewriteEntitlements(entsDict, cloneSuffix: suffix)

        let tmpEntsURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("pcclone_ents_\(UUID().uuidString).plist")
        defer { try? fm.removeItem(at: tmpEntsURL) }

        let entsData = try PropertyListSerialization.data(fromPropertyList: rewrittenEnts, format: .xml, options: 0)
        try entsData.write(to: tmpEntsURL, options: .atomic)

        // 5. Ad-hoc deep codesign with isolated entitlements
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/codesign")
        proc.arguments = ["--force", "--deep", "--sign", "-", "--entitlements", tmpEntsURL.path, destAppURL.path]
        let pipe = Pipe()
        proc.standardError = pipe
        try proc.run()
        // Drain before waiting: --deep reports every nested bundle and can fill the pipe buffer
        let errData = pipe.fileHandleForReading.readDataToEndOfFile()
        proc.waitUntilExit()
        if proc.terminationStatus != 0 {
            let errText = String(data: errData, encoding: .utf8) ?? "codesign failed"
            throw NSError(domain: "ProCloneEngine", code: Int(proc.terminationStatus), userInfo: [NSLocalizedDescriptionKey: errText])
        }
    }

    private nonisolated static func applyBadgeToIcons(in appURL: URL, badgeText: String) {
        let fm = FileManager.default
        guard let files = try? fm.contentsOfDirectory(at: appURL, includingPropertiesForKeys: nil) else { return }
        let iconFiles = files.filter {
            $0.pathExtension.lowercased() == "png" && $0.lastPathComponent.lowercased().contains("appicon")
        }
        for iconURL in iconFiles {
            guard let img = NSImage(contentsOf: iconURL) else { continue }
            let size = img.size
            guard size.width >= 40, size.height >= 40 else { continue }

            let badged = NSImage(size: size)
            badged.lockFocus()
            img.draw(in: NSRect(origin: .zero, size: size))

            let badgeDiam = max(18, size.width * 0.36)
            let badgeRect = NSRect(x: size.width - badgeDiam - 2, y: 2, width: badgeDiam, height: badgeDiam)
            NSColor.systemBlue.setFill()
            NSBezierPath(ovalIn: badgeRect).fill()

            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.boldSystemFont(ofSize: badgeDiam * 0.52),
                .foregroundColor: NSColor.white
            ]
            let textSize = badgeText.size(withAttributes: attrs)
            let textOrigin = NSPoint(
                x: badgeRect.midX - textSize.width / 2,
                y: badgeRect.midY - textSize.height / 2
            )
            badgeText.draw(at: textOrigin, withAttributes: attrs)
            badged.unlockFocus()

            if let tiff = badged.tiffRepresentation,
               let rep = NSBitmapImageRep(data: tiff),
               let png = rep.representation(using: .png, properties: [:]) {
                try? png.write(to: iconURL, options: .atomic)
            }
        }
    }
}
