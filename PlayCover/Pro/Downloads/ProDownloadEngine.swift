//
//  ProDownloadEngine.swift
//  PlayCover
//

import Foundation

public enum ProDownloadStatus: String, Codable, Sendable {
    case queued
    case sniffing
    case downloading
    case paused
    case extracting
    case completed
    case failed
}

public struct ProSegmentState: Codable, Sendable {
    public let index: Int
    public let start: Int64
    public let end: Int64
    public var downloaded: Int64

    public var isComplete: Bool {
        (start + downloaded) > end
    }
}

public struct ProDownloadMeta: Codable, Sendable {
    public let url: URL
    public let totalBytes: Int64
    public var segments: [ProSegmentState]
}

@MainActor
public final class ProDownloadTaskItem: ObservableObject, Identifiable {
    public let id: String
    public let appItem: ProStoreAppItem
    @Published public var status: ProDownloadStatus = .queued
    @Published public var totalBytes: Int64 = 0
    @Published public var completedBytes: Int64 = 0
    @Published public var speedBytesPerSec: Double = 0
    @Published public var errorMessage: String?
    @Published public var localIPAPath: URL?
    public var resolvedURL: URL?
    public var resolvedHeaders: [String: String] = [:]
    public var autoInstall: Bool = true
    public var isUpgrade: Bool = false
    public var syncClonesOnUpgrade: Bool = false

    public var progress: Double {
        guard totalBytes > 0 else { return 0 }
        return min(1.0, Double(completedBytes) / Double(totalBytes))
    }

    public init(id: String = UUID().uuidString, appItem: ProStoreAppItem, autoInstall: Bool = true) {
        self.id = id
        self.appItem = appItem
        self.autoInstall = autoInstall
    }
}

public enum ProDownloadFlowError: Error, LocalizedError {
    case requiresWebSniffer(URL)

    public var errorDescription: String? {
        switch self {
        case .requiresWebSniffer:
            return "该链接返回了网页，需要通过内置嗅探器获取真实下载地址"
        }
    }
}

// MARK: - Resumable Multi-Segment HTTP Range Downloader
public actor ProRangeDownloader {
    public static func download(
        url: URL,
        headers: [String: String],
        destinationPartURL: URL,
        metaURL: URL,
        segmentCount: Int = 6,
        progressHandler: @escaping @Sendable (Int64, Int64) -> Void
    ) async throws -> URL {
        // 1. Probe server (automatically following 302 redirects) for Content-Type, Content-Length, and Accept-Ranges
        var headReq = URLRequest(url: url)
        headReq.httpMethod = "HEAD"
        headers.forEach { headReq.setValue($1, forHTTPHeaderField: $0) }

        var effectiveURL = url
        var totalBytes: Int64 = -1
        var supportsRanges = false

        if let (_, resp) = try? await URLSession.shared.data(for: headReq),
           let http = resp as? HTTPURLResponse {
            if let finalURL = http.url {
                effectiveURL = finalURL
            }
            let contentType = (http.value(forHTTPHeaderField: "Content-Type") ?? "").lowercased()
            let disposition = (http.value(forHTTPHeaderField: "Content-Disposition") ?? "").lowercased()
            if contentType.contains("text/html") && !disposition.contains("attachment") {
                throw ProDownloadFlowError.requiresWebSniffer(effectiveURL)
            }
            totalBytes = http.expectedContentLength
            let acceptRanges = http.value(forHTTPHeaderField: "Accept-Ranges")?.lowercased() ?? ""
            supportsRanges = (acceptRanges.contains("bytes") && totalBytes > 512 * 1024)
        }

        // Fallback to single-stream download when server doesn't advertise byte ranges (e.g. presigned R2/S3 chunked streams)
        if !supportsRanges || totalBytes <= 0 {
            return try await singleStreamDownload(
                url: effectiveURL,
                headers: headers,
                destinationURL: destinationPartURL,
                progressHandler: progressHandler
            )
        }

        // 2. Load existing resume metadata or create new segment plan
        var meta: ProDownloadMeta
        if let existingData = try? Data(contentsOf: metaURL),
           let decoded = try? JSONDecoder().decode(ProDownloadMeta.self, from: existingData),
           decoded.totalBytes == totalBytes,
           FileManager.default.fileExists(atPath: destinationPartURL.path) {
            meta = decoded
        } else {
            let count = max(1, min(segmentCount, 8))
            let chunkSize = totalBytes / Int64(count)
            var segs: [ProSegmentState] = []
            for i in 0..<count {
                let start = Int64(i) * chunkSize
                let end = (i == count - 1) ? (totalBytes - 1) : (start + chunkSize - 1)
                segs.append(ProSegmentState(index: i, start: start, end: end, downloaded: 0))
            }
            meta = ProDownloadMeta(url: effectiveURL, totalBytes: totalBytes, segments: segs)
            FileManager.default.createFile(atPath: destinationPartURL.path, contents: nil)
            let fh = try FileHandle(forWritingTo: destinationPartURL)
            try fh.truncate(atOffset: UInt64(totalBytes))
            try fh.close()
            try JSONEncoder().encode(meta).write(to: metaURL, options: .atomic)
        }

        // 3. Download incomplete segments concurrently
        let coordinator = SegmentCoordinator(meta: meta, metaURL: metaURL, totalBytes: totalBytes, progressHandler: progressHandler)

        try await withThrowingTaskGroup(of: Void.self) { group in
            for seg in meta.segments where !seg.isComplete {
                group.addTask {
                    try await downloadSegment(
                        url: effectiveURL,
                        headers: headers,
                        segment: seg,
                        partURL: destinationPartURL,
                        coordinator: coordinator
                    )
                }
            }
            try await group.waitForAll()
        }

        try? FileManager.default.removeItem(at: metaURL)
        return destinationPartURL
    }

    private static func downloadSegment(
        url: URL,
        headers: [String: String],
        segment: ProSegmentState,
        partURL: URL,
        coordinator: SegmentCoordinator
    ) async throws {
        var req = URLRequest(url: url)
        headers.forEach { req.setValue($1, forHTTPHeaderField: $0) }
        let resumeStart = segment.start + segment.downloaded
        req.setValue("bytes=\(resumeStart)-\(segment.end)", forHTTPHeaderField: "Range")

        let (bytes, response) = try await URLSession.shared.bytes(for: req)
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw URLError(.badServerResponse)
        }

        let handle = try FileHandle(forWritingTo: partURL)
        defer { try? handle.close() }
        try handle.seek(toOffset: UInt64(resumeStart))

        var buffer = Data()
        buffer.reserveCapacity(64 * 1024)
        var written = segment.downloaded

        for try await byte in bytes {
            try Task.checkCancellation()
            buffer.append(byte)
            if buffer.count >= 64 * 1024 {
                try handle.write(contentsOf: buffer)
                written += Int64(buffer.count)
                buffer.removeAll(keepingCapacity: true)
                await coordinator.update(segmentIndex: segment.index, downloaded: written)
            }
        }
        if !buffer.isEmpty {
            try handle.write(contentsOf: buffer)
            written += Int64(buffer.count)
            await coordinator.update(segmentIndex: segment.index, downloaded: written)
        }
    }

    private static func singleStreamDownload(
        url: URL,
        headers: [String: String],
        destinationURL: URL,
        progressHandler: @escaping @Sendable (Int64, Int64) -> Void
    ) async throws -> URL {
        var req = URLRequest(url: url)
        headers.forEach { req.setValue($1, forHTTPHeaderField: $0) }
        let (bytes, response) = try await URLSession.shared.bytes(for: req)
        if let http = response as? HTTPURLResponse {
            let contentType = (http.value(forHTTPHeaderField: "Content-Type") ?? "").lowercased()
            let disposition = (http.value(forHTTPHeaderField: "Content-Disposition") ?? "").lowercased()
            if contentType.contains("text/html") && !disposition.contains("attachment") {
                throw ProDownloadFlowError.requiresWebSniffer(http.url ?? url)
            }
            if !(200...299).contains(http.statusCode) {
                throw NSError(domain: "ProDownloadEngine", code: http.statusCode, userInfo: [NSLocalizedDescriptionKey: "下载失败 (HTTP \(http.statusCode))"])
            }
        }
        let total = max(0, response.expectedContentLength)

        FileManager.default.createFile(atPath: destinationURL.path, contents: nil)
        let handle = try FileHandle(forWritingTo: destinationURL)
        defer { try? handle.close() }

        var buffer = Data()
        buffer.reserveCapacity(64 * 1024)
        var downloaded: Int64 = 0

        for try await byte in bytes {
            try Task.checkCancellation()
            buffer.append(byte)
            if buffer.count >= 64 * 1024 {
                try handle.write(contentsOf: buffer)
                downloaded += Int64(buffer.count)
                buffer.removeAll(keepingCapacity: true)
                progressHandler(downloaded, total)
            }
        }
        if !buffer.isEmpty {
            try handle.write(contentsOf: buffer)
            downloaded += Int64(buffer.count)
            progressHandler(downloaded, total)
        }
        return destinationURL
    }
}

private actor SegmentCoordinator {
    private var meta: ProDownloadMeta
    private let metaURL: URL
    private let totalBytes: Int64
    private let progressHandler: @Sendable (Int64, Int64) -> Void
    private var lastPersist = Date.distantPast

    init(meta: ProDownloadMeta, metaURL: URL, totalBytes: Int64, progressHandler: @escaping @Sendable (Int64, Int64) -> Void) {
        self.meta = meta
        self.metaURL = metaURL
        self.totalBytes = totalBytes
        self.progressHandler = progressHandler
    }

    func update(segmentIndex: Int, downloaded: Int64) {
        meta.segments[segmentIndex].downloaded = downloaded
        let totalDone = meta.segments.reduce(Int64(0)) { $0 + $1.downloaded }
        progressHandler(totalDone, totalBytes)

        let now = Date()
        if now.timeIntervalSince(lastPersist) > 1.0 {
            lastPersist = now
            if let data = try? JSONEncoder().encode(meta) {
                try? data.write(to: metaURL, options: .atomic)
            }
        }
    }
}

// MARK: - IPA Archive Extractor
enum ProArchiveExtractor {
    static func extractIPAIfNeeded(from downloadedURL: URL, workDir: URL) throws -> URL {
        // Verify ZIP/IPA magic header ("PK")
        let handle = try FileHandle(forReadingFrom: downloadedURL)
        let header = try handle.read(upToCount: 4) ?? Data()
        try handle.close()

        guard header.count >= 2, header[0] == 0x50, header[1] == 0x4B else {
            throw NSError(domain: "ProDownloadEngine", code: 1001, userInfo: [NSLocalizedDescriptionKey: "下载的文件不是有效的 IPA 或 ZIP 压缩包"])
        }

        // Check if this archive directly contains Payload/*.app (i.e. already an IPA)
        let listOut = try runProcess("/usr/bin/unzip", args: ["-Z1", downloadedURL.path])
        if listOut.contains("Payload/") && listOut.contains(".app/Info.plist") {
            let finalIPA = workDir.appendingPathComponent(downloadedURL.deletingPathExtension().lastPathComponent + ".ipa")
            if finalIPA != downloadedURL {
                try? FileManager.default.removeItem(at: finalIPA)
                try FileManager.default.moveItem(at: downloadedURL, to: finalIPA)
            }
            return finalIPA
        }

        // Otherwise, unpack outer zip and look for an embedded .ipa
        let extractDir = workDir.appendingPathComponent("extract_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: extractDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: extractDir) }

        _ = try runProcess("/usr/bin/ditto", args: ["-xk", downloadedURL.path, extractDir.path])

        let enumerator = FileManager.default.enumerator(at: extractDir, includingPropertiesForKeys: nil)
        while let file = enumerator?.nextObject() as? URL {
            if file.pathExtension.lowercased() == "ipa" {
                let target = workDir.appendingPathComponent(file.lastPathComponent)
                try? FileManager.default.removeItem(at: target)
                try FileManager.default.moveItem(at: file, to: target)
                try? FileManager.default.removeItem(at: downloadedURL)
                return target
            }
        }

        throw NSError(domain: "ProDownloadEngine", code: 1002, userInfo: [NSLocalizedDescriptionKey: "压缩包内未找到有效的 .ipa 文件"])
    }

    @discardableResult
    private static func runProcess(_ launchPath: String, args: [String]) throws -> String {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: launchPath)
        proc.arguments = args
        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = pipe
        try proc.run()
        proc.waitUntilExit()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        let output = String(data: data, encoding: .utf8) ?? ""
        if proc.terminationStatus != 0 {
            throw NSError(domain: "ProArchiveExtractor", code: Int(proc.terminationStatus), userInfo: [NSLocalizedDescriptionKey: output])
        }
        return output
    }
}

// MARK: - Download Queue Manager
@MainActor
final class ProDownloadEngine: ObservableObject {
    static let shared = ProDownloadEngine()

    @Published var tasks: [ProDownloadTaskItem] = []
    @Published var activeSnifferTask: ProDownloadTaskItem?

    private var runningHandles: [String: Task<Void, Never>] = [:]

    func enqueue(_ item: ProStoreAppItem, autoInstall: Bool = true, isUpgrade: Bool = false, syncClones: Bool = false) {
        let taskItem = ProDownloadTaskItem(appItem: item, autoInstall: autoInstall)
        taskItem.isUpgrade = isUpgrade
        taskItem.syncClonesOnUpgrade = syncClones
        tasks.insert(taskItem, at: 0)

        switch item.downloadSpec {
        case .direct(let url, let headers):
            taskItem.resolvedURL = url
            taskItem.resolvedHeaders = headers
            startDownload(taskItem)
        case .webPage:
            taskItem.status = .sniffing
            activeSnifferTask = taskItem
        }
    }

    func completeSniffing(for taskItem: ProDownloadTaskItem, url: URL, headers: [String: String]) {
        taskItem.resolvedURL = url
        taskItem.resolvedHeaders = headers
        if activeSnifferTask?.id == taskItem.id {
            activeSnifferTask = nil
        }
        startDownload(taskItem)
    }

    func cancelSniffing(for taskItem: ProDownloadTaskItem) {
        if activeSnifferTask?.id == taskItem.id {
            activeSnifferTask = nil
        }
        taskItem.status = .failed
        taskItem.errorMessage = "已取消网页嗅探"
    }

    func startDownload(_ taskItem: ProDownloadTaskItem) {
        guard let url = taskItem.resolvedURL else {
            taskItem.status = .sniffing
            activeSnifferTask = taskItem
            return
        }

        taskItem.status = .downloading
        taskItem.errorMessage = nil

        let safeName = "\(taskItem.appItem.bundleID)_\(taskItem.appItem.version)"
            .replacingOccurrences(of: "/", with: "_")
        let partURL = ProPaths.downloadsDir.appendingPathComponent("\(safeName).part")
        let metaURL = ProPaths.downloadsDir.appendingPathComponent("\(safeName).meta.json")

        let handle = Task {
            var lastBytes: Int64 = 0
            var lastTime = Date()

            do {
                let downloaded = try await ProRangeDownloader.download(
                    url: url,
                    headers: taskItem.resolvedHeaders,
                    destinationPartURL: partURL,
                    metaURL: metaURL
                ) { done, total in
                    Task { @MainActor in
                        let now = Date()
                        let dt = now.timeIntervalSince(lastTime)
                        if dt >= 0.4 {
                            taskItem.speedBytesPerSec = Double(max(0, done - lastBytes)) / dt
                            lastBytes = done
                            lastTime = now
                        }
                        taskItem.completedBytes = done
                        taskItem.totalBytes = total
                    }
                }

                taskItem.status = .extracting
                let ipaURL = try await Task.detached(priority: .userInitiated) {
                    try ProArchiveExtractor.extractIPAIfNeeded(from: downloaded, workDir: ProPaths.downloadsDir)
                }.value

                taskItem.localIPAPath = ipaURL
                taskItem.status = .completed

                if taskItem.autoInstall {
                    if taskItem.isUpgrade {
                        await ProUpdateCenter.shared.performSafeUpgrade(
                            bundleID: taskItem.appItem.bundleID,
                            ipaURL: ipaURL,
                            syncClones: taskItem.syncClonesOnUpgrade
                        )
                    } else {
                        Installer.install(ipaUrl: ipaURL, export: false) { installedURL in
                            Task { @MainActor in
                                if let installedURL {
                                    let installed = PlayApp(appUrl: installedURL)
                                    ProPresetEngine.shared.applyPresetIfNeeded(for: installed, isUpgrade: false)
                                    AppsVM.shared.fetchApps()
                                }
                            }
                        }
                    }
                }
            } catch ProDownloadFlowError.requiresWebSniffer(let webURL) {
                taskItem.resolvedURL = webURL
                taskItem.status = .sniffing
                self.activeSnifferTask = taskItem
            } catch is CancellationError {
                taskItem.status = .paused
            } catch {
                taskItem.status = .failed
                taskItem.errorMessage = error.localizedDescription
            }
            self.runningHandles.removeValue(forKey: taskItem.id)
        }

        runningHandles[taskItem.id] = handle
    }

    func pause(_ taskItem: ProDownloadTaskItem) {
        runningHandles[taskItem.id]?.cancel()
        runningHandles.removeValue(forKey: taskItem.id)
        taskItem.status = .paused
    }

    func resume(_ taskItem: ProDownloadTaskItem) {
        startDownload(taskItem)
    }

    func remove(_ taskItem: ProDownloadTaskItem) {
        runningHandles[taskItem.id]?.cancel()
        runningHandles.removeValue(forKey: taskItem.id)
        tasks.removeAll { $0.id == taskItem.id }
    }
}
