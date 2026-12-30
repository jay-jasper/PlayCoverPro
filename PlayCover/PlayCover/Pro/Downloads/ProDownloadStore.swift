//
//  ProDownloadStore.swift
//  PlayCover
//

import Foundation

public enum ProDownloadStatus: String, Codable, Sendable {
    case queued
    case sniffing
    case downloading
    case paused
    case extracting
    case installing
    case completed
    case failed
}

/// A download task as saved to disk, so the queue survives quitting the app.
struct ProDownloadRecord: Codable {
    var id: String
    var appItem: ProStoreAppItem
    var status: ProDownloadStatus
    var totalBytes: Int64
    var completedBytes: Int64
    var errorMessage: String?
    var localIPAPath: URL?
    var resolvedURL: URL?
    var resolvedHeaders: [String: String]
    var resumeData: Data?
    var autoInstall: Bool
    var isUpgrade: Bool
    var syncClonesOnUpgrade: Bool
    var finishedAt: Date?
}

enum ProDownloadStore {
    /// Installed packages are kept this long for "再次安装", then deleted.
    static let packageLifetime: TimeInterval = 7 * 24 * 3600

    /// The file can hold cookies of the download site, so only the user may read it.
    static func save(_ records: [ProDownloadRecord], to url: URL) throws {
        try JSONEncoder().encode(records).write(to: url, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }

    static func load(from url: URL) -> [ProDownloadRecord] {
        guard let data = try? Data(contentsOf: url) else { return [] }
        return (try? JSONDecoder().decode([ProDownloadRecord].self, from: data)) ?? []
    }

    /// Splits saved records into those to show again and those whose package has expired.
    /// Interrupted tasks come back paused: nothing is downloaded or installed without the user asking.
    static func restore(
        _ records: [ProDownloadRecord],
        now: Date = Date()
    ) -> (kept: [ProDownloadRecord], expired: [ProDownloadRecord]) {
        var kept: [ProDownloadRecord] = []
        var expired: [ProDownloadRecord] = []
        for var record in records {
            switch record.status {
            case .completed:
                let packageExists = record.localIPAPath.map { FileManager.default.fileExists(atPath: $0.path) } ?? false
                let age = now.timeIntervalSince(record.finishedAt ?? now)
                if !packageExists || (record.autoInstall && age > packageLifetime) {
                    expired.append(record)
                } else {
                    kept.append(record)
                }
            case .failed, .paused:
                kept.append(record)
            case .queued, .sniffing, .downloading, .extracting, .installing:
                record.status = .paused
                kept.append(record)
            }
        }
        return (kept, expired)
    }

    /// Deletes a package only when it lies directly in the download folder and no other task uses it.
    static func deletePackage(_ package: URL?, in directory: URL, stillUsed: [URL?]) {
        guard let package else { return }
        let path = package.standardizedFileURL.path
        guard package.standardizedFileURL.deletingLastPathComponent().path == directory.standardizedFileURL.path,
              !stillUsed.contains(where: { $0?.standardizedFileURL.path == path }) else { return }
        try? FileManager.default.removeItem(at: package)
    }
}
