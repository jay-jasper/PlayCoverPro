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

    private init() {
        loadRegistry()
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

    func nextCloneIndex(for originalBundleID: String) -> Int {
        let used = Set(clones(forOriginal: originalBundleID).map(\.cloneIndex))
        var idx = 2
        while used.contains(idx) { idx += 1 }
        return idx
    }

    // MARK: - Create Isolated Multi-Instance Clone
    @discardableResult
    func createClone(from app: PlayApp, stripPlugIns: Bool = true) async throws -> ProCloneRecord {
        let origBID = app.info.bundleIdentifier
        let index = nextCloneIndex(for: origBID)
        let suffix = ".pcclone.\(index)"
        let cloneBID = "\(origBID)\(suffix)"
        let displayName = "\(app.name) #\(index)"

        let destURL = AppsVM.appDirectory
            .appendingEscapedPathComponent(cloneBID)
            .appendingPathExtension("app")

        let containerURL = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Containers/\(cloneBID)")

        let fm = FileManager.default
        if fm.fileExists(atPath: destURL.path) {
            try fm.removeItem(at: destURL)
        }

        do {
            try await Task.detached(priority: .userInitiated) {
                try Self.assembleCloneBundle(
                    sourceAppURL: app.url,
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
    func upgradeLinkedClones(forOriginal originalBundleID: String, sourceAppURL: URL) async {
        let linked = clones(forOriginal: originalBundleID)
        for record in linked {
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
                if fm.fileExists(atPath: destURL.path) {
                    try fm.removeItem(at: destURL)
                }
                try fm.moveItem(at: tmpURL, to: destURL)
                let upgradedClone = PlayApp(appUrl: destURL)
                ProPresetEngine.shared.applyPresetIfNeeded(for: upgradedClone, isUpgrade: true)
            } catch {
                try? fm.removeItem(at: tmpURL)
                lastError = "多开副本 \(record.displayName) 同步升级失败: \(error.localizedDescription)"
            }
        }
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

    func clearCacheKeepingLogin(for bundleID: String) {
        let base = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Containers/\(bundleID)/Data")
        let cacheDirs = [
            base.appendingPathComponent("Library/Caches"),
            base.appendingPathComponent("tmp")
        ]
        for dir in cacheDirs {
            if let items = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) {
                for item in items {
                    try? FileManager.default.removeItem(at: item)
                }
            }
        }
    }

    func deleteClone(_ record: ProCloneRecord, removeContainer: Bool) {
        let fm = FileManager.default
        try? fm.removeItem(atPath: record.appPath)
        if removeContainer {
            try? fm.removeItem(atPath: record.containerPath)
        }
        clones.removeAll { $0.cloneBundleID == record.cloneBundleID }
        saveRegistry()
        AppsVM.shared.fetchApps()
    }

    // MARK: - Pure Testable Assembly & Rewriting Helpers
    nonisolated static func rewriteEntitlementsDictionary(
        _ original: [String: Any],
        cloneSuffix: String
    ) -> [String: Any] {
        var updated = original

        if let appGroups = original["com.apple.security.application-groups"] as? [String] {
            updated["com.apple.security.application-groups"] = appGroups.map { group in
                group.hasSuffix(cloneSuffix) ? group : "\(group)\(cloneSuffix)"
            }
        }

        if let keychainGroups = original["keychain-access-groups"] as? [String] {
            updated["keychain-access-groups"] = keychainGroups.map { group in
                group.hasSuffix(cloneSuffix) ? group : "\(group)\(cloneSuffix)"
            }
        }

        if let appID = original["application-identifier"] as? String {
            updated["application-identifier"] = appID.hasSuffix(cloneSuffix) ? appID : "\(appID)\(cloneSuffix)"
        }

        return updated
    }

    nonisolated static func rewriteInfoPlist(
        at infoPlistURL: URL,
        cloneBundleID: String,
        displayName: String
    ) throws {
        let data = try Data(contentsOf: infoPlistURL)
        guard var plist = try PropertyListSerialization.propertyList(
            from: data,
            options: .mutableContainersAndLeaves,
            format: nil
        ) as? [String: Any] else {
            throw NSError(domain: "ProCloneEngine", code: 2001, userInfo: [NSLocalizedDescriptionKey: "无法读取 Info.plist"])
        }

        plist["CFBundleIdentifier"] = cloneBundleID
        plist["CFBundleDisplayName"] = displayName
        plist["CFBundleName"] = displayName

        let outData = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
        try outData.write(to: infoPlistURL, options: .atomic)
    }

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
        try rewriteInfoPlist(at: infoURL, cloneBundleID: cloneBundleID, displayName: displayName)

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
        let rewrittenEnts = rewriteEntitlementsDictionary(entsDict, cloneSuffix: suffix)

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
        proc.waitUntilExit()
        if proc.terminationStatus != 0 {
            let errText = String(data: pipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? "codesign failed"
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
