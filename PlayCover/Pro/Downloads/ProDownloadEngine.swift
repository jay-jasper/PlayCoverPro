//
//  ProDownloadEngine.swift
//  PlayCover
//

import AppKit
import Foundation

@MainActor
public final class ProDownloadTaskItem: ObservableObject, Identifiable {
    public let id: String
    public let appItem: ProStoreAppItem
    @Published public var status: ProDownloadStatus = .queued {
        didSet {
            guard status != oldValue else { return }
            finishedAt = status == .completed ? Date() : nil
            onStatusChange?()
        }
    }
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
    var finishedAt: Date?
    var onStatusChange: (() -> Void)?

    public var progress: Double {
        guard totalBytes > 0 else { return 0 }
        return min(1.0, Double(completedBytes) / Double(totalBytes))
    }

    public init(id: String = UUID().uuidString, appItem: ProStoreAppItem, autoInstall: Bool = true) {
        self.id = id
        self.appItem = appItem
        self.autoInstall = autoInstall
    }

    convenience init(record: ProDownloadRecord) {
        self.init(id: record.id, appItem: record.appItem, autoInstall: record.autoInstall)
        status = record.status
        totalBytes = record.totalBytes
        completedBytes = record.completedBytes
        errorMessage = record.errorMessage
        localIPAPath = record.localIPAPath
        resolvedURL = record.resolvedURL
        resolvedHeaders = record.resolvedHeaders
        resumeData = record.resumeData
        isUpgrade = record.isUpgrade
        syncClonesOnUpgrade = record.syncClonesOnUpgrade
        finishedAt = record.finishedAt
    }

    var record: ProDownloadRecord {
        ProDownloadRecord(
            id: id, appItem: appItem, status: status, totalBytes: totalBytes, completedBytes: completedBytes,
            errorMessage: errorMessage, localIPAPath: localIPAPath, resolvedURL: resolvedURL,
            resolvedHeaders: resolvedHeaders, resumeData: resumeData, autoInstall: autoInstall,
            isUpgrade: isUpgrade, syncClonesOnUpgrade: syncClonesOnUpgrade, finishedAt: finishedAt
        )
    }
}

// MARK: - Native High-Speed URLSessionDownloadTask Delegate Bridge
private final class ProSessionDelegate: NSObject, URLSessionDownloadDelegate {
    var onProgress: ((Int, Int64, Int64, URLResponse?) -> Void)?
    var onFinished: ((Int, URL, URLResponse?) -> Void)?
    var onError: ((Int, Error) -> Void)?

    private static let progressInterval: TimeInterval = 0.2
    /// Only touched on the session's serial delegate queue.
    private var lastProgressAt: [Int: Date] = [:]

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        // Called for every received chunk; the UI does not need more than a few updates per second
        let now = Date()
        if let last = lastProgressAt[downloadTask.taskIdentifier],
           now.timeIntervalSince(last) < Self.progressInterval {
            return
        }
        lastProgressAt[downloadTask.taskIdentifier] = now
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
        lastProgressAt[task.taskIdentifier] = nil
        if let error {
            onError?(task.taskIdentifier, error)
        }
    }
}

/// Collects resume data delivered on the session's queue while the main thread waits at quit.
private final class ProResumeDataBox: @unchecked Sendable {
    private let lock = NSLock()
    private var dataByID: [String: Data] = [:]

    func store(_ data: Data?, for id: String) {
        lock.lock()
        defer { lock.unlock() }
        dataByID[id] = data
    }

    func data(for id: String) -> Data? {
        lock.lock()
        defer { lock.unlock() }
        return dataByID[id]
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
    /// Cancelled by `pause`, resume data not delivered yet. Must not restart before it arrives.
    private var pausingIDs: Set<String> = []
    /// Waiting for a fresh source link; `queued`, but not startable.
    private var refreshingIDs: Set<String> = []
    private var saveScheduled = false

    private init() {
        restoreQueue()
        NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.suspendForTermination() }
        }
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

    // MARK: - Persistence
    private func restoreQueue() {
        let (kept, expired) = ProDownloadStore.restore(ProDownloadStore.load(from: ProPaths.downloadQueueURL))
        tasks = kept.map(ProDownloadTaskItem.init(record:))
        tasks.forEach(observe)
        for record in expired {
            deletePackageIfUnused(record.localIPAPath, autoInstall: record.autoInstall)
        }
        if !expired.isEmpty { scheduleSave() }
    }

    private func observe(_ taskItem: ProDownloadTaskItem) {
        taskItem.onStatusChange = { [weak self] in
            // Views that count or filter tasks observe the engine, not the single tasks
            self?.objectWillChange.send()
            self?.scheduleSave()
        }
    }

    /// Saves once after the current changes, not once per change.
    private func scheduleSave() {
        guard !saveScheduled else { return }
        saveScheduled = true
        Task {
            try? await Task.sleep(nanoseconds: 300_000_000)
            saveScheduled = false
            saveQueue()
        }
    }

    private func saveQueue() {
        do {
            try ProDownloadStore.save(tasks.map(\.record), to: ProPaths.downloadQueueURL)
        } catch {
            NSLog("[ProDownloadEngine] Saving the queue failed: \(error)")
        }
    }

    /// Stops running transfers at quit and keeps their resume data for the next launch.
    private func suspendForTermination() {
        let box = ProResumeDataBox()
        let group = DispatchGroup()
        for (itemID, dlTask) in urlTasksByID {
            group.enter()
            dlTask.cancel { data in
                box.store(data, for: itemID)
                group.leave()
            }
        }
        _ = group.wait(timeout: .now() + 2)
        for taskItem in tasks where urlTasksByID[taskItem.id] != nil {
            taskItem.resumeData = box.data(for: taskItem.id)
        }
        saveQueue()
    }

    /// Packages of download-only tasks belong to the user and are never deleted.
    private func deletePackageIfUnused(_ package: URL?, autoInstall: Bool) {
        guard autoInstall else { return }
        ProDownloadStore.deletePackage(package, in: ProPaths.downloadsDir, stillUsed: tasks.map(\.localIPAPath))
    }

    func activeTask(for bundleID: String) -> ProDownloadTaskItem? {
        activeTask(bundleID: bundleID, version: nil)
    }

    func activeTask(bundleID: String, version: String? = nil) -> ProDownloadTaskItem? {
        tasks.first {
            $0.appItem.bundleID == bundleID &&
            (version == nil || $0.appItem.version == version) &&
            ($0.status == .queued || $0.status == .downloading || $0.status == .sniffing || $0.status == .extracting || $0.status == .installing || $0.status == .paused)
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
            bundleID: "direct.\(ProStableID.hash(trimmed))",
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
            guard existing.status == .paused else { return }
            if existing.appItem.version == item.version, existing.appItem.sourceID == item.sourceID {
                existing.isUpgrade = existing.isUpgrade || isUpgrade
                existing.syncClonesOnUpgrade = existing.syncClonesOnUpgrade || syncClones
                resume(existing)
                return
            }
            // Paused earlier, possibly before a restart: the version asked for now replaces it
            remove(existing)
        }

        let taskItem = ProDownloadTaskItem(appItem: item, autoInstall: autoInstall)
        taskItem.isUpgrade = isUpgrade
        taskItem.syncClonesOnUpgrade = syncClones
        observe(taskItem)
        tasks.insert(taskItem, at: 0)
        scheduleSave()

        switch item.downloadSpec {
        case .direct(let url, let headers):
            taskItem.resolvedURL = url
            taskItem.resolvedHeaders = headers
            startDownload(taskItem)
        case .webPage:
            requestSniffing(taskItem)
        }
    }

    // MARK: - Web sniffing (one sheet at a time)
    private func requestSniffing(_ taskItem: ProDownloadTaskItem) {
        taskItem.status = .sniffing
        taskItem.speedBytesPerSec = 0
        presentNextSniffer()
    }

    private func presentNextSniffer() {
        guard activeSnifferTask == nil else { return }
        activeSnifferTask = tasks.last { $0.status == .sniffing }
    }

    private func finishSniffing(_ taskItem: ProDownloadTaskItem) {
        guard activeSnifferTask?.id == taskItem.id else { return }
        activeSnifferTask = nil
        Task {
            // Let the current sheet finish dismissing before presenting the next one
            try? await Task.sleep(nanoseconds: 500_000_000)
            presentNextSniffer()
        }
    }

    func completeSniffing(for taskItem: ProDownloadTaskItem, url: URL, headers: [String: String]) {
        taskItem.resolvedURL = url
        taskItem.resolvedHeaders = headers
        taskItem.resumeData = nil
        startDownload(taskItem)
        finishSniffing(taskItem)
    }

    func cancelSniffing(for taskItem: ProDownloadTaskItem) {
        taskItem.status = .failed
        taskItem.errorMessage = "已取消网页嗅探"
        finishSniffing(taskItem)
    }

    // MARK: - Queue
    func startDownload(_ taskItem: ProDownloadTaskItem) {
        guard taskItem.resolvedURL != nil else {
            requestSniffing(taskItem)
            return
        }
        taskItem.status = .queued
        taskItem.errorMessage = nil
        pumpQueue()
    }

    /// Starts queued tasks, oldest first, up to `maxConcurrentDownloads`.
    private func pumpQueue() {
        for taskItem in tasks.reversed() where taskItem.status == .queued {
            guard urlTasksByID.count < Self.maxConcurrentDownloads else { return }
            guard !pausingIDs.contains(taskItem.id), !refreshingIDs.contains(taskItem.id) else { continue }
            beginTransfer(taskItem)
        }
    }

    private func beginTransfer(_ taskItem: ProDownloadTaskItem) {
        guard let url = taskItem.resolvedURL else { return }
        let dlTask: URLSessionDownloadTask
        if let resumeData = taskItem.resumeData {
            dlTask = urlSession.downloadTask(withResumeData: resumeData)
            taskItem.resumeData = nil
        } else {
            taskItem.completedBytes = 0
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

        taskItem.status = .downloading
        lastSampleByID[taskItem.id] = (taskItem.completedBytes, Date())
        urlTasksByID[taskItem.id] = dlTask
        itemIDByTaskIdentifier[dlTask.taskIdentifier] = taskItem.id
        dlTask.resume()
    }

    /// Forgets the transfer behind a task and frees its slot.
    @discardableResult
    private func detachTransfer(_ itemID: String) -> URLSessionDownloadTask? {
        lastSampleByID.removeValue(forKey: itemID)
        guard let dlTask = urlTasksByID.removeValue(forKey: itemID) else { return nil }
        itemIDByTaskIdentifier.removeValue(forKey: dlTask.taskIdentifier)
        return dlTask
    }

    func pause(_ taskItem: ProDownloadTaskItem) {
        taskItem.status = .paused
        taskItem.speedBytesPerSec = 0
        guard let dlTask = detachTransfer(taskItem.id) else { return }
        pausingIDs.insert(taskItem.id)
        dlTask.cancel { [weak self, weak taskItem] data in
            Task { @MainActor in
                guard let self, let taskItem else { return }
                self.pausingIDs.remove(taskItem.id)
                taskItem.resumeData = data
                self.scheduleSave()
                self.pumpQueue()
            }
        }
        pumpQueue()
    }

    func resume(_ taskItem: ProDownloadTaskItem) {
        // The package is already here: only the installation has to be repeated
        if taskItem.autoInstall, let ipaURL = taskItem.localIPAPath,
           FileManager.default.fileExists(atPath: ipaURL.path) {
            Task { await install(taskItem, ipaURL: ipaURL) }
            return
        }
        startDownload(taskItem)
    }

    func reinstall(_ taskItem: ProDownloadTaskItem) {
        guard let ipaURL = taskItem.localIPAPath else { return }
        Task { await install(taskItem, ipaURL: ipaURL) }
    }

    func remove(_ taskItem: ProDownloadTaskItem) {
        detachTransfer(taskItem.id)?.cancel()
        pausingIDs.remove(taskItem.id)
        refreshingIDs.remove(taskItem.id)
        tasks.removeAll { $0.id == taskItem.id }
        // While installing the package is still being read; `install` deletes it afterwards
        if taskItem.status != .installing {
            deletePackageIfUnused(taskItem.localIPAPath, autoInstall: taskItem.autoInstall)
        }
        scheduleSave()
        finishSniffing(taskItem)
        pumpQueue()
    }

    func pauseAll() {
        // Queued tasks first, otherwise every freed slot would start one of them
        for task in tasks where task.status == .queued { pause(task) }
        for task in tasks where task.status == .downloading { pause(task) }
    }

    func resumeAll() {
        for task in tasks.reversed() where task.status == .paused || task.status == .failed {
            resume(task)
        }
    }

    func retryFailed() {
        for task in tasks.reversed() where task.status == .failed {
            resume(task)
        }
    }

    func clearCompleted() {
        let completed = tasks.filter { $0.status == .completed }
        tasks.removeAll { $0.status == .completed }
        for taskItem in completed {
            deletePackageIfUnused(taskItem.localIPAPath, autoInstall: taskItem.autoInstall)
        }
        scheduleSave()
    }

    // MARK: - Delegate Event Handlers
    private static func isWebPage(_ http: HTTPURLResponse) -> Bool {
        let type = (http.value(forHTTPHeaderField: "Content-Type") ?? "").lowercased()
        let disposition = (http.value(forHTTPHeaderField: "Content-Disposition") ?? "").lowercased()
        return type.contains("text/html") && !disposition.contains("attachment")
    }

    private func handleProgress(taskIdentifier: Int, written: Int64, expected: Int64, response: URLResponse?) {
        guard let itemID = itemIDByTaskIdentifier[taskIdentifier],
              let taskItem = tasks.first(where: { $0.id == itemID }) else { return }

        // A page instead of an IPA: hand over to the sniffer. Error pages are judged in handleFinished,
        // where an expired link can still be renewed.
        if let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode), Self.isWebPage(http) {
            detachTransfer(itemID)?.cancel()
            taskItem.resolvedURL = http.url ?? taskItem.resolvedURL
            requestSniffing(taskItem)
            pumpQueue()
            return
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
        guard let itemID = itemIDByTaskIdentifier[taskIdentifier],
              let taskItem = tasks.first(where: { $0.id == itemID }) else {
            try? FileManager.default.removeItem(at: tempFileURL)
            return
        }
        detachTransfer(itemID)
        defer { pumpQueue() }
        taskItem.speedBytesPerSec = 0

        if let http = response as? HTTPURLResponse {
            let isWebPage = Self.isWebPage(http)
            if !(200...299).contains(http.statusCode) {
                try? FileManager.default.removeItem(at: tempFileURL)
                // Renew the source link once on 401/403/410 (e.g. an expired tokenized URL)
                if [401, 403, 410].contains(http.statusCode), !taskItem.didRetryTokenRefresh,
                   taskItem.appItem.sourceID != "pro.direct" {
                    renewLink(for: taskItem, response: http, isWebPage: isWebPage)
                } else {
                    failOrSniff(taskItem, response: http, isWebPage: isWebPage)
                }
                return
            }
            if isWebPage {
                try? FileManager.default.removeItem(at: tempFileURL)
                taskItem.resolvedURL = http.url ?? taskItem.resolvedURL
                requestSniffing(taskItem)
                return
            }
        }

        let size = (try? tempFileURL.resourceValues(forKeys: [.fileSizeKey]))?.fileSize
        if let size {
            taskItem.completedBytes = Int64(size)
            taskItem.totalBytes = Int64(size)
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
                // Removed from the list while unpacking: the user no longer wants it installed
                guard tasks.contains(where: { $0.id == taskItem.id }) else {
                    deletePackageIfUnused(ipaURL, autoInstall: taskItem.autoInstall)
                    return
                }
                if taskItem.autoInstall {
                    await install(taskItem, ipaURL: ipaURL)
                } else {
                    taskItem.status = .completed
                }
            } catch {
                taskItem.status = .failed
                taskItem.errorMessage = error.localizedDescription
            }
        }
    }

    private func install(_ taskItem: ProDownloadTaskItem, ipaURL: URL) async {
        guard taskItem.status != .installing else { return }
        taskItem.status = .installing
        taskItem.errorMessage = nil

        // Before an upgrade touches the installed version. The package is useless, so a retry downloads again.
        let isEncrypted = await Task.detached(priority: .userInitiated) {
            ProIPAInspector.isEncrypted(ipa: ipaURL)
        }.value
        if isEncrypted {
            taskItem.localIPAPath = nil
            taskItem.resumeData = nil
            deletePackageIfUnused(ipaURL, autoInstall: taskItem.autoInstall)
            taskItem.status = .failed
            taskItem.errorMessage = ProIPAInspector.encryptedMessage
            return
        }

        // Installing over an existing app replaces it, so it gets the same backup and rollback as an upgrade
        let replacesInstalledApp = AppsVM.shared.apps.contains {
            $0.info.bundleIdentifier == taskItem.appItem.bundleID
        }
        let failure: String?
        if taskItem.isUpgrade || replacesInstalledApp {
            failure = await ProUpdateCenter.shared.performSafeUpgrade(
                bundleID: taskItem.appItem.bundleID,
                ipaURL: ipaURL,
                syncClones: taskItem.syncClonesOnUpgrade
            )
        } else if await Installer.installAsync(ipaUrl: ipaURL) != nil {
            // Installer already applied the preset
            AppsVM.shared.fetchApps()
            failure = nil
        } else {
            failure = "安装失败"
        }

        if let failure {
            taskItem.status = .failed
            taskItem.errorMessage = "\(failure)（安装包已保留，重试不会重新下载）"
        } else {
            taskItem.status = .completed
        }
        if !tasks.contains(where: { $0.id == taskItem.id }) {
            deletePackageIfUnused(ipaURL, autoInstall: taskItem.autoInstall)
        }
    }

    private func failOrSniff(_ taskItem: ProDownloadTaskItem, response: HTTPURLResponse, isWebPage: Bool) {
        if isWebPage {
            taskItem.resolvedURL = response.url ?? taskItem.resolvedURL
            requestSniffing(taskItem)
        } else {
            taskItem.status = .failed
            taskItem.errorMessage = "下载失败 (HTTP \(response.statusCode))，该源链接可能已过期，请刷新源重试"
        }
    }

    private func renewLink(for taskItem: ProDownloadTaskItem, response: HTTPURLResponse, isWebPage: Bool) {
        taskItem.didRetryTokenRefresh = true
        taskItem.status = .queued
        refreshingIDs.insert(taskItem.id)
        let expiredURL = taskItem.appItem.downloadSpec.primaryURL
        Task {
            await ProSourceEngine.shared.refreshAllSources()
            refreshingIDs.remove(taskItem.id)
            // Paused or removed in the meantime
            guard taskItem.status == .queued, tasks.contains(where: { $0.id == taskItem.id }) else { return }

            let app = ProSourceEngine.shared.aggregatedApps.first { $0.bundleID == taskItem.appItem.bundleID }
            let fresh = app?.variants.first {
                $0.sourceID == taskItem.appItem.sourceID && $0.version == taskItem.appItem.version
            } ?? app?.recommendedVariant
            guard let fresh, fresh.downloadSpec.primaryURL != expiredURL else {
                failOrSniff(taskItem, response: response, isWebPage: isWebPage)
                return
            }
            switch fresh.downloadSpec {
            case .direct(let url, let headers):
                taskItem.resolvedURL = url
                taskItem.resolvedHeaders = headers
                startDownload(taskItem)
            case .webPage(let url, _):
                taskItem.resolvedURL = url
                requestSniffing(taskItem)
            }
        }
    }

    private func handleError(taskIdentifier: Int, error: Error) {
        // Tasks cancelled by pause/remove were detached before and do not reach this point
        guard let itemID = itemIDByTaskIdentifier[taskIdentifier],
              let taskItem = tasks.first(where: { $0.id == itemID }) else { return }
        detachTransfer(itemID)
        taskItem.resumeData = (error as NSError).userInfo[NSURLSessionDownloadTaskResumeData] as? Data
        taskItem.status = .failed
        taskItem.speedBytesPerSec = 0
        taskItem.errorMessage = error.localizedDescription
        pumpQueue()
    }
}
