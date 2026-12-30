//
//  VersionCheck.swift
//  PlayCover
//
//  Created by Edoardo C. on 30/04/25.
//

import Foundation

struct ProLaunchUpdatePrompt: Identifiable {
    let id = UUID()
    let app: PlayApp
    let storeApp: SourceAppsData
    let currentVersion: String
    let newVersion: String
}

enum ProLaunchUpdateAction {
    case launchAnyway
    case safeUpgrade
    case cancel
}

@MainActor
final class VersionCheck: ObservableObject {
    static let shared = VersionCheck()

    @Published var pendingPrompt: ProLaunchUpdatePrompt?
    var onNavigateToDownloads: (() -> Void)?

    private var continuation: CheckedContinuation<ProLaunchUpdateAction, Never>?

    func resolvePrompt(_ action: ProLaunchUpdateAction) {
        let prompt = pendingPrompt
        pendingPrompt = nil

        if action == .safeUpgrade, let prompt, let url = URL(string: prompt.storeApp.link) {
            let item = ProStoreAppItem(
                bundleID: prompt.storeApp.bundleID,
                name: prompt.storeApp.name,
                version: prompt.storeApp.version,
                itunesLookupURL: URL(string: prompt.storeApp.itunesLookup),
                downloadSpec: .direct(url: url, headers: [:]),
                sourceID: "native.update",
                sourceName: "已订阅源"
            )
            ProDownloadEngine.shared.enqueue(item, autoInstall: true, isUpgrade: true, syncClones: true)
            onNavigateToDownloads?()
        }

        continuation?.resume(returning: action)
        continuation = nil
    }

    func checkUpdateAlert(myApp: PlayApp, storeApp: SourceAppsData) async -> Bool {
        // A second launch while a prompt is open would drop the first continuation and hang that launch
        if continuation != nil { resolvePrompt(.cancel) }
        // The prompt lives in the main window, which may be closed when launching from the menu bar
        ProMenuBarController.shared.showMainWindow()
        let action: ProLaunchUpdateAction = await withCheckedContinuation { cont in
            self.continuation = cont
            self.pendingPrompt = ProLaunchUpdatePrompt(
                app: myApp,
                storeApp: storeApp,
                currentVersion: myApp.info[string: "CFBundleShortVersionString"] ?? myApp.info.bundleVersion,
                newVersion: storeApp.version
            )
        }
        // Return true to abort launch (upgrading or cancelled), false to launch anyway
        return action != .launchAnyway
    }

    func checkNewVersion(myApp: PlayApp) async -> Bool {
        await StoreVM.shared.awaitResolveSources()
        let storeApps = StoreVM.shared.sourcesApps
        if let app = storeApps.first(where: { $0.bundleID == myApp.info.bundleIdentifier }) {
            let cur = myApp.info[string: "CFBundleShortVersionString"] ?? myApp.info.bundleVersion
            if ProSemVer.isVersion(app.version, newerThan: cur) {
                return await checkUpdateAlert(myApp: myApp, storeApp: app)
            }
        }
        return false
    }
}
