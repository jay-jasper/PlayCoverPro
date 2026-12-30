//
//  ProAppMetadataStore.swift
//  PlayCover
//

import Foundation
import ServiceManagement

@MainActor
final class ProAppMetadataStore: ObservableObject {
    static let shared = ProAppMetadataStore()

    @Published var pinnedBundleIDs: Set<String> {
        didSet {
            UserDefaults.standard.set(Array(pinnedBundleIDs), forKey: "ProMetadata.pinnedBundleIDs")
        }
    }

    @Published var keepRunningInMenuBar: Bool {
        didSet {
            UserDefaults.standard.set(keepRunningInMenuBar, forKey: "ProMetadata.keepRunningInMenuBar")
        }
    }

    @Published var launchAtLogin: Bool = false

    private init() {
        let savedPins = UserDefaults.standard.stringArray(forKey: "ProMetadata.pinnedBundleIDs") ?? []
        self.pinnedBundleIDs = Set(savedPins)
        self.keepRunningInMenuBar = UserDefaults.standard.object(forKey: "ProMetadata.keepRunningInMenuBar") as? Bool ?? true
        if #available(macOS 13.0, *) {
            self.launchAtLogin = (SMAppService.mainApp.status == .enabled)
        }
    }

    func togglePin(_ bundleID: String) {
        if pinnedBundleIDs.contains(bundleID) {
            pinnedBundleIDs.remove(bundleID)
        } else {
            pinnedBundleIDs.insert(bundleID)
        }
    }

    func isPinned(_ bundleID: String) -> Bool {
        pinnedBundleIDs.contains(bundleID)
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        if #available(macOS 13.0, *) {
            do {
                if enabled {
                    try SMAppService.mainApp.register()
                } else {
                    try SMAppService.mainApp.unregister()
                }
                launchAtLogin = (SMAppService.mainApp.status == .enabled)
            } catch {
                launchAtLogin = (SMAppService.mainApp.status == .enabled)
            }
        }
    }
}
