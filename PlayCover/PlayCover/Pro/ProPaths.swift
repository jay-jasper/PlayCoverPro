//
//  ProPaths.swift
//  PlayCover
//

import Foundation

enum ProPaths {
    static var rootDir: URL {
        ensureDir(PlayTools.playCoverContainer.appendingPathComponent("Pro", isDirectory: true))
    }

    static var sourceRulesDir: URL {
        ensureDir(rootDir.appendingPathComponent("SourceRules", isDirectory: true))
    }

    static var presetsDir: URL {
        ensureDir(rootDir.appendingPathComponent("Presets", isDirectory: true))
    }

    static var macrosDir: URL {
        ensureDir(rootDir.appendingPathComponent("macros", isDirectory: true))
    }

    static var downloadsDir: URL {
        ensureDir(rootDir.appendingPathComponent("Downloads", isDirectory: true))
    }

    static var iconCacheDir: URL {
        ensureDir(rootDir.appendingPathComponent("IconCache", isDirectory: true))
    }

    static var backupsDir: URL {
        ensureDir(rootDir.appendingPathComponent("Backups", isDirectory: true))
    }

    static var clonesRegistryURL: URL {
        rootDir.appendingPathComponent("clones.json")
    }

    static var customReposURL: URL {
        rootDir.appendingPathComponent("custom_repos.json")
    }

    static var metadataCacheURL: URL {
        rootDir.appendingPathComponent("itunes_metadata_cache.json")
    }

    static var catalogCacheURL: URL {
        rootDir.appendingPathComponent("catalog_cache.json")
    }

    static var windowFramesDir: URL {
        ensureDir(rootDir.appendingPathComponent("WindowFrames", isDirectory: true))
    }

    static func cleanupStaleDownloadTempFiles(olderThanHours: Double = 24) {
        let fm = FileManager.default
        let cutoff = Date().addingTimeInterval(-olderThanHours * 3600)
        guard let items = try? fm.contentsOfDirectory(
            at: downloadsDir,
            includingPropertiesForKeys: [.contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ) else { return }
        for url in items where url.pathExtension == "download" || url.pathExtension == "part" {
            if let mod = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate,
               mod < cutoff {
                try? fm.removeItem(at: url)
            }
        }
    }

    static var downloadQueueURL: URL {
        rootDir.appendingPathComponent("download_queue.json")
    }

    static var githubReleasesCacheURL: URL {
        rootDir.appendingPathComponent("github_releases_cache.json")
    }

    static var sourceHealthURL: URL {
        rootDir.appendingPathComponent("source_health.json")
    }

    private static func ensureDir(_ url: URL) -> URL {
        if !FileManager.default.fileExists(atPath: url.path) {
            try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        }
        return url
    }
}
