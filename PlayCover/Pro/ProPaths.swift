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

    static var downloadQueueURL: URL {
        rootDir.appendingPathComponent("download_queue.json")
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
