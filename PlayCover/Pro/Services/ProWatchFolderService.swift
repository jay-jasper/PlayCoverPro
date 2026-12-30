//
//  ProWatchFolderService.swift
//  PlayCover
//

import AppKit
import Foundation

public struct ProDetectedIPA: Identifiable, Equatable, Sendable {
    public var id: String { url.path }
    public let url: URL
    public let fileName: String
    public let sizeBytes: Int64
    public let detectedAt: Date
}

@MainActor
final class ProWatchFolderService: ObservableObject {
    static let shared = ProWatchFolderService()

    @Published var isEnabled: Bool {
        didSet {
            UserDefaults.standard.set(isEnabled, forKey: "ProWatchFolder.isEnabled")
            if isEnabled { startWatching() } else { stopWatching() }
        }
    }

    @Published var autoInstall: Bool {
        didSet {
            UserDefaults.standard.set(autoInstall, forKey: "ProWatchFolder.autoInstall")
        }
    }

    @Published var watchedDirectoryPath: String {
        didSet {
            UserDefaults.standard.set(watchedDirectoryPath, forKey: "ProWatchFolder.path")
            if isEnabled { startWatching() }
        }
    }

    @Published var pendingIPAs: [ProDetectedIPA] = []

    private var fileDescriptor: CInt = -1
    private var source: DispatchSourceFileSystemObject?
    private var knownFiles: Set<String> = []
    private var verifyingFiles: Set<String> = []

    private init() {
        let defaultDownloads = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Downloads").path
        self.watchedDirectoryPath = UserDefaults.standard.string(forKey: "ProWatchFolder.path") ?? defaultDownloads
        self.isEnabled = UserDefaults.standard.object(forKey: "ProWatchFolder.isEnabled") as? Bool ?? true
        self.autoInstall = UserDefaults.standard.bool(forKey: "ProWatchFolder.autoInstall")
    }

    func startIfEnabled() {
        guard isEnabled else { return }
        startWatching()
    }

    func startWatching() {
        stopWatching()
        let dirURL = URL(fileURLWithPath: watchedDirectoryPath)
        guard FileManager.default.fileExists(atPath: dirURL.path) else { return }

        // Snapshot existing .ipa files so we only notify on newly downloaded ones
        knownFiles = Set(currentIPAURLs(in: dirURL).map(\.path))

        let fd = open(dirURL.path, O_EVTONLY)
        guard fd >= 0 else { return }
        self.fileDescriptor = fd

        let src = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd,
            eventMask: [.write, .rename, .extend],
            queue: DispatchQueue.global(qos: .utility)
        )
        src.setEventHandler { [weak self] in
            Task { @MainActor [weak self] in
                self?.scanForNewIPAs()
            }
        }
        src.setCancelHandler {
            close(fd)
        }
        self.source = src
        src.resume()
    }

    func stopWatching() {
        source?.cancel()
        source = nil
        fileDescriptor = -1
    }

    func chooseWatchDirectory() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = "选择监听目录"
        if panel.runModal() == .OK, let url = panel.url {
            watchedDirectoryPath = url.path
        }
    }

    func installDetected(_ item: ProDetectedIPA) {
        pendingIPAs.removeAll { $0.id == item.id }
        Installer.installAndRefresh(ipaUrl: item.url)
    }

    func dismissDetected(_ item: ProDetectedIPA) {
        pendingIPAs.removeAll { $0.id == item.id }
    }

    private func scanForNewIPAs() {
        let dirURL = URL(fileURLWithPath: watchedDirectoryPath)
        let current = currentIPAURLs(in: dirURL)
        // Forget deleted files, so downloading the same file name again is detected
        knownFiles.formIntersection(current.map(\.path))
        pendingIPAs.removeAll { !FileManager.default.fileExists(atPath: $0.url.path) }
        for url in current {
            let path = url.path
            if knownFiles.contains(path) || verifyingFiles.contains(path) { continue }
            verifyingFiles.insert(path)
            Task {
                await verifyStabilityAndNotify(url: url)
            }
        }
    }

    private func verifyStabilityAndNotify(url: URL) async {
        defer { verifyingFiles.remove(url.path) }
        // Growing files do not trigger directory events: keep polling until the size settles
        var size1 = fileSize(url)
        var size2: Int64 = 0
        let deadline = Date().addingTimeInterval(2 * 3600)
        while true {
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            guard isEnabled, Date() < deadline,
                  url.deletingLastPathComponent().path == URL(fileURLWithPath: watchedDirectoryPath).path,
                  FileManager.default.fileExists(atPath: url.path) else { return }
            size2 = fileSize(url)
            if size2 > 0, size1 == size2 { break }
            size1 = size2
        }

        knownFiles.insert(url.path)
        let detected = ProDetectedIPA(
            url: url,
            fileName: url.lastPathComponent,
            sizeBytes: size2,
            detectedAt: Date()
        )

        if autoInstall {
            installDetected(detected)
            NotifyService.shared.notify("已自动开始安装", detected.fileName)
        } else {
            if !pendingIPAs.contains(where: { $0.id == detected.id }) {
                pendingIPAs.insert(detected, at: 0)
            }
            NotifyService.shared.notify("发现新 IPA 下载完成", "\(detected.fileName) — 打开 PlayCover Pro 一键安装")
        }
    }

    private func currentIPAURLs(in directory: URL) -> [URL] {
        let contents = (try? FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.fileSizeKey],
            options: [.skipsHiddenFiles]
        )) ?? []
        return contents.filter { $0.pathExtension.lowercased() == "ipa" }
    }

    private func fileSize(_ url: URL) -> Int64 {
        let attrs = try? FileManager.default.attributesOfItem(atPath: url.path)
        return (attrs?[.size] as? Int64) ?? 0
    }
}
