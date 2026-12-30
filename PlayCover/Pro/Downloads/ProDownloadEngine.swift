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
    public var resumeData: Data?
    public var autoInstall: Bool = true
    public var isUpgrade: Bool = false
    public var syncClonesOnUpgrade: Bool = false
    public var didRetryTokenRefresh: Bool = false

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

// MARK: - IPA Archive Extractor
enum ProArchiveExtractor {
    static func extractIPAIfNeeded(from downloadedURL: URL, workDir: URL) throws -> URL {
        let handle = try FileHandle(forReadingFrom: downloadedURL)
        let header = try handle.read(upToCount: 4) ?? Data()
        try handle.close()

        guard header.count >= 2, header[0] == 0x50, header[1] == 0x4B else {
            throw NSError(
                domain: "ProDownloadEngine",
                code: 1001,
                userInfo: [NSLocalizedDescriptionKey: "下载的文件不是有效的 IPA 或 ZIP 压缩包（可能是网页或失效链接）"]
            )
        }

        // Fast pattern match for Payload/*.app/Info.plist (avoids listing 10,000+ game assets)
        let listOut = (try? runProcess("/usr/bin/unzip", args: ["-Z1", downloadedURL.path, "Payload/*.app/Info.plist"])) ?? ""
        if listOut.contains("Payload/") && listOut.contains(".app/Info.plist") {
            let finalIPA = workDir.appendingPathComponent(downloadedURL.deletingPathExtension().lastPathComponent + ".ipa")
            if finalIPA != downloadedURL {
                try? FileManager.default.removeItem(at: finalIPA)
                try FileManager.default.moveItem(at: downloadedURL, to: finalIPA)
            }
            return finalIPA
        }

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
        // Always drain pipe BEFORE waitUntilExit to prevent 64 KB pipe buffer deadlock
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        proc.waitUntilExit()
        let output = String(data: data, encoding: .utf8) ?? ""
        if proc.terminationStatus != 0 {
            throw NSError(domain: "ProArchiveExtractor", code: Int(proc.terminationStatus), userInfo: [NSLocalizedDescriptionKey: output])
        }
        return output
    }
}

// MARK: - Native High-Speed URLSessionDownloadTask Delegate Bridge
private final class ProSessionDelegate: NSObject, URLSessionDownloadDelegate {
    var onProgress: ((Int, Int64, Int64, URLResponse?) -> Void)?
    var onFinished: ((Int, URL, URLResponse?) -> Void)?
    var onError: ((Int, Error) -> Void)?

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        onProgress?(downloadTask.taskIdentifier, totalBytesWritten, totalBytesExpectedToWrite, downloadTask.response)
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didFinishDownloadingTo location: URL
    ) {
        // Move immediately out of CFNetwork temp folder before delegate returns
        let safeTemp = FileManager.default.temporaryDirectory
            .appendingPathComponent("pcpro_dl_\(UUID().uuidString).tmp")
        do {
            try? FileManager.default.removeItem(at: safeTemp)
            try FileManager.default.moveItem(at: location, to: safeTemp)
            onFinished?(downloadTask.taskIdentifier, safeTemp, downloadTask.response)
        } catch {
            onError?(downloadTask.taskIdentifier, error)
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let error {
            onError?(task.taskIdentifier, error)
        }
    }
}

// MARK: - Download Queue Manager
@MainActor
final class ProDownloadEngine: ObservableObject {
    static let shared = ProDownloadEngine()
    static let maxConcurrentDownloads = 4

    @Published var tasks: [ProDownloadTaskItem] = []
    @Published var activeSnifferTask: ProDownloadTaskItem?

    private let sessionDelegate = ProSessionDelegate()
    private lazy var urlSession: URLSession = {
        let cfg = URLSessionConfiguration.default
        cfg.waitsForConnectivity = true
        cfg.timeoutIntervalForRequest = 30
        cfg.timeoutIntervalForResource = 3600
        cfg.httpMaximumConnectionsPerHost = 6
        return URLSession(configuration: cfg, delegate: sessionDelegate, delegateQueue: nil)
    }()

    private var urlTasksByID: [String: URLSessionDownloadTask] = [:]
    private var itemIDByTaskIdentifier: [Int: String] = [:]
    private var lastSampleByID: [String: (bytes: Int64, time: Date)] = [:]

    private init() {
        Task.detached(priority: .utility) {
            ProPaths.cleanupStaleDownloadTempFiles()
        }
        sessionDelegate.onProgress = { [weak self] taskIdent, written, expected, response in
            Task { @MainActor [weak self] in
                self?.handleProgress(taskIdentifier: taskIdent, written: written, expected: expected, response: response)
            }
        }
        sessionDelegate.onFinished = { [weak self] taskIdent, tempFileURL, response in
            Task { @MainActor [weak self] in
                self?.handleFinished(taskIdentifier: taskIdent, tempFileURL: tempFileURL, response: response)
            }
        }
        sessionDelegate.onError = { [weak self] taskIdent, error in
            Task { @MainActor [weak self] in
                self?.handleError(taskIdentifier: taskIdent, error: error)
            }
        }
    }

    func activeTask(for bundleID: String) -> ProDownloadTaskItem? {
        activeTask(bundleID: bundleID, version: nil)
    }

    func activeTask(bundleID: String, version: String? = nil) -> ProDownloadTaskItem? {
        tasks.first {
            $0.appItem.bundleID == bundleID &&
            (version == nil || $0.appItem.version == version) &&
            ($0.status == .queued || $0.status == .downloading || $0.status == .sniffing || $0.status == .extracting || $0.status == .paused)
        }
    }

    @discardableResult
    func enqueueDirectURL(_ rawURLString: String) -> String? {
        let trimmed = rawURLString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else {
            return "请输入有效的 http/https 下载链接"
        }
        let name = url.deletingPathExtension().lastPathComponent
        let item = ProStoreAppItem(
            bundleID: "direct.\(abs(trimmed.hashValue))",
            name: name.isEmpty ? (url.host ?? "直链 IPA") : name,
            version: "direct",
            downloadSpec: .direct(url: url, headers: [:]),
            sourceID: "pro.direct",
            sourceName: "直链下载"
        )
        enqueue(item, autoInstall: true)
        return nil
    }

    func enqueue(_ item: ProStoreAppItem, autoInstall: Bool = true, isUpgrade: Bool = false, syncClones: Bool = false) {
        if let existing = activeTask(for: item.bundleID) {
            if existing.status == .paused {
                resume(existing)
            }
            return
        }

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
        lastSampleByID[taskItem.id] = (taskItem.completedBytes, Date())

        let dlTask: URLSessionDownloadTask
        if let resumeData = taskItem.resumeData {
            dlTask = urlSession.downloadTask(withResumeData: resumeData)
            taskItem.resumeData = nil
        } else {
            var req = URLRequest(url: url)
            req.cachePolicy = .reloadIgnoringLocalCacheData
            if taskItem.resolvedHeaders["User-Agent"] == nil {
                req.setValue("PlayCover/3.1.0 CFNetwork/1498 Darwin/24.0.0", forHTTPHeaderField: "User-Agent")
            }
            for (k, v) in taskItem.resolvedHeaders {
                req.setValue(v, forHTTPHeaderField: k)
            }
            dlTask = urlSession.downloadTask(with: req)
        }

        urlTasksByID[taskItem.id] = dlTask
        itemIDByTaskIdentifier[dlTask.taskIdentifier] = taskItem.id
        dlTask.resume()
    }

    func pause(_ taskItem: ProDownloadTaskItem) {
        guard let dlTask = urlTasksByID.removeValue(forKey: taskItem.id) else {
            taskItem.status = .paused
            return
        }
        itemIDByTaskIdentifier.removeValue(forKey: dlTask.taskIdentifier)
        dlTask.cancel { [weak taskItem] data in
            Task { @MainActor in
                taskItem?.resumeData = data
                taskItem?.status = .paused
                taskItem?.speedBytesPerSec = 0
            }
        }
    }

    func resume(_ taskItem: ProDownloadTaskItem) {
        startDownload(taskItem)
    }

    func remove(_ taskItem: ProDownloadTaskItem) {
        if let dlTask = urlTasksByID.removeValue(forKey: taskItem.id) {
            itemIDByTaskIdentifier.removeValue(forKey: dlTask.taskIdentifier)
            dlTask.cancel()
        }
        lastSampleByID.removeValue(forKey: taskItem.id)
        tasks.removeAll { $0.id == taskItem.id }
    }

    func pauseAll() {
        for task in tasks where task.status == .downloading || task.status == .queued {
            pause(task)
        }
    }

    func resumeAll() {
        for task in tasks where task.status == .paused || task.status == .failed {
            resume(task)
        }
    }

    func retryFailed() {
        for task in tasks where task.status == .failed {
            resume(task)
        }
    }

    func clearCompleted() {
        tasks.removeAll { $0.status == .completed }
    }

    // MARK: - Delegate Event Handlers
    private func handleProgress(taskIdentifier: Int, written: Int64, expected: Int64, response: URLResponse?) {
        guard let itemID = itemIDByTaskIdentifier[taskIdentifier],
              let taskItem = tasks.first(where: { $0.id == itemID }) else { return }

        // If server returned an HTML webpage instead of a binary IPA, switch to WebDownloadSniffer cleanly
        if let http = response as? HTTPURLResponse {
            let ct = (http.value(forHTTPHeaderField: "Content-Type") ?? "").lowercased()
            let disp = (http.value(forHTTPHeaderField: "Content-Disposition") ?? "").lowercased()
            if ct.contains("text/html") && !disp.contains("attachment") {
                if let dlTask = urlTasksByID.removeValue(forKey: taskItem.id) {
                    itemIDByTaskIdentifier.removeValue(forKey: dlTask.taskIdentifier)
                    dlTask.cancel()
                }
                taskItem.resolvedURL = http.url ?? taskItem.resolvedURL
                taskItem.status = .sniffing
                activeSnifferTask = taskItem
                return
            }
        }

        let now = Date()
        if let prev = lastSampleByID[itemID] {
            let dt = now.timeIntervalSince(prev.time)
            if dt >= 0.35 {
                taskItem.speedBytesPerSec = Double(max(0, written - prev.bytes)) / dt
                lastSampleByID[itemID] = (written, now)
            }
        } else {
            lastSampleByID[itemID] = (written, now)
        }

        taskItem.completedBytes = written
        if expected > 0 {
            taskItem.totalBytes = expected
        }
    }

    private func handleFinished(taskIdentifier: Int, tempFileURL: URL, response: URLResponse?) {
        guard let itemID = itemIDByTaskIdentifier.removeValue(forKey: taskIdentifier),
              let taskItem = tasks.first(where: { $0.id == itemID }) else {
            try? FileManager.default.removeItem(at: tempFileURL)
            return
        }
        urlTasksByID.removeValue(forKey: itemID)
        lastSampleByID.removeValue(forKey: itemID)

        if let http = response as? HTTPURLResponse {
            let ct = (http.value(forHTTPHeaderField: "Content-Type") ?? "").lowercased()
            let disp = (http.value(forHTTPHeaderField: "Content-Disposition") ?? "").lowercased()
            if ct.contains("text/html") && !disp.contains("attachment") {
                try? FileManager.default.removeItem(at: tempFileURL)
                taskItem.resolvedURL = http.url ?? taskItem.resolvedURL
                taskItem.status = .sniffing
                activeSnifferTask = taskItem
                return
            }
            if !(200...299).contains(http.statusCode) {
                try? FileManager.default.removeItem(at: tempFileURL)
                // Auto-refresh source token once on 401/403/410 (e.g. expired decrypt.day tokenized URL)
                if [401, 403, 410].contains(http.statusCode), !taskItem.didRetryTokenRefresh {
                    taskItem.didRetryTokenRefresh = true
                    taskItem.status = .queued
                    Task { @MainActor in
                        await ProSourceEngine.shared.refreshAllSources()
                        if let fresh = ProSourceEngine.shared.aggregatedApps
                            .first(where: { $0.bundleID == taskItem.appItem.bundleID })?.recommendedVariant {
                            taskItem.resolvedURL = fresh.downloadSpec.primaryURL
                            self.startDownload(taskItem)
                        } else {
                            taskItem.status = .failed
                            taskItem.errorMessage = "下载失败 (HTTP \(http.statusCode))，自动续期未找到有效新链接"
                        }
                    }
                    return
                }
                taskItem.status = .failed
                taskItem.errorMessage = "下载失败 (HTTP \(http.statusCode))，该源链接可能已过期，请刷新源重试"
                return
            }
        }

        taskItem.status = .extracting
        let safeName = "\(taskItem.appItem.bundleID)_\(taskItem.appItem.version)"
            .replacingOccurrences(of: "/", with: "_")
        let destArchive = ProPaths.downloadsDir.appendingPathComponent("\(safeName).download")

        Task {
            do {
                try? FileManager.default.removeItem(at: destArchive)
                try FileManager.default.moveItem(at: tempFileURL, to: destArchive)

                let ipaURL = try await Task.detached(priority: .userInitiated) {
                    try ProArchiveExtractor.extractIPAIfNeeded(from: destArchive, workDir: ProPaths.downloadsDir)
                }.value

                taskItem.localIPAPath = ipaURL
                taskItem.status = .completed
                taskItem.speedBytesPerSec = 0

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
                                    ProMenuBarController.shared.rebuildMenu()
                                }
                            }
                        }
                    }
                }
            } catch {
                taskItem.status = .failed
                taskItem.errorMessage = error.localizedDescription
            }
        }
    }

    private func handleError(taskIdentifier: Int, error: Error) {
        guard let itemID = itemIDByTaskIdentifier.removeValue(forKey: taskIdentifier),
              let taskItem = tasks.first(where: { $0.id == itemID }) else { return }
        urlTasksByID.removeValue(forKey: itemID)
        lastSampleByID.removeValue(forKey: itemID)

        let nsErr = error as NSError
        if nsErr.domain == NSURLErrorDomain && nsErr.code == NSURLErrorCancelled {
            return
        }
        taskItem.status = .failed
        taskItem.speedBytesPerSec = 0
        taskItem.errorMessage = error.localizedDescription
    }
}
