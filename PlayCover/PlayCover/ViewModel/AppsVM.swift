//
//  AppViewModel.swift
//  PlayCover
//

import Foundation

class AppsVM: ObservableObject {

    public static let appDirectory = PlayTools.playCoverContainer.appendingPathComponent("Applications")

    static let shared = AppsVM()

    private init() {
        try? AppsVM.ensureBaseDirectoriesExist()
        PlayTools.installOnSystem()
        fetchApps()
    }

    static func ensureBaseDirectoriesExist() throws {
        try FileManager.default.createDirectory(
            at: appDirectory,
            withIntermediateDirectories: true
        )
    }

    @Published var filteredApps: [PlayApp] = []
    @Published var apps: [PlayApp] = []
    @Published var searchText: String = ""
    @Published var updatingApps = true

    func fetchApps() {
        Task { @MainActor in
            updatingApps = true

            // Build the list first and publish once: every append would re-render all observers, and
            // observers would see an empty library in between
            var loadedApps: [PlayApp] = []

            do {
                let directoryContents = try FileManager.default
                    .contentsOfDirectory(at: AppsVM.appDirectory, includingPropertiesForKeys: nil, options: [])

                let subdirs = directoryContents.filter { $0.hasDirectoryPath }

                for sub in subdirs {
                    if sub.pathExtension.contains("app") &&
                        FileManager.default.fileExists(atPath: sub.appendingPathComponent("Info")
                                                                  .appendingPathExtension("plist")
                                                                  .path) {
                        loadedApps.append(PlayApp(appUrl: sub))
                    }
                }
            } catch {
                print(error)
            }

            let query = searchText.lowercased()
            apps = loadedApps
            filteredApps = loadedApps
                .filter { query.isEmpty || $0.searchText.contains(query) }
                .sorted(by: { $0.name.lowercased() < $1.name.lowercased() })
            ProCloneEngine.shared.pruneMissingClones()

            do {
                if !FileManager.default.fileExists(atPath: PlayApp.bundleIDCacheURL.path),
                   let firstBundleID = apps.first?.info.bundleIdentifier {
                    try "\(firstBundleID)\n"
                        .write(to: PlayApp.bundleIDCacheURL, atomically: false, encoding: .utf8)
                }

                let bundleIDs = apps.map { $0.info.bundleIdentifier }
                if !bundleIDs.isEmpty {
                    let known = Set(try PlayApp.bundleIDCache)
                    let missing = bundleIDs.filter { !known.contains($0) }
                    if !missing.isEmpty {
                        let cacheFile = try FileHandle(forUpdating: PlayApp.bundleIDCacheURL)
                        defer { try? cacheFile.close() }
                        try cacheFile.seekToEnd()
                        try cacheFile.write(contentsOf: Data(missing.map { "\($0)\n" }.joined().utf8))
                    }
                }
            } catch {
                Log.shared.error(error)
            }

            updatingApps = false
        }
    }
}
